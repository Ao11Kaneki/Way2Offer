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
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncengine"
)

func readMacTaskCompleted(t *testing.T, dataDir, taskID string) (int, string) {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join(dataDir, "workspace.json"))
	if err != nil {
		t.Fatalf("read mac workspace: %v", err)
	}
	var doc struct {
		Language string `json:"language"`
		Tasks    []struct {
			ID        string `json:"id"`
			Completed int    `json:"completed"`
		} `json:"tasks"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatalf("decode mac workspace: %v", err)
	}
	for _, tk := range doc.Tasks {
		if strings.EqualFold(tk.ID, taskID) {
			return tk.Completed, doc.Language
		}
	}
	t.Fatalf("task %s not found in mac workspace", taskID)
	return 0, ""
}

func TestM2CrossDeviceWebPWAMacAndOfflineRetry(t *testing.T) {
	davSrv, dav := newE2EMockDAV(t, "u1", "p1")
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()

	// 1. Unauthenticated non-loopback sync admin MUST be rejected (403).
	badReq := httptest.NewRequest(http.MethodPost, "/api/sync/test", strings.NewReader(`{}`))
	badReq.RemoteAddr = "203.0.113.10:12345"
	badRec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(badRec, badReq)
	if badRec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for non-loopback open-mode sync admin, got %d", badRec.Code)
	}

	webSrv := httptest.NewServer(srv.Handler())
	defer webSrv.Close()

	// 2. Create task on Web & subscribe PWA SSE client.
	code, raw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/tasks", map[string]any{
		"title": "算法刷题", "unit": "count", "countUnit": "题", "target": 10, "daily": true, "completionRequired": true,
	})
	if code != http.StatusOK {
		t.Fatalf("add task failed %d: %s", code, raw)
	}
	var addResp struct {
		Workspace WorkspaceSnapshot `json:"workspace"`
		Revision  string            `json:"revision"`
	}
	_ = json.Unmarshal(raw, &addResp)
	taskID := addResp.Workspace.Tasks[0].ID
	goalID := strings.ToLower(*addResp.Workspace.SelectedGoalID)
	initialRev := addResp.Revision

	sseCh, closeSSE := startSSEClient(t, webSrv.URL+"/api/events")
	defer closeSSE()
	waitSSE(t, sseCh, "connected")

	// 3. Web connects encrypted WebDAV repo (init_empty) & gets recovery key.
	connIn := syncengine.ConnectInput{
		Provider: "webdav", BaseURL: davSrv.URL, Username: "u1", Password: "p1",
		RemoteDir: "/w2o-e2e/", Passphrase: "e2e-strong-pass-1", DeviceName: "Web-Node",
	}
	code, raw = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/preview", connIn)
	if code != http.StatusOK {
		t.Fatalf("web preview failed %d: %s", code, raw)
	}
	var prevResp struct{ Preview syncengine.ConnectPreview `json:"preview"` }
	_ = json.Unmarshal(raw, &prevResp)
	autoOn := true
	code, raw = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/connect", syncengine.ConnectConfirm{
		PreviewID: prevResp.Preview.PreviewID, Strategy: "merge", AutoSync: &autoOn,
	})
	if code != http.StatusOK {
		t.Fatalf("web connect failed %d: %s", code, raw)
	}
	var connResp syncengine.ConnectResult
	_ = json.Unmarshal(raw, &connResp)
	if connResp.RecoveryKey == "" {
		t.Fatalf("expected non-empty recovery key on init_empty")
	}
	waitSSE(t, sseCh, "data.changed")

	// 4. Mac joins same encrypted WebDAV repo while keeping language="en".
	macData, macState := t.TempDir(), t.TempDir()
	_ = os.WriteFile(filepath.Join(macData, "workspace.json"), []byte(`{"version":2,"language":"en","tasks":[]}`), 0o600)
	macMgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: macData, StateDir: macState, Secrets: &e2eMemKV{m: map[string]string{}}, ForSwift: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	defer macMgr.Close()
	ctx := context.Background()
	macIn := connIn
	macIn.DeviceName = "Mac-Node"
	macPrev, err := macMgr.PreviewConnect(ctx, macIn)
	if err != nil {
		t.Fatalf("mac preview: %v", err)
	}
	if _, err := macMgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: macPrev.PreviewID, Strategy: "replace_local"}); err != nil {
		t.Fatalf("mac connect: %v", err)
	}

	// 5. Web updates progress (+1 then +2) -> PWA SSE + /api/changes + Mac pull!
	code, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/tasks/"+taskID+"/increment", map[string]any{"opID": "web-op-1"})
	if code != http.StatusOK {
		t.Fatalf("increment failed: %d", code)
	}
	waitSSE(t, sseCh, "data.changed")
	code, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/tasks/"+taskID+"/progress", map[string]any{
		"intent": "add", "delta": 2, "opID": "web-op-2",
	})
	if code != http.StatusOK {
		t.Fatalf("add progress failed: %d", code)
	}
	waitSSE(t, sseCh, "data.changed")
	code, raw = e2eCall(t, http.MethodGet, webSrv.URL+"/api/changes?after="+initialRev, nil)
	if code != http.StatusOK || !strings.Contains(string(raw), `"tasks"`) {
		t.Fatalf("expected /api/changes to include tasks change: code=%d body=%s", code, raw)
	}
	if code, raw = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil); code != http.StatusOK {
		t.Fatalf("web sync run failed %d: %s", code, raw)
	}
	if _, err := macMgr.RunSync(ctx); err != nil {
		t.Fatalf("mac sync run: %v", err)
	}
	if comp, lang := readMacTaskCompleted(t, macData, taskID); comp != 3 || lang != "en" {
		t.Fatalf("expected mac completed=3 lang=en, got %d %q", comp, lang)
	}

	// 6. Offline disconnect & retry: Web +2, Mac +4 while WebDAV is down -> converge to 9 & notify PWA SSE!
	dav.setOffline(true)
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/tasks/"+taskID+"/progress", map[string]any{"intent": "add", "delta": 2, "opID": "web-off-1"})
	waitSSE(t, sseCh, "data.changed")
	if code, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil); code != http.StatusServiceUnavailable {
		t.Fatalf("expected 503 while WebDAV offline, got %d", code)
	}
	loc, _ := time.LoadLocation("Asia/Shanghai")
	if _, err := macMgr.CommitTaskIntent(syncengine.Operation{
		OpID: "mac-off-1", Kind: syncengine.OpTaskProgressAdd, GoalID: goalID,
		UID: strings.ToLower(taskID), Day: quota.DayKey(time.Now(), loc), TimeZone: "Asia/Shanghai", Delta: 4,
	}); err != nil {
		t.Fatalf("mac offline commit: %v", err)
	}
	if _, err := macMgr.RunSync(ctx); err == nil {
		t.Fatalf("expected mac sync error while offline")
	}

	dav.setOffline(false)
	if _, err := macMgr.RunSync(ctx); err != nil {
		t.Fatalf("mac retry sync: %v", err)
	}
	if code, raw = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil); code != http.StatusOK {
		t.Fatalf("web retry sync failed %d: %s", code, raw)
	}
	// Mac's remote change MUST fire PWA SSE data.changed!
	waitSSE(t, sseCh, "data.changed")
	if _, err := macMgr.RunSync(ctx); err != nil {
		t.Fatalf("mac final pull: %v", err)
	}
	_, raw = e2eCall(t, http.MethodGet, webSrv.URL+"/api/workspace", nil)
	var finalWS struct{ Workspace WorkspaceSnapshot `json:"workspace"` }
	_ = json.Unmarshal(raw, &finalWS)
	webComp := finalWS.Workspace.Tasks[0].Completed
	macComp, macLang := readMacTaskCompleted(t, macData, taskID)
	if webComp != 9 || macComp != 9 || macLang != "en" {
		t.Fatalf("convergence failed after offline retry: web=%d mac=%d macLang=%q want 9/9/en", webComp, macComp, macLang)
	}
}
