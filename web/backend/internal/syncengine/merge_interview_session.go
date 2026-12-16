package syncengine

import (
	"fmt"
	"sort"
	"strconv"
	"strings"

	"way2offer-web/internal/syncproto"
)

var sessionGradeKeys = []string{
	"score", "feedback", "missed", "improved",
	"graded_at", "grading_source", "grading_rubric", "grading_model",
}

func eventHasGrade(ev map[string]any) bool {
	if ev["score"] != nil {
		return true
	}
	return ev["graded_at"] != nil && fmt.Sprint(ev["graded_at"]) != ""
}

func eventGradeTuple(ev map[string]any) map[string]any {
	out := map[string]any{}
	for _, k := range sessionGradeKeys {
		if v, ok := ev[k]; ok && v != nil && fmt.Sprint(v) != "" {
			out[k] = v
		}
	}
	return out
}

func sameEventQuestion(a, b map[string]any) bool {
	qa, qb := fmt.Sprint(a["question_id"]), fmt.Sprint(b["question_id"])
	if qa != "" && qa != "<nil>" && qb != "" && qb != "<nil>" {
		return qa == qb
	}
	return fmt.Sprint(a["parent_question_id"]) == fmt.Sprint(b["parent_question_id"]) &&
		fmt.Sprint(a["title"]) == fmt.Sprint(b["title"])
}

func mergeSameInterviewEvent(a, b map[string]any) (map[string]any, bool) {
	ab, _ := syncproto.CanonicalJSON(a)
	bb, _ := syncproto.CanonicalJSON(b)
	if string(ab) == string(bb) {
		return cloneFields(a), false
	}
	dispA, dispB := strVal(a["disposition"]), strVal(b["disposition"])
	if dispA == "" && dispB != "" {
		return cloneFields(b), false
	}
	if dispA != "" && dispB == "" {
		return cloneFields(a), false
	}
	if dispA != dispB || strVal(a["answer_text"]) != strVal(b["answer_text"]) {
		if !eventHasGrade(a) && eventHasGrade(b) {
			return cloneFields(b), true
		}
		return cloneFields(a), true
	}
	ga, gb := eventHasGrade(a), eventHasGrade(b)
	if !ga && gb {
		out := cloneFields(a)
		for k, v := range eventGradeTuple(b) {
			out[k] = v
		}
		return out, false
	}
	if ga && !gb {
		return cloneFields(a), false
	}
	if ga && gb {
		t1, _ := syncproto.CanonicalJSON(eventGradeTuple(a))
		t2, _ := syncproto.CanonicalJSON(eventGradeTuple(b))
		if string(t1) != string(t2) {
			return cloneFields(a), true
		}
	}
	return cloneFields(a), false
}

func mergeInterviewSessionEvents(maxW []fieldWrite) ([]any, bool) {
	byID := map[string]map[string]any{}
	usedIDs := map[string]bool{}
	conflict := false
	for _, w := range maxW {
		arr, _ := w.Value.([]any)
		for _, item := range arr {
			ev, ok := item.(map[string]any)
			if !ok {
				continue
			}
			eid := strVal(ev["event_id"])
			if eid == "" {
				continue
			}
			existing, exists := byID[eid]
			if !exists {
				byID[eid] = cloneFields(ev)
				usedIDs[eid] = true
				continue
			}
			if sameEventQuestion(existing, ev) {
				merged, c := mergeSameInterviewEvent(existing, ev)
				byID[eid] = merged
				if c {
					conflict = true
				}
				continue
			}
			// Concurrent distinct questions assigned the same sequential event_id: preserve both branches.
			sig := strVal(ev["question_id"]) + "|" + strVal(ev["title"]) + "|" + fmt.Sprint(ev["asked_at"])
			branchID := eid + "-b-" + syncproto.SHA256Hex([]byte(sig))[:6]
			for idx := 2; usedIDs[branchID]; idx++ {
				branchID = fmt.Sprintf("%s-b-%s-%d", eid, syncproto.SHA256Hex([]byte(sig))[:6], idx)
			}
			cp := cloneFields(ev)
			cp["event_id"] = branchID
			byID[branchID] = cp
			usedIDs[branchID] = true
		}
	}
	return orderSessionEvents(byID), conflict
}

func orderSessionEvents(byID map[string]map[string]any) []any {
	var roots []map[string]any
	followupsByParent := map[string][]map[string]any{}
	for _, ev := range byID {
		pid := strVal(ev["parent_question_id"])
		if pid != "" {
			followupsByParent[pid] = append(followupsByParent[pid], ev)
		} else {
			roots = append(roots, ev)
		}
	}
	sortEv := func(list []map[string]any) {
		sort.Slice(list, func(i, j int) bool {
			ri, rj := eventRoundOrder(strVal(list[i]["event_id"])), eventRoundOrder(strVal(list[j]["event_id"]))
			if ri != rj {
				return ri < rj
			}
			bi, bj := strings.Contains(strVal(list[i]["event_id"]), "-b-"), strings.Contains(strVal(list[j]["event_id"]), "-b-")
			if bi != bj {
				return !bi
			}
			ti, tj := toInt64Any(list[i]["asked_at"]), toInt64Any(list[j]["asked_at"])
			if ti != tj {
				return ti < tj
			}
			return strVal(list[i]["event_id"]) < strVal(list[j]["event_id"])
		})
	}
	sortEv(roots)
	out := make([]any, 0, len(byID))
	placedParent := map[string]bool{}
	for _, r := range roots {
		out = append(out, r)
		qid := strVal(r["question_id"])
		if qid != "" && !placedParent[qid] {
			placedParent[qid] = true
			if fs := followupsByParent[qid]; len(fs) > 0 {
				sortEv(fs)
				for _, f := range fs {
					out = append(out, f)
				}
			}
		}
	}
	var orphanKeys []string
	for pid := range followupsByParent {
		if !placedParent[pid] {
			orphanKeys = append(orphanKeys, pid)
		}
	}
	sort.Strings(orphanKeys)
	for _, pid := range orphanKeys {
		fs := followupsByParent[pid]
		sortEv(fs)
		for _, f := range fs {
			out = append(out, f)
		}
	}
	return out
}

func eventRoundOrder(eid string) int {
	base := strings.SplitN(eid, "-b-", 2)[0]
	if strings.HasPrefix(base, "Q") {
		if n, err := strconv.Atoi(base[1:]); err == nil {
			return n
		}
	}
	return 1 << 30
}

func strVal(v any) string {
	if s, ok := v.(string); ok {
		return s
	}
	return ""
}
