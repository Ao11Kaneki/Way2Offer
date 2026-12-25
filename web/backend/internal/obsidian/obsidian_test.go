package obsidian

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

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
	for _, f := range zr.File {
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
	if !foundDoc || !foundAsset {
		t.Fatalf("missing doc (%v) or asset (%v) in ZIP", foundDoc, foundAsset)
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
	md := renderQuestionMarkdown(q, "数据库与事务")
	oralIdx := strings.Index(md, "**口述速答**")
	detailIdx := strings.Index(md, "**详细解析**")
	if oralIdx < 0 || detailIdx < 0 || oralIdx >= detailIdx {
		t.Fatalf("expected 口述速答 before 详细解析, got:\n%s", md)
	}
	if !strings.Contains(md, "核心就是降树高少磁盘 IO") || !strings.Contains(md, "详细对比红黑树") {
		t.Fatalf("missing oral or detail content:\n%s", md)
	}
}
