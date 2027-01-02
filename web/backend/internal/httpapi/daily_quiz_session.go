package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func (s *Server) handleStartDailyQuiz(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Extra       bool     `json:"extra"`
		QuestionIDs []string `json:"questionIds"`
		Title       string   `json:"title"`
	}
	decodeOptionalBody(r, &req)
	now := time.Now()
	loc := clientLocation(r)

	ws, wsChanged, err := s.mutateWorkspaceSyncedWithChanged(now, loc, func(ws *quota.WorkspaceData) error {
		t := ws.DailyQuizTask()
		if t == nil {
			_, err := ws.ConfigureDailyQuiz(quota.DefaultDailyQuizSpec(), true, true, nil, nil, now, loc)
			return err
		}
		if !t.IsLearningActive() {
			ws.ResumeLearning(t.ID, now, loc)
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if wsChanged {
		s.events.Publish([]string{"tasks", "history"}, nil)
	}

	dayKey := quota.DayKey(ws.CurrentDay.Time, loc)
	primaryID := "quiz-" + dayKey
	if !req.Extra && len(req.QuestionIDs) == 0 {
		if existing, lerr := s.store.LoadSession(primaryID); lerr == nil && len(existing.Records("events")) > 0 {
			s.respondDailyQuiz(w, r, ws, now, loc, map[string]any{"session": existing})
			return
		}
	}

	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	sessions, _ := s.store.LoadSessions()
	cfg, _ := s.store.LoadCoachConfig()
	role := cfg.StrFallback("default_role", "后端工程师")
	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	spec := quota.DefaultDailyQuizSpec()
	if t := ws.DailyQuizTask(); t != nil && t.DailyQuiz != nil {
		spec = *t.DailyQuiz
	}

	var plan interview.Plan
	mode := "daily_quiz"
	sessionID := primaryID

	if req.Extra || len(req.QuestionIDs) > 0 {
		kept := sessions[:0]
		for _, sess := range sessions {
			if sess.Str("mode") == "daily_quiz_extra" && sess.Str("status") == "active" && interview.SessionQuizDay(sess, loc) == dayKey {
				answered := false
				for _, ev := range sess.Records("events") {
					if ev.Str("section") != "追问" && ev.Str("disposition") != "" {
						answered = true
						break
					}
				}
				if !answered {
					_ = s.store.DeleteSession(sess.Str("session_id"))
					continue
				}
			}
			kept = append(kept, sess)
		}
		sessions = kept
	}

	if len(req.QuestionIDs) > 0 {
		mode = "daily_quiz_extra"
		sessionID = newSessionID("quiz", now)
		var items []string
		seen := map[string]bool{}
		for _, qid := range req.QuestionIDs {
			if !seen[qid] {
				if _, ok := qMap[qid]; ok {
					seen[qid] = true
					items = append(items, qid)
					if len(items) >= 15 {
						break
					}
				}
			}
		}
		t := strings.TrimSpace(req.Title)
		if t == "" {
			t = fmt.Sprintf("%s 薄弱专项小测 · %d 题", dayKey, len(items))
		}
		plan = interview.Plan{Title: t, Items: items, Reviews: items}
	} else {
		exclude := map[string]bool{}
		if req.Extra {
			mode = "daily_quiz_extra"
			sessionID = newSessionID("quiz", now)
			for _, sess := range sessions {
				if interview.IsDailyQuizSession(sess) && interview.SessionQuizDay(sess, loc) == dayKey {
					for _, ev := range sess.Records("events") {
						if qid := ev.Str("question_id"); qid != "" {
							exclude[qid] = true
						}
					}
				}
			}
		}
		res := interview.MakeDailyQuizPlan(bank, sessions, spec, now, loc, exclude)
		plan = res.Plan
		if req.Extra && len(plan.Items) == 0 && len(exclude) > 0 {
			res = interview.MakeDailyQuizPlan(bank, sessions, spec, now, loc, nil)
			plan = res.Plan
		}
		if req.Extra {
			plan.Title = fmt.Sprintf("%s 每日小测加练 · %d 题", dayKey, len(plan.Items))
		}
	}

	if len(plan.Items) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "题库中暂无已准备好答案的可测题目，请先向知识库/背诵题库添加题目"})
		return
	}
	events := make([]any, 0, len(plan.Items))
	for i, qid := range plan.Items {
		if q, ok := qMap[qid]; ok {
			events = append(events, map[string]any(buildQuestionEvent(i+1, q, now)))
		}
	}
	sess := library.Record{
		"record_version": float64(1),
		"session_id":     sessionID,
		"status":         "active",
		"created_at":     now.Format(time.RFC3339Nano),
		"role":           role,
		"quiz_day":       dayKey,
		"project_ids":    toStrAnySlice(spec.ProjectIDs),
		"experience_ids": toStrAnySlice(spec.ExperienceIDs),
		"sections":       toStrAnySlice(quota.DailyQuizSectionOrder),
		"mode":           mode,
		"plan": map[string]any{
			"title":   plan.Title,
			"items":   toStrAnySlice(plan.Items),
			"reviews": toStrAnySlice(plan.Reviews),
		},
		"events": events,
	}
	if err := s.store.SaveSession(sessionID, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.notifyInterviewMutated()
	s.respondDailyQuiz(w, r, ws, now, loc, map[string]any{"session": sess})
}

func (s *Server) handleAnswerDailyQuiz(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		EventID     string `json:"eventId"`
		Disposition string `json:"disposition"` // known | vague | unknown | answered | skipped
		AnswerText  string `json:"answerText"`
		GradeWithAI bool   `json:"gradeWithAI"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	sess, err := s.store.LoadSession(id)
	if err != nil || !interview.IsDailyQuizSession(sess) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "小测场次不存在"})
		return
	}
	events := sess.Records("events")
	idx := -1
	for i, ev := range events {
		if req.EventID != "" {
			if ev.Str("event_id") == req.EventID {
				idx = i
				break
			}
		} else if ev.Str("disposition") == "" {
			idx = i
			break
		}
	}
	if idx < 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未找到对应的待测题目"})
		return
	}
	now := time.Now()
	nowStr := now.Format(time.RFC3339Nano)
	ev := events[idx]
	delete(ev, "score")
	delete(ev, "feedback")
	delete(ev, "missed")
	delete(ev, "improved")
	delete(ev, "graded_at")

	switch req.Disposition {
	case "known":
		ev["disposition"] = "known"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
		ev["answer_text"] = ""
	case "vague":
		ev["disposition"] = "vague"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
		ev["answer_text"] = ""
	case "unknown":
		ev["disposition"] = "unknown"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
		ev["score"] = float64(0)
		ev["answer_text"] = ""
	case "skipped":
		ev["disposition"] = "skipped"
		ev["assessed_at"] = nowStr
		ev["answer_text"] = ""
	case "answered":
		ans := strings.TrimSpace(req.AnswerText)
		if ans == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请输入回答内容"})
			return
		}
		ev["disposition"] = "answered"
		ev["assessed_at"] = nowStr
		ev["answer_text"] = ans
		if req.GradeWithAI {
			prof, key, gerr := s.activeAIProfileAndKey()
			if gerr != nil {
				writeJSON(w, http.StatusBadRequest, map[string]any{"error": gerr.Error()})
				return
			}
			eid := ev.Str("event_id")
			payload, _ := json.Marshal([]map[string]any{{
				"event_id": eid, "title": ev.Str("title"), "section": ev.Str("section"),
				"answer_text": ans, "reference": ev["reference_snapshot"],
			}})
			raw, gerr := ai.Request(r.Context(), prof, key, interview.GradingSystemPrompt(), string(payload), 2)
			if gerr != nil {
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": "AI 评分失败：" + gerr.Error()})
				return
			}
			pkt, gerr := interview.ParseAndValidateGradePacket(raw, []string{eid})
			if gerr != nil {
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": gerr.Error()})
				return
			}
			g := pkt.Grades[0]
			ev["score"] = float64(g.Score)
			ev["feedback"] = g.Feedback
			ev["missed"] = toStrAnySlice(g.Missed)
			ev["improved"] = g.Improved
			ev["graded_at"] = nowStr
			ev["grading_rubric"] = interview.GradingRubricVersion
			ev["grading_model"] = prof.Model
		}
	default:
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "无效的自评选项"})
		return
	}

	events[idx] = ev
	allDone := len(events) > 0
	for _, item := range events {
		if item.Str("section") != "追问" && item.Str("disposition") == "" {
			allDone = false
			break
		}
	}
	sess["events"] = toAnySlice(events)
	if allDone {
		sess["status"] = "finished"
		if sess.Str("finished_at") == "" {
			sess["finished_at"] = nowStr
		}
	} else {
		sess["status"] = "active"
	}
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.notifyInterviewMutated()

	loc := clientLocation(r)
	allSessions, _ := s.store.LoadSessions()
	ws, _, err := s.mutateWorkspaceSyncedWithChanged(now, loc, func(ws *quota.WorkspaceData) error {
		dayKey := quota.DayKey(ws.CurrentDay.Time, loc)
		ws.SyncDailyQuizProgress(todayQuizCountsBySection(allSessions, dayKey, loc), loc)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.events.Publish([]string{"tasks", "history"}, nil)
	s.respondDailyQuiz(w, r, ws, now, loc, map[string]any{"session": sess})
}
