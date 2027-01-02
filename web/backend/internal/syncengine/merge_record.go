package syncengine

import (
	"encoding/json"
	"fmt"
	"sort"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/syncproto"
)

type fieldWrite struct {
	opOrigin
	Value any `json:"value"`
}

type deleteWrite struct {
	opOrigin
	Restored bool `json:"restored,omitempty"`
}

type recordLedger struct {
	CreatorDevice string                  `json:"creatorDevice,omitempty"`
	Base          map[string]any          `json:"base"`
	Fields        map[string][]fieldWrite `json:"fields"`
	Deletes       []deleteWrite           `json:"deletes,omitempty"`
}

func (l *recordLedger) addPatch(origin opOrigin, fields map[string]any) {
	if l.Fields == nil {
		l.Fields = map[string][]fieldWrite{}
	}
	for k, v := range fields {
		dup := false
		for _, w := range l.Fields[k] {
			if w.OpID == origin.OpID {
				dup = true
				break
			}
		}
		if !dup {
			l.Fields[k] = append(l.Fields[k], fieldWrite{opOrigin: origin, Value: v})
		}
	}
}

func (l *recordLedger) addDelete(origin opOrigin, restored bool) {
	for _, d := range l.Deletes {
		if d.OpID == origin.OpID {
			return
		}
	}
	l.Deletes = append(l.Deletes, deleteWrite{opOrigin: origin, Restored: restored})
}

func (l *recordLedger) stampSeq(deviceID string, seq uint64) {
	for k, writes := range l.Fields {
		for i := range writes {
			if writes[i].DeviceID == deviceID && writes[i].Seq == 0 {
				writes[i].Seq = seq
			}
		}
		l.Fields[k] = writes
	}
	for i := range l.Deletes {
		if l.Deletes[i].DeviceID == deviceID && l.Deletes[i].Seq == 0 {
			l.Deletes[i].Seq = seq
		}
	}
}

func (l *recordLedger) hasActiveDeleteDominatedBy(origin opOrigin) bool {
	if len(l.Deletes) == 0 {
		return false
	}
	hasUnrestored := false
	for _, d := range l.Deletes {
		if !d.Restored {
			hasUnrestored = true
		}
		if !origin.dominates(d.opOrigin) {
			return false
		}
	}
	return hasUnrestored
}

func needsMergeHistory(entityKind, field string) bool {
	switch field {
	case "content", "note", "objectID",
		"memorization_bank_ids", "starred_question_ids", "personal_seen_in", "seen_in", "followups", "practice_links",
		"reviews", "questions", "resultSummary", "events", "messages":
		return true
	}
	return entityKind == "library_file" && field == "sha256"
}

// compact prunes causally dominated historical writes so entity ledgers stay O(1)
// in steady state while preserving maximal writes and immediate ancestors needed for
// 3-way text merge and interview OR-set / list merges.
func (l *recordLedger) compact(entityKind string) {
	if l.CreatorDevice == "" {
		l.CreatorDevice = ledgerCreatorDevice(l)
	}
	for k, writes := range l.Fields {
		if len(writes) <= 1 {
			continue
		}
		var keep, dominated []fieldWrite
		for _, w := range writes {
			dom := false
			if w.Seq > 0 {
				for _, other := range writes {
					if other.Seq > 0 && other.dominates(w.opOrigin) {
						dom = true
						break
					}
				}
			}
			if dom {
				dominated = append(dominated, w)
			} else {
				keep = append(keep, w)
			}
		}
		if len(dominated) == 0 {
			continue
		}
		if !needsMergeHistory(entityKind, k) {
			l.Fields[k] = keep
			continue
		}
		// Keep depth-1 maximal ancestors among dominated writes (capped at 4) for 3-way/OR-set merge.
		var depth1 []fieldWrite
		for _, d := range dominated {
			dom := false
			for _, other := range dominated {
				if other.dominates(d.opOrigin) {
					dom = true
					break
				}
			}
			if !dom {
				depth1 = append(depth1, d)
			}
		}
		sort.Slice(depth1, func(i, j int) bool { return depth1[i].tieBreakGreater(depth1[j].opOrigin) })
		if len(depth1) > 4 {
			depth1 = depth1[:4]
		}
		l.Fields[k] = append(keep, depth1...)
	}
	if len(l.Deletes) > 1 {
		var keepDel []deleteWrite
		for _, d := range l.Deletes {
			dom := false
			if d.Seq > 0 {
				for _, other := range l.Deletes {
					if other.Seq > 0 && other.dominates(d.opOrigin) {
						dom = true
						break
					}
				}
			}
			if !dom {
				keepDel = append(keepDel, d)
			}
		}
		l.Deletes = keepDel
	}
}

func conflictIDPrefix(entityKind, uid string) (recordPrefix, deleteID string) {
	if entityKind == "" || entityKind == "task_record" {
		return "record:" + uid + ":", "delete:" + uid
	}
	return "record:" + entityKind + ":" + uid + ":", "delete:" + entityKind + ":" + uid
}

func (l *recordLedger) evaluate(repoID, entityKind, uid string, epoch int64) (merged map[string]any, deleted bool, tomb *tombstoneRow, conflicts []ConflictRow) {
	recPrefix, delConflictID := conflictIDPrefix(entityKind, uid)
	tombKind := entityKind
	if tombKind == "" {
		tombKind = "task_record"
	}
	merged = map[string]any{}
	for k, v := range l.Base {
		merged[k] = v
	}

	keys := make([]string, 0, len(l.Fields))
	for k := range l.Fields {
		keys = append(keys, k)
	}
	sort.Strings(keys)

	var allMaxWrites []fieldWrite
	for _, k := range keys {
		writes := l.Fields[k]
		maxW := make([]fieldWrite, 0, len(writes))
		for _, w := range writes {
			dominated := false
			for _, other := range writes {
				if other.dominates(w.opOrigin) {
					dominated = true
					break
				}
			}
			if !dominated {
				maxW = append(maxW, w)
			}
		}
		if len(maxW) == 0 {
			continue
		}
		sort.Slice(maxW, func(i, j int) bool { return maxW[i].tieBreakGreater(maxW[j].opOrigin) })
		allMaxWrites = append(allMaxWrites, maxW...)
		merged[k] = maxW[0].Value

		// Check if multiple maximal writes disagree on canonical value.
		winBytes, _ := syncproto.CanonicalJSON(maxW[0].Value)
		disagree := false
		variants := map[string]any{}
		for _, w := range maxW {
			wb, _ := syncproto.CanonicalJSON(w.Value)
			if string(wb) != string(winBytes) {
				disagree = true
			}
			variants[fmt.Sprintf("%s:%s", w.DeviceID, w.OpID)] = w.Value
		}
		if disagree {
			if metaMerged, handled := tryMergeMetadataField(k, maxW); handled {
				merged[k] = metaMerged
				disagree = false
			} else if ivMerged, handled, stillConf := tryMergeInterviewField(entityKind, k, l.Base[k], writes, maxW); handled {
				merged[k] = ivMerged
				disagree = stillConf
			} else if (k == "content" || k == "note") && len(maxW) == 2 {
				// Auto-merge strictly disjoint 3-way text edits for content/note fields (Section 7).
				s1, ok1 := maxW[0].Value.(string)
				s2, ok2 := maxW[1].Value.(string)
				baseStr := commonAncestorStringBase(l.Base[k], writes, maxW[0].opOrigin, maxW[1].opOrigin)
				if ok1 && ok2 {
					if autoMerged, ok := tryDisjointTextMerge(baseStr, s1, s2); ok {
						merged[k] = autoMerged
						disagree = false
					}
				}
			}
		}
		if disagree {
			varBytes, _ := syncproto.CanonicalJSON(variants)
			baseBytes, _ := syncproto.CanonicalJSON(map[string]any{k: l.Base[k]})
			conflicts = append(conflicts, ConflictRow{
				ConflictID: recPrefix + k,
				RepoID:     repoID,
				UID:        uid,
				Base:       string(baseBytes),
				Variants:   string(varBytes),
			})
		}
	}

	// Evaluate deletes / restores via maximal deleteWrite.
	if len(l.Deletes) > 0 {
		maxD := make([]deleteWrite, 0, len(l.Deletes))
		for _, d := range l.Deletes {
			dominated := false
			for _, other := range l.Deletes {
				if other.dominates(d.opOrigin) {
					dominated = true
					break
				}
			}
			if !dominated {
				maxD = append(maxD, d)
			}
		}
		sort.Slice(maxD, func(i, j int) bool { return maxD[i].tieBreakGreater(maxD[j].opOrigin) })
		winDel := maxD[0]
		if !winDel.Restored {
			deleted = true
			tomb = &tombstoneRow{
				Kind:          tombKind,
				UID:           uid,
				DeleteVersion: fmt.Sprintf("%s:%d", winDel.DeviceID, winDel.Seq),
				Epoch:         epoch,
			}
			// If any field write is concurrent with winDel, record delete-vs-edit conflict!
			concurrentEdit := false
			for _, w := range allMaxWrites {
				if !winDel.dominates(w.opOrigin) {
					concurrentEdit = true
					break
				}
			}
			if concurrentEdit {
				baseBytes, _ := syncproto.CanonicalJSON(l.Base)
				varBytes, _ := syncproto.CanonicalJSON(map[string]any{
					"deleted": map[string]any{"deviceID": winDel.DeviceID, "opID": winDel.OpID},
					"edited":  merged,
				})
				conflicts = append(conflicts, ConflictRow{
					ConflictID: delConflictID,
					RepoID:     repoID,
					UID:        uid,
					Base:       string(baseBytes),
					Variants:   string(varBytes),
				})
			}
		} else {
			resBytes, _ := json.Marshal(map[string]any{"restoredBy": winDel.OpID})
			conflicts = append(conflicts, ConflictRow{
				ConflictID: delConflictID,
				RepoID:     repoID,
				UID:        uid,
				Base:       "{}",
				Variants:   "{}",
				Resolution: string(resBytes),
			})
		}
	}
	return merged, deleted, tomb, conflicts
}

func isAutoMergeMetadataField(field string) bool {
	switch field {
	case "_order",
		"updatedAt", "updated_at", "answer_updated_at", "answer_optimized_at", "last_synced_at", "imported_at",
		"createdAt", "created_at", "added_at":
		return true
	default:
		return false
	}
}

func tryMergeMetadataField(field string, maxW []fieldWrite) (any, bool) {
	if len(maxW) == 0 || !isAutoMergeMetadataField(field) {
		return nil, false
	}
	if field == "_order" {
		return maxW[0].Value, true
	}
	wantEarliest := field == "createdAt" || field == "created_at" || field == "added_at"
	bestIdx := -1
	var bestKey int64
	var bestStr string
	bestIsNum := false
	for i, w := range maxW {
		num, str, ok, isNum := timestampSortKey(w.Value)
		if !ok {
			continue
		}
		if bestIdx < 0 {
			bestIdx, bestKey, bestStr, bestIsNum = i, num, str, isNum
			continue
		}
		var better bool
		if isNum && bestIsNum {
			if wantEarliest {
				better = num < bestKey
			} else {
				better = num > bestKey
			}
		} else if !isNum && !bestIsNum {
			if wantEarliest {
				better = str < bestStr
			} else {
				better = str > bestStr
			}
		} else {
			// Prefer comparable parsed timestamp over raw string when mixed.
			better = isNum && !bestIsNum
		}
		if better {
			bestIdx, bestKey, bestStr, bestIsNum = i, num, str, isNum
		}
	}
	if bestIdx >= 0 {
		return maxW[bestIdx].Value, true
	}
	return maxW[0].Value, true
}

func timestampSortKey(v any) (epochMs int64, rawStr string, ok bool, isNum bool) {
	switch t := v.(type) {
	case float64:
		return int64(t), "", true, true
	case int64:
		return t, "", true, true
	case int:
		return int64(t), "", true, true
	case json.Number:
		if n, err := t.Int64(); err == nil {
			return n, "", true, true
		}
		if f, err := t.Float64(); err == nil {
			return int64(f), "", true, true
		}
	case string:
		s := strings.TrimSpace(t)
		if s == "" {
			return 0, "", false, false
		}
		if n, err := strconv.ParseInt(s, 10, 64); err == nil {
			return n, "", true, true
		}
		for _, layout := range []string{time.RFC3339Nano, time.RFC3339, "2006-01-02"} {
			if parsed, err := time.Parse(layout, s); err == nil {
				return parsed.UTC().UnixMilli(), s, true, true
			}
		}
		return 0, s, true, false
	}
	return 0, "", false, false
}
