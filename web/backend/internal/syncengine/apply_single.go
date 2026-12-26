package syncengine

import (
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

func (e *Engine) applyOpInTx(
	wsCanon map[string]any,
	beforeWSRaw []byte,
	qnCanon map[string]any,
	tx Transaction,
	op Operation,
	txEnts map[string]EntityRow,
) (*EntityRow, []ConflictRow, []string, *tombstoneRow, error) {
	origin := opOrigin{OpID: op.OpID, DeviceID: tx.DeviceID, Seq: uint64(tx.Seq), DependsOn: tx.DependsOn}

	// Generic entity ops (all 14 M3 workspace entity kinds + quick_note, including record conflict resolution).
	if op.EntityKind != "" && op.EntityKind != "task_record" && (op.Kind == OpRecordCreate || op.Kind == OpRecordPatch || op.Kind == OpRecordDelete || op.Kind == OpConflictResolve) {
		return e.applyGenericRecordOp(wsCanon, qnCanon, origin, op, txEnts)
	}

	// Struct-based ops (task progress, day.settle, legacy M1 task_record).
	goBytes, err := syncproto.ApplyCanonicalWorkspace(wsCanon, beforeWSRaw, false)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	var ws quota.WorkspaceData
	if err := json.Unmarshal(goBytes, &ws); err != nil {
		return nil, nil, nil, nil, err
	}
	var (
		er   *EntityRow
		cs   []ConflictRow
		sup  []string
		tomb *tombstoneRow
	)
	switch op.Kind {
	case OpDaySettle:
		err = applyDaySettleOp(&ws, op)
	case OpTaskProgressAdd, OpTaskProgressSet, OpTaskCompleteSet, OpTaskProgressUndo, OpConflictResolve:
		er, cs, sup, tomb, err = e.applyProgressOp(&ws, origin, op, txEnts)
	case OpRecordPatch, OpRecordDelete, OpRecordCreate:
		er, cs, sup, tomb, err = e.applyTaskRecordOp(&ws, origin, op, txEnts)
	default:
		return nil, nil, nil, nil, fmt.Errorf("%w: %s", ErrUpgradeRequired, op.Kind)
	}
	if err != nil {
		return nil, nil, nil, nil, err
	}
	updatedGo, err := json.Marshal(ws)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	newCanon, _, _, err := syncproto.CanonicalizeWorkspace(updatedGo)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	for k := range wsCanon {
		delete(wsCanon, k)
	}
	for k, v := range newCanon {
		wsCanon[k] = v
	}
	return er, cs, sup, tomb, nil
}

func (e *Engine) applyProgressOp(ws *quota.WorkspaceData, origin opOrigin, op Operation, txEnts map[string]EntityRow) (*EntityRow, []ConflictRow, []string, *tombstoneRow, error) {
	if er, cs, sup, handled, err := e.applyProgressOpCrossDay(ws, origin, op, txEnts); handled || err != nil {
		return er, cs, sup, nil, err
	}
	tasksSlice, taskIdx, ok := findTaskInWorkspace(ws, op.GoalID, op.UID)
	if !ok {
		return nil, nil, nil, nil, fmt.Errorf("task %s in goal %s not found", op.UID, op.GoalID)
	}
	task := &(*tasksSlice)[taskIdx]
	uid := fmt.Sprintf("%s|%s|%s", strings.ToLower(op.GoalID), strings.ToLower(op.UID), op.Day)

	ledger, err := e.loadProgressLedger(uid, task.Completed, normalizeLowerUUIDMap(task.OptionCompleted), txEnts)
	if err != nil {
		return nil, nil, nil, nil, err
	}

	ledger.addOp(progressOpEntry{
		opOrigin:  origin,
		Kind:      op.Kind,
		Delta:     op.Delta,
		Value:     op.Value,
		Completed: op.Completed,
		OptionID:  strings.ToLower(op.OptionID),
	}, op.TargetOpID)

	newCompleted, optMap, conflict := ledger.evaluate(e.repoID, uid, task.TotalTarget())
	applyEvaluatedProgress(task, newCompleted, optMap)
	loc := time.Local
	if op.TimeZone != "" {
		if parsed, err := time.LoadLocation(op.TimeZone); err == nil {
			loc = parsed
		}
	}
	task.ReconcilePendingAdvance(ws.CurrentDay.Time, loc)

	fvBytes, _ := json.Marshal(ledger)
	baseBytes, _ := json.Marshal(map[string]any{"completed": ledger.BaseCompleted})
	er := &EntityRow{
		RepoID:        e.repoID,
		Kind:          "task_progress",
		UID:           uid,
		LocalID:       task.ID,
		BaseHash:      syncproto.SHA256Hex(baseBytes),
		BaseValue:     string(baseBytes),
		FieldVersions: string(fvBytes),
	}
	var cs []ConflictRow
	var superseded []string
	if conflict != nil {
		cs = append(cs, *conflict)
	} else {
		superseded = append(superseded, "progress:"+uid)
	}
	return er, cs, superseded, nil, nil
}

func (e *Engine) applyTaskRecordOp(ws *quota.WorkspaceData, origin opOrigin, op Operation, txEnts map[string]EntityRow) (*EntityRow, []ConflictRow, []string, *tombstoneRow, error) {
	uid := fmt.Sprintf("%s|%s", strings.ToLower(op.GoalID), strings.ToLower(op.UID))
	tasksSlice, taskIdx, foundTask := findTaskInWorkspace(ws, op.GoalID, op.UID)

	var fallback map[string]any
	if foundTask {
		t := (*tasksSlice)[taskIdx]
		fallback = map[string]any{"title": t.Title, "target": t.Target}
	}
	ledger, err := e.loadRecordLedger("task_record", uid, fallback, txEnts)
	if err != nil {
		return nil, nil, nil, nil, err
	}

	switch op.Kind {
	case OpRecordPatch:
		ledger.addPatch(origin, op.Fields)
	case OpRecordDelete:
		ledger.addDelete(origin, false)
	case OpRecordCreate:
		if ledger.hasActiveDeleteDominatedBy(origin) {
			ledger.addDelete(origin, true)
		}
		ledger.addPatch(origin, op.Fields)
	}

	merged, deleted, tomb, conflicts := ledger.evaluate(e.repoID, "task_record", uid, e.epoch)
	activeConflictIDs := map[string]bool{}
	for _, c := range conflicts {
		if c.Resolution == "" {
			activeConflictIDs[c.ConflictID] = true
		}
	}
	var superseded []string
	for k := range ledger.Fields {
		cid := fmt.Sprintf("record:%s:%s", uid, k)
		if !activeConflictIDs[cid] {
			superseded = append(superseded, cid)
		}
	}
	if deleted {
		if foundTask {
			s := *tasksSlice
			*tasksSlice = append(s[:taskIdx], s[taskIdx+1:]...)
		}
	} else if foundTask {
		applyTaskFields(&(*tasksSlice)[taskIdx], merged)
	}

	ledger.compact("task_record")
	fvBytes, _ := json.Marshal(ledger)
	baseBytes, _ := syncproto.CanonicalJSON(ledger.Base)
	er := &EntityRow{
		RepoID:        e.repoID,
		Kind:          "task_record",
		UID:           uid,
		LocalID:       op.UID,
		BaseHash:      syncproto.SHA256Hex(baseBytes),
		BaseValue:     string(baseBytes),
		FieldVersions: string(fvBytes),
	}
	return er, conflicts, superseded, tomb, nil
}
