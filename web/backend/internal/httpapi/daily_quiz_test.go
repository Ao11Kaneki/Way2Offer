package httpapi

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncproto"
)

func TestDailyQuizAutoTopUpZeroCarryoverAndSyncRoundTrip(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()

	// Seed bank: only 1 Project question, 4 Knowledge questions, 1 Algorithm question (6 total in memorization bank)
	_, err = store.MutateBank(func(b library.Record) error {
		b["projects"] = []any{map[string]any{"id": "p1", "name": "OrderFlow"}}
		b["memorization_bank_ids"] = []any{"P-001", "BG-001", "BG-002", "BG-003", "BG-004", "ALG-001"}
		b["questions"] = []any{
			map[string]any{"id": "P-001", "section": "项目", "project_id": "p1", "title": "库存防超卖", "answer": "Lua + CAS"},
			map[string]any{"id": "BG-001", "section": "八股", "topic": "Redis/缓存", "title": "缓存穿透", "answer": "布隆过滤器"},
			map[string]any{"id": "BG-002", "section": "八股", "topic": "MySQL/事务", "title": "MVCC", "answer": "ReadView"},
			map[string]any{"id": "BG-003", "section": "八股", "topic": "Go/并发", "title": "GMP", "answer": "调度模型"},
			map[string]any{"id": "BG-004", "section": "八股", "topic": "网络/TCP", "title": "三次握手", "answer": "SYN/ACK"},
			map[string]any{"id": "ALG-001", "section": "算法", "topic": "链表", "title": "反转链表", "solutions": []any{map[string]any{"title": "双指针", "code": "prev=None"}}},
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}

	// 1. Configure Daily Quiz requesting Project=3, Knowledge=1, Algorithm=1 (Total=5).
	// Since Project only has 1 question, auto-top-up MUST pull 2 extra from Knowledge so total == 5!
	cfgBody := `{"enabled":true,"completionRequired":true,"spec":{"projectQuota":3,"knowledgeQuota":1,"algorithmQuota":1,"experienceQuota":0,"reviewRatioCap":0.4,"onlyMemorizationBank":true}}`
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/daily-quiz/config", strings.NewReader(cfgBody)))
	if rec.Code != http.StatusOK {
		t.Fatalf("config failed (%d): %s", rec.Code, rec.Body.String())
	}

	// 2. Start today's quiz and verify total items == 5 (topped up!)
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/daily-quiz/start", strings.NewReader(`{}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("start failed (%d): %s", rec.Code, rec.Body.String())
	}
	var startResp struct {
		Session   map[string]any    `json:"session"`
		Workspace WorkspaceSnapshot `json:"workspace"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &startResp); err != nil {
		t.Fatal(err)
	}
	sid, _ := startResp.Session["session_id"].(string)
	evs, _ := startResp.Session["events"].([]any)
	if len(evs) != 5 {
		t.Fatalf("expected 5 topped-up events, got %d", len(evs))
	}

	// 3. Answer Q001 (known) and Q002 (vague) -> workspace task completed must auto-sync to 2!
	for _, pair := range [][2]string{{"Q001", "known"}, {"Q002", "vague"}} {
		rec = httptest.NewRecorder()
		body := `{"eventId":"` + pair[0] + `","disposition":"` + pair[1] + `"}`
		srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/daily-quiz/sessions/"+sid+"/answer", strings.NewReader(body)))
		if rec.Code != http.StatusOK {
			t.Fatalf("answer %s failed (%d): %s", pair[0], rec.Code, rec.Body.String())
		}
	}
	var ansResp struct {
		Workspace WorkspaceSnapshot `json:"workspace"`
		DailyQuiz struct {
			Analytics struct {
				StreakDays int `json:"streakDays"`
			} `json:"analytics"`
		} `json:"dailyQuiz"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &ansResp)
	if len(ansResp.Workspace.Tasks) == 0 || !ansResp.Workspace.Tasks[0].IsDailyQuiz() || ansResp.Workspace.Tasks[0].Completed != 2 {
		t.Fatalf("expected pinned daily quiz task completed=2, got %+v", ansResp.Workspace.Tasks)
	}
	if ansResp.DailyQuiz.Analytics.StreakDays != 1 {
		t.Fatalf("expected streakDays=1, got %d", ansResp.DailyQuiz.Analytics.StreakDays)
	}

	// 4. Verify 0-carryover on AdvanceDay & syncproto canonicalization on both workspace and session!
	ws, err := store.LoadWorkspace(time.Now(), time.Local)
	if err != nil {
		t.Fatal(err)
	}
	rawWS, _ := json.Marshal(ws)
	if _, _, _, err := syncproto.CanonicalizeWorkspace(rawWS); err != nil {
		t.Fatalf("workspace canonicalize failed: %v", err)
	}
	sessRec, err := store.LoadSession(sid)
	if err != nil {
		t.Fatal(err)
	}
	rawSess, _ := json.Marshal(sessRec)
	if err := syncproto.ValidateDocument("InterviewSession", rawSess); err != nil {
		t.Fatalf("daily_quiz session manifest validation failed: %v", err)
	}
	// Starting a second untouched extra round should prune the prior 0-answered extra stub.
	startExtra := func() string {
		r := httptest.NewRecorder()
		srv.Handler().ServeHTTP(r, httptest.NewRequest(http.MethodPost, "/api/daily-quiz/start", strings.NewReader(`{"extra":true}`)))
		if r.Code != http.StatusOK {
			t.Fatalf("extra start failed (%d): %s", r.Code, r.Body.String())
		}
		var out struct {
			Session map[string]any `json:"session"`
		}
		if err := json.Unmarshal(r.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		id, _ := out.Session["session_id"].(string)
		return id
	}
	ex1ID := startExtra()
	ex2ID := startExtra()
	if ex1ID == "" || ex2ID == "" || ex1ID == ex2ID {
		t.Fatalf("expected distinct extra session ids, got %q and %q", ex1ID, ex2ID)
	}
	loadedSessions, _ := store.LoadSessions()
	for _, ls := range loadedSessions {
		if ls.Str("session_id") == ex1ID {
			t.Fatalf("expected untouched extra stub %s to be pruned", ex1ID)
		}
	}
	ws.AdvanceDay(ws.CurrentDay.Time.Add(24*time.Hour), true, time.Local)
	if dq := ws.DailyQuizTask(); dq == nil || dq.CarryOver != 0 || dq.Completed != 0 {
		t.Fatalf("expected 0 carryover after AdvanceDay, got %+v", dq)
	}
	_ = quota.DefaultDailyQuizSpec()
}
