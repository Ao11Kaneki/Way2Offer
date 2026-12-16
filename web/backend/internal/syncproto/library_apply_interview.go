package syncproto

// ApplyCanonicalPlan materializes a canonical data/plans/*.json document.
func ApplyCanonicalPlan(canonical map[string]any) ([]byte, error) {
	out := cloneMap(canonical)
	if _, ok := out["items"]; !ok {
		out["items"] = []any{}
	}
	if _, ok := out["reviews"]; !ok {
		out["reviews"] = []any{}
	}
	return marshalPrettyJSON(out)
}

// ApplyCanonicalSession materializes 练习记录/sessions/<id>.json while preserving
// local rebuildable_cache report path if already present on this device.
func ApplyCanonicalSession(canonical map[string]any, localRaw []byte) ([]byte, error) {
	out := cloneMap(canonical)
	if len(localRaw) > 0 {
		if loc, err := decodeJSONObject(localRaw); err == nil {
			if rep, ok := loc["report"].(string); ok && rep != "" {
				out["report"] = rep
			}
		}
	}
	if _, ok := out["record_version"]; !ok {
		out["record_version"] = 1
	}
	convertMillisKeysToRFC3339(out, "created_at", "finished_at")
	if evs, ok := out["events"].([]any); ok {
		res := make([]any, len(evs))
		for i, item := range evs {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "asked_at", "assessed_at", "graded_at")
				res[i] = cp
			}
		}
		out["events"] = res
	} else {
		out["events"] = []any{}
	}
	return marshalPrettyJSON(out)
}

// ApplyCanonicalMemorization materializes 练习记录/memorization/<id>.json.
func ApplyCanonicalMemorization(canonical map[string]any) ([]byte, error) {
	out := cloneMap(canonical)
	if _, ok := out["record_version"]; !ok {
		out["record_version"] = 1
	}
	convertMillisKeysToRFC3339(out, "created_at")
	if _, ok := out["reviews"]; !ok {
		out["reviews"] = []any{}
	}
	if _, ok := out["questions"]; !ok {
		out["questions"] = []any{}
	}
	return marshalPrettyJSON(out)
}

// ApplyCanonicalFreeSession materializes 练习记录/free_sessions/<id>.json while preserving
// device_config profileID from localRaw (or defaulting to "" for Swift Codable compatibility).
func ApplyCanonicalFreeSession(canonical map[string]any, localRaw []byte) ([]byte, error) {
	out := cloneMap(canonical)
	localProfileID := ""
	if len(localRaw) > 0 {
		if loc, err := decodeJSONObject(localRaw); err == nil {
			if pid, ok := loc["profileID"].(string); ok {
				localProfileID = pid
			}
		}
	}
	out["profileID"] = localProfileID
	for _, k := range []string{"role", "roundTitle", "topicsSummary", "providerName", "modelName", "systemPrompt"} {
		if _, ok := out[k]; !ok {
			out[k] = ""
		}
	}
	if _, ok := out["questionCount"]; !ok {
		out["questionCount"] = 0
	}
	if _, ok := out["active"]; !ok {
		out["active"] = false
	}
	convertMillisKeysToRFC3339(out, "createdAt", "finishedAt")
	if msgs, ok := out["messages"].([]any); ok {
		res := make([]any, len(msgs))
		for i, item := range msgs {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "createdAt")
				res[i] = cp
			}
		}
		out["messages"] = res
	} else {
		out["messages"] = []any{}
	}
	return marshalPrettyJSON(out)
}
