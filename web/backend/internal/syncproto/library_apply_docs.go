package syncproto

import "fmt"

// ApplyCanonicalDocsRegistry materializes project-docs.json or experience-docs.json
// while preserving device_config link_questions and per-device source_path mappings.
func ApplyCanonicalDocsRegistry(canonical map[string]any, localRaw []byte) ([]byte, error) {
	var localLinkQuestions any
	hasLinkQ := false
	sourcePaths := map[string]any{}
	if len(localRaw) > 0 {
		if locObj, err := decodeJSONObject(localRaw); err == nil {
			if lq, ok := locObj["link_questions"]; ok {
				localLinkQuestions = lq
				hasLinkQ = true
			}
			if docs, ok := locObj["documents"].([]any); ok {
				for _, item := range docs {
					if m, ok := item.(map[string]any); ok {
						if sp, has := m["source_path"]; has && sp != nil && sp != "" {
							sourcePaths[fmt.Sprint(m["id"])] = sp
						}
					}
				}
			}
		}
	}
	out := cloneMap(canonical)
	if hasLinkQ {
		out["link_questions"] = localLinkQuestions
	}
	if docs, ok := out["documents"].([]any); ok {
		res := make([]any, len(docs))
		for i, item := range docs {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "added_at", "updated_at")
				if sp, ok := sourcePaths[fmt.Sprint(cp["id"])]; ok {
					cp["source_path"] = sp
				}
				res[i] = cp
			}
		}
		out["documents"] = res
	}
	return marshalPrettyJSON(out)
}

func ApplyCanonicalResumes(canonical map[string]any) ([]byte, error) {
	out := cloneMap(canonical)
	if rs, ok := out["resumes"].([]any); ok {
		res := make([]any, len(rs))
		for i, item := range rs {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "added_at")
				res[i] = cp
			}
		}
		out["resumes"] = res
	}
	return marshalPrettyJSON(out)
}

func ApplyCanonicalJobDescriptions(canonical []any) ([]byte, error) {
	res := make([]any, len(canonical))
	for i, item := range canonical {
		if m, ok := item.(map[string]any); ok {
			cp := cloneMap(m)
			convertMillisKeysToRFC3339(cp, "createdAt", "updatedAt")
			res[i] = cp
		}
	}
	return marshalPrettyJSON(res)
}

func ApplyCanonicalJobBoard(canonical map[string]any) ([]byte, error) {
	out := cloneMap(canonical)
	convertMillisKeysToRFC3339(out, "updatedAt")
	if recs, ok := out["records"].([]any); ok {
		res := make([]any, len(recs))
		for i, item := range recs {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "createdAt", "updatedAt")
				res[i] = cp
			}
		}
		out["records"] = res
	}
	return marshalPrettyJSON(out)
}

func ApplyCanonicalBatchDraft(canonical map[string]any) ([]byte, error) {
	out := cloneMap(canonical)
	convertMillisKeysToRFC3339(out, "updated_at")
	if ds, ok := out["drafts"].([]any); ok {
		res := make([]any, len(ds))
		for i, item := range ds {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "updated_at")
				res[i] = cp
			}
		}
		out["drafts"] = res
	}
	return marshalPrettyJSON(out)
}

func ApplyCanonicalImportRecord(canonical map[string]any) ([]byte, error) {
	return marshalPrettyJSON(canonical)
}
