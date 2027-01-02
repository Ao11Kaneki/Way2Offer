package syncengine

import (
	"fmt"
	"sort"
	"strconv"
	"strings"
)

type questionIDAssignment struct {
	UID           string
	CreatorDevice string
	OldID         string
	NewID         string
}

// reconcileBankQuestionIDs deterministically resolves display-ID collisions (e.g. two offline
// devices both creating "BG-301") by stable syncUID order, reallocating free IDs in the same
// prefix and rewriting structured references owned by the reassigned device (Section 7 / T08).
func reconcileBankQuestionIDs(
	qFieldsByUID map[string]map[string]any,
	qCreatorByUID map[string]string,
	piCreatorByID map[string]string,
	bank map[string]any,
) []questionIDAssignment {
	byID := map[string][]string{}
	usedIDs := map[string]bool{}
	for uid, fields := range qFieldsByUID {
		id := fmt.Sprint(fields["id"])
		if id == "" || id == "<nil>" {
			continue
		}
		byID[id] = append(byID[id], uid)
		usedIDs[id] = true
	}

	collidingIDs := make([]string, 0)
	for id, uids := range byID {
		if len(uids) > 1 {
			collidingIDs = append(collidingIDs, id)
		}
	}
	if len(collidingIDs) == 0 {
		return nil
	}
	sort.Strings(collidingIDs)

	var reassigned []questionIDAssignment
	// deviceID -> oldID -> newID (for structured references originating on that device)
	devRewrite := map[string]map[string]string{}

	for _, oldID := range collidingIDs {
		uids := byID[oldID]
		sort.Strings(uids) // deterministic across all arrival orders!
		for _, uid := range uids[1:] {
			newID := nextFreeQuestionID(oldID, usedIDs)
			usedIDs[newID] = true
			qFieldsByUID[uid]["id"] = newID
			dev := qCreatorByUID[uid]
			reassigned = append(reassigned, questionIDAssignment{
				UID: uid, CreatorDevice: dev, OldID: oldID, NewID: newID,
			})
			if dev != "" {
				if devRewrite[dev] == nil {
					devRewrite[dev] = map[string]string{}
				}
				devRewrite[dev][oldID] = newID
			}
		}
	}

	// Rewrite structured references inside bank.json for reassigned creator devices.
	for uid, fields := range qFieldsByUID {
		if rw := devRewrite[qCreatorByUID[uid]]; len(rw) > 0 {
			rewriteStringSliceField(fields, "related_ids", rw)
			if pls, ok := fields["practice_links"].([]any); ok {
				for _, item := range pls {
					if pl, ok := item.(map[string]any); ok {
						rewriteStringSliceField(pl, "question_ids", rw)
					}
				}
			}
		}
	}
	if pis, ok := bank["personal_interviews"].([]any); ok {
		for _, item := range pis {
			pi, ok := item.(map[string]any)
			if !ok {
				continue
			}
			rw := devRewrite[piCreatorByID[fmt.Sprint(pi["id"])]]
			if len(rw) == 0 {
				continue
			}
			rewriteStringSliceField(pi, "question_ids", rw)
			if items, ok := pi["items"].([]any); ok {
				for _, it := range items {
					if im, ok := it.(map[string]any); ok {
						if qid, ok := im["question_id"].(string); ok {
							if mapped, hit := rw[qid]; hit {
								im["question_id"] = mapped
							}
						}
						rewriteStringSliceField(im, "linked_question_ids", rw)
						if frefs, ok := im["linked_followups"].([]any); ok {
							for _, fr := range frefs {
								if fm, ok := fr.(map[string]any); ok {
									if qid, ok := fm["question_id"].(string); ok {
										if mapped, hit := rw[qid]; hit {
											fm["question_id"] = mapped
										}
									}
								}
							}
						}
					}
				}
			}
		}
	}
	return reassigned
}

func nextFreeQuestionID(baseID string, used map[string]bool) string {
	idx := strings.LastIndexByte(baseID, '-')
	prefix := baseID
	width := 3
	num := 1
	if idx > 0 {
		prefix = baseID[:idx]
		tail := baseID[idx+1:]
		if n, err := strconv.Atoi(tail); err == nil {
			num = n + 1
			if len(tail) > width {
				width = len(tail)
			}
		}
	}
	for {
		cand := fmt.Sprintf("%s-%0*d", prefix, width, num)
		if !used[cand] {
			return cand
		}
		num++
	}
}

func rewriteStringSliceField(m map[string]any, key string, rw map[string]string) bool {
	arr, ok := m[key].([]any)
	if !ok {
		return false
	}
	changed := false
	for i, v := range arr {
		if s, ok := v.(string); ok {
			if mapped, hit := rw[s]; hit && mapped != s {
				arr[i] = mapped
				changed = true
			}
		}
	}
	return changed
}

func rewriteInterviewDocQuestionRefs(kind string, doc map[string]any, rw map[string]string) bool {
	if doc == nil || len(rw) == 0 {
		return false
	}
	changed := false
	switch kind {
	case "interview_plan":
		if rewriteStringSliceField(doc, "items", rw) {
			changed = true
		}
		if rewriteStringSliceField(doc, "reviews", rw) {
			changed = true
		}
	case "interview_memorization":
		if rewriteStringSliceField(doc, "reviews", rw) {
			changed = true
		}
		if qs, ok := doc["questions"].([]any); ok {
			for _, item := range qs {
				if qm, ok := item.(map[string]any); ok {
					if qid, ok := qm["id"].(string); ok {
						if mapped, hit := rw[qid]; hit && mapped != qid {
							qm["id"] = mapped
							changed = true
						}
					}
				}
			}
		}
		if jm, ok := doc["jd_matches"].(map[string]any); ok {
			remapped := make(map[string]any, len(jm))
			for qid, val := range jm {
				if mapped, hit := rw[qid]; hit && mapped != qid {
					remapped[mapped] = val
					changed = true
				} else {
					remapped[qid] = val
				}
			}
			if changed {
				doc["jd_matches"] = remapped
			}
		}
	case "interview_session":
		if pm, ok := doc["plan"].(map[string]any); ok {
			if rewriteStringSliceField(pm, "items", rw) {
				changed = true
			}
			if rewriteStringSliceField(pm, "reviews", rw) {
				changed = true
			}
		}
		if evs, ok := doc["events"].([]any); ok {
			for _, item := range evs {
				em, ok := item.(map[string]any)
				if !ok {
					continue
				}
				for _, k := range []string{"question_id", "parent_question_id"} {
					if qid, ok := em[k].(string); ok {
						if mapped, hit := rw[qid]; hit && mapped != qid {
							em[k] = mapped
							changed = true
						}
					}
				}
				if snap, ok := em["reference_snapshot"].(map[string]any); ok {
					if qid, ok := snap["id"].(string); ok {
						if mapped, hit := rw[qid]; hit && mapped != qid {
							snap["id"] = mapped
							changed = true
						}
					}
				}
			}
		}
	}
	return changed
}
