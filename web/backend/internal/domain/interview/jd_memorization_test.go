package interview

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"way2offer-web/internal/domain/library"
)

func sampleJDBank(count int) library.Record {
	qs := make([]any, 0, count)
	for i := 1; i <= count; i++ {
		sec := "八股"
		topic := "Redis"
		if i%3 == 0 {
			topic = "JVM"
		} else if i%3 == 2 {
			topic = "RAG"
		}
		qs = append(qs, map[string]any{
			"id":         fmt.Sprintf("Q-%03d", i),
			"section":    sec,
			"topic":      topic,
			"title":      fmt.Sprintf("题目 %d 关于 %s", i, topic),
			"answer":     "标准答案内容",
			"key_points": []any{topic + "核心考点"},
		})
	}
	return library.Record{
		"projects":              []any{},
		"experiences":           []any{},
		"memorization_bank_ids": []any{"Q-003"}, // Deliberately excludes Q-001/Q-002 to test full-library scope
		"questions":             qs,
	}
}

func TestSelectJDQuestionsStrictRelevanceAndNoPadding(t *testing.T) {
	bank := sampleJDBank(6)
	calls := 0
	res, err := SelectJDQuestions(context.Background(), JDSelectionInput{
		Company:        "测试科技",
		Role:           "AI Agent 工程师",
		JobDescription: "负责 RAG 检索与 Redis 缓存优化，熟悉 Python。",
		Bank:           bank,
		Sections:       []string{"八股"},
		MaxCount:       20,
	}, func(_ context.Context, _, _ string) (string, error) {
		calls++
		// Includes: valid high-score (Q-002, Q-001), low-score (Q-003, score 65), empty reason (Q-004), hallucinated ID (FAKE-999), duplicate (Q-002)
		return "```json\n" + `{
			"jd_summary": "聚焦 RAG 与 Redis 高并发缓存",
			"core_requirements": ["RAG 检索", "Redis 缓存"],
			"selected": [
				{"id":"Q-002","score":94,"jd_requirement":"RAG 检索","reason":"直接命中 RAG 检索链路"},
				{"id":"Q-002","score":90,"jd_requirement":"重复项","reason":"重复"},
				{"id":"Q-003","score":65,"jd_requirement":"泛基础","reason":"低于阈值必须被丢弃"},
				{"id":"Q-004","score":88,"jd_requirement":"Redis","reason":""},
				{"id":"FAKE-999","score":99,"jd_requirement":"伪造","reason":"不存在的题号"},
				{"id":"Q-001","score":84,"jd_requirement":"Redis 缓存","reason":"直接对应 Redis 缓存优化"}
			],
			"gaps": ["Python asyncio 调优"]
		}` + "\n```", nil
	})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if calls != 1 {
		t.Fatalf("expected 1 AI call for small pool, got %d", calls)
	}
	if len(res.QuestionIDs) != 2 || res.QuestionIDs[0] != "Q-002" || res.QuestionIDs[1] != "Q-001" {
		t.Fatalf("expected strictly [Q-002 Q-001] without padding, got %v", res.QuestionIDs)
	}
	if res.Matches["Q-002"].Score != 94 || len(res.Gaps) != 1 || res.Gaps[0] != "Python asyncio 调优" {
		t.Fatalf("unexpected metadata: %+v", res)
	}
}

func TestSelectJDQuestionsRejectsWhenNothingRelevant(t *testing.T) {
	bank := sampleJDBank(6)
	_, err := SelectJDQuestions(context.Background(), JDSelectionInput{
		Role:           "iOS 音频底层工程师",
		JobDescription: "熟悉 CoreAudio、Metal 着色器与 DSP 音频算法。",
		Bank:           bank,
		Sections:       []string{"八股"},
		MaxCount:       10,
	}, func(_ context.Context, _, _ string) (string, error) {
		return `{"jd_summary":"iOS 底层音频","core_requirements":["CoreAudio","Metal"],"selected":[{"id":"Q-001","score":55,"jd_requirement":"无","reason":"泛基础"}],"gaps":["CoreAudio","Metal"]}`, nil
	})
	if err == nil || !strings.Contains(err.Error(), "CoreAudio") {
		t.Fatalf("expected strict rejection with gap note, got %v", err)
	}
}

func TestSelectJDQuestionsTwoStageFunnelAndEmptyStage1(t *testing.T) {
	bank := sampleJDBank(155)
	// Case 1: Stage 1 selects 0 groups -> stops immediately without Stage 2
	calls := 0
	_, err := SelectJDQuestions(context.Background(), JDSelectionInput{
		Role:           "嵌入式 FPGA 工程师",
		JobDescription: "熟悉 Verilog、Vivado 与片上总线。",
		Bank:           bank,
		Sections:       []string{"八股"},
		MaxCount:       15,
	}, func(_ context.Context, _, _ string) (string, error) {
		calls++
		return `{"jd_summary":"FPGA","core_requirements":["Verilog"],"excluded_stacks":["Java","Redis"],"selected_groups":[],"keywords":["Verilog"]}`, nil
	})
	if err == nil || calls != 1 {
		t.Fatalf("expected immediate stop after empty stage 1 (calls=%d, err=%v)", calls, err)
	}

	// Case 2: Stage 1 picks G02 (RAG), Stage 2 strictly selects high-score questions from narrowed pool
	calls = 0
	res, err := SelectJDQuestions(context.Background(), JDSelectionInput{
		Role:           "RAG 算法应用工程师",
		JobDescription: "负责企业级 RAG 混合检索、向量召回与重排优化。",
		Bank:           bank,
		Sections:       []string{"八股"},
		MaxCount:       2,
	}, func(_ context.Context, _, payload string) (string, error) {
		calls++
		if calls == 1 {
			return `{"jd_summary":"RAG 检索","core_requirements":["RAG 混合检索"],"excluded_stacks":["JVM"],"selected_groups":["G02"],"keywords":["RAG"]}`, nil
		}
		if strings.Contains(payload, "[Q-003]") {
			t.Fatalf("stage 2 payload leaked excluded JVM group: %s", payload[:min(300, len(payload))])
		}
		return `{"jd_summary":"RAG 检索","core_requirements":["RAG 混合检索"],"selected":[
			{"id":"Q-002","score":96,"jd_requirement":"RAG 混合检索","reason":"直接命中 RAG 核心机制"},
			{"id":"Q-005","score":91,"jd_requirement":"RAG 混合检索","reason":"命中 RAG 召回策略"},
			{"id":"Q-008","score":88,"jd_requirement":"RAG 混合检索","reason":"命中 RAG 评估"}
		],"gaps":[]}`, nil
	})
	if err != nil {
		t.Fatalf("two-stage selection failed: %v", err)
	}
	if calls != 2 || len(res.QuestionIDs) != 2 || res.QuestionIDs[0] != "Q-002" || res.QuestionIDs[1] != "Q-005" {
		t.Fatalf("unexpected two-stage result (calls=%d): %+v", calls, res)
	}
}

func TestAIGenerateRelevanceRankingChineseBigramsSkipCatalogAndStage1(t *testing.T) {
	qs := []any{
		map[string]any{
			"id": "PR-OLD", "section": "项目", "project_id": "p1", "topic": "电商/秒杀",
			"title": "秒杀系统如何防止库存超卖？", "answer": "使用 Lua 扣减库存。",
			"personal_seen_in": []any{"一面", "二面"},
		},
		map[string]any{
			"id": "BG-ALGO", "section": "八股", "topic": "算法基础",
			"title": "MongoDB 与 algorithm 索引结构", "answer": "讨论 mongo 索引。",
		},
		map[string]any{
			"id": "BG-GO", "section": "八股", "topic": "Go/并发",
			"title": "Go 协程调度与高并发链路优化", "answer": "GMP 模型与背压控制。",
		},
		map[string]any{
			"id": "BG-SYNC", "section": "八股", "topic": "分布式/数据同步",
			"title": "增量数据同步与车云实时传输如何保障低延迟与可靠性？",
			"answer": "通过 WebSocket 长连接与版本号实现浏览器实时推送。",
		},
		map[string]any{
			"id": "BG-SCHED", "section": "八股", "topic": "分布式/调度",
			"title": "任务调度分配与版本流转状态机如何设计？",
			"answer": "基于 DAG 调度与版本比对。",
		},
	}
	for i := 1; i <= 70; i++ {
		topic := "JVM/垃圾回收"
		if i > 35 {
			topic = "前端/CSS布局"
		}
		var personal []any
		if i <= 10 {
			personal = []any{"旧面经"}
		}
		ans := "探讨分代回收与盒模型排版细节。"
		if i == 1 {
			ans = "JDK 8 版本下的分代回收机制。"
		}
		qs = append(qs, map[string]any{
			"id": fmt.Sprintf("NOISE-%02d", i), "section": "八股", "topic": topic,
			"title": fmt.Sprintf("无关题目 %d 关于 %s", i, topic), "answer": ans,
			"personal_seen_in": personal,
		})
	}
	bank := library.Record{
		"projects": []any{map[string]any{
			"id": "p1", "name": "实时消息平台",
			"stacks": []any{"Go", "Redis", "Kafka"},
			"summary": "负责长连接推送与高并发消息链路",
		}},
		"experiences": []any{},
		"questions":   qs,
	}
	jd := "参与地图采建制发验全链路开发，负责建图调度、发版流转与版本管理；参与动态图层服务与增量数据同步；参与车云实时链路与浏览器实时数据传输，熟悉 Go。"

	// 1. External prompt with reference ranking: relevant Chinese/Go items rank ahead of unrelated project/personal-seen items, and noise is trimmed
	built, err := BuildJDExternalPrompt(JDSelectionInput{
		Company: "新石器慧通", Role: "地图平台研发实习生", JobDescription: jd,
		CustomRequirement: "结合岗位职责扩充知识", Bank: bank,
		Sections: []string{"项目", "八股"}, ProjectIDs: []string{"p1"},
		MaxCount: 8, SelectionKind: "custom", GenerationMode: "generate", CandidatePool: "all",
	})
	if err != nil {
		t.Fatalf("build external prompt failed: %v", err)
	}
	if built.MatchedCount != 3 || built.CandidateCount > 26 {
		t.Fatalf("expected trimmed relevant refs, got candidateCount=%d matchedCount=%d", built.CandidateCount, built.MatchedCount)
	}
	highPart, _, hasSplit := strings.Cut(built.Prompt, "【已选项目与题库背景锚点")
	if !hasSplit {
		t.Fatalf("expected prompt to split high-relevance catalog and background anchors")
	}
	for _, must := range []string{"[BG-SYNC]", "[BG-SCHED]", "[BG-GO]", "知识库高相关参考目录"} {
		if !strings.Contains(highPart, must) {
			t.Fatalf("expected high-relevance section to contain %q", must)
		}
	}
	for _, forbid := range []string{"[BG-ALGO]", "[PR-OLD]", "[NOISE-01]"} {
		if strings.Contains(highPart, forbid) {
			t.Fatalf("high-relevance section must not include %q", forbid)
		}
	}

	// 2. CandidatePool == "none" skips catalog cleanly even with empty sections
	skipBuilt, err := BuildJDExternalPrompt(JDSelectionInput{
		Company: "新石器慧通", Role: "地图平台研发实习生", JobDescription: jd,
		CustomRequirement: "岗位业务扩充，不出八股", Bank: bank,
		Sections: nil, ProjectIDs: []string{"p1"},
		MaxCount: 6, SelectionKind: "custom", GenerationMode: "generate", CandidatePool: "none",
	})
	if err != nil {
		t.Fatalf("skip catalog prompt failed: %v", err)
	}
	if skipBuilt.CandidateCount != 0 || skipBuilt.MatchedCount != 0 || strings.Contains(skipBuilt.Prompt, "[NOISE-01]") || !strings.Contains(skipBuilt.Prompt, "未附带知识库原题目录") {
		t.Fatalf("unexpected skip-catalog prompt result: count=%d matched=%d", skipBuilt.CandidateCount, skipBuilt.MatchedCount)
	}

	// 3. Direct-AI generate runs Stage 1 (> 60 eligible) and gracefully generates original questions when Stage 1 selects []
	calls := 0
	var stage2Payload string
	res, err := SelectJDQuestions(context.Background(), JDSelectionInput{
		Company: "新石器慧通", Role: "地图平台研发实习生", JobDescription: jd,
		CustomRequirement: "围绕岗位职责原创场景题", Bank: bank,
		Sections: []string{"项目", "八股"}, ProjectIDs: []string{"p1"},
		MaxCount: 2, SelectionKind: "custom", GenerationMode: "generate", CandidatePool: "all",
	}, func(_ context.Context, _, payload string) (string, error) {
		calls++
		if calls == 1 {
			return `{"jd_summary":"地图平台与车云实时链路","core_requirements":["车云实时传输","动态图层增量同步"],"excluded_stacks":["JVM","CSS"],"selected_groups":[],"keywords":["实时传输","增量同步","Go"]}`, nil
		}
		stage2Payload = payload
		return `{"paper_title":"地图平台岗位专题","jd_summary":"聚焦车云实时链路","core_requirements":["车云实时传输"],"questions":[{"title":"车云实时地图推送链路如何设计？","topic":"车云实时链路×Go","section":"岗位专题","answer":"按接入网关、增量订阅和断线补推三层设计。","followups":[{"q":"弱网断线怎么补齐？","a":"按版本号做增量断点续传。"}],"related_ids":[],"score":96,"jd_requirement":"车云实时链路","reason":"直击岗位职责"}],"gaps":[]}`, nil
	})
	if err != nil {
		t.Fatalf("direct AI generate with Stage 1 failed: %v", err)
	}
	if calls != 2 || len(res.QuestionIDs) != 1 || !strings.Contains(stage2Payload, "车云实时传输") || strings.Contains(stage2Payload, "[NOISE-01]") {
		t.Fatalf("unexpected Stage 1 generate behavior: calls=%d ids=%v", calls, res.QuestionIDs)
	}
}
