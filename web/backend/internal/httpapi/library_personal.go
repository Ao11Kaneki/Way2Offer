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

func normalizePersonalInterviewItems(bank library.Record, rawItems []library.Record) ([]library.Record, []string, []string) {
	qByID := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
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
		firstQID := ""
		if len(links) > 0 {
			firstQID = links[0]
		}
		rec := library.Record{
			"id":           id,
			"raw_question": rq,
			"question_id":  firstQID,
		}
		if len(links) > 0 {
			rec["linked_question_ids"] = toStrAnySlice(links)
		}
		if len(pids) > 0 {
			rec["project_ids"] = toStrAnySlice(pids)
			allProj = append(allProj, pids...)
		}
		if len(eids) > 0 {
			rec["experience_ids"] = toStrAnySlice(eids)
			allExp = append(allExp, eids...)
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
		}
	}
	questions := bank.Records("questions")
	for i, q := range questions {
		if q.Str("section") == "算法" {
			continue
		}
		pseen := q.Strings("personal_seen_in")
		hadPersonal := slices.Contains(pseen, sourceName)
		if linkedIDs[q.Str("id")] {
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
你是面试题提取与知识库关联助手。任务：从用户的个人真实面经原文中逐条提取面试官问过的所有问题，并仅从给定知识库已有通用题中尝试关联等价考点的题号。
严格规则：
1. 保留原文中出现的所有面试问题（含追问可合并或记在 note），绝不遗漏。
2. 只做关联知识库已有题，绝不编造新题号！知识库无等价题，或明显属于候选人个人项目/实习题（待用户下一步标记项目后再匹配）时，linked_question_ids 必须返回 []。
3. 只返回严格 JSON：{"items":[{"raw_question":"面试官原问","linked_question_ids":["BG-001"],"note":"可选追问或备注"}]}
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
	questions := bank.Records("questions")
	qByID := map[string]library.Record{}
	for _, q := range questions {
		qByID[q.Str("id")] = q
	}
	out := make([]library.Record, 0, len(req.Items))
	for idx, it := range req.Items {
		rq := strings.TrimSpace(it.Str("raw_question"))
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
		if len(kept) == 0 && rq != "" {
			if hit := bestPersonalMatchID(rq, pids, eids, questions); hit != "" {
				kept = []string{hit}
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
		if note := strings.TrimSpace(it.Str("note")); note != "" {
			rec["note"] = note
		}
		out = append(out, rec)
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": out})
}

func (s *Server) handleGeneratePersonalAnswer(w http.ResponseWriter, r *http.Request) {
	var req struct {
		RawQuestion   string   `json:"rawQuestion"`
		ExistingDraft string   `json:"existingDraft"`
		Company       string   `json:"company"`
		Role          string   `json:"role"`
		Round         string   `json:"round"`
		ProjectIDs    []string `json:"projectIds"`
		ExperienceIDs []string `json:"experienceIds"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	question := strings.TrimSpace(req.RawQuestion)
	if question == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "问题内容不能为空"})
		return
	}
	prof, key, err := s.activeAIProfileAndKey()
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}

	bank, _ := s.store.LoadBank()
	resumes, _ := s.store.LoadResumes()
	var sections []string
	for _, res := range resumes.Resumes {
		ext := strings.ToLower(res.FileExtension)
		if ext == "md" || ext == "markdown" || ext == "txt" {
			if p, err := storage.SafeJoin(s.store.ResumesDir(), res.StoredFile); err == nil {
				if b, err := os.ReadFile(p); err == nil && len(b) > 0 {
					runes := []rune(string(b))
					if len(runes) > 4500 {
						runes = runes[:4500]
					}
					sections = append(sections, fmt.Sprintf("【个人简历（%s）】\n%s", res.Title, string(runes)))
					break
				}
			}
		}
	}
	for _, proj := range bank.Records("projects") {
		pid := proj.Str("id")
		if len(req.ProjectIDs) > 0 && !slices.Contains(req.ProjectIDs, pid) {
			continue
		}
		var lines []string
		lines = append(lines, "项目："+proj.Str("name"))
		if stack := strings.Join(proj.Strings("tech_stack"), "、"); stack != "" {
			lines = append(lines, "技术栈："+stack)
		}
		if summary := strings.TrimSpace(proj.Str("summary")); summary != "" {
			lines = append(lines, "简介："+summary)
		}
		sections = append(sections, strings.Join(lines, "\n"))
	}
	for _, exp := range bank.Records("experiences") {
		eid := exp.Str("id")
		if len(req.ExperienceIDs) > 0 && !slices.Contains(req.ExperienceIDs, eid) {
			continue
		}
		var lines []string
		lines = append(lines, "经历："+exp.Str("name"))
		if meta := strings.TrimSpace(strings.Join([]string{exp.Str("company"), exp.Str("role"), exp.Str("period")}, " ")); meta != "" {
			lines = append(lines, "背景："+meta)
		}
		if stack := strings.Join(exp.Strings("tech_stack"), "、"); stack != "" {
			lines = append(lines, "技术栈："+stack)
		}
		if own := strings.TrimSpace(exp.Str("ownership")); own != "" {
			lines = append(lines, "职责："+own)
		}
		sections = append(sections, strings.Join(lines, "\n"))
	}

	system := strings.TrimSpace(`
你是面试复盘教练，帮助候选人为「个人真实面经」中尚未入库的问题（如自我介绍、项目动机、行为面或未收录的技术/业务题）撰写一份可直接对面试官开口回答的第一人称口述版参考回答。
严格规则：
1. 严格采用「面试现场第一人称口述直答风」：紧扣面试官原问直接开口作答，先 1-2 句亮明核心观点，再用 2-3 个自然连贯的口语短段讲清经过、原因与权衡（一般 200-450 字），上场就能顺畅说出来；严禁写成「一、二、三」模板大纲或生硬的 - **关键词**： 文档清单体；
2. 涉及个人经历、项目动机、技术栈或指标时，必须严格忠于提供的 background_context，绝不编造不存在的经历或指标；缺事实处用 [补充：...] 标出；
3. 若提供了 existing_draft，优先在其基础上润色成更自然的口述表达，保留用户原意；
4. 直接输出干净 Markdown 正文（不要输出 JSON 或外层代码块）。
`)
	payloadObj := map[string]string{"question": question}
	var metaParts []string
	for _, s := range []string{req.Company, req.Role, req.Round} {
		if t := strings.TrimSpace(s); t != "" {
			metaParts = append(metaParts, t)
		}
	}
	if len(metaParts) > 0 {
		payloadObj["interview_context"] = strings.Join(metaParts, " · ")
	}
	if d := strings.TrimSpace(req.ExistingDraft); d != "" {
		payloadObj["existing_draft"] = d
	}
	if len(sections) > 0 {
		ctx := []rune(strings.Join(sections, "\n\n"))
		if len(ctx) > 9000 {
			ctx = ctx[:9000]
		}
		payloadObj["background_context"] = string(ctx)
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
