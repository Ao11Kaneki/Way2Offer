package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"regexp"
	"slices"
	"strings"
	"unicode"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

var rePersonalLeadMarker = regexp.MustCompile(`^\s*(?:[Qq]\s*\d+\s*[\.、:：\)\]]\s*|\d+\s*[\.、:：\)\]]\s*|[（\(]\d+[）\)]\s*|[一二三四五六七八九十]+\s*[、\.]\s*|[-*•·▪︎]\s+|追问\s*\d*\s*[:：]\s*)`)

func normalizePersonalKey(s string) string {
	var b strings.Builder
	for _, r := range strings.ToLower(s) {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			b.WriteRune(r)
		}
	}
	return b.String()
}

func splitPersonalQuestions(rawText string) []string {
	text := strings.ReplaceAll(strings.ReplaceAll(rawText, "\r\n", "\n"), "\r", "\n")
	var out []string
	seen := map[string]bool{}
	for _, rawLine := range strings.Split(text, "\n") {
		trimmed := strings.TrimSpace(rawLine)
		if trimmed == "" {
			continue
		}
		if strings.HasPrefix(trimmed, "#") && len([]rune(trimmed)) <= 20 && !strings.ContainsAny(trimmed, "？?") {
			continue
		}
		if strings.Trim(trimmed, "-=*_") == "" {
			continue
		}
		cleaned := strings.TrimSpace(rePersonalLeadMarker.ReplaceAllString(trimmed, ""))
		if len([]rune(cleaned)) < 2 {
			continue
		}
		key := normalizePersonalKey(cleaned)
		if key != "" && !seen[key] {
			seen[key] = true
			out = append(out, cleaned)
		}
	}
	return out
}

func personalTokenize(s string) []string {
	var tokens []string
	seen := map[string]bool{}
	add := func(t string) {
		if t != "" && !seen[t] {
			seen[t] = true
			tokens = append(tokens, t)
		}
	}
	var asciiBuf strings.Builder
	var cjk []rune
	flushAscii := func() {
		if asciiBuf.Len() >= 2 {
			add(asciiBuf.String())
		}
		asciiBuf.Reset()
	}
	flushCJK := func() {
		if len(cjk) >= 2 {
			for i := 0; i < len(cjk)-1; i++ {
				add(string(cjk[i : i+2]))
			}
		}
		cjk = cjk[:0]
	}
	for _, r := range strings.ToLower(s) {
		if r < 128 && (unicode.IsLetter(r) || unicode.IsDigit(r) || r == '+' || r == '#') {
			flushCJK()
			asciiBuf.WriteRune(r)
		} else if r >= 0x4E00 && r <= 0x9FFF {
			flushAscii()
			cjk = append(cjk, r)
		} else {
			flushAscii()
			flushCJK()
		}
	}
	flushAscii()
	flushCJK()
	return tokens
}

func personalMatchScore(rawQ string, q library.Record, tokens []string) int {
	normRaw := normalizePersonalKey(rawQ)
	normTitle := normalizePersonalKey(q.Str("title"))
	if normRaw != "" && normRaw == normTitle {
		return 100
	}
	if normRaw != "" {
		for _, alias := range q.Strings("aliases") {
			if normalizePersonalKey(alias) == normRaw {
				return 95
			}
		}
		if normTitle != "" && (strings.Contains(normTitle, normRaw) || strings.Contains(normRaw, normTitle)) {
			minLen := len([]rune(normRaw))
			if tLen := len([]rune(normTitle)); tLen < minLen {
				minLen = tLen
			}
			if minLen >= 4 {
				return 80
			}
		}
	}
	if len(tokens) == 0 {
		return 0
	}
	hayParts := append([]string{q.Str("title"), q.Str("topic")}, q.Strings("aliases")...)
	hay := strings.ToLower(strings.Join(hayParts, " "))
	hits := 0
	for _, tok := range tokens {
		if strings.Contains(hay, tok) {
			hits++
		}
	}
	denom := len(tokens)
	if denom < 3 {
		denom = 3
	}
	return hits * 100 / denom
}

func bestPersonalMatchID(rawQ string, projIDs, expIDs []string, questions []library.Record) string {
	pSet := map[string]bool{}
	for _, p := range projIDs {
		pSet[p] = true
	}
	eSet := map[string]bool{}
	for _, e := range expIDs {
		eSet[e] = true
	}
	hasEntity := len(pSet) > 0 || len(eSet) > 0
	tokens := personalTokenize(rawQ)
	bestID := ""
	bestScore := 0
	for _, q := range questions {
		if strings.EqualFold(q.Str("status"), "deprecated") {
			continue
		}
		sec := q.Str("section")
		if !hasEntity {
			if sec == "项目" || sec == "实习/正职" {
				continue
			}
		} else {
			if sec == "项目" && !pSet[q.Str("project_id")] {
				continue
			}
			if sec == "实习/正职" && !eSet[q.Str("experience_id")] {
				continue
			}
		}
		score := personalMatchScore(rawQ, q, tokens)
		if hasEntity && (sec == "项目" || sec == "实习/正职") && score >= 25 {
			score += 15
		}
		if score > bestScore {
			bestScore = score
			bestID = q.Str("id")
		}
	}
	if bestScore >= 42 {
		return bestID
	}
	return ""
}

func dedupNonEmpty(xs []string) []string {
	var out []string
	seen := map[string]bool{}
	for _, s := range xs {
		t := strings.TrimSpace(s)
		if t != "" && !seen[t] {
			seen[t] = true
			out = append(out, t)
		}
	}
	return out
}

func parsePersonalFollowups(raw any) []any {
	arr, ok := raw.([]any)
	if !ok || len(arr) == 0 {
		return nil
	}
	var out []any
	seenIdx := map[string]int{}
	for _, entry := range arr {
		var fq, fa string
		switch v := entry.(type) {
		case string:
			fq = strings.TrimSpace(v)
		case map[string]any:
			if s, ok := v["q"].(string); ok {
				fq = strings.TrimSpace(s)
			}
			if s, ok := v["a"].(string); ok {
				fa = strings.TrimSpace(s)
			}
		}
		if fq == "" {
			continue
		}
		if idx, dup := seenIdx[fq]; dup {
			if fa != "" {
				if existing, ok := out[idx].(map[string]any); ok && strings.TrimSpace(fmt.Sprint(existing["a"])) == "" {
					existing["a"] = fa
				}
			}
			continue
		}
		obj := map[string]any{"q": fq}
		if fa != "" {
			obj["a"] = fa
		}
		seenIdx[fq] = len(out)
		out = append(out, obj)
	}
	return out
}

func personalFollowupTexts(fups []any) []string {
	var out []string
	for _, entry := range fups {
		if m, ok := entry.(map[string]any); ok {
			if q, ok := m["q"].(string); ok && strings.TrimSpace(q) != "" {
				out = append(out, strings.TrimSpace(q))
			}
		} else if s, ok := entry.(string); ok && strings.TrimSpace(s) != "" {
			out = append(out, strings.TrimSpace(s))
		}
	}
	return out
}

func normalizePersonalInterviewItems(bank library.Record, rawItems []library.Record) ([]library.Record, []string, []string) {
	qByID := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		if library.IsDeprecated(q) {
			continue
		}
		qByID[q.Str("id")] = q
	}
	validProj := map[string]bool{}
	for _, p := range bank.Records("projects") {
		validProj[p.Str("id")] = true
	}
	validExp := map[string]bool{}
	for _, e := range bank.Records("experiences") {
		validExp[e.Str("id")] = true
	}
	var out []library.Record
	var allProj, allExp []string
	for idx, it := range rawItems {
		rq := strings.TrimSpace(it.Str("raw_question"))
		if rq == "" {
			continue
		}
		var pids []string
		for _, p := range dedupNonEmpty(it.Strings("project_ids")) {
			if validProj[p] {
				pids = append(pids, p)
			}
		}
		var eids []string
		for _, e := range dedupNonEmpty(it.Strings("experience_ids")) {
			if validExp[e] {
				eids = append(eids, e)
			}
		}
		rawLinks := dedupNonEmpty(it.Strings("linked_question_ids"))
		if single := strings.TrimSpace(it.Str("question_id")); single != "" && !slices.Contains(rawLinks, single) {
			rawLinks = append([]string{single}, rawLinks...)
		}
		var links []string
		for _, qid := range rawLinks {
			q, ok := qByID[qid]
			if !ok {
				continue
			}
			links = append(links, qid)
			if q.Str("section") == "项目" && q.Str("project_id") != "" && !slices.Contains(pids, q.Str("project_id")) {
				pids = append(pids, q.Str("project_id"))
			}
			if q.Str("section") == "实习/正职" && q.Str("experience_id") != "" && !slices.Contains(eids, q.Str("experience_id")) {
				eids = append(eids, q.Str("experience_id"))
			}
		}
		id := strings.TrimSpace(it.Str("id"))
		if id == "" {
			id = fmt.Sprintf("item-%d", idx+1)
		}
		var linkedFollowups []any
		seenLF := map[string]bool{}
		for _, lf := range it.Records("linked_followups") {
			lfQID := strings.TrimSpace(lf.Str("question_id"))
			lfQ := strings.TrimSpace(lf.Str("q"))
			if lfQID == "" || lfQ == "" {
				continue
			}
			if _, ok := qByID[lfQID]; !ok {
				continue
			}
			k := lfQID + "\x00" + strings.ToLower(lfQ)
			if seenLF[k] {
				continue
			}
			seenLF[k] = true
			if !slices.Contains(links, lfQID) {
				links = append(links, lfQID)
			}
			linkedFollowups = append(linkedFollowups, map[string]any{"question_id": lfQID, "q": lfQ})
		}
		firstQID := ""
		if len(links) > 0 {
			firstQID = links[0]
		}
		followups := parsePersonalFollowups(it["followups"])
		rec := library.Record{
			"id":           id,
			"raw_question": rq,
			"question_id":  firstQID,
		}
		if len(followups) > 0 {
			rec["followups"] = followups
		}
		if len(links) > 0 {
			rec["linked_question_ids"] = toStrAnySlice(links)
		}
		if len(linkedFollowups) > 0 {
			rec["linked_followups"] = linkedFollowups
		}
		if len(pids) > 0 {
			rec["project_ids"] = toStrAnySlice(pids)
			allProj = append(allProj, pids...)
		}
		if len(eids) > 0 {
			rec["experience_ids"] = toStrAnySlice(eids)
			allExp = append(allExp, eids...)
		}
		if covered := dedupNonEmpty(it.Strings("covered_points")); len(covered) > 0 {
			rec["covered_points"] = toStrAnySlice(covered)
		}
		if missed := dedupNonEmpty(it.Strings("missed")); len(missed) > 0 {
			rec["missed"] = toStrAnySlice(missed)
		}
		if note := strings.TrimSpace(it.Str("note")); note != "" {
			rec["note"] = note
		}
		out = append(out, rec)
	}
	return out, dedupNonEmpty(allProj), dedupNonEmpty(allExp)
}

func reconcilePersonalSeenIn(bank library.Record, sourceName string) {
	sourceName = strings.TrimSpace(sourceName)
	if sourceName == "" {
		return
	}
	linkedIDs := map[string]bool{}
	linkedFups := map[string]map[string]bool{}
	for _, iv := range bank.Records("personal_interviews") {
		if strings.TrimSpace(iv.StrFallback("source_name", iv.Str("name"))) != sourceName {
			continue
		}
		for _, it := range iv.Records("items") {
			for _, qid := range it.Strings("linked_question_ids") {
				if qid != "" {
					linkedIDs[qid] = true
				}
			}
			if qid := it.Str("question_id"); qid != "" {
				linkedIDs[qid] = true
			}
			for _, lf := range it.Records("linked_followups") {
				rqid := strings.TrimSpace(lf.Str("question_id"))
				rq := strings.ToLower(strings.TrimSpace(lf.Str("q")))
				if rqid != "" && rq != "" {
					linkedIDs[rqid] = true
					if linkedFups[rqid] == nil {
						linkedFups[rqid] = map[string]bool{}
					}
					linkedFups[rqid][rq] = true
				}
			}
		}
	}
	questions := bank.Records("questions")
	for i, q := range questions {
		if q.Str("section") == "算法" {
			continue
		}
		qid := q.Str("id")
		pseen := q.Strings("personal_seen_in")
		hadPersonal := slices.Contains(pseen, sourceName)
		if linkedIDs[qid] {
			if !hadPersonal {
				q["personal_seen_in"] = toStrAnySlice(append(pseen, sourceName))
			}
			seen := q.Strings("seen_in")
			if !slices.Contains(seen, sourceName) {
				q["seen_in"] = toStrAnySlice(append(seen, sourceName))
			}
		} else if hadPersonal {
			nextP := slices.DeleteFunc(append([]string{}, pseen...), func(x string) bool { return x == sourceName })
			if len(nextP) == 0 {
				delete(q, "personal_seen_in")
			} else {
				q["personal_seen_in"] = toStrAnySlice(nextP)
			}
			nextSeen := slices.DeleteFunc(append([]string{}, q.Strings("seen_in")...), func(x string) bool { return x == sourceName })
			q["seen_in"] = toStrAnySlice(nextSeen)
		}
		if rawFups, ok := q["followups"].([]any); ok && len(rawFups) > 0 {
			hits := linkedFups[qid]
			for fi, item := range rawFups {
				fm, ok := item.(map[string]any)
				if !ok {
					continue
				}
				rec := library.Record(fm)
				fq := strings.ToLower(strings.TrimSpace(rec.Str("q")))
				if fq == "" {
					continue
				}
				fpseen := rec.Strings("personal_seen_in")
				fhad := slices.Contains(fpseen, sourceName)
				if hits[fq] {
					if !fhad {
						fm["personal_seen_in"] = toStrAnySlice(append(fpseen, sourceName))
					}
					fseen := rec.Strings("seen_in")
					if !slices.Contains(fseen, sourceName) {
						fm["seen_in"] = toStrAnySlice(append(fseen, sourceName))
					}
				} else if fhad {
					nextFP := slices.DeleteFunc(append([]string{}, fpseen...), func(x string) bool { return x == sourceName })
					if len(nextFP) == 0 {
						delete(fm, "personal_seen_in")
					} else {
						fm["personal_seen_in"] = toStrAnySlice(nextFP)
					}
					nextFS := slices.DeleteFunc(append([]string{}, rec.Strings("seen_in")...), func(x string) bool { return x == sourceName })
					if len(nextFS) == 0 {
						delete(fm, "seen_in")
					} else {
						fm["seen_in"] = toStrAnySlice(nextFS)
					}
				}
				rawFups[fi] = fm
			}
			q["followups"] = rawFups
		}
		questions[i] = q
	}
	bank["questions"] = toAnySlice(questions)
}

func extractJSONObjectBytes(raw string) []byte {
	text := strings.TrimSpace(raw)
	if strings.HasPrefix(text, "```") {
		lines := strings.Split(text, "\n")
		if len(lines) > 1 {
			lines = lines[1:]
		}
		if len(lines) > 0 && strings.TrimSpace(lines[len(lines)-1]) == "```" {
			lines = lines[:len(lines)-1]
		}
		text = strings.TrimSpace(strings.Join(lines, "\n"))
	}
	start := strings.IndexByte(text, '{')
	end := strings.LastIndexByte(text, '}')
	if start >= 0 && end >= start {
		return []byte(text[start : end+1])
	}
	return []byte(text)
}

func (s *Server) handleExtractPersonalInterview(w http.ResponseWriter, r *http.Request) {
	var req struct {
		RawText string `json:"rawText"`
		UseAI   bool   `json:"useAi"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	rawText := strings.TrimSpace(req.RawText)
	if rawText == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请先粘贴个人面经原文"})
		return
	}
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	questions := bank.Records("questions")
	if req.UseAI {
		prof, key, err := s.activeAIProfileAndKey()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
		var general []library.Record
		allowed := map[string]bool{}
		for _, q := range questions {
			sec := q.Str("section")
			if strings.EqualFold(q.Str("status"), "deprecated") || sec == "项目" || sec == "实习/正职" {
				continue
			}
			general = append(general, q)
			allowed[q.Str("id")] = true
		}
		var candLines []string
		for i, q := range general {
			if i >= 240 {
				break
			}
			candLines = append(candLines, fmt.Sprintf("[%s] %s | %s", q.Str("id"), q.Str("topic"), q.Str("title")))
		}
		system := strings.TrimSpace(`
你是面试题提取与知识库关联助手。任务：从用户的个人真实面经原文中按「问题点」提取面试官问过的所有问题，并将同一问题点下的连环追问统一拆入 followups 数组（每条含 q 与可选 a），仅从给定知识库已有通用题中尝试关联等价考点的题号。
严格规则：
1. 每条 item 代表一个核心问题点：raw_question 放精炼的一句主问题；该问题点下的连环追问逐条放入 followups 数组（[{"q":"追问1","a":""}]，无追问可省略或返回 []），绝不遗漏原问题也不把长串追问全塞进 raw_question。
2. 只做关联知识库已有题，绝不编造新题号！知识库无等价题，或明显属于候选人个人项目/实习题（待用户下一步标记项目后再匹配）时，linked_question_ids 必须返回 []。
3. 只返回严格 JSON：{"items":[{"raw_question":"核心主问题","followups":[{"q":"追问1","a":""}],"linked_question_ids":["BG-001"],"note":"可选主问题备注"}]}
`)
		runes := []rune(rawText)
		if len(runes) > 12000 {
			runes = runes[:12000]
		}
		payload := "【个人面经原文】\n" + string(runes) + "\n\n【知识库已有通用题候选（仅可从中挑选已有 ID，未命中留空 []）】\n" + strings.Join(candLines, "\n")
		reply, err := ai.Request(r.Context(), prof, key, system, payload, 2)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
		var parsed struct {
			Items []struct {
				RawQuestion       string   `json:"raw_question"`
				Question          string   `json:"question"`
				Followups         []any    `json:"followups"`
				LinkedQuestionIDs []string `json:"linked_question_ids"`
				QuestionID        string   `json:"question_id"`
				Note              string   `json:"note"`
			} `json:"items"`
		}
		if err := json.Unmarshal(extractJSONObjectBytes(reply), &parsed); err != nil || len(parsed.Items) == 0 {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "AI 提取结果格式无法解析，请重试或改用快速本地提取"})
			return
		}
		items := make([]library.Record, 0, len(parsed.Items))
		for idx, it := range parsed.Items {
			rq := strings.TrimSpace(it.RawQuestion)
			if rq == "" {
				rq = strings.TrimSpace(it.Question)
			}
			if rq == "" {
				continue
			}
			fups := parsePersonalFollowups(it.Followups)
			var links []string
			for _, qid := range it.LinkedQuestionIDs {
				if allowed[qid] && !slices.Contains(links, qid) {
					links = append(links, qid)
				}
			}
			if allowed[it.QuestionID] && !slices.Contains(links, it.QuestionID) {
				links = append([]string{it.QuestionID}, links...)
			}
			firstQID := ""
			if len(links) > 0 {
				firstQID = links[0]
			}
			rec := library.Record{
				"id":                  fmt.Sprintf("item-%d", idx+1),
				"raw_question":        rq,
				"question_id":         firstQID,
				"linked_question_ids": toStrAnySlice(links),
				"project_ids":         []any{},
				"experience_ids":      []any{},
			}
			if len(fups) > 0 {
				rec["followups"] = fups
			}
			if note := strings.TrimSpace(it.Note); note != "" {
				rec["note"] = note
			}
			items = append(items, rec)
		}
		writeJSON(w, http.StatusOK, map[string]any{"items": items, "usedAi": true})
		return
	}

	lines := splitPersonalQuestions(rawText)
	items := make([]library.Record, 0, len(lines))
	for idx, text := range lines {
		hit := bestPersonalMatchID(text, nil, nil, questions)
		var links []string
		if hit != "" {
			links = []string{hit}
		}
		items = append(items, library.Record{
			"id":                  fmt.Sprintf("item-%d", idx+1),
			"raw_question":        text,
			"question_id":         hit,
			"linked_question_ids": toStrAnySlice(links),
			"project_ids":         []any{},
			"experience_ids":      []any{},
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items, "usedAi": false})
}

func (s *Server) handleRematchPersonalInterview(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Items []library.Record `json:"items"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	rawQuestions := bank.Records("questions")
	questions := make([]library.Record, 0, len(rawQuestions))
	qByID := map[string]library.Record{}
	for _, q := range rawQuestions {
		if library.IsDeprecated(q) {
			continue
		}
		questions = append(questions, q)
		qByID[q.Str("id")] = q
	}
	out := make([]library.Record, 0, len(req.Items))
	for idx, it := range req.Items {
		rq := strings.TrimSpace(it.Str("raw_question"))
		fups := parsePersonalFollowups(it["followups"])
		pids := dedupNonEmpty(it.Strings("project_ids"))
		eids := dedupNonEmpty(it.Strings("experience_ids"))
		existingLinks := dedupNonEmpty(it.Strings("linked_question_ids"))
		if single := strings.TrimSpace(it.Str("question_id")); single != "" && !slices.Contains(existingLinks, single) {
			existingLinks = append([]string{single}, existingLinks...)
		}
		var kept []string
		for _, qid := range existingLinks {
			q, ok := qByID[qid]
			if !ok {
				continue
			}
			sec := q.Str("section")
			if sec == "项目" && !slices.Contains(pids, q.Str("project_id")) {
				continue
			}
			if sec == "实习/正职" && !slices.Contains(eids, q.Str("experience_id")) {
				continue
			}
			kept = append(kept, qid)
		}
		matchText := strings.TrimSpace(strings.Join(append([]string{rq}, personalFollowupTexts(fups)...), " "))
		if len(kept) == 0 && matchText != "" {
			if hit := bestPersonalMatchID(matchText, pids, eids, questions); hit != "" {
				kept = []string{hit}
			}
		}
		var keptFollowups []any
		for _, lf := range it.Records("linked_followups") {
			lfQID := strings.TrimSpace(lf.Str("question_id"))
			lfQ := strings.TrimSpace(lf.Str("q"))
			if lfQID != "" && lfQ != "" && slices.Contains(kept, lfQID) {
				keptFollowups = append(keptFollowups, map[string]any{"question_id": lfQID, "q": lfQ})
			}
		}
		id := strings.TrimSpace(it.Str("id"))
		if id == "" {
			id = fmt.Sprintf("item-%d", idx+1)
		}
		firstQID := ""
		if len(kept) > 0 {
			firstQID = kept[0]
		}
		rec := library.Record{
			"id":                  id,
			"raw_question":        rq,
			"question_id":         firstQID,
			"linked_question_ids": toStrAnySlice(kept),
			"project_ids":         toStrAnySlice(pids),
			"experience_ids":      toStrAnySlice(eids),
		}
		if len(fups) > 0 {
			rec["followups"] = fups
		}
		if len(keptFollowups) > 0 {
			rec["linked_followups"] = keptFollowups
		}
		if note := strings.TrimSpace(it.Str("note")); note != "" {
			rec["note"] = note
		}
		out = append(out, rec)
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": out})
}

func entityStackText(rec library.Record) string {
	stacks := rec.Strings("stacks")
	if len(stacks) == 0 {
		stacks = rec.Strings("tech_stack")
	}
	return strings.Join(stacks, "、")
}

func truncateRunes(s string, limit int) string {
	r := []rune(strings.TrimSpace(s))
	if len(r) <= limit {
		return string(r)
	}
	return string(r[:limit])
}

func formatQuestionForPersonalPrompt(q library.Record, tokens []string, answerLimit, maxFollowups int) string {
	id := q.Str("id")
	sec := q.Str("section")
	topic := q.Str("topic")
	if topic == "" {
		topic = "未分类"
	}
	lines := []string{fmt.Sprintf("[%s · %s · %s] %s", id, sec, topic, q.Str("title"))}
	if sec == "算法" {
		var notes []string
		for i, sol := range q.Records("solutions") {
			if i >= 2 {
				break
			}
			name := strings.TrimSpace(sol.Str("name"))
			note := truncateRunes(sol.Str("note"), 260)
			if note != "" {
				notes = append(notes, name+"："+note)
			} else if name != "" {
				notes = append(notes, name)
			}
		}
		if len(notes) > 0 {
			lines = append(lines, "已有解法思路："+strings.Join(notes, "；"))
		}
		return strings.Join(lines, "\n")
	}
	if ans := truncateRunes(q.Str("answer"), answerLimit); ans != "" {
		lines = append(lines, ans)
	}
	fus := q.Records("followups")
	if len(fus) > 0 && maxFollowups > 0 {
		type fuHit struct {
			score int
			idx   int
			q     string
			a     string
		}
		var ranked []fuHit
		for i, f := range fus {
			fq := strings.TrimSpace(f.Str("q"))
			fa := strings.TrimSpace(f.Str("a"))
			if fq == "" {
				continue
			}
			lower := strings.ToLower(fq + " " + fa)
			hits := 0
			for _, tk := range tokens {
				if strings.Contains(lower, tk) {
					hits++
				}
			}
			ranked = append(ranked, fuHit{score: hits, idx: i, q: fq, a: truncateRunes(fa, 260)})
		}
		slices.SortFunc(ranked, func(a, b fuHit) int {
			if a.score != b.score {
				return b.score - a.score
			}
			return a.idx - b.idx
		})
		for i := 0; i < len(ranked) && i < maxFollowups; i++ {
			lines = append(lines, fmt.Sprintf("追问：%s → %s", ranked[i].q, ranked[i].a))
		}
	}
	return strings.Join(lines, "\n")
}

func extractDocSnippetForQuestion(content string, tokens []string, maxParagraphs, charLimit int) string {
	if len(tokens) == 0 {
		return truncateRunes(content, charLimit)
	}
	type paraHit struct {
		score int
		text  string
	}
	var hits []paraHit
	for _, p := range strings.Split(strings.ReplaceAll(content, "\r\n", "\n"), "\n\n") {
		trimmed := strings.TrimSpace(p)
		if trimmed == "" {
			continue
		}
		lower := strings.ToLower(trimmed)
		sc := 0
		for _, tk := range tokens {
			if strings.Contains(lower, tk) {
				sc++
			}
		}
		if sc > 0 {
			hits = append(hits, paraHit{score: sc, text: trimmed})
		}
	}
	if len(hits) == 0 {
		return ""
	}
	slices.SortFunc(hits, func(a, b paraHit) int { return b.score - a.score })
	var out []string
	for i := 0; i < len(hits) && i < maxParagraphs; i++ {
		out = append(out, hits[i].text)
	}
	return truncateRunes(strings.Join(out, "\n\n"), charLimit)
}

func (s *Server) handleGeneratePersonalAnswer(w http.ResponseWriter, r *http.Request) {
	var req struct {
		RawQuestion       string   `json:"rawQuestion"`
		Followups         []any    `json:"followups"`
		ExistingDraft     string   `json:"existingDraft"`
		Company           string   `json:"company"`
		Role              string   `json:"role"`
		Round             string   `json:"round"`
		ProjectIDs        []string `json:"projectIds"`
		ExperienceIDs     []string `json:"experienceIds"`
		LinkedQuestionIDs []string `json:"linkedQuestionIds"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	question := strings.TrimSpace(req.RawQuestion)
	if question == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "问题内容不能为空"})
		return
	}
	followups := personalFollowupTexts(parsePersonalFollowups(req.Followups))
	prof, key, err := s.activeAIProfileAndKey()
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}

	bank, _ := s.store.LoadBank()
	resumes, _ := s.store.LoadResumes()
	projDocsReg, _ := s.store.LoadProjectDocs()
	expDocsReg, _ := s.store.LoadExperienceDocs()
	searchQuery := strings.Join(append([]string{question}, followups...), " ")
	tokens := personalTokenize(searchQuery)

	// Index active questions
	activeByID := map[string]library.Record{}
	var activeQs []library.Record
	for _, q := range bank.Records("questions") {
		if q.Str("status") == "deprecated" {
			continue
		}
		if id := q.Str("id"); id != "" {
			activeByID[id] = q
			activeQs = append(activeQs, q)
		}
	}
	linkedIDSet := map[string]bool{}
	var linkedCards []library.Record
	for _, qid := range req.LinkedQuestionIDs {
		if q, ok := activeByID[qid]; ok && !linkedIDSet[qid] {
			linkedIDSet[qid] = true
			linkedCards = append(linkedCards, q)
		}
	}

	// 1. Knowledge context (linked 八股/算法 + top keyword-matched 八股)
	var knowledgeParts []string
	linkedKnowledgeCount := 0
	for _, q := range linkedCards {
		sec := q.Str("section")
		if sec == "项目" || sec == "实习/正职" {
			continue
		}
		if linkedKnowledgeCount < 4 {
			knowledgeParts = append(knowledgeParts, "【已关联题卡】\n"+formatQuestionForPersonalPrompt(q, tokens, 1100, 2))
			linkedKnowledgeCount++
		}
	}
	if extraLimit := 5 - linkedKnowledgeCount; extraLimit > 0 && len(tokens) > 0 {
		if extraLimit > 2 {
			extraLimit = 2
		}
		type qHit struct {
			score int
			q     library.Record
		}
		var cands []qHit
		for _, q := range activeQs {
			if q.Str("section") != "八股" || linkedIDSet[q.Str("id")] {
				continue
			}
			if sc := personalMatchScore(question, q, tokens); sc >= 25 {
				cands = append(cands, qHit{score: sc, q: q})
			}
		}
		slices.SortFunc(cands, func(a, b qHit) int { return b.score - a.score })
		for i := 0; i < len(cands) && i < extraLimit; i++ {
			knowledgeParts = append(knowledgeParts, "【相关八股补充】\n"+formatQuestionForPersonalPrompt(cands[i].q, tokens, 800, 1))
		}
	}

	// 2. Project & experience context (explicitly tagged entities + verified cards + doc snippets)
	projNames := map[string]string{}
	for _, proj := range bank.Records("projects") {
		projNames[proj.Str("id")] = proj.Str("name")
	}
	expNames := map[string]string{}
	for _, exp := range bank.Records("experiences") {
		expNames[exp.Str("id")] = exp.Str("name")
	}
	var explicitProjects, explicitExperiences []string
	for _, pid := range req.ProjectIDs {
		if n := strings.TrimSpace(projNames[pid]); n != "" {
			explicitProjects = append(explicitProjects, n)
		}
	}
	for _, eid := range req.ExperienceIDs {
		if n := strings.TrimSpace(expNames[eid]); n != "" {
			explicitExperiences = append(explicitExperiences, n)
		}
	}

	var projectParts []string
	hasExplicit := len(req.ProjectIDs) > 0 || len(req.ExperienceIDs) > 0
	if hasExplicit {
		scopedCount := 0
		for _, q := range linkedCards {
			sec := q.Str("section")
			if (sec == "项目" && slices.Contains(req.ProjectIDs, q.Str("project_id"))) ||
				(sec == "实习/正职" && slices.Contains(req.ExperienceIDs, q.Str("experience_id"))) {
				if scopedCount < 4 {
					projectParts = append(projectParts, "【已关联项目/经历题卡（已核验实现）】\n"+formatQuestionForPersonalPrompt(q, tokens, 1100, 2))
					scopedCount++
				}
			}
		}
		type qHit struct {
			score int
			q     library.Record
		}
		var scopedExtra []qHit
		for _, q := range activeQs {
			if linkedIDSet[q.Str("id")] {
				continue
			}
			sec := q.Str("section")
			if (sec == "项目" && slices.Contains(req.ProjectIDs, q.Str("project_id"))) ||
				(sec == "实习/正职" && slices.Contains(req.ExperienceIDs, q.Str("experience_id"))) {
				if sc := personalMatchScore(question, q, tokens); sc >= 15 {
					scopedExtra = append(scopedExtra, qHit{score: sc, q: q})
				}
			}
		}
		slices.SortFunc(scopedExtra, func(a, b qHit) int { return b.score - a.score })
		for i := 0; i < len(scopedExtra) && i < 2; i++ {
			projectParts = append(projectParts, "【同项目高相关题卡】\n"+formatQuestionForPersonalPrompt(scopedExtra[i].q, tokens, 800, 1))
		}
		for _, proj := range bank.Records("projects") {
			pid := proj.Str("id")
			if !slices.Contains(req.ProjectIDs, pid) {
				continue
			}
			lines := []string{"项目名称：" + proj.Str("name")}
			if stack := entityStackText(proj); stack != "" {
				lines = append(lines, "技术栈："+stack)
			}
			if summary := strings.TrimSpace(proj.Str("summary")); summary != "" {
				lines = append(lines, "简介："+summary)
			}
			for _, doc := range projDocsReg.Documents {
				if doc.ProjectID != pid {
					continue
				}
				stored := ""
				if doc.StoredFile != nil {
					stored = *doc.StoredFile
				}
				if p, err := s.resolveDocFilePath("project", stored, doc.SourcePath, doc.Mode); err == nil {
					if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
						if snip := extractDocSnippetForQuestion(string(b), tokens, 4, 1500); snip != "" {
							lines = append(lines, fmt.Sprintf("【项目文档：%s】\n%s", doc.Title, snip))
							break
						}
					}
				}
			}
			projectParts = append(projectParts, strings.Join(lines, "\n"))
		}
		for _, exp := range bank.Records("experiences") {
			eid := exp.Str("id")
			if !slices.Contains(req.ExperienceIDs, eid) {
				continue
			}
			lines := []string{"经历名称：" + exp.Str("name")}
			if meta := strings.TrimSpace(strings.Join([]string{exp.Str("company"), exp.Str("role"), exp.Str("period")}, " · ")); meta != "" {
				lines = append(lines, "背景："+meta)
			}
			if stack := entityStackText(exp); stack != "" {
				lines = append(lines, "技术栈："+stack)
			}
			if own := strings.TrimSpace(exp.Str("ownership")); own != "" {
				lines = append(lines, "职责："+own)
			}
			for _, doc := range expDocsReg.Documents {
				if doc.ExperienceID != eid {
					continue
				}
				stored := ""
				if doc.StoredFile != nil {
					stored = *doc.StoredFile
				}
				if p, err := s.resolveDocFilePath("experience", stored, doc.SourcePath, doc.Mode); err == nil {
					if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
						if snip := extractDocSnippetForQuestion(string(b), tokens, 4, 1500); snip != "" {
							lines = append(lines, fmt.Sprintf("【经历文档：%s】\n%s", doc.Title, snip))
							break
						}
					}
				}
			}
			projectParts = append(projectParts, strings.Join(lines, "\n"))
		}
	} else {
		for _, proj := range bank.Records("projects") {
			pid := proj.Str("id")
			lines := []string{"项目：" + proj.Str("name")}
			if stack := entityStackText(proj); stack != "" {
				lines = append(lines, "技术栈："+stack)
			}
			if summary := strings.TrimSpace(proj.Str("summary")); summary != "" {
				lines = append(lines, "简介："+summary)
			}
			for _, doc := range projDocsReg.Documents {
				if doc.ProjectID != pid {
					continue
				}
				stored := ""
				if doc.StoredFile != nil {
					stored = *doc.StoredFile
				}
				if p, err := s.resolveDocFilePath("project", stored, doc.SourcePath, doc.Mode); err == nil {
					if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
						if snip := extractDocSnippetForQuestion(string(b), tokens, 2, 1000); snip != "" {
							lines = append(lines, fmt.Sprintf("【命中文档片段（%s）】\n%s", doc.Title, snip))
							break
						}
					}
				}
			}
			projectParts = append(projectParts, strings.Join(lines, "\n"))
		}
		if len(tokens) > 0 {
			type qHit struct {
				score int
				q     library.Record
			}
			var matched []qHit
			for _, q := range activeQs {
				sec := q.Str("section")
				if (sec != "项目" && sec != "实习/正职") || linkedIDSet[q.Str("id")] {
					continue
				}
				if sc := personalMatchScore(question, q, tokens); sc >= 30 {
					matched = append(matched, qHit{score: sc, q: q})
				}
			}
			slices.SortFunc(matched, func(a, b qHit) int { return b.score - a.score })
			for i := 0; i < len(matched) && i < 2; i++ {
				projectParts = append(projectParts, "【可能相关的已登记项目实战落点（仅确有直接关联时顺带佐证）】\n"+formatQuestionForPersonalPrompt(matched[i].q, tokens, 750, 1))
			}
		}
	}

	// 3. Resume context (compact)
	var resumeCtx string
	for _, res := range resumes.Resumes {
		ext := strings.ToLower(res.FileExtension)
		if ext == "md" || ext == "markdown" || ext == "txt" {
			if p, err := storage.SafeJoin(s.store.ResumesDir(), res.StoredFile); err == nil {
				if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
					resumeCtx = fmt.Sprintf("【个人简历（%s）】\n%s", res.Title, truncateRunes(string(b), 2200))
					break
				}
			}
		}
	}

	system := strings.TrimSpace(`
你是面试复盘教练，帮助候选人为「个人真实面经」中的面试官原问撰写一份上场可直接开口说的第一人称口述版参考回答。
严格规则：
1. 直击原问、逐问落点：紧扣 question 中面试官的每一层问题与追问（概念、为什么、对比选型、架构设计、并发边界与坑点），确保每个子问都有正面回应，绝不答非所问或泛泛背书；
2. 融合八股原理与涉及项目实战：
   - 涉及底层原理、机制对比或易错边界时，充分吸收 knowledge_context 中的八股要点，把因果与权衡讲透；
   - 若 explicit_projects / explicit_experiences 非空，必须结合 project_context 中的真实业务场景、组件/配置/类名、实现链路与量化结果展开实战佐证；若未显式标记项目但 project_context 中确有该考点的真实项目落点，可自然顺带 1–2 句“拿我做的 XX 项目来说……”增强工程说服力；
   - 严禁硬凑未用到的项目，严禁编造上下文中不存在的数字、配置、架构或经历；确缺事实时用 [补充：...] 占位；
3. 第一人称口述直答风 + 视觉重点锚点 + 弹性篇幅：开篇 1–2 句直给核心结论，随后用 2–4 个自然连贯的口语短段推进（核心机制/权衡 → 项目落地与兜底），单点题约 250–450 字，多连环追问或「八股 + 项目深挖」综合题可展开至 450–800 字；严禁「一、二、三」模板大纲与生硬的 - **关键词**： 文档清单体；必须像八股答案一样用 **加粗** 精准标出每段的核心结论、关键机制、区分点与量化指标（每题约 4–9 处短词组方便扫读，忌通篇无加粗或整句大段加粗），类名/命令/配置/复杂度用反引号（忌 $...$ LaTeX，中文引号与括号放 ** 外面防裸星号）；
4. 智能处理 existing_draft：若已有草稿是本人初稿则保留原意润色补强；若已有草稿是复盘诊断笔记（如含“诊断/亮点/失分点/满分点”），请吸收其中纠偏与满分技术点并彻底改写为可直接对面试官开口说的第一人称完整口述回答，去掉第三人称复盘标签；
5. 直接输出干净 Markdown 正文（不要输出 JSON 或外层代码块）。
`)
	payloadObj := map[string]string{"question": question}
	if len(followups) > 0 {
		var fLines []string
		for i, f := range followups {
			fLines = append(fLines, fmt.Sprintf("%d. %s", i+1, f))
		}
		payloadObj["followups"] = strings.Join(fLines, "\n")
	}
	var metaParts []string
	for _, s := range []string{req.Company, req.Role, req.Round} {
		if t := strings.TrimSpace(s); t != "" {
			metaParts = append(metaParts, t)
		}
	}
	if len(metaParts) > 0 {
		payloadObj["interview_context"] = strings.Join(metaParts, " · ")
	}
	if len(explicitProjects) > 0 {
		payloadObj["explicit_projects"] = strings.Join(explicitProjects, "、")
	}
	if len(explicitExperiences) > 0 {
		payloadObj["explicit_experiences"] = strings.Join(explicitExperiences, "、")
	}
	if d := strings.TrimSpace(req.ExistingDraft); d != "" {
		payloadObj["existing_draft"] = d
	}
	if len(knowledgeParts) > 0 {
		payloadObj["knowledge_context"] = truncateRunes(strings.Join(knowledgeParts, "\n\n"), 4800)
	}
	if len(projectParts) > 0 {
		payloadObj["project_context"] = truncateRunes(strings.Join(projectParts, "\n\n"), 4800)
	}
	if resumeCtx != "" {
		payloadObj["resume_context"] = resumeCtx
	}
	payloadBytes, _ := json.Marshal(payloadObj)
	reply, err := ai.Request(r.Context(), prof, key, system, string(payloadBytes), 2)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	ans := strings.TrimSpace(reply)
	if strings.HasPrefix(ans, "```") {
		lines := strings.Split(ans, "\n")
		if len(lines) >= 2 {
			lines = lines[1:]
			if strings.TrimSpace(lines[len(lines)-1]) == "```" {
				lines = lines[:len(lines)-1]
			}
			ans = strings.TrimSpace(strings.Join(lines, "\n"))
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"answer": ans})
}

func (s *Server) handleGenerateQuestionAnswer(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Title         string `json:"title"`
		Section       string `json:"section"`
		Topic         string `json:"topic"`
		ProjectID     string `json:"projectId"`
		ExperienceID  string `json:"experienceId"`
		ExistingDraft string `json:"existingDraft"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	title := strings.TrimSpace(req.Title)
	if title == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请先填写题目标题，再让 AI 生成答案。"})
		return
	}
	section := strings.TrimSpace(req.Section)
	if section == "算法" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "算法题请在详情页「解题笔记」中记录代码解法。"})
		return
	}
	if section == "" {
		section = "八股"
	}
	prof, key, err := s.activeAIProfileAndKey()
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}

	bank, _ := s.store.LoadBank()
	projDocsReg, _ := s.store.LoadProjectDocs()
	expDocsReg, _ := s.store.LoadExperienceDocs()
	tokens := personalTokenize(title + " " + req.Topic)

	var ctxParts []string
	appendDocSnippets := func(kind, entityID string, limit int) {
		if kind == "project" {
			for _, doc := range projDocsReg.Documents {
				if doc.ProjectID != entityID {
					continue
				}
				stored := ""
				if doc.StoredFile != nil {
					stored = *doc.StoredFile
				}
				if p, err := s.resolveDocFilePath("project", stored, doc.SourcePath, doc.Mode); err == nil {
					if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
						if snip := extractDocSnippetForQuestion(string(b), tokens, 2, limit); snip != "" {
							ctxParts = append(ctxParts, fmt.Sprintf("【项目文档：%s】\n%s", doc.Title, snip))
							break
						}
					}
				}
			}
		} else {
			for _, doc := range expDocsReg.Documents {
				if doc.ExperienceID != entityID {
					continue
				}
				stored := ""
				if doc.StoredFile != nil {
					stored = *doc.StoredFile
				}
				if p, err := s.resolveDocFilePath("experience", stored, doc.SourcePath, doc.Mode); err == nil {
					if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
						if snip := extractDocSnippetForQuestion(string(b), tokens, 2, limit); snip != "" {
							ctxParts = append(ctxParts, fmt.Sprintf("【经历文档：%s】\n%s", doc.Title, snip))
							break
						}
					}
				}
			}
		}
	}
	if section == "项目" && req.ProjectID != "" {
		for _, p := range bank.Records("projects") {
			if p.Str("id") == req.ProjectID {
				ctxParts = append(ctxParts, "项目："+p.Str("name")+"；技术栈："+entityStackText(p))
				break
			}
		}
		appendDocSnippets("project", req.ProjectID, 2400)
	} else if section == "实习/正职" && req.ExperienceID != "" {
		for _, e := range bank.Records("experiences") {
			if e.Str("id") == req.ExperienceID {
				ctxParts = append(ctxParts, "经历："+e.Str("name")+"；技术栈："+entityStackText(e))
				break
			}
		}
		appendDocSnippets("experience", req.ExperienceID, 2400)
	} else {
		for _, p := range bank.Records("projects") {
			appendDocSnippets("project", p.Str("id"), 900)
		}
	}

	system := strings.TrimSpace(`
你是 Way2Offer 资深技术面试题库作者。请严格按 JSON 格式返回以下字段（不要输出多余解释）：
{
  "memorization_answer": "约 220–320 字第一人称自然口述速答（约 1 分钟说完，直给结论+核心机制+关键边界，忌大纲体，用 **加粗** 标出核心词）",
  "answer": "通俗讲透的 Markdown 详细解析（单点小题 250–450 字、综合题 600–900 字，含关键原理/对比/权衡，末尾加 1 句「**避坑**」或「**注意**」；若 project_context 有真实落点可自然联动，严禁编造）",
  "aliases": ["常见问法别名1", "常见问法别名2"],
  "followup1": "高频追问1",
  "followupAnswer1": "追问1的清晰口述回答",
  "followup2": "高频追问2",
  "followupAnswer2": "追问2的清晰口述回答"
}
注意：中文引号与括号放在 ** 外面，反引号不套 **，避免 CommonMark 裸星号。`)
	payloadObj := map[string]string{
		"title":   title,
		"section": section,
		"topic":   strings.TrimSpace(req.Topic),
	}
	if d := strings.TrimSpace(req.ExistingDraft); d != "" {
		payloadObj["existing_draft"] = d
	}
	if len(ctxParts) > 0 {
		payloadObj["project_context"] = truncateRunes(strings.Join(ctxParts, "\n\n"), 4200)
	}
	payloadBytes, _ := json.Marshal(payloadObj)
	reply, err := ai.Request(r.Context(), prof, key, system, string(payloadBytes), 2)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	raw := strings.TrimSpace(reply)
	if strings.HasPrefix(raw, "```") {
		lines := strings.Split(raw, "\n")
		if len(lines) >= 2 {
			lines = lines[1:]
			if strings.TrimSpace(lines[len(lines)-1]) == "```" {
				lines = lines[:len(lines)-1]
			}
			raw = strings.TrimSpace(strings.Join(lines, "\n"))
		}
	}
	var out struct {
		Answer             string   `json:"answer"`
		MemorizationAnswer string   `json:"memorization_answer"`
		Aliases            []string `json:"aliases"`
		Followup1          string   `json:"followup1"`
		FollowupAnswer1    string   `json:"followupAnswer1"`
		Followup2          string   `json:"followup2"`
		FollowupAnswer2    string   `json:"followupAnswer2"`
	}
	if start, end := strings.Index(raw, "{"), strings.LastIndex(raw, "}"); start >= 0 && end > start {
		_ = json.Unmarshal([]byte(raw[start:end+1]), &out)
	}
	if strings.TrimSpace(out.Answer) == "" {
		out.Answer = raw
	}
	writeJSON(w, http.StatusOK, out)
}
