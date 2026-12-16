package httpapi

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncengine"
)

func TestM5WebPWAMacEncryptedInterviewSyncAndNoDuplicateAIT16(t *testing.T) {
	davSrv, _ := newE2EMockDAV(t, "u5", "p5")
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	webSrv := httptest.NewServer(srv.Handler())
	defer webSrv.Close()

	// Seed minimal bank with 2 questions so Web interview endpoints can generate plans, sessions, and memorizations.
	writeTestFile(t, filepath.Join(store.LibraryDir(), "data", "bank.json"), []byte(`{
		"schema_version":1,"projects":[],"memorization_bank_ids":["BG-001","BG-002"],
		"questions":[
			{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透怎么处理？","answer":"空值+布隆过滤器"},
			{"id":"BG-002","section":"八股","topic":"MySQL","title":"MVCC原理是什么？","answer":"ReadView+UndoLog"}
		]
	}`))
	_, _ = e2eCall(t, http.MethodGet, webSrv.URL+"/api/workspace", nil)

	// Connect Web to encrypted WebDAV.
	connIn := syncengine.ConnectInput{
		Provider: "webdav", BaseURL: davSrv.URL, Username: "u5", Password: "p5",
		RemoteDir: "/w2o-m5/", Passphrase: "m5-strong-pass-1", DeviceName: "Web-M5",
	}
	_, prevRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/preview", connIn)
	var prevResp struct{ Preview syncengine.ConnectPreview `json:"preview"` }
	_ = json.Unmarshal(prevRaw, &prevResp)
	autoOff := false
	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/connect", syncengine.ConnectConfirm{
		PreviewID: prevResp.Preview.PreviewID, Strategy: "merge", AutoSync: &autoOff,
	}); c != http.StatusOK {
		t.Fatalf("web connect failed %d: %s", c, b)
	}

	sseCh, closeSSE := startSSEClient(t, webSrv.URL+"/api/events")
	defer closeSSE()
	waitSSE(t, sseCh, "connected")

	// 1. Web creates JD, starts bank session (+ plan), answers Q1, creates memorization, imports external receipt!
	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/interview/jds", map[string]any{
		"company": "示例科技", "role": "后端研发", "content": "熟悉 Go 和 Redis",
	}); c != http.StatusOK {
		t.Fatalf("create JD failed %d: %s", c, b)
	}
	if msg := waitSSE(t, sseCh, "data.changed"); !strings.Contains(msg.data, `"interview"`) {
		t.Fatalf("expected interview SSE event on JD create, got %s", msg.data)
	}

	c, startRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/interview/sessions", map[string]any{
		"role": "后端研发", "mode": "daily", "sections": []string{"八股"}, "total": 2, "savePlan": true,
	})
	if c != http.StatusOK {
		t.Fatalf("start bank session failed %d: %s", c, startRaw)
	}
	var startResp struct{ SessionID string `json:"sessionId"` }
	_ = json.Unmarshal(startRaw, &startResp)
	waitSSE(t, sseCh, "data.changed")

	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/interview/sessions/"+startResp.SessionID+"/answer", map[string]any{
		"disposition": "answered", "answerText": "Web端先回答第1题",
	}); c != http.StatusOK {
		t.Fatalf("answer bank session failed %d: %s", c, b)
	}
	waitSSE(t, sseCh, "data.changed")

	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/interview/memorizations", map[string]any{
		"role": "后端研发", "sections": []string{"八股"}, "total": 2,
	}); c != http.StatusOK {
		t.Fatalf("create memorization failed %d: %s", c, b)
	}
	waitSSE(t, sseCh, "data.changed")

	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/interview/external/import-receipt", map[string]any{
		"providerName": "ChatGPT", "company": "示例科技", "role": "后端研发", "roundTitle": "一面",
		"questionCount": 1, "topicsSummary": "八股",
		"rawText": "综合表现不错\n```json\n{\"overallScore\":86,\"summary\":\"思路清晰\",\"questions\":[{\"title\":\"缓存穿透\",\"score\":86,\"feedback\":\"很好\"}]}\n```",
	}); c != http.StatusOK {
		t.Fatalf("import receipt failed %d: %s", c, b)
	}
	waitSSE(t, sseCh, "data.changed")

	// T02: Updating coach-config.json (device_config) must NOT create a pending upload!
	if c, _ := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil); c != http.StatusOK {
		t.Fatalf("web sync run failed %d", c)
	}
	if c, b := e2eCall(t, http.MethodPut, webSrv.URL+"/api/interview/config", map[string]any{"pass_score": 70}); c != http.StatusOK {
		t.Fatalf("update coach config failed %d: %s", c, b)
	}
	_, runNoopRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil)
	var noopResp struct{ Result syncengine.SyncResult `json:"result"` }
	_ = json.Unmarshal(runNoopRaw, &noopResp)
	if noopResp.Result.PushedTxs != 0 {
		t.Fatalf("T02 violated: coach-config update pushed %d txs", noopResp.Result.PushedTxs)
	}

	// 2. Mac joins encrypted WebDAV -> receives JD, plan, active session, memorization, and external receipt!
	macData, macLib, macState := t.TempDir(), t.TempDir(), t.TempDir()
	writeTestFile(t, filepath.Join(macData, "workspace.json"), []byte(`{"version":2,"language":"en","tasks":[]}`))
	macMgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: macData, LibraryDir: macLib, StateDir: macState, Secrets: &e2eMemKV{m: map[string]string{}}, ForSwift: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	defer macMgr.Close()
	ctx := context.Background()
	macIn := connIn
	macIn.DeviceName = "Mac-M5"
	macPrev, err := macMgr.PreviewConnect(ctx, macIn)
	if err != nil {
		t.Fatalf("mac preview: %v", err)
	}
	if _, err := macMgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: macPrev.PreviewID, Strategy: "replace_local", AutoSync: &autoOff}); err != nil {
		t.Fatalf("mac connect: %v", err)
	}

	// Verify Mac received the active session and resumes + finishes it with score=91!
	macSessPath := filepath.Join(macLib, "练习记录", "sessions", startResp.SessionID+".json")
	rawSess, err := os.ReadFile(macSessPath)
	if err != nil {
		t.Fatalf("mac missing synced active session: %v", err)
	}
	var sess map[string]any
	_ = json.Unmarshal(rawSess, &sess)
	evs := sess["events"].([]any)
	evs[0].(map[string]any)["score"] = 91
	evs[0].(map[string]any)["feedback"] = "Mac评分完成"
	evs[0].(map[string]any)["graded_at"] = "2026-12-14T03:00:00Z"
	sess["status"] = "finished"
	sess["finished_at"] = "2026-12-14T03:01:00Z"
	sess["summary"] = "Mac端完成复盘"
	updatedBytes, _ := json.MarshalIndent(sess, "", "  ")
	writeTestFile(t, macSessPath, updatedBytes)
	if _, err := macMgr.RunSync(ctx); err != nil {
		t.Fatalf("mac sync finish failed: %v", err)
	}

	// 3. Web pulls Mac's finished + graded session -> SSE notifies PWA with "interview" scope,
	// and attempting to finish again with gradeWithAI=true is rejected (NO duplicate AI call!).
	c, pullRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil)
	if c != http.StatusOK {
		t.Fatalf("web pull failed %d: %s", c, pullRaw)
	}
	var pullResp struct{ Result syncengine.SyncResult `json:"result"` }
	_ = json.Unmarshal(pullRaw, &pullResp)
	if !pullResp.Result.InterviewChanged {
		t.Fatalf("expected InterviewChanged=true on web pull, got %+v", pullResp.Result)
	}
	if msg := waitSSE(t, sseCh, "data.changed"); !strings.Contains(msg.data, `"interview"`) {
		t.Fatalf("expected interview SSE event after remote pull, got %s", msg.data)
	}
	if c, _ := e2eCall(t, http.MethodPost, webSrv.URL+"/api/interview/sessions/"+startResp.SessionID+"/finish", map[string]any{
		"gradeWithAI": true,
	}); c != http.StatusBadRequest {
		t.Fatalf("T16 violated: finishing already-finished synced session should return 400 (no duplicate AI), got %d", c)
	}
}
