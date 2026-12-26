package syncengine

import (
	"encoding/json"
	"fmt"
	"strings"

	"way2offer-web/internal/domain/quota"
)

func findTaskInWorkspace(ws *quota.WorkspaceData, goalID, taskID string) (*[]quota.LearningTask, int, bool) {
	wantGoal := strings.ToLower(goalID)
	wantTask := strings.ToLower(taskID)

	// Check if wantGoal matches top-level selectedGoalID (or legacy no-goal workspace).
	selGoal := ""
	if ws.SelectedGoalID != nil {
		selGoal = strings.ToLower(*ws.SelectedGoalID)
	}
	if wantGoal == "" || selGoal == wantGoal || len(ws.Goals) == 0 {
		for i := range ws.Tasks {
			if strings.ToLower(ws.Tasks[i].ID) == wantTask {
				return &ws.Tasks, i, true
			}
		}
	}
	for gi := range ws.Goals {
		if strings.ToLower(ws.Goals[gi].ID) == wantGoal && ws.Goals[gi].Workspace != nil {
			tasks := &ws.Goals[gi].Workspace.Tasks
			for i := range *tasks {
				if strings.ToLower((*tasks)[i].ID) == wantTask {
					return tasks, i, true
				}
			}
		}
	}
	// Fallback scan if goalID omitted
	for i := range ws.Tasks {
		if strings.ToLower(ws.Tasks[i].ID) == wantTask {
			return &ws.Tasks, i, true
		}
	}
	return nil, -1, false
}

func normalizeLowerUUIDMap(in quota.UUIDIntMap) map[string]int {
	if len(in) == 0 {
		return nil
	}
	out := make(map[string]int, len(in))
	for k, v := range in {
		out[strings.ToLower(k)] = v
	}
	return out
}

func applyEvaluatedProgress(task *quota.LearningTask, completed int, optMap map[string]int) {
	if len(task.Options) == 0 || completed == 0 {
		task.Completed = completed
		task.OptionCompleted = nil
		return
	}
	if len(optMap) == 0 {
		task.ApplyCompleted(completed, nil)
		return
	}
	out := make(quota.UUIDIntMap, len(optMap))
	sum := 0
	for _, opt := range task.Options {
		if v := optMap[strings.ToLower(opt.ID)]; v > 0 {
			out[opt.ID] = v
			sum += v
		}
	}
	if len(out) == 0 {
		task.ApplyCompleted(completed, nil)
		return
	}
	if sum == completed {
		task.Completed = completed
		task.OptionCompleted = out
		return
	}
	task.Completed = sum
	task.OptionCompleted = out
	task.ApplyCompleted(completed, nil)
}

func applyTaskFields(task *quota.LearningTask, merged map[string]any) {
	if v, ok := merged["title"].(string); ok {
		task.Title = v
	}
	if v, ok := merged["target"]; ok {
		switch n := v.(type) {
		case float64:
			task.Target = int(n)
		case int:
			task.Target = n
		case json.Number:
			if i, err := n.Int64(); err == nil {
				task.Target = int(i)
			}
		}
	}
}

func stampLocalSeqOnPayload(p *walCommitPayload, deviceID string, seq uint64) {
	for i := range p.EntityRows {
		row := &p.EntityRows[i]
		switch row.Kind {
		case "task_progress":
			var l progressLedger
			if json.Unmarshal([]byte(row.FieldVersions), &l) == nil {
				l.stampSeq(deviceID, seq)
				if b, err := json.Marshal(l); err == nil {
					row.FieldVersions = string(b)
				}
			}
		default:
			var l recordLedger
			if json.Unmarshal([]byte(row.FieldVersions), &l) == nil {
				l.stampSeq(deviceID, seq)
				if b, err := json.Marshal(l); err == nil {
					row.FieldVersions = string(b)
				}
			}
		}
	}
	for i := range p.Tombstones {
		if p.Tombstones[i].DeleteVersion == fmt.Sprintf("%s:0", deviceID) {
			p.Tombstones[i].DeleteVersion = fmt.Sprintf("%s:%d", deviceID, seq)
		}
	}
}
