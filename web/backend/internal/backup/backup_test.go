package backup

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

func TestBackupExportInspectImportRoundTripAndSecurity(t *testing.T) {
	loc := time.FixedZone("CST", 8*3600)
	now := time.Date(2026, 12, 14, 10, 0, 0, 0, loc)

	srcStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	// Populate workspace, notes, bank + strict experience + resume, and AI profile
	_, err = srcStore.MutateWorkspace(now, loc, func(w *quota.WorkspaceData) error {
		w.AddGoal("2026 秋招冲刺", now, loc)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_, err = srcStore.MutateQuickNotes(func(doc *library.QuickNoteDocument) error {
		doc.Notes = append(doc.Notes, library.QuickNote{ID: "n1", Title: "备份测试便签", Content: "内容 A", DayKey: "2026-12-14"})
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_, err = srcStore.MutateBank(func(bank library.Record) error {
		exps := bank.Records("experiences")
		exps = append(exps, library.Record{
			"id": "exp-strict", "name": "核心交易实习", "prefix": "E01",
			"company": "机密大厂", "team": "核心架构组", "confidentiality": "strict",
		})
		arr := make([]any, len(exps))
		for i, e := range exps {
			arr[i] = map[string]any(e)
		}
		bank["experiences"] = arr
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteFileAtomic(filepath.Join(srcStore.ResumesDir(), "r1.md"), []byte("# 个人简历"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteJSONAtomic(srcStore.ResumesRegistryPath(), library.ResumesRegistry{
		SchemaVersion: 1,
		Resumes:       []library.Resume{{ID: "r1", Title: "后端简历", StoredFile: "r1.md", FileExtension: "md"}},
	}); err != nil {
		t.Fatal(err)
	}
	_, _ = srcStore.MutateAIProfiles(func(doc *ai.ProfilesDocument) error {
		doc.ActiveID = "p1"
		doc.Profiles = []ai.Profile{{ID: "p1", Name: "TestAI", Endpoint: "https://api.openai.com/v1", Model: "gpt-4o", APIProtocol: ai.ProtocolResponses}}
		return nil
	})

	// 1. Full export & inspect
	zipBytes, manifest, err := Export(srcStore, FullOptions(), "1.0.0")
	if err != nil {
		t.Fatalf("export full: %v", err)
	}
	if manifest.SchemaVersion != 1 || len(manifest.Checksums) < 4 {
		t.Fatalf("unexpected manifest: %+v", manifest)
	}
	insp, err := Inspect(zipBytes)
	if err != nil {
		t.Fatalf("inspect full: %v", err)
	}
	if !insp.ContainsWorkspace || !insp.ContainsQuickNotes || !insp.ContainsInterviewLibrary || !insp.ContainsPreferences {
		t.Fatalf("expected all 4 scopes, got %+v", insp)
	}

	// 2. Sanitized export omits resumes & redacts strict experience company/team
	sanOpts := FullOptions()
	sanOpts.ExcludeSensitive = true
	sanBytes, sanManifest, err := Export(srcStore, sanOpts, "1.0.0")
	if err != nil {
		t.Fatalf("export sanitized: %v", err)
	}
	if !sanManifest.SanitizedExport {
		t.Fatalf("expected sanitizedExport=true")
	}
	if _, hasResume := sanManifest.Checksums["interview/data/resumes.json"]; hasResume {
		t.Fatalf("sanitized export must omit resumes.json")
	}
	sanFiles, _, err := readAndValidateArchive(sanBytes)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(sanFiles["interview/data/bank.json"]), "机密大厂") {
		t.Fatalf("sanitized export leaked strict experience company")
	}

	// 3. Import full archive into a fresh store -> verify 100% restoration + rollback snapshot created
	dstStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	res, err := Import(dstStore, zipBytes, FullOptions(), "1.0.0")
	if err != nil {
		t.Fatalf("import into fresh store: %v", err)
	}
	if len(res.RestoredScopes) != 4 || !res.RequiresAPIKeyReentry || res.RollbackBackupFile == "" {
		t.Fatalf("unexpected import result: %+v", res)
	}
	ws, err := dstStore.LoadWorkspace(now, loc)
	if err != nil {
		t.Fatal(err)
	}
	if len(ws.Goals) == 0 || ws.Goals[len(ws.Goals)-1].Title != "2026 秋招冲刺" {
		t.Fatalf("workspace goal not restored: %+v", ws.Goals)
	}
	notes, err := dstStore.LoadQuickNotes()
	if err != nil || len(notes.Notes) != 1 || notes.Notes[0].Title != "备份测试便签" {
		t.Fatalf("quick notes not restored: %+v %v", notes, err)
	}
	if _, err := os.Stat(filepath.Join(dstStore.ResumesDir(), "r1.md")); err != nil {
		t.Fatalf("resume file not restored: %v", err)
	}

	// 4. Reject tampered checksum
	tampered := makeTamperedZIP(t, zipBytes, "workspace/quick-notes.json", []byte(`{"version":1,"notes":[]}`))
	if _, err := Inspect(tampered); err == nil || !strings.Contains(err.Error(), "校验失败") {
		t.Fatalf("expected checksum mismatch error, got %v", err)
	}

	// 5. Reject path traversal ZIP entry
	var badBuf bytes.Buffer
	zw := zip.NewWriter(&badBuf)
	w, _ := zw.Create("../escape.txt")
	_, _ = w.Write([]byte("evil"))
	_ = zw.Close()
	if _, err := Inspect(badBuf.Bytes()); err == nil || !strings.Contains(err.Error(), "路径穿越") {
		t.Fatalf("expected path traversal rejection, got %v", err)
	}

	// 6. macOS Swift Codable compatibility: [UUID: Int] encoded as flat alternating arrays
	// (e.g. legacyCredit & optionCompleted) must import cleanly and re-export in Swift array form.
	swiftWS := []byte(`{
	  "version": 2,
	  "language": "zh",
	  "categories": [],
	  "tasks": [
	    {
	      "id": "11111111-1111-1111-1111-111111111111",
	      "title": "刷算法",
	      "unit": "count",
	      "target": 3,
	      "daily": true,
	      "scheduledDate": "2026-12-14T00:00:00+08:00",
	      "createdAt": "2026-10-01T00:00:00+08:00",
	      "completed": 2,
	      "carryOver": 0,
	      "optionCompleted": ["22222222-2222-2222-2222-222222222222", 2]
	    }
	  ],
	  "leaves": [],
	  "history": {"2026-10-13": "complete"},
	  "currentDay": "2026-12-14T00:00:00+08:00",
	  "dayRecords": {
	    "2026-10-13": {
	      "date": "2026-10-13T00:00:00+08:00",
	      "tasks": [],
	      "onLeave": false,
	      "skipFreshQuota": false,
	      "inferred": false,
	      "legacyCredit": ["11111111-1111-1111-1111-111111111111", 5]
	    }
	  }
	}`)
	swiftStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteFileAtomic(swiftStore.WorkspacePath(), swiftWS, 0o644); err != nil {
		t.Fatal(err)
	}
	swiftArchive, _, err := Export(swiftStore, Options{IncludeWorkspace: true}, "1.0.0")
	if err != nil {
		t.Fatalf("export swift workspace: %v", err)
	}
	importTarget, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := Import(importTarget, swiftArchive, Options{IncludeWorkspace: true}, "1.0.0"); err != nil {
		t.Fatalf("import swift [UUID: Int] array archive failed: %v", err)
	}
	restoredWS, err := importTarget.LoadWorkspace(now, loc)
	if err != nil {
		t.Fatalf("load restored swift workspace: %v", err)
	}
	if restoredWS.DayRecords["2026-10-13"].LegacyCredit["11111111-1111-1111-1111-111111111111"] != 5 {
		t.Fatalf("expected legacyCredit=5, got %+v", restoredWS.DayRecords["2026-10-13"].LegacyCredit)
	}
	if len(restoredWS.Tasks) == 0 || restoredWS.Tasks[0].OptionCompleted["22222222-2222-2222-2222-222222222222"] != 2 {
		t.Fatalf("expected optionCompleted=2, got %+v", restoredWS.Tasks)
	}
	// Re-export from Web must keep Swift alternating array format for macOS compatibility
	reExportBytes, _, err := Export(importTarget, Options{IncludeWorkspace: true}, "1.0.0")
	if err != nil {
		t.Fatal(err)
	}
	reFiles, _, err := readAndValidateArchive(reExportBytes)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(reFiles["workspace/workspace.json"]), `"legacyCredit": [`) {
		t.Fatalf("re-exported workspace.json should encode legacyCredit as Swift array:\n%s", string(reFiles["workspace/workspace.json"]))
	}
}

func TestPartialBackupExportInspectImportAndCounts(t *testing.T) {
	srcStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	_, err = srcStore.MutateBank(func(bank library.Record) error {
		bank["projects"] = []any{map[string]any{"id": "p1", "name": "SrcProj", "prefix": "SP"}}
		bank["questions"] = []any{
			map[string]any{"id": "BG-101", "title": "新八股", "section": "八股", "topic": "Redis", "answer": "![img](题目图片/bg.png)"},
			map[string]any{"id": "SP-001", "title": "源项目题", "section": "项目", "project_id": "p1", "topic": "架构", "answer": "![img](题目图片/prj.png)"},
			map[string]any{"id": "ALG-001", "title": "两数之和", "section": "算法", "topic": "数组", "answer": "哈希"},
		}
		bank["memorization_bank_ids"] = []any{"BG-101", "SP-001"}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "题目图片", "bg.png"), []byte("BG"), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "题目图片", "prj.png"), []byte("PRJ"), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.FreeSessionsDir(), "fs1.json"), []byte(`{"id":"fs1","title":"自由模拟"}`), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "项目文档", "p1.md"), []byte("# Doc"), 0o644)
	_ = storage.WriteJSONAtomic(srcStore.ProjectDocsRegistryPath(), library.ProjectDocsRegistry{
		SchemaVersion: 1,
		Documents:     []library.ProjectDoc{{ID: "doc1", ProjectID: "p1", Title: "全景文档", Mode: "copied"}},
	})
	_ = storage.WriteFileAtomic(srcStore.JobBoardPath(), []byte(`{"schemaVersion":1,"sheets":[],"statusOptions":[],"channelOptions":[],"jobTypeOptions":[],"customFields":[],"records":[{"id":"r1","company":"Acme"}]}`), 0o644)

	counts := ComputeStoreCounts(srcStore)
	if counts[PartKnowledgeBank] != 1 || counts[PartProjectBank] != 1 || counts[PartAlgorithmBank] != 1 || counts[PartFreeSessions] != 1 || counts[PartJobBoard] != 1 {
		t.Fatalf("unexpected store counts: %+v", counts)
	}

	// 1. Export only knowledge_bank + free_sessions
	partialBytes, manifest, err := Export(srcStore, Options{Parts: []string{PartKnowledgeBank, PartFreeSessions}}, "1.0.0")
	if err != nil {
		t.Fatalf("partial export: %v", err)
	}
	if manifest.SchemaVersion != 2 || len(manifest.IncludedParts) != 2 {
		t.Fatalf("expected v2 with 2 parts, got %+v", manifest)
	}
	if _, ok := manifest.Checksums["interview/题目图片/bg.png"]; !ok {
		t.Fatalf("expected referenced bg.png in archive")
	}
	if _, ok := manifest.Checksums["interview/题目图片/prj.png"]; ok {
		t.Fatalf("did not expect unreferenced prj.png in partial archive")
	}
	insp, err := Inspect(partialBytes)
	if err != nil {
		t.Fatal(err)
	}
	if len(insp.AvailableParts) != 2 || insp.PartCounts[PartKnowledgeBank] != 1 || insp.PartCounts[PartFreeSessions] != 1 {
		t.Fatalf("unexpected inspect: %+v", insp)
	}

	// 2. Import partial backup into populated target store -> untouched parts stay intact
	dstStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	_, err = dstStore.MutateBank(func(bank library.Record) error {
		bank["projects"] = []any{map[string]any{"id": "dp", "name": "DstProj", "prefix": "DP"}}
		bank["questions"] = []any{
			map[string]any{"id": "BG-OLD", "title": "旧八股", "section": "八股", "topic": "MySQL", "answer": "旧"},
			map[string]any{"id": "DP-001", "title": "目标项目题", "section": "项目", "project_id": "dp", "topic": "架构", "answer": "保留"},
		}
		bank["memorization_bank_ids"] = []any{"BG-OLD", "DP-001"}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_ = storage.WriteFileAtomic(filepath.Join(dstStore.ResumesDir(), "keep.md"), []byte("# Keep"), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(dstStore.LibraryDir(), "题目图片", "dst-prj.png"), []byte("KEEP"), 0o644)

	res, err := Import(dstStore, partialBytes, Options{Parts: []string{PartKnowledgeBank, PartFreeSessions}}, "1.0.0")
	if err != nil {
		t.Fatalf("partial import: %v", err)
	}
	if len(res.RestoredParts) != 2 {
		t.Fatalf("unexpected restored parts: %+v", res)
	}
	dstBank, err := dstStore.LoadBank()
	if err != nil {
		t.Fatal(err)
	}
	qIDs := map[string]bool{}
	for _, q := range dstBank.Records("questions") {
		qIDs[q.Str("id")] = true
	}
	if !qIDs["BG-101"] || !qIDs["DP-001"] || qIDs["BG-OLD"] || qIDs["SP-001"] {
		t.Fatalf("unexpected merged questions: %+v", qIDs)
	}
	memoIDs := toSet(dstBank.Strings("memorization_bank_ids"))
	if !memoIDs["BG-101"] || !memoIDs["DP-001"] || memoIDs["BG-OLD"] {
		t.Fatalf("unexpected merged memorization_bank_ids: %+v", memoIDs)
	}
	if _, err := os.Stat(filepath.Join(dstStore.ResumesDir(), "keep.md")); err != nil {
		t.Fatalf("untouched resume was deleted: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dstStore.LibraryDir(), "题目图片", "dst-prj.png")); err != nil {
		t.Fatalf("untouched question image was deleted: %v", err)
	}

	// 3. Project docs exported without project_bank preserves minimal project metadata on import
	docsBytes, _, err := Export(srcStore, Options{Parts: []string{PartProjectDocs}}, "1.0.0")
	if err != nil {
		t.Fatalf("export project_docs: %v", err)
	}
	if _, err := Import(dstStore, docsBytes, Options{Parts: []string{PartProjectDocs}}, "1.0.0"); err != nil {
		t.Fatalf("import project_docs: %v", err)
	}
	dstBankAfterDocs, _ := dstStore.LoadBank()
	projIDs := map[string]bool{}
	for _, p := range dstBankAfterDocs.Records("projects") {
		projIDs[p.Str("id")] = true
	}
	if !projIDs["dp"] || !projIDs["p1"] {
		t.Fatalf("expected both dp and p1 projects after project_docs import, got %+v", projIDs)
	}
}

func TestCrossModuleLinkagePruningAndPersonalLeakFix(t *testing.T) {
	srcStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	linkedDocPath := filepath.Join(t.TempDir(), "external-arch.md")
	_ = os.WriteFile(linkedDocPath, []byte("# 外部关联全景文档"), 0o644)

	_, err = srcStore.MutateBank(func(bank library.Record) error {
		bank["projects"] = []any{map[string]any{"id": "p1", "name": "OrderFlow", "prefix": "OF", "source_root": "/Users/me/secret-path"}}
		bank["experiences"] = []any{map[string]any{"id": "e-strict", "name": "核心交易实习", "prefix": "ES", "company": "机密厂", "team": "核心组", "confidentiality": "strict", "workspace_root": "/Users/me/work"}}
		bank["questions"] = []any{
			map[string]any{
				"id": "BG-001", "title": "缓存穿透", "section": "八股", "topic": "Redis",
				"answer":              "使用布隆过滤器与空值缓存。",
				"memorization_answer": "核心是布隆过滤器和空值缓存。",
				"related_ids":         []any{"BG-002", "OF-001"},
				"seen_in":             []any{"2026-03-01 公开面经", "2026-04-01 我的字节一面"},
				"personal_seen_in":    []any{"2026-04-01 我的字节一面"},
				"archived_seen_in":    []any{"2025-11-01 旧记录"},
				"linked_project_ids":  []any{"p1"},
				"practice_links": []any{
					map[string]any{"kind": "project", "entity_id": "p1", "entity_name": "OrderFlow", "content": "OrderFlow 订单页用布隆拦截。", "oral_hook": "在我的 OrderFlow 里用布隆过滤。", "question_ids": []any{"OF-001"}},
					map[string]any{"kind": "experience", "entity_id": "e-strict", "entity_name": "核心交易实习", "content": "机密实现细节"},
				},
			},
			map[string]any{
				"id": "BG-002", "title": "线程池参数", "section": "八股", "topic": "Java并发",
				"answer":              "核心线程数、最大线程数。\n\n**项目实战联动（OrderFlow）**：OrderFlow 异步发券用了自定义线程池 OF-001。",
				"memorization_answer": "线程池有七大核心参数。\n\n在我的 OrderFlow 项目里用它做了异步发券。",
			},
			map[string]any{"id": "OF-001", "title": "订单并发", "section": "项目", "project_id": "p1", "topic": "架构", "answer": "实现细节"},
			map[string]any{"id": "ES-001", "title": "机密系统", "section": "实习/正职", "experience_id": "e-strict", "topic": "架构", "answer": "机密答案"},
		}
		bank["memorization_bank_ids"] = []any{"BG-001", "OF-001"}
		bank["personal_interviews"] = []any{
			map[string]any{"id": "pi-1", "source_name": "2026-04-01 我的字节一面", "company": "字节", "project_ids": []any{"p1"}},
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_ = storage.WriteJSONAtomic(srcStore.ProjectDocsRegistryPath(), library.ProjectDocsRegistry{
		SchemaVersion: 1,
		Documents:     []library.ProjectDoc{{ID: "d1", ProjectID: "p1", Title: "架构文档", Mode: "linked", SourcePath: &linkedDocPath}},
	})
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "面经", "导入记录", "pub.json"), []byte(`{"source":{"name":"2026-03-01 公开面经","is_personal":false,"raw_file":"面经/原文/pub.md"},"reviews":[{"evidence":[{"path":"/Users/me/src.go","symbol":"Foo"}]}]}`), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "面经", "原文", "pub.md"), []byte("公开面经正文"), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "面经", "导入记录", "priv.json"), []byte(`{"source":{"name":"2026-04-01 我的字节一面","is_personal":true,"raw_file":"面经/原文/priv.md"}}`), 0o644)
	_ = storage.WriteFileAtomic(filepath.Join(srcStore.LibraryDir(), "面经", "原文", "priv.md"), []byte("个人真实面经隐私正文"), 0o644)

	// 1. Knowledge-only share export strips practice_links, legacy inline linkage, oral tail, related project ID, personal_seen_in & memorization_bank_ids
	z1, _, err := Export(srcStore, Options{Parts: []string{PartKnowledgeBank}, ShareMode: true}, "1.5.2")
	if err != nil {
		t.Fatalf("share knowledge export: %v", err)
	}
	f1, _, err := readAndValidateArchive(z1)
	if err != nil {
		t.Fatal(err)
	}
	bankStr := string(f1["interview/data/bank.json"])
	for _, forbidden := range []string{"OrderFlow", "机密实现细节", "OF-001", "我的字节一面", "memorization_bank_ids", "archived_seen_in"} {
		if strings.Contains(bankStr, forbidden) {
			t.Fatalf("share knowledge export leaked %q:\n%s", forbidden, bankStr)
		}
	}
	if !strings.Contains(bankStr, "2026-03-01 公开面经") || !strings.Contains(bankStr, "BG-002") {
		t.Fatalf("share knowledge export should preserve external seen_in & in-scope related_ids:\n%s", bankStr)
	}

	// 2. includeUnexportedPracticeLinks keeps project practice_links but STILL blocks strict experience link when ExcludeSensitive=true
	z2, _, err := Export(srcStore, Options{Parts: []string{PartKnowledgeBank}, ExcludeSensitive: true, IncludeUnexportedPracticeLinks: true}, "1.5.2")
	if err != nil {
		t.Fatal(err)
	}
	f2, _, _ := readAndValidateArchive(z2)
	b2 := string(f2["interview/data/bank.json"])
	if !strings.Contains(b2, "OrderFlow 订单页用布隆拦截") || strings.Contains(b2, "机密实现细节") {
		t.Fatalf("expected project practice link kept and strict experience link blocked:\n%s", b2)
	}

	// 3. External interviews without personal_interviews must NOT leak personal raw file or import record, and sanitized strips evidence path
	z3, _, err := Export(srcStore, Options{Parts: []string{PartExternalInterviews}, ExcludeSensitive: true}, "1.5.2")
	if err != nil {
		t.Fatal(err)
	}
	f3, _, _ := readAndValidateArchive(z3)
	if _, leaked := f3["interview/面经/原文/priv.md"]; leaked {
		t.Fatalf("external_interviews leaked personal raw interview file")
	}
	if _, leaked := f3["interview/面经/导入记录/priv.json"]; leaked {
		t.Fatalf("external_interviews leaked personal import record")
	}
	if strings.Contains(string(f3["interview/面经/导入记录/pub.json"]), "/Users/me/src.go") {
		t.Fatalf("sanitized external_interviews leaked local evidence path")
	}

	// 4. Linked project doc is materialized as copied file in archive
	z4, _, err := Export(srcStore, Options{Parts: []string{PartProjectDocs}}, "1.5.2")
	if err != nil {
		t.Fatal(err)
	}
	f4, _, _ := readAndValidateArchive(z4)
	if _, ok := f4["interview/项目文档/external-arch.md"]; !ok {
		t.Fatalf("expected linked doc to be materialized in archive")
	}
	if !strings.Contains(string(f4["interview/data/project-docs.json"]), `"mode": "copied"`) {
		t.Fatalf("expected materialized doc mode=copied in project-docs.json")
	}
}

func makeTamperedZIP(t *testing.T, orig []byte, targetName string, replacement []byte) []byte {
	t.Helper()
	zr, err := zip.NewReader(bytes.NewReader(orig), int64(len(orig)))
	if err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	zw := zip.NewWriter(&out)
	for _, f := range zr.File {
		w, err := zw.Create(f.Name)
		if err != nil {
			t.Fatal(err)
		}
		if f.Name == targetName {
			_, _ = w.Write(replacement)
			continue
		}
		rc, _ := f.Open()
		var buf bytes.Buffer
		_, _ = buf.ReadFrom(rc)
		_ = rc.Close()
		_, _ = w.Write(buf.Bytes())
	}
	_ = zw.Close()
	return out.Bytes()
}
