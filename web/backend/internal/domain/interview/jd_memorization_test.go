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
