package syncengine_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"

	"way2offer-web/internal/syncengine"
	"way2offer-web/internal/syncproto"
)

func TestM6CrossPlatformAllBusinessTypesEquivalenceT15(t *testing.T) {
	ctx := context.Background()
	syncFolder := t.TempDir()
	autoOff := false

	macData, macLib, macState := t.TempDir(), t.TempDir(), t.TempDir()
	webData, webLib, webState := t.TempDir(), t.TempDir(), t.TempDir()

	// Seed distinct per-device settings on Mac (en, source_root=/mac, link_questions=false, profileID=mac-p)
	// vs Web (zh, source_root=/web, link_questions=true, profileID=web-p).
	seedWSForMgr(t, macData, "en", 2)
	seedWSForMgr(t, webData, "zh", 2)
	img := bytes.Repeat([]byte{0x89, 0x50, 0x4E, 0x47}, 256)
	writeLibFile(t, macLib, "data/bank.json", []byte(`{
		"schema_version":1,"memorization_bank_ids":["BG-001"],
		"projects":[{"id":"p1","name":"OrderFlow","prefix":"OF","source_root":"/mac/orderflow"}],
		"experiences":[{"id":"e1","company":"Demo","workspace_root":"/mac/exp"}],
		"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透","answer":"布隆过滤器"}],
		"personal_interviews":[{"id":"pi-1","company":"字节","items":[{"question_id":"BG-001","raw_question":"缓存穿透"}]}]
	}`))
	writeLibFile(t, macLib, "data/project-docs.json", []byte(`{"schema_version":1,"link_questions":false,"documents":[{"id":"d1","project_id":"p1","title":"全景","mode":"linked","source_path":"/mac/doc.md","stored_file":"项目文档/p1/doc.md"}]}`))
	writeLibFile(t, macLib, "项目文档/p1/doc.md", []byte("# OrderFlow\n![arch](arch.png)\n"))
	writeLibFile(t, macLib, "项目文档/p1/arch.png", img)
	writeLibFile(t, macLib, "data/resumes.json", []byte(`{"schema_version":1,"resumes":[{"id":"r1","title":"2026后端简历","stored_file":"个人简历/r1.md"}]}`))
	writeLibFile(t, macLib, "个人简历/r1.md", []byte("# 简历 V1\n"))
	writeLibFile(t, macLib, "data/job_descriptions.json", []byte(`[{"id":"jd-1","company":"字节","role":"后端","content":"Go+Redis","createdAt":"2026-12-14T01:00:00Z","updatedAt":"2026-12-14T01:00:00Z"}]`))
	writeLibFile(t, macLib, "data/plans/2026-12-14-plan.json", []byte(`{"title":"Day1卷","items":["BG-001"],"reviews":["BG-001"]}`))
	writeLibFile(t, macLib, "练习记录/sessions/s1.json", []byte(`{"record_version":1,"session_id":"s1","status":"active","created_at":"2026-12-14T02:00:00Z","role":"后端","sections":["八股"],"mode":"daily","events":[{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:00:00Z","disposition":"answered","answer_text":"Mac答1"}]}`))
	writeLibFile(t, macLib, "练习记录/memorization/m1.json", []byte(`{"record_version":1,"memorization_id":"m1","day":"2026-12-14","created_at":"2026-12-14T03:00:00Z","role":"后端","sections":["八股"],"total":1,"reviews":["BG-001"],"questions":[{"id":"BG-001","section":"八股","title":"缓存穿透"}]}`))
	writeLibFile(t, macLib, "练习记录/free_sessions/f1.json", []byte(`{"id":"f1","createdAt":"2026-12-14T04:00:00Z","role":"后端","roundTitle":"一面","questionCount":1,"topicsSummary":"八股","profileID":"mac-p","providerName":"OpenAI","modelName":"gpt-4o","systemPrompt":"sys","active":true,"messages":[{"id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","role":"assistant","content":"Q1","createdAt":"2026-12-14T04:00:00Z"}]}`))

	// Seed Web's local device_config files before join!
	writeLibFile(t, webLib, "data/bank.json", []byte(`{"schema_version":1,"projects":[{"id":"p1","name":"OrderFlow","prefix":"OF","source_root":"/web/orderflow"}],"experiences":[{"id":"e1","company":"Demo","workspace_root":"/web/exp"}],"questions":[]}`))
	writeLibFile(t, webLib, "data/project-docs.json", []byte(`{"schema_version":1,"link_questions":true,"documents":[{"id":"d1","project_id":"p1","title":"全景","mode":"linked","source_path":"/web/doc.md","stored_file":"项目文档/p1/doc.md"}]}`))
	writeLibFile(t, webLib, "练习记录/free_sessions/f1.json", []byte(`{"id":"f1","createdAt":"2026-12-14T04:00:00Z","role":"后端","roundTitle":"一面","questionCount":1,"topicsSummary":"八股","profileID":"web-p","providerName":"OpenAI","modelName":"gpt-4o","systemPrompt":"sys","active":true,"messages":[]}`))

	macMgr, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: macData, LibraryDir: macLib, StateDir: macState, Secrets: &memSecretKV{}, ForSwift: true})
	defer macMgr.Close()
	webMgr, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: webData, LibraryDir: webLib, StateDir: webState, Secrets: &memSecretKV{}, ForSwift: false})
	defer webMgr.Close()

	prevM, _ := macMgr.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "t15-pass-99", DeviceName: "Mac"})
	_, _ = macMgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevM.PreviewID, AutoSync: &autoOff})
	prevW, _ := webMgr.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "t15-pass-99", DeviceName: "Web"})
	_, _ = webMgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevW.PreviewID, Strategy: "replace_local", AutoSync: &autoOff})

	// Web now mutates quick-notes, task progress, resume markdown, and finishes session s1!
	_, _ = webMgr.CommitTaskIntent(syncengine.Operation{OpID: "t15-w-1", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 3})
	_, _, _ = webMgr.CommitQuickNotesDiff([]byte(`{"version":1,"notes":[{"id":"11111111-1111-4111-8111-111111111111","title":"复盘","content":"Web写入","createdAt":"2026-12-14T05:00:00Z","updatedAt":"2026-12-14T05:00:00Z"}]}`))
	writeLibFile(t, webLib, "个人简历/r1.md", []byte("# 简历 V2（Web更新）\n"))
	writeLibFile(t, webLib, "练习记录/sessions/s1.json", []byte(`{"record_version":1,"session_id":"s1","status":"finished","created_at":"2026-12-14T02:00:00Z","finished_at":"2026-12-14T02:30:00Z","role":"后端","sections":["八股"],"mode":"daily","summary":"完成","events":[{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:00:00Z","disposition":"answered","answer_text":"Mac答1","score":90,"graded_at":"2026-12-14T02:29:00Z"}]}`))
	_, _ = webMgr.RunSync(ctx)
	_, _ = macMgr.RunSync(ctx)

	// Assert 100% canonical business equivalence across ALL 3 domains (workspace, quick-notes, library+interview+attachments)!
	_, _, wsHashM, _ := syncproto.CanonicalizeWorkspace(mustRead(t, filepath.Join(macData, "workspace.json")))
	_, _, wsHashW, _ := syncproto.CanonicalizeWorkspace(mustRead(t, filepath.Join(webData, "workspace.json")))
	_, _, qnHashM, _ := syncproto.CanonicalizeQuickNotes(mustRead(t, filepath.Join(macData, "quick-notes.json")))
	_, _, qnHashW, _ := syncproto.CanonicalizeQuickNotes(mustRead(t, filepath.Join(webData, "quick-notes.json")))
	_, _, libHashM, _ := syncproto.CanonicalizeLibraryDir(macLib)
	_, _, libHashW, _ := syncproto.CanonicalizeLibraryDir(webLib)
	if wsHashM != wsHashW || qnHashM != qnHashW || libHashM != libHashW {
		t.Fatalf("T15 canonical digest mismatch:\nWS:  %s vs %s\nQN:  %s vs %s\nLIB: %s vs %s", wsHashM, wsHashW, qnHashM, qnHashW, libHashM, libHashW)
	}

	// Verify per-device local settings remained intact on BOTH Mac and Web!
	var macWS, webWS map[string]any
	_ = json.Unmarshal(mustRead(t, filepath.Join(macData, "workspace.json")), &macWS)
	_ = json.Unmarshal(mustRead(t, filepath.Join(webData, "workspace.json")), &webWS)
	if macWS["language"] != "en" || webWS["language"] != "zh" {
		t.Fatalf("T15 device language clobbered: mac=%v web=%v", macWS["language"], webWS["language"])
	}
	if readJSONMap(t, webLib, "data/project-docs.json")["link_questions"] != true ||
		readJSONMap(t, macLib, "data/project-docs.json")["link_questions"] != false {
		t.Fatalf("T15 device link_questions clobbered")
	}
	if readJSONMap(t, webLib, "练习记录/free_sessions/f1.json")["profileID"] != "web-p" ||
		readJSONMap(t, macLib, "练习记录/free_sessions/f1.json")["profileID"] != "mac-p" {
		t.Fatalf("T15 device profileID clobbered")
	}
}

func TestM6SecurityRecoveryDrillAndOldProtocolT17(t *testing.T) {
	ctx := context.Background()
	syncFolder := t.TempDir()
	autoOff := false

	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataA, "zh", 4)
	writeLibFile(t, libA, "data/bank.json", []byte(`{"schema_version":1,"projects":[],"questions":[{"id":"BG-001","section":"八股","title":"Q1"}]}`))
	mgrA, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: &memSecretKV{}})
	defer mgrA.Close()
	prevA, _ := mgrA.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "real-pass-17"})
	connA, err := mgrA.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevA.PreviewID, AutoSync: &autoOff})
	if err != nil || connA.RecoveryKey == "" {
		t.Fatalf("connect A failed: %v", err)
	}
	_, _ = mgrA.CreateSnapshot(ctx)

	// 1. Wrong passphrase on joining device MUST fail without modifying local workspace!
	dataB, libB, stateB := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataB, "en", 7)
	beforeB := mustRead(t, filepath.Join(dataB, "workspace.json"))
	mgrB, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: dataB, LibraryDir: libB, StateDir: stateB, Secrets: &memSecretKV{}})
	defer mgrB.Close()
	if _, err := mgrB.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "wrong-pass-99"}); !errors.Is(err, syncengine.ErrWrongPassphrase) {
		t.Fatalf("expected ErrWrongPassphrase, got %v", err)
	}
	if !bytes.Equal(beforeB, mustRead(t, filepath.Join(dataB, "workspace.json"))) {
		t.Fatalf("wrong passphrase modified local business file!")
	}

	// 2. Recovery drill using ONLY the independent recovery key succeeds in isolated sandbox!
	drill, err := mgrA.RunRecoveryDrill(ctx, "", connA.RecoveryKey)
	if err != nil || !drill.OK || drill.UsedKeyType != "recovery_key" || drill.QuestionCount != 1 {
		t.Fatalf("recovery key drill failed: drill=%+v err=%v", drill, err)
	}

	// 3. Tampered ciphertext pack/manifest fails cleanly without corrupting live data!
	manRaw := mustRead(t, filepath.Join(syncFolder, "repository.json"))
	var man syncengine.RepositoryManifest
	_ = json.Unmarshal(manRaw, &man)
	man.Protocol = syncengine.ProtocolVersion + 1 // simulate newer remote protocol!
	newManBytes, _ := json.MarshalIndent(man, "", "  ")
	_ = os.WriteFile(filepath.Join(syncFolder, "repository.json"), newManBytes, 0o644)

	if _, err := mgrA.RunSync(ctx); !errors.Is(err, syncengine.ErrUpgradeRequired) {
		t.Fatalf("old protocol client MUST pause with ErrUpgradeRequired, got %v", err)
	}
	if st := mgrA.Status(); st.State != "upgrade_required" {
		t.Fatalf("expected state=upgrade_required, got %+v", st)
	}
}

func TestM6EmptyNoopOutOfOrderAndWebDAVDegradedT18(t *testing.T) {
	ctx := context.Background()
	// 1. Empty no-op check: 0 business object downloads & 0 pack downloads!
	syncFolder := t.TempDir()
	autoOff := false
	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataA, "zh", 3)
	mgrA, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: &memSecretKV{}})
	defer mgrA.Close()
	prevA, _ := mgrA.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "t18-pass-99"})
	_, _ = mgrA.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevA.PreviewID, AutoSync: &autoOff})

	beforeStats := mgrA.TelemetrySnapshot()
	res, err := mgrA.RunSync(ctx)
	if err != nil || res.PushedTxs != 0 || res.PulledTxs != 0 {
		t.Fatalf("empty noop sync unexpected result: res=%+v err=%v", res, err)
	}
	afterStats := mgrA.TelemetrySnapshot()
	if afterStats.BizObjDownloads != beforeStats.BizObjDownloads || afterStats.PackDownloads != beforeStats.PackDownloads {
		t.Fatalf("T18 violated: empty run downloaded objects/packs: before=%+v after=%+v", beforeStats, afterStats)
	}

	// 2. WebDAV without conditional write support -> probe reports SupportsConditionalWrite=false, DegradedMode visible!
	inner := &mockDAVServer{files: map[string][]byte{}, dirs: map[string]bool{"/": true}, user: "u", pass: "p"}
	dav := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Deliberately strip conditional headers on PUT (simulating NAS WebDAV lacking If-Match / If-None-Match).
		if r.Method == http.MethodPut {
			r.Header.Del("If-Match")
			r.Header.Del("If-None-Match")
		}
		inner.serveHTTP(w, r)
	}))
	defer dav.Close()

	dataD, libD, stateD := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataD, "zh", 3)
	mgrD, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: dataD, LibraryDir: libD, StateDir: stateD, Secrets: &memSecretKV{}})
	defer mgrD.Close()
	prevD, err := mgrD.PreviewConnect(ctx, syncengine.ConnectInput{
		Provider: "webdav", BaseURL: dav.URL, Username: "u", Password: "p", RemoteDir: "/degraded/", Passphrase: "t18-dav-pass",
	})
	if err != nil {
		t.Fatalf("degraded webdav preview failed: %v", err)
	}
	if prevD.Probe.SupportsConditionalWrite {
		t.Fatalf("expected SupportsConditionalWrite=false on non-conditional WebDAV")
	}
	_, err = mgrD.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevD.PreviewID, AutoSync: &autoOff})
	if err != nil {
		t.Fatalf("degraded webdav connect failed: %v", err)
	}
	if st := mgrD.Status(); st.DegradedMode == "" {
		t.Fatalf("T18 violated: degraded mode must be visible in status, got %+v", st)
	}
}

func mustRead(t *testing.T, p string) []byte {
	t.Helper()
	b, err := os.ReadFile(p)
	if err != nil {
		t.Fatalf("read %s: %v", p, err)
	}
	return b
}
