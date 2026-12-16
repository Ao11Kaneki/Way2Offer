package syncproto_test

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/syncproto"
)

func copyDir(t *testing.T, src, dst string) {
	t.Helper()
	err := filepath.WalkDir(src, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(src, p)
		target := filepath.Join(dst, rel)
		if d.IsDir() {
			return os.MkdirAll(target, 0o755)
		}
		raw, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		return os.WriteFile(target, raw, 0o644)
	})
	if err != nil {
		t.Fatalf("copyDir: %v", err)
	}
}

func TestQuickNotesAndLibraryCanonicalInvariance(t *testing.T) {
	fixtureDir := filepath.Join("testdata", "m0-fixture")
	qnRaw, err := os.ReadFile(filepath.Join(fixtureDir, "quick-notes.json"))
	if err != nil {
		t.Fatalf("read quick-notes: %v", err)
	}
	_, qnBytes, qnSHA, err := syncproto.CanonicalizeQuickNotes(qnRaw)
	if err != nil {
		t.Fatalf("CanonicalizeQuickNotes: %v", err)
	}
	if !strings.Contains(string(qnBytes), `"dddddddd-dddd-4ddd-8ddd-ddddddddddd1"`) {
		t.Fatalf("expected lowercase UUID in canonical quick notes: %s", qnBytes)
	}
	if len(qnSHA) != 64 {
		t.Fatalf("unexpected sha256 %q", qnSHA)
	}

	libA := filepath.Join(t.TempDir(), "libA")
	libB := filepath.Join(t.TempDir(), "libB")
	copyDir(t, filepath.Join(fixtureDir, "library"), libA)
	copyDir(t, filepath.Join(fixtureDir, "library"), libB)

	canonA, bytesA, shaA, err := syncproto.CanonicalizeLibraryDir(libA)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir(A): %v", err)
	}
	docsA := canonA["documents"].(map[string]any)
	blobsA := canonA["blobs"].(map[string]any)
	for _, mustHaveDoc := range []string{
		"data/bank.json", "data/project-docs.json", "data/experience-docs.json",
		"data/resumes.json", "data/job_descriptions.json", "面经/批量草稿.json",
		"data/plans/2026-12-14-plan.json",
		"练习记录/sessions/2026-12-14-100000-abc123.json",
		"练习记录/memorization/2026-12-14-110000-def456.json",
		"练习记录/free_sessions/free-2026-12-14-01.json",
		"面经/导入记录/20261210-120000-000001.json",
	} {
		if _, ok := docsA[mustHaveDoc]; !ok {
			t.Errorf("missing expected business document %q", mustHaveDoc)
		}
	}
	for _, mustHaveBlob := range []string{
		"项目文档/OrderFlow全景.md", "项目文档/_assets/doc-of-1/arch.svg",
		"实习正职文档/实习复盘.md", "个人简历/demo-resume.md",
		"面经/原文/2026-12-10 示例公司 一面.md",
		"面经/应用草稿/draft-1.md", "面经/.待识别图片/capture-1.svg",
	} {
		if _, ok := blobsA[mustHaveBlob]; !ok {
			t.Errorf("missing expected business blob %q", mustHaveBlob)
		}
	}
	for _, forbidden := range []string{"coach-config", "codetop-cache", "export-pending", "backups/bank-old", "/Users/demo-mac", "prof-local-mac", "link_questions"} {
		if strings.Contains(string(bytesA), forbidden) {
			t.Errorf("canonical library leaked non-business token %q", forbidden)
		}
	}

	// Mutate ONLY device_config and rebuildable_cache fields in libB; canonical output must stay byte-identical.
	mutateJSONFile(t, filepath.Join(libB, "data", "coach-config.json"), func(m map[string]any) {
		m["memorize_dir"] = "/Different/Device/Vault"
		m["pass_score"] = 85
	})
	mutateJSONFile(t, filepath.Join(libB, "data", "project-docs.json"), func(m map[string]any) {
		m["link_questions"] = false
		docs := m["documents"].([]any)
		docs[1].(map[string]any)["source_path"] = "/Different/Machine/design.md"
	})
	mutateJSONFile(t, filepath.Join(libB, "data", "bank.json"), func(m map[string]any) {
		m["codetop_seeded_version"] = 99
		m["projects"].([]any)[0].(map[string]any)["source_root"] = "/Other/Mac/OrderFlow"
		m["experiences"].([]any)[0].(map[string]any)["workspace_root"] = "/Other/Mac/Work"
	})
	mutateJSONFile(t, filepath.Join(libB, "练习记录", "free_sessions", "free-2026-12-14-01.json"), func(m map[string]any) {
		m["profileID"] = "different-device-profile"
	})
	mutateJSONFile(t, filepath.Join(libB, "面经", "导入记录", "20261210-120000-000001.json"), func(m map[string]any) {
		ev := m["reviews"].([]any)[0].(map[string]any)["review"].(map[string]any)["evidence"].([]any)[0].(map[string]any)
		ev["path"] = "/Other/Machine/deduct.go"
	})

	_, bytesB, shaB, err := syncproto.CanonicalizeLibraryDir(libB)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir(B): %v", err)
	}
	if shaA != shaB || string(bytesA) != string(bytesB) {
		t.Fatalf("device-only mutations changed canonical library digest: A=%s B=%s", shaA, shaB)
	}

	// 八股 questions with arbitrary number of followups canonicalize without any new manifest fields.
	libC := filepath.Join(t.TempDir(), "libC")
	copyDir(t, filepath.Join(fixtureDir, "library"), libC)
	mutateJSONFile(t, filepath.Join(libC, "data", "bank.json"), func(m map[string]any) {
		qs := m["questions"].([]any)
		for _, item := range qs {
			q := item.(map[string]any)
			if q["section"] == "八股" {
				q["followups"] = []any{
					map[string]any{"q": "追问1：为什么不用进程？", "a": "线程创建和切换开销更低且共享内存通信更高效。"},
					map[string]any{"q": "追问2：协程和线程区别？", "a": "协程由用户态调度，栈更小，切换无内核态陷入。"},
					map[string]any{"q": "追问3：为什么局部变量线程私有？", "a": "每个线程拥有独立虚拟机栈，方法栈帧不共享。"},
				}
				break
			}
		}
	})
	canonC, _, _, err := syncproto.CanonicalizeLibraryDir(libC)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir with 八股 followups failed: %v", err)
	}
	bankC := canonC["documents"].(map[string]any)["data/bank.json"].(map[string]any)
	found := false
	for _, item := range bankC["questions"].([]any) {
		q := item.(map[string]any)
		if q["section"] == "八股" {
			fups, _ := q["followups"].([]any)
			if len(fups) == 3 {
				found = true
			}
			break
		}
	}
	if !found {
		t.Fatalf("expected 八股 question with 3 followups preserved in canonical bank")
	}

	// Inject unknown field into bank.json -> must block with UnknownFieldError
	mutateJSONFile(t, filepath.Join(libB, "data", "bank.json"), func(m map[string]any) {
		m["unknown_future_top_key"] = true
	})
	_, _, _, err = syncproto.CanonicalizeLibraryDir(libB)
	var ufe *syncproto.UnknownFieldError
	if !errors.As(err, &ufe) || ufe.Field != "unknown_future_top_key" {
		t.Fatalf("expected UnknownFieldError, got %v", err)
	}
}

func mutateJSONFile(t *testing.T, path string, fn func(map[string]any)) {
	t.Helper()
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read %s: %v", path, err)
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		t.Fatalf("parse %s: %v", path, err)
	}
	fn(obj)
	out, _ := json.MarshalIndent(obj, "", "  ")
	if err := os.WriteFile(path, out, 0o644); err != nil {
		t.Fatalf("write %s: %v", path, err)
	}
}
