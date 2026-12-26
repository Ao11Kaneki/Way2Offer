package interview

import (
	"strings"
	"testing"
	"time"

	"way2offer-web/internal/domain/library"
)

func TestSpacedRepetitionDueAndMakePlan(t *testing.T) {
	loc, _ := time.LoadLocation("Asia/Shanghai")
	now := time.Date(2026, 12, 14, 10, 0, 0, 0, loc)
	twoDaysAgo := now.AddDate(0, 0, -2).Format(time.RFC3339)

	// Interval progression: 85 -> step 1 (3d), 90 -> step 2 (7d), 50 -> step 0 (1d)
	s85, s90, s50 := 85, 90, 50
	if got := Interval([]PracticeRecord{{ReviewScore: &s85}}); got != 3 {
		t.Fatalf("expected 3d after one >=80, got %d", got)
	}
	if got := Interval([]PracticeRecord{{ReviewScore: &s85}, {ReviewScore: &s90}}); got != 7 {
		t.Fatalf("expected 7d after two >=80, got %d", got)
	}
	if got := Interval([]PracticeRecord{{ReviewScore: &s85}, {ReviewScore: &s50}}); got != 1 {
		t.Fatalf("expected 1d after <60, got %d", got)
	}

	bank := library.Record{
		"memorization_bank_ids": []any{"OF-001", "BG-001", "BG-002", "BG-003"},
		"questions": []any{
			map[string]any{"id": "OF-001", "section": "项目", "project_id": "p1", "title": "防超卖", "answer": "Lua+CAS", "priority": "重点高频"},
			map[string]any{"id": "BG-001", "section": "八股", "topic": "Redis/缓存", "title": "缓存三大问题", "answer": "穿透击穿雪崩"},
			map[string]any{"id": "BG-002", "section": "八股", "topic": "Redis/持久化", "title": "RDB与AOF", "answer": "快照与日志"},
			map[string]any{"id": "BG-003", "section": "八股", "topic": "MySQL/锁", "title": "MVCC", "answer": "ReadView"},
		},
	}
	sessions := []library.Record{
		{
			"session_id": "s1",
			"status":     "finished",
			"events": []any{
				map[string]any{"event_id": "Q001", "question_id": "BG-001", "disposition": "answered", "score": float64(50), "asked_at": twoDaysAgo},
			},
		},
	}

	due := DueQuestions(bank, sessions, now, loc)
	if len(due) != 1 || due[0].QuestionID != "BG-001" {
		t.Fatalf("expected BG-001 due (score 50 -> 1d interval, asked 2d ago), got %+v", due)
	}

	plan := MakePlan(bank, sessions, PlanOptions{
		Role:           "后端工程师",
		Total:          4,
		ReviewLimit:    2,
		PracticalRatio: 0.5,
	}, now, loc)
	if len(plan.Items) != 4 || len(plan.Reviews) != 1 || plan.Items[0] != "OF-001" {
		t.Fatalf("expected OF-001 first (项目 before 八股) and 1 review, got %+v", plan)
	}
}

func TestGradePacketAndReceiptParser(t *testing.T) {
	rawGrade := "```json\n{\"grades\":[{\"event_id\":\"Q001\",\"score\":88,\"feedback\":\"要点完整\",\"missed\":[\"未提边界\"],\"improved\":\"先说结论再补充边界\"}],\"summary\":\"整体扎实\"}\n```"
	pkt, err := ParseAndValidateGradePacket(rawGrade, []string{"Q001"})
	if err != nil || pkt.Grades[0].Score != 88 || pkt.Summary != "整体扎实" {
		t.Fatalf("grade parse failed: %+v err=%v", pkt, err)
	}

	// Receipt with 10-point auto-scaling (7.5 -> 75, 8 -> 80) + trailing block stripping
	rawReceipt := "## 模拟面试复盘报告\n\n综合表现不错。\n\n### 导入回执\n```way2offer-receipt\n{\"company\":\"字节跳动\",\"role\":\"后端\",\"round\":\"一面\",\"overall_score\":78,\"jd_match_score\":82,\"hire_recommendation\":\"推荐\",\"summary\":\"基础扎实\",\"questions\":[{\"title\":\"Redis 持久化\",\"topic\":\"八股\",\"score\":7.5,\"missed\":[\"AOF重写机制\"]}]}\n```"
	parsed := ParseReceipt(rawReceipt)
	if parsed.Format != "way2offerReceipt" || parsed.Company != "字节跳动" {
		t.Fatalf("unexpected receipt parse: %+v", parsed)
	}
	if len(parsed.Summary.Questions) != 1 || *parsed.Summary.Questions[0].Score != 75 {
		t.Fatalf("expected 10-point auto-scaled score 75, got %+v", parsed.Summary.Questions)
	}
	if strings.Contains(parsed.CleanMarkdown, "way2offer-receipt") {
		t.Fatalf("expected receipt block stripped, got %q", parsed.CleanMarkdown)
	}

	// Markdown fallback without JSON block
	mdOnly := "## 模拟面试复盘报告\n综合得分：84/100｜JD匹配度：90/100｜录用倾向：强烈推荐"
	p2 := ParseReceipt(mdOnly)
	if p2.Format != "markdownReport" || *p2.Summary.OverallScore != 84 || p2.Summary.HireRecommendation != "强烈推荐" {
		t.Fatalf("markdown fallback failed: %+v", p2)
	}

	// Follow-up answers parsing (both follow_up_answers object array & object follow_ups)
	rawFup := "```way2offer-receipt\n{\"overall_score\":82,\"questions\":[{\"title\":\"缓存穿透\",\"score\":80,\"follow_ups\":[\"布隆过滤器误判怎么办？\",\"空值缓存怎么控内存？\"],\"follow_up_answers\":[{\"question\":\"布隆过滤器误判怎么办？\",\"answer\":\"误判只放行少量请求，结合短 TTL 空值与限流兜底。\"},{\"question\":\"空值缓存怎么控内存？\",\"answer\":\"给空对象设置 30-60s 极短 TTL 并开启 LRU 淘汰。\"}],\"reference_answer\":\"主问题答案\"}]}\n```"
	p3 := ParseReceipt(rawFup)
	if len(p3.Summary.Questions) != 1 || len(p3.Summary.Questions[0].FollowUpAnswers) != 2 {
		t.Fatalf("expected 2 followUpAnswers, got %+v", p3.Summary.Questions)
	}
	if p3.Summary.Questions[0].FollowUpAnswers[0].Question != "布隆过滤器误判怎么办？" || !strings.Contains(p3.Summary.Questions[0].FollowUpAnswers[1].Answer, "LRU") {
		t.Fatalf("unexpected followUpAnswers content: %+v", p3.Summary.Questions[0].FollowUpAnswers)
	}
	prompt := BuildExternalPrompt(ExternalPromptConfig{Role: "后端工程师"})
	if !strings.Contains(prompt, "follow_up_answers") {
		t.Fatalf("expected BuildExternalPrompt to request follow_up_answers")
	}
}

func TestMultiRoundHandoffAndThirdRoundPrompt(t *testing.T) {
	s88, s52, ov := 88, 52, 76
	r1 := FreeSession{
		ID:          "free-1",
		CreatedAt:   "2026-12-16T10:00:00Z",
		Role:        "后端工程师",
		RoundTitle:  "技术一面",
		CompanyName: "字节跳动",
		ResultSummary: &FreeResultSummary{
			OverallScore:       &ov,
			HireRecommendation: "推荐",
			Summary:            "基础扎实，分布式锁边界略弱。",
			Questions: []FreeQuestionReview{
				{Title: "Redis 持久化", Score: &s88},
				{Title: "分布式锁脑裂", Score: &s52, Missed: []string{"Fencing Token"}},
			},
		},
	}
	r2 := FreeSession{
		ID:                "free-2",
		CreatedAt:         "2026-12-17T10:00:00Z",
		Role:              "后端工程师",
		RoundTitle:        "技术二面",
		CompanyName:       "字节跳动",
		PreviousSessionID: "free-1",
		Messages: []FreeTurn{
			{Role: "assistant", Content: "[第 1/5 题 · 场景与系统设计]\n请设计高并发秒杀系统库存扣减方案。"},
			{Role: "assistant", Content: "[第 1/5 题 · 追问 1/2]\n如何防止超卖？"},
		},
	}
	chain := PreviousFreeSessionChain([]FreeSession{r1, r2}, "free-2", 2)
	if len(chain) != 2 || chain[0].ID != "free-1" || chain[1].ID != "free-2" {
		t.Fatalf("expected [free-1, free-2], got %+v", chain)
	}
	handoff := BuildPreviousRoundContext(chain, 60, 3500)
	for _, want := range []string{"已通过考点", "Redis 持久化", "薄弱/存疑点", "Fencing Token", "高并发秒杀系统"} {
		if !strings.Contains(handoff, want) {
			t.Fatalf("expected handoff to contain %q, got:\n%s", want, handoff)
		}
	}
	if strings.Contains(handoff, "如何防止超卖") {
		t.Fatalf("follow-up turn should not be listed as main question fallback")
	}

	prompt := BuildExternalPrompt(ExternalPromptConfig{
		Company:              "字节跳动",
		Role:                 "后端工程师",
		Round:                "thirdRound",
		PreviousRoundContext: handoff,
		CompanyHintsContext:  "- [MySQL] MVCC 底层原理（字节跳动面经出现 4 次）",
	})
	for _, want := range []string{"技术三面", "主管/综合面", "续面交接与去重策略", "<previous_round_feedback>", "<company_high_freq_hints>", "MVCC 底层原理"} {
		if !strings.Contains(prompt, want) {
			t.Fatalf("expected thirdRound prompt to contain %q", want)
		}
	}
}

func TestWeakQuestionsSkipsDeprecatedAndPromptExtraFocus(t *testing.T) {
	bank := library.Record{
		"questions": []any{
			map[string]any{"id": "q-active", "title": "活跃弱题", "section": "八股", "topic": "Redis", "answer": "ans"},
			map[string]any{"id": "q-dep", "title": "废弃弱题", "section": "八股", "topic": "Redis", "answer": "ans", "status": "deprecated"},
		},
	}
	sessions := []library.Record{
		{
			"session_id": "s1",
			"status":     "finished",
			"created_at": "2026-12-26T10:00:00Z",
			"events": []any{
				map[string]any{"question_id": "q-active", "disposition": "answered", "score": float64(40)},
				map[string]any{"question_id": "q-dep", "disposition": "answered", "score": float64(40)},
			},
		},
	}
	weak := WeakQuestions(bank, sessions, nil, 60)
	if len(weak) != 1 || weak[0].ID != "q-active" {
		t.Fatalf("expected only active weak question, got %+v", weak)
	}

	prompt := BuildExternalPrompt(ExternalPromptConfig{
		Role:       "后端工程师",
		Round:      "firstRound",
		ExtraFocus: "重点考察高并发缓存一致性",
	})
	if !strings.Contains(prompt, "重点考察与补充要求：重点考察高并发缓存一致性") {
		t.Fatalf("expected ExtraFocus in prompt, got:\n%s", prompt)
	}
}
