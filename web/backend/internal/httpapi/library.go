package httpapi

import (
	"net/http"
	"slices"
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

	return map[string]any{
		"bank":             bank,
		"groups":           library.Groups(bank),
		"projectDocs":      projDocs.Documents,
		"experienceDocs":   expDocs.Documents,
		"resumes":          resumes.Resumes,
		"codetopCompanies": library.DefaultCodeTopCompanies(),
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
	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleGetLibrary(w http.ResponseWriter, _ *http.Request) {
	s.respondLibrary(w)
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
	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	snap["createdId"] = createdID
	writeJSON(w, http.StatusOK, snap)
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

func (s *Server) handleUpdateOrder(w http.ResponseWriter, r *http.Request) {
	var req struct {
		GroupOrder    *[]string           `json:"groupOrder"`
		QuestionOrder map[string][]string `json:"questionOrder"`
		ResetGroup    string              `json:"resetGroup"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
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
	prefix := strings.ToUpper(strings.TrimSpace(req.Prefix))
	if prefix == "" {
		prefix = "PRJ"
	}
	id := "proj-" + strings.ToLower(quota.NewUUID()[:8])
	_, err := s.store.MutateBank(func(bank library.Record) error {
		projects := bank.Records("projects")
		projects = append(projects, library.Record{
			"id":          id,
			"name":        name,
			"prefix":      prefix,
			"tech_stack":  strings.TrimSpace(req.TechStack),
			"source_root": strings.TrimSpace(req.SourceRoot),
		})
		bank["projects"] = toAnySlice(projects)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleCreateExperience(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name    string `json:"name"`
		Kind    string `json:"kind"` // internship | full_time
		Company string `json:"company"`
		Role    string `json:"role"`
		Period  string `json:"period"`
		Prefix  string `json:"prefix"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "经历名称不能为空"})
		return
	}
	kind := req.Kind
	if kind != "full_time" {
		kind = "internship"
	}
	prefix := strings.ToUpper(strings.TrimSpace(req.Prefix))
	if prefix == "" {
		prefix = "EXP"
	}
	id := "exp-" + strings.ToLower(quota.NewUUID()[:8])
	_, err := s.store.MutateBank(func(bank library.Record) error {
		exps := bank.Records("experiences")
		exps = append(exps, library.Record{
			"id":      id,
			"name":    name,
			"kind":    kind,
			"company": strings.TrimSpace(req.Company),
			"role":    strings.TrimSpace(req.Role),
			"period":  strings.TrimSpace(req.Period),
			"prefix":  prefix,
		})
		bank["experiences"] = toAnySlice(exps)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

// Personal Interviews CRUD inside data/bank.json ("personal_interviews")
func (s *Server) handleUpsertPersonalInterview(w http.ResponseWriter, r *http.Request) {
	pathID := r.PathValue("id")
	var req struct {
		Company string           `json:"company"`
		Role    string           `json:"role"`
		Round   string           `json:"round"`
		Date    string           `json:"date"`
		Result  string           `json:"result"`
		Notes   string           `json:"notes"`
		RawText string           `json:"rawText"`
		Items   []library.Record `json:"items"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	company := strings.TrimSpace(req.Company)
	round := strings.TrimSpace(req.Round)
	if company == "" && round == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写企业名称或面试轮次"})
		return
	}
	result := strings.TrimSpace(req.Result)
	if result == "" {
		result = "待结果"
	}
	var savedID string
	_, err := s.store.MutateBank(func(bank library.Record) error {
		list := bank.Records("personal_interviews")
		sourceName := strings.TrimSpace(company + " " + round + " " + strings.TrimSpace(req.Date))
		if sourceName == "" {
			sourceName = "个人面经"
		}
		if pathID != "" {
			for i, rec := range list {
				if rec.Str("id") == pathID || rec.Str("source_name") == pathID {
					rec["company"] = company
					rec["role"] = strings.TrimSpace(req.Role)
					rec["round"] = round
					rec["date"] = strings.TrimSpace(req.Date)
					rec["result"] = result
					rec["notes"] = req.Notes
					if req.RawText != "" {
						rec["raw_text"] = req.RawText
					}
					if req.Items != nil {
						rec["items"] = toAnySlice(req.Items)
					}
					list[i] = rec
					savedID = rec.Str("id")
					bank["personal_interviews"] = toAnySlice(list)
					return nil
				}
			}
			return errMsg("个人面经不存在")
		}

		savedID = "pi-" + strings.ToLower(quota.NewUUID()[:8])
		newRec := library.Record{
			"id":          savedID,
			"source_name": sourceName,
			"company":     company,
			"role":        strings.TrimSpace(req.Role),
			"round":       round,
			"date":        strings.TrimSpace(req.Date),
			"result":      result,
			"notes":       req.Notes,
			"raw_text":    req.RawText,
			"created_at":  time.Now().Format(time.RFC3339),
			"items":       toAnySlice(req.Items),
		}
		list = append([]library.Record{newRec}, list...)
		bank["personal_interviews"] = toAnySlice(list)

		// Link personal_seen_in on referenced questions
		if len(req.Items) > 0 {
			qIDs := map[string]bool{}
			for _, it := range req.Items {
				if qid := it.Str("question_id"); qid != "" {
					qIDs[qid] = true
				}
			}
			questions := bank.Records("questions")
			for i, q := range questions {
				if qIDs[q.Str("id")] {
					pseen := q.Strings("personal_seen_in")
					if !slices.Contains(pseen, sourceName) {
						q["personal_seen_in"] = toStrAnySlice(append(pseen, sourceName))
					}
					seen := q.Strings("seen_in")
					if !slices.Contains(seen, sourceName) {
						q["seen_in"] = toStrAnySlice(append(seen, sourceName))
					}
					questions[i] = q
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
	snap, err := s.buildLibrarySnapshot()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	snap["savedId"] = savedID
	writeJSON(w, http.StatusOK, snap)
}

func (s *Server) handleDeletePersonalInterview(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	_, err := s.store.MutateBank(func(bank library.Record) error {
		list := bank.Records("personal_interviews")
		var sourceName string
		next := make([]library.Record, 0, len(list))
		for _, rec := range list {
			if rec.Str("id") == id || rec.Str("source_name") == id {
				sourceName = rec.StrFallback("source_name", rec.Str("name"))
				continue
			}
			next = append(next, rec)
		}
		bank["personal_interviews"] = toAnySlice(next)
		if sourceName != "" {
			questions := bank.Records("questions")
			for i, q := range questions {
				pseen := slices.DeleteFunc(q.Strings("personal_seen_in"), func(x string) bool { return x == sourceName })
				if len(pseen) == 0 {
					delete(q, "personal_seen_in")
				} else {
					q["personal_seen_in"] = toStrAnySlice(pseen)
				}
				seen := slices.DeleteFunc(q.Strings("seen_in"), func(x string) bool { return x == sourceName })
				q["seen_in"] = toStrAnySlice(seen)
				questions[i] = q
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
