package syncengine

import (
	"bytes"
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestZeroBloatJournalOutboxLedgerAndObjectCache(t *testing.T) {
	ctx := context.Background()
	remote := NewMemoryRemote()

	dirA := t.TempDir()
	libA := filepath.Join(dirA, "InterviewLibrary")
	stateA := filepath.Join(dirA, "SyncState")
	dirB := t.TempDir()
	libB := filepath.Join(dirB, "library")
	stateB := filepath.Join(dirB, "SyncState")

	// Seed A with bank (including project_id:null), import_record (revision_note:null), and a 300KB binary PDF.
	mustWrite := func(p string, b []byte) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, b, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	bankRaw := `{"schema_version":1,"projects":[{"id":"p1","name":"P1","prefix":"P1"}],"questions":[{"id":"BG-001","section":"八股","project_id":null,"topic":"Redis","title":"Q1","answer":"A1"}]}`
	impRaw := `{"workflow_version":1,"source":"Test","at":"2026-12-15","revision_note":null,"question_ids":[]}`
	pdfBytes := bytes.Repeat([]byte("%PDF-1.4-dummy-payload-"), 14000) // ~322 KB
	mustWrite(filepath.Join(libA, "data", "bank.json"), []byte(bankRaw))
	mustWrite(filepath.Join(libA, "面经", "导入记录", "imp1.json"), []byte(impRaw))
	mustWrite(filepath.Join(libA, "个人简历", "cv.pdf"), pdfBytes)
	mustWrite(filepath.Join(dirA, "workspace.json"), []byte(`{"version":2,"language":"zh","categories":[],"tasks":[],"leaves":[],"history":{},"currentDay":787449600,"goals":[]}`))
	mustWrite(filepath.Join(dirB, "workspace.json"), []byte(`{"version":2,"language":"zh","categories":[],"tasks":[],"leaves":[],"history":{},"currentDay":787449600,"goals":[]}`))

	engA, err := NewEngine(EngineConfig{RepoID: "r-bloat", Epoch: 1, DeviceID: "devA", DataDir: dirA, LibraryDir: libA, StateDB: filepath.Join(stateA, "sync.sqlite"), Remote: remote, ForSwift: true})
	if err != nil {
		t.Fatal(err)
	}
	defer engA.Close()
	engB, err := NewEngine(EngineConfig{RepoID: "r-bloat", Epoch: 1, DeviceID: "devB", DataDir: dirB, LibraryDir: libB, StateDB: filepath.Join(stateB, "sync.sqlite"), Remote: remote, ForSwift: false})
	if err != nil {
		t.Fatal(err)
	}
	defer engB.Close()

	if _, committed, err := engA.CommitLibraryScan(true); err != nil || !committed {
		t.Fatalf("initial CommitLibraryScan A: committed=%v err=%v", committed, err)
	}
	if _, err := engA.SyncOnce(ctx); err != nil {
		t.Fatalf("SyncOnce A: %v", err)
	}
	if _, err := engB.SyncOnce(ctx); err != nil {
		t.Fatalf("SyncOnce B: %v", err)
	}

	// Verify zero ping-pong across 3 steady-state rounds.
	for round := 0; round < 3; round++ {
		if _, cA, err := engA.CommitLibraryScan(false); err != nil || cA {
			t.Fatalf("round %d unexpected ping-pong scan on A: committed=%v err=%v", round, cA, err)
		}
		if _, cB, err := engB.CommitLibraryScan(false); err != nil || cB {
			t.Fatalf("round %d unexpected ping-pong scan on B: committed=%v err=%v", round, cB, err)
		}
		resA, err := engA.SyncOnce(ctx)
		if err != nil || resA.PushedTxs != 0 || resA.PulledTxs != 0 {
			t.Fatalf("round %d unexpected sync traffic on A: %+v err=%v", round, resA, err)
		}
		resB, err := engB.SyncOnce(ctx)
		if err != nil || resB.PushedTxs != 0 || resB.PulledTxs != 0 {
			t.Fatalf("round %d unexpected sync traffic on B: %+v err=%v", round, resB, err)
		}
	}

	// Perform 12 sequential edits on A and sync to B to verify ledger compaction & journal/outbox cleanup.
	for i := 1; i <= 12; i++ {
		title := "Q1-v" + string(rune('a'+i))
		bank := `{"schema_version":1,"projects":[{"id":"p1","name":"P1","prefix":"P1"}],"questions":[{"id":"BG-001","section":"八股","project_id":null,"topic":"Redis","title":"` + title + `","answer":"A1"}]}`
		mustWrite(filepath.Join(libA, "data", "bank.json"), []byte(bank))
		engA.lastScannedLibFP = ""
		if _, _, err := engA.CommitLibraryScan(false); err != nil {
			t.Fatalf("edit %d CommitLibraryScan: %v", i, err)
		}
		if _, err := engA.SyncOnce(ctx); err != nil {
			t.Fatalf("edit %d SyncOnce A: %v", i, err)
		}
		if _, err := engB.SyncOnce(ctx); err != nil {
			t.Fatalf("edit %d SyncOnce B: %v", i, err)
		}
	}

	// Assert journal has 0 rows and published outbox payloads are cleared.
	for name, eng := range map[string]*Engine{"A": engA, "B": engB} {
		var jCnt, nonEmptyOutbox int
		_ = eng.store.db.QueryRow(`SELECT count(*) FROM journal`).Scan(&jCnt)
		_ = eng.store.db.QueryRow(`SELECT count(*) FROM outbox WHERE state='published' AND payload_json != ''`).Scan(&nonEmptyOutbox)
		if jCnt != 0 {
			t.Fatalf("%s expected 0 finished journal rows, got %d", name, jCnt)
		}
		if nonEmptyOutbox != 0 {
			t.Fatalf("%s expected 0 non-empty published outbox payloads, got %d", name, nonEmptyOutbox)
		}
		rows, err := eng.store.ListEntitiesByKind(eng.store.db, "r-bloat", "bank_question")
		if err != nil || len(rows) != 1 {
			t.Fatalf("%s expected 1 bank_question row, got %d err=%v", name, len(rows), err)
		}
		var l recordLedger
		if err := json.Unmarshal([]byte(rows[0].FieldVersions), &l); err != nil {
			t.Fatal(err)
		}
		if len(l.Fields["title"]) > 2 {
			t.Fatalf("%s expected compacted O(1) ledger for title after 12 edits, got %d writes", name, len(l.Fields["title"]))
		}
	}

	// Assert PruneObjectCache removes verified 300KB binary PDF duplicate while keeping PDF on disk & zero re-upload.
	removedA, err := engA.PruneObjectCache()
	if err != nil || removedA == 0 {
		t.Fatalf("expected PruneObjectCache on A to remove verified binary blob, removed=%d err=%v", removedA, err)
	}
	if _, err := os.Stat(filepath.Join(libA, "个人简历", "cv.pdf")); err != nil {
		t.Fatalf("real cv.pdf must stay intact: %v", err)
	}
	// Verify B also has the real cv.pdf and pruning its cache removes the duplicate too.
	if got, err := os.ReadFile(filepath.Join(libB, "个人简历", "cv.pdf")); err != nil || !bytes.Equal(got, pdfBytes) {
		t.Fatalf("expected intact cv.pdf on B, err=%v", err)
	}
	if removedB, err := engB.PruneObjectCache(); err != nil || removedB == 0 {
		t.Fatalf("expected PruneObjectCache on B to remove verified binary blob, removed=%d err=%v", removedB, err)
	}
}

func TestCausalRecreateAfterDeleteDoesNotConflict(t *testing.T) {
	ctx := context.Background()
	remote := NewMemoryRemote()
	dirA, dirB := t.TempDir(), t.TempDir()
	libA, libB := filepath.Join(dirA, "lib"), filepath.Join(dirB, "lib")
	ws := []byte(`{"version":2,"language":"zh","categories":[],"tasks":[],"leaves":[],"history":{},"currentDay":787449600,"goals":[]}`)
	_ = os.WriteFile(filepath.Join(dirA, "workspace.json"), ws, 0o600)
	_ = os.WriteFile(filepath.Join(dirB, "workspace.json"), ws, 0o600)

	writeBank := func(lib, raw string) {
		_ = os.MkdirAll(filepath.Join(lib, "data"), 0o755)
		_ = os.WriteFile(filepath.Join(lib, "data", "bank.json"), []byte(raw), 0o600)
	}
	withProj := `{"schema_version":1,"projects":[{"id":"p1","name":"P1","prefix":"P1"}],"questions":[{"id":"BG-001","section":"八股","topic":"T","title":"Q","answer":"A"}]}`
	withoutProj := `{"schema_version":1,"projects":[],"questions":[{"id":"BG-001","section":"八股","topic":"T","title":"Q","answer":"A"}]}`
	writeBank(libA, withProj)

	engA, _ := NewEngine(EngineConfig{RepoID: "r-recreate", Epoch: 1, DeviceID: "devA", DataDir: dirA, LibraryDir: libA, StateDB: filepath.Join(dirA, "s.sqlite"), Remote: remote})
	defer engA.Close()
	engB, _ := NewEngine(EngineConfig{RepoID: "r-recreate", Epoch: 1, DeviceID: "devB", DataDir: dirB, LibraryDir: libB, StateDB: filepath.Join(dirB, "s.sqlite"), Remote: remote})
	defer engB.Close()

	// 1. Create p1 -> sync
	_, _, _ = engA.CommitLibraryScan(true)
	_, _ = engA.SyncOnce(ctx)
	_, _ = engB.SyncOnce(ctx)

	// 2. Delete p1 -> sync (explicit allowMassDelete since only 1 project exists)
	writeBank(libA, withoutProj)
	engA.lastScannedLibFP = ""
	if _, _, err := engA.CommitLibraryScan(true); err != nil {
		t.Fatalf("delete scan: %v", err)
	}
	_, _ = engA.SyncOnce(ctx)
	_, _ = engB.SyncOnce(ctx)

	// 3. Causally re-create p1 -> sync -> MUST succeed with 0 conflicts on both A and B!
	writeBank(libA, withProj)
	engA.lastScannedLibFP = ""
	if _, _, err := engA.CommitLibraryScan(false); err != nil {
		t.Fatalf("recreate scan: %v", err)
	}
	_, _ = engA.SyncOnce(ctx)
	_, _ = engB.SyncOnce(ctx)

	for name, eng := range map[string]*Engine{"A": engA, "B": engB} {
		cs, err := eng.Conflicts(true)
		if err != nil || len(cs) != 0 {
			t.Fatalf("%s expected 0 conflicts after causal recreate, got %d (%+v) err=%v", name, len(cs), cs, err)
		}
	}
	rawB, _ := os.ReadFile(filepath.Join(libB, "data", "bank.json"))
	if !bytes.Contains(rawB, []byte(`"p1"`)) {
		t.Fatalf("expected p1 to be restored on B, got %s", string(rawB))
	}
}
