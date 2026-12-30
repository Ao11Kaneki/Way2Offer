package httpapi

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

func TestExternalInterviewsListDetailAndPrompt(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	libDir := srv.store.LibraryDir()
	recDir := filepath.Join(libDir, "面经", "导入记录")
	rawDir := filepath.Join(libDir, "面经", "原文")
	if err := os.MkdirAll(recDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(rawDir, 0o755); err != nil {
		t.Fatal(err)
	}

	rawBody := "timeline: 10.20 一面\n1. 自我介绍\n2. Redis 持久化\n3. 手撕：最大子数组和"
	if err := os.WriteFile(filepath.Join(rawDir, "2026-06-01 美团 一面.md"), []byte(rawBody), 0o644); err != nil {
		t.Fatal(err)
	}
	rec := map[string]any{
		"workflow_version": 2,
		"source": map[string]any{
			"name":           "2026-06-01 美团 一面",
			"company":        "美团",
			"interview_date": "2026-06-01",
			"role":           "后端开发",
			"round":          "一面",
			"kind":           "interview",
			"raw_file":       "面经/原文/2026-06-01 美团 一面.md",
		},
		"question_ids": []string{"BG-001"},
		"reviews":      []map[string]any{{"question_id": "BG-001"}},
		"coverage": []map[string]any{
			{"text": "2. Redis 持久化", "question_indexes": []int{0}},
		},
	}
	b, _ := json.Marshal(rec)
	if err := os.WriteFile(filepath.Join(recDir, "2026-06-01 美团 一面.json"), b, 0o644); err != nil {
		t.Fatal(err)
	}
	// Compilation should be excluded from external interviews zone
	comp := map[string]any{
		"workflow_version": 2,
		"source": map[string]any{
			"name":     "2026-11-02 HashMap 面试 10 连问",
			"company":  "未知",
			"kind":     "compilation",
			"raw_file": "面经/原文/x.md",
		},
		"coverage": []map[string]any{{"text": "HashMap", "question_indexes": []int{}}},
	}
	cb, _ := json.Marshal(comp)
	if err := os.WriteFile(filepath.Join(recDir, "comp.json"), cb, 0o644); err != nil {
		t.Fatal(err)
	}

	rr := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rr, httptest.NewRequest(http.MethodGet, "/api/library/external-interviews", nil))
	if rr.Code != http.StatusOK {
		t.Fatalf("list status=%d body=%s", rr.Code, rr.Body.String())
	}
	var listResp struct {
		Interviews []externalInterviewSummaryDTO `json:"interviews"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &listResp); err != nil {
		t.Fatal(err)
	}
	if len(listResp.Interviews) != 1 || listResp.Interviews[0].Company != "美团" || len(listResp.Interviews[0].LinkedQuestionIDs) != 1 {
		t.Fatalf("unexpected list response: %+v", listResp.Interviews)
	}

	rr2 := httptest.NewRecorder()
	idEscaped := url.PathEscape("2026-06-01 美团 一面")
	srv.Handler().ServeHTTP(rr2, httptest.NewRequest(http.MethodGet, "/api/library/external-interviews/"+idEscaped, nil))
	if rr2.Code != http.StatusOK {
		t.Fatalf("detail status=%d body=%s", rr2.Code, rr2.Body.String())
	}
	var detailResp struct {
		Interview externalInterviewDetailDTO `json:"interview"`
	}
	if err := json.Unmarshal(rr2.Body.Bytes(), &detailResp); err != nil {
		t.Fatal(err)
	}
	if detailResp.Interview.RawText != rawBody {
		t.Fatalf("unexpected detail rawText: %+v", detailResp.Interview)
	}

	rr3 := httptest.NewRecorder()
	body := `{"company":"美团","role":"后端开发","round":"firstRound","questionCount":6,"topics":["project","fundamentals"],"realInterviewTitle":"美团 · 后端开发 一面","realInterviewScript":"timeline: 10.20\n1. Redis 持久化\n2. 最大子数组和"}`
	srv.Handler().ServeHTTP(rr3, httptest.NewRequest(http.MethodPost, "/api/interview/free/prompt", strings.NewReader(body)))
	if rr3.Code != http.StatusOK {
		t.Fatalf("prompt status=%d body=%s", rr3.Code, rr3.Body.String())
	}
	var promptResp struct {
		Prompt        string `json:"prompt"`
		TopicsSummary string `json:"topicsSummary"`
	}
	if err := json.Unmarshal(rr3.Body.Bytes(), &promptResp); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(promptResp.Prompt, "<real_interview_script>") || !strings.Contains(promptResp.TopicsSummary, "真题整场") {
		t.Fatalf("expected real interview script in prompt response: %+v", promptResp)
	}

	// Practice count +1, +1, -1, clamp at 0
	rrP1 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rrP1, httptest.NewRequest(http.MethodPost, "/api/library/external-interviews/"+idEscaped+"/practice", strings.NewReader(`{"delta":1}`)))
	if rrP1.Code != http.StatusOK {
		t.Fatalf("practice +1 status=%d body=%s", rrP1.Code, rrP1.Body.String())
	}
	rrP2 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rrP2, httptest.NewRequest(http.MethodPost, "/api/library/external-interviews/"+idEscaped+"/practice", strings.NewReader(`{"delta":1}`)))
	if rrP2.Code != http.StatusOK {
		t.Fatalf("practice +1 second status=%d body=%s", rrP2.Code, rrP2.Body.String())
	}
	var pResp struct {
		PracticeCount int `json:"practiceCount"`
	}
	if err := json.Unmarshal(rrP2.Body.Bytes(), &pResp); err != nil || pResp.PracticeCount != 2 {
		t.Fatalf("expected practiceCount=2, got %+v (%v)", pResp, err)
	}
	rrListAfter := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rrListAfter, httptest.NewRequest(http.MethodGet, "/api/library/external-interviews", nil))
	var listAfter struct {
		Interviews []externalInterviewSummaryDTO `json:"interviews"`
	}
	if err := json.Unmarshal(rrListAfter.Body.Bytes(), &listAfter); err != nil || len(listAfter.Interviews) != 1 || listAfter.Interviews[0].PracticeCount != 2 {
		t.Fatalf("expected persisted practiceCount=2 in list, got %+v", listAfter.Interviews)
	}
	rrP0 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rrP0, httptest.NewRequest(http.MethodPost, "/api/library/external-interviews/"+idEscaped+"/practice", strings.NewReader(`{"delta":-5}`)))
	if err := json.Unmarshal(rrP0.Body.Bytes(), &pResp); err != nil || pResp.PracticeCount != 0 {
		t.Fatalf("expected clamped practiceCount=0, got %+v", pResp)
	}
}

func TestExternalInterviewsRedirectDeprecatedMergedQuestionIDs(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.MutateBank(func(bank library.Record) error {
		bank["questions"] = []any{
			map[string]any{"id": "BG-219", "section": "八股", "topic": "Redis", "title": "Skill", "answer": "A"},
			map[string]any{"id": "BG-374", "section": "八股", "topic": "Redis", "title": "旧卡", "answer": "B", "status": "deprecated", "deprecated_reason": "2026-12-19：并入 BG-219（合并）"},
			map[string]any{"id": "BG-500", "section": "八股", "topic": "Redis", "title": "链式旧卡", "answer": "C", "status": "deprecated", "deprecated_reason": "并入 BG-374"},
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	recDir := filepath.Join(srv.store.LibraryDir(), "面经", "导入记录")
	if err := os.MkdirAll(recDir, 0o755); err != nil {
		t.Fatal(err)
	}
	rec := map[string]any{
		"source": map[string]any{
			"name":     "2026-06-18 晓多科技 一面",
			"company":  "晓多科技",
			"kind":     "interview",
			"raw_file": "面经/原文/test.md",
		},
		"question_ids": []string{"BG-374", "BG-500"},
		"coverage":     []map[string]any{{"text": "Skill", "question_indexes": []int{0, 1}}},
	}
	b, _ := json.Marshal(rec)
	if err := os.WriteFile(filepath.Join(recDir, "2026-06-18 晓多科技 一面.json"), b, 0o644); err != nil {
		t.Fatal(err)
	}

	rr := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rr, httptest.NewRequest(http.MethodGet, "/api/library/external-interviews", nil))
	if rr.Code != http.StatusOK {
		t.Fatalf("list status=%d body=%s", rr.Code, rr.Body.String())
	}
	var listResp struct {
		Interviews []externalInterviewSummaryDTO `json:"interviews"`
	}
	if err := json.Unmarshal(rr.Body.Bytes(), &listResp); err != nil {
		t.Fatal(err)
	}
	if len(listResp.Interviews) != 1 || len(listResp.Interviews[0].LinkedQuestionIDs) != 1 || listResp.Interviews[0].LinkedQuestionIDs[0] != "BG-219" {
		t.Fatalf("expected deprecated IDs redirected and deduped to [BG-219], got %+v", listResp.Interviews)
	}
}
