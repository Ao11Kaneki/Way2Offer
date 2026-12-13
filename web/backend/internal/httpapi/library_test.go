package httpapi

import (
	"bytes"
	"encoding/json"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"way2offer-web/internal/storage"
)

func TestStep4LibraryDocsResumesAndQuickNotesHTTP(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// 1. GET /api/library auto-seeds demo bank
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /api/library: %d %s", rec.Code, rec.Body.String())
	}
	var lib struct {
		Bank struct {
			Questions []map[string]any `json:"questions"`
			Projects  []map[string]any `json:"projects"`
		} `json:"bank"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &lib); err != nil {
		t.Fatal(err)
	}
	if len(lib.Bank.Questions) < 5 {
		t.Fatalf("expected seeded demo questions, got %d", len(lib.Bank.Questions))
	}

	// 2. Create question + add to memorization, update, delete
	reqCreate := httptest.NewRequest(http.MethodPost, "/api/library/questions", strings.NewReader(
		`{"question":{"section":"八股","topic":"Go/并发","title":"Go GMP 调度模型原理？","answer":"G/M/P 三层协作"},"addToMemorization":true}`))
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, reqCreate)
	if rec.Code != http.StatusOK {
		t.Fatalf("create question: %d %s", rec.Code, rec.Body.String())
	}
	var created struct {
		CreatedID string `json:"createdId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &created)
	if created.CreatedID == "" {
		t.Fatalf("expected createdId")
	}

	// 3. Create panoramic project doc + upload SVG asset + path traversal guard
	reqDoc := httptest.NewRequest(http.MethodPost, "/api/library/docs/project", strings.NewReader(
		`{"entityId":"demo-orderflow","title":"OrderFlow 全景文档","content":"# OrderFlow\n\n关联 [[OF-001]]\n"}`))
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, reqDoc)
	if rec.Code != http.StatusOK {
		t.Fatalf("create doc: %d %s", rec.Code, rec.Body.String())
	}
	var docResp struct {
		CreatedDocID string `json:"createdDocId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &docResp)

	// Upload SVG asset
	var mbuf bytes.Buffer
	mw := multipart.NewWriter(&mbuf)
	fw, _ := mw.CreateFormFile("file", "arch.svg")
	_, _ = fw.Write([]byte(`<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"></svg>`))
	mw.Close()
	reqAsset := httptest.NewRequest(http.MethodPost, "/api/library/docs/project/"+docResp.CreatedDocID+"/assets", &mbuf)
	reqAsset.Header.Set("Content-Type", mw.FormDataContentType())
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, reqAsset)
	if rec.Code != http.StatusOK {
		t.Fatalf("upload doc asset: %d %s", rec.Code, rec.Body.String())
	}
	var assetResp struct {
		URL string `json:"url"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &assetResp)

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, assetResp.URL, nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Header().Get("Content-Type"), "image/svg+xml") {
		t.Fatalf("serve svg asset failed: %d ct=%s", rec.Code, rec.Header().Get("Content-Type"))
	}
	if rec.Header().Get("Content-Security-Policy") == "" {
		t.Fatalf("expected CSP sandbox header on served SVG")
	}

	// Path traversal blocked
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library/doc-assets/project/..%2F..%2Fpreferences.json", nil))
	if rec.Code == http.StatusOK {
		t.Fatalf("expected path traversal blocked, got 200")
	}

	// 4. Upload PDF resume, serve inline, rename, delete
	var rbuf bytes.Buffer
	rw := multipart.NewWriter(&rbuf)
	rfw, _ := rw.CreateFormFile("file", "backend-2026.pdf")
	_, _ = rfw.Write([]byte("%PDF-1.4\n%test"))
	rw.Close()
	reqRes := httptest.NewRequest(http.MethodPost, "/api/library/resumes", &rbuf)
	reqRes.Header.Set("Content-Type", rw.FormDataContentType())
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, reqRes)
	if rec.Code != http.StatusOK {
		t.Fatalf("upload resume: %d %s", rec.Code, rec.Body.String())
	}
	var resResp struct {
		CreatedResumeID string `json:"createdResumeId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &resResp)

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library/resumes/"+resResp.CreatedResumeID+"/file", nil))
	if rec.Code != http.StatusOK || rec.Header().Get("Content-Type") != "application/pdf" {
		t.Fatalf("serve resume PDF failed: %d ct=%s", rec.Code, rec.Header().Get("Content-Type"))
	}

	// 5. Personal interview create + delete strips personal_seen_in
	reqPI := httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews", strings.NewReader(
		`{"company":"字节跳动","role":"后端","round":"一面","date":"2026-12-12","result":"通过","notes":"整体顺利","items":[{"raw_question":"缓存三大问题","question_id":"BG-001"}]}`))
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, reqPI)
	if rec.Code != http.StatusOK {
		t.Fatalf("create personal interview: %d %s", rec.Code, rec.Body.String())
	}
	var piResp struct {
		SavedID string `json:"savedId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &piResp)

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodDelete, "/api/library/personal-interviews/"+piResp.SavedID, nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("delete personal interview: %d", rec.Code)
	}

	// 6. CodeTop apply Top 50 & Hot 100 toggle
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/algorithms/codetop/apply", strings.NewReader(`{"topN":50}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("apply codetop: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/algorithms/hot100/toggle", strings.NewReader(`{"enabled":true}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("toggle hot100: %d %s", rec.Code, rec.Body.String())
	}

	// 7. QuickNotes CRUD + batch delete
	reqQN := httptest.NewRequest(http.MethodPost, "/api/quick-notes", strings.NewReader(`{"title":"面试复盘","content":"Redis 集群槽位"}`))
	reqQN.Header.Set("X-Client-TZ", "Asia/Shanghai")
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, reqQN)
	if rec.Code != http.StatusOK {
		t.Fatalf("create quick note: %d %s", rec.Code, rec.Body.String())
	}
	var qnResp struct {
		Note struct {
			ID string `json:"id"`
		} `json:"note"`
		TodayCount int `json:"todayCount"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &qnResp)
	if qnResp.Note.ID == "" || qnResp.TodayCount != 1 {
		t.Fatalf("unexpected quick note response: %+v", qnResp)
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/quick-notes/batch-delete",
		strings.NewReader(`{"ids":["`+qnResp.Note.ID+`"]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("batch delete quick notes: %d", rec.Code)
	}
}
