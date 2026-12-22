package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"way2offer-web/internal/domain/library"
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

	// 2. JD & independent Application Board CRUD
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/jds", strings.NewReader(
		`{"company":"字节跳动","role":"后端工程师","content":"熟悉 Go/Redis/MySQL 高并发设计"}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create JD: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/job-applications", strings.NewReader(
		`{"company":"小米","role":"后端开发实习生","sheetId":"sheet-summer","department":"手机部","location":"北京","status":"interview_1","appliedDate":"2026-03-15","channel":"实习僧","url":"https://jobs.mi.com","customFields":{"cf-1":"高"}}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"channel":"实习僧"`) || !strings.Contains(rec.Body.String(), `"savedApplicationId"`) {
		t.Fatalf("create independent job application: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/interview/job-board", strings.NewReader(
		`{"schemaVersion":1,"sheets":[{"id":"sheet-summer","name":"暑期实习","color":"blue","defaults":{"status":"applied","appliedDate":"@today"}}],"statusOptions":[{"id":"applied","label":"已投递","color":"blue","stage":"applied"}],"channelOptions":[{"id":"实习僧","label":"实习僧","color":"orange"}],"jobTypeOptions":[{"id":"summer_intern","label":"暑期实习","color":"blue"}],"customFields":[{"id":"cf-1","name":"优先级","kind":"select","defaultValue":"高","options":[{"id":"高","label":"高","color":"red"}]}]}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"name":"优先级"`) || !strings.Contains(rec.Body.String(), `"company":"小米"`) {
		t.Fatalf("update job board must preserve existing records: %d %s", rec.Code, rec.Body.String())
	}

	for _, body := range []string{`{"sections":["八股"]}`, `{"planId":"missing","sections":["八股"]}`} {
		rec = httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/sessions", strings.NewReader(body)))
		if rec.Code != 400 {
			t.Fatalf("invalid scope started a session: %d", rec.Code)
		}
		if !strings.Contains(body, "planId") {
			rec = httptest.NewRecorder()
			srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/memorization/toggle", strings.NewReader(`{"ids":["BG-001","BG-002","OF-001"],"add":true}`)))
			if rec.Code != 200 {
				t.Fatal(rec.Body.String())
			}
		}
	}
	// 3. Bank Mock Interview: start -> answer -> finish with AI grading
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/sessions", strings.NewReader(
		`{"role":"后端工程师","total":3,"studyDay":7,"newCount":1,"reviewLimit":1,"sections":["项目","八股"]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("start bank session: %d %s", rec.Code, rec.Body.String())
	}
	var sessResp struct {
		SessionID string `json:"sessionId"`
		Session   struct {
			StudyDay int `json:"study_day"`
			Plan     struct{ Items []string }
		}
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &sessResp)
	if sessResp.Session.StudyDay != 7 || len(sessResp.Session.Plan.Items) != 1 {
		t.Fatal("sprint or study day ignored")
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/sessions/"+sessResp.SessionID+"/finish", strings.NewReader(`{"gradeWithAI":true}`)))
	if rec.Code != 400 {
		t.Fatal("pending question graded")
	}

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
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/ai/profiles", strings.NewReader(`{"name":"Other","activate":true}`)))
	if rec.Code != 200 {
		t.Fatal("failed to change active profile")
	}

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

func TestCreateJDMemorizationEndpoint(t *testing.T) {
	mockAI := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/v1/chat/completions" {
			http.NotFound(w, r)
			return
		}
		reply := `{"jd_summary":"聚焦 Redis 高并发与项目架构","core_requirements":["Redis 缓存一致性"],"selected":[{"id":"BG-001","score":95,"jd_requirement":"Redis 缓存一致性","reason":"直接命中 JD 要求的缓存一致性治理"},{"id":"BG-002","score":62,"jd_requirement":"泛基础","reason":"低于阈值应被过滤"}],"gaps":["Kubernetes"]}`
		b, _ := json.Marshal(reply)
		fmt.Fprintf(w, `{"choices":[{"message":{"content":%s}}]}`, string(b))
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
	// Seed library with two prepared questions outside memorization_bank_ids
	if _, err := store.MutateBank(func(bank library.Record) error {
		bank["memorization_bank_ids"] = []any{}
		bank["questions"] = []any{
			map[string]any{"id": "BG-001", "section": "八股", "topic": "Redis", "title": "缓存与数据库双写一致性", "answer": "先更新库再删缓存配合延迟双删与 Binlog 补偿"},
			map[string]any{"id": "BG-002", "section": "八股", "topic": "JVM", "title": "CMS 与 G1 垃圾收集器区别", "answer": "标记清除与分区域回收"},
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	// Configure active AI profile pointing to mockAI
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/ai/profiles",
		strings.NewReader(`{"name":"Mock","endpoint":"`+mockAI.URL+`/v1","model":"mock-1","apiProtocol":"chatCompletions","apiKey":"sk-test","activate":true}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create profile: %d %s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/memorizations/jd",
		strings.NewReader(`{"company":"字节跳动","role":"后端工程师","jobDescription":"熟悉 Redis 高并发缓存一致性架构设计","sections":["八股"],"projectIds":[],"experienceIds":[],"maxTotal":10}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create JD memorization failed: %d %s", rec.Code, rec.Body.String())
	}
	body := rec.Body.String()
	if !strings.Contains(body, `"source_mode":"jd"`) || !strings.Contains(body, `"BG-001"`) || strings.Contains(body, `"BG-002"`) {
		t.Fatalf("expected strictly filtered BG-001 only in JD memorization: %s", body)
	}
	if !strings.Contains(body, `"Kubernetes"`) || !strings.Contains(body, `"字节跳动 · 后端工程师"`) {
		t.Fatalf("expected JD title and gaps persisted: %s", body)
	}
}

func TestExternalJDMemorizationWithoutAIProfile(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.MutateBank(func(bank library.Record) error {
		bank["questions"] = []any{
			map[string]any{"id": "BG-001", "section": "八股", "topic": "Redis", "title": "缓存一致性", "answer": "延时双删与 Binlog 补偿", "personal_seen_in": []any{"2026-12-10 字节 一面"}},
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	// Step 1: Build external prompt without any AI profile configured
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/memorizations/jd/prompt",
		strings.NewReader(`{"company":"美团","role":"后端","jobDescription":"熟悉 Redis 缓存一致性","sections":["八股"],"projectIds":[],"experienceIds":[],"maxTotal":10}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "BG-001") || !strings.Contains(rec.Body.String(), "个人面经1次") {
		t.Fatalf("unexpected external prompt response (%d): %s", rec.Code, rec.Body.String())
	}
	// Step 2: Import external AI JSON response without any AI profile configured
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/interview/memorizations/jd/import",
		strings.NewReader(`{"company":"美团","role":"后端","jobDescription":"熟悉 Redis 缓存一致性","sections":["八股"],"projectIds":[],"experienceIds":[],"maxTotal":10,"rawResponse":"`+"```json\\n{\\\"jd_summary\\\":\\\"Redis 缓存\\\",\\\"core_requirements\\\":[\\\"Redis\\\"],\\\"selected\\\":[{\\\"id\\\":\\\"BG-001\\\",\\\"score\\\":95,\\\"jd_requirement\\\":\\\"Redis\\\",\\\"reason\\\":\\\"直接命中\\\"}],\\\"gaps\\\":[\\\"Kafka\\\"]}\\n```"+`"}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"source_mode":"jd"`) || !strings.Contains(rec.Body.String(), `"BG-001"`) {
		t.Fatalf("external JD import failed (%d): %s", rec.Code, rec.Body.String())
	}
}
