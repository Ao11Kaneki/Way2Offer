package syncengine

import (
	"fmt"
	"strings"
)

type entityRef struct {
	Kind   string
	GoalID string
	UID    string
	Fields map[string]any
}

func entKey(kind, uid string) string { return kind + "\x00" + uid }

func cloneFields(src map[string]any) map[string]any {
	out := make(map[string]any, len(src))
	for k, v := range src {
		out[k] = v
	}
	return out
}

func extractWorkspaceEntities(canon map[string]any) (map[string]entityRef, map[string]map[string]any) {
	ents := map[string]entityRef{}
	taskProg := map[string]map[string]any{} // goalID|taskID -> {completed, optionCompleted}

	if goals, ok := canon["goals"].([]any); ok && len(goals) > 0 {
		for idx, item := range goals {
			gm, ok := item.(map[string]any)
			if !ok {
				continue
			}
			gid := strings.ToLower(fmt.Sprint(gm["id"]))
			gf := map[string]any{"id": gid, "_order": idx}
			for _, k := range []string{"title", "createdAt", "completedAt"} {
				if v, ok := gm[k]; ok {
					gf[k] = v
				}
			}
			ents[entKey("goal", gid)] = entityRef{Kind: "goal", GoalID: gid, UID: gid, Fields: gf}
			if recs, ok := gm["records"].([]any); ok {
				for _, r := range recs {
					if rm, ok := r.(map[string]any); ok {
						rid := strings.ToLower(fmt.Sprint(rm["id"]))
						uid := gid + "|" + rid
						ents[entKey("goal_record", uid)] = entityRef{Kind: "goal_record", GoalID: gid, UID: uid, Fields: cloneFields(rm)}
					}
				}
			}
			if ws, ok := gm["workspace"].(map[string]any); ok {
				extractGoalWorkspaceEntities(gid, ws, ents, taskProg)
			}
		}
	} else if ws, ok := canon["workspace"].(map[string]any); ok {
		extractGoalWorkspaceEntities("", ws, ents, taskProg)
	}
	return ents, taskProg
}

func extractGoalWorkspaceEntities(gid string, ws map[string]any, ents map[string]entityRef, taskProg map[string]map[string]any) {
	gs := map[string]any{}
	if v, ok := ws["currentDay"]; ok {
		gs["currentDay"] = v
	}
	if v, ok := ws["activePhaseID"]; ok {
		gs["activePhaseID"] = v
	}
	ents[entKey("goal_state", gid)] = entityRef{Kind: "goal_state", GoalID: gid, UID: gid, Fields: gs}

	putSlice := func(key, kind string, ordered bool, skipProg bool) {
		arr, _ := ws[key].([]any)
		for idx, item := range arr {
			m, ok := item.(map[string]any)
			if !ok {
				continue
			}
			id := strings.ToLower(fmt.Sprint(m["id"]))
			uid := gid + "|" + id
			f := cloneFields(m)
			if ordered {
				f["_order"] = idx
			}
			if skipProg {
				tp := map[string]any{}
				if v, ok := f["completed"]; ok {
					tp["completed"] = v
					delete(f, "completed")
				}
				if v, ok := f["optionCompleted"]; ok {
					tp["optionCompleted"] = v
					delete(f, "optionCompleted")
				}
				taskProg[uid] = tp
			}
			ents[entKey(kind, uid)] = entityRef{Kind: kind, GoalID: gid, UID: uid, Fields: f}
		}
	}
	putSlice("categories", "category", true, false)
	putSlice("goalPhases", "goal_phase", true, false)
	putSlice("tasks", "task", true, true)
	putSlice("leaves", "leave", false, false)
	putSlice("taskNotes", "task_note", false, false)
	putSlice("taskLifecycleRecords", "task_lifecycle", false, false)

	if rds, ok := ws["restDays"].([]any); ok {
		for _, d := range rds {
			dk := fmt.Sprint(d)
			uid := gid + "|" + dk
			ents[entKey("rest_day", uid)] = entityRef{Kind: "rest_day", GoalID: gid, UID: uid, Fields: map[string]any{"day": dk}}
		}
	}
	if hist, ok := ws["history"].(map[string]any); ok {
		for dk, st := range hist {
			uid := gid + "|" + dk
			ents[entKey("history_day", uid)] = entityRef{Kind: "history_day", GoalID: gid, UID: uid, Fields: map[string]any{"day": dk, "status": st}}
		}
	}
	if drs, ok := ws["dayRecords"].(map[string]any); ok {
		for dk, raw := range drs {
			if m, ok := raw.(map[string]any); ok {
				uid := gid + "|" + dk
				ents[entKey("day_record", uid)] = entityRef{Kind: "day_record", GoalID: gid, UID: uid, Fields: cloneFields(m)}
			}
		}
	}
	if convs, ok := ws["taskWorkConversions"].([]any); ok {
		for _, item := range convs {
			if m, ok := item.(map[string]any); ok {
				uid := fmt.Sprintf("%s|%s|%s|%s|%s|%s", gid, strings.ToLower(fmt.Sprint(m["taskID"])),
					fmt.Sprint(m["throughDay"]), fmt.Sprint(m["source"]), fmt.Sprint(m["unit"]), fmt.Sprint(m["countUnit"]))
				ents[entKey("task_work_conversion", uid)] = entityRef{Kind: "task_work_conversion", GoalID: gid, UID: uid, Fields: cloneFields(m)}
			}
		}
	}
	if allocs, ok := ws["taskOptionAllocations"].([]any); ok {
		for _, item := range allocs {
			if m, ok := item.(map[string]any); ok {
				uid := fmt.Sprintf("%s|%s|%s|%s|%s", gid, strings.ToLower(fmt.Sprint(m["taskID"])),
					strings.ToLower(fmt.Sprint(m["optionID"])), fmt.Sprint(m["unit"]), fmt.Sprint(m["countUnit"]))
				ents[entKey("task_option_allocation", uid)] = entityRef{Kind: "task_option_allocation", GoalID: gid, UID: uid, Fields: cloneFields(m)}
			}
		}
	}
}

func extractQuickNoteEntities(canon map[string]any) map[string]entityRef {
	ents := map[string]entityRef{}
	arr, _ := canon["notes"].([]any)
	for idx, item := range arr {
		m, ok := item.(map[string]any)
		if !ok {
			continue
		}
		id := strings.ToLower(fmt.Sprint(m["id"]))
		f := cloneFields(m)
		f["_order"] = idx
		ents[entKey("quick_note", id)] = entityRef{Kind: "quick_note", UID: id, Fields: f}
	}
	return ents
}
