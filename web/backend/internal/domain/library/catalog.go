package library

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"
	"unicode"

	"way2offer-web/assets"
)

var Sections = []string{"实习/正职", "项目", "八股", "算法"}

type BankGroup struct {
	ID      string `json:"id"`
	Section string `json:"section"`
	Title   string `json:"title"`
}

type DuplicateMatch struct {
	ID        string  `json:"id"`
	DisplayID string  `json:"displayID"`
	Title     string  `json:"title"`
	Section   string  `json:"section"`
	Exact     bool    `json:"exact"`
	Score     float64 `json:"score"`
}

func DefaultTopics() map[string][]string {
	out := map[string][]string{}
	data, err := assets.InterviewAgent.ReadFile("interview-agent/topics.json")
	if err == nil {
		_ = json.Unmarshal(data, &out)
	}
	return out
}

func TopicCatalog(bank Record) map[string][]string {
	raw, ok := bank["topic_catalog"]
	if !ok || raw == nil {
		return DefaultTopics()
	}
	m, ok := raw.(map[string]any)
	if !ok {
		return DefaultTopics()
	}
	out := make(map[string][]string, len(m))
	for fam, val := range m {
		if arr, ok := val.([]any); ok {
			list := make([]string, 0, len(arr))
			for _, x := range arr {
				if s, ok := x.(string); ok && strings.TrimSpace(s) != "" {
					list = append(list, s)
				}
			}
			out[fam] = list
		}
	}
	if len(out) == 0 {
		return DefaultTopics()
	}
	return out
}

func TopicSubcategory(topic string, catalog map[string][]string) string {
	trimmed := strings.TrimSpace(topic)
	if trimmed == "" {
		return "其他"
	}
	primary := trimmed
	if idx := strings.Index(trimmed, "/"); idx >= 0 {
		primary = strings.TrimSpace(trimmed[:idx])
	}
	if primary == "" {
		return "其他"
	}
	key := strings.ToLower(primary)
	for _, subjects := range catalog {
		for _, sub := range subjects {
			if strings.ToLower(strings.TrimSpace(sub)) == key {
				return sub
			}
		}
	}
	return primary
}

func TopicFamily(topic string, catalog map[string][]string) string {
	trimmed := strings.TrimSpace(topic)
	if trimmed == "" {
		return "其他"
	}
	primary := trimmed
	if idx := strings.Index(trimmed, "/"); idx >= 0 {
		primary = strings.TrimSpace(trimmed[:idx])
	}
	key := strings.ToLower(primary)
	for fam, subjects := range catalog {
		if strings.ToLower(strings.TrimSpace(fam)) == key {
			return fam
		}
		for _, sub := range subjects {
			if strings.ToLower(strings.TrimSpace(sub)) == key {
				return fam
			}
		}
	}
	return "其他"
}

func DisplayID(q Record) string {
	id := q.Str("id")
	sec := q.Str("section")
	if sec != "项目" && sec != "实习/正职" {
		return id
	}
	num, ok := q.Int("display_number")
	if !ok || num <= 0 {
		return id
	}
	idx := strings.LastIndex(id, "-")
	if idx < 0 {
		return id
	}
	return fmt.Sprintf("%s%03d", id[:idx+1], num)
}

func SeenCount(q Record) int {
	if q.Str("section") == "算法" {
		return 0
	}
	uniq := map[string]struct{}{}
	for _, s := range q.Strings("seen_in") {
		uniq[s] = struct{}{}
	}
	return len(uniq)
}

func PersonalSeenCount(q Record) int {
	if q.Str("section") == "算法" {
		return 0
	}
	uniq := map[string]struct{}{}
	for _, s := range q.Strings("personal_seen_in") {
		uniq[s] = struct{}{}
	}
	return len(uniq)
}

func RankQuestions(questions []Record) []Record {
	out := make([]Record, len(questions))
	copy(out, questions)
	sort.SliceStable(out, func(i, j int) bool {
		a, b := out[i], out[j]
		aAlg, bAlg := a.Str("section") == "算法", b.Str("section") == "算法"
		if aAlg && bAlg {
			ca, okA := a.Int("codetop_rank")
			cb, okB := b.Int("codetop_rank")
			if !okA {
				ca = 1 << 30
			}
			if !okB {
				cb = 1 << 30
			}
			if ca != cb {
				return ca < cb
			}
			return a.Str("id") < b.Str("id")
		}
		pa, pb := PersonalSeenCount(a), PersonalSeenCount(b)
		if pa != pb {
			return pa > pb
		}
		sa, sb := max(SeenCount(a), pa), max(SeenCount(b), pb)
		if sa != sb {
			return sa > sb
		}
		if (a.Str("section") == "项目" || a.Str("section") == "实习/正职") && a.Str("section") == b.Str("section") {
			na, okA := a.Int("display_number")
			if !okA {
				na, okA = a.Int("interview_rank")
			}
			if !okA {
				na = 1 << 30
			}
			nb, okB := b.Int("display_number")
			if !okB {
				nb, okB = b.Int("interview_rank")
			}
			if !okB {
				nb = 1 << 30
			}
			if na != nb {
				return na < nb
			}
		}
		return a.Str("id") < b.Str("id")
	})
	return out
}

// ReorderSubset replaces the positions occupied by orderedSubset within fullOrder,
// preserving relative positions of items outside orderedSubset.
func ReorderSubset(orderedSubset, fullOrder []string) []string {
	seen := make(map[string]struct{}, len(orderedSubset))
	deduped := make([]string, 0, len(orderedSubset))
	for _, id := range orderedSubset {
		if id == "" {
			continue
		}
		if _, dup := seen[id]; dup {
			continue
		}
		seen[id] = struct{}{}
		deduped = append(deduped, id)
	}
	if len(deduped) == 0 {
		return append([]string(nil), fullOrder...)
	}
	result := make([]string, 0, max(len(fullOrder), len(deduped)))
	nextIdx := 0
	for _, id := range fullOrder {
		if _, inSub := seen[id]; inSub {
			if nextIdx < len(deduped) {
				result = append(result, deduped[nextIdx])
				nextIdx++
			}
		} else {
			result = append(result, id)
		}
	}
	for nextIdx < len(deduped) {
		result = append(result, deduped[nextIdx])
		nextIdx++
	}
	return result
}

// ApplyPinnedOrder moves questions whose IDs appear in pinnedIDs to the front
// in the exact order of pinnedIDs, preserving the existing order of unpinned items.
func ApplyPinnedOrder(questions []Record, pinnedIDs []string) []Record {
	if len(pinnedIDs) == 0 || len(questions) <= 1 {
		return questions
	}
	byID := make(map[string]Record, len(questions))
	for _, q := range questions {
		byID[q.Str("id")] = q
	}
	placed := make(map[string]struct{}, len(pinnedIDs))
	out := make([]Record, 0, len(questions))
	for _, id := range pinnedIDs {
		if _, dup := placed[id]; dup {
			continue
		}
		if q, ok := byID[id]; ok {
			placed[id] = struct{}{}
			out = append(out, q)
		}
	}
	if len(placed) == 0 {
		return questions
	}
	for _, q := range questions {
		if _, ok := placed[q.Str("id")]; !ok {
			out = append(out, q)
		}
	}
	return out
}

func GroupOf(q Record, projects, experiences []Record, catalog map[string][]string) BankGroup {
	sec := q.Str("section")
	switch sec {
	case "实习/正职":
		eid := q.Str("experience_id")
		name := eid
		for _, e := range experiences {
			if e.Str("id") == eid && e.Str("name") != "" {
				name = e.Str("name")
				break
			}
		}
		return BankGroup{ID: "experience:" + eid, Section: sec, Title: name}
	case "项目":
		pid := q.Str("project_id")
		name := pid
		for _, p := range projects {
			if p.Str("id") == pid && p.Str("name") != "" {
				name = p.Str("name")
				break
			}
		}
		return BankGroup{ID: "project:" + pid, Section: sec, Title: name}
	case "八股":
		fam := TopicFamily(q.StrFallback("topic", "未分类"), catalog)
		return BankGroup{ID: "八股:" + fam, Section: sec, Title: fam}
	default:
		return BankGroup{ID: sec + ":" + sec, Section: sec, Title: sec}
	}
}

func sectionIdx(sec string) int {
	for i, s := range Sections {
		if s == sec {
			return i
		}
	}
	return 5
}

func IsDeprecated(q Record) bool {
	return strings.EqualFold(q.Str("status"), "deprecated")
}

func Groups(bank Record) []BankGroup {
	questions := bank.Records("questions")
	projects := bank.Records("projects")
	experiences := bank.Records("experiences")
	catalog := TopicCatalog(bank)
	order := bank.Strings("group_order")
	rankMap := make(map[string]int, len(order))
	for i, id := range order {
		if _, exists := rankMap[id]; !exists {
			rankMap[id] = i
		}
	}
	seen := map[string]BankGroup{}
	for _, q := range questions {
		if IsDeprecated(q) {
			continue
		}
		g := GroupOf(q, projects, experiences, catalog)
		seen[g.ID] = g
	}
	// Also include registered projects and experiences even if they have 0 questions yet
	for _, e := range experiences {
		if id := e.Str("id"); id != "" {
			gid := "experience:" + id
			if _, ok := seen[gid]; !ok {
				seen[gid] = BankGroup{ID: gid, Section: "实习/正职", Title: e.StrFallback("name", id)}
			}
		}
	}
	for _, p := range projects {
		if id := p.Str("id"); id != "" {
			gid := "project:" + id
			if _, ok := seen[gid]; !ok {
				seen[gid] = BankGroup{ID: gid, Section: "项目", Title: p.StrFallback("name", id)}
			}
		}
	}
	out := make([]BankGroup, 0, len(seen))
	for _, g := range seen {
		out = append(out, g)
	}
	sort.Slice(out, func(i, j int) bool {
		li, rj := sectionIdx(out[i].Section), sectionIdx(out[j].Section)
		if li != rj {
			return li < rj
		}
		lr, lok := rankMap[out[i].ID]
		rr, rok := rankMap[out[j].ID]
		if lok != rok {
			return lok
		}
		if lok && lr != rr {
			return lr < rr
		}
		if out[i].Title != out[j].Title {
			return out[i].Title < out[j].Title
		}
		return out[i].ID < out[j].ID
	})
	return out
}

func NormalizeTitle(s string) string {
	var b strings.Builder
	for _, r := range strings.ToLower(strings.TrimSpace(s)) {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			b.WriteRune(r)
		}
	}
	return b.String()
}

func bigrams(s string) map[string]struct{} {
	runes := []rune(s)
	out := make(map[string]struct{})
	if len(runes) < 2 {
		if len(runes) == 1 {
			out[string(runes)] = struct{}{}
		}
		return out
	}
	for i := 0; i < len(runes)-1; i++ {
		out[string(runes[i:i+2])] = struct{}{}
	}
	return out
}

// FindDuplicates mirrors InterviewQuestionEditor live duplicate detection (limit 3).
func FindDuplicates(title string, questions []Record, excludeID string) []DuplicateMatch {
	norm := NormalizeTitle(title)
	if len([]rune(norm)) < 2 {
		return nil
	}
	bgA := bigrams(norm)
	var matches []DuplicateMatch
	for _, q := range questions {
		if IsDeprecated(q) || q.Str("id") == excludeID {
			continue
		}
		candidates := append([]string{q.Str("title")}, q.Strings("aliases")...)
		best := 0.0
		exact := false
		for _, c := range candidates {
			nc := NormalizeTitle(c)
			if nc == "" {
				continue
			}
			if nc == norm {
				exact = true
				best = 1.0
				break
			}
			rA, rC := []rune(norm), []rune(nc)
			shorter, longer := len(rA), len(rC)
			if shorter > longer {
				shorter, longer = longer, shorter
			}
			if shorter >= 4 && (strings.Contains(nc, norm) || strings.Contains(norm, nc)) {
				ratio := float64(shorter) / float64(longer)
				if ratio >= 0.72 && ratio > best {
					best = ratio
				}
			}
			bgC := bigrams(nc)
			inter := 0
			for k := range bgA {
				if _, ok := bgC[k]; ok {
					inter++
				}
			}
			union := len(bgA) + len(bgC) - inter
			if union > 0 {
				jacc := float64(inter) / float64(union)
				if jacc >= 0.42 && jacc > best {
					best = jacc
				}
			}
		}
		if exact || best >= 0.42 {
			matches = append(matches, DuplicateMatch{
				ID:        q.Str("id"),
				DisplayID: DisplayID(q),
				Title:     q.Str("title"),
				Section:   q.Str("section"),
				Exact:     exact,
				Score:     best,
			})
		}
	}
	sort.Slice(matches, func(i, j int) bool {
		if matches[i].Exact != matches[j].Exact {
			return matches[i].Exact
		}
		return matches[i].Score > matches[j].Score
	})
	if len(matches) > 3 {
		matches = matches[:3]
	}
	return matches
}

// NextQuestionID allocates the next sequential prefix-NNN ID (e.g. BG-004, OF-003, ALG-001).
func NextQuestionID(prefix string, questions []Record) string {
	p := strings.ToUpper(strings.TrimSpace(prefix))
	if p == "" {
		p = "BG"
	}
	maxN := 0
	for _, q := range questions {
		id := q.Str("id")
		if strings.HasPrefix(id, p+"-") {
			rest := id[len(p)+1:]
			var n int
			if _, err := fmt.Sscanf(rest, "%d", &n); err == nil && n > maxN {
				maxN = n
			}
		}
	}
	return fmt.Sprintf("%s-%03d", p, maxN+1)
}
