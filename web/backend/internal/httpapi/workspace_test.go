package httpapi

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"way2offer-web/internal/domain/quota"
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

func TestStep3LeaveRestHistoryBackfillHTTP(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	ws := doJSON(t, srv, http.MethodGet, "/api/workspace", "")
	today := ws.CurrentDayKey
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks",
		`{"title":"系统设计","unit":"count","countUnit":"篇","target":2,"daily":true,"completionRequired":true}`)
	taskID := ws.Tasks[0].ID

	// 1. Add 2-day leave starting today, verify todayLeave, cancel today -> 1 day remains, cancel remaining -> 0
	ws = doJSON(t, srv, http.MethodPost, "/api/leaves",
		`{"startDay":"`+today+`","days":2,"reason":"出差","carryForward":true}`)
	if ws.TodayLeave == nil || ws.TodayLeave.Reason != "出差" || len(ws.Leaves) != 1 {
		t.Fatalf("expected todayLeave, got %+v leaves=%d", ws.TodayLeave, len(ws.Leaves))
	}
	leaveID := ws.Leaves[0].ID

	ws = doJSON(t, srv, http.MethodPost, "/api/leaves/cancel-day", `{"dayKey":"`+today+`"}`)
	if ws.TodayLeave != nil || len(ws.Leaves) != 1 {
		t.Fatalf("expected today cleared and tomorrow leave remaining, got todayLeave=%v leaves=%d", ws.TodayLeave, len(ws.Leaves))
	}

	ws = doJSON(t, srv, http.MethodDelete, "/api/leaves/"+leaveID+"/remaining", "")
	if len(ws.Leaves) != 0 {
		t.Fatalf("expected 0 leaves after cancel remaining, got %d", len(ws.Leaves))
	}

	// 2. Take rest today & cancel rest today
	ws = doJSON(t, srv, http.MethodPost, "/api/rest/today", "")
	if !ws.IsRestToday {
		t.Fatalf("expected isRestToday=true")
	}
	ws = doJSON(t, srv, http.MethodPost, "/api/rest/cancel-day", `{"dayKey":"`+today+`"}`)
	if ws.IsRestToday {
		t.Fatalf("expected isRestToday=false after cancel")
	}

	// 3. Backdate task creation to 2 days ago & settle yesterday, then backfill yesterday, verify summary & delete record
	loc, _ := time.LoadLocation("Asia/Shanghai")
	now := time.Now().In(loc)
	yesterday := quota.DayKey(quota.AddDays(now, -1, loc), loc)
	twoDaysAgo := quota.AddDays(now, -2, loc)
	if _, err := store.MutateWorkspace(now, loc, func(w *quota.WorkspaceData) error {
		for i := range w.Tasks {
			w.Tasks[i].CreatedAt = quota.NewAppleTime(twoDaysAgo)
			w.Tasks[i].ScheduledDate = quota.NewAppleTime(twoDaysAgo)
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}

	req := httptest.NewRequest(http.MethodGet, "/api/history/day?day="+yesterday, nil)
	req.Header.Set("X-Client-TZ", "Asia/Shanghai")
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /api/history/day failed: %d %s", rec.Code, rec.Body.String())
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/history/backfill",
		`{"dayKey":"`+yesterday+`","rows":[{"taskID":"`+taskID+`","completed":2}],"notes":[{"taskID":"`+taskID+`","title":"系统设计","content":"补记完成"}],"creditLegacyCarry":false}`)
	if ws.History[yesterday] != "complete" {
		t.Fatalf("expected %s complete after backfill, got %q", yesterday, ws.History[yesterday])
	}

	reqAfter := httptest.NewRequest(http.MethodGet, "/api/history/day?day="+yesterday, nil)
	reqAfter.Header.Set("X-Client-TZ", "Asia/Shanghai")
	recAfter := httptest.NewRecorder()
	srv.Handler().ServeHTTP(recAfter, reqAfter)
	var dayAfter struct {
		Day struct {
			Notes []struct {
				Content string `json:"content"`
			} `json:"notes"`
		} `json:"day"`
	}
	if err := json.Unmarshal(recAfter.Body.Bytes(), &dayAfter); err != nil {
		t.Fatal(err)
	}
	if len(dayAfter.Day.Notes) != 1 || dayAfter.Day.Notes[0].Content != "补记完成" {
		t.Fatalf("expected backfilled note in GET /api/history/day, got %+v", dayAfter.Day.Notes)
	}

	reqSum := httptest.NewRequest(http.MethodGet, "/api/history/summary?period=month&anchor="+yesterday, nil)
	reqSum.Header.Set("X-Client-TZ", "Asia/Shanghai")
	recSum := httptest.NewRecorder()
	srv.Handler().ServeHTTP(recSum, reqSum)
	if recSum.Code != http.StatusOK {
		t.Fatalf("GET /api/history/summary failed: %d %s", recSum.Code, recSum.Body.String())
	}
	var sumResp struct {
		Summary struct {
			Met int `json:"met"`
		} `json:"summary"`
	}
	if err := json.Unmarshal(recSum.Body.Bytes(), &sumResp); err != nil {
		t.Fatal(err)
	}
	if sumResp.Summary.Met < 1 {
		t.Fatalf("expected summary.met >= 1, got %d", sumResp.Summary.Met)
	}

	ws = doJSON(t, srv, http.MethodPost, "/api/history/delete-record",
		`{"dayKey":"`+yesterday+`","taskID":"`+taskID+`"}`)
	if ws.History[yesterday] == "complete" {
		t.Fatalf("expected %s status cleared after delete-record, got %q", yesterday, ws.History[yesterday])
	}
}
