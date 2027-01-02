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
	// Missing pinned field and explicit pinned:false must canonicalize identically; pinned:true must round-trip.
	qnExplicitFalse := []byte(strings.Replace(string(qnRaw), `"dayKey"`, `"pinned": false, "dayKey"`, 1))
	_, _, qnFalseSHA, err := syncproto.CanonicalizeQuickNotes(qnExplicitFalse)
	if err != nil || qnFalseSHA != qnSHA {
		t.Fatalf("expected missing pinned and pinned:false to share canonical SHA: orig=%s explicit=%s err=%v", qnSHA, qnFalseSHA, err)
	}
	qnPinnedTrue := []byte(strings.Replace(string(qnRaw), `"dayKey"`, `"pinned": true, "dayKey"`, 1))
	pinnedCanon, _, _, err := syncproto.CanonicalizeQuickNotes(qnPinnedTrue)
	if err != nil {
		t.Fatalf("CanonicalizeQuickNotes(pinned=true): %v", err)
	}
	swiftOut, err := syncproto.ApplyCanonicalQuickNotes(pinnedCanon, true)
	if err != nil || !strings.Contains(string(swiftOut), `"pinned": true`) {
		t.Fatalf("ApplyCanonicalQuickNotes(swift) lost pinned=true: err=%v out=%s", err, swiftOut)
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

	// Reordering seen_in / personal_seen_in must keep canonical library digest identical.
	libD1 := filepath.Join(t.TempDir(), "libD1")
	libD2 := filepath.Join(t.TempDir(), "libD2")
	copyDir(t, filepath.Join(fixtureDir, "library"), libD1)
	copyDir(t, filepath.Join(fixtureDir, "library"), libD2)
	mutateJSONFile(t, filepath.Join(libD1, "data", "bank.json"), func(m map[string]any) {
		q := m["questions"].([]any)[0].(map[string]any)
		q["seen_in"] = []any{"2026-04-02 腾娱一面", "2026-03-10 腾讯后台一面"}
		q["personal_seen_in"] = []any{"2026-05-02 腾讯二面", "2026-05-01 腾娱一面"}
	})
	mutateJSONFile(t, filepath.Join(libD2, "data", "bank.json"), func(m map[string]any) {
		q := m["questions"].([]any)[0].(map[string]any)
		q["seen_in"] = []any{"2026-03-10 腾讯后台一面", "2026-04-02 腾娱一面"}
		q["personal_seen_in"] = []any{"2026-05-01 腾娱一面", "2026-05-02 腾讯二面"}
	})
	_, _, shaD1, err := syncproto.CanonicalizeLibraryDir(libD1)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir(D1): %v", err)
	}
	_, _, shaD2, err := syncproto.CanonicalizeLibraryDir(libD2)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir(D2): %v", err)
	}
	if shaD1 != shaD2 {
		t.Fatalf("seen_in/personal_seen_in order changed canonical digest: D1=%s D2=%s", shaD1, shaD2)
	}

	// Import records with skipped coverage entries and source.post_time must canonicalize cleanly.
	mutateJSONFile(t, filepath.Join(libD1, "面经", "导入记录", "20261210-120000-000001.json"), func(m map[string]any) {
		src := m["source"].(map[string]any)
		src["post_time"] = "2026-12-10 12:00"
		src["jd_id"] = "jd-20261215-001"
		src["previous_interview_id"] = "pi-20261214-001"
		src["raw_file"] = "面经/原文/2026-12-10 示例公司 一面.md"
		src["raw_sha256"] = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
		delete(src, "raw_text")
		m["coverage"] = append(m["coverage"].([]any), map[string]any{
			"text": "自我介绍", "question_indexes": []any{}, "skipped": true, "reason": "非技术开放题确认跳过",
		})
	})
	mutateJSONFile(t, filepath.Join(libD1, "data", "bank.json"), func(m map[string]any) {
		m["personal_interview_categories"] = []any{"日常实习", "暑期实习", "秋招", "日常实习"}
		if pis, ok := m["personal_interviews"].([]any); ok && len(pis) > 0 {
			pi := pis[0].(map[string]any)
			pi["category"] = "日常实习"
			pi["jd_id"] = "jd-20261215-001"
			pi["previous_interview_id"] = "pi-20261214-001"
			if items, ok := pi["items"].([]any); ok && len(items) > 0 {
				items[0].(map[string]any)["followups"] = []any{
					map[string]any{"q": "追问 1：为什么这样设计？", "a": "因为可以降低锁竞争。"},
					map[string]any{"q": "追问 2：有哪些边界情况？", "a": "容量小于等于 0 直接返回。"},
				}
				items[0].(map[string]any)["covered_points"] = []any{"讲清核心缓存策略"}
				items[0].(map[string]any)["missed"] = []any{"漏答布隆过滤器误判边界"}
			}
		}
	})
	canonD1, _, _, err := syncproto.CanonicalizeLibraryDir(libD1)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir failed on skipped coverage / post_time / personal jd_id: %v", err)
	}
	bankD1 := canonD1["documents"].(map[string]any)["data/bank.json"].(map[string]any)
	if cats, ok := bankD1["personal_interview_categories"].([]any); !ok || len(cats) != 3 || cats[0] != "日常实习" || cats[2] != "秋招" {
		t.Fatalf("expected personal_interview_categories deduped preserving order, got %v", bankD1["personal_interview_categories"])
	}
	if pis, ok := bankD1["personal_interviews"].([]any); !ok || len(pis) == 0 ||
		pis[0].(map[string]any)["category"] != "日常实习" ||
		pis[0].(map[string]any)["jd_id"] != "jd-20261215-001" ||
		pis[0].(map[string]any)["previous_interview_id"] != "pi-20261214-001" {
		t.Fatalf("expected PersonalInterview category, jd_id & previous_interview_id preserved in canonical bank, got %v", bankD1["personal_interviews"])
	}
	if piItems, ok := bankD1["personal_interviews"].([]any)[0].(map[string]any)["items"].([]any); ok && len(piItems) > 0 {
		item0 := piItems[0].(map[string]any)
		if fups, ok := item0["followups"].([]any); !ok || len(fups) != 2 || fups[0].(map[string]any)["a"] != "因为可以降低锁竞争。" {
			t.Fatalf("expected PersonalInterviewItem.followups {q,a} preserved in canonical bank, got %v", item0)
		}
		if cp, ok := item0["covered_points"].([]any); !ok || len(cp) != 1 || cp[0] != "讲清核心缓存策略" {
			t.Fatalf("expected PersonalInterviewItem.covered_points preserved in canonical bank, got %v", item0)
		}
		if ms, ok := item0["missed"].([]any); !ok || len(ms) != 1 || ms[0] != "漏答布隆过滤器误判边界" {
			t.Fatalf("expected PersonalInterviewItem.missed preserved in canonical bank, got %v", item0)
		}
	}

	// Structured practice_links must canonicalize cleanly (including question_ids dedupe).
	mutateJSONFile(t, filepath.Join(libD1, "data", "bank.json"), func(m map[string]any) {
		q := m["questions"].([]any)[0].(map[string]any)
		q["practice_links"] = []any{
			map[string]any{
				"kind":         "project",
				"entity_id":    "demo-orderflow",
				"entity_name":  "OrderFlow",
				"content":      "订单系统通过布隆过滤器拦截非法 ID。",
				"oral_hook":    "在我的 OrderFlow 项目里就用布隆过滤器兜底。",
				"question_ids": []any{"OF-001", "OF-001"},
			},
		}
	})
	canonPL, _, _, err := syncproto.CanonicalizeLibraryDir(libD1)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir failed on practice_links: %v", err)
	}
	qPL := canonPL["documents"].(map[string]any)["data/bank.json"].(map[string]any)["questions"].([]any)[0].(map[string]any)
	if pls, ok := qPL["practice_links"].([]any); !ok || len(pls) != 1 || len(pls[0].(map[string]any)["question_ids"].([]any)) != 1 {
		t.Fatalf("expected practice_links preserved & deduped, got %v", qPL["practice_links"])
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

func TestQuestionImageBlobCanonicalizationAndSafePath(t *testing.T) {
	libDir := t.TempDir()
	imgDir := filepath.Join(libDir, "题目图片")
	if err := os.MkdirAll(imgDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(imgDir, "a1b2c3d4e5f60718.png"), []byte("\x89PNG\r\n\x1a\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	canon, _, _, err := syncproto.CanonicalizeLibraryDir(libDir)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir: %v", err)
	}
	blobs := canon["blobs"].(map[string]any)
	if _, ok := blobs["题目图片/a1b2c3d4e5f60718.png"]; !ok {
		t.Fatalf("expected 题目图片/a1b2c3d4e5f60718.png in blobs, got %v", blobs)
	}
	if got, err := syncproto.ValidateSafeLibraryRelPath("题目图片/a1b2c3d4e5f60718.png"); err != nil || got != "题目图片/a1b2c3d4e5f60718.png" {
		t.Fatalf("ValidateSafeLibraryRelPath failed: got=%q err=%v", got, err)
	}
}

func TestPinnedQuestionIDsPreserveExactOrderInCanonicalBank(t *testing.T) {
	libDir := t.TempDir()
	dataDir := filepath.Join(libDir, "data")
	if err := os.MkdirAll(dataDir, 0o755); err != nil {
		t.Fatal(err)
	}
	bankJSON := `{
		"schema_version": 1,
		"projects": [],
		"experiences": [],
		"pinned_question_ids": ["BG-009", "BG-001", "BG-009", "BG-005"],
		"starred_question_ids": ["BG-005", "BG-001", "BG-005"],
		"questions": []
	}`
	if err := os.WriteFile(filepath.Join(dataDir, "bank.json"), []byte(bankJSON), 0o644); err != nil {
		t.Fatal(err)
	}
	canon, _, _, err := syncproto.CanonicalizeLibraryDir(libDir)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir: %v", err)
	}
	bank := canon["documents"].(map[string]any)["data/bank.json"].(map[string]any)
	pinned := bank["pinned_question_ids"].([]any)
	want := []string{"BG-009", "BG-001", "BG-005"}
	if len(pinned) != len(want) {
		t.Fatalf("pinned length mismatch: got %v want %v", pinned, want)
	}
	for i, w := range want {
		if pinned[i] != w {
			t.Fatalf("pinned[%d] = %v, want %s (order must NOT be sorted alphabetically)", i, pinned[i], w)
		}
	}
	starred := bank["starred_question_ids"].([]any)
	wantStar := []string{"BG-001", "BG-005"}
	if len(starred) != len(wantStar) || starred[0] != wantStar[0] || starred[1] != wantStar[1] {
		t.Fatalf("starred mismatch: got %v want %v", starred, wantStar)
	}
}

func TestJobBoardAndApplicationsCanonicalRoundTrip(t *testing.T) {
	libDir := t.TempDir()
	dataDir := filepath.Join(libDir, "data")
	if err := os.MkdirAll(dataDir, 0o755); err != nil {
		t.Fatal(err)
	}
	jdsJSON := `[{
		"id":"jd-app-1","company":"小米","role":"后端开发实习生","content":"",
		"sheetId":"sheet-summer","department":"手机部","jobType":"summer_intern",
		"location":"北京","status":"interview_1","appliedDate":"2026-03-15",
		"nextInterviewDate":"2026-03-20 14:00","channel":"Boss直聘",
		"url":"https://jobs.mi.com","notes":"内推","customFields":{"cf-1":"高"},
		"createdAt":"2026-03-15T10:00:00Z","updatedAt":"2026-03-16T10:00:00Z"
	}]`
	boardJSON := `{
		"schemaVersion":1,
		"sheets":[{"id":"sheet-summer","name":"暑期实习","color":"blue","defaultJobType":"summer_intern","defaults":{"status":"applied","appliedDate":"@today"}}],
		"statusOptions":[{"id":"interview_1","label":"一面","color":"purple","stage":"interview"}],
		"channelOptions":[{"id":"Boss直聘","label":"Boss直聘","color":"teal"}],
		"locationOptions":[{"id":"北京","label":"北京","color":"orange"},{"id":"上海","label":"上海","color":"blue"}],
		"jobTypeOptions":[{"id":"summer_intern","label":"暑期实习","color":"blue"}],
		"customFields":[{"id":"cf-1","name":"优先级","kind":"select","sheetId":"sheet-summer","defaultValue":"高","options":[{"id":"高","label":"高","color":"red"}]},{"id":"cf-2","name":"招聘届次","kind":"multi_select","options":[{"id":"2027届","label":"2027届","color":"pink"},{"id":"2028届","label":"2028届","color":"green"}]}],
		"records":[{"id":"app-1","sheetId":"sheet-summer","company":"小米","department":"手机部","role":"后端开发实习生","location":"北京 / 上海","status":"interview_1","appliedDate":"2026-03-15","channel":"Boss直聘","url":"https://jobs.mi.com","notes":"内推","customFields":{"cf-1":"高","cf-2":"2027届 / 2028届"},"timeline":[{"id":"tl-1","date":"2026-03-11","label":"初筛","statusId":"applied","outcome":"pass","note":"简历通过"},{"id":"tl-2","date":"2026-03-13","label":"一面","statusId":"interview_1","outcome":"fail","personalInterviewId":"pi-1"}],"createdAt":"2026-03-15T10:00:00Z","updatedAt":"2026-03-16T10:00:00Z"}],
		"columnWidths":{"company":210,"location":160},
		"columnOrder":["status","location","channel","appliedDate","url","notes","cf-1","cf-2"],
		"rowDensity":"tall",
		"sortKey":"appliedDate",
		"sortAscending":false,
		"filters":[{"id":"flt-1","column":"status","op":"in","values":["interview_1"]},{"id":"flt-2","column":"company","op":"contains","value":"小米"}],
		"updatedAt":"2026-03-16T10:00:00Z"
	}`
	if err := os.WriteFile(filepath.Join(dataDir, "job_descriptions.json"), []byte(jdsJSON), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dataDir, "job_board.json"), []byte(boardJSON), 0o644); err != nil {
		t.Fatal(err)
	}
	canon, _, _, err := syncproto.CanonicalizeLibraryDir(libDir)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir: %v", err)
	}
	docs := canon["documents"].(map[string]any)
	jbOut, err := syncproto.ApplyCanonicalJobBoard(docs["data/job_board.json"].(map[string]any))
	if err != nil {
		t.Fatalf("ApplyCanonicalJobBoard: %v", err)
	}
	jdOut, err := syncproto.ApplyCanonicalJobDescriptions(docs["data/job_descriptions.json"].([]any))
	if err != nil {
		t.Fatalf("ApplyCanonicalJobDescriptions: %v", err)
	}
	if !strings.Contains(string(jbOut), `"appliedDate": "@today"`) || !strings.Contains(string(jbOut), `"id": "app-1"`) || !strings.Contains(string(jbOut), `"personalInterviewId": "pi-1"`) || !strings.Contains(string(jbOut), `"id": "flt-1"`) || !strings.Contains(string(jbOut), `"value": "小米"`) || !strings.Contains(string(jdOut), `"channel": "Boss直聘"`) {
		t.Fatalf("round-trip dropped job board/application fields: jb=%s jd=%s", string(jbOut), string(jdOut))
	}
}
