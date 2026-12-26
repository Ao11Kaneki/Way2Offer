package httpapi

import (
	"fmt"
	"io"
	"net/http"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

type importBundleRequest struct {
	WorkflowVersion   *int             `json:"workflow_version"`
	Source            library.Record   `json:"source"`
	DryRun            bool             `json:"dryRun"`
	DuplicateStrategy string           `json:"duplicateStrategy"` // "skip" | "update" | "create"
	AddToMemorization bool             `json:"addToMemorization"`
	Projects          []library.Record `json:"projects"`
	Experiences       []library.Record `json:"experiences"`
	Questions         []library.Record `json:"questions"`
	PersonalInterview library.Record   `json:"personal_interview"`
}

type importQuestionPreview struct {
	Index            int     `json:"index"`
	Title            string  `json:"title"`
	Section          string  `json:"section"`
	Topic            string  `json:"topic"`
	Action           string  `json:"action"` // "add" | "update" | "skip" | "invalid"
	MatchedID        string  `json:"matchedId,omitempty"`
	MatchedDisplayID string  `json:"matchedDisplayId,omitempty"`
	MatchedTitle     string  `json:"matchedTitle,omitempty"`
	Score            float64 `json:"score,omitempty"`
	Reason           string  `json:"reason,omitempty"`
}

func (s *Server) handleImportBundle(w http.ResponseWriter, r *http.Request) {
	var req importBundleRequest
	if !decodeBody(w, r, &req) {
		return
	}
	if req.WorkflowVersion != nil || req.Source != nil {
		writeJSON(w, 400, map[string]string{"error": "标准面经包请通过「导入面经」使用资料库 tools/library.py 预览并核验，不能按旧格式导入"})
		return
	}
	strategy := strings.TrimSpace(req.DuplicateStrategy)
	if strategy != "skip" && strategy != "update" && strategy != "create" {
		strategy = "skip"
	}
	if len(req.Questions) == 0 && len(req.Projects) == 0 && len(req.Experiences) == 0 && len(req.PersonalInterview) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "导入包为空：请至少包含 questions、projects、experiences 或 personal_interview"})
		return
	}

	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	existingQs := bank.Records("questions")
	previews := make([]importQuestionPreview, 0, len(req.Questions))
	addCount, updateCount, skipCount, invalidCount := 0, 0, 0, 0

	for i, q := range req.Questions {
		title := strings.TrimSpace(q.Str("title"))
		sec := strings.TrimSpace(q.StrFallback("section", "八股"))
		topic := strings.TrimSpace(q.StrFallback("topic", "综合"))
		if title == "" {
			invalidCount++
			previews = append(previews, importQuestionPreview{Index: i + 1, Section: sec, Topic: topic, Action: "invalid", Reason: "缺少题干 title"})
			continue
		}
		matches := library.FindDuplicates(title, existingQs, "")
		if len(matches) > 0 && strategy != "create" {
			top := matches[0]
			act := "skip"
			if strategy == "update" {
				act = "update"
				updateCount++
			} else {
				skipCount++
			}
			previews = append(previews, importQuestionPreview{
				Index:            i + 1,
				Title:            title,
				Section:          sec,
				Topic:            topic,
				Action:           act,
				MatchedID:        top.ID,
				MatchedDisplayID: top.DisplayID,
				MatchedTitle:     top.Title,
				Score:            top.Score,
			})
			continue
		}
		addCount++
		previews = append(previews, importQuestionPreview{
			Index:   i + 1,
			Title:   title,
			Section: sec,
			Topic:   topic,
			Action:  "add",
		})
	}

	if req.DryRun {
		writeJSON(w, http.StatusOK, map[string]any{
			"dryRun":            true,
			"addCount":          addCount,
			"updateCount":       updateCount,
			"skipCount":         skipCount,
			"invalidCount":      invalidCount,
			"projectsCount":     len(req.Projects),
			"experiencesCount":  len(req.Experiences),
			"hasPersonalReview": len(req.PersonalInterview) > 0,
			"previews":          previews,
		})
		return
	}

	loc := clientLocation(r)
	today := quota.DayKey(time.Now().In(loc), loc)
	nowISO := time.Now().Format(time.RFC3339)
	addedIDs := make([]string, 0, addCount)
	updatedIDs := make([]string, 0, updateCount)

	_, err = s.store.MutateBank(func(b library.Record) error {
		// Merge projects
		projs := b.Records("projects")
		projIDs := map[string]bool{}
		for _, p := range projs {
			projIDs[p.Str("id")] = true
		}
		for _, np := range req.Projects {
			pid := strings.TrimSpace(np.Str("id"))
			name := strings.TrimSpace(np.Str("name"))
			if name == "" {
				continue
			}
			if pid == "" {
				pid = "proj-" + newSessionID("", time.Now())[11:]
			}
			if projIDs[pid] {
				continue
			}
			cp := np.Clone()
			cp["id"] = pid
			if cp.Str("prefix") == "" {
				cp["prefix"] = fmt.Sprintf("P%02d", len(projs)+1)
			}
			projs = append(projs, cp)
			projIDs[pid] = true
		}
		b["projects"] = toAnyRecords(projs)

		// Merge experiences
		exps := b.Records("experiences")
		expIDs := map[string]bool{}
		for _, e := range exps {
			expIDs[e.Str("id")] = true
		}
		for _, ne := range req.Experiences {
			eid := strings.TrimSpace(ne.Str("id"))
			name := strings.TrimSpace(ne.Str("name"))
			if name == "" {
				continue
			}
			if eid == "" {
				eid = "exp-" + newSessionID("", time.Now())[11:]
			}
			if expIDs[eid] {
				continue
			}
			cp := ne.Clone()
			cp["id"] = eid
			if cp.Str("prefix") == "" {
				cp["prefix"] = fmt.Sprintf("E%02d", len(exps)+1)
			}
			exps = append(exps, cp)
			expIDs[eid] = true
		}
		b["experiences"] = toAnyRecords(exps)

		// Merge questions
		qs := b.Records("questions")
		for idx, rawQ := range req.Questions {
			prev := previews[idx]
			if prev.Action == "invalid" || prev.Action == "skip" {
				continue
			}
			if prev.Action == "update" && prev.MatchedID != "" {
				for qi := range qs {
					if qs[qi].Str("id") == prev.MatchedID {
						if ans := strings.TrimSpace(rawQ.Str("answer")); ans != "" {
							qs[qi]["answer"] = ans
						}
						srcName := strings.TrimSpace(req.Source.Str("name"))
						appendFuSeen := func(fm map[string]any) {
							if srcName == "" {
								return
							}
							cur := library.Record(fm).Strings("seen_in")
							if !slices.Contains(cur, srcName) {
								fm["seen_in"] = toStrAnySlice(append(cur, srcName))
							}
						}
						if rawFups, ok := rawQ["followups"].([]any); ok && len(rawFups) > 0 {
							if merge, _ := rawQ["merge_followups"].(bool); merge {
								existing, _ := qs[qi]["followups"].([]any)
								merged := append([]any{}, existing...)
								byKey := map[string]int{}
								for ei, item := range merged {
									if fm, ok := item.(map[string]any); ok {
										if qText, ok := fm["q"].(string); ok {
											if k := strings.ToLower(strings.TrimSpace(qText)); k != "" {
												byKey[k] = ei
											}
										}
									}
								}
								for _, item := range rawFups {
									if fm, ok := item.(map[string]any); ok {
										if qText, ok := fm["q"].(string); ok {
											key := strings.ToLower(strings.TrimSpace(qText))
											if prevIdx, exists := byKey[key]; key != "" && exists {
												if prevMap, ok := merged[prevIdx].(map[string]any); ok {
													appendFuSeen(prevMap)
												}
												continue
											}
											cpFM := library.Record(fm).Clone()
											appendFuSeen(cpFM)
											if key != "" {
												byKey[key] = len(merged)
											}
											merged = append(merged, map[string]any(cpFM))
											continue
										}
									}
									merged = append(merged, item)
								}
								qs[qi]["followups"] = merged
							} else {
								qs[qi]["followups"] = rawFups
							}
						} else if fups := rawQ.Strings("follow_ups"); len(fups) > 0 {
							qs[qi]["follow_ups"] = toStrAnySlice(fups)
						}
						if hits := rawQ.Strings("hit_followups"); len(hits) > 0 && srcName != "" {
							if existing, ok := qs[qi]["followups"].([]any); ok {
								hitSet := map[string]bool{}
								for _, h := range hits {
									hitSet[strings.ToLower(strings.TrimSpace(h))] = true
								}
								for _, item := range existing {
									if fm, ok := item.(map[string]any); ok {
										if qText, ok := fm["q"].(string); ok && hitSet[strings.ToLower(strings.TrimSpace(qText))] {
											appendFuSeen(fm)
										}
									}
								}
								qs[qi]["followups"] = existing
							}
						}
						qs[qi]["updated_at"] = nowISO
						updatedIDs = append(updatedIDs, prev.MatchedID)
						break
					}
				}
				continue
			}
			cp := rawQ.Clone()
			delete(cp, "merge_followups")
			delete(cp, "hit_followups")
			sec := strings.TrimSpace(cp.StrFallback("section", "八股"))
			cp["section"] = sec
			cp["topic"] = strings.TrimSpace(cp.StrFallback("topic", "综合"))
			prefix := "K"
			if sec == "项目" {
				prefix = "P"
				if pid := cp.Str("project_id"); pid != "" {
					for _, p := range projs {
						if p.Str("id") == pid && p.Str("prefix") != "" {
							prefix = p.Str("prefix")
							break
						}
					}
				}
			} else if sec == "实习/正职" {
				prefix = "E"
				if eid := cp.Str("experience_id"); eid != "" {
					for _, e := range exps {
						if e.Str("id") == eid && e.Str("prefix") != "" {
							prefix = e.Str("prefix")
							break
						}
					}
				}
			} else if sec == "算法" {
				prefix = "A"
			}
			qid := strings.TrimSpace(cp.Str("id"))
			if qid == "" || hasQuestionID(qs, qid) {
				qid = library.NextQuestionID(prefix, qs)
			}
			cp["id"] = qid
			if cp.Str("display_id") == "" {
				cp["display_id"] = qid
			}
			if cp.Str("status") == "" {
				cp["status"] = "active"
			}
			if cp.Str("created_at") == "" {
				cp["created_at"] = today
			}
			qs = append(qs, cp)
			addedIDs = append(addedIDs, qid)
		}
		b["questions"] = toAnyRecords(qs)

		if req.AddToMemorization && len(addedIDs) > 0 {
			memo := b.Strings("memorization_bank_ids")
			for _, id := range addedIDs {
				if !slices.Contains(memo, id) {
					memo = append(memo, id)
				}
			}
			b["memorization_bank_ids"] = toStrAnySlice(memo)
		}

		// Optional personal interview review record
		if len(req.PersonalInterview) > 0 {
			pis := b.Records("personal_interviews")
			pi := req.PersonalInterview.Clone()
			if pi.Str("id") == "" {
				pi["id"] = newSessionID("pi", time.Now())
			}
			if pi.Str("date") == "" {
				pi["date"] = today
			}
			if len(addedIDs) > 0 && len(pi.Strings("question_ids")) == 0 {
				pi["question_ids"] = toStrAnySlice(addedIDs)
			}
			pis = append([]library.Record{pi}, pis...)
			b["personal_interviews"] = toAnyRecords(pis)
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"added":      len(addedIDs),
		"updated":    len(updatedIDs),
		"skipped":    skipCount,
		"invalid":    invalidCount,
		"addedIds":   addedIDs,
		"updatedIds": updatedIDs,
		"snapshot":   snap,
	})
}

func hasQuestionID(qs []library.Record, id string) bool {
	for _, q := range qs {
		if q.Str("id") == id {
			return true
		}
	}
	return false
}

func toAnyRecords(recs []library.Record) []any {
	out := make([]any, len(recs))
	for i, r := range recs {
		out[i] = map[string]any(r)
	}
	return out
}

// handleImportMarkdownBundle uploads a .md panoramic doc + optional companion images (.png/.svg/.jpg/.webp)
// and automatically rewrites relative image links to ./_assets/<docId>/<filename>.
func (s *Server) handleImportMarkdownBundle(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 40<<20)
	if err := r.ParseMultipartForm(16 << 20); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "解析上传表单失败: " + err.Error()})
		return
	}
	kind := strings.TrimSpace(r.FormValue("kind"))
	if kind != "project" && kind != "experience" {
		kind = "project"
	}
	entityID := strings.TrimSpace(r.FormValue("entityId"))
	if entityID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请选择所属项目或实习/正职经历"})
		return
	}
	mdFile, mdHeader, err := r.FormFile("markdown")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请上传至少一个 Markdown (.md) 文档"})
		return
	}
	defer mdFile.Close()
	mdRaw, err := io.ReadAll(mdFile)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "读取 Markdown 文件失败"})
		return
	}
	mdText := string(mdRaw)
	title := strings.TrimSpace(r.FormValue("title"))
	if title == "" {
		base := sanitizeBaseFilename(mdHeader.Filename)
		title = strings.TrimSuffix(base, filepath.Ext(base))
	}

	docID := newSessionID("doc", time.Now())
	storedFile := docID + ".md"
	baseDir := s.store.DocStorageDir(kind)

	// Save companion images under _assets/<docId>/ and rewrite bare/relative references
	assetCount := 0
	if r.MultipartForm != nil {
		for _, fh := range r.MultipartForm.File["assets"] {
			safeName := sanitizeBaseFilename(fh.Filename)
			ext := strings.TrimPrefix(strings.ToLower(filepath.Ext(safeName)), ".")
			if !allowedDocImageExts[ext] {
				continue
			}
			f, err := fh.Open()
			if err != nil {
				continue
			}
			raw, readErr := io.ReadAll(f)
			_ = f.Close()
			if readErr != nil {
				continue
			}
			dst, err := storage.SafeJoin(baseDir, filepath.Join("_assets", docID, safeName))
			if err != nil {
				continue
			}
			if err := storage.WriteFileAtomic(dst, raw, 0o644); err == nil {
				assetCount++
				relTarget := fmt.Sprintf("./_assets/%s/%s", docID, safeName)
				// Rewrite common relative Markdown image paths: (safeName), (./safeName), (assets/safeName), (images/safeName)
				for _, pat := range []string{"(" + safeName + ")", "(./" + safeName + ")", "(assets/" + safeName + ")", "(./assets/" + safeName + ")", "(images/" + safeName + ")", "(./images/" + safeName + ")"} {
					mdText = strings.ReplaceAll(mdText, pat, "("+relTarget+")")
				}
			}
		}
	}

	docPath, err := storage.SafeJoin(baseDir, storedFile)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if err := storage.WriteFileAtomic(docPath, []byte(mdText), 0o644); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	nowISO := time.Now().Format(time.RFC3339)
	sf := storedFile
	if kind == "project" {
		if _, err := s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error {
			reg.Documents = append(reg.Documents, library.ProjectDoc{
				ID:         docID,
				ProjectID:  entityID,
				Title:      title,
				Mode:       "copied",
				StoredFile: &sf,
				AddedAt:    nowISO,
			})
			return nil
		}); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	} else {
		if _, err := s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error {
			reg.Documents = append(reg.Documents, library.ExperienceDoc{
				ID:           docID,
				ExperienceID: entityID,
				Title:        title,
				Mode:         "copied",
				StoredFile:   &sf,
				AddedAt:      nowISO,
			})
			return nil
		}); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}

	rev := s.notifyLibraryMutated()
	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	snap["revision"] = strconv.FormatUint(rev, 10)
	writeJSON(w, http.StatusOK, map[string]any{
		"docId":      docID,
		"kind":       kind,
		"title":      title,
		"assetCount": assetCount,
		"revision":   strconv.FormatUint(rev, 10),
		"snapshot":   snap,
	})
}
