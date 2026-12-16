package syncproto

func canonicalizePlan(m FieldManifest, path string, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("Plan", path, obj)
	if err != nil {
		return nil, err
	}
	if v, ok := biz["reviews"]; ok {
		biz["reviews"] = sortStringList(v, false)
	}
	return biz, nil
}

func canonicalizeSession(m FieldManifest, path string, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("InterviewSession", path, obj)
	if err != nil {
		return nil, err
	}
	if err := normISOKeys(biz, path, "created_at", "finished_at"); err != nil {
		return nil, err
	}
	if pm, ok := biz["plan"].(map[string]any); ok {
		pb, err := m.ValidateAndFilterObject("Plan", path+".plan", pm)
		if err != nil {
			return nil, err
		}
		if v, exists := pb["reviews"]; exists {
			pb["reviews"] = sortStringList(v, false)
		}
		biz["plan"] = pb
	}
	err = canonicalizeList(m, biz, "events", "InterviewEvent", path, func(ev map[string]any, ep string) error {
		if err := normISOKeys(ev, ep, "asked_at", "assessed_at", "graded_at"); err != nil {
			return err
		}
		if snap, ok := ev["reference_snapshot"].(map[string]any); ok && len(snap) > 0 {
			sb, err := m.ValidateAndFilterObject("BankQuestion", ep+".reference_snapshot", snap)
			if err != nil {
				return err
			}
			if err := canonicalizeBankQuestion(m, sb, ep+".reference_snapshot"); err != nil {
				return err
			}
			ev["reference_snapshot"] = sb
		}
		return nil
	})
	return biz, err
}

func canonicalizeMemorization(m FieldManifest, path string, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("InterviewMemorization", path, obj)
	if err != nil {
		return nil, err
	}
	if err := normISOKeys(biz, path, "created_at"); err != nil {
		return nil, err
	}
	if v, ok := biz["reviews"]; ok {
		biz["reviews"] = sortStringList(v, false)
	}
	if jm, ok := biz["jd_matches"].(map[string]any); ok {
		out := make(map[string]any, len(jm))
		for qid, rawMatch := range jm {
			mm, ok := rawMatch.(map[string]any)
			if !ok {
				continue
			}
			fb, err := m.ValidateAndFilterObject("JDQuestionMatch", path+".jd_matches."+qid, mm)
			if err != nil {
				return nil, err
			}
			out[qid] = fb
		}
		biz["jd_matches"] = out
	}
	err = canonicalizeList(m, biz, "questions", "BankQuestion", path, func(q map[string]any, qp string) error {
		return canonicalizeBankQuestion(m, q, qp)
	})
	return biz, err
}

func canonicalizeFreeSession(m FieldManifest, path string, raw []byte) (map[string]any, error) {
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, err
	}
	biz, err := m.ValidateAndFilterObject("FreeSession", path, obj)
	if err != nil {
		return nil, err
	}
	if err := normISOKeys(biz, path, "createdAt", "finishedAt"); err != nil {
		return nil, err
	}
	if err := canonicalizeList(m, biz, "messages", "FreeTurn", path, func(t map[string]any, tp string) error {
		if s, ok := t["id"].(string); ok {
			t["id"] = normUUID(s)
		}
		return normISOKeys(t, tp, "createdAt")
	}); err != nil {
		return nil, err
	}
	if rs, ok := biz["resultSummary"].(map[string]any); ok {
		rb, err := m.ValidateAndFilterObject("FreeResultSummary", path+".resultSummary", rs)
		if err != nil {
			return nil, err
		}
		if err := canonicalizeList(m, rb, "questions", "FreeQuestionReview", path+".resultSummary", func(q map[string]any, qp string) error {
			if s, ok := q["id"].(string); ok {
				q["id"] = normUUID(s)
			}
			return canonicalizeList(m, q, "followUpAnswers", "FreeFollowUpAnswer", qp, func(_ map[string]any, _ string) error {
				return nil
			})
		}); err != nil {
			return nil, err
		}
		if err := canonicalizeList(m, rb, "weakNotes", "FreeWeakNote", path+".resultSummary", func(w map[string]any, _ string) error {
			if s, ok := w["id"].(string); ok {
				w["id"] = normUUID(s)
			}
			return nil
		}); err != nil {
			return nil, err
		}
		biz["resultSummary"] = rb
	}
	return biz, nil
}
