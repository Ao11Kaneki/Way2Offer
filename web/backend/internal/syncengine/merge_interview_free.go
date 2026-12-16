package syncengine

import (
	"sort"
	"strings"

	"way2offer-web/internal/syncproto"
)

func mergeQuestionsByID(base any, writes, maxW []fieldWrite) []any {
	byID := map[string]map[string]any{}
	toIDSlice := func(v any, prefer bool) []any {
		arr, _ := v.([]any)
		ids := make([]any, 0, len(arr))
		for _, item := range arr {
			if m, ok := item.(map[string]any); ok {
				if id := strVal(m["id"]); id != "" {
					ids = append(ids, id)
					if prefer || byID[id] == nil {
						byID[id] = cloneFields(m)
					}
				}
			}
		}
		return ids
	}
	baseIDs := toIDSlice(base, false)
	wIDs := make([]fieldWrite, len(writes))
	for i, w := range writes {
		wIDs[i] = fieldWrite{opOrigin: w.opOrigin, Value: toIDSlice(w.Value, false)}
	}
	mIDs := make([]fieldWrite, len(maxW))
	for i := len(maxW) - 1; i >= 0; i-- {
		mIDs[i] = fieldWrite{opOrigin: maxW[i].opOrigin, Value: toIDSlice(maxW[i].Value, true)}
	}
	kept := mergeStringORSet(baseIDs, wIDs, mIDs)
	out := make([]any, 0, len(kept))
	for _, rawID := range kept {
		if m, ok := byID[strVal(rawID)]; ok {
			out = append(out, m)
		}
	}
	return out
}

func turnID(m map[string]any) string {
	return strings.ToLower(strVal(m["id"]))
}

func isTurnPrefix(short, long []map[string]any) bool {
	if len(short) > len(long) {
		return false
	}
	for i := range short {
		if turnID(short[i]) != turnID(long[i]) {
			return false
		}
	}
	return true
}

func mergeFreeSessionMessages(maxW []fieldWrite) ([]any, bool) {
	lists := make([][]map[string]any, 0, len(maxW))
	for _, w := range maxW {
		arr, _ := w.Value.([]any)
		var seq []map[string]any
		seen := map[string]bool{}
		for _, item := range arr {
			if m, ok := item.(map[string]any); ok {
				id := turnID(m)
				if id == "" || seen[id] {
					continue
				}
				seen[id] = true
				seq = append(seq, cloneFields(m))
			}
		}
		lists = append(lists, seq)
	}
	if len(lists) == 0 {
		return []any{}, false
	}
	// If one branch is a strict superset prefix-extension of all others, take it with zero conflict.
	longest := lists[0]
	for _, l := range lists[1:] {
		if len(l) > len(longest) {
			longest = l
		}
	}
	allPrefix := true
	for _, l := range lists {
		if !isTurnPrefix(l, longest) {
			allPrefix = false
			break
		}
	}
	if allPrefix {
		out := make([]any, len(longest))
		for i, m := range longest {
			out[i] = m
		}
		return out, false
	}

	// Find common prefix length across all branches, then append all divergent turns deduplicated by ID.
	prefixLen := 0
	for {
		if prefixLen >= len(lists[0]) {
			break
		}
		wantID := turnID(lists[0][prefixLen])
		match := true
		for _, l := range lists[1:] {
			if prefixLen >= len(l) || turnID(l[prefixLen]) != wantID {
				match = false
				break
			}
		}
		if !match {
			break
		}
		prefixLen++
	}
	out := make([]any, 0)
	seen := map[string]bool{}
	for i := 0; i < prefixLen; i++ {
		out = append(out, lists[0][i])
		seen[turnID(lists[0][i])] = true
	}
	var tail []map[string]any
	for _, l := range lists {
		for _, m := range l[prefixLen:] {
			id := turnID(m)
			if !seen[id] {
				seen[id] = true
				tail = append(tail, m)
			}
		}
	}
	sort.Slice(tail, func(i, j int) bool {
		ti, tj := toInt64Any(tail[i]["createdAt"]), toInt64Any(tail[j]["createdAt"])
		if ti != tj {
			return ti < tj
		}
		return turnID(tail[i]) < turnID(tail[j])
	})
	for _, m := range tail {
		out = append(out, m)
	}
	return out, true
}

func commonAncestorValue(base any, writes, maxW []fieldWrite) any {
	var common []fieldWrite
	for _, p := range writes {
		ok := true
		for _, w := range maxW {
			if !w.dominates(p.opOrigin) {
				ok = false
				break
			}
		}
		if ok {
			common = append(common, p)
		}
	}
	var best *fieldWrite
	for i := range common {
		dom := false
		for j := range common {
			if common[j].dominates(common[i].opOrigin) {
				dom = true
				break
			}
		}
		if !dom && (best == nil || common[i].tieBreakGreater(best.opOrigin)) {
			best = &common[i]
		}
	}
	if best != nil {
		return best.Value
	}
	return base
}

func mergeFreeResultSummary(base any, writes, maxW []fieldWrite) (any, bool) {
	var nonNil []map[string]any
	for _, w := range maxW {
		if m, ok := w.Value.(map[string]any); ok && len(m) > 0 {
			nonNil = append(nonNil, m)
		}
	}
	if len(nonNil) == 0 {
		return nil, false
	}
	if len(nonNil) == 1 {
		return cloneFields(nonNil[0]), false
	}
	out := cloneFields(nonNil[0])
	conflict := false
	baseMap, _ := commonAncestorValue(base, writes, maxW).(map[string]any)
	baseQ := indexFreeQuestions(baseMap)
	for _, other := range nonNil[1:] {
		for k, v := range other {
			if k == "questions" {
				continue
			}
			b1, _ := syncproto.CanonicalJSON(out[k])
			b2, _ := syncproto.CanonicalJSON(v)
			if string(b1) != string(b2) {
				conflict = true
			}
		}
	}
	mergedQs, qConf := mergeFreeReviewQuestions(baseQ, nonNil)
	if mergedQs != nil {
		out["questions"] = mergedQs
	}
	return out, conflict || qConf
}

func indexFreeQuestions(sum map[string]any) map[string]map[string]any {
	out := map[string]map[string]any{}
	if sum == nil {
		return out
	}
	if arr, ok := sum["questions"].([]any); ok {
		for _, item := range arr {
			if m, ok := item.(map[string]any); ok {
				if id := turnID(m); id != "" {
					out[id] = m
				}
			}
		}
	}
	return out
}

func mergeFreeReviewQuestions(baseQ map[string]map[string]any, summaries []map[string]any) ([]any, bool) {
	arr0, ok := summaries[0]["questions"].([]any)
	if !ok {
		return nil, false
	}
	order := make([]string, 0, len(arr0))
	merged := map[string]map[string]any{}
	for _, item := range arr0 {
		if m, ok := item.(map[string]any); ok {
			if id := turnID(m); id != "" {
				order = append(order, id)
				merged[id] = cloneFields(m)
			}
		}
	}
	conflict := false
	for _, sum := range summaries[1:] {
		idx := indexFreeQuestions(sum)
		for id, qm := range idx {
			cur, exists := merged[id]
			if !exists {
				order = append(order, id)
				merged[id] = cloneFields(qm)
				continue
			}
			b1, _ := syncproto.CanonicalJSON(cur)
			b2, _ := syncproto.CanonicalJSON(qm)
			if string(b1) == string(b2) {
				continue
			}
			// Auto-merge disjoint mastered toggles relative to base without conflict.
			c1, c2 := cloneFields(cur), cloneFields(qm)
			delete(c1, "mastered")
			delete(c2, "mastered")
			nb1, _ := syncproto.CanonicalJSON(c1)
			nb2, _ := syncproto.CanonicalJSON(c2)
			if string(nb1) != string(nb2) {
				conflict = true
				continue
			}
			bm := baseQ[id]["mastered"]
			if cur["mastered"] == bm && qm["mastered"] != bm {
				cur["mastered"] = qm["mastered"]
			} else if cur["mastered"] != bm && qm["mastered"] != bm && cur["mastered"] != qm["mastered"] {
				conflict = true
			}
		}
	}
	out := make([]any, 0, len(order))
	for _, id := range order {
		out = append(out, merged[id])
	}
	return out, conflict
}
