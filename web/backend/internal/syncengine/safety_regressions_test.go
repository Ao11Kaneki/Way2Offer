package syncengine

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestDiffFieldMapTreatsNilAndAbsentAsEqual(t *testing.T) {
	before := map[string]any{"id": "BG-001", "project_id": nil, "title": "Redis"}
	after := map[string]any{"id": "BG-001", "title": "Redis"}
	if patch := diffFieldMap(before, after); len(patch) != 0 {
		t.Fatalf("expected empty patch when nil matches absent, got %v", patch)
	}
	if patch := diffFieldMap(after, before); len(patch) != 0 {
		t.Fatalf("expected empty patch when absent matches nil, got %v", patch)
	}
}

func TestNewManagerForSwiftDoesNotFallbackToMirrorLibrary(t *testing.T) {
	dataDir := t.TempDir()
	stateDir := t.TempDir()
	mgr, err := NewManager(ManagerOptions{
		DataDir:  dataDir,
		StateDir: stateDir,
		ForSwift: true,
	})
	if err != nil {
		t.Fatalf("NewManager: %v", err)
	}
	defer mgr.Close()
	if mgr.libraryDir != "" {
		t.Fatalf("expected empty libraryDir for Swift when LibraryDir omitted, got %q", mgr.libraryDir)
	}
}

func TestApplyLibraryOpsAbortsOnCanonicalizeErrorWithoutCorruptingBank(t *testing.T) {
	dir := t.TempDir()
	libDir := filepath.Join(dir, "library")
	bankPath := filepath.Join(libDir, "data", "bank.json")
	origBank := `{"schema_version":1,"projects":[{"id":"p1","name":"P1"}],"questions":[{"id":"P-001","section":"项目","project_id":"p1","topic":"t","title":"q","answer":"a"}]}`
	if err := os.MkdirAll(filepath.Dir(bankPath), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(bankPath, []byte(origBank), 0o600); err != nil {
		t.Fatal(err)
	}
	// Plant an invalid memorization file with an unclassified field to force CanonicalizeLibraryDir error
	badMem := filepath.Join(libDir, "练习记录", "memorization", "m1.json")
	if err := os.MkdirAll(filepath.Dir(badMem), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(badMem, []byte(`{"memorization_id":"m1","day":"2026-12-15","created_at":"2026-12-15T00:00:00Z","rogue_unclassified":1}`), 0o600); err != nil {
		t.Fatal(err)
	}

	st, err := OpenStore(filepath.Join(dir, "sync.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	eng := &Engine{store: st, repoID: "r1", epoch: 1, libraryDir: libDir}
	_, err = eng.applyLibraryOps(
		[]Operation{{OpID: "op1", Kind: OpRecordPatch, EntityKind: "bank_question", UID: "q1", Fields: map[string]any{"title": "updated"}}},
		Transaction{DeviceID: "dev2", Seq: 1},
		map[string]EntityRow{},
	)
	if err == nil {
		t.Fatalf("expected applyLibraryOps to abort on CanonicalizeLibraryDir error")
	}
	afterRaw, _ := os.ReadFile(bankPath)
	if string(afterRaw) != origBank {
		t.Fatalf("bank.json was modified despite canonicalization error")
	}
}

func TestApplyTxRejectsUnknownEntityKindWithUpgradeRequired(t *testing.T) {
	dir := t.TempDir()
	st, err := OpenStore(filepath.Join(dir, "sync.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	eng := &Engine{store: st, repoID: "r1", epoch: 1, dataDir: dir}
	tx := Transaction{
		Protocol: ProtocolVersion,
		RepoID:   "r1",
		Epoch:    1,
		DeviceID: "dev-future",
		Seq:      1,
		TxID:     "tx-1",
		Operations: []Operation{{
			OpID:       "op-future-1",
			Kind:       OpRecordCreate,
			EntityKind: "future_feature_entity",
			UID:        "f-1",
			Fields:     map[string]any{"name": "hello"},
		}},
	}
	_, err = eng.applyTxLockedFull(tx, "remote", &PeerState{RepoID: "r1", DeviceID: "dev-future", SeenHead: 1, AppliedSeq: 1}, nil, false)
	if !errors.Is(err, ErrUpgradeRequired) {
		t.Fatalf("expected ErrUpgradeRequired for unknown EntityKind, got %v", err)
	}
	if _, found, _ := st.GetEntity(st.db, "r1", "future_feature_entity", "f-1"); found {
		t.Fatalf("unknown EntityKind must not be persisted into entities table")
	}
}

func TestCommitLibraryScanGuardsDisappearedJobBoard(t *testing.T) {
	dir := t.TempDir()
	libDir := filepath.Join(dir, "library")
	dataDir := filepath.Join(libDir, "data")
	if err := os.MkdirAll(dataDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dataDir, "bank.json"), []byte(`{"schema_version":1,"projects":[],"questions":[]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	jbPath := filepath.Join(dataDir, "job_board.json")
	if err := os.WriteFile(jbPath, []byte(`{"schemaVersion":1,"sheets":[{"id":"s1","name":"日常","color":"teal"}],"statusOptions":[{"id":"applied","label":"已投递","color":"blue","stage":"applied"}],"channelOptions":[],"jobTypeOptions":[],"customFields":[],"records":[{"id":"app-1","sheetId":"s1","company":"字节","role":"后端","status":"applied","createdAt":"2026-12-21T00:00:00Z","updatedAt":"2026-12-21T00:00:00Z"}]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	st, err := OpenStore(filepath.Join(dir, "sync.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	if _, err := st.InitOrLoadRepo("r1", "dev-a", 1, ProtocolVersion); err != nil {
		t.Fatal(err)
	}
	eng := &Engine{store: st, repoID: "r1", epoch: 1, deviceID: "dev-a", dataDir: dir, libraryDir: libDir}
	if _, committed, err := eng.CommitLibraryScan(false); err != nil || !committed {
		t.Fatalf("initial scan failed: committed=%v err=%v", committed, err)
	}
	// Simulate missing job_board.json on disk (e.g. accidental deletion / unmaterialized file)
	if err := os.Remove(jbPath); err != nil {
		t.Fatal(err)
	}
	_, _, err = eng.CommitLibraryScan(false)
	if !errors.Is(err, ErrLibraryMassDeletionGuard) {
		t.Fatalf("expected ErrLibraryMassDeletionGuard when job_board.json disappears, got %v", err)
	}
}
