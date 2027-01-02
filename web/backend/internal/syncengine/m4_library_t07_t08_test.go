package syncengine_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/syncengine"
)

func writeLibFile(t *testing.T, libDir, rel string, content []byte) {
	t.Helper()
	p := filepath.Join(libDir, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, content, 0o644); err != nil {
		t.Fatal(err)
	}
}

func readBankDoc(t *testing.T, libDir string) map[string]any {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join(libDir, "data", "bank.json"))
	if err != nil {
		t.Fatalf("read bank.json: %v", err)
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatalf("decode bank.json: %v", err)
	}
	return m
}

func TestM4AgentPendingGateAndAtomicImportT07(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)

	// Stage 1: External Agent writes half-baked bank + .export-pending.json -> MUST NOT publish!
	writeLibFile(t, a.eng.LibraryDir(), "data/.export-pending.json", []byte(`{"pending":true}`))
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-101","section":"bagu","title":"半成品题"}]}`))
	if _, committed, err := a.eng.CommitLibraryScan(false); !errors.Is(err, syncengine.ErrLibraryPendingVerification) || committed {
		t.Fatalf("expected ErrLibraryPendingVerification while .export-pending.json exists, got committed=%v err=%v", committed, err)
	}
	// Workspace tasks still sync independently even while library is pending verification!
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "t07-task-add")
	syncAll(t, a, b)
	if b.task1Completed() != 5 {
		t.Fatalf("workspace should still sync while library is pending: got %d want 5", b.task1Completed())
	}
	if _, err := os.Stat(filepath.Join(b.eng.LibraryDir(), "data", "bank.json")); !os.IsNotExist(err) {
		t.Fatalf("half-baked bank leaked to peer B during pending verification")
	}

	// Stage 2: Agent finalizes import (clears .export-pending.json, writes interview + import record + raw image).
	_ = os.Remove(filepath.Join(a.eng.LibraryDir(), "data", ".export-pending.json"))
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-101","section":"bagu","title":"Redis 持久化"}],"personal_interviews":[{"id":"pi-1","company":"字节","items":[{"question_id":"BG-101","raw_question":"Redis持久化"}]}]}`))
	writeLibFile(t, a.eng.LibraryDir(), "面经/导入记录/2026-12-14-bytedance.json", []byte(`{"question_ids":["BG-101"],"source":{"company":"字节","name":"字节一面"}}`))
	writeLibFile(t, a.eng.LibraryDir(), "面经/原文/字节一面.md", []byte("# 字节一面原稿\n"))
	tx, committed, err := a.eng.CommitLibraryScan(false)
	if err != nil || !committed || len(tx.Objects) != 1 {
		t.Fatalf("atomic import scan failed: committed=%v objs=%d err=%v", committed, len(tx.Objects), err)
	}
	syncAll(t, a, b)
	bankB := readBankDoc(t, b.eng.LibraryDir())
	if len(bankB["questions"].([]any)) != 1 || len(bankB["personal_interviews"].([]any)) != 1 {
		t.Fatalf("peer B did not receive atomic interview+question: %+v", bankB)
	}
	if raw, err := os.ReadFile(filepath.Join(b.eng.LibraryDir(), "面经", "原文", "字节一面.md")); err != nil || string(raw) != "# 字节一面原稿\n" {
		t.Fatalf("peer B missing raw interview markdown: %v", err)
	}
}

func TestM4OfflineQuestionIDCollisionThreePeerDeterminismT08(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)
	c := newPeerWithRemote(t, rem, "devC", "zh", testGoal1, 3)

	// Offline A and B both create BG-301 with their own personal interviews referencing BG-301!
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-301","section":"bagu","title":"A-Redis"}],"personal_interviews":[{"id":"pi-a","company":"A司","items":[{"question_id":"BG-301","raw_question":"A"}]}]}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-301","section":"bagu","title":"B-MySQL"}],"personal_interviews":[{"id":"pi-b","company":"B司","items":[{"question_id":"BG-301","raw_question":"B"}]}]}`))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A commit failed: %v", err)
	}
	if _, ok, err := b.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("B commit failed: %v", err)
	}

	// Peer C receives B first, then A; Peer A already had A then receives B -> MUST converge identically!
	_, _ = b.eng.Push(t.Context())
	_, _, _ = c.eng.Pull(t.Context())
	_, _ = a.eng.Push(t.Context())
	syncAll(t, a, b, c)

	qMap := func(libDir string) map[string]string {
		bank := readBankDoc(t, libDir)
		out := map[string]string{}
		for _, item := range bank["questions"].([]any) {
			qm := item.(map[string]any)
			out[qm["title"].(string)] = qm["id"].(string)
		}
		return out
	}
	mA, mB, mC := qMap(a.eng.LibraryDir()), qMap(b.eng.LibraryDir()), qMap(c.eng.LibraryDir())
	if len(mA) != 2 || mA["A-Redis"] != mB["A-Redis"] || mA["A-Redis"] != mC["A-Redis"] ||
		mA["B-MySQL"] != mB["B-MySQL"] || mA["B-MySQL"] != mC["B-MySQL"] || mA["A-Redis"] == mA["B-MySQL"] {
		t.Fatalf("3-peer BG-301 collision did not converge deterministically: A=%v B=%v C=%v", mA, mB, mC)
	}
}

func TestM4SharedBackupBaselineNoDuplicateQuestionsAndRealBankFields(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "zh", testGoal1, 3)

	// Both peers start with the same backup question BG-001 (incl. real project roles/stacks & question card/roles)
	// plus A has an extra rebuilt question BG-002 and a job description.
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"projects":[{"id":"p1","name":"Proj","prefix":"P","roles":["backend"],"stacks":["Go"]}],"questions":[{"id":"BG-001","section":"八股","title":"Python GIL","roles":["backend"],"stacks":["Python"],"card":{"one_liner":"GIL"}},{"id":"BG-002","section":"八股","title":"Python 协程"}]}`))
	writeLibFile(t, a.eng.LibraryDir(), "data/job_descriptions.json", []byte(`[{"id":"jd-1","company":"字节","role":"后端","content":"Go/Python","createdAt":"2026-12-14T00:00:00Z","updatedAt":"2026-12-14T00:00:00Z"}]`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"projects":[{"id":"p1","name":"Proj","prefix":"P","roles":["backend"],"stacks":["Go"]}],"questions":[{"id":"BG-001","section":"八股","title":"Python GIL","roles":["backend"],"stacks":["Python"],"card":{"one_liner":"GIL"}}]}`))

	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A commit failed: %v", err)
	}
	if _, ok, err := b.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("B commit failed: %v", err)
	}
	syncAll(t, a, b)

	bankB := readBankDoc(t, b.eng.LibraryDir())
	if qs := bankB["questions"].([]any); len(qs) != 2 {
		t.Fatalf("expected 2 merged questions without duplication, got %d: %+v", len(qs), qs)
	}
	if _, err := os.Stat(filepath.Join(b.eng.LibraryDir(), "data", "job_descriptions.json")); err != nil {
		t.Fatalf("expected job_descriptions.json synced to B: %v", err)
	}
}

type rateLimitAfterObjectsRemote struct {
	syncengine.RemoteStore
	limit int
	seen  int
}

func (r *rateLimitAfterObjectsRemote) PutImmutable(ctx context.Context, p string, data []byte) (string, error) {
	if strings.Contains(p, "/objects/") {
		r.seen++
		if r.seen > r.limit {
			return "", &syncengine.RateLimitError{StatusCode: 429}
		}
	}
	return r.RemoteStore.PutImmutable(ctx, p, data)
}

func TestM4LargeLibraryScanPublishesDocsBeforeBlobRateLimit(t *testing.T) {
	baseRem := syncengine.NewMemoryRemote()
	limitedRem := &rateLimitAfterObjectsRemote{RemoteStore: baseRem, limit: 5}
	a := newPeerWithRemote(t, limitedRem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, baseRem, "devB", "zh", testGoal1, 3)

	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","title":"Python GIL"}]}`))
	writeLibFile(t, a.eng.LibraryDir(), "data/job_descriptions.json", []byte(`[{"id":"jd-1","company":"字节","role":"后端","content":"Go"}]`))
	for i := 0; i < 25; i++ {
		writeLibFile(t, a.eng.LibraryDir(), fmt.Sprintf("面经/原文/f-%02d.md", i), []byte(fmt.Sprintf("raw-%d", i)))
	}
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("large scan commit failed: %v", err)
	}
	// First sync hits 429 during blob upload, but pack 1 (bank + JD, 0 objects) MUST already be published!
	res, err := a.eng.SyncOnce(t.Context())
	if !errors.Is(err, syncengine.ErrRateLimited) || res.PushedTxs < 1 {
		t.Fatalf("expected docs tx pushed before 429 on blobs, got res=%+v err=%v", res, err)
	}
	if _, _, err := b.eng.Pull(t.Context()); err != nil {
		t.Fatalf("B pull failed: %v", err)
	}
	if qs := readBankDoc(t, b.eng.LibraryDir())["questions"].([]any); len(qs) != 1 {
		t.Fatalf("expected B to receive bank.json despite blob 429, got %d", len(qs))
	}
	if _, err := os.Stat(filepath.Join(b.eng.LibraryDir(), "data", "job_descriptions.json")); err != nil {
		t.Fatalf("expected B to receive JD despite blob 429: %v", err)
	}
}

func TestM4ManagerRunSyncPreservesLibraryValidationError(t *testing.T) {
	ctx := context.Background()
	syncFolder := t.TempDir()
	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataA, "zh", 3)
	mgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: &memSecretKV{},
	})
	if err != nil {
		t.Fatal(err)
	}
	defer mgr.Close()
	prev, err := mgr.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "pass-val-err"})
	if err != nil {
		t.Fatal(err)
	}
	autoOff := false
	if _, err := mgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prev.PreviewID, AutoSync: &autoOff}); err != nil {
		t.Fatal(err)
	}
	writeLibFile(t, libA, "data/bank.json", []byte(`{"schema_version":1,"projects":[{"id":"p1","name":"P","unknown_future_field":1}],"questions":[]}`))
	_, _ = mgr.RunSync(ctx)
	if st := mgr.Status(); st.LastError == "" {
		t.Fatalf("expected library validation error to remain visible in Status().LastError, got %+v", st)
	}
}

func TestM4ScanLibraryChangesSkipsWhenKeyRingLocked(t *testing.T) {
	ctx := context.Background()
	syncFolder := t.TempDir()
	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataA, "zh", 3)
	sec := &memSecretKV{}
	mgr1, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: sec,
	})
	if err != nil {
		t.Fatal(err)
	}
	prev, err := mgr1.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "pass-lock-test"})
	if err != nil {
		t.Fatal(err)
	}
	autoOff := false
	if _, err := mgr1.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prev.PreviewID, AutoSync: &autoOff}); err != nil {
		t.Fatal(err)
	}
	_ = mgr1.Close()

	// Re-open Manager without secrets (simulating locked keychain after rebuild) -> ScanLibraryChanges MUST NOT stage SHA256 objects!
	writeLibFile(t, libA, "项目文档/doc.md", []byte("secret markdown"))
	mgr2, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: &memSecretKV{},
	})
	if err != nil {
		t.Fatal(err)
	}
	defer mgr2.Close()
	committed, err := mgr2.ScanLibraryChanges(false)
	if err != nil || committed || mgr2.Status().PendingCount != 0 {
		t.Fatalf("expected locked ScanLibraryChanges to be a no-op, got committed=%v err=%v status=%+v", committed, err, mgr2.Status())
	}
}

func TestM4JoiningPeerPrewarmsLocalObjectsAndAppliesReadyTxsBefore429(t *testing.T) {
	baseRem := syncengine.NewMemoryRemote()
	kr, _, _, err := syncengine.CreateRepoCrypto("repo-m1", 1, "pass-join-prewarm")
	if err != nil {
		t.Fatal(err)
	}
	encA := syncengine.NewEncryptedRemote(baseRem, kr)
	a := newPeerWithRemote(t, encA, "devA", "zh", testGoal1, 3)

	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","title":"New Title"}]}`))
	writeLibFile(t, a.eng.LibraryDir(), "data/job_descriptions.json", []byte(`[{"id":"jd-1","company":"字节","role":"后端","content":"Go"}]`))
	for i := 0; i < 25; i++ {
		writeLibFile(t, a.eng.LibraryDir(), fmt.Sprintf("面经/原文/f-%02d.md", i), []byte(fmt.Sprintf("same-content-%d", i)))
	}
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A commit failed: %v", err)
	}
	if _, err := a.eng.SyncOnce(t.Context()); err != nil {
		t.Fatalf("A push failed: %v", err)
	}

	// Peer B already has 24 identical files on disk (from backup), plus an outdated bank.json.
	// Wrapping baseRem with a counter verifies B downloads ONLY the 1 missing file, NOT 25!
	telB := syncengine.NewTelemetryRemote(baseRem)
	encB := syncengine.NewEncryptedRemote(telB, kr)
	b := newPeerWithRemote(t, encB, "devB", "zh", testGoal1, 3)
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","title":"Old Title"}]}`))
	for i := 0; i < 24; i++ {
		writeLibFile(t, b.eng.LibraryDir(), fmt.Sprintf("面经/原文/f-%02d.md", i), []byte(fmt.Sprintf("same-content-%d", i)))
	}
	resB, err := b.eng.PullWithChangeSummary(t.Context())
	if err != nil {
		t.Fatalf("B pull failed: %v", err)
	}
	if resB.ObjectsDownloaded != 1 {
		t.Fatalf("expected B to reuse 24 local files and download only 1 missing object, got %d", resB.ObjectsDownloaded)
	}
	bankB := readBankDoc(t, b.eng.LibraryDir())
	qs := bankB["questions"].([]any)
	if len(qs) != 1 || qs[0].(map[string]any)["title"] != "New Title" {
		t.Fatalf("expected B bank replaced by A authoritative question, got %+v", qs)
	}
	// Subsequent scan on B MUST produce 0 ops (zero redundant re-upload!).
	if _, committed, err := b.eng.CommitLibraryScan(false); err != nil || committed {
		t.Fatalf("expected 0 diff on B after inheriting A bank, got committed=%v err=%v", committed, err)
	}
}

func TestM4CompanySeenInAndPersonalInterviewsConcurrentMerge(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "zh", testGoal1, 3)

	baseBank := `{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","seen_in":["2026-03-01 字节一面"]}]}`
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(baseBank))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A base commit failed: %v", err)
	}
	syncAll(t, a, b)

	// Device A imports Tencent source; Device B concurrently imports Tengyu + personal interview source on BG-001.
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","seen_in":["2026-03-01 字节一面","2026-04-01 腾讯后台一面"]}]}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","seen_in":["2026-03-01 字节一面","2026-04-02 腾娱一面","2026-05-01 一面"],"personal_seen_in":["2026-05-01 一面"]}],"personal_interviews":[{"id":"pi-tx","source_name":"2026-05-01 一面","company":"腾讯","items":[{"question_id":"BG-001","raw_question":"缓存穿透"}]}]}`))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A update commit failed: %v", err)
	}
	if _, ok, err := b.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("B update commit failed: %v", err)
	}

	syncAll(t, a, b)

	for name, dir := range map[string]string{"A": a.eng.LibraryDir(), "B": b.eng.LibraryDir()} {
		bank := readBankDoc(t, dir)
		q := bank["questions"].([]any)[0].(map[string]any)
		seen := q["seen_in"].([]any)
		pseen := q["personal_seen_in"].([]any)
		pis := bank["personal_interviews"].([]any)
		if len(seen) != 4 || len(pseen) != 1 || len(pis) != 1 {
			t.Fatalf("peer %s lost company sources after merge: seen=%v pseen=%v pis=%v", name, seen, pseen, pis)
		}
		if pis[0].(map[string]any)["company"] != "腾讯" {
			t.Fatalf("peer %s personal_interview company mismatch: %+v", name, pis[0])
		}
	}
}

func TestM4_FollowupFrequencyConcurrentMerge(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "zh", testGoal1, 3)

	baseBank := `{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","seen_in":["2026-03-01 字节一面"],"followups":[{"q":"空值缓存TTL怎么设？","a":"1-5分钟短TTL","seen_in":["2026-03-01 字节一面"]}]}]}`
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(baseBank))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A seed commit failed: %v", err)
	}
	syncAll(t, a, b)

	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","seen_in":["2026-03-01 字节一面","2026-04-01 美团一面"],"followups":[{"q":"空值缓存TTL怎么设？","a":"1-5分钟短TTL","seen_in":["2026-03-01 字节一面","2026-04-01 美团一面"]},{"q":"布隆过滤器如何删除？","a":"用布谷鸟或重建","seen_in":["2026-04-01 美团一面"]}]}]}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","seen_in":["2026-03-01 字节一面","2026-04-02 个人一面"],"personal_seen_in":["2026-04-02 个人一面"],"followups":[{"q":"空值缓存TTL怎么设？","a":"1-5分钟短TTL","seen_in":["2026-03-01 字节一面","2026-04-02 个人一面"],"personal_seen_in":["2026-04-02 个人一面"]}]}]}`))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A update failed: %v", err)
	}
	if _, ok, err := b.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("B update failed: %v", err)
	}
	syncAll(t, a, b)

	for name, dir := range map[string]string{"A": a.eng.LibraryDir(), "B": b.eng.LibraryDir()} {
		bank := readBankDoc(t, dir)
		q := bank["questions"].([]any)[0].(map[string]any)
		fups := q["followups"].([]any)
		if len(fups) != 2 {
			t.Fatalf("peer %s expected 2 followups, got %d: %+v", name, len(fups), fups)
		}
		f0 := fups[0].(map[string]any)
		if len(f0["seen_in"].([]any)) != 3 || len(f0["personal_seen_in"].([]any)) != 1 {
			t.Fatalf("peer %s followup[0] frequency merge lost sources: %+v", name, f0)
		}
	}
}

func TestM4_PracticeLinksConcurrentMerge(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "zh", testGoal1, 3)

	baseBank := `{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","practice_links":[{"kind":"project","entity_id":"p1","entity_name":"P1","content":"项目一落点"}]}]}`
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(baseBank))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A seed commit failed: %v", err)
	}
	syncAll(t, a, b)

	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","practice_links":[{"kind":"project","entity_id":"p1","entity_name":"P1","content":"项目一落点"},{"kind":"project","entity_id":"p2","entity_name":"P2","content":"项目二落点"}]}]}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{"schema_version":1,"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","practice_links":[{"kind":"project","entity_id":"p1","entity_name":"P1","content":"项目一落点"},{"kind":"experience","entity_id":"e1","entity_name":"E1","content":"实习落点"}]}]}`))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A update failed: %v", err)
	}
	if _, ok, err := b.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("B update failed: %v", err)
	}
	syncAll(t, a, b)

	for name, dir := range map[string]string{"A": a.eng.LibraryDir(), "B": b.eng.LibraryDir()} {
		bank := readBankDoc(t, dir)
		q := bank["questions"].([]any)[0].(map[string]any)
		pls := q["practice_links"].([]any)
		if len(pls) != 3 {
			t.Fatalf("peer %s expected 3 merged practice_links, got %d: %+v", name, len(pls), pls)
		}
	}
}
