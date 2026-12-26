package syncengine

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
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

func TestMetadataAndOrderFieldsAutoMergeWithoutManualConflicts(t *testing.T) {
	l := recordLedger{
		Base:   map[string]any{"id": "app-1"},
		Fields: map[string][]fieldWrite{},
	}
	oA := opOrigin{OpID: "op-a", DeviceID: "dev-a", Seq: 1}
	oB := opOrigin{OpID: "op-b", DeviceID: "dev-b", Seq: 1}
	l.addPatch(oA, map[string]any{
		"updatedAt": float64(1798083134218),
		"createdAt": "2026-12-21T08:00:00Z",
		"_order":    float64(23),
		"company":   "字节跳动",
	})
	l.addPatch(oB, map[string]any{
		"updatedAt": float64(1798083117000),
		"createdAt": "2026-12-22T09:00:00Z",
		"_order":    float64(22),
		"notes":     "一面通过",
	})
	merged, deleted, _, conflicts := l.evaluate("r1", "job_application", "app-1", 1)
	if deleted || len(conflicts) != 0 {
		t.Fatalf("expected 0 conflicts for metadata/_order concurrent writes, got deleted=%v conflicts=%+v", deleted, conflicts)
	}
	if merged["updatedAt"] != float64(1798083134218) {
		t.Fatalf("expected latest updatedAt 1798083134218, got %v", merged["updatedAt"])
	}
	if merged["createdAt"] != "2026-12-21T08:00:00Z" {
		t.Fatalf("expected earliest createdAt, got %v", merged["createdAt"])
	}
	if merged["company"] != "字节跳动" || merged["notes"] != "一面通过" {
		t.Fatalf("expected disjoint business fields preserved, got %+v", merged)
	}
}

func TestNewEngineAutoHealsStaleMetadataConflictsOnly(t *testing.T) {
	dir := t.TempDir()
	dbPath := filepath.Join(dir, "sync.sqlite")
	st, err := OpenStore(dbPath)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := st.InitOrLoadRepo("r1", "dev-a", 1, ProtocolVersion); err != nil {
		t.Fatal(err)
	}
	for _, c := range []ConflictRow{
		{ConflictID: "record:job_board:board:updatedAt", RepoID: "r1", UID: "board", Base: `{"updatedAt":null}`, Variants: `{"a":1,"b":2}`},
		{ConflictID: "record:job_application:app-1:_order", RepoID: "r1", UID: "app-1", Base: `{"_order":null}`, Variants: `{"a":23,"b":22}`},
		{ConflictID: "record:job_application:app-1:status", RepoID: "r1", UID: "app-1", Base: `{"status":"applied"}`, Variants: `{"a":"interview","b":"rejected"}`},
	} {
		if err := st.UpsertConflict(st.db, c); err != nil {
			t.Fatal(err)
		}
	}
	_ = st.Close()

	eng, err := NewEngine(EngineConfig{RepoID: "r1", Epoch: 1, DeviceID: "dev-a", DataDir: dir, StateDB: dbPath})
	if err != nil {
		t.Fatal(err)
	}
	defer eng.Close()
	cs, err := eng.Conflicts(true)
	if err != nil {
		t.Fatal(err)
	}
	if len(cs) != 1 || cs[0].ConflictID != "record:job_application:app-1:status" {
		t.Fatalf("expected only real business conflict to remain, got %+v", cs)
	}
}

func TestFetchPackChainCachesPacksAcrossMidChainRateLimit(t *testing.T) {
	rem := NewMemoryRemote()
	var packGets atomic.Int32
	var failAfter atomic.Int32
	failAfter.Store(2)
	rem.FaultHook = func(op, p string) (error, bool) {
		if op == "get" && strings.HasSuffix(p, ".pack") {
			if packGets.Add(1) == failAfter.Load() {
				return &RateLimitError{StatusCode: 429}, false
			}
		}
		return nil, false
	}

	dirA := t.TempDir()
	engA, err := NewEngine(EngineConfig{RepoID: "r1", Epoch: 1, DeviceID: "dev-a", DataDir: dirA, StateDB: filepath.Join(dirA, "a.sqlite"), Remote: rem, MaxBatchTx: 1})
	if err != nil {
		t.Fatal(err)
	}
	defer engA.Close()
	for i := 1; i <= 3; i++ {
		if _, err := engA.CommitLocalOps([]Operation{{
			OpID: "op-" + string(rune('0'+i)), Kind: OpRecordPatch, EntityKind: "quick_note",
			UID: "n1", Fields: map[string]any{"title": "t" + string(rune('0'+i))},
		}}); err != nil {
			t.Fatal(err)
		}
		if _, err := engA.Push(context.Background()); err != nil {
			t.Fatal(err)
		}
	}

	dirB := t.TempDir()
	engB, err := NewEngine(EngineConfig{RepoID: "r1", Epoch: 1, DeviceID: "dev-b", DataDir: dirB, StateDB: filepath.Join(dirB, "b.sqlite"), Remote: rem})
	if err != nil {
		t.Fatal(err)
	}
	defer engB.Close()

	// Round 1: fetches pack #3 (cached!), then hits 429 on pack #2.
	if _, _, err := engB.Pull(context.Background()); !errors.Is(err, ErrRateLimited) {
		t.Fatalf("expected ErrRateLimited on mid-chain pull, got %v", err)
	}
	getsAfterRound1 := packGets.Load()
	if getsAfterRound1 != 2 {
		t.Fatalf("expected 2 pack GET attempts in round 1, got %d", getsAfterRound1)
	}

	// Round 2: pack #3 MUST be served from local pack-cache (0 remote GET), only packs #2 and #1 fetched!
	failAfter.Store(999)
	pulled, _, err := engB.Pull(context.Background())
	if err != nil || pulled != 3 {
		t.Fatalf("expected round 2 pull to apply all 3 txs, got pulled=%d err=%v", pulled, err)
	}
	if delta := packGets.Load() - getsAfterRound1; delta != 2 {
		t.Fatalf("expected pack #3 to hit local pack-cache (only 2 remote GETs in round 2), got %d", delta)
	}
	if _, err := os.Stat(engB.packCachePeerDir("dev-a")); !os.IsNotExist(err) {
		t.Fatalf("expected pack-cache cleaned up after peer caught up")
	}
}
