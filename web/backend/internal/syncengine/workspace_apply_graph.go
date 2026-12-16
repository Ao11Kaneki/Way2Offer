package syncengine

import (
	"fmt"
	"sort"
	"strings"
)

func cleanEntityFields(merged map[string]any, preserve map[string]any) (map[string]any, int) {
	out := map[string]any{}
	order := 1 << 20
	for k, v := range merged {
		if k == "_order" {
			order = asInt(v, order)
			continue
		}
		if v == nil {
			continue
		}
		out[k] = v
	}
	for k, v := range preserve {
		if _, exists := out[k]; !exists && v != nil {
			out[k] = v
		}
	}
	return out, order
}

func asInt(v any, fallback int) int {
	switch x := v.(type) {
	case int:
		return x
	case int64:
		return int(x)
	case float64:
		return int(x)
	default:
		return fallback
	}
}

func findOrCreateGoalInCanon(canon map[string]any, gid string) (map[string]any, map[string]any) {
	if gid == "" {
		ws, ok := canon["workspace"].(map[string]any)
		if !ok {
			ws = map[string]any{}
			canon["workspace"] = ws
		}
		return nil, ws
	}
	goals, _ := canon["goals"].([]any)
	for _, item := range goals {
		if gm, ok := item.(map[string]any); ok && strings.EqualFold(fmt.Sprint(gm["id"]), gid) {
			ws, ok := gm["workspace"].(map[string]any)
			if !ok {
				ws = map[string]any{}
				gm["workspace"] = ws
			}
			return gm, ws
		}
	}
	ws := map[string]any{}
	gm := map[string]any{"id": gid, "title": "", "records": []any{}, "workspace": ws}
	canon["goals"] = append(goals, gm)
	return gm, ws
}

func upsertByID(arr []any, id string, obj map[string]any, order int, deleted bool) []any {
	idx := -1
	for i, item := range arr {
		if m, ok := item.(map[string]any); ok && strings.EqualFold(fmt.Sprint(m["id"]), id) {
			idx = i
			break
		}
	}
	if deleted {
		if idx >= 0 {
			return append(arr[:idx], arr[idx+1:]...)
		}
		return arr
	}
	if idx >= 0 {
		arr[idx] = obj
		if order >= 0 && order < len(arr) && order != idx {
			arr = append(arr[:idx], arr[idx+1:]...)
			if order >= len(arr) {
				arr = append(arr, obj)
			} else {
				arr = append(arr[:order], append([]any{obj}, arr[order:]...)...)
			}
		}
		return arr
	}
	if order >= 0 && order < len(arr) {
		return append(arr[:order], append([]any{obj}, arr[order:]...)...)
	}
	return append(arr, obj)
}

func applyEntityToCanonWorkspace(canon map[string]any, kind, gid, uid string, merged map[string]any, deleted bool) {
	gid = strings.ToLower(gid)
	parts := strings.Split(uid, "|")
	itemID := parts[len(parts)-1]
	if kind == "goal" {
		goals, _ := canon["goals"].([]any)
		if deleted {
			out := make([]any, 0, len(goals))
			for _, g := range goals {
				if gm, ok := g.(map[string]any); ok && !strings.EqualFold(fmt.Sprint(gm["id"]), gid) {
					out = append(out, g)
				}
			}
			canon["goals"] = out
			return
		}
		gm, _ := findOrCreateGoalInCanon(canon, gid)
		clean, _ := cleanEntityFields(merged, nil)
		for k, v := range clean {
			gm[k] = v
		}
		for _, opt := range []string{"completedAt"} {
			if v, has := merged[opt]; has && v == nil {
				delete(gm, opt)
			}
		}
		return
	}

	gm, ws := findOrCreateGoalInCanon(canon, gid)
	switch kind {
	case "goal_record":
		if gm == nil {
			return
		}
		recs, _ := gm["records"].([]any)
		clean, ord := cleanEntityFields(merged, nil)
		gm["records"] = upsertByID(recs, itemID, clean, ord, deleted)
	case "goal_state":
		for _, k := range []string{"currentDay", "activePhaseID"} {
			if v, ok := merged[k]; ok {
				if v == nil {
					delete(ws, k)
				} else {
					ws[k] = v
				}
			}
		}
	case "category":
		arr, _ := ws["categories"].([]any)
		clean, ord := cleanEntityFields(merged, nil)
		ws["categories"] = upsertByID(arr, itemID, clean, ord, deleted)
	case "goal_phase":
		arr, _ := ws["goalPhases"].([]any)
		clean, ord := cleanEntityFields(merged, nil)
		ws["goalPhases"] = upsertByID(arr, itemID, clean, ord, deleted)
	case "task":
		arr, _ := ws["tasks"].([]any)
		preserve := map[string]any{"completed": 0}
		for _, item := range arr {
			if m, ok := item.(map[string]any); ok && strings.EqualFold(fmt.Sprint(m["id"]), itemID) {
				if v, ok := m["completed"]; ok {
					preserve["completed"] = v
				}
				if v, ok := m["optionCompleted"]; ok {
					preserve["optionCompleted"] = v
				}
				break
			}
		}
		clean, ord := cleanEntityFields(merged, preserve)
		ws["tasks"] = upsertByID(arr, itemID, clean, ord, deleted)
	case "leave":
		arr, _ := ws["leaves"].([]any)
		clean, _ := cleanEntityFields(merged, nil)
		ws["leaves"] = upsertByID(arr, itemID, clean, -1, deleted)
	case "task_note":
		arr, _ := ws["taskNotes"].([]any)
		clean, _ := cleanEntityFields(merged, nil)
		ws["taskNotes"] = upsertByID(arr, itemID, clean, -1, deleted)
	case "task_lifecycle":
		arr, _ := ws["taskLifecycleRecords"].([]any)
		clean, _ := cleanEntityFields(merged, nil)
		ws["taskLifecycleRecords"] = upsertByID(arr, itemID, clean, -1, deleted)
	case "rest_day":
		applyRestDayInCanon(ws, itemID, deleted)
	case "history_day":
		hist, _ := ws["history"].(map[string]any)
		if hist == nil {
			hist = map[string]any{}
		}
		if deleted {
			delete(hist, itemID)
		} else if st, ok := merged["status"]; ok && st != nil {
			hist[itemID] = st
		}
		ws["history"] = hist
	case "day_record":
		drs, _ := ws["dayRecords"].(map[string]any)
		if drs == nil {
			drs = map[string]any{}
		}
		if deleted {
			delete(drs, itemID)
		} else {
			clean, _ := cleanEntityFields(merged, nil)
			drs[itemID] = clean
		}
		ws["dayRecords"] = drs
	case "task_work_conversion", "task_option_allocation":
		applyCompositeSliceInCanon(ws, kind, gid, uid, merged, deleted)
	}
}

func applyRestDayInCanon(ws map[string]any, day string, deleted bool) {
	raw, _ := ws["restDays"].([]any)
	set := map[string]bool{}
	for _, x := range raw {
		set[fmt.Sprint(x)] = true
	}
	if deleted {
		delete(set, day)
	} else {
		set[day] = true
	}
	days := make([]string, 0, len(set))
	for d := range set {
		days = append(days, d)
	}
	sort.Strings(days)
	out := make([]any, len(days))
	for i, d := range days {
		out[i] = d
	}
	ws["restDays"] = out
}

func applyCompositeSliceInCanon(ws map[string]any, kind, gid, uid string, merged map[string]any, deleted bool) {
	sliceKey := "taskWorkConversions"
	keyFn := func(m map[string]any) string {
		return fmt.Sprintf("%s|%s|%s|%s|%s|%s", gid, strings.ToLower(fmt.Sprint(m["taskID"])),
			fmt.Sprint(m["throughDay"]), fmt.Sprint(m["source"]), fmt.Sprint(m["unit"]), fmt.Sprint(m["countUnit"]))
	}
	if kind == "task_option_allocation" {
		sliceKey = "taskOptionAllocations"
		keyFn = func(m map[string]any) string {
			return fmt.Sprintf("%s|%s|%s|%s|%s", gid, strings.ToLower(fmt.Sprint(m["taskID"])),
				strings.ToLower(fmt.Sprint(m["optionID"])), fmt.Sprint(m["unit"]), fmt.Sprint(m["countUnit"]))
		}
	}
	arr, _ := ws[sliceKey].([]any)
	out := make([]any, 0, len(arr)+1)
	replaced := false
	for _, item := range arr {
		m, ok := item.(map[string]any)
		if ok && keyFn(m) == uid {
			if !deleted {
				clean, _ := cleanEntityFields(merged, nil)
				out = append(out, clean)
				replaced = true
			}
			continue
		}
		out = append(out, item)
	}
	if !deleted && !replaced {
		clean, _ := cleanEntityFields(merged, nil)
		out = append(out, clean)
	}
	ws[sliceKey] = out
}

func applyQuickNoteToCanon(canon map[string]any, uid string, merged map[string]any, deleted bool) {
	arr, _ := canon["notes"].([]any)
	clean, ord := cleanEntityFields(merged, nil)
	canon["notes"] = upsertByID(arr, uid, clean, ord, deleted)
}
