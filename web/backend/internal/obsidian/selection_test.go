package obsidian

import (
	"archive/zip"
	"bytes"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

func TestSelectedVaultFolders(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	sel := Selection{ProjectsDir: true}
	data, _, err := ExportSelectedZIP(store, sel)
	if err != nil {
		t.Fatal(err)
	}
	z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if err != nil {
		t.Fatal(err)
	}
	if len(z.File) == 0 {
		t.Fatal("empty export")
	}
	for _, f := range z.File {
		if !strings.HasPrefix(f.Name, RootName+"/"+ProjectsDir+"/") {
			t.Fatal(f.Name)
		}
	}
	vault := t.TempDir()
	initial, err := SyncToDir(store, vault)
	if err != nil {
		t.Fatal(err)
	}
	result, err := SyncSelected(store, vault, sel)
	if err != nil {
		t.Fatal(err)
	}
	if result.PrunedFiles != 0 || result.TotalFiles >= initial.TotalFiles {
		t.Fatal(result)
	}
	if _, err = os.Stat(filepath.Join(initial.TargetDir, AllBankDir, "_目录.md")); err != nil {
		t.Fatal(err)
	}
	manifest, err := os.ReadFile(filepath.Join(initial.TargetDir, ManifestFileName))
	if err != nil || !bytes.Contains(manifest, []byte(AllBankDir+"/_目录.md")) {
		t.Fatal("unselected folder lost from manifest", err)
	}
}

func TestObsidianKnowledgeOnlyStripsUnexportedPracticeLinks(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	_, err = store.MutateBank(func(bank library.Record) error {
		bank["projects"] = []any{map[string]any{"id": "p1", "name": "OrderFlow", "prefix": "OF"}}
		bank["questions"] = []any{
			map[string]any{
				"id": "BG-001", "title": "缓存穿透", "section": "八股", "topic": "Redis",
				"answer":              "布隆过滤器与空值缓存。",
				"memorization_answer": "核心是布隆过滤器和空值缓存。",
				"practice_links": []any{
					map[string]any{"kind": "project", "entity_id": "p1", "entity_name": "OrderFlow", "content": "OrderFlow 实测拦截 99% 非法请求。", "oral_hook": "在我的 OrderFlow 项目里用布隆兜底。"},
				},
			},
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}

	readQ := func(sel Selection) string {
		data, _, err := ExportSelectedZIP(store, sel)
		if err != nil {
			t.Fatal(err)
		}
		z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
		if err != nil {
			t.Fatal(err)
		}
		for _, f := range z.File {
			if strings.HasSuffix(f.Name, "/BG-001.md") {
				rc, _ := f.Open()
				b, _ := io.ReadAll(rc)
				_ = rc.Close()
				return string(b)
			}
		}
		t.Fatal("BG-001.md not found")
		return ""
	}

	onlyKB := readQ(Selection{KnowledgeDir: true})
	if strings.Contains(onlyKB, "OrderFlow") {
		t.Fatalf("knowledge-only Obsidian export should omit project practice_links:\n%s", onlyKB)
	}
	withProj := readQ(Selection{KnowledgeDir: true, ProjectsDir: true})
	if !strings.Contains(withProj, "项目实战联动（OrderFlow）") || !strings.Contains(withProj, "在我的 OrderFlow 项目里用布隆兜底") {
		t.Fatalf("knowledge+projects Obsidian export should render practice_links & oral_hook:\n%s", withProj)
	}
}
