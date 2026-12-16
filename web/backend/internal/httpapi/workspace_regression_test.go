package httpapi

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"way2offer-web/internal/storage"
)

func TestHTTPRegressions(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// P2-01: deleting last goal keeps goals empty across reload and subsequent AddGoal creates only 1 goal
	ws := doJSON(t, srv, http.MethodGet, "/api/workspace", "")
	if len(ws.Goals) != 1 {
		t.Fatalf("expected 1 default goal, got %d", len(ws.Goals))
	}
	ws = doJSON(t, srv, http.MethodDelete, "/api/goals/"+ws.Goals[0].ID, "")
	if len(ws.Goals) != 0 {
		t.Fatalf("expected 0 goals after delete, got %d", len(ws.Goals))
	}
	ws = doJSON(t, srv, http.MethodGet, "/api/workspace", "")
	if len(ws.Goals) != 0 {
		t.Fatalf("expected 0 goals after reload, got %d", len(ws.Goals))
	}
	ws = doJSON(t, srv, http.MethodPost, "/api/goals", `{"title":"秋招"}`)
	if len(ws.Goals) != 1 || ws.Goals[0].Title != "秋招" {
		t.Fatalf("expected exactly 1 goal '秋招', got %+v", ws.Goals)
	}

	// P1-04: invalid enum returns 400 and does not persist
	reqBad := httptest.NewRequest(http.MethodPost, "/api/tasks", bytes.NewBufferString(`{"title":"X","unit":"count","target":2,"daily":true,"completionRequired":true,"options":[{"title":"A","action":"bogus"},{"title":"B","action":"none"}]}`))
	reqBad.Header.Set("Content-Type", "application/json")
	recBad := httptest.NewRecorder()
	srv.Handler().ServeHTTP(recBad, reqBad)
	if recBad.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for bogus option action, got %d", recBad.Code)
	}

	// P1-07: explicit complete intent is idempotent when sync is disabled
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks", `{"title":"Brush","unit":"count","target":3,"daily":true,"completionRequired":true}`)
	tid := ws.Tasks[0].ID

	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+tid+"/progress", `{"intent":"complete","completed":false}`)
	if ws.Tasks[0].Completed != 0 || ws.Tasks[0].IsDone {
		t.Fatalf("expected 0/3 incomplete after completed=false, got %d done=%v", ws.Tasks[0].Completed, ws.Tasks[0].IsDone)
	}
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+tid+"/progress", `{"intent":"complete","completed":true}`)
	if ws.Tasks[0].Completed != 3 || !ws.Tasks[0].IsDone {
		t.Fatalf("expected 3/3 done after completed=true, got %d done=%v", ws.Tasks[0].Completed, ws.Tasks[0].IsDone)
	}
	ws = doJSON(t, srv, http.MethodPost, "/api/tasks/"+tid+"/progress", `{"intent":"complete","completed":true}`)
	if ws.Tasks[0].Completed != 3 || !ws.Tasks[0].IsDone {
		t.Fatalf("expected idempotent 3/3 done on second completed=true, got %d done=%v", ws.Tasks[0].Completed, ws.Tasks[0].IsDone)
	}

	// P1-04: invalid stop state returns 400
	reqStop := httptest.NewRequest(http.MethodPost, "/api/tasks/"+tid+"/stop", bytes.NewBufferString(`{"state":"bogus"}`))
	reqStop.Header.Set("Content-Type", "application/json")
	recStop := httptest.NewRecorder()
	srv.Handler().ServeHTTP(recStop, reqStop)
	if recStop.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for bogus stop state, got %d", recStop.Code)
	}

	// Verify response JSON is valid and task still active
	ws = doJSON(t, srv, http.MethodGet, "/api/workspace", "")
	raw, _ := json.Marshal(ws)
	if len(ws.Tasks) != 1 || len(raw) == 0 {
		t.Fatalf("expected task to stay active after rejected stop")
	}
}
