package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"way2offer-web/internal/storage"
)

func TestStep5AIProxyMockInterviewAndFreeSSE(t *testing.T) {
	// Mock OpenAI-compatible AI server on loopback (allowed by SSRF validator)
	mockAI := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/v1/models":
			fmt.Fprint(w, `{"data":[{"id":"gpt-mock-1"},{"id":"gpt-mock-2"}]}`)
		case "/v1/chat/completions":
			if r.Header.Get("Accept") == "text/event-stream" {
				w.Header().Set("Content-Type", "text/event-stream")
				reply := "## 模拟面试复盘报告\n\n整体表现不错。\n\n```way2offer-receipt\n{\"company\":\"字节跳动\",\"role\":\"后端\",\"round\":\"技术一面\",\"overall_score\":82,\"jd_match_score\":88,\"hire_recommendation\":\"推荐\",\"summary\":\"工程扎实\",\"questions\":[{\"title\":\"缓存一致性\",\"topic\":\"八股\",\"score\":52,\"missed\":[\"延迟双删边界\"],\"reference_answer\":\"先更新库再删缓存\"}]}\n```"
				b, _ := json.Marshal(reply)
				fmt.Fprintf(w, "data: {\"choices\":[{\"delta\":{\"content\":%s}}]}\n\ndata: [DONE]\n\n", string(b))
				return
			}
			var body map[string]any
			_ = json.NewDecoder(r.Body).Decode(&body)
			msgs, _ := body["messages"].([]any)
			lastMsg := ""
			if len(msgs) > 0 {
				if m, ok := msgs[len(msgs)-1].(map[string]any); ok {
					lastMsg, _ = m["content"].(string)
				}
			}
			if lastMsg == "ping" {
				fmt.Fprint(w, `{"choices":[{"message":{"content":"OK"}}]}`)
				return
			}
			// Grading response
			gradeJSON := `{"grades":[{"event_id":"Q001","score":86,"feedback":"逻辑清晰","missed":["未提对账兜底"],"improved":"结论先行再补对账补偿"}],"summary":"基础扎实，补齐兜底方案"}`
			gb, _ := json.Marshal(gradeJSON)
			fmt.Fprintf(w, `{"choices":[{"message":{"content":%s}}]}`, string(gb))
		}
	}))
	defer mockAI.Close()

	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// 1. Seed bank & verify fresh overview serializes empty collections as JSON arrays [] (never null)
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library", nil))

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/interview/overview", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("fresh interview overview: %d %s", rec.Code, rec.Body.String())
	}
	for _, key := range []string{"plans", "sessions", "memorizations", "freeSessions", "jobDescriptions", "due", "weak"} {
		if strings.Contains(rec.Body.String(), `"`+key+`":null`) {
			t.Fatalf("fresh overview serialized %q as null instead of []: %s", key, rec.Body.String())
		}
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/ai/profiles", strings.NewReader(
		fmt.Sprintf(`{"name":"Local Mock","endpoint":"%s/v1","model":"gpt-mock-1","apiProtocol":"chatCompletions","apiKey":"sk-secret-9999","activate":true}`, mockAI.URL))))
	if rec.Code != http.StatusOK {
		t.Fatalf("create AI profile: %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), "sk-secret-9999") {
		t.Fatalf("raw API key leaked in GET/POST profiles response!")
	}
	var profResp struct {
		ActiveID string `json:"activeID"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &profResp)

	// Fetch models + Test connection
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/ai/profiles/"+profResp.ActiveID+"/models", nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "gpt-mock-1") {
		t.Fatalf("fetch models failed: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/ai/profiles/"+profResp.ActiveID+"/test", nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"ok":true`) {
		t.Fatalf("test AI connection failed: %d %s", rec.Code, rec.Body.String())
	}

	// 2. JD CRUD
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/jds", strings.NewReader(
		`{"company":"字节跳动","role":"后端工程师","content":"熟悉 Go/Redis/MySQL 高并发设计"}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create JD: %d %s", rec.Code, rec.Body.String())
	}

	// 3. Bank Mock Interview: start -> answer -> finish with AI grading
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/sessions", strings.NewReader(
		`{"role":"后端工程师","total":3,"reviewLimit":1,"sections":["项目","八股"]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("start bank session: %d %s", rec.Code, rec.Body.String())
	}
	var sessResp struct {
		SessionID string `json:"sessionId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &sessResp)

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/sessions/"+sessResp.SessionID+"/answer",
		strings.NewReader(`{"disposition":"answered","answerText":"采用幂等键 + Redis Lua + 数据库条件更新"}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("answer bank session: %d %s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/sessions/"+sessResp.SessionID+"/finish",
		strings.NewReader(`{"gradeWithAI":true}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"score":86`) {
		t.Fatalf("finish + AI grade failed: %d %s", rec.Code, rec.Body.String())
	}

	// 4. Direct Memorization list
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/memorizations",
		strings.NewReader(`{"role":"后端工程师","total":4,"sections":["项目","八股","算法"]}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"memorizationId"`) {
		t.Fatalf("create memorization: %d %s", rec.Code, rec.Body.String())
	}

	// 5. Free AI Streaming Session (SSE) -> auto-finish + receipt parse -> appears in weak list -> mark mastered
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/free/sessions",
		strings.NewReader(`{"company":"字节跳动","role":"后端工程师","round":"firstRound","questionCount":5,"topics":["project","fundamentals"]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create free session: %d %s", rec.Code, rec.Body.String())
	}
	var freeResp struct {
		FreeSession struct {
			ID string `json:"id"`
		} `json:"freeSession"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &freeResp)

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/free/sessions/"+freeResp.FreeSession.ID+"/stream",
		strings.NewReader(`{"message":"提前结束","markFinishedAfterReply":true}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "event: delta") || !strings.Contains(rec.Body.String(), "event: done") {
		t.Fatalf("SSE stream failed: %d %s", rec.Code, rec.Body.String())
	}

	// Check overview shows weak item from parsed free receipt
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/interview/overview", nil))
	var ov struct {
		Weak []struct {
			ID        string `json:"id"`
			SessionID string `json:"sessionID"`
			Score     int    `json:"score"`
		} `json:"weak"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &ov)
	if len(ov.Weak) == 0 || ov.Weak[0].Score != 52 {
		t.Fatalf("expected weak question from free receipt (score 52), got %+v", ov.Weak)
	}

	// Mark mastered -> weak count drops
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/free/sessions/"+ov.Weak[0].SessionID+"/mastered",
		strings.NewReader(`{"questionId":"`+ov.Weak[0].ID+`","mastered":true}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("mark mastered failed: %d", rec.Code)
	}
}
