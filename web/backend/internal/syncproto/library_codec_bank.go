package syncproto

import "fmt"

func canonicalizeBank(m FieldManifest, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, fmt.Errorf("decode bank.json: %w", err)
	}
	biz, err := m.ValidateAndFilterObject("Bank", "bank", obj)
	if err != nil {
		return nil, err
	}
	if v, ok := biz["memorization_bank_ids"]; ok {
		biz["memorization_bank_ids"] = sortStringList(v, false)
	}
	if v, ok := biz["pinned_question_ids"]; ok {
		biz["pinned_question_ids"] = dedupeOrderedStringList(v)
	}
	if v, ok := biz["starred_question_ids"]; ok {
		biz["starred_question_ids"] = sortStringList(dedupeOrderedStringList(v), false)
	}
	if v, ok := biz["personal_interview_categories"]; ok {
		biz["personal_interview_categories"] = dedupeOrderedStringList(v)
	}
	if err := canonicalizeList(m, biz, "projects", "BankProject", "bank", func(p map[string]any, path string) error {
		return normISOKeys(p, path, "last_synced_at")
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "experiences", "BankExperience", "bank", func(e map[string]any, path string) error {
		return normISOKeys(e, path, "last_synced_at")
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "questions", "BankQuestion", "bank", func(q map[string]any, path string) error {
		return canonicalizeBankQuestion(m, q, path)
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "personal_interviews", "PersonalInterview", "bank", func(pi map[string]any, path string) error {
		if err := normISOKeys(pi, path, "created_at"); err != nil {
			return err
		}
		return canonicalizeList(m, pi, "items", "PersonalInterviewItem", path, func(item map[string]any, itemPath string) error {
			if fups, ok := item["followups"].([]any); ok {
				res := make([]any, len(fups))
				for i, entry := range fups {
					if fm, ok := entry.(map[string]any); ok {
						b, err := m.ValidateAndFilterObject("PersonalInterviewFollowup", fmt.Sprintf("%s.followups[%d]", itemPath, i), fm)
						if err != nil {
							return err
						}
						res[i] = b
					} else {
						res[i] = entry
					}
				}
				item["followups"] = res
			}
			return canonicalizeList(m, item, "linked_followups", "PersonalInterviewFollowupRef", itemPath, nil)
		})
	}); err != nil {
		return nil, err
	}
	return biz, nil
}

func dedupeOrderedStringList(v any) any {
	arr, ok := v.([]any)
	if !ok {
		return v
	}
	seen := make(map[string]struct{}, len(arr))
	out := make([]any, 0, len(arr))
	for _, item := range arr {
		s, ok := item.(string)
		if !ok || s == "" {
			continue
		}
		if _, dup := seen[s]; dup {
			continue
		}
		seen[s] = struct{}{}
		out = append(out, s)
	}
	return out
}

func canonicalizeBankQuestion(m FieldManifest, q map[string]any, path string) error {
	for _, setKey := range []string{"seen_in", "personal_seen_in"} {
		if v, ok := q[setKey]; ok {
			q[setKey] = sortStringList(v, false)
		}
	}
	if err := canonicalizeList(m, q, "solutions", "BankAlgorithmSolution", path, func(s map[string]any, _ string) error {
		if id, ok := s["id"].(string); ok {
			s["id"] = normUUID(id)
		}
		return nil
	}); err != nil {
		return err
	}
	if fups, ok := q["followups"].([]any); ok {
		res := make([]any, len(fups))
		for i, item := range fups {
			if fm, ok := item.(map[string]any); ok {
				b, err := m.ValidateAndFilterObject("BankFollowup", fmt.Sprintf("%s.followups[%d]", path, i), fm)
				if err != nil {
					return err
				}
				for _, setKey := range []string{"seen_in", "personal_seen_in"} {
					if v, ok := b[setKey]; ok {
						sorted := sortStringList(v, false)
						if arr, ok := sorted.([]any); ok && len(arr) == 0 {
							delete(b, setKey)
						} else {
							b[setKey] = sorted
						}
					}
				}
				res[i] = b
			} else {
				res[i] = item
			}
		}
		q["followups"] = res
	}
	if err := canonicalizeList(m, q, "practice_links", "BankPracticeLink", path, func(pl map[string]any, _ string) error {
		if v, ok := pl["question_ids"]; ok {
			deduped := dedupeOrderedStringList(v)
			if arr, ok := deduped.([]any); ok && len(arr) == 0 {
				delete(pl, "question_ids")
			} else {
				pl["question_ids"] = deduped
			}
		}
		return nil
	}); err != nil {
		return err
	}
	return nil
}

func canonicalizeProjectDocs(m FieldManifest, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("ProjectDocsRegistry", "project-docs", obj)
	if err != nil {
		return nil, err
	}
	err = canonicalizeList(m, biz, "documents", "ProjectDoc", "project-docs", func(d map[string]any, p string) error {
		return normISOKeys(d, p, "added_at", "updated_at")
	})
	return biz, err
}

func canonicalizeExperienceDocs(m FieldManifest, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("ExperienceDocsRegistry", "experience-docs", obj)
	if err != nil {
		return nil, err
	}
	err = canonicalizeList(m, biz, "documents", "ExperienceDoc", "experience-docs", func(d map[string]any, p string) error {
		return normISOKeys(d, p, "added_at", "updated_at")
	})
	return biz, err
}

func canonicalizeResumes(m FieldManifest, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("ResumesRegistry", "resumes", obj)
	if err != nil {
		return nil, err
	}
	err = canonicalizeList(m, biz, "resumes", "Resume", "resumes", func(r map[string]any, p string) error {
		return normISOKeys(r, p, "added_at")
	})
	return biz, err
}

func canonicalizeJobDescriptions(m FieldManifest, raw []byte) ([]any, error) {
	v, err := decodeJSONValue(raw)
	if err != nil {
		return nil, err
	}
	arr, ok := v.([]any)
	if !ok {
		return nil, fmt.Errorf("job_descriptions.json: expected array")
	}
	out := make([]any, len(arr))
	for i, item := range arr {
		obj, ok := item.(map[string]any)
		if !ok {
			return nil, fmt.Errorf("job_descriptions[%d]: expected object", i)
		}
		p := fmt.Sprintf("job_descriptions[%d]", i)
		biz, err := m.ValidateAndFilterObject("JobDescription", p, obj)
		if err != nil {
			return nil, err
		}
		if err := normISOKeys(biz, p, "createdAt", "updatedAt"); err != nil {
			return nil, err
		}
		out[i] = biz
	}
	return out, nil
}

func canonicalizeJobBoard(m FieldManifest, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("JobBoard", "job_board", obj)
	if err != nil {
		return nil, err
	}
	if err := normISOKeys(biz, "job_board", "updatedAt"); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "sheets", "JobBoardSheet", "job_board.sheets", nil); err != nil {
		return nil, err
	}
	for _, key := range []string{"statusOptions", "channelOptions", "locationOptions", "jobTypeOptions"} {
		if err := canonicalizeList(m, biz, key, "JobBoardOption", "job_board."+key, nil); err != nil {
			return nil, err
		}
	}
	if err := canonicalizeList(m, biz, "customFields", "JobBoardField", "job_board.customFields", func(f map[string]any, p string) error {
		return canonicalizeList(m, f, "options", "JobBoardOption", p+".options", nil)
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "filters", "JobBoardFilter", "job_board.filters", nil); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "records", "JobApplication", "job_board.records", func(rec map[string]any, p string) error {
		if err := normISOKeys(rec, p, "createdAt", "updatedAt"); err != nil {
			return err
		}
		return canonicalizeList(m, rec, "timeline", "JobApplicationTimelineEntry", p+".timeline", nil)
	}); err != nil {
		return nil, err
	}
	return biz, nil
}
