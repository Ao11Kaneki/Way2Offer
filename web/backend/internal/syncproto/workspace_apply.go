package syncproto

import (
	"encoding/json"
	"fmt"
	"strings"
)

type localWorkspaceSettings struct {
	language              string
	selectedGoalID        string
	restDismissedByGoal   map[string]string
	selectedOptionByTask  map[string]string
	studyDaysBeforeCache  any
}

// ApplyCanonicalWorkspace materializes canonical business workspace JSON into a native
// WorkspaceData JSON (for Go web or Swift macOS), strictly preserving the target device's
// local settings (language, selectedGoalID, restPromptDismissedDay, selectedOptionID).
func ApplyCanonicalWorkspace(canonical map[string]any, localRaw []byte, forSwift bool) ([]byte, error) {
	settings := localWorkspaceSettings{
		language:             "zh",
		restDismissedByGoal:  map[string]string{},
		selectedOptionByTask: map[string]string{},
	}
	if len(localRaw) > 0 {
		if _, _, _, err := CanonicalizeWorkspace(localRaw); err != nil {
			return nil, fmt.Errorf("refuse lossy apply over local workspace: %w", err)
		}
		if err := extractLocalWorkspaceSettings(localRaw, &settings); err != nil {
			return nil, err
		}
	}

	out := map[string]any{
		"version":  canonical["version"],
		"language": settings.language,
	}
	if settings.studyDaysBeforeCache != nil {
		out["studyDaysBeforeCurrentDay"] = settings.studyDaysBeforeCache
	}

	rawGoals, hasGoals := canonical["goals"].([]any)
	if !hasGoals || len(rawGoals) == 0 {
		if ws, ok := canonical["workspace"].(map[string]any); ok {
			mat := materializeGoalWorkspace(ws, "", settings, forSwift)
			for k, v := range mat {
				out[k] = v
			}
		}
	} else {
		chosenID := settings.selectedGoalID
		chosenIdx := -1
		for i, g := range rawGoals {
			if gm, ok := g.(map[string]any); ok && normUUID(fmt.Sprint(gm["id"])) == chosenID && chosenID != "" {
				chosenIdx = i
				break
			}
		}
		if chosenIdx < 0 {
			chosenIdx = 0
		}
		goalsOut := make([]any, len(rawGoals))
		for i, g := range rawGoals {
			gm := cloneMap(g.(map[string]any))
			gid := normUUID(fmt.Sprint(gm["id"]))
			if forSwift {
				gm["id"] = strings.ToUpper(gid)
			}
			convertMillisFieldsToApple(gm, "createdAt", "completedAt")
			if recs, ok := gm["records"].([]any); ok {
				newRecs := make([]any, len(recs))
				for ri, r := range recs {
					rm := cloneMap(r.(map[string]any))
					if forSwift {
						rm["id"] = upperUUIDIfNeeded(rm["id"])
					}
					convertMillisFieldsToApple(rm, "date")
					newRecs[ri] = rm
				}
				gm["records"] = newRecs
			}
			wsCanon, _ := gm["workspace"].(map[string]any)
			delete(gm, "workspace")
			matWS := materializeGoalWorkspace(wsCanon, gid, settings, forSwift)
			if i == chosenIdx {
				out["selectedGoalID"] = gm["id"]
				for k, v := range matWS {
					out[k] = v
				}
			} else if matWS != nil {
				gm["workspace"] = matWS
			}
			goalsOut[i] = gm
		}
		out["goals"] = goalsOut
	}
	b, err := json.MarshalIndent(out, "", "  ")
	if err != nil {
		return nil, err
	}
	return append(b, '\n'), nil
}

func extractLocalWorkspaceSettings(localRaw []byte, s *localWorkspaceSettings) error {
	obj, err := decodeJSONObject(localRaw)
	if err != nil {
		return err
	}
	if lang, ok := obj["language"].(string); ok && lang != "" {
		s.language = lang
	}
	if sg, ok := obj["selectedGoalID"].(string); ok && sg != "" {
		s.selectedGoalID = normUUID(sg)
	}
	if d, ok := obj["restPromptDismissedDay"].(string); ok && d != "" {
		s.restDismissedByGoal[s.selectedGoalID] = d
	}
	if cache, exists := obj["studyDaysBeforeCurrentDay"]; exists {
		s.studyDaysBeforeCache = cache
	}
	collectSelectedOptions(obj["tasks"], s.selectedOptionByTask)
	if goals, ok := obj["goals"].([]any); ok {
		for _, g := range goals {
			gm, ok := g.(map[string]any)
			if !ok {
				continue
			}
			gid := normUUID(fmt.Sprint(gm["id"]))
			if ws, ok := gm["workspace"].(map[string]any); ok {
				if d, ok := ws["restPromptDismissedDay"].(string); ok && d != "" {
					s.restDismissedByGoal[gid] = d
				}
				collectSelectedOptions(ws["tasks"], s.selectedOptionByTask)
			}
		}
	}
	return nil
}

func collectSelectedOptions(rawTasks any, out map[string]string) {
	tasks, ok := rawTasks.([]any)
	if !ok {
		return
	}
	for _, t := range tasks {
		tm, ok := t.(map[string]any)
		if !ok {
			continue
		}
		tid := normUUID(fmt.Sprint(tm["id"]))
		if opt, ok := tm["selectedOptionID"].(string); ok && opt != "" {
			out[tid] = normUUID(opt)
		}
	}
}
