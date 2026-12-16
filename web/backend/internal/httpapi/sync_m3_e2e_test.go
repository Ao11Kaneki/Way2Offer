package httpapi

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncengine"
	"way2offer-web/internal/syncproto"
)

func TestM3CrossDeviceWorkspaceQuickNotesSSEAndConflictWorkbench(t *testing.T) {
	davSrv, _ := newE2EMockDAV(t, "u3", "p3")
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

	// Initialize workspace & connect Web to encrypted WebDAV.
	_, _ = e2eCall(t, http.MethodGet, webSrv.URL+"/api/workspace", nil)
	connIn := syncengine.ConnectInput{
		Provider: "webdav", BaseURL: davSrv.URL, Username: "u3", Password: "p3",
		RemoteDir: "/w2o-m3/", Passphrase: "m3-strong-pass-1", DeviceName: "Web-M3",
	}
	_, prevRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/preview", connIn)
	var prevResp struct{ Preview syncengine.ConnectPreview `json:"preview"` }
	_ = json.Unmarshal(prevRaw, &prevResp)
	autoOff := false
	code, raw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/connect", syncengine.ConnectConfirm{
		PreviewID: prevResp.Preview.PreviewID, Strategy: "merge", AutoSync: &autoOff,
	})
	if code != http.StatusOK {
		t.Fatalf("web connect failed %d: %s", code, raw)
	}

	// Mac joins repo keeping language="en".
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
	macIn.DeviceName = "Mac-M3"
	macPrev, err := macMgr.PreviewConnect(ctx, macIn)
	if err != nil {
		t.Fatalf("mac preview: %v", err)
	}
	if _, err := macMgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: macPrev.PreviewID, Strategy: "replace_local", AutoSync: &autoOff}); err != nil {
		t.Fatalf("mac connect: %v", err)
	}

	// 1. Web mutates full workspace entities (Category, Phase, Task, Leave, Rest, Goal) -> syncs to Mac!
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/categories", map[string]any{"name": "系统设计"})
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/phases", map[string]any{"name": "M3阶段"})
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/tasks", map[string]any{
		"title": "设计题", "unit": "count", "countUnit": "题", "target": 5, "daily": true, "completionRequired": true,
	})
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/leaves", map[string]any{
		"startDay": "2026-12-20", "days": 1, "reason": "面试", "carryForward": true,
	})
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/rest", map[string]any{"startDay": "2026-12-22", "days": 1})
	_, gRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/goals", map[string]any{"title": "二轮目标"})
	var gResp struct{ Workspace WorkspaceSnapshot `json:"workspace"` }
	_ = json.Unmarshal(gRaw, &gResp)
	firstGoalID := gResp.Workspace.Goals[0].ID

	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil); c != http.StatusOK {
		t.Fatalf("web push workspace failed %d: %s", c, b)
	}
	if _, err := macMgr.RunSync(ctx); err != nil {
		t.Fatalf("mac pull workspace: %v", err)
	}
	macWSBytes, _ := os.ReadFile(filepath.Join(macData, "workspace.json"))
	var macWS map[string]any
	_ = json.Unmarshal(macWSBytes, &macWS)
	if macWS["language"] != "en" || len(macWS["goals"].([]any)) != 2 {
		t.Fatalf("mac workspace did not sync cleanly or clobbered lang: lang=%v goals=%d", macWS["language"], len(macWS["goals"].([]any)))
	}

	// 2. T02: Switching selected goal on Web queues ZERO pending ops!
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/goals/"+firstGoalID+"/select", nil)
	_, stRaw := e2eCall(t, http.MethodGet, webSrv.URL+"/api/sync/status", nil)
	var stResp struct{ Status syncengine.SyncStatus `json:"status"` }
	_ = json.Unmarshal(stRaw, &stResp)
	if stResp.Status.PendingCount != 0 {
		t.Fatalf("T02 violated: selecting goal created %d pending ops", stResp.Status.PendingCount)
	}

	// 3. QuickNotes + SSE quick_notes + overlapping conflict + 409 stale digest + HTTP resolve!
	sseCh, closeSSE := startSSEClient(t, webSrv.URL+"/api/events")
	defer closeSSE()
	waitSSE(t, sseCh, "connected")

	_, qnRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/quick-notes", map[string]any{
		"title": "面经速记", "content": "P1\nP2\nP3", "dayKey": "2026-12-14",
	})
	var qnResp struct{ Note struct{ ID string `json:"id"` } `json:"note"` }
	_ = json.Unmarshal(qnRaw, &qnResp)
	noteID := qnResp.Note.ID
	if msg := waitSSE(t, sseCh, "data.changed"); !strings.Contains(msg.data, `"quick_notes"`) {
		t.Fatalf("expected quick_notes SSE event, got %s", msg.data)
	}
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil)
	_, _ = macMgr.RunSync(ctx)

	// Overlapping edit on Web & Mac -> conflict workbench!
	_, _ = e2eCall(t, http.MethodPatch, webSrv.URL+"/api/quick-notes/"+noteID, map[string]any{"content": "P1\nWeb-P2\nP3"})
	waitSSE(t, sseCh, "data.changed")
	macQNRaw, _ := os.ReadFile(filepath.Join(macData, "quick-notes.json"))
	macQNEdited := strings.Replace(string(macQNRaw), "P1\\nP2\\nP3", "P1\\nMac-P2\\nP3", 1)
	if _, committed, err := macMgr.CommitQuickNotesDiff([]byte(macQNEdited)); err != nil || !committed {
		t.Fatalf("mac quicknotes diff failed: committed=%v err=%v", committed, err)
	}
	_, _ = macMgr.RunSync(ctx)
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil)
	waitSSE(t, sseCh, "data.changed")

	_, cRaw := e2eCall(t, http.MethodGet, webSrv.URL+"/api/sync/conflicts", nil)
	var cResp struct{ Conflicts []syncengine.ConflictRow `json:"conflicts"` }
	_ = json.Unmarshal(cRaw, &cResp)
	if len(cResp.Conflicts) != 1 {
		t.Fatalf("expected 1 quick_note conflict, got %+v", cResp.Conflicts)
	}
	cid := cResp.Conflicts[0].ConflictID
	resolveURL := webSrv.URL + "/api/sync/conflicts/" + url.PathEscape(cid) + "/resolve"
	if code, _ := e2eCall(t, http.MethodPost, resolveURL, map[string]any{
		"conflictID": cid, "expectedVariantsDigest": "stale-digest", "chosenFields": map[string]any{"content": "x"},
	}); code != http.StatusConflict {
		t.Fatalf("expected 409 CONFLICT_STALE on stale digest, got %d", code)
	}
	digest := syncproto.SHA256Hex([]byte(cResp.Conflicts[0].Variants))
	if code, body := e2eCall(t, http.MethodPost, resolveURL, map[string]any{
		"conflictID": cid, "expectedVariantsDigest": digest, "chosenFields": map[string]any{"content": "P1\nResolved-P2\nP3"},
	}); code != http.StatusOK {
		t.Fatalf("resolve conflict failed %d: %s", code, body)
	}
	_, _ = e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil)
	_, _ = macMgr.RunSync(ctx)
	macQNFinal, _ := os.ReadFile(filepath.Join(macData, "quick-notes.json"))
	if !strings.Contains(string(macQNFinal), "Resolved-P2") {
		t.Fatalf("resolved quicknote did not propagate to Mac: %s", string(macQNFinal))
	}
}
