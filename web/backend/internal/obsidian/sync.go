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

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

type questionGroup struct {
	name  string
	items []library.Record
}

func groupQuestions(questions []library.Record, projNames, expNames map[string]string) []questionGroup {
	order := []string{}
	buckets := map[string][]library.Record{}
	for _, q := range questions {
		sec := q.Str("section")
		gName := q.StrFallback("topic", "其他")
		switch sec {
		case "项目":
			if pid := q.Str("project_id"); pid != "" && projNames[pid] != "" {
				gName = projNames[pid]
			}
		case "实习/正职":
			if eid := q.Str("experience_id"); eid != "" && expNames[eid] != "" {
				gName = expNames[eid]
			}
		case "算法":
			gName = "算法"
		}
		if _, exists := buckets[gName]; !exists {
			order = append(order, gName)
		}
		buckets[gName] = append(buckets[gName], q)
	}
	out := make([]questionGroup, 0, len(order))
	for _, name := range order {
		out = append(out, questionGroup{name: name, items: library.RankQuestions(buckets[name])})
	}
	return out
}

func renderQuestionMarkdown(q library.Record, groupName string) string {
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
	mem := strings.TrimSpace(q.Str("memorization_answer"))
	ans := strings.TrimSpace(q.Str("answer"))
	if mem != "" && ans != "" {
		sb.WriteString("**口述速答**\n\n" + mem + "\n\n**详细解析**\n\n" + ans + "\n\n")
	} else if mem != "" {
		sb.WriteString(mem + "\n\n")
	} else if ans != "" {
		sb.WriteString(ans + "\n\n")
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

func exportMemorizations(mems []library.Record, out map[string][]byte) {
	if len(mems) == 0 {
		return
	}
	for _, m := range mems {
		day := m.StrFallback("day", "undated")
		id := m.Str("memorization_id")
		role := m.StrFallback("role", "面试")
		qs := m.Records("questions")
		var sb strings.Builder
		sb.WriteString("---\nway2offer: true\ntype: memorization-list\n---\n\n")
		sb.WriteString(fmt.Sprintf("# %s · %s 背诵清单（%d 题）\n\n", day, role, len(qs)))
		for i, q := range qs {
			mem := strings.TrimSpace(q.Str("memorization_answer"))
			ans := strings.TrimSpace(q.Str("answer"))
			body := ans
			if mem != "" && ans != "" {
				body = "**口述速答**\n\n" + mem + "\n\n**详细解析**\n\n" + ans
			} else if mem != "" {
				body = mem
			}
			sb.WriteString(fmt.Sprintf("## %02d. %s %s\n\n%s\n\n",
				i+1, q.StrFallback("display_id", q.Str("id")), q.Str("title"), body))
		}
		name := sanitizeSegment(fmt.Sprintf("%s-%s 背诵", day, id[max(0, len(id)-6):]))
		out[ListsDir+"/"+name+".md"] = []byte(sb.String())
	}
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
				if note := strings.TrimSpace(it.Str("note")); note != "" {
					if strings.Contains(note, "\n") || len([]rune(note)) > 80 {
						sb.WriteString("\n**个人回答 / 复盘笔记**\n\n" + note + "\n\n")
					} else {
						sb.WriteString("- 个人回答 / 备注：" + note + "\n")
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
		if !sel.includes(dir) {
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
