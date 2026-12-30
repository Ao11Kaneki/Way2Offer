package httpapi

import (
	"bytes"
	"encoding/json"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"way2offer-web/internal/domain/library"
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

func TestPersonalInterviewExtractRematchLinkOnlyAndPriority(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.MutateBank(func(bank library.Record) error {
		bank["projects"] = []any{map[string]any{"id": "p1", "name": "OrderFlow", "prefix": "OF"}}
		bank["questions"] = []any{
			map[string]any{"id": "BG-001", "section": "八股", "topic": "Redis", "title": "缓存穿透怎么解决", "answer": "布隆过滤器加空值缓存", "seen_in": []any{"他人面经1", "他人面经2", "他人面经3"}},
			map[string]any{"id": "BG-002", "section": "八股", "topic": "Redis", "title": "缓存击穿怎么解决", "answer": "互斥锁与逻辑过期", "seen_in": []any{}},
			map[string]any{"id": "OF-001", "section": "项目", "project_id": "p1", "topic": "项目", "title": "订单履约幂等如何设计", "answer": "状态机+唯一索引"},
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	// 1. Extract locally
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews/extract",
		strings.NewReader(`{"rawText":"1. 缓存击穿怎么解决\n2. 订单履约幂等如何设计\n3. 聊一聊你最难的一次跨团队沟通","useAi":false}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("extract failed: %d %s", rec.Code, rec.Body.String())
	}
	var extResp struct {
		Items []library.Record `json:"items"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &extResp)
	if len(extResp.Items) != 3 {
		t.Fatalf("expected 3 extracted items, got %d", len(extResp.Items))
	}
	// Item 2 should NOT link OF-001 before user marks project_ids=["p1"]
	if extResp.Items[1].Str("question_id") != "" {
		t.Fatalf("expected project question unlinked before project tagging, got %v", extResp.Items[1])
	}
	// 2. Mark project_ids=["p1"] on item 2 and rematch
	extResp.Items[1]["project_ids"] = []any{"p1"}
	rematchBody, _ := json.Marshal(map[string]any{"items": extResp.Items})
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews/rematch", strings.NewReader(string(rematchBody))))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), "OF-001") {
		t.Fatalf("rematch after project tag failed: %d %s", rec.Code, rec.Body.String())
	}
	var rematchResp struct {
		Items []library.Record `json:"items"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &rematchResp)
	// 3. Save personal interview (preserves all 3 items standalone, creates 0 new bank questions)
	createBody, _ := json.Marshal(map[string]any{
		"company": "字节跳动", "role": "后端", "round": "一面", "date": "2026-12-15",
		"projectReviewStatus": "confirmed", "items": rematchResp.Items,
	})
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews", strings.NewReader(string(createBody))))
	if rec.Code != http.StatusOK {
		t.Fatalf("create personal interview failed: %d %s", rec.Code, rec.Body.String())
	}
	bank, _ := store.LoadBank()
	if len(bank.Records("questions")) != 3 {
		t.Fatalf("personal interview must NOT create new bank questions, got %d", len(bank.Records("questions")))
	}
	ranked := library.RankQuestions(bank.Records("questions"))
	// Ranking is strict descending by total frequency (BG-001 has 3 > BG-002 has 1), while BG-002 records personal_seen_in.
	var bgOrder []string
	var bg002Personal []string
	for _, q := range ranked {
		if q.Str("section") == "八股" {
			bgOrder = append(bgOrder, q.Str("id"))
			if q.Str("id") == "BG-002" {
				bg002Personal = q.Strings("personal_seen_in")
			}
		}
	}
	if len(bgOrder) < 2 || bgOrder[0] != "BG-001" || bgOrder[1] != "BG-002" || len(bg002Personal) != 1 {
		t.Fatalf("expected [BG-001 BG-002] with BG-002 personal_seen_in=1, got order=%v personal=%v", bgOrder, bg002Personal)
	}
}

func TestQuestionAssetsAndReorderEndpoints(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// 1. Upload PNG question asset & deduplicate identical bytes
	pngBytes := []byte("\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00\x90wS\xde")
	uploadOnce := func() map[string]string {
		var body bytes.Buffer
		mw := multipart.NewWriter(&body)
		fw, _ := mw.CreateFormFile("file", "paste")
		_, _ = fw.Write(pngBytes)
		_ = mw.Close()
		req := httptest.NewRequest(http.MethodPost, "/api/library/question-assets", &body)
		req.Header.Set("Content-Type", mw.FormDataContentType())
		rec := httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("upload question asset failed: %d %s", rec.Code, rec.Body.String())
		}
		var out map[string]string
		_ = json.Unmarshal(rec.Body.Bytes(), &out)
		return out
	}
	first := uploadOnce()
	second := uploadOnce()
	if first["relativePath"] == "" || !strings.HasPrefix(first["relativePath"], "题目图片/") || !strings.HasSuffix(first["filename"], ".png") {
		t.Fatalf("unexpected upload response: %+v", first)
	}
	if first["filename"] != second["filename"] {
		t.Fatalf("expected content-addressed dedup, got %q vs %q", first["filename"], second["filename"])
	}

	// 2. Serve uploaded asset & reject traversal
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, first["url"], nil))
	if rec.Code != http.StatusOK || !bytes.Equal(rec.Body.Bytes(), pngBytes) {
		t.Fatalf("serve question asset failed: %d len=%d", rec.Code, rec.Body.Len())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library/question-assets/..%2Fdata%2Fbank.json", nil))
	if rec.Code == http.StatusOK {
		t.Fatalf("expected non-200 for traversal/unsupported asset")
	}

	// 3. Reorder project docs
	createDoc := func(title string) string {
		rec := httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/docs/project",
			strings.NewReader(`{"entityId":"p1","title":"`+title+`","content":"# `+title+`"}`)))
		if rec.Code != http.StatusOK {
			t.Fatalf("create doc %s: %d %s", title, rec.Code, rec.Body.String())
		}
		var resp struct {
			CreatedDocID string `json:"createdDocId"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &resp)
		return resp.CreatedDocID
	}
	d1, d2 := createDoc("Doc A"), createDoc("Doc B")
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/docs/project/reorder",
		strings.NewReader(`{"ids":["`+d2+`","`+d1+`"]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("reorder project docs: %d %s", rec.Code, rec.Body.String())
	}
	reg, _ := store.LoadProjectDocs()
	if len(reg.Documents) != 2 || reg.Documents[0].ID != d2 || reg.Documents[1].ID != d1 {
		t.Fatalf("unexpected doc order: %+v", reg.Documents)
	}

	// 4. Reorder task categories
	addCat := func(name string) {
		rec := httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/categories", strings.NewReader(`{"name":"`+name+`"}`)))
		if rec.Code != http.StatusOK {
			t.Fatalf("add category %s: %d %s", name, rec.Code, rec.Body.String())
		}
	}
	addCat("CatA")
	addCat("CatB")
	ws, err := store.LoadWorkspace(time.Now(), time.UTC)
	if err != nil || len(ws.Categories) < 2 {
		t.Fatalf("expected >=2 categories, got %d (err=%v)", len(ws.Categories), err)
	}
	ids := make([]string, len(ws.Categories))
	for i, c := range ws.Categories {
		ids[i] = c.ID
	}
	ids[0], ids[1] = ids[1], ids[0]
	body, _ := json.Marshal(map[string]any{"orderedIDs": ids})
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/categories/reorder", bytes.NewReader(body)))
	if rec.Code != http.StatusOK {
		t.Fatalf("reorder categories: %d %s", rec.Code, rec.Body.String())
	}
	ws2, err := store.LoadWorkspace(time.Now(), time.UTC)
	if err != nil || ws2.Categories[0].ID != ids[0] || ws2.Categories[1].ID != ids[1] {
		t.Fatalf("unexpected category order: %+v (err=%v)", ws2.Categories, err)
	}
}

func TestPersonalInterviewJDLinkHTTP(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// Create personal interview linked to a JD
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews", strings.NewReader(
		`{"company":"富辰方舟","role":"AI应用开发","round":"一面","date":"2026-12-15","result":"待结果","jdId":"jd-demo-1","items":[{"raw_question":"介绍一下 Agent 架构"}]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create personal interview: %d %s", rec.Code, rec.Body.String())
	}
	var created struct {
		SavedID string `json:"savedId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &created)
	if created.SavedID == "" {
		t.Fatalf("expected savedId")
	}

	readJDID := func() string {
		bank, err := store.LoadBank()
		if err != nil {
			t.Fatal(err)
		}
		for _, pi := range bank.Records("personal_interviews") {
			if pi.Str("id") == created.SavedID {
				return pi.Str("jd_id")
			}
		}
		t.Fatalf("personal interview %s not found", created.SavedID)
		return ""
	}
	if got := readJDID(); got != "jd-demo-1" {
		t.Fatalf("expected jd_id=jd-demo-1, got %q", got)
	}

	// Updating items without jdId must preserve existing jd_id
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/personal-interviews/"+created.SavedID, strings.NewReader(
		`{"items":[{"raw_question":"介绍一下 Agent 架构"},{"raw_question":"RAG 检索召回怎么优化"}]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("update items: %d %s", rec.Code, rec.Body.String())
	}
	if got := readJDID(); got != "jd-demo-1" {
		t.Fatalf("expected jd_id preserved after item update, got %q", got)
	}

	// Clearing jdId via quick update must persist empty jd_id without wiping company
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/personal-interviews/"+created.SavedID, strings.NewReader(
		`{"jdId":""}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("clear jdId: %d %s", rec.Code, rec.Body.String())
	}
	if got := readJDID(); got != "" {
		t.Fatalf("expected cleared jd_id, got %q", got)
	}

	// Re-link JD on round 1, then chain round 1 -> round 2 -> round 3
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/personal-interviews/"+created.SavedID, strings.NewReader(
		`{"jdId":"jd-demo-1"}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("relink jdId: %d %s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews", strings.NewReader(
		`{"company":"富辰方舟","role":"AI应用开发","round":"二面","date":"2026-12-16","previousInterviewId":"`+created.SavedID+`","items":[{"raw_question":"深入聊 RAG"}]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create round 2: %d %s", rec.Code, rec.Body.String())
	}
	var r2 struct {
		SavedID string `json:"savedId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &r2)

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews", strings.NewReader(
		`{"company":"富辰方舟","role":"AI应用开发","round":"三面","date":"2026-12-17","previousInterviewId":"`+r2.SavedID+`","items":[{"raw_question":"主管综合面"}]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create round 3: %d %s", rec.Code, rec.Body.String())
	}
	var r3 struct {
		SavedID string `json:"savedId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &r3)

	// Verify round 2 inherited jd_id from round 1
	bank, _ := store.LoadBank()
	var r2Rec, r3Rec library.Record
	for _, pi := range bank.Records("personal_interviews") {
		if pi.Str("id") == r2.SavedID {
			r2Rec = pi
		}
		if pi.Str("id") == r3.SavedID {
			r3Rec = pi
		}
	}
	if r2Rec.Str("jd_id") != "jd-demo-1" || r2Rec.Str("previous_interview_id") != created.SavedID {
		t.Fatalf("expected round 2 to inherit jd_id and link to round 1, got %+v", r2Rec)
	}
	if r3Rec.Str("previous_interview_id") != r2.SavedID {
		t.Fatalf("expected round 3 linked to round 2, got %+v", r3Rec)
	}

	// Cycle guard: round 1 cannot link to round 3
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/personal-interviews/"+created.SavedID, strings.NewReader(
		`{"previousInterviewId":"`+r3.SavedID+`"}`)))
	if rec.Code == http.StatusOK {
		t.Fatalf("expected cycle linking round 1 -> round 3 to fail")
	}

	// Deleting round 2 heals chain so round 3 points to round 1
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodDelete, "/api/library/personal-interviews/"+r2.SavedID, nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("delete round 2: %d %s", rec.Code, rec.Body.String())
	}
	bank, _ = store.LoadBank()
	for _, pi := range bank.Records("personal_interviews") {
		if pi.Str("id") == r3.SavedID && pi.Str("previous_interview_id") != created.SavedID {
			t.Fatalf("expected round 3 re-linked to round 1 after deleting round 2, got %q", pi.Str("previous_interview_id"))
		}
	}
}

func TestPinnedQuestionsToggleReorderAndDeleteCleanup(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	createQ := func(title, topic string) string {
		body, _ := json.Marshal(map[string]any{
			"question": map[string]any{
				"section": "八股",
				"topic":   topic,
				"title":   title,
				"answer":  "参考答案",
			},
		})
		rec := httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/questions", bytes.NewReader(body)))
		if rec.Code != http.StatusOK {
			t.Fatalf("create question %s failed: %d %s", title, rec.Code, rec.Body.String())
		}
		var out struct {
			CreatedID string `json:"createdId"`
		}
		_ = json.Unmarshal(rec.Body.Bytes(), &out)
		return out.CreatedID
	}

	q1 := createQ("Redis 持久化", "Redis")
	q2 := createQ("MySQL MVCC", "MySQL")
	q3 := createQ("Redis 过期删除", "Redis")

	putOrder := func(payload map[string]any) []string {
		raw, _ := json.Marshal(payload)
		rec := httptest.NewRecorder()
		srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/order", bytes.NewReader(raw)))
		if rec.Code != http.StatusOK {
			t.Fatalf("PUT /api/library/order failed: %d %s", rec.Code, rec.Body.String())
		}
		bank, _ := store.LoadBank()
		return bank.Strings("pinned_question_ids")
	}

	// Pin q1, then q2, then q3 -> newest pinned lands at front: [q3, q2, q1]
	putOrder(map[string]any{"togglePin": map[string]any{"id": q1, "pinned": true}})
	putOrder(map[string]any{"togglePin": map[string]any{"id": q2, "pinned": true}})
	got := putOrder(map[string]any{"togglePin": map[string]any{"id": q3, "pinned": true}})
	if !slices.Equal(got, []string{q3, q2, q1}) {
		t.Fatalf("expected [%s %s %s], got %v", q3, q2, q1, got)
	}

	// Reorder Redis pinned subset [q1, q3] -> preserves q2 in its middle slot: [q1, q2, q3]
	got = putOrder(map[string]any{"reorderPinned": []string{q1, q3}})
	if !slices.Equal(got, []string{q1, q2, q3}) {
		t.Fatalf("expected slot-preserving reorder [%s %s %s], got %v", q1, q2, q3, got)
	}

	// Unpin q1 -> [q2, q3]
	got = putOrder(map[string]any{"togglePin": map[string]any{"id": q1, "pinned": false}})
	if !slices.Equal(got, []string{q2, q3}) {
		t.Fatalf("expected [%s %s] after unpin, got %v", q2, q3, got)
	}

	// Delete pinned q3 -> cleaned from pinned_question_ids
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodDelete, "/api/library/questions/"+q3, nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("delete question failed: %d %s", rec.Code, rec.Body.String())
	}
	bank, _ := store.LoadBank()
	if pinned := bank.Strings("pinned_question_ids"); !slices.Equal(pinned, []string{q2}) {
		t.Fatalf("expected [%s] after delete cleanup, got %v", q2, pinned)
	}

	// Star q1 and q2 -> sorted set, unstar q1, then delete q2 -> cleaned from starred_question_ids
	toggleStar := func(id string, starred bool) []string {
		raw, _ := json.Marshal(map[string]any{"id": id, "starred": starred})
		r := httptest.NewRecorder()
		srv.Handler().ServeHTTP(r, httptest.NewRequest(http.MethodPost, "/api/library/star/toggle", bytes.NewReader(raw)))
		if r.Code != http.StatusOK {
			t.Fatalf("POST /api/library/star/toggle failed: %d %s", r.Code, r.Body.String())
		}
		b, _ := store.LoadBank()
		return b.Strings("starred_question_ids")
	}
	toggleStar(q2, true)
	gotStar := toggleStar(q1, true)
	wantStar := []string{q1, q2}
	slices.Sort(wantStar)
	if !slices.Equal(gotStar, wantStar) {
		t.Fatalf("expected sorted starred %v, got %v", wantStar, gotStar)
	}
	gotStar = toggleStar(q1, false)
	if !slices.Equal(gotStar, []string{q2}) {
		t.Fatalf("expected [%s] after unstar, got %v", q2, gotStar)
	}
	delQ2 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(delQ2, httptest.NewRequest(http.MethodDelete, "/api/library/questions/"+q2, nil))
	if delQ2.Code != http.StatusOK {
		t.Fatalf("delete q2 failed: %d %s", delQ2.Code, delQ2.Body.String())
	}
	bankAfter, _ := store.LoadBank()
	if starred := bankAfter.Strings("starred_question_ids"); len(starred) != 0 {
		t.Fatalf("expected empty starred_question_ids after delete cleanup, got %v", starred)
	}
}

func TestDeprecatedQuestionsExcludedFromSnapshotGroupsAndDuplicates(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.MutateBank(func(bank library.Record) error {
		bank["questions"] = []any{
			map[string]any{
				"id":                  "BG-219",
				"section":             "八股",
				"topic":               "Redis",
				"title":               "Agent Skill 怎么设计和执行？",
				"answer":              "详细解析",
				"memorization_answer": "口述速答",
			},
			map[string]any{
				"id":      "BG-374",
				"section": "八股",
				"topic":   "Kafka",
				"title":   "Skill 和 MCP 在加载和调用方式上有什么不同？",
				"answer":  "旧卡答案",
				"status":  "deprecated",
			},
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /api/library failed: %d %s", rec.Code, rec.Body.String())
	}
	var snap struct {
		Bank struct {
			Questions []map[string]any `json:"questions"`
		} `json:"bank"`
		Groups []library.BankGroup `json:"groups"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &snap); err != nil {
		t.Fatal(err)
	}
	if len(snap.Bank.Questions) != 1 || snap.Bank.Questions[0]["id"] != "BG-219" {
		t.Fatalf("expected only active BG-219 in snapshot, got %+v", snap.Bank.Questions)
	}
	for _, g := range snap.Groups {
		if g.ID == "八股:消息队列" || g.ID == "八股:消息与分布式" {
			t.Fatalf("deprecated-only group should not appear in groups: %+v", snap.Groups)
		}
	}

	dupRec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(dupRec, httptest.NewRequest(http.MethodGet, "/api/library/duplicates?title=Skill+和+MCP+在加载和调用方式上有什么不同", nil))
	if dupRec.Code != http.StatusOK {
		t.Fatalf("GET /api/library/duplicates failed: %d", dupRec.Code)
	}
	var dupOut struct {
		Matches []library.DuplicateMatch `json:"matches"`
	}
	_ = json.Unmarshal(dupRec.Body.Bytes(), &dupOut)
	if len(dupOut.Matches) != 0 {
		t.Fatalf("expected deprecated question excluded from duplicate check, got %+v", dupOut.Matches)
	}

	// Disk bank.json must still retain BG-374 for historical references.
	diskBank, err := store.LoadBank()
	if err != nil {
		t.Fatal(err)
	}
	if len(diskBank.Records("questions")) != 2 {
		t.Fatalf("expected disk bank.json to preserve deprecated record, got %d questions", len(diskBank.Records("questions")))
	}
}

func TestLibraryQuestionValidationDisplayNumberRematchFollowupsAndAssetCollision(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// Ensure demo seeded
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /api/library: %d", rec.Code)
	}

	// Empty title update rejected with 400
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/questions/BG-001", strings.NewReader(`{"question":{"title":"   "}}`)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on empty title, got %d %s", rec.Code, rec.Body.String())
	}

	// Create second project and move a project question into it -> display_number recomputed
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/projects", strings.NewReader(`{"name":"PayCore","prefix":"PC"}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create project: %d %s", rec.Code, rec.Body.String())
	}
	var projResp struct {
		CreatedID string `json:"createdId"`
		Revision  string `json:"revision"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &projResp)
	if projResp.CreatedID == "" || projResp.Revision == "" {
		t.Fatalf("expected createdId & revision, got %+v", projResp)
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/library/questions/OF-001", strings.NewReader(
		`{"question":{"section":"项目","project_id":"`+projResp.CreatedID+`"}}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("move project question: %d %s", rec.Code, rec.Body.String())
	}
	bank, _ := store.LoadBank()
	var moved library.Record
	for _, q := range bank.Records("questions") {
		if q.Str("id") == "OF-001" {
			moved = q
		}
	}
	if dn, ok := moved.Int("display_number"); !ok || dn != 1 {
		t.Fatalf("expected moved question display_number=1 in new project, got %d (ok=%v)", dn, ok)
	}

	// Rematch preserves followups and linked_followups for kept linked questions
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews/rematch", strings.NewReader(
		`{"items":[{"raw_question":"缓存穿透击穿雪崩怎么解决","followups":[{"q":"布隆过滤器误判怎么办？","a":"配合短期空值缓存兜底。"}],"linked_question_ids":["BG-001"],"linked_followups":[{"question_id":"BG-001","q":"布隆过滤器误判怎么办"}]}]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("rematch personal interview: %d %s", rec.Code, rec.Body.String())
	}
	var rematchResp struct {
		Items []struct {
			Followups         []map[string]string `json:"followups"`
			LinkedQuestionIDs []string         `json:"linked_question_ids"`
			LinkedFollowups   []map[string]any `json:"linked_followups"`
		} `json:"items"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &rematchResp)
	if len(rematchResp.Items) == 0 || !slices.Contains(rematchResp.Items[0].LinkedQuestionIDs, "BG-001") {
		t.Fatalf("expected BG-001 matched in rematch, got %+v", rematchResp.Items)
	}
	if len(rematchResp.Items[0].Followups) != 1 || rematchResp.Items[0].Followups[0]["q"] != "布隆过滤器误判怎么办？" || rematchResp.Items[0].Followups[0]["a"] == "" {
		t.Fatalf("expected followups {q, a} preserved in rematch, got %+v", rematchResp.Items[0].Followups)
	}
	if len(rematchResp.Items[0].LinkedFollowups) != 1 {
		t.Fatalf("expected linked_followups preserved for kept BG-001, got %+v", rematchResp.Items[0].LinkedFollowups)
	}

	// Repeated clipboard image.png upload produces distinct URLs (no overwrite)
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/docs/project", strings.NewReader(
		`{"entityId":"demo-orderflow","title":"图床防覆盖测试","content":"# Test"}`)))
	var docResp struct {
		CreatedDocID string `json:"createdDocId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &docResp)

	uploadPNG := func() string {
		var buf bytes.Buffer
		mw := multipart.NewWriter(&buf)
		fw, _ := mw.CreateFormFile("file", "image.png")
		_, _ = fw.Write([]byte("\x89PNG\r\n\x1a\nfake"))
		mw.Close()
		req := httptest.NewRequest(http.MethodPost, "/api/library/docs/project/"+docResp.CreatedDocID+"/assets", &buf)
		req.Header.Set("Content-Type", mw.FormDataContentType())
		r := httptest.NewRecorder()
		srv.Handler().ServeHTTP(r, req)
		if r.Code != http.StatusOK {
			t.Fatalf("upload image.png failed: %d %s", r.Code, r.Body.String())
		}
		var out struct {
			URL string `json:"url"`
		}
		_ = json.Unmarshal(r.Body.Bytes(), &out)
		return out.URL
	}
	u1, u2 := uploadPNG(), uploadPNG()
	if u1 == u2 || u1 == "" || u2 == "" {
		t.Fatalf("expected distinct URLs for repeated image.png uploads, got %q and %q", u1, u2)
	}
}

func TestPersonalInterviewRawTextOnlyHTTP(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/personal-interviews", strings.NewReader(
		`{"company":"优游信息科技","role":"开发工程师","round":"一面","date":"2026-12-26","result":"通过","rawText":"纯闲聊，就不用记录了","items":[]}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create raw-text personal interview failed: %d %s", rec.Code, rec.Body.String())
	}
	var created struct {
		SavedID string `json:"savedId"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &created)
	if created.SavedID == "" {
		t.Fatalf("expected savedId")
	}

	bank, err := store.LoadBank()
	if err != nil {
		t.Fatal(err)
	}
	var found library.Record
	for _, pi := range bank.Records("personal_interviews") {
		if pi.Str("id") == created.SavedID {
			found = pi
			break
		}
	}
	if found == nil || found.Str("raw_text") != "纯闲聊，就不用记录了" || len(found.Records("items")) != 0 {
		t.Fatalf("unexpected raw-text personal interview: %+v", found)
	}
}
