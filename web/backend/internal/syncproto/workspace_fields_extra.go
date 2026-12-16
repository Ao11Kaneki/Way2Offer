package syncproto

import "fmt"

func canonicalizeDayRecords(m FieldManifest, parent map[string]any, path string) error {
	raw, exists := parent["dayRecords"]
	if !exists || raw == nil {
		return nil
	}
	dict, ok := raw.(map[string]any)
	if !ok {
		return fmt.Errorf("%s.dayRecords: expected object", path)
	}
	out := make(map[string]any, len(dict))
	for dayKey, val := range dict {
		obj, ok := val.(map[string]any)
		if !ok {
			return fmt.Errorf("%s.dayRecords[%s]: expected object", path, dayKey)
		}
		itemPath := fmt.Sprintf("%s.dayRecords[%s]", path, dayKey)
		biz, err := m.ValidateAndFilterObject("DayLearningRecord", itemPath, obj)
		if err != nil {
			return err
		}
		for _, k := range []string{"date", "updatedAt"} {
			if v, has := biz[k]; has {
				if biz[k], err = toUTCMillisFromAppleOrISO(v); err != nil {
					return fmt.Errorf("%s.%s: %w", itemPath, k, err)
				}
			}
		}
		if v, has := biz["legacyCredit"]; has {
			if biz["legacyCredit"], err = normUUIDIntMap(v); err != nil {
				return fmt.Errorf("%s.legacyCredit: %w", itemPath, err)
			}
		}
		if v, has := biz["deletedTaskIDs"]; has {
			biz["deletedTaskIDs"] = sortStringList(v, true)
		}
		if err := canonicalizeList(m, biz, "tasks", "DayTaskRecord", itemPath, func(t map[string]any, tp string) error {
			if s, ok := t["id"].(string); ok {
				t["id"] = normUUID(s)
			}
			if err := canonicalizeList(m, t, "options", "TaskOption", tp, func(o map[string]any, _ string) error {
				if s, ok := o["id"].(string); ok {
					o["id"] = normUUID(s)
				}
				return nil
			}); err != nil {
				return err
			}
			return canonicalizeList(m, t, "optionProgress", "TaskOptionProgress", tp, func(o map[string]any, _ string) error {
				if s, ok := o["id"].(string); ok {
					o["id"] = normUUID(s)
				}
				return nil
			})
		}); err != nil {
			return err
		}
		out[dayKey] = biz
	}
	parent["dayRecords"] = out
	return nil
}

func canonicalizeWorkspaceExtras(m FieldManifest, out map[string]any, path string) error {
	if err := canonicalizeList(m, out, "taskLifecycleRecords", "TaskLifecycleRecord", path, func(o map[string]any, _ string) error {
		o["id"], o["taskID"] = normUUIDPtr(o["id"]), normUUIDPtr(o["taskID"])
		if v, ok := o["date"]; ok {
			var err error
			if o["date"], err = toUTCMillisFromAppleOrISO(v); err != nil {
				return err
			}
		}
		return nil
	}); err != nil {
		return err
	}
	if err := canonicalizeList(m, out, "taskNotes", "TaskNote", path, func(o map[string]any, _ string) error {
		o["id"], o["taskID"] = normUUIDPtr(o["id"]), normUUIDPtr(o["taskID"])
		for _, k := range []string{"day", "updatedAt"} {
			if v, ok := o[k]; ok {
				var err error
				if o[k], err = toUTCMillisFromAppleOrISO(v); err != nil {
					return err
				}
			}
		}
		return nil
	}); err != nil {
		return err
	}
	if err := canonicalizeList(m, out, "taskWorkConversions", "TaskWorkConversion", path, func(o map[string]any, p string) error {
		o["taskID"] = normUUIDPtr(o["taskID"])
		if v, ok := o["throughDay"]; ok {
			var err error
			if o["throughDay"], err = toUTCMillisFromAppleOrISO(v); err != nil {
				return err
			}
		}
		if src, ok := o["source"].(map[string]any); ok {
			var err error
			if o["source"], err = m.ValidateAndFilterObject("TaskWorkUnitTotal", p+".source", src); err != nil {
				return err
			}
		}
		return nil
	}); err != nil {
		return err
	}
	if err := canonicalizeList(m, out, "taskOptionAllocations", "TaskOptionAllocation", path, func(o map[string]any, _ string) error {
		o["taskID"], o["optionID"] = normUUIDPtr(o["taskID"]), normUUIDPtr(o["optionID"])
		return nil
	}); err != nil {
		return err
	}
	return canonicalizeList(m, out, "goalPhases", "GoalPhase", path, func(o map[string]any, p string) error {
		o["id"] = normUUIDPtr(o["id"])
		if v, ok := o["endedAt"]; ok {
			var err error
			if o["endedAt"], err = toUTCMillisFromAppleOrISO(v); err != nil {
				return err
			}
		}
		return canonicalizeList(m, o, "intervals", "GoalPhaseInterval", p, func(iv map[string]any, _ string) error {
			for _, k := range []string{"start", "end"} {
				if v, ok := iv[k]; ok {
					var err error
					if iv[k], err = toUTCMillisFromAppleOrISO(v); err != nil {
						return err
					}
				}
			}
			return nil
		})
	})
}
