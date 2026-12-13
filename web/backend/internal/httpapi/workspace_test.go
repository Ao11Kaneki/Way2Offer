package httpapi

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"way2offer-web/internal/storage"
)

func doJSON(t *testing.T, srv *Server, method, path, body string) WorkspaceSnapshot {
	t.Helper()
	var buf *bytes.Buffer
	if body == "" {
		buf = bytes.NewBuffer(nil)
	} else {
		buf = bytes.NewBufferString(body)
	}
	req := httptest.NewRequest(method, path, buf)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Client-TZ", "Asia/Shanghai")
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("%s %s failed: status=%d body=%s", method, path, rec.Code, rec.Body.String())
	}
	var resp struct {
		Workspace WorkspaceSnapshot `json:"workspace"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("unmarshal response for %s %s: %v", method, path, err)
	}
	return resp.Workspace
}

func TestWorkspaceEndToEndFlow(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	ws := doJSON(t, srv, http.MethodGet, "/api/workspace", "")
	if len(ws.Goals) != 1 || ws.SelectedGoalID == nil {
		t.Fatalf("expected auto-created default goal, got %+v", ws.Goals)
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/categories", `{"name":"算法"}`)
	if len(ws.Categories) != 1 {
		t.Fatalf("expected 1 category")
	}
	catID := ws.Categories[0].ID

	ws = doJSON(t, srv, http.MethodPost, "/api/phases", `{"name":"基础阶段","note":"每天保底"}`)
	if len(ws.Phases) != 1 || ws.ActivePhaseID == nil {
		t.Fatalf("expected 1 active phase")
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/tasks",
		`{"title":"LeetCode 刷题","categoryID":"`+catID+`","unit":"count","countUnit":"道","target":2,"goalTarget":4,"daily":true,"completionRequired":true}`)
	if len(ws.Tasks) != 1 || ws.BaselineTotal != 1 || ws.BaselineDone != 0 {
		t.Fatalf("unexpected tasks/baseline after add: len=%d base=%d/%d", len(ws.Tasks), ws.BaselineDone, ws.BaselineTotal)
	}
	taskID := ws.Tasks[0].ID

	// Increment twice -> meets baseline (2/2), then set to 4 -> meets goal (excellent)
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/increment", "")
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/increment", "")
	if !ws.Tasks[0].IsDone || ws.BaselineDone != 1 || ws.TodayStatus != "complete" {
		t.Fatalf("expected complete at 2/2, got done=%v status=%s", ws.Tasks[0].IsDone, ws.TodayStatus)
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/progress", `{"value":4}`)
	if !ws.Tasks[0].GoalMet || ws.TodayStatus != "extra" || ws.Tasks[0].AdvanceLimit != 2 {
		t.Fatalf("expected excellent & advanceLimit=2 at 4/2(4), got goalMet=%v status=%s lim=%d",
			ws.Tasks[0].GoalMet, ws.TodayStatus, ws.Tasks[0].AdvanceLimit)
	}

	// Advance 1 to tomorrow
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/advance", `{"amount":1}`)
	if ws.Tasks[0].AdvanceSent == nil || *ws.Tasks[0].AdvanceSent != 1 {
		t.Fatalf("expected advanceSent=1, got %v", ws.Tasks[0].AdvanceSent)
	}

	// Save note, stop, resume same day
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/note", `{"content":"刷完滑动窗口"}`)
	if ws.Tasks[0].TodayNote == nil || ws.Tasks[0].TodayNote.Content != "刷完滑动窗口" {
		t.Fatalf("expected saved todayNote")
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/stop", `{"state":"paused"}`)
	if len(ws.Tasks) != 0 || len(ws.ArchivedTasks) != 1 {
		t.Fatalf("expected 0 active, 1 archived after stop")
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+taskID+"/resume", "")
	if len(ws.Tasks) != 1 || ws.Tasks[0].Completed != 4 {
		t.Fatalf("expected same-day resume keeping completed=4, got len=%d comp=%d", len(ws.Tasks), ws.Tasks[0].Completed)
	}
}
