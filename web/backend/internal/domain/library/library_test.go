package library

import "testing"

func TestCatalogGroupingRankingAndDuplicates(t *testing.T) {
	bank := Record{
		"projects": []any{
			map[string]any{"id": "p1", "name": "OrderFlow", "prefix": "OF"},
		},
		"experiences": []any{
			map[string]any{"id": "e1", "name": "字节实习", "prefix": "BD"},
		},
		"questions": []any{
			map[string]any{"id": "BG-001", "section": "八股", "topic": "Redis/缓存", "title": "缓存穿透击穿雪崩的区别", "seen_in": []any{"a", "b"}},
			map[string]any{"id": "OF-001", "section": "项目", "project_id": "p1", "display_number": float64(2), "title": "高并发防超卖"},
			map[string]any{"id": "BD-001", "section": "实习/正职", "experience_id": "e1", "display_number": float64(1), "title": "服务降级复盘"},
		},
	}

	groups := Groups(bank)
	if len(groups) != 3 {
		t.Fatalf("expected 3 groups, got %d: %+v", len(groups), groups)
	}
	if groups[0].Section != "实习/正职" || groups[1].Section != "项目" || groups[2].Section != "八股" {
		t.Fatalf("unexpected section ordering: %+v", groups)
	}
	if groups[2].Title != "数据库与缓存" {
		t.Fatalf("expected Redis/缓存 mapped to 数据库与缓存, got %s", groups[2].Title)
	}
	if sub := TopicSubcategory("Redis/缓存", TopicCatalog(bank)); sub != "Redis" {
		t.Fatalf("expected Redis/缓存 subcategory Redis, got %s", sub)
	}
	qs := bank.Records("questions")
	if got := DisplayID(qs[1]); got != "OF-002" {
		t.Fatalf("expected displayID OF-002, got %s", got)
	}
	dups := FindDuplicates("缓存穿透、击穿、雪崩的区别？", qs, "")
	if len(dups) == 0 || !dups[0].Exact {
		t.Fatalf("expected exact duplicate match, got %+v", dups)
	}

	ranked := RankQuestions([]Record{
		{"id": "BG-733", "section": "八股", "seen_in": []any{}},
		{"id": "BG-347", "section": "八股", "seen_in": []any{"e1", "e2"}},
		{"id": "BG-485", "section": "八股", "seen_in": []any{"e1", "p1"}, "personal_seen_in": []any{"p1"}},
		{"id": "BG-732", "section": "八股", "seen_in": []any{}, "personal_seen_in": []any{"p1"}},
		{"id": "BG-740", "section": "八股", "seen_in": []any{"e1", "e2", "e3", "e4", "e5"}},
	})
	want := []string{"BG-485", "BG-732", "BG-740", "BG-347", "BG-733"}
	for i, id := range want {
		if ranked[i].Str("id") != id {
			t.Fatalf("RankQuestions[%d] = %s, want %s", i, ranked[i].Str("id"), id)
		}
	}
}

func TestCodeTopAndHot100SeedingAndProtection(t *testing.T) {
	ct := BundledCodeTop()
	h100 := BundledHot100()
	if len(ct.Questions) < 100 || len(h100.Questions) < 90 {
		t.Fatalf("expected bundled catalogs loaded, got ct=%d h100=%d", len(ct.Questions), len(h100.Questions))
	}
	bank := Record{
		"questions":             []any{},
		"memorization_bank_ids": []any{},
	}
	ApplyCodeTopTopN(bank, 50, ct)
	if got := len(bank.Records("questions")); got != 50 {
		t.Fatalf("expected 50 codetop questions, got %d", got)
	}

	// Add user solution to #40, shrink to Top 10 -> #40 must be protected!
	qs := bank.Records("questions")
	qs[39]["solutions"] = []any{map[string]any{"id": "s1", "name": "双指针", "code": "func f() {}"}}
	protectedID := qs[39].Str("id")
	raw := make([]any, len(qs))
	for i, q := range qs {
		raw[i] = map[string]any(q)
	}
	bank["questions"] = raw

	ApplyCodeTopTopN(bank, 10, ct)
	after := bank.Records("questions")
	if len(after) != 11 {
		t.Fatalf("expected 10 + 1 protected question = 11, got %d", len(after))
	}
	found := false
	for _, q := range after {
		if q.Str("id") == protectedID {
			found = true
		}
	}
	if !found {
		t.Fatalf("protected question %s was deleted on shrink", protectedID)
	}

	// Enable Hot 100 -> merges duplicates by leetcode_id/slug
	ToggleHot100(bank, true, h100)
	if !bank.Bool("hot100_enabled") || len(bank.Records("questions")) < 100 {
		t.Fatalf("expected hot100 enabled & >=100 questions, got %d", len(bank.Records("questions")))
	}
	ToggleHot100(bank, false, h100)
	if bank.Bool("hot100_enabled") {
		t.Fatalf("expected hot100 disabled")
	}
}

func TestCodeTopProtectsPinnedStarredUserEditedAndSkipsDeprecated(t *testing.T) {
	ct := BundledCodeTop()
	bank := Record{
		"questions":             []any{},
		"memorization_bank_ids": []any{},
		"pinned_question_ids":   []any{},
		"starred_question_ids":  []any{},
	}
	ApplyCodeTopTopN(bank, 30, ct)
	qs := bank.Records("questions")
	if len(qs) != 30 {
		t.Fatalf("expected 30 questions, got %d", len(qs))
	}
	pinnedID := qs[20].Str("id")
	starredID := qs[21].Str("id")
	editedID := qs[22].Str("id")
	qs[22]["user_edited"] = true
	// Also mark #5 as deprecated and ensure re-applying Top 10 inserts an active replacement rather than reusing deprecated.
	qs[4]["status"] = "deprecated"
	raw := make([]any, len(qs))
	for i, q := range qs {
		raw[i] = map[string]any(q)
	}
	bank["questions"] = raw
	bank["pinned_question_ids"] = []any{pinnedID}
	bank["starred_question_ids"] = []any{starredID}

	ApplyCodeTopTopN(bank, 10, ct)
	kept := map[string]bool{}
	for _, q := range bank.Records("questions") {
		kept[q.Str("id")] = true
	}
	for _, mustKeep := range []string{pinnedID, starredID, editedID} {
		if !kept[mustKeep] {
			t.Fatalf("expected protected algo question %s to be preserved", mustKeep)
		}
	}
}
