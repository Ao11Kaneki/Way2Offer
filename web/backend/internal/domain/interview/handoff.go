package interview

import (
	"fmt"
	"strings"
)

// PreviousFreeSessionChain walks previousSessionID links (oldest -> newest) with cycle protection.
func PreviousFreeSessionChain(sessions []FreeSession, startID string, maxDepth int) []FreeSession {
	startID = strings.TrimSpace(startID)
	if startID == "" || maxDepth <= 0 {
		return nil
	}
	byID := make(map[string]FreeSession, len(sessions))
	for _, s := range sessions {
		byID[s.ID] = s
	}
	var rev []FreeSession
	visited := make(map[string]bool)
	cur := startID
	for cur != "" && len(rev) < maxDepth && !visited[cur] {
		s, ok := byID[cur]
		if !ok {
			break
		}
		visited[cur] = true
		rev = append(rev, s)
		cur = strings.TrimSpace(s.PreviousSessionID)
	}
	for i, j := 0, len(rev)-1; i < j; i, j = i+1, j-1 {
		rev[i], rev[j] = rev[j], rev[i]
	}
	return rev
}

// BuildPreviousRoundContext renders a compact ATS-style handoff note for multi-round mock interviews.
func BuildPreviousRoundContext(chain []FreeSession, passScore int, maxRunes int) string {
	if len(chain) == 0 {
		return ""
	}
	if passScore <= 0 {
		passScore = 60
	}
	if maxRunes <= 0 {
		maxRunes = 3500
	}
	var sections []string
	for _, s := range chain {
		title := s.Role
		if strings.TrimSpace(s.CompanyName) != "" {
			title = strings.TrimSpace(s.CompanyName) + " · " + s.Role
		}
		day := s.CreatedAt
		if len(day) >= 10 {
			day = day[:10]
		}
		lines := []string{fmt.Sprintf("## %s（%s，%s）", s.RoundTitle, title, day)}
		hasStructured := false
		if s.ResultSummary != nil {
			sum := s.ResultSummary
			var head []string
			if sum.OverallScore != nil {
				head = append(head, fmt.Sprintf("综合得分 %d/100", *sum.OverallScore))
			}
			if sum.JDMatchScore != nil {
				head = append(head, fmt.Sprintf("JD 匹配度 %d%%", *sum.JDMatchScore))
			}
			if r := strings.TrimSpace(sum.HireRecommendation); r != "" {
				head = append(head, "录用倾向："+r)
			}
			if len(head) > 0 {
				lines = append(lines, "- 总体结论："+strings.Join(head, " · "))
			}
			if txt := strings.TrimSpace(sum.Summary); txt != "" {
				lines = append(lines, "- 面评摘要："+truncateRunes(txt, 240))
			}
			if gaps := nonEmptyTrimmed(sum.JDGapItems, 3); len(gaps) > 0 {
				lines = append(lines, "- 上轮 JD 能力缺口："+strings.Join(gaps, "；"))
			}
			if len(sum.Questions) > 0 {
				hasStructured = true
				var passed, weak []string
				for _, q := range sum.Questions {
					qt := strings.TrimSpace(q.Title)
					if qt == "" {
						continue
					}
					missed := nonEmptyTrimmed(q.Missed, 2)
					scoreTag := ""
					if q.Score != nil {
						scoreTag = fmt.Sprintf("（%d分）", *q.Score)
					}
					isWeak := (q.Score != nil && *q.Score < passScore) || len(missed) > 0
					if isWeak {
						detail := ""
						if len(missed) > 0 {
							detail = "：遗漏/待补「" + strings.Join(missed, "；") + "」"
						}
						weak = append(weak, "  - "+qt+scoreTag+detail)
					} else {
						passed = append(passed, "  - "+qt+scoreTag)
					}
				}
				if len(passed) > 0 {
					lines = append(lines, "- 已通过考点（严禁原题复读；同项目仅可升维追问取舍/瓶颈/兜底）：")
					lines = append(lines, passed...)
				}
				if len(weak) > 0 {
					lines = append(lines, "- 薄弱/存疑点（可挑 1–2 项换新场景复核）：")
					lines = append(lines, weak...)
				}
			}
		}
		if !hasStructured {
			if asked := extractFallbackAskedLines(s, 12); len(asked) > 0 {
				lines = append(lines, "- 前序已提问主题（避免原题重复）：")
				lines = append(lines, asked...)
			}
		}
		sections = append(sections, strings.Join(lines, "\n"))
	}
	return truncateRunes(strings.Join(sections, "\n\n"), maxRunes)
}

func nonEmptyTrimmed(in []string, limit int) []string {
	var out []string
	for _, s := range in {
		if t := strings.TrimSpace(s); t != "" {
			out = append(out, t)
			if len(out) >= limit {
				break
			}
		}
	}
	return out
}

func extractFallbackAskedLines(s FreeSession, limit int) []string {
	var out []string
	for _, m := range s.Messages {
		if m.Role != "assistant" {
			continue
		}
		var nonEmpty []string
		for _, ln := range strings.Split(m.Content, "\n") {
			if t := strings.TrimSpace(ln); t != "" {
				nonEmpty = append(nonEmpty, t)
			}
		}
		if len(nonEmpty) == 0 || !strings.HasPrefix(nonEmpty[0], "[第") || strings.Contains(nonEmpty[0], "追问") {
			continue
		}
		body := nonEmpty[0]
		if len(nonEmpty) > 1 {
			body = nonEmpty[1]
		}
		out = append(out, fmt.Sprintf("  - %s %s", nonEmpty[0], truncateRunes(body, 90)))
		if len(out) >= limit {
			break
		}
	}
	return out
}
