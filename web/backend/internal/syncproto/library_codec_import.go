package syncproto

import "fmt"

func canonicalizeImportRecord(m FieldManifest, path string, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("ImportRecord", path, obj)
	if err != nil {
		return nil, err
	}
	if src, ok := biz["source"].(map[string]any); ok {
		sb, err := m.ValidateAndFilterObject("ImportRecordSource", path+".source", src)
		if err != nil {
			return nil, err
		}
		biz["source"] = sb
	}
	if rawCount, ok := biz["practice_count"]; ok {
		switch v := rawCount.(type) {
		case nil:
			delete(biz, "practice_count")
		case float64:
			n := int(v)
			if n <= 0 {
				delete(biz, "practice_count")
			} else {
				biz["practice_count"] = float64(n)
			}
		case int:
			if v <= 0 {
				delete(biz, "practice_count")
			} else {
				biz["practice_count"] = float64(v)
			}
		default:
			return nil, fmt.Errorf("%s.practice_count must be an integer", path)
		}
	}
	if err := canonicalizeList(m, biz, "coverage", "ImportRecordCoverage", path, func(_ map[string]any, _ string) error {
		return nil
	}); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "personal_items", "PersonalInterviewItem", path, func(_ map[string]any, _ string) error {
		return nil
	}); err != nil {
		return nil, err
	}
	err = canonicalizeList(m, biz, "reviews", "ImportRecordReviewEntry", path, func(re map[string]any, rp string) error {
		if rv, ok := re["review"].(map[string]any); ok {
			rb, err := m.ValidateAndFilterObject("ImportRecordReview", rp+".review", rv)
			if err != nil {
				return err
			}
			if err := canonicalizeList(m, rb, "evidence", "ImportRecordEvidence", rp+".review", func(_ map[string]any, _ string) error {
				return nil
			}); err != nil {
				return err
			}
			re["review"] = rb
		}
		return nil
	})
	return biz, err
}

func canonicalizeBatchDraft(m FieldManifest, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, fmt.Errorf("decode batch draft: %w", err)
	}
	biz, err := m.ValidateAndFilterObject("InterviewBatchDraft", "batch-draft", obj)
	if err != nil {
		return nil, err
	}
	if err := normISOKeys(biz, "batch-draft", "updated_at"); err != nil {
		return nil, err
	}
	err = canonicalizeList(m, biz, "drafts", "InterviewBatchDraftItem", "batch-draft", func(d map[string]any, dp string) error {
		return normISOKeys(d, dp, "updated_at")
	})
	return biz, err
}

// ValidateDocument validates a single JSON payload against the named entity in field_manifest.json.
func ValidateDocument(entity string, raw []byte) error {
	m, err := DefaultManifest()
	if err != nil {
		return err
	}
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return err
	}
	_, err = m.ValidateAndFilterObject(entity, entity, obj)
	return err
}
