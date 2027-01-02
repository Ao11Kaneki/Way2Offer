package obsidian

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/backup"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

type questionRenderOptions struct {
	includeProjectLinks    bool
	includeExperienceLinks bool
	projNames              map[string]string
	expNames               map[string]string
	excludedNames          map[string]bool
}

func renderQuestionPracticeBody(q library.Record, opts questionRenderOptions) (oral, detail, practiceBlock string) {
	mem := strings.TrimSpace(q.Str("memorization_answer"))
	ans := strings.TrimSpace(q.Str("answer"))
	var hooks []string
	var blocks []string
	hasStructured := false
	if rawPLs, ok := q["practice_links"].([]any); ok && len(rawPLs) > 0 {
		hasStructured = true
		for _, entry := range rawPLs {
			pl, ok := entry.(map[string]any)
			if !ok {
				continue
			}
			rec := library.Record(pl)
			kind := strings.TrimSpace(rec.Str("kind"))
			if kind == "" {
				kind = "project"
			}
			if kind == "project" && !opts.includeProjectLinks {
				continue
			}
			if kind == "experience" && !opts.includeExperienceLinks {
				continue
			}
			content := strings.TrimSpace(rec.Str("content"))
			if content == "" {
				continue
			}
			eid := strings.TrimSpace(rec.Str("entity_id"))
			name := strings.TrimSpace(rec.Str("entity_name"))
			if name == "" && eid != "" {
				if kind == "experience" {
					name = opts.expNames[eid]
				} else {
					name = opts.projNames[eid]
				}
			}
			if name == "" {
				name = eid
			}
			label := "项目实战联动"
			if kind == "experience" {
				label = "实习/正职实战联动"
			}
			if name != "" {
				label += "（" + name + "）"
			}
			qids := rec.Strings("question_ids")
			suffix := ""
			if len(qids) > 0 {
				var missing []string
				for _, qid := range qids {
					if qid != "" && !strings.Contains(content, qid) {
						missing = append(missing, "`"+qid+"`")
					}
				}
				if len(missing) > 0 {
					suffix = "（关联题号：" + strings.Join(missing, "、") + "）"
				}
			}
			blocks = append(blocks, fmt.Sprintf("**%s**：%s%s", label, content, suffix))
			if hook := strings.TrimSpace(rec.Str("oral_hook")); hook != "" {
				hooks = append(hooks, hook)
			}
		}
	}
	if !hasStructured && (q.Str("section") == "八股" || q.Str("section") == "业务") {
		if !opts.includeProjectLinks || !opts.includeExperienceLinks {
			ans = backup.StripLegacyLinkageParagraphs(ans, !opts.includeProjectLinks, !opts.includeExperienceLinks, nil)
			if mem != "" && len(opts.excludedNames) > 0 {
				mem = backup.StripLegacyOralTrailingMention(mem, opts.excludedNames)
			}
		}
	}
	if mem != "" && len(hooks) > 0 {
		mem = mem + "\n\n" + strings.Join(hooks, "\n\n")
	}
	return mem, ans, strings.Join(blocks, "\n\n")
}

type questionGroup struct {
	id      string
	section string
	title   string
	folder  string
	items   []library.Record
}

type subcategoryGroup struct {
	name  string
	items []library.Record
}

func groupFolderTitle(sec, title string) string {
	switch sec {
	case "实习/正职":
		return "实习正职题库-" + title
	case "项目":
		return "项目题库-" + title
	case "八股":
		return "八股题库-" + title
	default:
		return sec + "题库"
	}
}

func groupQuestions(questions, projects, experiences []library.Record, catalog map[string][]string, groupOrder []string) []questionGroup {
	rankMap := make(map[string]int, len(groupOrder))
	for i, id := range groupOrder {
		if _, exists := rankMap[id]; !exists {
			rankMap[id] = i
		}
	}
	buckets := map[string]*questionGroup{}
	for _, q := range questions {
		bg := library.GroupOf(q, projects, experiences, catalog)
		entry, exists := buckets[bg.ID]
		if !exists {
			entry = &questionGroup{
				id:      bg.ID,
				section: bg.Section,
				title:   bg.Title,
				folder:  groupFolderTitle(bg.Section, bg.Title),
			}
			buckets[bg.ID] = entry
		}
		entry.items = append(entry.items, q)
	}
	secRank := func(sec string) int {
		for i, s := range library.Sections {
			if s == sec {
				return i
			}
		}
		return 5
	}
	out := make([]questionGroup, 0, len(buckets))
	for _, g := range buckets {
		g.items = library.RankQuestions(g.items)
		out = append(out, *g)
	}
	sort.Slice(out, func(i, j int) bool {
		if si, sj := secRank(out[i].section), secRank(out[j].section); si != sj {
			return si < sj
		}
		ri, okI := rankMap[out[i].id]
		rj, okJ := rankMap[out[j].id]
		if !okI {
			ri = 1 << 30
		}
		if !okJ {
			rj = 1 << 30
		}
		if ri != rj {
			return ri < rj
		}
		if out[i].title != out[j].title {
			return out[i].title < out[j].title
		}
		return out[i].id < out[j].id
	})
	return out
}

func groupSubcategories(items []library.Record, family string, catalog map[string][]string) []subcategoryGroup {
	buckets := map[string][]library.Record{}
	canonical := map[string]string{}
	for _, q := range items {
		sub := library.TopicSubcategory(q.Str("topic"), catalog)
		key := strings.ToLower(strings.TrimSpace(sub))
		if _, ok := canonical[key]; !ok {
			canonical[key] = sub
		}
		buckets[key] = append(buckets[key], q)
	}
	var out []subcategoryGroup
	seen := map[string]bool{}
	for _, configured := range catalog[family] {
		key := strings.ToLower(strings.TrimSpace(configured))
		if seen[key] || len(buckets[key]) == 0 {
			continue
		}
		seen[key] = true
		out = append(out, subcategoryGroup{name: configured, items: buckets[key]})
	}
	var extras []string
	for key := range buckets {
		if !seen[key] {
			extras = append(extras, key)
		}
	}
	sort.Strings(extras)
	for _, key := range extras {
		out = append(out, subcategoryGroup{name: canonical[key], items: buckets[key]})
	}
	return out
}

func renderQuestionMarkdown(q library.Record, groupName string, opts questionRenderOptions) string {
	var sb strings.Builder
	disp := q.StrFallback("display_id", q.Str("id"))
	sb.WriteString("---\n")
	sb.WriteString("way2offer: true\n")
	sb.WriteString("type: bank-question\n")
	sb.WriteString("id: " + yamlQuote(q.Str("id")) + "\n")
	sb.WriteString("display_id: " + yamlQuote(disp) + "\n")
	sb.WriteString("section: " + yamlQuote(q.Str("section")) + "\n")
	sb.WriteString("group: " + yamlQuote(groupName) + "\n")
	if topic := q.Str("topic"); topic != "" {
		sb.WriteString("topic: " + yamlQuote(topic) + "\n")
	}
	sb.WriteString("---\n\n")
	sb.WriteString(fmt.Sprintf("# %s · %s\n\n", disp, q.Str("title")))
	mem, ans, practiceBlock := renderQuestionPracticeBody(q, opts)
	if mem != "" && ans != "" {
		sb.WriteString("**口述速答**\n\n" + mem + "\n\n**详细解析**\n\n" + ans + "\n\n")
	} else if mem != "" {
		sb.WriteString(mem + "\n\n")
	} else if ans != "" {
		sb.WriteString(ans + "\n\n")
	}
	if practiceBlock != "" {
		sb.WriteString(practiceBlock + "\n\n")
	}
	if rawFups, ok := q["followups"].([]any); ok && len(rawFups) > 0 {
		type parsedFu struct {
			q        string
			a        string
			seen     int
			personal int
			origIdx  int
		}
		var parsed []parsedFu
		for i, item := range rawFups {
			switch v := item.(type) {
			case map[string]any:
				fq := strings.TrimSpace(fmt.Sprint(v["q"]))
				fa := strings.TrimSpace(fmt.Sprint(v["a"]))
				if fq == "" || fq == "<nil>" {
					continue
				}
				if fa == "" || fa == "<nil>" {
					fa = "待补充"
				}
				rec := library.Record(v)
				seenSet := map[string]bool{}
				for _, s := range rec.Strings("seen_in") {
					seenSet[s] = true
				}
				pSet := map[string]bool{}
				for _, s := range rec.Strings("personal_seen_in") {
					pSet[s] = true
				}
				parsed = append(parsed, parsedFu{q: fq, a: fa, seen: len(seenSet), personal: len(pSet), origIdx: i})
			case string:
				if s := strings.TrimSpace(v); s != "" {
					parsed = append(parsed, parsedFu{q: s, a: "待补充", origIdx: i})
				}
			}
		}
		sort.SliceStable(parsed, func(i, j int) bool {
			if parsed[i].personal != parsed[j].personal {
				return parsed[i].personal > parsed[j].personal
			}
			if parsed[i].seen != parsed[j].seen {
				return parsed[i].seen > parsed[j].seen
			}
			return parsed[i].origIdx < parsed[j].origIdx
		})
		for idx, fu := range parsed {
			freq := ""
			if fu.personal > 0 && fu.seen > 0 {
				freq = fmt.Sprintf("（面经 %d 次，含个人 %d 次）", fu.seen, fu.personal)
			} else if fu.personal > 0 {
				freq = fmt.Sprintf("（个人面经 %d 次）", fu.personal)
			} else if fu.seen > 0 {
				freq = fmt.Sprintf("（面经 %d 次）", fu.seen)
			}
			sb.WriteString(fmt.Sprintf("**追问 %d · %s**%s\n\n%s\n\n", idx+1, fu.q, freq, fu.a))
		}
	} else if fups := q.Strings("follow_ups"); len(fups) > 0 {
		sb.WriteString("## 常见追问\n\n")
		for i, f := range fups {
			sb.WriteString(fmt.Sprintf("%d. %s\n", i+1, f))
		}
		sb.WriteString("\n")
	}
	if code := strings.TrimSpace(q.Str("solution_code")); code != "" {
		sb.WriteString("## 参考代码\n\n```cpp\n" + code + "\n```\n\n")
	}
	return sb.String()
}

type docMeta struct {
	id         string
	entityID   string
	title      string
	storedFile string
	sourcePath *string
	mode       string
}

func exportPanoramicDocs(
	store *storage.Store,
	kind string,
	outDir string,
	docsAny any,
	entityNames map[string]string,
	wikilinkMap map[string]string,
	out map[string][]byte,
) {
	var metas []docMeta
	switch docs := docsAny.(type) {
	case []library.ProjectDoc:
		for _, d := range docs {
			sf := ""
			if d.StoredFile != nil {
				sf = *d.StoredFile
			}
			metas = append(metas, docMeta{id: d.ID, entityID: d.ProjectID, title: d.Title, storedFile: sf, sourcePath: d.SourcePath, mode: d.Mode})
		}
	case []library.ExperienceDoc:
		for _, d := range docs {
			sf := ""
			if d.StoredFile != nil {
				sf = *d.StoredFile
			}
			metas = append(metas, docMeta{id: d.ID, entityID: d.ExperienceID, title: d.Title, storedFile: sf, sourcePath: d.SourcePath, mode: d.Mode})
		}
	}
	if len(metas) == 0 {
		return
	}
	baseDir := store.DocStorageDir(kind)
	var idx strings.Builder
	idx.WriteString("---\nway2offer: true\ntype: doc-index\n---\n\n")
	idx.WriteString(fmt.Sprintf("# %s\n\n共 %d 篇全景文档。\n\n", strings.TrimPrefix(strings.TrimPrefix(outDir, "02_"), "09_"), len(metas)))

	for _, m := range metas {
		if m.storedFile == "" && m.sourcePath == nil {
			continue
		}
		srcPath, err := storage.SafeJoin(baseDir, strings.TrimPrefix(m.storedFile, filepath.Base(baseDir)+"/"))
		if m.mode == "linked" && m.sourcePath != nil {
			srcPath = *m.sourcePath
			err = nil
		}
		if err != nil {
			continue
		}
		raw, err := os.ReadFile(srcPath)
		if err != nil {
			continue
		}
		entName := entityNames[m.entityID]
		if entName == "" {
			entName = m.entityID
		}
		converted := convertWikilinks(string(raw), wikilinkMap)
		merged := mergeDocFrontmatter(converted, kind, m.id, m.entityID, entName)
		stem := sanitizeSegment(m.title)
		relMD := fmt.Sprintf("%s/%s/%s.md", outDir, sanitizeSegment(entName), stem)
		out[relMD] = []byte(merged)
		idx.WriteString(fmt.Sprintf("- [[%s/%s/%s|%s · %s]]\n", outDir, sanitizeSegment(entName), stem, entName, m.title))

		// Copy companion assets under _assets/<docId>/
		assetsDir := filepath.Join(baseDir, "_assets", m.id)
		_ = filepath.WalkDir(assetsDir, func(p string, d fs.DirEntry, walkErr error) error {
			if walkErr != nil || d.IsDir() || d.Type()&os.ModeSymlink != 0 {
				return nil
			}
			sub, err := filepath.Rel(assetsDir, p)
			if err != nil {
				return nil
			}
			if b, err := os.ReadFile(p); err == nil {
				out[fmt.Sprintf("%s/_assets/%s/%s", outDir, m.id, filepath.ToSlash(sub))] = b
			}
			return nil
		})
	}
	out[outDir+"/_目录.md"] = []byte(idx.String())
}

// convertWikilinks converts question ID tokens (e.g. P01-01) outside fenced code blocks into Obsidian [[path|ID]] links.
func convertWikilinks(md string, wikilinkMap map[string]string) string {
	if len(wikilinkMap) == 0 || md == "" {
		return md
	}
	lines := strings.Split(md, "\n")
	inFence := false
	for i, line := range lines {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "```") || strings.HasPrefix(trimmed, "~~~") {
			inFence = !inFence
			continue
		}
		if inFence || strings.Contains(line, "[[") {
			continue
		}
		lines[i] = qTokenPattern.ReplaceAllStringFunc(line, func(tok string) string {
			if target, ok := wikilinkMap[tok]; ok {
				return fmt.Sprintf("[[%s|%s]]", target, tok)
			}
			return tok
		})
	}
	return strings.Join(lines, "\n")
}

func mergeDocFrontmatter(md, kind, docID, entityID, entityName string) string {
	header := fmt.Sprintf("---\nway2offer: true\ntype: %s-doc\ndoc_id: %s\nentity_id: %s\nentity: %s\n---\n\n",
		kind, yamlQuote(docID), yamlQuote(entityID), yamlQuote(entityName))
	if strings.HasPrefix(strings.TrimSpace(md), "---\n") {
		if strings.Contains(md, generatedOwnershipMarker) {
			return md
		}
		return strings.Replace(md, "---\n", "---\nway2offer: true\n", 1)
	}
	return header + md
}

func sittingStamp(iso, fallbackID string) string {
	parts := strings.SplitN(strings.TrimSpace(iso), "T", 2)
	if len(parts) == 2 && len(parts[0]) >= 10 && len(parts[1]) >= 5 {
		t := strings.ReplaceAll(parts[1][:5], ":", ".")
		return parts[0][:10] + " " + t
	}
	if len(iso) >= 10 {
		return iso[:10]
	}
	return fallbackID
}

func exportMemorizations(mems []library.Record, opts questionRenderOptions, out map[string][]byte) {
	if len(mems) == 0 {
		return
	}
	for _, m := range mems {
		day := m.StrFallback("day", "undated")
		id := m.Str("memorization_id")
		role := m.StrFallback("role", "面试")
		title := strings.TrimSpace(m.Str("jd_title"))
		if title == "" {
			title = strings.TrimSpace(m.Str("title"))
		}
		if title == "" {
			title = role + " 背诵清单"
		}
		qs := m.Records("questions")
		var sb strings.Builder
		sb.WriteString(fmt.Sprintf("---\nway2offer: true\ntype: memorization-list\ndate: %s\nsitting_id: %s\n---\n\n", day, id))
		sb.WriteString(fmt.Sprintf("# %s · %s（%d 题）\n\n", day, title, len(qs)))
		if sm := strings.TrimSpace(m.Str("jd_summary")); sm != "" {
			sb.WriteString("- 组卷聚焦：" + sm + "\n")
		}
		if reqs := m.Strings("jd_requirements"); len(reqs) > 0 {
			sb.WriteString("- 考察维度：" + strings.Join(reqs, "、") + "\n")
		}
		if gaps := m.Strings("jd_gaps"); len(gaps) > 0 {
			sb.WriteString("- 建议补充：" + strings.Join(gaps, "、") + "\n")
		}
		if strings.TrimSpace(m.Str("jd_summary")) != "" || len(m.Strings("jd_requirements")) > 0 {
			sb.WriteString("\n")
		}
		for i, q := range qs {
			mem, ans, practiceBlock := renderQuestionPracticeBody(q, opts)
			body := ans
			if mem != "" && ans != "" {
				body = "**口述速答**\n\n" + mem + "\n\n**详细解析**\n\n" + ans
			} else if mem != "" {
				body = mem
			}
			if practiceBlock != "" {
				body = body + "\n\n" + practiceBlock
			}
			sb.WriteString(fmt.Sprintf("## %02d. %s %s\n\n%s\n\n",
				i+1, q.StrFallback("display_id", q.Str("id")), q.Str("title"), body))
			for fIdx, f := range q.Records("followups") {
				fq := strings.TrimSpace(f.Str("q"))
				if fq == "" {
					continue
				}
				fa := strings.TrimSpace(f.Str("a"))
				if fa == "" {
					fa = "待补充"
				}
				sb.WriteString(fmt.Sprintf("**追问 %d · %s**\n\n%s\n\n", fIdx+1, fq, fa))
			}
		}
		tail := id
		if len(tail) > 6 {
			tail = tail[len(tail)-6:]
		}
		name := sanitizeSegment(fmt.Sprintf("%s-%s 背诵", day, tail))
		out[ListsDir+"/"+name+".md"] = []byte(sb.String())
	}
}

func exportBankSessions(sessions []library.Record, questions []library.Record, out map[string][]byte) {
	if len(sessions) == 0 {
		return
	}
	qByID := map[string]library.Record{}
	for _, q := range questions {
		qByID[q.Str("id")] = q
	}
	for _, s := range sessions {
		if strings.EqualFold(s.Str("status"), "active") {
			continue
		}
		id := s.Str("session_id")
		iso := s.StrFallback("finished_at", s.Str("created_at"))
		day := "undated"
		if len(iso) >= 10 {
			day = iso[:10]
		}
		role := s.StrFallback("role", "模拟面试")
		events := s.Records("events")
		var sb strings.Builder
		sb.WriteString(fmt.Sprintf("---\nway2offer: true\ntype: bank-interview-review\ndate: %s\nsitting_id: %s\n---\n\n", day, id))
		sb.WriteString(fmt.Sprintf("# %s · %s 知识库模拟面试复盘（%d 题）\n\n", day, role, len(events)))
		if sm := strings.TrimSpace(s.Str("summary")); sm != "" {
			sb.WriteString("## 综合总评\n\n" + sm + "\n\n")
		}
		sb.WriteString("## 逐题复盘\n\n")
		for i, ev := range events {
			title := ev.StrFallback("title", ev.Str("question_id"))
			scoreText := ""
			if sc, ok := ev.Int("score"); ok {
				scoreText = fmt.Sprintf("（%d 分）", sc)
			}
			sb.WriteString(fmt.Sprintf("### %02d. %s%s\n\n", i+1, title, scoreText))
			if ans := strings.TrimSpace(ev.Str("answer_text")); ans != "" {
				sb.WriteString("- 回答原话：" + ans + "\n")
			}
			if fb := strings.TrimSpace(ev.Str("feedback")); fb != "" {
				sb.WriteString("- 点评：" + fb + "\n")
			}
			if missed := ev.Strings("missed"); len(missed) > 0 {
				sb.WriteString("- 遗漏点：" + strings.Join(missed, "；") + "\n")
			}
			if imp := strings.TrimSpace(ev.Str("improved")); imp != "" {
				sb.WriteString("- 改进说法：" + imp + "\n")
			}
			ref := strings.TrimSpace(ev.Str("reference_answer"))
			if ref == "" {
				if snap, ok := ev["reference_snapshot"].(map[string]any); ok {
					ref = strings.TrimSpace(library.Record(snap).Str("answer"))
				}
			}
			if ref == "" {
				if q, ok := qByID[ev.Str("question_id")]; ok {
					ref = strings.TrimSpace(q.Str("answer"))
				}
			}
			if ref != "" {
				sb.WriteString("\n**参考答案**\n\n" + ref + "\n")
			}
			sb.WriteString("\n")
		}
		tail := id
		if len(tail) > 6 {
			tail = tail[len(tail)-6:]
		}
		name := sanitizeSegment(fmt.Sprintf("%s-%s 面试", sittingStamp(iso, day), tail))
		out[ListsDir+"/"+name+".md"] = []byte(sb.String())
	}
}

func exportFreeSessions(sessions []interview.FreeSession, out map[string][]byte) {
	if len(sessions) == 0 {
		return
	}
	for _, fs := range sessions {
		if fs.Active {
			continue
		}
		iso := fs.FinishedAt
		if strings.TrimSpace(iso) == "" {
			iso = fs.CreatedAt
		}
		day := "undated"
		if len(iso) >= 10 {
			day = iso[:10]
		}
		isExternal := fs.Source == "externalReceipt"
		heading := "自由 AI 模拟面试复盘"
		kindLabel := "AI面试"
		sourceBadge := "自由 AI"
		if isExternal {
			heading = "外部 AI 模拟面试复盘"
			kindLabel = "外部AI面试"
			sourceBadge = "外部 AI"
		}
		displayTitle := fs.Role
		if c := strings.TrimSpace(fs.CompanyName); c != "" {
			displayTitle = c + " · " + fs.Role
		}
		qCount := fs.QuestionCount
		if fs.ResultSummary != nil && len(fs.ResultSummary.Questions) > 0 {
			qCount = len(fs.ResultSummary.Questions)
		}
		var sb strings.Builder
		sb.WriteString(fmt.Sprintf("---\nway2offer: true\ntype: free-interview-review\ndate: %s\nsitting_id: %s\n---\n\n", day, fs.ID))
		sb.WriteString(fmt.Sprintf("# %s：%s\n\n", heading, displayTitle))
		provider := fs.ProviderName
		if fs.ModelName != "" && fs.ModelName != fs.ProviderName {
			provider += " / " + fs.ModelName
		}
		sb.WriteString(fmt.Sprintf("- 来源：%s（%s）\n", sourceBadge, provider))
		createdDisp := fs.CreatedAt
		if len(createdDisp) > 16 {
			createdDisp = createdDisp[:16]
		}
		sb.WriteString(fmt.Sprintf("- 时间：%s\n", strings.ReplaceAll(createdDisp, "T", " ")))
		if fs.TopicsSummary != "" {
			sb.WriteString(fmt.Sprintf("- 风格与题量：%s · %d 题（%s）\n", fs.RoundTitle, qCount, fs.TopicsSummary))
		} else {
			sb.WriteString(fmt.Sprintf("- 风格与题量：%s · %d 题\n", fs.RoundTitle, qCount))
		}
		if fs.ResumeTitle != "" {
			sb.WriteString("- 简历：" + fs.ResumeTitle + "\n")
		}
		if fs.ResultSummary != nil {
			var evalParts []string
			if fs.ResultSummary.OverallScore != nil {
				evalParts = append(evalParts, fmt.Sprintf("%d 分", *fs.ResultSummary.OverallScore))
			}
			if fs.ResultSummary.JDMatchScore != nil {
				evalParts = append(evalParts, fmt.Sprintf("JD 匹配 %d%%", *fs.ResultSummary.JDMatchScore))
			}
			if rec := strings.TrimSpace(fs.ResultSummary.HireRecommendation); rec != "" {
				evalParts = append(evalParts, rec)
			}
			if len(evalParts) > 0 {
				sb.WriteString("- 评估结果：" + strings.Join(evalParts, " · ") + "\n")
			}
			if sm := strings.TrimSpace(fs.ResultSummary.Summary); sm != "" {
				sb.WriteString("\n## 综合总评\n\n" + sm + "\n")
			}
			if len(fs.ResultSummary.JDMatchedHighlights) > 0 {
				sb.WriteString("- JD 契合亮点：" + strings.Join(fs.ResultSummary.JDMatchedHighlights, "、") + "\n")
			}
			if len(fs.ResultSummary.JDGapItems) > 0 {
				sb.WriteString("- JD 能力缺口：" + strings.Join(fs.ResultSummary.JDGapItems, "、") + "\n")
			}
			if len(fs.ResultSummary.Questions) > 0 {
				sb.WriteString("\n## 逐题复盘\n\n")
				for i, q := range fs.ResultSummary.Questions {
					scoreText := ""
					if q.Score != nil {
						scoreText = fmt.Sprintf("（%d 分）", *q.Score)
					}
					topicPrefix := ""
					if strings.TrimSpace(q.Topic) != "" {
						topicPrefix = "[" + q.Topic + "] "
					}
					sb.WriteString(fmt.Sprintf("### %d. %s%s%s\n", i+1, topicPrefix, q.Title, scoreText))
					if strings.TrimSpace(q.AskedQuestion) != "" {
						sb.WriteString("- 面试官提问：" + q.AskedQuestion + "\n")
					}
					if len(q.FollowUpAnswers) > 0 {
						var qs []string
						for _, f := range q.FollowUpAnswers {
							if strings.TrimSpace(f.Question) != "" {
								qs = append(qs, f.Question)
							}
						}
						if len(qs) > 0 {
							sb.WriteString("- 面试官追问：" + strings.Join(qs, "；") + "\n")
						}
					} else if len(q.FollowUps) > 0 {
						sb.WriteString("- 面试官追问：" + strings.Join(q.FollowUps, "；") + "\n")
					}
					if len(q.CoveredPoints) > 0 {
						sb.WriteString("- 答到的点：" + strings.Join(q.CoveredPoints, "；") + "\n")
					} else if strings.TrimSpace(q.AnswerSummary) != "" {
						sb.WriteString("- 回答要点：" + q.AnswerSummary + "\n")
					}
					if len(q.Missed) > 0 {
						sb.WriteString("- 答错与遗漏：" + strings.Join(q.Missed, "；") + "\n")
					}
					if strings.TrimSpace(q.Feedback) != "" {
						sb.WriteString("- 点评：" + q.Feedback + "\n")
					}
					ref := strings.TrimSpace(q.ReferenceAnswer)
					if ref == "" {
						ref = strings.TrimSpace(q.Improved)
					}
					if ref != "" {
						sb.WriteString("- 主问题标准答案：" + ref + "\n")
					}
					for fIdx, fu := range q.FollowUpAnswers {
						if strings.TrimSpace(fu.Answer) != "" {
							sb.WriteString(fmt.Sprintf("- 追问 %d（%s）标准答案：%s\n", fIdx+1, fu.Question, fu.Answer))
						}
					}
					sb.WriteString("\n")
				}
			}
		}
		if jd := strings.TrimSpace(fs.JobDescription); jd != "" {
			sb.WriteString("\n## 本场岗位 JD\n\n" + jd + "\n")
		}
		if len(fs.Messages) > 0 {
			secHeading := "## 完整对话记录"
			if isExternal {
				secHeading = "## 原始回执记录"
			}
			sb.WriteString("\n" + secHeading + "\n\n")
			for _, turn := range fs.Messages {
				content := strings.TrimSpace(turn.Content)
				if content == "" {
					continue
				}
				if !isExternal || len(fs.Messages) > 1 {
					if turn.Role == "assistant" {
						sb.WriteString("### 面试官\n")
					} else {
						sb.WriteString("### 候选人\n")
					}
				}
				sb.WriteString(content + "\n\n")
			}
		}
		tail := fs.ID
		if len(tail) > 6 {
			tail = tail[len(tail)-6:]
		}
		name := sanitizeSegment(fmt.Sprintf("%s-%s %s", sittingStamp(iso, day), tail, kindLabel))
		out[ListsDir+"/"+name+".md"] = []byte(sb.String())
	}
}

var nonTechPersonalMarkers = []string{
	"自我介绍", "自我的介绍", "基本情况", "实习安排", "实习时长", "实习时间",
	"到岗时间", "到岗情况", "开始实习", "过往实习", "实习经历", "毕业时间",
	"专业课", "基础课程", "职业规划", "求职意向", "期望薪资", "反问",
	"优缺点", "有什么优点", "有什么缺点", "需求来源", "真实客户需求",
	"出于什么目的", "自己做的吗", "别的项目", "兴趣驱动", "实验室项目还是自己开发",
	"往计算机", "更加擅长",
}

func isNonTechnicalPersonalQuestion(rawQuestion string) bool {
	text := strings.TrimSpace(rawQuestion)
	if text == "" {
		return false
	}
	for _, m := range nonTechPersonalMarkers {
		if strings.Contains(text, m) {
			return true
		}
	}
	return false
}

func exportPersonalInterviews(
	reviews []library.Record,
	questions []library.Record,
	projNames, expNames map[string]string,
	out map[string][]byte,
) {
	if len(reviews) == 0 {
		return
	}
	qByID := map[string]library.Record{}
	for _, q := range questions {
		if library.IsDeprecated(q) {
			continue
		}
		qByID[q.Str("id")] = q
	}
	for _, r := range reviews {
		date := r.StrFallback("date", r.StrFallback("interview_date", "undated"))
		company := r.StrFallback("company", "未知公司")
		round := r.StrFallback("round", "面试")
		role := r.StrFallback("role", r.Str("position"))
		var sb strings.Builder
		sb.WriteString("---\nway2offer: true\ntype: personal-interview\n---\n\n")
		sb.WriteString(fmt.Sprintf("# %s · %s · %s\n\n", date, company, round))
		if cat := strings.TrimSpace(r.Str("category")); cat != "" {
			sb.WriteString(fmt.Sprintf("- 分类：%s\n", cat))
		}
		if role != "" {
			sb.WriteString(fmt.Sprintf("- 岗位：%s\n", role))
		}
		if res := r.Str("result"); res != "" {
			sb.WriteString(fmt.Sprintf("- 结果：%s\n", res))
		}
		items := r.Records("items")
		sb.WriteString(fmt.Sprintf("- 题目数：%d 题\n\n", len(items)))
		if notes := strings.TrimSpace(r.StrFallback("notes", r.Str("summary"))); notes != "" {
			sb.WriteString("## 整体复盘笔记\n\n" + notes + "\n\n")
		}
		if len(items) > 0 {
			sb.WriteString("## 本场题目复盘\n\n")
			for i, it := range items {
				rq := strings.TrimSpace(it.Str("raw_question"))
				links := it.Strings("linked_question_ids")
				if single := it.Str("question_id"); single != "" {
					found := false
					for _, x := range links {
						if x == single {
							found = true
							break
						}
					}
					if !found {
						links = append([]string{single}, links...)
					}
				}
				if rq == "" && len(links) > 0 {
					if q, ok := qByID[links[0]]; ok {
						rq = q.Str("title")
					}
				}
				sb.WriteString(fmt.Sprintf("### %02d. %s\n\n", i+1, rq))
				var tags []string
				for _, pid := range it.Strings("project_ids") {
					if name := projNames[pid]; name != "" {
						tags = append(tags, name)
					} else {
						tags = append(tags, pid)
					}
				}
				for _, eid := range it.Strings("experience_ids") {
					if name := expNames[eid]; name != "" {
						tags = append(tags, name)
					} else {
						tags = append(tags, eid)
					}
				}
				if len(tags) > 0 {
					sb.WriteString("- 关联项目/经历：" + strings.Join(tags, "、") + "\n")
				}
				covered := it.Strings("covered_points")
				missed := it.Strings("missed")
				if len(covered) > 0 || len(missed) > 0 {
					if len(covered) > 0 {
						sb.WriteString("\n**答到的点**\n\n")
						for _, p := range covered {
							sb.WriteString("- ✓ " + p + "\n")
						}
					}
					if len(missed) > 0 {
						sb.WriteString("\n**答错与遗漏**\n\n")
						for _, p := range missed {
							sb.WriteString("- × " + p + "\n")
						}
					}
				} else if !isNonTechnicalPersonalQuestion(rq) {
					sb.WriteString("- 原回答解析：无原文\n")
				}
				if note := strings.TrimSpace(it.Str("note")); note != "" {
					if strings.Contains(note, "\n") || len([]rune(note)) > 80 {
						sb.WriteString("\n**个人回答 / 复盘笔记**\n\n" + note + "\n\n")
					} else {
						sb.WriteString("- 个人回答 / 备注：" + note + "\n")
					}
				}
				if rawFups, ok := it["followups"].([]any); ok && len(rawFups) > 0 {
					fi := 0
					for _, entry := range rawFups {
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
						fi++
						sb.WriteString(fmt.Sprintf("#### 追问 %d：%s\n\n", fi, fq))
						if fa != "" {
							sb.WriteString(fa + "\n\n")
						}
					}
				}
				if len(links) == 0 {
					sb.WriteString("- 知识库关联：仅个人面经保留\n\n")
				} else {
					for _, qid := range links {
						if q, ok := qByID[qid]; ok {
							sb.WriteString(fmt.Sprintf("- 关联题库题：%s %s\n\n", library.DisplayID(q), q.Str("title")))
							if ans := strings.TrimSpace(q.Str("answer")); ans != "" {
								sb.WriteString(ans + "\n\n")
							}
						}
					}
				}
			}
		}
		if rawText := strings.TrimSpace(r.StrFallback("raw_text", r.Str("raw_notes"))); rawText != "" {
			sb.WriteString("## 原始面经原文\n\n" + rawText + "\n\n")
		}
		stem := sanitizeSegment(fmt.Sprintf("%s-%s-%s", date, company, round))
		out[PersonalInterviewsDir+"/"+stem+".md"] = []byte(sb.String())
	}
}

// ExportZIP builds a downloadable ZIP archive rooted at Way2Offer知识库/.
func ExportZIP(store *storage.Store) ([]byte, Stats, error) {
	return ExportSelectedZIP(store, nil)
}

func ExportSelectedZIP(store *storage.Store, sel Selection) ([]byte, Stats, error) {
	files, err := buildVaultFiles(store, sel)
	if err != nil {
		return nil, Stats{}, err
	}
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	keys := make([]string, 0, len(files))
	for k := range files {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		hdr := &zip.FileHeader{
			Name:     RootName + "/" + k,
			Method:   zip.Deflate,
			Modified: time.Now(),
		}
		hdr.SetMode(0o644)
		w, err := zw.CreateHeader(hdr)
		if err != nil {
			return nil, Stats{}, err
		}
		if _, err := w.Write(files[k]); err != nil {
			return nil, Stats{}, err
		}
	}
	if err := zw.Close(); err != nil {
		return nil, Stats{}, err
	}
	return buf.Bytes(), Stats{TotalFiles: len(files), SyncedFiles: len(files)}, nil
}

// SyncToDir safely syncs generated Obsidian files into targetDir (resolving Way2Offer知识库 root).
// It refuses to overwrite non-way2offer personal files and prunes stale generated files via manifest.
func SyncToDir(store *storage.Store, rawTargetDir string) (Stats, error) {
	return SyncSelected(store, rawTargetDir, nil)
}

func SyncSelected(store *storage.Store, rawTargetDir string, sel Selection) (Stats, error) {
	if strings.TrimSpace(rawTargetDir) == "" {
		return Stats{}, errors.New("未配置 Obsidian 挂载目录（WAY2OFFER_OBSIDIAN_DIR）")
	}
	absTarget, err := filepath.Abs(rawTargetDir)
	if err != nil {
		return Stats{}, err
	}
	absData, err := filepath.Abs(store.DataDir)
	if err != nil {
		return Stats{}, err
	}
	if absTarget == absData || strings.HasPrefix(absTarget, absData+string(filepath.Separator)) ||
		strings.HasPrefix(absData, absTarget+string(filepath.Separator)) {
		return Stats{}, errors.New("同步目录不能与数据卷目录重叠")
	}

	dest := absTarget
	if filepath.Base(dest) != RootName {
		if _, err := os.Stat(filepath.Join(dest, ManifestFileName)); errors.Is(err, os.ErrNotExist) {
			dest = filepath.Join(dest, RootName)
		}
	}
	if err := os.MkdirAll(dest, 0o755); err != nil {
		return Stats{}, err
	}

	files, err := buildVaultFiles(store, sel)
	if err != nil {
		return Stats{}, err
	}

	// Safety check: never overwrite user-authored Markdown files lacking way2offer ownership marker
	for rel := range files {
		if !strings.HasSuffix(strings.ToLower(rel), ".md") {
			continue
		}
		dst, err := storage.SafeJoin(dest, rel)
		if err != nil {
			return Stats{}, err
		}
		if existing, err := os.ReadFile(dst); err == nil {
			if !strings.Contains(string(existing), generatedOwnershipMarker) {
				return Stats{}, fmt.Errorf("同步目录存在同名个人笔记，已中止以避免覆盖：%s", rel)
			}
		}
	}

	prevPaths := map[string]bool{}
	manifestPath := filepath.Join(dest, ManifestFileName)
	if raw, err := os.ReadFile(manifestPath); err == nil {
		var list []string
		if json.Unmarshal(raw, &list) == nil {
			for _, p := range list {
				prevPaths[p] = true
			}
		}
	}

	synced := 0
	newPaths := make([]string, 0, len(files))
	for rel, data := range files {
		newPaths = append(newPaths, rel)
		dst, err := storage.SafeJoin(dest, rel)
		if err != nil {
			return Stats{}, err
		}
		if existing, err := os.ReadFile(dst); err == nil && bytes.Equal(existing, data) {
			continue
		}
		if err := storage.WriteFileAtomic(dst, data, 0o644); err != nil {
			return Stats{}, err
		}
		synced++
	}

	pruned := 0
	for old := range prevPaths {
		// Unselected folders remain managed, but untouched by this sync.
		dir, _, _ := strings.Cut(old, "/")
		effectiveDir := dir
		if dir == legacyListsDir {
			effectiveDir = ListsDir
		}
		if !sel.includes(effectiveDir) {
			newPaths = append(newPaths, old)
			continue
		}
		if _, keep := files[old]; keep {
			continue
		}
		dst, err := storage.SafeJoin(dest, old)
		if err != nil {
			continue
		}
		if strings.HasSuffix(strings.ToLower(old), ".md") {
			if existing, err := os.ReadFile(dst); err == nil && !strings.Contains(string(existing), generatedOwnershipMarker) {
				continue
			}
		}
		if err := os.Remove(dst); err == nil {
			pruned++
			dirPath := filepath.Dir(dst)
			topDir := filepath.Join(dest, dir)
			for dirPath != dest && strings.HasPrefix(dirPath, dest+string(filepath.Separator)) {
				if dirPath == topDir && dir != legacyListsDir {
					break
				}
				entries, readErr := os.ReadDir(dirPath)
				if readErr != nil || len(entries) > 0 {
					break
				}
				_ = os.Remove(dirPath)
				dirPath = filepath.Dir(dirPath)
			}
		}
	}

	sort.Strings(newPaths)
	_ = storage.WriteJSONAtomic(manifestPath, newPaths)

	return Stats{
		TotalFiles:  len(files),
		SyncedFiles: synced,
		PrunedFiles: pruned,
		TargetDir:   dest,
	}, nil
}
