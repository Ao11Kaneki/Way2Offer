package httpapi

import (
	"encoding/json"
	"net/http"
	"strconv"
	"time"

	"way2offer-web/internal/domain/quota"
)

type GoalSummary struct {
	ID              string                      `json:"id"`
	Title           string                      `json:"title"`
	CreatedAt       quota.AppleTime             `json:"createdAt"`
	CompletedAt     *quota.AppleTime            `json:"completedAt,omitempty"`
	IsComplete      bool                        `json:"isComplete"`
	Records         []quota.GoalRecord          `json:"records"`
	StudiedDays     int                         `json:"studiedDays"`
	ActiveTaskCount int                         `json:"activeTaskCount"`
	ActivePhaseName string                      `json:"activePhaseName,omitempty"`
	Phases          []quota.GoalPhase           `json:"phases"`
	ActivePhaseID   *string                     `json:"activePhaseID,omitempty"`
	PhaseStats      map[string]quota.PhaseStats `json:"phaseStats"`
}

type TaskView struct {
	quota.LearningTask
	TotalTarget     int                       `json:"totalTarget"`
	TotalGoalTarget *int                      `json:"totalGoalTarget,omitempty"`
	Progress        float64                   `json:"progress"`
	IsDone          bool                      `json:"isDone"`
	GoalMet         bool                      `json:"goalMet"`
	IsRequired      bool                      `json:"isRequired"`
	IsActiveInPhase bool                      `json:"isActiveInPhase"`
	IsActionable    bool                      `json:"isActionable"`
	AdvanceLimit    int                       `json:"advanceLimit"`
	TodayNote       *quota.TaskNote           `json:"todayNote,omitempty"`
	AccumulatedWork quota.TaskAccumulatedWork `json:"accumulatedWork"`
}

type WorkspaceSnapshot struct {
	CurrentDayKey    string                      `json:"currentDayKey"`
	Language         string                      `json:"language"`
	SelectedGoalID   *string                     `json:"selectedGoalID,omitempty"`
	Goals            []GoalSummary               `json:"goals"`
	Categories       []quota.TaskCategory        `json:"categories"`
	Phases           []quota.GoalPhase           `json:"phases"`
	ActivePhaseID    *string                     `json:"activePhaseID,omitempty"`
	PhaseStats       map[string]quota.PhaseStats `json:"phaseStats"`
	Tasks            []TaskView                  `json:"tasks"`
	ArchivedTasks    []quota.LearningTask        `json:"archivedTasks"`
	LifecycleRecords []quota.TaskLifecycleRecord `json:"lifecycleRecords"`
	AllNotes         []quota.TaskNote            `json:"allNotes"`
	BaselineDone     int                         `json:"baselineDone"`
	BaselineTotal    int                         `json:"baselineTotal"`
	BaselineProgress float64                     `json:"baselineProgress"`
	TodayStatus      quota.DayStatus             `json:"todayStatus"`
	StatusCounts     quota.StatusCounts          `json:"statusCounts"`
	LearningPeriod   quota.LearningPeriod        `json:"learningPeriod"`
	TodayLeave           *quota.LeaveRecord          `json:"todayLeave,omitempty"`
	IsRestToday          bool                        `json:"isRestToday"`
	History              map[string]quota.DayStatus  `json:"history"`
	Leaves               []quota.LeaveRecord         `json:"leaves"`
	RestDays             []string                    `json:"restDays"`
	RestStreakDays       int                         `json:"restStreakDays"`
	ShouldOfferRestToday bool                        `json:"shouldOfferRestToday"`
}

func clientLocation(r *http.Request) *time.Location {
	tz := r.Header.Get("X-Client-TZ")
	if tz != "" {
		if loc, err := time.LoadLocation(tz); err == nil {
			return loc
		}
	}
	return time.Local
}

func buildWorkspaceSnapshot(w quota.WorkspaceData, now time.Time, loc *time.Location) WorkspaceSnapshot {
	goals := make([]GoalSummary, 0, len(w.Goals))
	for _, g := range w.Goals {
		ws := w.WorkspaceForGoal(g.ID)
		studied, activeTasks := 0, 0
		activePhaseName := ""
		var phases []quota.GoalPhase
		var activePhaseID *string
		pStats := make(map[string]quota.PhaseStats)
		if ws != nil {
			studied = ws.StudiedDayCount(loc)
			for _, t := range ws.Tasks {
				if t.IsLearningActive() {
					activeTasks++
				}
			}
			if ap := ws.ActivePhase(); ap != nil {
				activePhaseName = ap.Name
			}
			phases = ws.GoalPhases
			activePhaseID = ws.ActivePhaseID
			for _, p := range ws.GoalPhases {
				pStats[p.ID] = ws.PhaseStatsFor(p.ID, loc)
			}
		}
		if phases == nil {
			phases = []quota.GoalPhase{}
		}
		recs := g.Records
		if recs == nil {
			recs = []quota.GoalRecord{}
		}
		goals = append(goals, GoalSummary{
			ID: g.ID, Title: g.Title, CreatedAt: g.CreatedAt, CompletedAt: g.CompletedAt,
			IsComplete: g.IsComplete(), Records: recs, StudiedDays: studied,
			ActiveTaskCount: activeTasks, ActivePhaseName: activePhaseName,
			Phases: phases, ActivePhaseID: activePhaseID, PhaseStats: pStats,
		})
	}

	noteByTask := make(map[string]*quota.TaskNote)
	for i := range w.TaskNotes {
		if quota.SameDay(w.TaskNotes[i].Day.Time, w.CurrentDay.Time, loc) {
			n := w.TaskNotes[i]
			noteByTask[n.TaskID] = &n
		}
	}

	tasks := make([]TaskView, 0)
	archived := make([]quota.LearningTask, 0)
	for _, t := range w.Tasks {
		if !t.IsLearningActive() {
			archived = append(archived, t)
			continue
		}
		tasks = append(tasks, TaskView{
			LearningTask:    t,
			TotalTarget:     t.TotalTarget(),
			TotalGoalTarget: t.TotalGoalTarget(),
			Progress:        t.Progress(),
			IsDone:          t.IsDone(),
			GoalMet:         t.GoalMet(),
			IsRequired:      t.IsRequired(),
			IsActiveInPhase: w.IsTaskActiveInCurrentPhase(t),
			IsActionable:    t.IsActionable(w.CurrentDay.Time, loc),
			AdvanceLimit:    w.AdvanceLimit(t, now, loc),
			TodayNote:       noteByTask[t.ID],
			AccumulatedWork: w.AccumulatedWorkFor(t.ID, loc),
		})
	}

	base := w.Baseline(loc)
	done := 0
	for _, b := range base {
		if b.IsDone() {
			done++
		}
	}
	phaseStats := make(map[string]quota.PhaseStats, len(w.GoalPhases))
	for _, p := range w.GoalPhases {
		phaseStats[p.ID] = w.PhaseStatsFor(p.ID, loc)
	}
	var createdAt *time.Time
	if sg := w.SelectedGoal(); sg != nil {
		ct := sg.CreatedAt.Time
		createdAt = &ct
	}
	cats := w.Categories
	if cats == nil {
		cats = []quota.TaskCategory{}
	}
	phases := w.GoalPhases
	if phases == nil {
		phases = []quota.GoalPhase{}
	}
	lifecycles := w.TaskLifecycleRecords
	if lifecycles == nil {
		lifecycles = []quota.TaskLifecycleRecord{}
	}
	allNotes := w.TaskNotes
	if allNotes == nil {
		allNotes = []quota.TaskNote{}
	}
	historyCopy := make(map[string]quota.DayStatus, len(w.History))
	for k, v := range w.History {
		historyCopy[k] = v
	}
	leaves := w.Leaves
	if leaves == nil {
		leaves = []quota.LeaveRecord{}
	}
	restDays := w.RestDays
	if restDays == nil {
		restDays = []string{}
	}

	return WorkspaceSnapshot{
		CurrentDayKey:        quota.DayKey(w.CurrentDay.Time, loc),
		Language:             w.Language,
		SelectedGoalID:       w.SelectedGoalID,
		Goals:                goals,
		Categories:           cats,
		Phases:               phases,
		ActivePhaseID:        w.ActivePhaseID,
		PhaseStats:           phaseStats,
		Tasks:                tasks,
		ArchivedTasks:        archived,
		LifecycleRecords:     lifecycles,
		AllNotes:             allNotes,
		BaselineDone:         done,
		BaselineTotal:        len(base),
		BaselineProgress:     w.Progress(loc),
		TodayStatus:          w.CurrentLearningRecord(loc).Status(),
		StatusCounts:         w.StatusCounts(loc),
		LearningPeriod:       w.LearningPeriodFor(createdAt, loc),
		TodayLeave:           w.LeaveOn(w.CurrentDay.Time, loc),
		IsRestToday:          w.IsRestDay(w.CurrentDay.Time, loc),
		History:              historyCopy,
		Leaves:               leaves,
		RestDays:             restDays,
		RestStreakDays:       w.ConsecutiveQualifyingStudyDaysBeforeToday(loc),
		ShouldOfferRestToday: w.ShouldOfferRestToday(loc),
	}
}

func decodeBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2*1024*1024)).Decode(dst); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid request body"})
		return false
	}
	return true
}

func (s *Server) respondWorkspace(w http.ResponseWriter, r *http.Request, mutate func(*quota.WorkspaceData, time.Time, *time.Location) error) {
	now := time.Now()
	loc := clientLocation(r)
	var data quota.WorkspaceData
	var changed bool
	var err error
	if mutate == nil {
		data, changed, err = s.mutateWorkspaceSyncedWithChanged(now, loc, nil)
	} else {
		data, changed, err = s.mutateWorkspaceSyncedWithChanged(now, loc, func(ws *quota.WorkspaceData) error {
			return mutate(ws, now, loc)
		})
	}
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	rev := s.events.CurrentRevision()
	if mutate != nil || changed {
		rev = s.events.Publish([]string{"tasks", "history"}, nil)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"workspace": buildWorkspaceSnapshot(data, now, loc),
		"revision":  strconv.FormatUint(rev, 10),
	})
}

func (s *Server) handleGetWorkspace(w http.ResponseWriter, r *http.Request) {
	s.respondWorkspace(w, r, nil)
}

func (s *Server) handleAddGoal(w http.ResponseWriter, r *http.Request) {
	var req struct{ Title string `json:"title"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if ws.AddGoal(req.Title, now, loc) == nil {
			return errMsg("目标名称不能为空且不超过 120 字")
		}
		return nil
	})
}

func (s *Server) handleRenameGoal(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ Title string `json:"title"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.RenameGoal(id, req.Title) {
			return errMsg("重命名目标失败")
		}
		return nil
	})
}

func (s *Server) handleSelectGoal(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.SelectGoal(id, now, loc) {
			return errMsg("无法切换到该目标")
		}
		return nil
	})
}

func (s *Server) handleCompleteGoal(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.CompleteGoal(id, now, loc) {
			return errMsg("完成目标失败")
		}
		return nil
	})
}

func (s *Server) handleDeleteGoal(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.DeleteGoal(id, now, loc) {
			return errMsg("删除目标失败")
		}
		return nil
	})
}

func (s *Server) handleAddGoalNote(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ Content string `json:"content"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, _ *time.Location) error {
		if !ws.AddGoalNote(id, req.Content, now) {
			return errMsg("目标日志内容不能为空")
		}
		return nil
	})
}

func (s *Server) handleDeleteGoalNote(w http.ResponseWriter, r *http.Request) {
	id, recID := r.PathValue("id"), r.PathValue("recordId")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.DeleteGoalNote(id, recID) {
			return errMsg("删除目标日志失败")
		}
		return nil
	})
}

type simpleError string

func (e simpleError) Error() string { return string(e) }
func errMsg(s string) error         { return simpleError(s) }
