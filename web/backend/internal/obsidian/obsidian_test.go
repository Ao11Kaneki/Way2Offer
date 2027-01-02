package obsidian

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

func TestObsidianExportZIPAndSafeSync(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	bank, err := store.LoadBank()
	if err != nil {
		t.Fatal(err)
	}
	qs := bank.Records("questions")
	if len(qs) == 0 {
		t.Fatal("expected seed questions")
	}
	firstDisp := qs[0].StrFallback("display_id", qs[0].Str("id"))

	// Create a panoramic project doc referencing the first question ID + an image asset
	stored := "doc1.md"
	docMD := "# 架构全景\n\n重点参考 " + firstDisp + " 的防超卖链路。\n\n```go\n// code block token " + firstDisp + " stays raw\n```\n"
	if err := storage.WriteFileAtomic(filepath.Join(store.DocStorageDir("project"), stored), []byte(docMD), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteFileAtomic(filepath.Join(store.DocStorageDir("project"), "_assets", "doc1", "arch.svg"), []byte("<svg/>"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteJSONAtomic(store.ProjectDocsRegistryPath(), library.ProjectDocsRegistry{
		SchemaVersion: 1,
		LinkQuestions: true,
		Documents:     []library.ProjectDoc{{ID: "doc1", ProjectID: "proj-order", Title: "OrderFlow 全景", Mode: "copied", StoredFile: &stored}},
	}); err != nil {
		t.Fatal(err)
	}

	// 1. Export ZIP
	zipBytes, stats, err := ExportZIP(store)
	if err != nil {
		t.Fatalf("ExportZIP: %v", err)
	}
	if stats.TotalFiles < 6 {
		t.Fatalf("expected >=6 files in Obsidian ZIP, got %+v", stats)
	}
	zr, err := zip.NewReader(bytes.NewReader(zipBytes), int64(len(zipBytes)))
	if err != nil {
		t.Fatal(err)
	}
	foundDoc := false
	foundAsset := false
	foundTwoLevelKnowledge := false
	for _, f := range zr.File {
		if strings.Contains(f.Name, "/"+KnowledgeDir+"/") && strings.HasSuffix(f.Name, ".md") && !strings.HasSuffix(f.Name, "/_目录.md") {
			// RootName/04_八股题库/01_八股题库-<大类>/01_<小类>/<stem>.md -> 5 path segments
			if len(strings.Split(f.Name, "/")) == 5 {
				foundTwoLevelKnowledge = true
			}
		}
		if strings.HasSuffix(f.Name, "OrderFlow 全景.md") {
			foundDoc = true
			rc, _ := f.Open()
			var buf bytes.Buffer
			_, _ = buf.ReadFrom(rc)
			_ = rc.Close()
			text := buf.String()
			if !strings.Contains(text, "[[" ) || !strings.Contains(text, "|"+firstDisp+"]]") {
				t.Fatalf("expected wikilink conversion for %s, got:\n%s", firstDisp, text)
			}
			if strings.Contains(text, "// code block token [[") {
				t.Fatalf("must NOT convert wikilinks inside code fence:\n%s", text)
			}
		}
		if strings.HasSuffix(f.Name, "_assets/doc1/arch.svg") {
			foundAsset = true
		}
	}
	if !foundDoc || !foundAsset || !foundTwoLevelKnowledge {
		t.Fatalf("missing doc (%v), asset (%v), or 2-level knowledge path (%v) in ZIP", foundDoc, foundAsset, foundTwoLevelKnowledge)
	}

	// 2. Direct Sync to vault directory + idempotent re-sync + personal note guard
	vaultDir := t.TempDir()
	s1, err := SyncToDir(store, vaultDir)
	if err != nil {
		t.Fatalf("SyncToDir 1: %v", err)
	}
	if s1.SyncedFiles != s1.TotalFiles || s1.SyncedFiles == 0 {
		t.Fatalf("expected initial sync to write all files: %+v", s1)
	}
	s2, err := SyncToDir(store, vaultDir)
	if err != nil {
		t.Fatalf("SyncToDir 2: %v", err)
	}
	if s2.SyncedFiles != 0 {
		t.Fatalf("expected 0 writes on unchanged second sync, got %+v", s2)
	}

	// Personal file without way2offer: true marker must block overwrite
	conflictPath := filepath.Join(s1.TargetDir, AllBankDir, "_目录.md")
	if err := os.WriteFile(conflictPath, []byte("# My personal index\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := SyncToDir(store, vaultDir); err == nil || !strings.Contains(err.Error(), "个人笔记") {
		t.Fatalf("expected personal file overwrite guard, got %v", err)
	}
}

func TestRenderQuestionMarkdownOralAndDetail(t *testing.T) {
	q := library.Record{
		"id":                  "BG-901",
		"title":               "为什么用 B+ 树？",
		"section":             "八股",
		"topic":               "MySQL",
		"memorization_answer": "核心就是降树高少磁盘 IO，叶子链表适合范围查询。",
		"answer":              "详细对比红黑树、B 树与 Hash 索引。",
	}
	md := renderQuestionMarkdown(q, "数据库与事务", questionRenderOptions{includeProjectLinks: true, includeExperienceLinks: true})
	oralIdx := strings.Index(md, "**口述速答**")
	detailIdx := strings.Index(md, "**详细解析**")
	if oralIdx < 0 || detailIdx < 0 || oralIdx >= detailIdx {
		t.Fatalf("expected 口述速答 before 详细解析, got:\n%s", md)
	}
	if !strings.Contains(md, "核心就是降树高少磁盘 IO") || !strings.Contains(md, "详细对比红黑树") {
		t.Fatalf("missing oral or detail content:\n%s", md)
	}
}

func TestObsidianExportsBankAndFreeSessionsIntoStudyAndReviewsDir(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	// Seed 1 memorization list, 1 finished bank session, and 1 finished external AI free session
	if err := store.SaveMemorization("m1", library.Record{
		"memorization_id": "m1", "day": "2026-12-29", "role": "后端",
		"questions": []any{map[string]any{"id": "Q-1", "title": "Redis 持久化", "answer": "RDB 与 AOF"}},
	}); err != nil {
		t.Fatal(err)
	}
	if err := store.SaveSession("s1", library.Record{
		"session_id": "s1", "status": "finished", "created_at": "2026-12-28T10:00:00Z", "finished_at": "2026-12-28T10:30:00Z",
		"role": "后端", "summary": "整体稳健",
		"events": []any{map[string]any{"event_id": "E1", "question_id": "Q-1", "title": "索引原理", "score": float64(85), "feedback": "不错"}},
	}); err != nil {
		t.Fatal(err)
	}
	score := 58
	if err := store.SaveFreeSession(interview.FreeSession{
		ID: "ext-123456", CreatedAt: "2026-12-13T07:53:00Z", FinishedAt: "2026-12-13T07:53:00Z",
		CompanyName: "富辰方舟", Role: "AI应用开发", RoundTitle: "技术一面", QuestionCount: 1,
		ProviderName: "外部 AI", Source: "externalReceipt", Active: false,
		ResultSummary: &interview.FreeResultSummary{
			OverallScore: &score, HireRecommendation: "待定", Summary: "基础尚可",
			Questions: []interview.FreeQuestionReview{{ID: "q1", Title: "RAG 检索重排", Score: &score, Feedback: "补充细节"}},
		},
	}); err != nil {
		t.Fatal(err)
	}

	vault := t.TempDir()
	stats, err := SyncSelected(store, vault, Selection{ListsDir: true})
	if err != nil {
		t.Fatalf("SyncSelected: %v", err)
	}
	if stats.SyncedFiles < 3 {
		t.Fatalf("expected >= 3 exported study/review docs, got %+v", stats)
	}
	entries, err := os.ReadDir(filepath.Join(stats.TargetDir, ListsDir))
	if err != nil {
		t.Fatalf("read %s: %v", ListsDir, err)
	}
	if len(entries) != 3 {
		t.Fatalf("expected 3 files in %s (memorization + bank session + free session), got %d", ListsDir, len(entries))
	}
	var joined string
	for _, e := range entries {
		b, _ := os.ReadFile(filepath.Join(stats.TargetDir, ListsDir, e.Name()))
		joined += "\n" + string(b)
	}
	for _, want := range []string{"Redis 持久化", "知识库模拟面试复盘", "外部 AI 模拟面试复盘：富辰方舟 · AI应用开发", "RAG 检索重排"} {
		if !strings.Contains(joined, want) {
			t.Fatalf("expected exported docs to contain %q", want)
		}
	}
}
