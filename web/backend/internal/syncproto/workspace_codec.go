package syncproto

import (
	"fmt"
	"sort"
)

var goalWorkspaceBusinessKeys = []string{
	"categories", "tasks", "leaves", "history", "currentDay",
	"taskLifecycleRecords", "taskNotes", "dayRecords",
	"taskWorkConversions", "taskOptionAllocations",
	"restDays", "goalPhases", "activePhaseID",
}

// CanonicalizeWorkspace validates every field in a raw WorkspaceData JSON (Swift or Go),
// strips device_config / rebuildable_cache fields, projects all goals uniformly by goalID,
// and returns the canonical object, RFC 8785 bytes, and SHA-256 hex digest.
func CanonicalizeWorkspace(raw []byte) (map[string]any, []byte, string, error) {
	m, err := DefaultManifest()
	if err != nil {
		return nil, nil, "", err
	}
	root, err := decodeJSONObject(raw)
	if err != nil {
		return nil, nil, "", fmt.Errorf("decode workspace: %w", err)
	}
	selectedGoalID := ""
	if s, ok := root["selectedGoalID"].(string); ok {
		selectedGoalID = normUUID(s)
	}
	bizRoot, err := m.ValidateAndFilterObject("WorkspaceData", "workspace", root)
	if err != nil {
		return nil, nil, "", err
	}
	topWSRaw := make(map[string]any, len(goalWorkspaceBusinessKeys))
	for _, k := range goalWorkspaceBusinessKeys {
		if v, exists := bizRoot[k]; exists {
			topWSRaw[k] = v
		}
	}
	topWSCanon, err := canonicalizeGoalWorkspace(m, "workspace", topWSRaw)
	if err != nil {
		return nil, nil, "", err
	}

	out := map[string]any{}
	if ver, ok := bizRoot["version"]; ok {
		if n, err := toInt64(ver); err == nil {
			out["version"] = n
		}
	} else {
		out["version"] = int64(2)
	}

	rawGoals, hasGoals := bizRoot["goals"].([]any)
	if !hasGoals || len(rawGoals) == 0 {
		out["workspace"] = topWSCanon
	} else {
		canonGoals := make([]map[string]any, 0, len(rawGoals))
		for i, g := range rawGoals {
			gObj, ok := g.(map[string]any)
			if !ok {
				return nil, nil, "", fmt.Errorf("workspace.goals[%d]: expected object", i)
			}
			cg, err := canonicalizeGoal(m, fmt.Sprintf("workspace.goals[%d]", i), gObj, selectedGoalID, topWSCanon)
			if err != nil {
				return nil, nil, "", err
			}
			canonGoals = append(canonGoals, cg)
		}
		sort.Slice(canonGoals, func(i, j int) bool {
			return fmt.Sprint(canonGoals[i]["id"]) < fmt.Sprint(canonGoals[j]["id"])
		})
		arr := make([]any, len(canonGoals))
		for i, cg := range canonGoals {
			arr[i] = cg
		}
		out["goals"] = arr
	}

	bytes, err := CanonicalJSON(out)
	if err != nil {
		return nil, nil, "", err
	}
	return out, bytes, SHA256Hex(bytes), nil
}

func canonicalizeGoal(m FieldManifest, path string, obj map[string]any, selectedGoalID string, topWS map[string]any) (map[string]any, error) {
	biz, err := m.ValidateAndFilterObject("LearningGoal", path, obj)
	if err != nil {
		return nil, err
	}
	id := ""
	if s, ok := biz["id"].(string); ok {
		id = normUUID(s)
		biz["id"] = id
	}
	for _, tsKey := range []string{"createdAt", "completedAt"} {
		if v, exists := biz[tsKey]; exists {
			conv, err := toUTCMillisFromAppleOrISO(v)
			if err != nil {
				return nil, fmt.Errorf("%s.%s: %w", path, tsKey, err)
			}
			biz[tsKey] = conv
		}
	}
	if recs, ok := biz["records"].([]any); ok {
		out := make([]any, len(recs))
		for i, r := range recs {
			ro, ok := r.(map[string]any)
			if !ok {
				return nil, fmt.Errorf("%s.records[%d]: expected object", path, i)
			}
			rb, err := m.ValidateAndFilterObject("GoalRecord", fmt.Sprintf("%s.records[%d]", path, i), ro)
			if err != nil {
				return nil, err
			}
			if s, ok := rb["id"].(string); ok {
				rb["id"] = normUUID(s)
			}
			if v, exists := rb["date"]; exists {
				if rb["date"], err = toUTCMillisFromAppleOrISO(v); err != nil {
					return nil, err
				}
			}
			out[i] = rb
		}
		biz["records"] = out
	}
	if id != "" && id == selectedGoalID {
		biz["workspace"] = topWS
	} else if wsRaw, exists := biz["workspace"]; exists && wsRaw != nil {
		wsObj, ok := wsRaw.(map[string]any)
		if !ok {
			return nil, fmt.Errorf("%s.workspace: expected object", path)
		}
		wsBiz, err := m.ValidateAndFilterObject("GoalWorkspace", path+".workspace", wsObj)
		if err != nil {
			return nil, err
		}
		wsCanon, err := canonicalizeGoalWorkspace(m, path+".workspace", wsBiz)
		if err != nil {
			return nil, err
		}
		biz["workspace"] = wsCanon
	}
	return biz, nil
}
