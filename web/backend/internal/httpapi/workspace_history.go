package httpapi

import (
	"net/http"
	"strconv"
	"time"

	"way2offer-web/internal/domain/quota"
)

func (s *Server) handleAddLeave(w http.ResponseWriter, r *http.Request) {
	var req struct {
		StartDay     string `json:"startDay"`
		Days         int    `json:"days"`
		Reason       string `json:"reason"`
		CarryForward bool   `json:"carryForward"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		start, ok := quota.ParseDayKey(req.StartDay, loc)
		if !ok {
			return errMsg("开始日期格式无效")
		}
		if !ws.AddLeave(start, req.Days, req.Reason, req.CarryForward, loc) {
			return errMsg("请假日期与已有记录重叠或参数无效")
		}
		return nil
	})
}

func (s *Server) handleCancelLeaveDay(w http.ResponseWriter, r *http.Request) {
	var req struct{ DayKey string `json:"dayKey"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		day, ok := quota.ParseDayKey(req.DayKey, loc)
		if !ok || !ws.CancelLeaveOn(day, loc) {
			return errMsg("撤销该日请假失败")
		}
		return nil
	})
}

func (s *Server) handleCancelRemainingLeave(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.CancelRemainingLeave(id, now, loc) {
			return errMsg("撤销剩余请假失败")
		}
		return nil
	})
}

func (s *Server) handleTakeRestToday(w http.ResponseWriter, r *http.Request) {
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		if !ws.TakeRestOn(ws.CurrentDay.Time, loc) {
			return errMsg("今日无法标记休息")
		}
		return nil
	})
}

func (s *Server) handleDismissRestPrompt(w http.ResponseWriter, r *http.Request) {
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		ws.DismissRestPromptToday(loc)
		return nil
	})
}

func (s *Server) handleAddRest(w http.ResponseWriter, r *http.Request) {
	var req struct {
		StartDay string `json:"startDay"`
		Days     int    `json:"days"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		start, ok := quota.ParseDayKey(req.StartDay, loc)
		if !ok {
			return errMsg("开始日期格式无效")
		}
		if !ws.AddRest(start, req.Days, loc) {
			return errMsg("所选日期包含已有请假或休息记录")
		}
		return nil
	})
}

func (s *Server) handleCancelRestDay(w http.ResponseWriter, r *http.Request) {
	var req struct{ DayKey string `json:"dayKey"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		day, ok := quota.ParseDayKey(req.DayKey, loc)
		if !ok || !ws.CancelRestOn(day, loc) {
			return errMsg("撤销该日休息失败")
		}
		return nil
	})
}

func (s *Server) resolveGoalWorkspace(r *http.Request) (quota.WorkspaceData, *quota.WorkspaceData, bool, *time.Location, error) {
	now := time.Now()
	loc := clientLocation(r)
	data, err := s.store.LoadWorkspace(now, loc)
	if err != nil {
		return data, nil, false, loc, err
	}
	goalID := r.URL.Query().Get("goalId")
	if goalID == "" || (data.SelectedGoalID != nil && *data.SelectedGoalID == goalID) {
		canEdit := data.SelectedGoal() != nil && !data.SelectedGoal().IsComplete()
		return data, &data, canEdit, loc, nil
	}
	ws := data.WorkspaceForGoal(goalID)
	if ws == nil {
		return data, nil, false, loc, errMsg("目标不存在")
	}
	return data, ws, false, loc, nil
}

func (s *Server) handleHistoryDay(w http.ResponseWriter, r *http.Request) {
	_, ws, canEdit, loc, err := s.resolveGoalWorkspace(r)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	dayKey := r.URL.Query().Get("day")
	day, ok := quota.ParseDayKey(dayKey, loc)
	if !ok {
		day = ws.CurrentDay.Time
	}
	recorded := ws.RecordedLearningDay(day, loc)
	backfillTemplate := ws.LearningRecordOn(day, loc)
	writeJSON(w, http.StatusOK, map[string]any{
		"day":              recorded,
		"backfillTemplate": backfillTemplate,
		"leave":            ws.LeaveOn(day, loc),
		"isRest":           ws.IsRestDay(day, loc),
		"canEdit":          canEdit && day.Before(quota.StartOfDay(ws.CurrentDay.Time, loc)),
	})
}

func (s *Server) handleHistorySummary(w http.ResponseWriter, r *http.Request) {
	_, ws, canEdit, loc, err := s.resolveGoalWorkspace(r)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	period := quota.HistoryPeriod(r.URL.Query().Get("period"))
	if period != quota.PeriodWeek && period != quota.PeriodMonth && period != quota.PeriodYear {
		period = quota.PeriodWeek
	}
	anchor, ok := quota.ParseDayKey(r.URL.Query().Get("anchor"), loc)
	if !ok {
		anchor = ws.CurrentDay.Time
	}
	summary := ws.LearningSummary(period, anchor, loc)
	historyCopy := make(map[string]quota.DayStatus, len(ws.History))
	for k, v := range ws.History {
		historyCopy[k] = v
	}
	leaves := ws.Leaves
	if leaves == nil {
		leaves = []quota.LeaveRecord{}
	}
	restDays := ws.RestDays
	if restDays == nil {
		restDays = []string{}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"summary":       summary,
		"history":       historyCopy,
		"leaves":        leaves,
		"restDays":      restDays,
		"currentDayKey": quota.DayKey(ws.CurrentDay.Time, loc),
		"todayStatus":   ws.CurrentLearningRecord(loc).Status(),
		"canEdit":       canEdit,
	})
}

func (s *Server) handleBackfill(w http.ResponseWriter, r *http.Request) {
	var req struct {
		DayKey            string                    `json:"dayKey"`
		Rows              []quota.BackfillRowInput  `json:"rows"`
		Notes             []quota.BackfillNoteInput `json:"notes"`
		CreditLegacyCarry bool                      `json:"creditLegacyCarry"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	now := time.Now()
	loc := clientLocation(r)
	day, ok := quota.ParseDayKey(req.DayKey, loc)
	if !ok {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "日期格式无效"})
		return
	}
	data, err := s.mutateWorkspaceSynced(now, loc, func(ws *quota.WorkspaceData) error {
		if !ws.SaveSupplementRecord(day, req.Rows, req.Notes, req.CreditLegacyCarry, now, loc) {
			return errMsg("补记失败：仅支持过去日期，且完成量需在 0–1000000 之间")
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	rev := s.events.Publish([]string{"tasks", "history"}, nil)
	writeJSON(w, http.StatusOK, map[string]any{
		"workspace": buildWorkspaceSnapshot(data, now, loc),
		"day":       data.RecordedLearningDay(day, loc),
		"revision":  strconv.FormatUint(rev, 10),
	})
}

func (s *Server) handleDeleteHistoryRecord(w http.ResponseWriter, r *http.Request) {
	var req struct {
		DayKey string `json:"dayKey"`
		TaskID string `json:"taskID"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	now := time.Now()
	loc := clientLocation(r)
	day, ok := quota.ParseDayKey(req.DayKey, loc)
	if !ok {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "日期格式无效"})
		return
	}
	data, err := s.mutateWorkspaceSynced(now, loc, func(ws *quota.WorkspaceData) error {
		if !ws.DeleteLearningRecord(req.TaskID, day, now, loc) {
			return errMsg("删除该条历史记录失败")
		}
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	rev := s.events.Publish([]string{"tasks", "history"}, nil)
	writeJSON(w, http.StatusOK, map[string]any{
		"workspace": buildWorkspaceSnapshot(data, now, loc),
		"day":       data.RecordedLearningDay(day, loc),
		"revision":  strconv.FormatUint(rev, 10),
	})
}
