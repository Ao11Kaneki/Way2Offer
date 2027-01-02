package httpapi

import (
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func todayQuizCountsBySection(sessions []library.Record, dayKey string, loc *time.Location) map[string]int {
	counts := map[string]int{"项目": 0, "八股": 0, "算法": 0, "实习/正职": 0}
	for _, sess := range sessions {
		if !interview.IsDailyQuizSession(sess) || interview.SessionQuizDay(sess, loc) != dayKey {
			continue
		}
		for _, ev := range sess.Records("events") {
			if ev.Str("section") == "追问" {
				continue
			}
			disp := ev.Str("disposition")
			if disp == "" || disp == "skipped" {
				continue
			}
			sec := ev.Str("section")
			if _, ok := counts[sec]; ok {
				counts[sec]++
			}
		}
	}
	return counts
}

func (s *Server) buildDailyQuizPayload(ws quota.WorkspaceData, now time.Time, loc *time.Location) (map[string]any, error) {
	bank, err := s.store.LoadBank()
	if err != nil {
		return nil, err
	}
	sessions, err := s.store.LoadSessions()
	if err != nil {
		return nil, err
	}
	dayKey := quota.DayKey(ws.CurrentDay.Time, loc)
	task := ws.DailyQuizTask()
	spec := quota.DefaultDailyQuizSpec()
	if task != nil && task.DailyQuiz != nil {
		spec = *task.DailyQuiz
	}

	var todaySess library.Record
	var extraSessions []library.Record
	primaryID := "quiz-" + dayKey
	for _, sess := range sessions {
		if !interview.IsDailyQuizSession(sess) || interview.SessionQuizDay(sess, loc) != dayKey {
			continue
		}
		if sess.Str("session_id") == primaryID || (sess.Str("mode") == "daily_quiz" && todaySess == nil) {
			todaySess = sess
		} else {
			extraSessions = append(extraSessions, sess)
		}
	}
	sort.Slice(extraSessions, func(i, j int) bool {
		return extraSessions[i].Str("created_at") > extraSessions[j].Str("created_at")
	})
	if extraSessions == nil {
		extraSessions = []library.Record{}
	}

	lcCache := s.store.LoadLeetCodeDescriptions()
	algoDescs := map[string]string{}
	collectAlgo := func(sess library.Record) {
		if sess == nil {
			return
		}
		for _, ev := range sess.Records("events") {
			if snap, ok := ev["reference_snapshot"].(map[string]any); ok {
				rec := library.Record(snap)
				slug := strings.TrimSpace(rec.StrFallback("slug", rec.Str("leetcode_slug")))
				if slug != "" && lcCache[slug] != "" {
					algoDescs[slug] = lcCache[slug]
				}
			}
		}
	}
	collectAlgo(todaySess)
	for _, es := range extraSessions {
		collectAlgo(es)
	}

	type entityOpt struct {
		ID   string `json:"id"`
		Name string `json:"name"`
	}
	var projects, experiences []entityOpt
	for _, p := range bank.Records("projects") {
		projects = append(projects, entityOpt{ID: p.Str("id"), Name: p.StrFallback("name", p.Str("id"))})
	}
	for _, e := range bank.Records("experiences") {
		experiences = append(experiences, entityOpt{ID: e.Str("id"), Name: e.StrFallback("name", e.Str("id"))})
	}
	if projects == nil {
		projects = []entityOpt{}
	}
	if experiences == nil {
		experiences = []entityOpt{}
	}

	return map[string]any{
		"dayKey":                dayKey,
		"defaultSpec":           quota.DefaultDailyQuizSpec(),
		"spec":                  spec,
		"enabled":               task != nil && task.IsLearningActive(),
		"configured":            task != nil,
		"taskId":                func() string { if task != nil { return task.ID }; return "" }(),
		"todaySession":          todaySess,
		"extraSessions":         extraSessions,
		"todayCountsBySection":  todayQuizCountsBySection(sessions, dayKey, loc),
		"analytics":             interview.BuildDailyQuizAnalytics(bank, sessions, spec, now, loc),
		"projects":              projects,
		"experiences":           experiences,
		"algorithmDescriptions": algoDescs,
	}, nil
}

func (s *Server) respondDailyQuiz(w http.ResponseWriter, r *http.Request, ws quota.WorkspaceData, now time.Time, loc *time.Location, extra map[string]any) {
	dq, err := s.buildDailyQuizPayload(ws, now, loc)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	res := map[string]any{
		"workspace": buildWorkspaceSnapshot(ws, now, loc),
		"dailyQuiz": dq,
		"revision":  strconv.FormatUint(s.events.CurrentRevision(), 10),
	}
	for k, v := range extra {
		res[k] = v
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleGetDailyQuizOverview(w http.ResponseWriter, r *http.Request) {
	now := time.Now()
	loc := clientLocation(r)
	ws, changed, err := s.mutateWorkspaceSyncedWithChanged(now, loc, nil)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if changed {
		s.events.Publish([]string{"tasks", "history"}, nil)
	}
	s.respondDailyQuiz(w, r, ws, now, loc, nil)
}

func (s *Server) handleUpdateDailyQuizConfig(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Enabled            bool                `json:"enabled"`
		CompletionRequired *bool               `json:"completionRequired"`
		Spec               quota.DailyQuizSpec `json:"spec"`
		CategoryID         *string             `json:"categoryId"`
		PhaseIDs           []string            `json:"phaseIds"`
		RegenerateToday    bool                `json:"regenerateToday"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	compReq := true
	if req.CompletionRequired != nil {
		compReq = *req.CompletionRequired
	}
	now := time.Now()
	loc := clientLocation(r)
	sessions, _ := s.store.LoadSessions()

	ws, _, err := s.mutateWorkspaceSyncedWithChanged(now, loc, func(ws *quota.WorkspaceData) error {
		if _, err := ws.ConfigureDailyQuiz(req.Spec, req.Enabled, compReq, req.CategoryID, req.PhaseIDs, now, loc); err != nil {
			return err
		}
		dayKey := quota.DayKey(ws.CurrentDay.Time, loc)
		ws.SyncDailyQuizProgress(todayQuizCountsBySection(sessions, dayKey, loc), loc)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	dayKey := quota.DayKey(ws.CurrentDay.Time, loc)
	primaryID := "quiz-" + dayKey
	if existing, lerr := s.store.LoadSession(primaryID); lerr == nil {
		answered := 0
		for _, ev := range existing.Records("events") {
			if ev.Str("disposition") != "" {
				answered++
			}
		}
		if answered == 0 || req.RegenerateToday {
			_ = s.store.DeleteSession(primaryID)
			s.notifyInterviewMutated()
		}
	}
	s.events.Publish([]string{"tasks", "history"}, nil)
	s.respondDailyQuiz(w, r, ws, now, loc, nil)
}
