package interview

import (
	"encoding/json"
	"math"
	"regexp"
	"strconv"
	"strings"

	"way2offer-web/internal/domain/quota"
)

type ParsedReceipt struct {
	Format        string            `json:"format"` // "way2offerReceipt" | "json" | "markdownReport" | "rawTranscript"
	Company       string            `json:"company"`
	Role          string            `json:"role"`
	Round         string            `json:"round"`
	QuestionCount int               `json:"questionCount"`
	CleanMarkdown string            `json:"cleanMarkdown"`
	Summary       FreeResultSummary `json:"summary"`
}

var (
	reWay2OfferFence = regexp.MustCompile("(?is)```\\s*way2offer-receipt\\s*\\n([\\s\\S]*?)```")
	reJSONFence      = regexp.MustCompile("(?is)```\\s*json\\s*\\n([\\s\\S]*?)```")
	reStripReceipt   = regexp.MustCompile("(?is)(?:\\n#{1,4}\\s*[^\\n]*导入回执[^\\n]*\\s*)?```\\s*way2offer-receipt[\\s\\S]*?```\\s*")
	reOverallScore   = regexp.MustCompile(`(?:综合得分|总分)[：:]\s*(\d{1,3}(?:\.\d+)?)\s*(?:/\s*100|分)?`)
	reJDScore        = regexp.MustCompile(`(?:JD\s*匹配度|人岗匹配度|岗位匹配度)[：:]\s*(\d{1,3}(?:\.\d+)?)\s*(?:/\s*100|分|%)?`)
	reHireRec        = regexp.MustCompile(`(?:录用倾向|倾向)[：:]\s*(强烈推荐|推荐|待定|不推荐)`)
)

type rawReceiptJSON struct {
	Company            string   `json:"company"`
	Role               string   `json:"role"`
	Round              string   `json:"round"`
	QuestionCount      int      `json:"question_count"`
	OverallScore       *float64 `json:"overall_score"`
	JDMatchScore       *float64 `json:"jd_match_score"`
	HireRecommendation string   `json:"hire_recommendation"`
	Summary            string   `json:"summary"`
	JDHighlights       []string `json:"jd_highlights"`
	JDGaps             []string `json:"jd_gaps"`
	Questions          []struct {
		Title           string   `json:"title"`
		Topic           string   `json:"topic"`
		Score           *float64 `json:"score"`
		AskedQuestion   string   `json:"asked_question"`
		FollowUps       []string `json:"follow_ups"`
		Covered         []string `json:"covered"`
		AnswerSummary   string   `json:"answer_summary"`
		Missed          []string `json:"missed"`
		ReferenceAnswer string   `json:"reference_answer"`
		Improved        string   `json:"improved"`
		Feedback        string   `json:"feedback"`
	} `json:"questions"`
	WeakNotes []struct {
		Question  string `json:"question"`
		KeyPoints string `json:"key_points"`
	} `json:"weak_notes"`
}

func clampScore(v float64) int {
	n := int(math.Round(v))
	if n < 0 {
		return 0
	}
	if n > 100 {
		return 100
	}
	return n
}

func capStrings(xs []string, limit int) []string {
	var out []string
	for _, s := range xs {
		t := strings.TrimSpace(s)
		if t != "" {
			out = append(out, t)
			if len(out) >= limit {
				break
			}
		}
	}
	return out
}

func StripReceiptBlock(md string) string {
	return strings.TrimSpace(reStripReceipt.ReplaceAllString(md, "\n"))
}

// ParseReceipt mirrors macOS FreeAIInterviewReceiptParser with JSON fence priority, 10-point auto-scaling, and Markdown fallback.
func ParseReceipt(raw string) ParsedReceipt {
	trimmed := strings.TrimSpace(raw)
	res := ParsedReceipt{
		Format:        "rawTranscript",
		CleanMarkdown: StripReceiptBlock(trimmed),
	}
	if trimmed == "" {
		return res
	}

	var jsonStr string
	var format string
	if matches := reWay2OfferFence.FindAllStringSubmatch(trimmed, -1); len(matches) > 0 {
		jsonStr = strings.TrimSpace(matches[len(matches)-1][1])
		format = "way2offerReceipt"
	} else if matches := reJSONFence.FindAllStringSubmatch(trimmed, -1); len(matches) > 0 {
		jsonStr = strings.TrimSpace(matches[len(matches)-1][1])
		format = "json"
	} else if strings.HasPrefix(trimmed, "{") && strings.HasSuffix(trimmed, "}") {
		jsonStr = trimmed
		format = "json"
	}

	if jsonStr != "" {
		var rj rawReceiptJSON
		if json.Unmarshal([]byte(jsonStr), &rj) == nil && hasMeaningfulReceipt(rj) {
			res.Format = format
			res.Company = strings.TrimSpace(rj.Company)
			res.Role = strings.TrimSpace(rj.Role)
			res.Round = strings.TrimSpace(rj.Round)
			res.QuestionCount = rj.QuestionCount

			var sum FreeResultSummary
			if rj.OverallScore != nil {
				v := clampScore(*rj.OverallScore)
				sum.OverallScore = &v
			}
			if rj.JDMatchScore != nil {
				v := clampScore(*rj.JDMatchScore)
				sum.JDMatchScore = &v
			}
			sum.HireRecommendation = strings.TrimSpace(rj.HireRecommendation)
			sum.Summary = strings.TrimSpace(rj.Summary)
			sum.JDMatchedHighlights = capStrings(rj.JDHighlights, 8)
			sum.JDGapItems = capStrings(rj.JDGaps, 8)

			// 10-point auto-scaling check matching macOS
			scale10 := shouldScale10(rj)
			for _, q := range rj.Questions {
				if strings.TrimSpace(q.Title) == "" && strings.TrimSpace(q.AskedQuestion) == "" {
					continue
				}
				var sc *int
				if q.Score != nil {
					val := *q.Score
					if scale10 {
						val *= 10
					}
					v := clampScore(val)
					sc = &v
				}
				title := strings.TrimSpace(q.Title)
				if title == "" {
					title = strings.TrimSpace(q.AskedQuestion)
				}
				sum.Questions = append(sum.Questions, FreeQuestionReview{
					ID:              quota.NewUUID(),
					Title:           title,
					Topic:           strings.TrimSpace(q.Topic),
					Score:           sc,
					AskedQuestion:   strings.TrimSpace(q.AskedQuestion),
					FollowUps:       capStrings(q.FollowUps, 8),
					CoveredPoints:   capStrings(q.Covered, 8),
					AnswerSummary:   strings.TrimSpace(q.AnswerSummary),
					Feedback:        strings.TrimSpace(q.Feedback),
					Missed:          capStrings(q.Missed, 8),
					ReferenceAnswer: strings.TrimSpace(q.ReferenceAnswer),
					Improved:        strings.TrimSpace(q.Improved),
				})
			}
			for _, wn := range rj.WeakNotes {
				if strings.TrimSpace(wn.Question) == "" {
					continue
				}
				sum.WeakNotes = append(sum.WeakNotes, FreeWeakNote{
					ID:        quota.NewUUID(),
					Question:  strings.TrimSpace(wn.Question),
					KeyPoints: strings.TrimSpace(wn.KeyPoints),
				})
			}
			res.Summary = sum
			if format != "json" || !strings.HasPrefix(trimmed, "{") {
				mergeMarkdownFallback(&res.Summary, res.CleanMarkdown)
			}
			return res
		}
	}

	// Markdown regex fallback
	var mdSum FreeResultSummary
	if mergeMarkdownFallback(&mdSum, res.CleanMarkdown) {
		res.Format = "markdownReport"
		res.Summary = mdSum
	}
	return res
}

func hasMeaningfulReceipt(rj rawReceiptJSON) bool {
	return rj.OverallScore != nil || rj.JDMatchScore != nil || strings.TrimSpace(rj.HireRecommendation) != "" ||
		strings.TrimSpace(rj.Summary) != "" || len(rj.Questions) > 0 || len(rj.WeakNotes) > 0
}

func shouldScale10(rj rawReceiptJSON) bool {
	hasPos := false
	anyFrac := false
	for _, q := range rj.Questions {
		if q.Score == nil || *q.Score <= 0 {
			continue
		}
		hasPos = true
		if *q.Score > 10 {
			return false
		}
		if math.Floor(*q.Score) != *q.Score {
			anyFrac = true
		}
	}
	if !hasPos {
		return false
	}
	return (rj.OverallScore != nil && *rj.OverallScore > 20) || anyFrac
}

func mergeMarkdownFallback(sum *FreeResultSummary, md string) bool {
	matched := false
	if sum.OverallScore == nil {
		if m := reOverallScore.FindStringSubmatch(md); len(m) > 1 {
			if f, err := strconv.ParseFloat(m[1], 64); err == nil {
				v := clampScore(f)
				sum.OverallScore = &v
				matched = true
			}
		}
	}
	if sum.JDMatchScore == nil {
		if m := reJDScore.FindStringSubmatch(md); len(m) > 1 {
			if f, err := strconv.ParseFloat(m[1], 64); err == nil {
				v := clampScore(f)
				sum.JDMatchScore = &v
				matched = true
			}
		}
	}
	if sum.HireRecommendation == "" {
		if m := reHireRec.FindStringSubmatch(md); len(m) > 1 {
			sum.HireRecommendation = m[1]
			matched = true
		}
	}
	return matched
}
