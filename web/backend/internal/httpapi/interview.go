package httpapi

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func newSessionID(prefix string, now time.Time) string {
	b := make([]byte, 3)
	_, _ = rand.Read(b)
	if prefix != "" {
		return fmt.Sprintf("%s-%s-%s", prefix, now.Format("20060102"), hex.EncodeToString(b))
	}
	return fmt.Sprintf("%s-%s", now.Format("2006-01-02-150405"), hex.EncodeToString(b))
}

func (s *Server) buildInterviewOverview(r *http.Request) (map[string]any, error) {
	loc := clientLocation(r)
	now := time.Now().In(loc)

	bank, err := s.store.LoadBank()
	if err != nil {
		return nil, err
	}
	cfg, err := s.store.LoadCoachConfig()
	if err != nil {
		return nil, err
	}
	plans, err := s.store.LoadPlans()
	if err != nil {
		return nil, err
	}
	sessions, err := s.store.LoadSessions()
	if err != nil {
		return nil, err
	}
	mems, err := s.store.LoadMemorizations()
	if err != nil {
		return nil, err
	}
	freeSessions, err := s.store.LoadFreeSessions()
	if err != nil {
		return nil, err
	}
	jds, err := s.store.LoadJobDescriptions()
	if err != nil {
		return nil, err
	}

	passScore, ok := cfg.Int("pass_score")
	if !ok || passScore <= 0 {
		passScore = 60
	}
	due := interview.DueQuestions(bank, sessions, now, loc)
	if due == nil {
		due = []interview.DueItem{}
	}
	weak := interview.WeakQuestions(bank, sessions, freeSessions, passScore)
	if weak == nil {
		weak = []interview.WeakItem{}
	}

	// Compute memorization progress by section (exact mirror of InterviewOverviewPanel)
	hist := interview.ComputeHistory(sessions)
	practiced := map[string]bool{}
	for qid, ph := range hist {
		if len(ph.Records) > 0 {
			practiced[qid] = true
		}
	}
	for _, m := range mems {
		for _, q := range m.Records("questions") {
			if id := q.Str("id"); id != "" {
				practiced[id] = true
			}
		}
	}
	memoIDs := bank.Strings("memorization_bank_ids")
	memoSet := map[string]bool{}
	for _, id := range memoIDs {
		memoSet[id] = true
	}
	useAll := len(memoSet) == 0
	type secProgress struct {
		Section   string `json:"section"`
		Practiced int    `json:"practiced"`
		Total     int    `json:"total"`
	}
	secTotals := map[string]*secProgress{
		"实习/正职": {Section: "实习/正职"},
		"项目":    {Section: "项目"},
		"八股":    {Section: "八股"},
		"算法":    {Section: "算法"},
	}
	totalScope, practicedScope := 0, 0
	for _, q := range bank.Records("questions") {
		id := q.Str("id")
		if !useAll && !memoSet[id] {
			continue
		}
		if strings.EqualFold(q.Str("status"), "deprecated") {
			continue
		}
		sec := q.Str("section")
		sp := secTotals[sec]
		if sp != nil {
			sp.Total++
			if practiced[id] {
				sp.Practiced++
			}
		}
		totalScope++
		if practiced[id] {
			practicedScope++
		}
	}
	sectionsList := []secProgress{*secTotals["实习/正职"], *secTotals["项目"], *secTotals["八股"], *secTotals["算法"]}

	return map[string]any{
		"config":          cfg,
		"plans":           plans,
		"sessions":        sessions,
		"memorizations":   mems,
		"freeSessions":    freeSessions,
		"jobDescriptions": jds,
		"due":             due,
		"weak":            weak,
		"progress": map[string]any{
			"usingMemorizationBank": !useAll,
			"practiced":             practicedScope,
			"total":                 totalScope,
			"sections":              sectionsList,
		},
	}, nil
}

func (s *Server) respondInterviewOverview(w http.ResponseWriter, r *http.Request, extra map[string]any) {
	ov, err := s.buildInterviewOverview(r)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	for k, v := range extra {
		ov[k] = v
	}
	writeJSON(w, http.StatusOK, ov)
}

func (s *Server) handleGetInterviewOverview(w http.ResponseWriter, r *http.Request) {
	s.respondInterviewOverview(w, r, nil)
}

func (s *Server) handleUpdateCoachConfig(w http.ResponseWriter, r *http.Request) {
	var patch library.Record
	if !decodeBody(w, r, &patch) {
		return
	}
	if _, err := s.store.SaveCoachConfig(patch); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}

// --- Job Descriptions ---

func (s *Server) upsertJobDescription(company, role, content string) (interview.JobDescription, error) {
	company = strings.TrimSpace(company)
	role = strings.TrimSpace(role)
	content = strings.TrimSpace(content)
	if r := []rune(content); len(r) > 20000 {
		content = string(r[:20000])
	}
	nowStr := time.Now().Format(time.RFC3339)
	var saved interview.JobDescription
	_, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		for i := range *list {
			if (*list)[i].Company == company && (*list)[i].Role == role && (*list)[i].Content == content {
				(*list)[i].UpdatedAt = nowStr
				saved = (*list)[i]
				return nil
			}
		}
		saved = interview.JobDescription{
			ID:        newSessionID("jd", time.Now()),
			Company:   company,
			Role:      role,
			Content:   content,
			CreatedAt: nowStr,
			UpdatedAt: nowStr,
		}
		*list = append([]interview.JobDescription{saved}, *list...)
		return nil
	})
	return saved, err
}

func (s *Server) handleCreateJD(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Company string `json:"company"`
		Role    string `json:"role"`
		Content string `json:"content"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Role) == "" || strings.TrimSpace(req.Content) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写目标岗位与 JD 正文"})
		return
	}
	saved, err := s.upsertJobDescription(req.Company, req.Role, req.Content)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"savedJdId": saved.ID})
}

func (s *Server) handleUpdateJD(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Company string `json:"company"`
		Role    string `json:"role"`
		Content string `json:"content"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	nowStr := time.Now().Format(time.RFC3339)
	if _, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		for i := range *list {
			if (*list)[i].ID == id {
				(*list)[i].Company = strings.TrimSpace(req.Company)
				(*list)[i].Role = strings.TrimSpace(req.Role)
				(*list)[i].Content = strings.TrimSpace(req.Content)
				(*list)[i].UpdatedAt = nowStr
				return nil
			}
		}
		return errMsg("岗位 JD 不存在")
	}); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}

func (s *Server) handleDeleteJD(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if _, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		*list = slices.DeleteFunc(*list, func(x interview.JobDescription) bool { return x.ID == id })
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}

func (s *Server) handleDeletePlan(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeletePlan(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}

// --- Bank Interview Sessions ---

func buildQuestionEvent(index int, q library.Record, now time.Time) library.Record {
	return library.Record{
		"event_id":           fmt.Sprintf("Q%03d", index),
		"question_id":        q.Str("id"),
		"title":              q.Str("title"),
		"section":            q.Str("section"),
		"topic":              q.StrFallback("topic", "未分类"),
		"project_id":         q.Str("project_id"),
		"asked_at":           now.Format(time.RFC3339Nano),
		"reference_snapshot": map[string]any(q.Clone()),
		"disposition":        "",
		"answer_text":        "",
	}
}

func (s *Server) handleStartBankSession(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Role           string   `json:"role"`
		Mode           string   `json:"mode"` // "daily" | "plan" | "review"
		PlanID         string   `json:"planId"`
		CustomItems    []string `json:"customItems"`
		Sections       []string `json:"sections"`
		ProjectIDs     []string `json:"projectIds"`
		ExperienceIDs  []string `json:"experienceIds"`
		Total          int      `json:"total"`
		ReviewLimit    int      `json:"reviewLimit"`
		PracticalRatio *float64 `json:"practicalRatio"`
		SavePlan       bool     `json:"savePlan"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	loc := clientLocation(r)
	now := time.Now().In(loc)
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	sessions, _ := s.store.LoadSessions()
	cfg, _ := s.store.LoadCoachConfig()
	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = cfg.StrFallback("default_role", "后端工程师")
	}

	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	var plan interview.Plan
	mode := req.Mode
	if mode == "" {
		mode = "daily"
	}

	if len(req.CustomItems) > 0 {
		var valid []string
		for _, id := range req.CustomItems {
			if _, ok := qMap[id]; ok {
				valid = append(valid, id)
			}
		}
		plan = interview.Plan{
			Title:   fmt.Sprintf("%s 专项复习 · %d 题", now.Format("2006-01-02"), len(valid)),
			Items:   valid,
			Reviews: valid,
		}
		mode = "plan"
	} else if req.PlanID != "" {
		plans, _ := s.store.LoadPlans()
		for _, p := range plans {
			if p.ID == req.PlanID {
				plan = p
				mode = "plan"
				break
			}
		}
	}

	if len(plan.Items) == 0 {
		ratio := 0.5
		if req.PracticalRatio != nil {
			ratio = *req.PracticalRatio
		}
		total := req.Total
		if total <= 0 {
			if v, ok := cfg.Int("questions_per_session"); ok && v > 0 {
				total = v
			} else {
				total = 24
			}
		}
		plan = interview.MakePlan(bank, sessions, interview.PlanOptions{
			Role:              role,
			Sections:          req.Sections,
			ProjectIDs:        req.ProjectIDs,
			ExperienceIDs:     req.ExperienceIDs,
			Total:             total,
			ReviewLimit:       req.ReviewLimit,
			PracticalRatio:    ratio,
			IncludeAlgorithms: false,
			AllowRecycle:      true,
		}, now, loc)
	}
	if len(plan.Items) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "当前筛选条件下没有可用的已准备题目，请先补充题目答案或放宽范围"})
		return
	}

	sessionID := newSessionID("", now)
	if req.SavePlan || (mode == "daily" && req.PlanID == "") {
		_ = s.store.SavePlan(sessionID, plan)
	}

	firstQ := qMap[plan.Items[0]]
	firstEvent := buildQuestionEvent(1, firstQ, now)
	sess := library.Record{
		"record_version": float64(1),
		"session_id":     sessionID,
		"status":         "active",
		"created_at":     now.Format(time.RFC3339Nano),
		"role":           role,
		"project_ids":    toStrAnySlice(req.ProjectIDs),
		"experience_ids": toStrAnySlice(req.ExperienceIDs),
		"sections":       toStrAnySlice(req.Sections),
		"mode":           mode,
		"plan": map[string]any{
			"title":   plan.Title,
			"items":   toStrAnySlice(plan.Items),
			"reviews": toStrAnySlice(plan.Reviews),
		},
		"events": []any{map[string]any(firstEvent)},
	}
	if err := s.store.SaveSession(sessionID, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"sessionId": sessionID, "session": sess})
}

func (s *Server) handleAnswerBankSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Disposition string `json:"disposition"` // answered | known | unknown | skipped
		AnswerText  string `json:"answerText"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	events := sess.Records("events")
	idx := -1
	for i, ev := range events {
		if ev.Str("disposition") == "" {
			idx = i
			break
		}
	}
	if idx < 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "当前没有待回答的题目"})
		return
	}
	nowStr := time.Now().Format(time.RFC3339Nano)
	ev := events[idx]
	switch req.Disposition {
	case "known":
		ev["disposition"] = "known"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
	case "unknown":
		ev["disposition"] = "unknown"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
		ev["score"] = float64(0)
	case "skipped":
		ev["disposition"] = "skipped"
	default:
		if strings.TrimSpace(req.AnswerText) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请输入回答内容"})
			return
		}
		ev["disposition"] = "answered"
		ev["answer_text"] = strings.TrimSpace(req.AnswerText)
	}
	events[idx] = ev
	sess["events"] = toAnySlice(events)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"session": sess})
}

func (s *Server) handleNextBankQuestion(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	events := sess.Records("events")
	for _, ev := range events {
		if ev.Str("disposition") == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请先回答或跳过当前题目"})
			return
		}
	}
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	asked := map[string]bool{}
	for _, ev := range events {
		if qid := ev.Str("question_id"); qid != "" {
			asked[qid] = true
		}
	}

	var nextQ library.Record
	if planMap, ok := sess["plan"].(map[string]any); ok {
		planRec := library.Record(planMap)
		for _, qid := range planRec.Strings("items") {
			if !asked[qid] {
				if q, ok := qMap[qid]; ok {
					nextQ = q
					break
				}
			}
		}
	}
	if nextQ == nil {
		allSessions, _ := s.store.LoadSessions()
		if q, ok := interview.NextUnplannedQuestion(bank, allSessions, sess); ok {
			nextQ = q
		}
	}
	if nextQ == nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "本场已无更多未提问题目，请结束并评分"})
		return
	}

	ev := buildQuestionEvent(len(events)+1, nextQ, time.Now())
	events = append(events, ev)
	sess["events"] = toAnySlice(events)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"session": sess})
}

func (s *Server) handleAddBankFollowup(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Question        string `json:"question"`
		ReferenceAnswer string `json:"referenceAnswer"`
		ParentQuestion  string `json:"parentQuestionId"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Question) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "追问内容不能为空"})
		return
	}
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	events := sess.Records("events")
	now := time.Now()
	ev := library.Record{
		"event_id":           fmt.Sprintf("Q%03d", len(events)+1),
		"question_id":        "",
		"parent_question_id": req.ParentQuestion,
		"title":              strings.TrimSpace(req.Question),
		"section":            "追问",
		"topic":              "追问",
		"asked_at":           now.Format(time.RFC3339Nano),
		"reference_answer":   req.ReferenceAnswer,
		"disposition":        "",
		"answer_text":        "",
	}
	events = append(events, ev)
	sess["events"] = toAnySlice(events)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"session": sess})
}

func (s *Server) handleFinishBankSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		GradeWithAI bool `json:"gradeWithAI"`
	}
	_ = decodeBody(w, r, &req)
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	events := sess.Records("events")
	// Drop trailing unanswered pending event if user clicks finish directly
	if len(events) > 0 && events[len(events)-1].Str("disposition") == "" {
		events = events[:len(events)-1]
	}

	if req.GradeWithAI {
		var toGrade []map[string]any
		var expectedIDs []string
		reviewSet := map[string]bool{}
		if pm, ok := sess["plan"].(map[string]any); ok {
			for _, rid := range library.Record(pm).Strings("reviews") {
				reviewSet[rid] = true
			}
		}
		for _, ev := range events {
			if ev.Str("disposition") == "answered" {
				if _, hasScore := ev.Int("score"); !hasScore {
					eid := ev.Str("event_id")
					expectedIDs = append(expectedIDs, eid)
					item := map[string]any{
						"event_id":    eid,
						"title":       ev.Str("title"),
						"section":     ev.Str("section"),
						"answer_text": ev.Str("answer_text"),
						"is_review":   reviewSet[ev.Str("question_id")],
						"reference":   ev["reference_snapshot"],
					}
					if ra := ev.Str("reference_answer"); ra != "" {
						item["reference_answer"] = ra
					}
					toGrade = append(toGrade, item)
				}
			}
		}

		if len(expectedIDs) > 0 {
			prof, key, err := s.activeAIProfileAndKey()
			if err != nil {
				writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
				return
			}
			payloadBytes, _ := json.Marshal(toGrade)
			raw, err := ai.Request(r.Context(), prof, key, interview.GradingSystemPrompt(), string(payloadBytes), 2)
			if err != nil {
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": "AI 评分请求失败：" + err.Error()})
				return
			}
			pkt, err := interview.ParseAndValidateGradePacket(raw, expectedIDs)
			if err != nil {
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
				return
			}
			gradeMap := map[string]interview.EventGrade{}
			for _, g := range pkt.Grades {
				gradeMap[g.EventID] = g
			}
			gradedAt := time.Now().Format(time.RFC3339Nano)
			for i, ev := range events {
				if g, ok := gradeMap[ev.Str("event_id")]; ok {
					ev["score"] = float64(g.Score)
					ev["feedback"] = g.Feedback
					ev["missed"] = toStrAnySlice(g.Missed)
					ev["improved"] = g.Improved
					ev["graded_at"] = gradedAt
					ev["grading_rubric"] = interview.GradingRubricVersion
					ev["grading_model"] = prof.Model
					events[i] = ev
				}
			}
			if strings.TrimSpace(pkt.Summary) != "" {
				sess["summary"] = strings.TrimSpace(pkt.Summary)
			}
		}
	}

	sess["events"] = toAnySlice(events)
	sess["status"] = "finished"
	sess["finished_at"] = time.Now().Format(time.RFC3339Nano)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"session": sess})
}

func (s *Server) handleDeleteBankSession(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeleteSession(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}

// --- Direct Memorization Lists ---

func (s *Server) handleCreateMemorization(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Role           string   `json:"role"`
		PlanID         string   `json:"planId"`
		Sections       []string `json:"sections"`
		ProjectIDs     []string `json:"projectIds"`
		ExperienceIDs  []string `json:"experienceIds"`
		Total          int      `json:"total"`
		ReviewLimit    int      `json:"reviewLimit"`
		PracticalRatio *float64 `json:"practicalRatio"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	loc := clientLocation(r)
	now := time.Now().In(loc)
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	sessions, _ := s.store.LoadSessions()
	existingMems, _ := s.store.LoadMemorizations()
	cfg, _ := s.store.LoadCoachConfig()
	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = cfg.StrFallback("default_role", "后端工程师")
	}

	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	var plan interview.Plan
	if req.PlanID != "" {
		plans, _ := s.store.LoadPlans()
		for _, p := range plans {
			if p.ID == req.PlanID {
				plan = p
				break
			}
		}
	}
	if len(plan.Items) == 0 {
		avoid := map[string]bool{}
		for _, m := range existingMems {
			for _, q := range m.Records("questions") {
				avoid[q.Str("id")] = true
			}
		}
		ratio := 0.5
		if req.PracticalRatio != nil {
			ratio = *req.PracticalRatio
		}
		total := req.Total
		if total <= 0 {
			total = 24
		}
		plan = interview.MakePlan(bank, sessions, interview.PlanOptions{
			Role:              role,
			Sections:          req.Sections,
			ProjectIDs:        req.ProjectIDs,
			ExperienceIDs:     req.ExperienceIDs,
			Total:             total,
			ReviewLimit:       req.ReviewLimit,
			PracticalRatio:    ratio,
			IncludeAlgorithms: true,
			AllowRecycle:      true,
			AvoidIDs:          avoid,
		}, now, loc)
	}

	var qSnaps []library.Record
	for _, id := range plan.Items {
		if q, ok := qMap[id]; ok {
			qSnaps = append(qSnaps, q.Clone())
		}
	}
	if len(qSnaps) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "没有符合条件的背诵题目"})
		return
	}

	memID := newSessionID("", now)
	rec := library.Record{
		"record_version":  float64(1),
		"memorization_id": memID,
		"day":             quota.DayKey(now, loc),
		"created_at":      now.Format(time.RFC3339Nano),
		"role":            role,
		"projects":        toStrAnySlice(req.ProjectIDs),
		"experiences":     toStrAnySlice(req.ExperienceIDs),
		"sections":        toStrAnySlice(req.Sections),
		"total":           float64(len(qSnaps)),
		"review_limit":    float64(req.ReviewLimit),
		"plan_id":         req.PlanID,
		"reviews":         toStrAnySlice(plan.Reviews),
		"questions":       toAnySlice(qSnaps),
	}
	if err := s.store.SaveMemorization(memID, rec); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, map[string]any{"memorizationId": memID})
}

func (s *Server) handleDeleteMemorization(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeleteMemorization(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}
