package httpapi

import (
	"encoding/json"
	"io"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncengine"
)

func (s *Server) handleAddPhase(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name     string  `json:"name"`
		Note     *string `json:"note"`
		Activate *bool   `json:"activate"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	activate := true
	if req.Activate != nil {
		activate = *req.Activate
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		prevName := ""
		if ap := ws.ActivePhase(); ap != nil {
			prevName = ap.Name
		}
		id := ws.AddPhase(req.Name, req.Note, activate, now, loc)
		if id == nil {
			return errMsg("阶段名称为空、重复或超长")
		}
		if ws.ActivePhaseID != nil && *ws.ActivePhaseID == *id {
			content := req.Name
			if prevName != "" {
				content = prevName + " → " + req.Name
			}
			ws.AppendPhaseRecord(quota.GoalRecordPhaseChanged, content, now)
		}
		return nil
	})
}

func (s *Server) handleUpdatePhase(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Name string  `json:"name"`
		Note *string `json:"note"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.UpdatePhase(id, req.Name, req.Note) {
			return errMsg("更新阶段失败")
		}
		return nil
	})
}

func (s *Server) handleActivatePhase(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		prevID, prevName := "", ""
		if ap := ws.ActivePhase(); ap != nil {
			prevID, prevName = ap.ID, ap.Name
		}
		if !ws.ActivatePhase(id, now, loc) {
			return errMsg("切换阶段失败")
		}
		if prevID != id {
			if ap := ws.ActivePhase(); ap != nil {
				content := ap.Name
				if prevName != "" {
					content = prevName + " → " + ap.Name
				}
				ws.AppendPhaseRecord(quota.GoalRecordPhaseChanged, content, now)
			}
		}
		return nil
	})
}

func (s *Server) handleEndPhase(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		name := ""
		for _, p := range ws.GoalPhases {
			if p.ID == id {
				name = p.Name
				break
			}
		}
		if !ws.EndPhase(id, now, loc) {
			return errMsg("结束阶段失败")
		}
		ws.AppendPhaseRecord(quota.GoalRecordPhaseEnded, name, now)
		return nil
	})
}

func (s *Server) handleReopenPhase(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ Activate bool `json:"activate"` }
	decodeOptionalBody(r, &req)
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.ReopenPhase(id, req.Activate, now, loc) {
			return errMsg("重启阶段失败")
		}
		return nil
	})
}

func (s *Server) handleDeletePhase(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.DeletePhase(id, now, loc) {
			return errMsg("删除阶段失败")
		}
		return nil
	})
}

func (s *Server) handleAddCategory(w http.ResponseWriter, r *http.Request) {
	var req struct{ Name string `json:"name"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if ws.AddCategory(req.Name) == nil {
			return errMsg("集合名称为空或已存在")
		}
		return nil
	})
}

func (s *Server) handleRenameCategory(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ Name string `json:"name"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.RenameCategory(id, req.Name) {
			return errMsg("重命名集合失败")
		}
		return nil
	})
}

func (s *Server) handleDeleteCategory(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.DeleteCategory(id) {
			return errMsg("删除集合失败")
		}
		return nil
	})
}

func (s *Server) handleAddTask(w http.ResponseWriter, r *http.Request) {
	var req quota.TaskDraft
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		_, err := ws.AddTask(req, now, loc)
		return err
	})
}

func (s *Server) handleUpdateTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Draft           quota.TaskDraft                 `json:"draft"`
		WorkConversions []quota.TaskWorkConversionInput `json:"workConversions,omitempty"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		return ws.UpdateTask(id, req.Draft, req.WorkConversions, now, loc)
	})
}

func (s *Server) handleDeleteTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		if !ws.DeleteTask(id, loc) {
			return errMsg("删除待办失败")
		}
		return nil
	})
}

type progressIntentReq struct {
	Value      int     `json:"value"`
	Delta      *int    `json:"delta,omitempty"`
	Intent     string  `json:"intent,omitempty"` // "add" | "set" | "complete" | "undo"
	OpID       string  `json:"opID,omitempty"`
	TargetOpID string  `json:"targetOpID,omitempty"`
	Completed  *bool   `json:"completed,omitempty"`
	OptionID   *string `json:"optionID,omitempty"`
	Day        string  `json:"day,omitempty"`
	TimeZone   string  `json:"timeZone,omitempty"`
}

func decodeOptionalBody(r *http.Request, dst any) {
	if r.Body == nil {
		return
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
	if err != nil || len(strings.TrimSpace(string(raw))) == 0 {
		return
	}
	_ = json.Unmarshal(raw, dst)
}

func resolveTaskOptionID(ws *quota.WorkspaceData, taskID string, explicit *string) string {
	if explicit != nil && strings.TrimSpace(*explicit) != "" {
		return strings.ToLower(strings.TrimSpace(*explicit))
	}
	for _, t := range ws.Tasks {
		if t.ID == taskID {
			if sel := t.SelectedOption(); sel != nil {
				return strings.ToLower(sel.ID)
			}
			break
		}
	}
	return ""
}

func (s *Server) respondTaskProgressIntent(
	w http.ResponseWriter,
	r *http.Request,
	taskID string,
	buildOp func(*quota.WorkspaceData) (syncengine.Operation, error),
	fallback func(*quota.WorkspaceData, *time.Location) error,
) {
	now := time.Now()
	loc := clientLocation(r)
	if !s.syncMgr.IsActive() {
		s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, l *time.Location) error {
			return fallback(ws, l)
		})
		return
	}
	// Resolve current workspace state and commit explicit intent atomically under store write lock.
	var commitErr error
	_ = s.store.WithWriteLock(func() error {
		raw, rerr := os.ReadFile(s.store.WorkspacePath())
		if rerr != nil {
			commitErr = rerr
			return nil
		}
		var curWS quota.WorkspaceData
		if err := json.Unmarshal(raw, &curWS); err != nil {
			commitErr = err
			return nil
		}
		curWS.AdoptLegacyGoal(now)
		if curWS.SelectedGoal() != nil {
			curWS.AdvanceDay(now, true, loc)
		}
		op, err := buildOp(&curWS)
		if err != nil {
			commitErr = err
			return nil
		}
		if op.GoalID == "" && curWS.SelectedGoalID != nil {
			op.GoalID = strings.ToLower(*curWS.SelectedGoalID)
		}
		if op.Day == "" {
			op.Day = quota.DayKey(curWS.CurrentDay.Time, loc)
		}
		if op.TimeZone == "" {
			op.TimeZone = loc.String()
		}
		if op.OpID == "" {
			op.OpID = "web-" + strings.ToLower(quota.NewUUID())
		}
		op.UID = strings.ToLower(taskID)
		_, commitErr = s.syncMgr.CommitTaskIntent(op)
		return nil
	})
	if commitErr != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": commitErr.Error()})
		return
	}
	updated, err := s.store.LoadWorkspace(now, loc)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	rev := s.events.Publish([]string{"tasks", "history"}, []string{taskID})
	writeJSON(w, http.StatusOK, map[string]any{
		"workspace": buildWorkspaceSnapshot(updated, now, loc),
		"revision":  strconv.FormatUint(rev, 10),
	})
}

func (s *Server) handleSetProgress(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req progressIntentReq
	if !decodeBody(w, r, &req) {
		return
	}
	switch req.Intent {
	case "add":
		delta := 0
		if req.Delta != nil {
			delta = *req.Delta
		}
		s.respondTaskProgressIntent(w, r, id, func(ws *quota.WorkspaceData) (syncengine.Operation, error) {
			return syncengine.Operation{
				OpID: req.OpID, Kind: syncengine.OpTaskProgressAdd, Delta: delta, OptionID: resolveTaskOptionID(ws, id, req.OptionID), Day: req.Day, TimeZone: req.TimeZone,
			}, nil
		}, func(ws *quota.WorkspaceData, loc *time.Location) error {
			for _, t := range ws.Tasks {
				if t.ID == id {
					if !ws.SetProgress(id, max(0, t.Completed+delta), req.OptionID, loc) {
						return errMsg("更新进度失败")
					}
					return nil
				}
			}
			return errMsg("未找到对应待办")
		})
	case "undo":
		s.respondTaskProgressIntent(w, r, id, func(_ *quota.WorkspaceData) (syncengine.Operation, error) {
			return syncengine.Operation{
				OpID: req.OpID, Kind: syncengine.OpTaskProgressUndo, TargetOpID: req.TargetOpID, Day: req.Day, TimeZone: req.TimeZone,
			}, nil
		}, func(ws *quota.WorkspaceData, loc *time.Location) error {
			if !ws.SetProgress(id, req.Value, req.OptionID, loc) {
				return errMsg("撤销进度失败")
			}
			return nil
		})
	case "complete":
		done := true
		if req.Completed != nil {
			done = *req.Completed
		}
		s.respondTaskProgressIntent(w, r, id, func(ws *quota.WorkspaceData) (syncengine.Operation, error) {
			optID := ""
			if done {
				optID = resolveTaskOptionID(ws, id, req.OptionID)
			}
			return syncengine.Operation{
				OpID: req.OpID, Kind: syncengine.OpTaskCompleteSet, Completed: &done, OptionID: optID, Day: req.Day, TimeZone: req.TimeZone,
			}, nil
		}, func(ws *quota.WorkspaceData, loc *time.Location) error {
			if !ws.SetComplete(id, done, loc) {
				return errMsg("更新完成状态失败")
			}
			return nil
		})
	default:
		v := req.Value
		s.respondTaskProgressIntent(w, r, id, func(ws *quota.WorkspaceData) (syncengine.Operation, error) {
			return syncengine.Operation{
				OpID: req.OpID, Kind: syncengine.OpTaskProgressSet, Value: &v, OptionID: resolveTaskOptionID(ws, id, req.OptionID), Day: req.Day, TimeZone: req.TimeZone,
			}, nil
		}, func(ws *quota.WorkspaceData, loc *time.Location) error {
			if !ws.SetProgress(id, req.Value, req.OptionID, loc) {
				return errMsg("更新进度失败")
			}
			return nil
		})
	}
}

func (s *Server) handleSetOptionProgress(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		OptionValues map[string]int `json:"optionValues"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		if !ws.SetOptionProgress(id, req.OptionValues, loc) {
			return errMsg("更新选项进度失败")
		}
		return nil
	})
}

func (s *Server) handleSelectTaskOption(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ OptionID string `json:"optionID"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.SelectTaskOption(id, req.OptionID) {
			return errMsg("切换选项失败")
		}
		return nil
	})
}

func (s *Server) handleToggleComplete(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req progressIntentReq
	decodeOptionalBody(r, &req)
	s.respondTaskProgressIntent(w, r, id, func(ws *quota.WorkspaceData) (syncengine.Operation, error) {
		wantDone := true
		if req.Completed != nil {
			wantDone = *req.Completed
		} else {
			for _, t := range ws.Tasks {
				if t.ID == id {
					wantDone = !t.IsDone()
					break
				}
			}
		}
		optID := ""
		if wantDone {
			optID = resolveTaskOptionID(ws, id, req.OptionID)
		}
		return syncengine.Operation{
			OpID: req.OpID, Kind: syncengine.OpTaskCompleteSet, Completed: &wantDone, OptionID: optID, Day: req.Day, TimeZone: req.TimeZone,
		}, nil
	}, func(ws *quota.WorkspaceData, loc *time.Location) error {
		if req.Completed != nil {
			if !ws.SetComplete(id, *req.Completed, loc) {
				return errMsg("切换完成状态失败")
			}
			return nil
		}
		if !ws.ToggleComplete(id, loc) {
			return errMsg("切换完成状态失败")
		}
		return nil
	})
}

func (s *Server) handleIncrementTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req progressIntentReq
	decodeOptionalBody(r, &req)
	s.respondTaskProgressIntent(w, r, id, func(ws *quota.WorkspaceData) (syncengine.Operation, error) {
		delta := 1
		if req.Delta != nil {
			delta = *req.Delta
		} else {
			for _, t := range ws.Tasks {
				if t.ID == id {
					delta = t.Unit.IncrementStep()
					break
				}
			}
		}
		return syncengine.Operation{
			OpID: req.OpID, Kind: syncengine.OpTaskProgressAdd, Delta: delta, OptionID: resolveTaskOptionID(ws, id, req.OptionID), Day: req.Day, TimeZone: req.TimeZone,
		}, nil
	}, func(ws *quota.WorkspaceData, loc *time.Location) error {
		if !ws.IncrementProgress(id, loc) {
			return errMsg("增加进度失败")
		}
		return nil
	})
}

func (s *Server) handleAdvanceTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ Amount int `json:"amount"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.AdvanceToNextDay(id, req.Amount, now, loc) {
			return errMsg("预付数量超过可用额度")
		}
		return nil
	})
}

func (s *Server) handleStopTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct{ State quota.TaskLearningState `json:"state"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.StopLearning(id, req.State, now, loc) {
			return errMsg("结束重复待办失败")
		}
		return nil
	})
}

func (s *Server) handleResumeTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		if !ws.ResumeLearning(id, now, loc) {
			return errMsg("恢复待办失败")
		}
		return nil
	})
}

func (s *Server) handleTaskNote(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Title   string `json:"title"`
		Content string `json:"content"`
		DayKey  string `json:"dayKey,omitempty"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		date := ws.CurrentDay.Time
		if req.DayKey != "" {
			if parsed, ok := quota.ParseDayKey(req.DayKey, loc); ok {
				date = parsed
			}
		}
		title := req.Title
		if title == "" {
			for _, t := range ws.Tasks {
				if t.ID == id {
					title = t.Title
					break
				}
			}
		}
		ws.SetNote(id, title, req.Content, date, now, loc)
		return nil
	})
}

func (s *Server) handleTaskAllocations(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Unit      quota.TaskUnit `json:"unit"`
		CountUnit *string        `json:"countUnit,omitempty"`
		Values    map[string]int `json:"values"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		ws.AdvanceDay(now, true, loc)
		if !ws.SetOptionAllocations(id, req.Unit, req.CountUnit, req.Values, loc) {
			return errMsg("分配数量无效或超过未归属累计")
		}
		return nil
	})
}

func (s *Server) handleConvertWorkUnits(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Conversions []quota.TaskWorkConversionInput `json:"conversions"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		return ws.ConvertWorkUnits(id, req.Conversions, now, loc)
	})
}

func (s *Server) handleReorderTasks(w http.ResponseWriter, r *http.Request) {
	var req struct{ OrderedIDs []string `json:"orderedIDs"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.ReorderTasks(req.OrderedIDs) {
			return errMsg("调整顺序失败")
		}
		return nil
	})
}

func (s *Server) handleReorderCategories(w http.ResponseWriter, r *http.Request) {
	var req struct{ OrderedIDs []string `json:"orderedIDs"` }
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.ReorderCategories(req.OrderedIDs) {
			return errMsg("调整集合顺序失败")
		}
		return nil
	})
}

func (s *Server) handleMergeTasks(w http.ResponseWriter, r *http.Request) {
	var req quota.TaskMergePlan
	if !decodeBody(w, r, &req) {
		return
	}
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, now time.Time, loc *time.Location) error {
		_, err := ws.MergeTasks(req, now, loc)
		return err
	})
}

func (s *Server) handleDeleteArchivedTask(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, loc *time.Location) error {
		if !ws.DeleteArchivedTask(id, loc) {
			return errMsg("删除归档待办失败")
		}
		return nil
	})
}

func (s *Server) handleDeleteLifecycleRecord(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	s.respondWorkspace(w, r, func(ws *quota.WorkspaceData, _ time.Time, _ *time.Location) error {
		if !ws.DeleteLifecycleRecord(id) {
			return errMsg("删除状态记录失败")
		}
		return nil
	})
}
