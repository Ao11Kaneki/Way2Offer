package syncengine

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

type EngineConfig struct {
	RepoID     string
	Epoch      int64
	DeviceID   string
	DataDir    string // business dir containing workspace.json and quick-notes.json
	LibraryDir string // optional library dir (defaults to filepath.Join(DataDir, "library"))
	StateDB    string // SQLite sync db path OUTSIDE DataDir
	Remote     RemoteStore
	MaxBatchTx int  // max txs per pack (default 32)
	ForSwift   bool // format applied workspace JSON for Swift macOS adapter
}

type Engine struct {
	mu         sync.Mutex
	repoID     string
	epoch      int64
	deviceID   string
	dataDir    string
	libraryDir string
	forSwift   bool
	store      *SyncStore
	remote     RemoteStore
	maxBatch   int

	// buffered remote txs waiting for causal dependencies or missing objects: peerDeviceID -> seq -> Transaction
	pendingRemote map[string]map[uint64]Transaction

	// Fast stat cache for CommitLibraryScan so idle polls skip re-reading/hashing unchanged library blobs.
	lastScannedLibFP string
	lastScanAt       time.Time

	// FailAfterPhase is a test-only WAL crash injection hook ("prepared"|"afterRename"|"filesWritten"|"committed").
	FailAfterPhase string
}

func NewEngine(cfg EngineConfig) (*Engine, error) {
	if cfg.RepoID == "" || cfg.DeviceID == "" || cfg.DataDir == "" || cfg.StateDB == "" {
		return nil, fmt.Errorf("syncengine: repoID, deviceID, dataDir and stateDB are required")
	}
	if cfg.Epoch <= 0 {
		cfg.Epoch = 1
	}
	if cfg.MaxBatchTx <= 0 {
		cfg.MaxBatchTx = 32
	}
	store, err := OpenStore(cfg.StateDB)
	if err != nil {
		return nil, err
	}
	if _, err := store.InitOrLoadRepo(cfg.RepoID, cfg.DeviceID, cfg.Epoch, ProtocolVersion); err != nil {
		_ = store.Close()
		return nil, err
	}
	libDir := cfg.LibraryDir
	if libDir == "" {
		libDir = filepath.Join(cfg.DataDir, "library")
	}
	e := &Engine{
		repoID:        cfg.RepoID,
		epoch:         cfg.Epoch,
		deviceID:      cfg.DeviceID,
		dataDir:       cfg.DataDir,
		libraryDir:    libDir,
		forSwift:      cfg.ForSwift,
		store:         store,
		remote:        cfg.Remote,
		maxBatch:      cfg.MaxBatchTx,
		pendingRemote: map[string]map[uint64]Transaction{},
	}
	e.autoClearMetadataConflicts()
	return e, nil
}

func (e *Engine) autoClearMetadataConflicts() {
	rows, err := e.store.ListConflicts(e.repoID, true)
	if err != nil || len(rows) == 0 {
		return
	}
	for _, c := range rows {
		if !strings.HasPrefix(c.ConflictID, "record:") {
			continue
		}
		_, _, field := parseRecordConflictID(c.ConflictID, c.UID)
		if !isAutoMergeMetadataField(field) {
			continue
		}
		_, _ = e.store.db.Exec(
			`UPDATE conflicts SET resolution = '{"autoMerged":true}' WHERE repo_id = ? AND conflict_id = ? AND resolution = ''`,
			e.repoID, c.ConflictID,
		)
	}
}

func (e *Engine) Close() error { return e.store.Close() }

func (e *Engine) WorkspacePath() string {
	return filepath.Join(e.dataDir, "workspace.json")
}

func (e *Engine) QuickNotesPath() string {
	return filepath.Join(e.dataDir, "quick-notes.json")
}

func (e *Engine) LibraryDir() string { return e.libraryDir }

func (e *Engine) LoadWorkspace() (quota.WorkspaceData, error) {
	raw, err := os.ReadFile(e.WorkspacePath())
	if err != nil {
		return quota.WorkspaceData{}, err
	}
	var w quota.WorkspaceData
	if err := json.Unmarshal(raw, &w); err != nil {
		return w, err
	}
	return w, nil
}

func (e *Engine) CanonicalWorkspaceDigest() (string, []byte, error) {
	raw, err := os.ReadFile(e.WorkspacePath())
	if err != nil {
		return "", nil, err
	}
	_, b, sha, err := syncproto.CanonicalizeWorkspace(raw)
	return sha, b, err
}

func (e *Engine) Conflicts(onlyUnresolved bool) ([]ConflictRow, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.store.ListConflicts(e.repoID, onlyUnresolved)
}

func (e *Engine) KnownVector() (map[string]SeqNum, error) {
	repo, err := e.store.LoadRepo(e.store.db, e.repoID)
	if err != nil {
		return nil, err
	}
	peers, err := e.store.ListPeers(e.store.db, e.repoID)
	if err != nil {
		return nil, err
	}
	vec := map[string]SeqNum{}
	if repo.NextSeq > 1 {
		vec[e.deviceID] = SeqNum(repo.NextSeq - 1)
	}
	for dev, p := range peers {
		if p.AppliedSeq > 0 {
			vec[dev] = SeqNum(p.AppliedSeq)
		}
	}
	return vec, nil
}

func (e *Engine) AddTaskProgress(goalID, taskID, day, tz string, delta int, optionID, opID string) (Transaction, error) {
	return e.CommitLocalOps([]Operation{{
		OpID:     opID,
		Kind:     OpTaskProgressAdd,
		GoalID:   strings.ToLower(goalID),
		UID:      strings.ToLower(taskID),
		Day:      day,
		TimeZone: tz,
		Delta:    delta,
		OptionID: strings.ToLower(optionID),
	}})
}

func (e *Engine) SetTaskProgress(goalID, taskID, day, tz string, value int, optionID, opID string) (Transaction, error) {
	v := value
	return e.CommitLocalOps([]Operation{{
		OpID:     opID,
		Kind:     OpTaskProgressSet,
		GoalID:   strings.ToLower(goalID),
		UID:      strings.ToLower(taskID),
		Day:      day,
		TimeZone: tz,
		Value:    &v,
		OptionID: strings.ToLower(optionID),
	}})
}

func (e *Engine) SetTaskComplete(goalID, taskID, day, tz string, completed bool, opID string) (Transaction, error) {
	c := completed
	return e.CommitLocalOps([]Operation{{
		OpID:      opID,
		Kind:      OpTaskCompleteSet,
		GoalID:    strings.ToLower(goalID),
		UID:       strings.ToLower(taskID),
		Day:       day,
		TimeZone:  tz,
		Completed: &c,
	}})
}

func (e *Engine) UndoTaskProgress(goalID, taskID, day, tz, targetOpID, opID string) (Transaction, error) {
	return e.CommitLocalOps([]Operation{{
		OpID:       opID,
		Kind:       OpTaskProgressUndo,
		GoalID:     strings.ToLower(goalID),
		UID:        strings.ToLower(taskID),
		Day:        day,
		TimeZone:   tz,
		TargetOpID: targetOpID,
	}})
}

func (e *Engine) PatchTaskRecord(goalID, taskID string, fields map[string]any, opID string) (Transaction, error) {
	return e.CommitLocalOps([]Operation{{
		OpID:       opID,
		Kind:       OpRecordPatch,
		EntityKind: "task_record",
		GoalID:     strings.ToLower(goalID),
		UID:        strings.ToLower(taskID),
		Fields:     fields,
	}})
}

func (e *Engine) DeleteTaskRecord(goalID, taskID, opID string) (Transaction, error) {
	return e.CommitLocalOps([]Operation{{
		OpID:       opID,
		Kind:       OpRecordDelete,
		EntityKind: "task_record",
		GoalID:     strings.ToLower(goalID),
		UID:        strings.ToLower(taskID),
	}})
}

func (e *Engine) ResolveProgressConflict(goalID, taskID, day, tz string, chosenValue int, opID string) (Transaction, error) {
	v := chosenValue
	return e.CommitLocalOps([]Operation{{
		OpID:       opID,
		Kind:       OpConflictResolve,
		GoalID:     strings.ToLower(goalID),
		UID:        strings.ToLower(taskID),
		Day:        day,
		TimeZone:   tz,
		Value:      &v,
		ConflictID: fmt.Sprintf("progress:%s|%s|%s", strings.ToLower(goalID), strings.ToLower(taskID), day),
	}})
}
