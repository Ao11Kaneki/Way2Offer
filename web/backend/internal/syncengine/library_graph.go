package syncengine

import (
	"fmt"
	"path"
	"strings"
)

func isLibraryEntityKind(kind string) bool {
	switch kind {
	case "bank_meta", "bank_project", "bank_experience", "bank_question", "personal_interview",
		"project_doc", "experience_doc", "resume", "job_description", "job_board", "job_application",
		"batch_draft", "import_record", "library_file",
		"interview_plan", "interview_session", "interview_memorization", "free_session":
		return true
	default:
		return false
	}
}

func isInterviewDocPath(rel string) bool {
	return rel == "data/job_descriptions.json" ||
		rel == "data/job_board.json" ||
		strings.HasPrefix(rel, "data/plans/") ||
		strings.HasPrefix(rel, "练习记录/sessions/") ||
		strings.HasPrefix(rel, "练习记录/memorization/") ||
		strings.HasPrefix(rel, "练习记录/free_sessions/")
}

func isTextLibraryPath(rel string) bool {
	ext := strings.ToLower(path.Ext(rel))
	switch ext {
	case ".md", ".markdown", ".txt", ".json", ".svg", ".yaml", ".yml":
		return true
	default:
		return false
	}
}

// extractLibraryDocEntities decomposes canonical library JSON documents (from CanonicalizeLibraryDir)
// into per-entity records. Question UIDs are resolved via localIDToUID (preserving stable syncUID).
func extractLibraryDocEntities(docs map[string]any, resolveQuestionUID func(localID, section, title string) string) map[string]entityRef {
	ents := map[string]entityRef{}

	if bank, ok := docs["data/bank.json"].(map[string]any); ok {
		meta := map[string]any{}
		for _, k := range []string{"schema_version", "topic_catalog", "group_order", "question_order", "memorization_bank_ids", "pinned_question_ids", "starred_question_ids", "codetop_top_n", "hot100_enabled", "interviews", "personal_interview_categories"} {
			if v, has := bank[k]; has {
				meta[k] = v
			}
		}
		ents[entKey("bank_meta", "meta")] = entityRef{Kind: "bank_meta", UID: "meta", Fields: meta}
		putList := func(key, kind string, uidFn func(map[string]any) string) {
			arr, _ := bank[key].([]any)
			for idx, item := range arr {
				if m, ok := item.(map[string]any); ok {
					uid := uidFn(m)
					f := cloneFields(m)
					f["_order"] = idx
					ents[entKey(kind, uid)] = entityRef{Kind: kind, UID: uid, Fields: f}
				}
			}
		}
		putList("projects", "bank_project", func(m map[string]any) string { return fmt.Sprint(m["id"]) })
		putList("experiences", "bank_experience", func(m map[string]any) string { return fmt.Sprint(m["id"]) })
		putList("questions", "bank_question", func(m map[string]any) string {
			return resolveQuestionUID(fmt.Sprint(m["id"]), fmt.Sprint(m["section"]), fmt.Sprint(m["title"]))
		})
		putList("personal_interviews", "personal_interview", func(m map[string]any) string { return fmt.Sprint(m["id"]) })
	}

	extractReg := func(docPath, listKey, kind string) {
		reg, ok := docs[docPath].(map[string]any)
		if !ok {
			return
		}
		arr, _ := reg[listKey].([]any)
		for idx, item := range arr {
			if m, ok := item.(map[string]any); ok {
				uid := fmt.Sprint(m["id"])
				f := cloneFields(m)
				f["_order"] = idx
				ents[entKey(kind, uid)] = entityRef{Kind: kind, UID: uid, Fields: f}
			}
		}
	}
	extractReg("data/project-docs.json", "documents", "project_doc")
	extractReg("data/experience-docs.json", "documents", "experience_doc")
	extractReg("data/resumes.json", "resumes", "resume")

	if jds, ok := docs["data/job_descriptions.json"].([]any); ok {
		for idx, item := range jds {
			if m, ok := item.(map[string]any); ok {
				uid := fmt.Sprint(m["id"])
				f := cloneFields(m)
				f["_order"] = idx
				ents[entKey("job_description", uid)] = entityRef{Kind: "job_description", UID: uid, Fields: f}
			}
		}
	}
	if jb, ok := docs["data/job_board.json"].(map[string]any); ok {
		meta := map[string]any{}
		for _, k := range []string{"schemaVersion", "sheets", "statusOptions", "channelOptions", "locationOptions", "jobTypeOptions", "customFields", "columnLabels", "hiddenColumns", "columnWidths", "columnOrder", "rowDensity", "sortKey", "sortAscending", "filters", "updatedAt"} {
			if v, has := jb[k]; has {
				meta[k] = v
			}
		}
		ents[entKey("job_board", "board")] = entityRef{Kind: "job_board", UID: "board", Fields: meta}
		extractReg("data/job_board.json", "records", "job_application")
	}
	if bd, ok := docs["面经/批量草稿.json"].(map[string]any); ok {
		ents[entKey("batch_draft", "batch")] = entityRef{Kind: "batch_draft", UID: "batch", Fields: cloneFields(bd)}
	}
	for rel, raw := range docs {
		m, ok := raw.(map[string]any)
		if !ok {
			continue
		}
		var kind string
		switch {
		case strings.HasPrefix(rel, "面经/导入记录/"):
			kind = "import_record"
		case strings.HasPrefix(rel, "data/plans/"):
			kind = "interview_plan"
		case strings.HasPrefix(rel, "练习记录/sessions/"):
			kind = "interview_session"
		case strings.HasPrefix(rel, "练习记录/memorization/"):
			kind = "interview_memorization"
		case strings.HasPrefix(rel, "练习记录/free_sessions/"):
			kind = "free_session"
		}
		if kind != "" {
			ents[entKey(kind, rel)] = entityRef{Kind: kind, UID: rel, Fields: cloneFields(m)}
		}
	}
	return ents
}
