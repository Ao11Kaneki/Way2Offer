package syncengine

import (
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
