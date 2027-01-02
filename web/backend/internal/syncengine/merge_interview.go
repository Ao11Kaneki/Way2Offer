package syncengine

import (
	"fmt"
	"sort"
	"strings"

	"way2offer-web/internal/syncproto"
)

func tryMergeInterviewField(entityKind, field string, base any, writes, maxW []fieldWrite) (any, bool, bool) {
	switch {
	case (entityKind == "bank_meta" && (field == "memorization_bank_ids" || field == "starred_question_ids")) ||
		(entityKind == "bank_question" && (field == "personal_seen_in" || field == "seen_in")) ||
		((entityKind == "interview_plan" || entityKind == "interview_memorization") && field == "reviews"):
		return mergeStringORSet(base, writes, maxW), true, false
	case entityKind == "bank_question" && field == "followups":
		return mergeBankFollowups(base, writes, maxW), true, false
	case entityKind == "bank_question" && field == "practice_links":
		return mergeBankPracticeLinks(maxW), true, false
	case entityKind == "interview_memorization" && field == "questions":
		return mergeQuestionsByID(base, writes, maxW), true, false
	case entityKind == "interview_session" && field == "status":
		for _, w := range maxW {
			if fmt.Sprint(w.Value) == "finished" {
				return "finished", true, false
			}
		}
		return maxW[0].Value, true, false
	case entityKind == "interview_session" && (field == "finished_at" || field == "summary"):
		return mergePreferNonEmpty(maxW)
	case entityKind == "interview_session" && field == "events":
		merged, conflict := mergeInterviewSessionEvents(maxW)
		return merged, true, conflict
	case entityKind == "free_session" && field == "active":
		for _, w := range maxW {
			if b, ok := w.Value.(bool); ok && !b {
				return false, true, false
			}
		}
		return maxW[0].Value, true, false
	case entityKind == "free_session" && field == "finishedAt":
		return mergePreferNonEmpty(maxW)
	case entityKind == "free_session" && field == "messages":
		merged, conflict := mergeFreeSessionMessages(maxW)
		return merged, true, conflict
	case entityKind == "free_session" && field == "resultSummary":
		merged, conflict := mergeFreeResultSummary(base, writes, maxW)
		return merged, true, conflict
	}
	return nil, false, false
}

func mergePreferNonEmpty(maxW []fieldWrite) (any, bool, bool) {
	var nonEmpty []fieldWrite
	for _, w := range maxW {
		if w.Value != nil && fmt.Sprint(w.Value) != "" {
			nonEmpty = append(nonEmpty, w)
		}
	}
	if len(nonEmpty) == 0 {
		return maxW[0].Value, true, false
	}
	winBytes, _ := syncproto.CanonicalJSON(nonEmpty[0].Value)
	for _, w := range nonEmpty[1:] {
		wb, _ := syncproto.CanonicalJSON(w.Value)
		if string(wb) != string(winBytes) {
			return nonEmpty[0].Value, true, true
		}
	}
	return nonEmpty[0].Value, true, false
}

func toStringSet(v any) map[string]bool {
	out := map[string]bool{}
	if arr, ok := v.([]any); ok {
		for _, item := range arr {
			if s, ok := item.(string); ok && s != "" {
				out[s] = true
			}
		}
	}
	return out
}

func causalPredecessors(writes []fieldWrite, target fieldWrite) []fieldWrite {
	var preds []fieldWrite
	for _, p := range writes {
		if target.dominates(p.opOrigin) {
			preds = append(preds, p)
		}
	}
	var maxP []fieldWrite
	for _, p := range preds {
		dom := false
		for _, o := range preds {
			if o.dominates(p.opOrigin) {
				dom = true
				break
			}
		}
		if !dom {
			maxP = append(maxP, p)
		}
	}
	return maxP
}

func mergeStringORSet(base any, writes, maxW []fieldWrite) []any {
	curSets := make([]map[string]bool, len(maxW))
	predSets := make([]map[string]bool, len(maxW))
	all := map[string]bool{}
	for i, w := range maxW {
		curSets[i] = toStringSet(w.Value)
		for s := range curSets[i] {
			all[s] = true
		}
		preds := causalPredecessors(writes, w)
		if len(preds) == 0 {
			predSets[i] = toStringSet(base)
		} else {
			predSets[i] = toStringSet(mergeStringORSet(base, writes, preds))
		}
	}
	var kept []string
	for s := range all {
		added, inAll := false, true
		for i := range maxW {
			if curSets[i][s] && !predSets[i][s] {
				added = true
			}
			if !curSets[i][s] {
				inAll = false
			}
		}
		if added || inAll {
			kept = append(kept, s)
		}
	}
	sort.Strings(kept)
	res := make([]any, len(kept))
	for i, s := range kept {
		res[i] = s
	}
	return res
}

func followupKey(item any) (string, map[string]any) {
	switch v := item.(type) {
	case string:
		q := strings.TrimSpace(v)
		if q == "" {
			return "", nil
		}
		return strings.ToLower(q), map[string]any{"q": q, "a": ""}
	case map[string]any:
		q := strings.TrimSpace(strVal(v["q"]))
		if q == "" {
			return "", nil
		}
		cp := make(map[string]any, len(v))
		for k, val := range v {
			cp[k] = val
		}
		return strings.ToLower(q), cp
	}
	return "", nil
}

func extractFollowupMap(v any) map[string]map[string]any {
	out := map[string]map[string]any{}
	arr, ok := v.([]any)
	if !ok {
		return out
	}
	for _, item := range arr {
		k, fm := followupKey(item)
		if k != "" && fm != nil {
			out[k] = fm
		}
	}
	return out
}

func extractFollowupSetField(v any, key, field string) any {
	if fm, ok := extractFollowupMap(v)[key]; ok {
		return fm[field]
	}
	return nil
}

func mergeBankFollowups(base any, writes, maxW []fieldWrite) []any {
	if len(maxW) == 0 {
		return nil
	}
	if len(maxW) == 1 {
		if arr, ok := maxW[0].Value.([]any); ok {
			return arr
		}
		return nil
	}
	order := []string{}
	byKey := map[string]map[string]any{}
	for _, w := range maxW {
		arr, ok := w.Value.([]any)
		if !ok {
			continue
		}
		for _, item := range arr {
			k, fm := followupKey(item)
			if k == "" || fm == nil {
				continue
			}
			if _, exists := byKey[k]; !exists {
				order = append(order, k)
				byKey[k] = fm
			}
		}
	}
	res := make([]any, 0, len(order))
	for _, k := range order {
		merged := byKey[k]
		for _, setField := range []string{"seen_in", "personal_seen_in"} {
			subWrites := make([]fieldWrite, len(writes))
			for i, w := range writes {
				subWrites[i] = fieldWrite{opOrigin: w.opOrigin, Value: extractFollowupSetField(w.Value, k, setField)}
			}
			subMax := make([]fieldWrite, len(maxW))
			for i, w := range maxW {
				subMax[i] = fieldWrite{opOrigin: w.opOrigin, Value: extractFollowupSetField(w.Value, k, setField)}
			}
			mergedSet := mergeStringORSet(extractFollowupSetField(base, k, setField), subWrites, subMax)
			if len(mergedSet) > 0 {
				merged[setField] = mergedSet
			} else {
				delete(merged, setField)
			}
		}
		res = append(res, merged)
	}
	return res
}

func practiceLinkKey(item any) (string, map[string]any) {
	m, ok := item.(map[string]any)
	if !ok {
		return "", nil
	}
	kind := strings.TrimSpace(strVal(m["kind"]))
	if kind == "" {
		kind = "project"
	}
	id := strings.TrimSpace(strVal(m["entity_id"]))
	if id == "" {
		id = strings.TrimSpace(strVal(m["entity_name"]))
	}
	if id == "" {
		return "", nil
	}
	cp := make(map[string]any, len(m))
	for k, v := range m {
		cp[k] = v
	}
	return strings.ToLower(kind + ":" + id), cp
}

func mergeBankPracticeLinks(maxW []fieldWrite) []any {
	if len(maxW) == 0 {
		return nil
	}
	if len(maxW) == 1 {
		if arr, ok := maxW[0].Value.([]any); ok {
			return arr
		}
		return nil
	}
	order := []string{}
	byKey := map[string]map[string]any{}
	for _, w := range maxW {
		arr, ok := w.Value.([]any)
		if !ok {
			continue
		}
		for _, item := range arr {
			k, pm := practiceLinkKey(item)
			if k == "" || pm == nil {
				continue
			}
			if _, exists := byKey[k]; !exists {
				order = append(order, k)
				byKey[k] = pm
			}
		}
	}
	res := make([]any, 0, len(order))
	for _, k := range order {
		res = append(res, byKey[k])
	}
	return res
}
