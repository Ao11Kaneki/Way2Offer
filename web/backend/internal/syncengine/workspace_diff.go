package syncengine

import (
	"encoding/json"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

func diffEntityMaps(before, after map[string]entityRef, afterTaskProg map[string]map[string]any) []Operation {
	allKeys := map[string]bool{}
	for k := range before {
		allKeys[k] = true
	}
	for k := range after {
		allKeys[k] = true
	}
	sorted := make([]string, 0, len(allKeys))
	for k := range allKeys {
		sorted = append(sorted, k)
	}
	sort.Strings(sorted)

	var ops []Operation
	for _, k := range sorted {
		b, hasB := before[k]
		a, hasA := after[k]
		switch {
		case !hasB && hasA:
			fields := cloneFields(a.Fields)
			if a.Kind == "task" && afterTaskProg != nil {
				for pk, pv := range afterTaskProg[a.UID] {
					fields[pk] = pv
				}
			}
			ops = append(ops, Operation{
				Kind: OpRecordCreate, EntityKind: a.Kind, GoalID: a.GoalID, UID: a.UID, Fields: fields,
			})
		case hasB && !hasA:
			ops = append(ops, Operation{
				Kind: OpRecordDelete, EntityKind: b.Kind, GoalID: b.GoalID, UID: b.UID,
			})
		default:
			patch := diffFieldMap(b.Fields, a.Fields)
			if len(patch) > 0 {
				ops = append(ops, Operation{
					Kind: OpRecordPatch, EntityKind: a.Kind, GoalID: a.GoalID, UID: a.UID, Fields: patch,
				})
			}
		}
	}
	return ops
}

func diffFieldMap(before, after map[string]any) map[string]any {
	patch := map[string]any{}
	for k, av := range after {
		bv, exists := before[k]
		if av == nil && (!exists || bv == nil) {
			continue
		}
		if !exists || !canonicalEqual(bv, av) {
			patch[k] = av
		}
	}
	for k, bv := range before {
		if bv == nil {
			continue
		}
		if _, exists := after[k]; !exists {
			patch[k] = nil
		}
	}
	return patch
}

func canonicalEqual(a, b any) bool {
	ab, err1 := syncproto.CanonicalJSON(a)
	bb, err2 := syncproto.CanonicalJSON(b)
	return err1 == nil && err2 == nil && string(ab) == string(bb)
}

func diffWorkspaceRaw(beforeRaw, afterRaw []byte, tz string) ([]Operation, error) {
	if tz == "" {
		tz = time.Local.String()
	}
	loc, err := time.LoadLocation(tz)
	if err != nil {
		loc = time.Local
		tz = loc.String()
	}
	beforeCanon, _, beforeSHA, err := syncproto.CanonicalizeWorkspace(beforeRaw)
	if err != nil {
		return nil, err
	}
	afterCanon, _, afterSHA, err := syncproto.CanonicalizeWorkspace(afterRaw)
	if err != nil {
		return nil, err
	}
	// T02 fast-path: pure device-config changes (language, selectedGoalID, etc.) produce ZERO ops.
	if beforeSHA == afterSHA {
		return nil, nil
	}

	var ops []Operation
	// Detect natural forward day rollovers and emit idempotent OpDaySettle BEFORE entity diffing.
	beforeEnts, _ := extractWorkspaceEntities(beforeCanon)
	afterEnts, afterProg := extractWorkspaceEntities(afterCanon)
	var settledAny bool
	var beforeWS quota.WorkspaceData
	if json.Unmarshal(beforeRaw, &beforeWS) == nil {
		for _, aRef := range afterEnts {
			if aRef.Kind != "goal_state" {
				continue
			}
			bRef, ok := beforeEnts[entKey("goal_state", aRef.UID)]
			if !ok {
				continue
			}
			bDay := toInt64Any(bRef.Fields["currentDay"])
			aDay := toInt64Any(aRef.Fields["currentDay"])
			if aDay > bDay && bDay > 0 {
				targetTime := time.UnixMilli(aDay).In(loc)
				dayKey := quota.DayKey(targetTime, loc)
				if advanceGoalInWorkspace(&beforeWS, aRef.GoalID, targetTime, loc) {
					settledAny = true
					ops = append(ops, Operation{
						Kind: OpDaySettle, GoalID: aRef.GoalID, Day: dayKey, TimeZone: tz,
					})
				}
			}
		}
		if settledAny {
			if simulatedRaw, merr := json.Marshal(beforeWS); merr == nil {
				if simCanon, _, _, cerr := syncproto.CanonicalizeWorkspace(simulatedRaw); cerr == nil {
					beforeCanon = simCanon
				}
			}
		}
	}

	beforeEnts, beforeProg := extractWorkspaceEntities(beforeCanon)
	ops = append(ops, diffEntityMaps(beforeEnts, afterEnts, afterProg)...)

	// Fallback non-intent progress change (Section 6.1): emit explicit Set, never guess Add.
	for uid, aProg := range afterProg {
		bProg, existed := beforeProg[uid]
		if !existed {
			continue
		}
		if !canonicalEqual(bProg["completed"], aProg["completed"]) || !canonicalEqual(bProg["optionCompleted"], aProg["optionCompleted"]) {
			parts := strings.SplitN(uid, "|", 2)
			gid, tid := "", uid
			if len(parts) == 2 {
				gid, tid = parts[0], parts[1]
			}
			dayKey := goalDayKeyFromCanon(afterEnts, gid, loc)
			val := int(toInt64Any(aProg["completed"]))
			ops = append(ops, Operation{
				Kind: OpTaskProgressSet, GoalID: gid, UID: tid, Day: dayKey, TimeZone: tz, Value: &val,
			})
		}
	}
	return ops, nil
}

func diffQuickNotesRaw(beforeRaw, afterRaw []byte) ([]Operation, error) {
	if len(beforeRaw) == 0 {
		beforeRaw = []byte(`{"version":1,"notes":[]}`)
	}
	if len(afterRaw) == 0 {
		afterRaw = []byte(`{"version":1,"notes":[]}`)
	}
	bCanon, _, bSHA, err := syncproto.CanonicalizeQuickNotes(beforeRaw)
	if err != nil {
		return nil, err
	}
	aCanon, _, aSHA, err := syncproto.CanonicalizeQuickNotes(afterRaw)
	if err != nil {
		return nil, err
	}
	if bSHA == aSHA {
		return nil, nil
	}
	return diffEntityMaps(extractQuickNoteEntities(bCanon), extractQuickNoteEntities(aCanon), nil), nil
}

func toInt64Any(v any) int64 {
	switch x := v.(type) {
	case int64:
		return x
	case int:
		return int64(x)
	case float64:
		return int64(x)
	case json.Number:
		n, _ := x.Int64()
		return n
	default:
		return 0
	}
}

func goalDayKeyFromCanon(ents map[string]entityRef, gid string, loc *time.Location) string {
	if gs, ok := ents[entKey("goal_state", gid)]; ok {
		if ms := toInt64Any(gs.Fields["currentDay"]); ms > 0 {
			return quota.DayKey(time.UnixMilli(ms).In(loc), loc)
		}
	}
	return quota.DayKey(time.Now(), loc)
}

func advanceGoalInWorkspace(ws *quota.WorkspaceData, gid string, target time.Time, loc *time.Location) bool {
	if gid == "" || (ws.SelectedGoalID != nil && strings.EqualFold(*ws.SelectedGoalID, gid)) || len(ws.Goals) == 0 {
		before := ws.CurrentDay.Time
		ws.AdvanceDay(target, true, loc)
		return ws.CurrentDay.Time.After(before)
	}
	for i := range ws.Goals {
		if strings.EqualFold(ws.Goals[i].ID, gid) && ws.Goals[i].Workspace != nil {
			sub := ws.WorkspaceForGoal(ws.Goals[i].ID)
			if sub == nil {
				return false
			}
			before := sub.CurrentDay.Time
			sub.AdvanceDay(target, true, loc)
			if !sub.CurrentDay.Time.After(before) {
				return false
			}
			gw := sub.ToGoalWorkspace()
			ws.Goals[i].Workspace = &gw
			return true
		}
	}
	return false
}
