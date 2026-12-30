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

func TestStep6BackupObsidianAndImportWorkbenchHTTP(t *testing.T) {
	obsDir := t.TempDir()
	store, err := storage.New(t.TempDir(), obsDir)
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}

	// Seed workspace + library + quick note
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/workspace", nil))
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library", nil))
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/quick-notes", strings.NewReader(`{"title":"Step6 Note","content":"roundtrip ok"}`)))
	if rec.Code != http.StatusOK {
		t.Fatalf("create note: %d %s", rec.Code, rec.Body.String())
	}

	// 1. Import JSON bundle: dryRun preview -> real commit
	bundlePayload := `{"dryRun":true,"duplicateStrategy":"skip","addToMemorization":true,"questions":[{"title":"Raft 选举流程与脑裂预防","section":"八股","topic":"分布式","answer":"通过任期号与多数派投票保证选主唯一性。"}],"personal_interview":{"company":"美团","position":"后端开发","round":"技术一面","result":"通过","summary":"重点考察 Raft 与 Redis。"}}`
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/import-bundle", strings.NewReader(bundlePayload)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"addCount":1`) {
		t.Fatalf("bundle dryRun failed: %d %s", rec.Code, rec.Body.String())
	}

	commitPayload := strings.Replace(bundlePayload, `"dryRun":true`, `"dryRun":false`, 1)
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/import-bundle", strings.NewReader(commitPayload)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"added":1`) {
		t.Fatalf("bundle commit failed: %d %s", rec.Code, rec.Body.String())
	}

	// Second dryRun detects duplicate
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/library/import-bundle", strings.NewReader(bundlePayload)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"skipCount":1`) {
		t.Fatalf("expected duplicate detection skipCount=1, got %d %s", rec.Code, rec.Body.String())
	}

	// 2. Bulk Markdown + companion SVG upload
	var mbuf bytes.Buffer
	mw := multipart.NewWriter(&mbuf)
	_ = mw.WriteField("kind", "project")
	_ = mw.WriteField("entityId", "proj-order")
	_ = mw.WriteField("title", "高并发压测复盘")
	mdPart, _ := mw.CreateFormFile("markdown", "loadtest.md")
	_, _ = mdPart.Write([]byte("# 压测图\n\n![arch](arch.svg)\n"))
	imgPart, _ := mw.CreateFormFile("assets", "arch.svg")
	_, _ = imgPart.Write([]byte(`<svg xmlns="http://www.w3.org/2000/svg"></svg>`))
	_ = mw.Close()

	req := httptest.NewRequest(http.MethodPost, "/api/library/import-markdown", &mbuf)
	req.Header.Set("Content-Type", mw.FormDataContentType())
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"assetCount":1`) {
		t.Fatalf("markdown bundle upload failed: %d %s", rec.Code, rec.Body.String())
	}

	// 3. Export .w2obackup -> Inspect -> Import into a fresh server
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/backup/content", nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"knowledge_bank"`) {
		t.Fatalf("backup content failed: %d %s", rec.Code, rec.Body.String())
	}

	// Partial HTTP export (?parts=knowledge_bank) + inspect
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/backup/export?parts=knowledge_bank", nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Header().Get("Content-Disposition"), "-partial.w2obackup") {
		t.Fatalf("partial backup export failed: %d %v", rec.Code, rec.Header())
	}
	var pbuf bytes.Buffer
	pw := multipart.NewWriter(&pbuf)
	pfpart, _ := pw.CreateFormFile("file", "partial.w2obackup")
	_, _ = pfpart.Write(rec.Body.Bytes())
	_ = pw.Close()
	req = httptest.NewRequest(http.MethodPost, "/api/backup/inspect", &pbuf)
	req.Header.Set("Content-Type", pw.FormDataContentType())
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"availableParts":["knowledge_bank"]`) {
		t.Fatalf("partial backup inspect failed: %d %s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/backup/export", nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Header().Get("Content-Disposition"), ".w2obackup") {
		t.Fatalf("backup export failed: %d %v", rec.Code, rec.Header())
	}
	archiveBytes := rec.Body.Bytes()

	// Inspect
	var ibuf bytes.Buffer
	iw := multipart.NewWriter(&ibuf)
	fpart, _ := iw.CreateFormFile("file", "test.w2obackup")
	_, _ = fpart.Write(archiveBytes)
	_ = iw.Close()
	req = httptest.NewRequest(http.MethodPost, "/api/backup/inspect", &ibuf)
	req.Header.Set("Content-Type", iw.FormDataContentType())
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"containsInterviewLibrary":true`) {
		t.Fatalf("backup inspect failed: %d %s", rec.Code, rec.Body.String())
	}

	// Import into fresh server
	store2, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv2, _ := NewServer(store2, "")
	var imBuf bytes.Buffer
	imw := multipart.NewWriter(&imBuf)
	fpart2, _ := imw.CreateFormFile("file", "test.w2obackup")
	_, _ = fpart2.Write(archiveBytes)
	_ = imw.WriteField("workspace", "true")
	_ = imw.WriteField("quickNotes", "true")
	_ = imw.WriteField("interview", "true")
	_ = imw.WriteField("preferences", "true")
	_ = imw.Close()
	req = httptest.NewRequest(http.MethodPost, "/api/backup/import", &imBuf)
	req.Header.Set("Content-Type", imw.FormDataContentType())
	rec = httptest.NewRecorder()
	srv2.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"rollbackBackupFile"`) {
		t.Fatalf("backup import failed: %d %s", rec.Code, rec.Body.String())
	}

	// Verify restored note & Raft question on server 2
	rec = httptest.NewRecorder()
	srv2.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/quick-notes", nil))
	if !strings.Contains(rec.Body.String(), "Step6 Note") {
		t.Fatalf("restored quick note missing: %s", rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv2.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/library", nil))
	if !strings.Contains(rec.Body.String(), "Raft 选举流程与脑裂预防") {
		t.Fatalf("restored imported question missing")
	}

	// Snapshots endpoint lists automatic rollback backup
	rec = httptest.NewRecorder()
	srv2.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/backup/snapshots", nil))
	var snapResp struct {
		Snapshots []any `json:"snapshots"`
	}
	_ = json.Unmarshal(rec.Body.Bytes(), &snapResp)
	if len(snapResp.Snapshots) == 0 {
		t.Fatalf("expected >=1 rollback snapshot, got %s", rec.Body.String())
	}

	// 4. Obsidian ZIP export & direct mounted sync
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/obsidian/export-zip", nil))
	if rec.Code != http.StatusOK || rec.Header().Get("Content-Type") != "application/zip" || rec.Body.Len() < 100 {
		t.Fatalf("obsidian export-zip failed: %d len=%d", rec.Code, rec.Body.Len())
	}

	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPost, "/api/obsidian/sync", nil))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"syncedFiles"`) {
		t.Fatalf("obsidian sync failed: %d %s", rec.Code, rec.Body.String())
	}

	// 5. Configure Obsidian directory via API (valid dir, invalid dir rejected, overlapping DataDir rejected)
	newVault := t.TempDir()
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/obsidian/directory", strings.NewReader(`{"directory":`+jsonQuote(newVault)+`}`)))
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"obsidianConfigured":true`) {
		t.Fatalf("set obsidian directory failed: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/obsidian/content", nil))
	if !strings.Contains(rec.Body.String(), newVault) {
		t.Fatalf("expected updated obsidian dir in /api/obsidian/content, got %s", rec.Body.String())
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/obsidian/directory", strings.NewReader(`{"directory":"/nonexistent-way2offer-path-xyz"}`)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for nonexistent dir, got %d", rec.Code)
	}
	rec = httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodPut, "/api/obsidian/directory", strings.NewReader(`{"directory":`+jsonQuote(store.DataDir)+`}`)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for overlapping DataDir, got %d", rec.Code)
	}
}

func jsonQuote(s string) string {
	b, _ := json.Marshal(s)
	return string(b)
}
