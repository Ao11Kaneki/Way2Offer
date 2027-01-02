package httpapi

import (
	"net/http"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func (s *Server) buildLibrarySnapshot() (map[string]any, error) {
	bank, err := s.store.LoadBank()
	if err != nil {
		return nil, err
	}
	projDocs, err := s.store.LoadProjectDocs()
	if err != nil {
		return nil, err
	}
	expDocs, err := s.store.LoadExperienceDocs()
	if err != nil {
		return nil, err
	}
	resumes, err := s.store.LoadResumes()
	if err != nil {
		return nil, err
	}
	ctCat := s.store.LoadCodeTopCatalog()
	h100Cat := s.store.LoadHot100Catalog()

	docFiles := map[string]map[string]any{}
	addFile := func(kind, id, mode string, stored, source *string) {
		file := ""
		if stored != nil {
			file = *stored
		}
		path, err := s.resolveDocFilePath(kind, file, source, mode)
		available := false
		if err == nil {
			info, statErr := os.Stat(path)
			available = statErr == nil && info.Mode().IsRegular()
		}
		docFiles[kind+"/"+id] = map[string]any{"path": path, "available": available}
	}
	for _, doc := range projDocs.Documents {
		addFile("project", doc.ID, doc.Mode, doc.StoredFile, doc.SourcePath)
	}
	for _, doc := range expDocs.Documents {
		addFile("experience", doc.ID, doc.Mode, doc.StoredFile, doc.SourcePath)
	}
	rawQuestions := bank.Records("questions")
	activeQuestions := make([]library.Record, 0, len(rawQuestions))
	for _, q := range rawQuestions {
		if !library.IsDeprecated(q) {
			activeQuestions = append(activeQuestions, q)
		}
	}
	bank["questions"] = toAnySlice(activeQuestions)
	return map[string]any{
		"docFiles":                    docFiles,
		"bank":                        bank,
		"groups":                      library.Groups(bank),
		"projectDocs":                 projDocs.Documents,
		"projectDocsLinkQuestions":    projDocs.LinkQuestions,
		"experienceDocsLinkQuestions": expDocs.LinkQuestions,
		"experienceDocs":              expDocs.Documents,
		"resumes":                     resumes.Resumes,
		"codetopCompanies":            library.DefaultCodeTopCompanies(),
		"codetopMeta": map[string]any{
			"source":     ctCat.Source,
			"updatedAt":  ctCat.UpdatedAt,
			"totalCount": len(ctCat.Questions),
		},
		"hot100Meta": map[string]any{
			"source":     h100Cat.Source,
			"updatedAt":  h100Cat.UpdatedAt,
			"totalCount": len(h100Cat.Questions),
		},
		"libraryDir": s.store.LibraryDir(),
	}, nil
}

func (s *Server) respondLibrary(w http.ResponseWriter) {
	s.respondLibraryWithExtra(w, nil)
}

func (s *Server) respondLibraryWithExtra(w http.ResponseWriter, extra map[string]any) {
	rev := s.notifyLibraryMutated()
	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	snap["revision"] = strconv.FormatUint(rev, 10)
	for k, v := range extra {
		snap[k] = v
	}
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleGetLibrary(w http.ResponseWriter, _ *http.Request) {
	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	snap["revision"] = strconv.FormatUint(s.events.CurrentRevision(), 10)
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleCheckDuplicates(w http.ResponseWriter, r *http.Request) {
	title := r.URL.Query().Get("title")
	excludeID := r.URL.Query().Get("excludeId")
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	matches := library.FindDuplicates(title, bank.Records("questions"), excludeID)
	if matches == nil {
		matches = []library.DuplicateMatch{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"matches": matches})
}

func toAnySlice(recs []library.Record) []any {
	out := make([]any, len(recs))
	for i, r := range recs {
		out[i] = map[string]any(r)
	}
	return out
}

func toStrAnySlice(xs []string) []any {
	out := make([]any, len(xs))
	for i, s := range xs {
		out[i] = s
	}
	return out
}

func (s *Server) handleCreateQuestion(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Question          library.Record `json:"question"`
		AddToMemorization bool           `json:"addToMemorization"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	title := strings.TrimSpace(req.Question.Str("title"))
	section := strings.TrimSpace(req.Question.Str("section"))
	if title == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "题干不能为空"})
		return
	}
	if section == "" {
		section = "八股"
	}
	var createdID string
	_, err := s.store.MutateBank(func(bank library.Record) error {
		questions := bank.Records("questions")
		q := req.Question.Clone()
		q["title"] = title
		q["section"] = section
		if q.Str("id") == "" {
			prefix := "BG"
			switch section {
			case "项目":
				pid := q.Str("project_id")
				prefix = "PRJ"
				for _, p := range bank.Records("projects") {
					if p.Str("id") == pid && strings.TrimSpace(p.Str("prefix")) != "" {
						prefix = p.Str("prefix")
						break
					}
				}
			case "实习/正职":
				eid := q.Str("experience_id")
				prefix = "EXP"
				for _, e := range bank.Records("experiences") {
					if e.Str("id") == eid && strings.TrimSpace(e.Str("prefix")) != "" {
						prefix = e.Str("prefix")
						break
					}
				}
			case "算法":
				prefix = "ALG"
			}
			q["id"] = library.NextQuestionID(prefix, questions)
		}
		createdID = q.Str("id")
		if section == "项目" || section == "实习/正职" {
			if _, hasNum := q.Int("display_number"); !hasNum {
				maxNum := 0
				entityKey := "project_id"
				if section == "实习/正职" {
					entityKey = "experience_id"
				}
				entID := q.Str(entityKey)
				for _, existing := range questions {
					if existing.Str("section") == section && existing.Str(entityKey) == entID {
						if n, ok := existing.Int("display_number"); ok && n > maxNum {
							maxNum = n
						}
					}
				}
				q["display_number"] = float64(maxNum + 1)
			}
		}
		q["user_edited"] = true
		questions = append(questions, q)
		bank["questions"] = toAnySlice(questions)

		if req.AddToMemorization {
			memo := bank.Strings("memorization_bank_ids")
			if !slices.Contains(memo, createdID) {
				memo = append(memo, createdID)
				bank["memorization_bank_ids"] = toStrAnySlice(memo)
			}
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibraryWithExtra(w, map[string]any{"createdId": createdID})
}

func (s *Server) handleUpdateQuestion(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Question library.Record `json:"question"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		questions := bank.Records("questions")
		for i, q := range questions {
			if q.Str("id") == id {
				prevSec, prevProj, prevExp := q.Str("section"), q.Str("project_id"), q.Str("experience_id")
				merged := q.Clone()
				for k, v := range req.Question {
					if k == "id" {
						continue
					}
					if v == nil {
						delete(merged, k)
					} else {
						merged[k] = v
					}
				}
				title := strings.TrimSpace(merged.Str("title"))
				if title == "" {
					return errMsg("题干不能为空")
				}
				merged["title"] = title
				nextSec, nextProj, nextExp := merged.Str("section"), merged.Str("project_id"), merged.Str("experience_id")
				if (nextSec == "项目" || nextSec == "实习/正职") &&
					(nextSec != prevSec || nextProj != prevProj || nextExp != prevExp) {
					if _, explicitRank := req.Question["interview_rank"]; !explicitRank {
						delete(merged, "interview_rank")
					}
					if _, explicitNum := req.Question["display_number"]; !explicitNum {
						maxNum := 0
						entityKey := "project_id"
						if nextSec == "实习/正职" {
							entityKey = "experience_id"
						}
						entID := merged.Str(entityKey)
						for _, existing := range questions {
							if existing.Str("id") == id || library.IsDeprecated(existing) {
								continue
							}
							if existing.Str("section") == nextSec && existing.Str(entityKey) == entID {
								if n, ok := existing.Int("display_number"); ok && n > maxNum {
									maxNum = n
								}
							}
						}
						merged["display_number"] = float64(maxNum + 1)
					}
				}
				merged["user_edited"] = true
				questions[i] = merged
				bank["questions"] = toAnySlice(questions)
				return nil
			}
		}
		return errMsg("题目不存在")
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleDeleteQuestion(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	_, err := s.store.MutateBank(func(bank library.Record) error {
		questions := slices.DeleteFunc(bank.Records("questions"), func(q library.Record) bool {
			return q.Str("id") == id
		})
		bank["questions"] = toAnySlice(questions)
		memo := slices.DeleteFunc(bank.Strings("memorization_bank_ids"), func(x string) bool { return x == id })
		bank["memorization_bank_ids"] = toStrAnySlice(memo)
		pinned := slices.DeleteFunc(bank.Strings("pinned_question_ids"), func(x string) bool { return x == id })
		bank["pinned_question_ids"] = toStrAnySlice(pinned)
		starred := slices.DeleteFunc(bank.Strings("starred_question_ids"), func(x string) bool { return x == id })
		bank["starred_question_ids"] = toStrAnySlice(starred)
		if qo, ok := bank["question_order"].(map[string]any); ok {
			for k := range qo {
				filtered := slices.DeleteFunc(library.Record(qo).Strings(k), func(x string) bool { return x == id })
				qo[k] = toStrAnySlice(filtered)
			}
			bank["question_order"] = qo
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleToggleMemorization(w http.ResponseWriter, r *http.Request) {
	var req struct {
		IDs []string `json:"ids"`
		Add bool     `json:"add"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		memo := bank.Strings("memorization_bank_ids")
		set := map[string]bool{}
		for _, id := range req.IDs {
			set[id] = true
		}
		if req.Add {
			for _, id := range req.IDs {
				if id != "" && !slices.Contains(memo, id) {
					memo = append(memo, id)
				}
			}
		} else {
			memo = slices.DeleteFunc(memo, func(id string) bool { return set[id] })
		}
		bank["memorization_bank_ids"] = toStrAnySlice(memo)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleToggleStarred(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ID      string `json:"id"`
		Starred bool   `json:"starred"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	id := strings.TrimSpace(req.ID)
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "缺少题目 ID"})
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		knownIDs := map[string]bool{}
		for _, q := range bank.Records("questions") {
			if library.IsDeprecated(q) {
				continue
			}
			if qid := q.Str("id"); qid != "" {
				knownIDs[qid] = true
			}
		}
		if req.Starred && !knownIDs[id] {
			return errMsg("题目不存在")
		}
		seen := map[string]bool{}
		next := make([]string, 0)
		for _, x := range bank.Strings("starred_question_ids") {
			if x != "" && x != id && knownIDs[x] && !seen[x] {
				seen[x] = true
				next = append(next, x)
			}
		}
		if req.Starred {
			next = append(next, id)
		}
		slices.Sort(next)
		bank["starred_question_ids"] = toStrAnySlice(next)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleUpdateOrder(w http.ResponseWriter, r *http.Request) {
	var req struct {
		GroupOrder        *[]string           `json:"groupOrder"`
		QuestionOrder     map[string][]string `json:"questionOrder"`
		ResetGroup        string              `json:"resetGroup"`
		PinnedQuestionIDs *[]string           `json:"pinnedQuestionIds"`
		TogglePin         *struct {
			ID     string `json:"id"`
			Pinned bool   `json:"pinned"`
		} `json:"togglePin"`
		ReorderPinned []string `json:"reorderPinned"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		knownIDs := map[string]bool{}
		for _, q := range bank.Records("questions") {
			if library.IsDeprecated(q) {
				continue
			}
			if qid := q.Str("id"); qid != "" {
				knownIDs[qid] = true
			}
		}
		if req.GroupOrder != nil {
			bank["group_order"] = toStrAnySlice(*req.GroupOrder)
		}
		qo, _ := bank["question_order"].(map[string]any)
		if qo == nil {
			qo = map[string]any{}
		}
		if req.ResetGroup != "" {
			delete(qo, req.ResetGroup)
		}
		for gid, ids := range req.QuestionOrder {
			if len(ids) == 0 {
				delete(qo, gid)
			} else {
				qo[gid] = toStrAnySlice(ids)
			}
		}
		bank["question_order"] = qo

		if req.PinnedQuestionIDs != nil {
			cleaned := make([]string, 0, len(*req.PinnedQuestionIDs))
			seen := map[string]bool{}
			for _, id := range *req.PinnedQuestionIDs {
				if id != "" && knownIDs[id] && !seen[id] {
					seen[id] = true
					cleaned = append(cleaned, id)
				}
			}
			bank["pinned_question_ids"] = toStrAnySlice(cleaned)
		}
		if req.TogglePin != nil && req.TogglePin.ID != "" {
			id := req.TogglePin.ID
			cur := slices.DeleteFunc(append([]string(nil), bank.Strings("pinned_question_ids")...), func(x string) bool {
				return x == id || !knownIDs[x]
			})
			if req.TogglePin.Pinned {
				if !knownIDs[id] {
					return errMsg("题目不存在")
				}
				cur = append([]string{id}, cur...)
			}
			bank["pinned_question_ids"] = toStrAnySlice(cur)
		}
		if len(req.ReorderPinned) > 0 {
			cur := slices.DeleteFunc(append([]string(nil), bank.Strings("pinned_question_ids")...), func(x string) bool {
				return !knownIDs[x]
			})
			validSubset := make([]string, 0, len(req.ReorderPinned))
			for _, id := range req.ReorderPinned {
				if knownIDs[id] {
					validSubset = append(validSubset, id)
				}
			}
			bank["pinned_question_ids"] = toStrAnySlice(library.ReorderSubset(validSubset, cur))
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleUpdateTopics(w http.ResponseWriter, r *http.Request) {
	var req struct {
		TopicCatalog map[string][]string `json:"topicCatalog"`
		RenameTopic  *struct {
			From string `json:"from"`
			To   string `json:"to"`
		} `json:"renameTopic"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		if req.TopicCatalog != nil {
			cat := make(map[string]any, len(req.TopicCatalog))
			for fam, list := range req.TopicCatalog {
				f := strings.TrimSpace(fam)
				if f == "" || f == "其他" || strings.ContainsAny(f, "/\\") {
					return errMsg("八股大类名称无效")
				}
				cat[f] = toStrAnySlice(list)
			}
			bank["topic_catalog"] = cat
		}
		if req.RenameTopic != nil && strings.TrimSpace(req.RenameTopic.From) != "" && strings.TrimSpace(req.RenameTopic.To) != "" {
			from := strings.TrimSpace(req.RenameTopic.From)
			to := strings.TrimSpace(req.RenameTopic.To)
			questions := bank.Records("questions")
			for i, q := range questions {
				if q.Str("section") == "八股" {
					tp := q.Str("topic")
					if tp == from {
						q["topic"] = to
						questions[i] = q
					} else if strings.HasPrefix(tp, from+"/") {
						q["topic"] = to + tp[len(from):]
						questions[i] = q
					}
				}
			}
			bank["questions"] = toAnySlice(questions)
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

var validPrefix = regexp.MustCompile("^[A-Z][A-Z0-9]*$")
var entitySlugSeparators = regexp.MustCompile("[^a-z0-9]+")

func registrationIdentity(bank library.Record, key, name, requestedPrefix string) (string, string, error) {
	if strings.ContainsAny(name, "/:") {
		return "", "", errMsg("登记名称不能包含 / 或 :")
	}
	prefix := strings.ToUpper(strings.TrimSpace(requestedPrefix))
	if !validPrefix.MatchString(prefix) {
		return "", "", errMsg("题号前缀必须以字母开头，仅含英文字母和数字")
	}
	usedPrefixes := map[string]bool{"BG": true, "PI": true, "CT": true, "ALG": true}
	usedIDs := map[string]bool{}
	for _, entityKey := range []string{"projects", "experiences"} {
		for _, entry := range bank.Records(entityKey) {
			if key == entityKey && strings.EqualFold(name, entry.Str("name")) {
				return "", "", errMsg("同名项目或经历已登记")
			}
			usedPrefixes[strings.ToUpper(entry.Str("prefix"))] = true
			usedIDs[entry.Str("id")] = true
		}
	}
	if usedPrefixes[prefix] {
		return "", "", errMsg("题号前缀已被占用或为系统保留")
	}
	id := strings.Trim(entitySlugSeparators.ReplaceAllString(strings.ToLower(name), "-"), "-")
	if id == "" {
		id = strings.ToLower(prefix)
		if key == "experiences" {
			id = "exp-" + id
		}
	}
	for usedIDs[id] {
		id += "-" + strings.ToLower(prefix)
	}
	return id, prefix, nil
}

func (s *Server) handleCreateProject(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name       string `json:"name"`
		Prefix     string `json:"prefix"`
		TechStack  string `json:"techStack"`
		SourceRoot string `json:"sourceRoot"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "项目名称不能为空"})
		return
	}
	var id string
	_, err := s.store.MutateBank(func(bank library.Record) error {
		newID, prefix, err := registrationIdentity(bank, "projects", name, req.Prefix)
		if err != nil {
			return err
		}

		id = newID
		projects := bank.Records("projects")
		entry := library.Record{
			"id":          id,
			"name":        name,
			"prefix":      prefix,
			"source_root": strings.TrimSpace(req.SourceRoot),
		}
		if stack := library.TechStack(req.TechStack); len(stack) > 0 {
			entry["tech_stack"] = stack
		}
		projects = append(projects, entry)
		bank["projects"] = toAnySlice(projects)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibraryWithExtra(w, map[string]any{"createdId": id})
}

func (s *Server) handleCreateExperience(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name            string `json:"name"`
		Kind            string `json:"kind"`
		WorkspaceRoot   string
		Team            string
		Ownership       string
		TechStack       string
		Confidentiality string
		Company         string `json:"company"`
		Role            string `json:"role"`
		Period          string `json:"period"`
		Prefix          string `json:"prefix"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "经历名称不能为空"})
		return
	}
	if req.Confidentiality != "open" && req.Confidentiality != "strict" {
		req.Confidentiality = "sanitized"
	}
	kind := req.Kind
	if kind != "full_time" {
		kind = "internship"
	}
	var id string
	_, err := s.store.MutateBank(func(bank library.Record) error {
		newID, prefix, err := registrationIdentity(bank, "experiences", name, req.Prefix)
		if err != nil {
			return err
		}

		id = newID
		exps := bank.Records("experiences")
		entry := library.Record{
			"id": id, "name": name, "kind": kind, "prefix": prefix, "confidentiality": req.Confidentiality,
		}
		for key, value := range map[string]string{
			"company": req.Company, "team": req.Team, "role": req.Role, "period": req.Period,
			"workspace_root": req.WorkspaceRoot, "ownership": req.Ownership,
		} {
			if trimmed := strings.TrimSpace(value); trimmed != "" {
				entry[key] = trimmed
			}
		}
		if stack := library.TechStack(req.TechStack); len(stack) > 0 {
			entry["tech_stack"] = stack
		}
		exps = append(exps, entry)
		bank["experiences"] = toAnySlice(exps)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibraryWithExtra(w, map[string]any{"createdId": id})
}

var defaultPersonalInterviewCategories = []string{"日常实习", "暑期实习", "秋招", "春招", "社招"}

func resolvedPersonalCategories(bank library.Record) []string {
	if _, has := bank["personal_interview_categories"]; has {
		return dedupNonEmpty(bank.Strings("personal_interview_categories"))
	}
	cats := append([]string{}, defaultPersonalInterviewCategories...)
	for _, iv := range bank.Records("personal_interviews") {
		if c := strings.TrimSpace(iv.Str("category")); c != "" && !slices.Contains(cats, c) {
			cats = append(cats, c)
		}
	}
	return cats
}

func ensurePersonalCategoryRegistered(bank library.Record, category string) {
	c := strings.TrimSpace(category)
	if c == "" {
		return
	}
	cats := resolvedPersonalCategories(bank)
	if !slices.Contains(cats, c) {
		cats = append(cats, c)
		bank["personal_interview_categories"] = toStrAnySlice(cats)
	}
}

// Personal Interviews CRUD inside data/bank.json ("personal_interviews")
func (s *Server) handleUpsertPersonalInterview(w http.ResponseWriter, r *http.Request) {
	pathID := r.PathValue("id")
	var req struct {
		Company             *string          `json:"company"`
		Role                *string          `json:"role"`
		Round               *string          `json:"round"`
		Date                *string          `json:"date"`
		Category            *string          `json:"category"`
		Result              *string          `json:"result"`
		JDID                *string          `json:"jdId"`
		PreviousInterviewID *string          `json:"previousInterviewId"`
		Notes               *string          `json:"notes"`
		RawText             *string          `json:"rawText"`
		ProjectReviewStatus string           `json:"projectReviewStatus"`
		Items               []library.Record `json:"items"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	strVal := func(p *string) string {
		if p == nil {
			return ""
		}
		return strings.TrimSpace(*p)
	}
	company := strVal(req.Company)
	round := strVal(req.Round)
	if pathID == "" && company == "" && round == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写企业名称或面试轮次"})
		return
	}
	result := strVal(req.Result)
	if result == "" {
		result = "待结果"
	}
	var savedID string
	_, err := s.store.MutateBank(func(bank library.Record) error {
		list := bank.Records("personal_interviews")
		if pathID != "" {
			for i, rec := range list {
				if rec.Str("id") == pathID || rec.Str("source_name") == pathID {
					nextCompany := rec.Str("company")
					if req.Company != nil {
						nextCompany = strings.TrimSpace(*req.Company)
					}
					nextRound := rec.Str("round")
					if req.Round != nil {
						nextRound = strings.TrimSpace(*req.Round)
					}
					if (req.Company != nil || req.Round != nil) && nextCompany == "" && nextRound == "" {
						return errMsg("企业名称与面试轮次不能同时为空")
					}
					if req.Company != nil {
						rec["company"] = nextCompany
					}
					if req.Role != nil {
						rec["role"] = strings.TrimSpace(*req.Role)
					}
					if req.Round != nil {
						rec["round"] = nextRound
					}
					if req.Date != nil {
						rec["date"] = strings.TrimSpace(*req.Date)
					}
					if req.Category != nil {
						catVal := strings.TrimSpace(*req.Category)
						rec["category"] = catVal
						ensurePersonalCategoryRegistered(bank, catVal)
					}
					if req.Result != nil {
						rVal := strings.TrimSpace(*req.Result)
						if rVal == "" {
							rVal = "待结果"
						}
						rec["result"] = rVal
					}
					if req.Notes != nil {
						rec["notes"] = *req.Notes
					}
					if req.JDID != nil {
						rec["jd_id"] = strings.TrimSpace(*req.JDID)
					}
					if req.PreviousInterviewID != nil {
						prevID := strings.TrimSpace(*req.PreviousInterviewID)
						if prevID != "" {
							parent := findPersonalInterviewByID(list, prevID)
							if parent == nil {
								return errMsg("所选上一轮面试不存在")
							}
							if personalInterviewWouldCycle(list, rec.Str("id"), prevID) {
								return errMsg("不能形成循环串联，请选择更早的面试轮次")
							}
							if req.JDID == nil && strings.TrimSpace(rec.Str("jd_id")) == "" && strings.TrimSpace(parent.Str("jd_id")) != "" {
								rec["jd_id"] = strings.TrimSpace(parent.Str("jd_id"))
							}
							if req.Category == nil && strings.TrimSpace(rec.Str("category")) == "" && strings.TrimSpace(parent.Str("category")) != "" {
								rec["category"] = strings.TrimSpace(parent.Str("category"))
							}
						}
						rec["previous_interview_id"] = prevID
					}
					if req.RawText != nil {
						rec["raw_text"] = *req.RawText
					}
					if req.ProjectReviewStatus == "pending" || req.ProjectReviewStatus == "confirmed" {
						rec["project_review_status"] = req.ProjectReviewStatus
					}
					if req.Items != nil {
						normItems, allProj, allExp := normalizePersonalInterviewItems(bank, req.Items)
						rec["items"] = toAnySlice(normItems)
						rec["project_ids"] = toStrAnySlice(allProj)
						rec["experience_ids"] = toStrAnySlice(allExp)
					}
					list[i] = rec
					savedID = rec.Str("id")
					bank["personal_interviews"] = toAnySlice(list)
					reconcilePersonalSeenIn(bank, rec.StrFallback("source_name", rec.Str("name")))
					return nil
				}
			}
			return errMsg("个人面经不存在")
		}

		normItems, allProj, allExp := normalizePersonalInterviewItems(bank, req.Items)
		dateVal := strVal(req.Date)
		sourceName := strings.TrimSpace(strings.Join([]string{dateVal, company, round}, " "))
		if sourceName == "" {
			sourceName = "个人面经"
		}
		for _, existing := range list {
			if existing.StrFallback("source_name", existing.Str("name")) == sourceName {
				sourceName += " (" + strings.ToLower(quota.NewUUID()[:4]) + ")"
				break
			}
		}
		reviewStatus := "confirmed"
		if req.ProjectReviewStatus == "pending" {
			reviewStatus = "pending"
		}
		jdID := strVal(req.JDID)
		categoryVal := strVal(req.Category)
		prevID := strVal(req.PreviousInterviewID)
		if prevID != "" {
			parent := findPersonalInterviewByID(list, prevID)
			if parent == nil {
				return errMsg("所选上一轮面试不存在")
			}
			if jdID == "" && strings.TrimSpace(parent.Str("jd_id")) != "" {
				jdID = strings.TrimSpace(parent.Str("jd_id"))
			}
			if categoryVal == "" && strings.TrimSpace(parent.Str("category")) != "" {
				categoryVal = strings.TrimSpace(parent.Str("category"))
			}
		}
		ensurePersonalCategoryRegistered(bank, categoryVal)
		notesVal := ""
		if req.Notes != nil {
			notesVal = *req.Notes
		}
		rawVal := ""
		if req.RawText != nil {
			rawVal = *req.RawText
		}
		savedID = "PI-" + strings.ToLower(quota.NewUUID()[:8])
		newRec := library.Record{
			"id":                    savedID,
			"source_name":           sourceName,
			"company":               company,
			"role":                  strVal(req.Role),
			"round":                 round,
			"date":                  dateVal,
			"category":              categoryVal,
			"result":                result,
			"jd_id":                 jdID,
			"previous_interview_id": prevID,
			"project_ids":           toStrAnySlice(allProj),
			"experience_ids":        toStrAnySlice(allExp),
			"project_review_status": reviewStatus,
			"notes":                 notesVal,
			"raw_text":              rawVal,
			"created_at":            time.Now().Format(time.RFC3339),
			"items":                 toAnySlice(normItems),
		}
		list = append([]library.Record{newRec}, list...)
		bank["personal_interviews"] = toAnySlice(list)
		reconcilePersonalSeenIn(bank, sourceName)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibraryWithExtra(w, map[string]any{"savedId": savedID})
}

func (s *Server) handleUpdatePersonalInterviewCategories(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Categories []string `json:"categories"`
		Rename     *struct {
			From string `json:"from"`
			To   string `json:"to"`
		} `json:"rename"`
		Delete string `json:"delete"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		cats := resolvedPersonalCategories(bank)
		if req.Rename != nil {
			from := strings.TrimSpace(req.Rename.From)
			to := strings.TrimSpace(req.Rename.To)
			if from == "" || to == "" {
				return errMsg("分类名称不能为空")
			}
			if from != to {
				next := make([]string, 0, len(cats))
				for _, c := range cats {
					if c == from {
						if !slices.Contains(next, to) {
							next = append(next, to)
						}
					} else if !slices.Contains(next, c) {
						next = append(next, c)
					}
				}
				if !slices.Contains(next, to) {
					next = append(next, to)
				}
				cats = next
				list := bank.Records("personal_interviews")
				for i, rec := range list {
					if strings.TrimSpace(rec.Str("category")) == from {
						rec["category"] = to
						list[i] = rec
					}
				}
				bank["personal_interviews"] = toAnySlice(list)
			}
		} else if del := strings.TrimSpace(req.Delete); del != "" {
			next := make([]string, 0, len(cats))
			for _, c := range cats {
				if c != del {
					next = append(next, c)
				}
			}
			cats = next
			list := bank.Records("personal_interviews")
			for i, rec := range list {
				if strings.TrimSpace(rec.Str("category")) == del {
					rec["category"] = ""
					list[i] = rec
				}
			}
			bank["personal_interviews"] = toAnySlice(list)
		} else if req.Categories != nil {
			cats = dedupNonEmpty(req.Categories)
		}
		bank["personal_interview_categories"] = toStrAnySlice(cats)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleDeletePersonalInterview(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	_, err := s.store.MutateBank(func(bank library.Record) error {
		list := bank.Records("personal_interviews")
		var sourceName, deletedID, deletedParentID string
		next := make([]library.Record, 0, len(list))
		for _, rec := range list {
			if rec.Str("id") == id || rec.Str("source_name") == id {
				sourceName = rec.StrFallback("source_name", rec.Str("name"))
				deletedID = rec.Str("id")
				deletedParentID = strings.TrimSpace(rec.Str("previous_interview_id"))
				continue
			}
			next = append(next, rec)
		}
		if deletedID != "" {
			for i, rec := range next {
				if strings.TrimSpace(rec.Str("previous_interview_id")) == deletedID {
					rec["previous_interview_id"] = deletedParentID
					next[i] = rec
				}
			}
		}
		bank["personal_interviews"] = toAnySlice(next)
		if sourceName != "" {
			reconcilePersonalSeenIn(bank, sourceName)
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func findPersonalInterviewByID(list []library.Record, id string) library.Record {
	for _, rec := range list {
		if rec.Str("id") == id {
			return rec
		}
	}
	return nil
}

func personalInterviewWouldCycle(list []library.Record, selfID, prevID string) bool {
	if prevID == "" {
		return false
	}
	if prevID == selfID {
		return true
	}
	byID := make(map[string]library.Record, len(list))
	for _, rec := range list {
		byID[rec.Str("id")] = rec
	}
	visited := map[string]bool{selfID: true}
	cursor := prevID
	for cursor != "" {
		if visited[cursor] {
			return true
		}
		visited[cursor] = true
		rec, ok := byID[cursor]
		if !ok {
			break
		}
		cursor = strings.TrimSpace(rec.Str("previous_interview_id"))
	}
	return false
}
