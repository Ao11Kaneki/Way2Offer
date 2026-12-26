package syncengine

import (
	"encoding/json"
	"fmt"
	"sort"

	"way2offer-web/internal/syncproto"
)

type opOrigin struct {
	OpID      string            `json:"opID"`
	DeviceID  string            `json:"deviceID"`
	Seq       uint64            `json:"seq"`
	DependsOn map[string]SeqNum `json:"dependsOn,omitempty"`
}

func (a opOrigin) dominates(b opOrigin) bool {
	if a.OpID == b.OpID {
		return false
	}
	if a.DeviceID == b.DeviceID && a.Seq > 0 && b.Seq > 0 {
		return a.Seq > b.Seq
	}
	if b.Seq == 0 {
		return false
	}
	return uint64(a.DependsOn[b.DeviceID]) >= b.Seq
}

func (a opOrigin) tieBreakGreater(b opOrigin) bool {
	if a.DeviceID != b.DeviceID {
		return a.DeviceID > b.DeviceID
	}
	if a.Seq != b.Seq {
		return a.Seq > b.Seq
	}
	return a.OpID > b.OpID
}

type progressOpEntry struct {
	opOrigin
	Kind      string `json:"kind"`
	Delta     int    `json:"delta,omitempty"`
	Value     *int   `json:"value,omitempty"`
	Completed *bool  `json:"completed,omitempty"`
	OptionID  string `json:"optionID,omitempty"`
}

type progressLedger struct {
	BaseCompleted       int               `json:"baseCompleted"`
	BaseOptionCompleted map[string]int    `json:"baseOptionCompleted,omitempty"`
	Ops                 []progressOpEntry `json:"ops"`
	Undone              map[string]bool   `json:"undone,omitempty"`
}

func (l *progressLedger) addOp(entry progressOpEntry, targetOpID string) {
	if entry.Kind == OpTaskProgressUndo {
		if l.Undone == nil {
			l.Undone = map[string]bool{}
		}
		if targetOpID != "" {
			l.Undone[targetOpID] = true
		}
		return
	}
	for _, existing := range l.Ops {
		if existing.OpID == entry.OpID {
			return
		}
	}
	l.Ops = append(l.Ops, entry)
}

func (l *progressLedger) stampSeq(deviceID string, seq uint64) {
	for i := range l.Ops {
		if l.Ops[i].DeviceID == deviceID && l.Ops[i].Seq == 0 {
			l.Ops[i].Seq = seq
		}
	}
}

func (l *progressLedger) evaluate(repoID, uid string, totalTarget int) (int, map[string]int, *ConflictRow) {
	activeAdds := make([]progressOpEntry, 0, len(l.Ops))
	anchors := make([]progressOpEntry, 0)
	for _, op := range l.Ops {
		if l.Undone[op.OpID] {
			continue
		}
		switch op.Kind {
		case OpTaskProgressAdd:
			activeAdds = append(activeAdds, op)
		case OpTaskProgressSet, OpTaskCompleteSet, OpConflictResolve:
			anchors = append(anchors, op)
		}
	}

	if len(anchors) == 0 {
		total := l.BaseCompleted
		opts := cloneIntMap(l.BaseOptionCompleted)
		for _, a := range activeAdds {
			total += a.Delta
			if a.OptionID != "" {
				opts[a.OptionID] += a.Delta
			}
		}
		return clampProgress(total), normalizeOptMap(opts), nil
	}

	// Find maximal (non-dominated) anchors.
	maximal := make([]progressOpEntry, 0, len(anchors))
	for _, cand := range anchors {
		dominated := false
		for _, other := range anchors {
			if other.dominates(cand.opOrigin) {
				dominated = true
				break
			}
		}
		if !dominated {
			maximal = append(maximal, cand)
		}
	}
	sort.Slice(maximal, func(i, j int) bool {
		return maximal[i].tieBreakGreater(maximal[j].opOrigin)
	})
	winner := maximal[0]
	winVal := anchorValue(winner, totalTarget)

	// Detect concurrent anchors with differing values or concurrent unseen adds.
	concurrentAdds := make([]progressOpEntry, 0)
	causalAfterAdds := make([]progressOpEntry, 0)
	for _, a := range activeAdds {
		if a.dominates(winner.opOrigin) {
			causalAfterAdds = append(causalAfterAdds, a)
		} else if !winner.dominates(a.opOrigin) {
			concurrentAdds = append(concurrentAdds, a)
		}
	}

	variants := map[string]any{}
	hasConflict := false
	for _, m := range maximal {
		mv := anchorValue(m, totalTarget)
		if mv != winVal {
			hasConflict = true
		}
		variants[fmt.Sprintf("%s:%s", m.DeviceID, m.OpID)] = map[string]any{"kind": m.Kind, "value": mv}
	}
	if len(concurrentAdds) > 0 {
		hasConflict = true
		sum := l.BaseCompleted
		for _, a := range activeAdds {
			if !a.dominates(winner.opOrigin) {
				sum += a.Delta
			}
		}
		variants["concurrent_adds"] = map[string]any{"kind": OpTaskProgressAdd, "value": clampProgress(sum)}
	}

	var conflict *ConflictRow
	if hasConflict {
		varBytes, _ := syncproto.CanonicalJSON(variants)
		baseBytes, _ := json.Marshal(map[string]any{"completed": l.BaseCompleted})
		conflict = &ConflictRow{
			ConflictID: "progress:" + uid,
			RepoID:     repoID,
			UID:        uid,
			Base:       string(baseBytes),
			Variants:   string(varBytes),
		}
	} else if winner.Kind == OpConflictResolve {
		resBytes, _ := json.Marshal(map[string]any{"resolvedBy": winner.OpID, "value": winVal})
		conflict = &ConflictRow{
			ConflictID: "progress:" + uid,
			RepoID:     repoID,
			UID:        uid,
			Base:       "{}",
			Variants:   "{}",
			Resolution: string(resBytes),
		}
	}

	finalVal := winVal
	opts := map[string]int{}
	if winVal > 0 {
		opts = cloneIntMap(l.BaseOptionCompleted)
		for _, a := range activeAdds {
			if winner.dominates(a.opOrigin) && a.OptionID != "" {
				opts[a.OptionID] += a.Delta
			}
		}
		if winner.OptionID != "" {
			sum := 0
			for _, v := range opts {
				if v > 0 {
					sum += v
				}
			}
			if diff := winVal - sum; diff != 0 {
				opts[winner.OptionID] += diff
			}
		}
	}
	for _, a := range causalAfterAdds {
		finalVal += a.Delta
		if a.OptionID != "" {
			opts[a.OptionID] += a.Delta
		}
	}
	return clampProgress(finalVal), normalizeOptMap(opts), conflict
}

func anchorValue(op progressOpEntry, totalTarget int) int {
	if op.Kind == OpTaskCompleteSet {
		if op.Completed != nil && *op.Completed {
			return max(0, totalTarget)
		}
		return 0
	}
	if op.Value != nil {
		return *op.Value
	}
	return 0
}

func clampProgress(v int) int {
	if v < 0 {
		return 0
	}
	if v > 1_000_000 {
		return 1_000_000
	}
	return v
}

func cloneIntMap(in map[string]int) map[string]int {
	out := make(map[string]int, len(in))
	for k, v := range in {
		out[k] = v
	}
	return out
}

func normalizeOptMap(in map[string]int) map[string]int {
	out := map[string]int{}
	for k, v := range in {
		if v > 0 {
			out[k] = min(v, 1_000_000)
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}
