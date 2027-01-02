package syncproto

import "fmt"

func canonicalizeGoalWorkspace(m FieldManifest, path string, ws map[string]any) (map[string]any, error) {
	out := make(map[string]any, len(ws))
	for k, v := range ws {
		out[k] = v
	}
	if v, exists := out["currentDay"]; exists {
		c, err := toUTCMillisFromAppleOrISO(v)
		if err != nil {
			return nil, fmt.Errorf("%s.currentDay: %w", path, err)
		}
		out["currentDay"] = c
	}
	if v, exists := out["activePhaseID"]; exists {
		out["activePhaseID"] = normUUIDPtr(v)
	}
	if v, exists := out["restDays"]; exists {
		out["restDays"] = sortStringList(v, false)
	}
	if err := canonicalizeList(m, out, "categories", "TaskCategory", path, func(obj map[string]any, _ string) error {
		if s, ok := obj["id"].(string); ok {
			obj["id"] = normUUID(s)
		}
		return nil
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, out, "tasks", "LearningTask", path, func(obj map[string]any, p string) error {
		return canonicalizeTask(m, obj, p)
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, out, "leaves", "LeaveRecord", path, func(obj map[string]any, _ string) error {
		if s, ok := obj["id"].(string); ok {
			obj["id"] = normUUID(s)
		}
		if v, exists := obj["start"]; exists {
			var err error
			if obj["start"], err = toUTCMillisFromAppleOrISO(v); err != nil {
				return err
			}
		}
		return nil
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeDayRecords(m, out, path); err != nil {
		return nil, err
	}
	if err := canonicalizeWorkspaceExtras(m, out, path); err != nil {
		return nil, err
	}
	return out, nil
}

func canonicalizeList(m FieldManifest, parent map[string]any, key, entity, path string, fn func(map[string]any, string) error) error {
	raw, exists := parent[key]
	if !exists || raw == nil {
		return nil
	}
	arr, ok := raw.([]any)
	if !ok {
		return fmt.Errorf("%s.%s: expected array", path, key)
	}
	res := make([]any, len(arr))
	for i, item := range arr {
		obj, ok := item.(map[string]any)
		if !ok {
			return fmt.Errorf("%s.%s[%d]: expected object", path, key, i)
		}
		itemPath := fmt.Sprintf("%s.%s[%d]", path, key, i)
		biz, err := m.ValidateAndFilterObject(entity, itemPath, obj)
		if err != nil {
			return err
		}
		if fn != nil {
			if err := fn(biz, itemPath); err != nil {
				return err
			}
		}
		res[i] = biz
	}
	parent[key] = res
	return nil
}

func canonicalizeTask(m FieldManifest, obj map[string]any, path string) error {
	for _, k := range []string{"id", "categoryID"} {
		if v, exists := obj[k]; exists {
			obj[k] = normUUIDPtr(v)
		}
	}
	for _, k := range []string{"scheduledDate", "createdAt", "stateChangedAt", "advanceDate"} {
		if v, exists := obj[k]; exists {
			c, err := toUTCMillisFromAppleOrISO(v)
			if err != nil {
				return fmt.Errorf("%s.%s: %w", path, k, err)
			}
			obj[k] = c
		}
	}
	if v, exists := obj["optionCompleted"]; exists {
		c, err := normUUIDIntMap(v)
		if err != nil {
			return fmt.Errorf("%s.optionCompleted: %w", path, err)
		}
		obj["optionCompleted"] = c
	}
	if v, exists := obj["phaseIDs"]; exists && v != nil {
		if arr, ok := v.([]any); ok {
			out := make([]any, len(arr))
			for i, item := range arr {
				out[i] = normUUIDPtr(item)
			}
			obj["phaseIDs"] = out
		}
	}
	if dqRaw, exists := obj["dailyQuiz"]; exists && dqRaw != nil {
		dqMap, ok := dqRaw.(map[string]any)
		if !ok {
			return fmt.Errorf("%s.dailyQuiz: expected object", path)
		}
		dqBiz, err := m.ValidateAndFilterObject("DailyQuizSpec", path+".dailyQuiz", dqMap)
		if err != nil {
			return err
		}
		for _, k := range []string{"projectIDs", "experienceIDs"} {
			if v, has := dqBiz[k]; has && v != nil {
				dqBiz[k] = sortStringList(v, false)
			}
		}
		obj["dailyQuiz"] = dqBiz
	}
	return canonicalizeList(m, obj, "options", "TaskOption", path, func(o map[string]any, _ string) error {
		if s, ok := o["id"].(string); ok {
			o["id"] = normUUID(s)
		}
		return nil
	})
}
