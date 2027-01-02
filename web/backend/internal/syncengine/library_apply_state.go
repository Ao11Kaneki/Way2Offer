package syncengine

import (
	"fmt"
	"sort"
	"strings"
)

func applyLibraryDocEntity(docs map[string]any, kind, uid string, merged map[string]any, deleted bool) {
	ensureObj := func(docPath string) map[string]any {
		if m, ok := docs[docPath].(map[string]any); ok {
			return m
		}
		m := map[string]any{}
		docs[docPath] = m
		return m
	}

	switch kind {
	case "bank_meta":
		bank := ensureObj("data/bank.json")
		for _, k := range []string{"schema_version", "topic_catalog", "group_order", "question_order", "memorization_bank_ids", "pinned_question_ids", "starred_question_ids", "codetop_top_n", "hot100_enabled", "interviews", "personal_interview_categories"} {
			if v, has := merged[k]; has {
				if v == nil {
					delete(bank, k)
				} else {
					bank[k] = v
				}
			}
		}
	case "bank_project":
		bank := ensureObj("data/bank.json")
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := bank["projects"].([]any)
		bank["projects"] = upsertByID(arr, uid, clean, ord, deleted)
	case "bank_experience":
		bank := ensureObj("data/bank.json")
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := bank["experiences"].([]any)
		bank["experiences"] = upsertByID(arr, uid, clean, ord, deleted)
	case "personal_interview":
		bank := ensureObj("data/bank.json")
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := bank["personal_interviews"].([]any)
		bank["personal_interviews"] = upsertByID(arr, uid, clean, ord, deleted)
	case "project_doc":
		reg := ensureObj("data/project-docs.json")
		if _, ok := reg["schema_version"]; !ok {
			reg["schema_version"] = 1
		}
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := reg["documents"].([]any)
		reg["documents"] = upsertByID(arr, uid, clean, ord, deleted)
	case "experience_doc":
		reg := ensureObj("data/experience-docs.json")
		if _, ok := reg["schema_version"]; !ok {
			reg["schema_version"] = 1
		}
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := reg["documents"].([]any)
		reg["documents"] = upsertByID(arr, uid, clean, ord, deleted)
	case "resume":
		reg := ensureObj("data/resumes.json")
		if _, ok := reg["schema_version"]; !ok {
			reg["schema_version"] = 1
		}
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := reg["resumes"].([]any)
		reg["resumes"] = upsertByID(arr, uid, clean, ord, deleted)
	case "job_description":
		arr, _ := docs["data/job_descriptions.json"].([]any)
		clean, ord := cleanEntityFields(merged, nil)
		docs["data/job_descriptions.json"] = upsertByID(arr, uid, clean, ord, deleted)
	case "job_board":
		if deleted {
			delete(docs, "data/job_board.json")
		} else {
			jb := ensureObj("data/job_board.json")
			for _, k := range []string{"schemaVersion", "sheets", "statusOptions", "channelOptions", "locationOptions", "jobTypeOptions", "customFields", "columnLabels", "hiddenColumns", "columnWidths", "columnOrder", "rowDensity", "sortKey", "sortAscending", "filters", "updatedAt"} {
				if v, has := merged[k]; has {
					if v == nil {
						delete(jb, k)
					} else {
						jb[k] = v
					}
				}
			}
		}
	case "job_application":
		jb := ensureObj("data/job_board.json")
		if _, ok := jb["schemaVersion"]; !ok {
			jb["schemaVersion"] = 1
		}
		clean, ord := cleanEntityFields(merged, nil)
		arr, _ := jb["records"].([]any)
		jb["records"] = upsertByID(arr, uid, clean, ord, deleted)
	case "batch_draft":
		if deleted {
			delete(docs, "面经/批量草稿.json")
		} else {
			clean, _ := cleanEntityFields(merged, nil)
			docs["面经/批量草稿.json"] = clean
		}
	case "import_record", "interview_plan", "interview_session", "interview_memorization", "free_session":
		if deleted {
			delete(docs, uid)
		} else {
			clean, _ := cleanEntityFields(merged, nil)
			docs[uid] = clean
		}
	}
}

func rebuildBankQuestionsSlice(bank map[string]any, qFieldsByUID map[string]map[string]any) {
	type qEntry struct {
		uid   string
		order int
		obj   map[string]any
	}
	list := make([]qEntry, 0, len(qFieldsByUID))
	for uid, fields := range qFieldsByUID {
		clean, ord := cleanEntityFields(fields, nil)
		list = append(list, qEntry{uid: uid, order: ord, obj: clean})
	}
	sort.Slice(list, func(i, j int) bool {
		if list[i].order != list[j].order {
			return list[i].order < list[j].order
		}
		idI, idJ := fmt.Sprint(list[i].obj["id"]), fmt.Sprint(list[j].obj["id"])
		if idI != idJ {
			return idI < idJ
		}
		return strings.Compare(list[i].uid, list[j].uid) < 0
	})
	out := make([]any, len(list))
	for i, item := range list {
		out[i] = item.obj
	}
	bank["questions"] = out
}
