package syncengine

import (
	"encoding/json"
	"strings"

	"way2offer-web/internal/syncproto"
)

func (e *Engine) loadRecordLedger(kind, uid string, fallbackBase map[string]any, txEnts map[string]EntityRow) (recordLedger, error) {
	if row, ok := txEnts[entKey(kind, uid)]; ok && row.FieldVersions != "" {
		var l recordLedger
		if err := json.Unmarshal([]byte(row.FieldVersions), &l); err != nil {
			return l, err
		}
		return l, nil
	}
	row, found, err := e.store.GetEntity(e.store.db, e.repoID, kind, uid)
	if err != nil {
		return recordLedger{}, err
	}
	if found && row.FieldVersions != "" {
		var l recordLedger
		if err := json.Unmarshal([]byte(row.FieldVersions), &l); err != nil {
			return l, err
		}
		return l, nil
	}
	base := fallbackBase
	if base == nil {
		base = map[string]any{}
	}
	return recordLedger{Base: base, Fields: map[string][]fieldWrite{}}, nil
}

func (e *Engine) applyGenericRecordOp(
	wsCanon map[string]any,
	qnCanon map[string]any,
	origin opOrigin,
	op Operation,
	txEnts map[string]EntityRow,
) (*EntityRow, []ConflictRow, []string, *tombstoneRow, error) {
	kind := op.EntityKind
	uid := strings.ToLower(op.UID)

	var fallbackBase map[string]any
	if kind == "quick_note" {
		if ents := extractQuickNoteEntities(qnCanon); ents != nil {
			if ref, ok := ents[entKey(kind, uid)]; ok {
				fallbackBase = ref.Fields
			}
		}
	} else if wsCanon != nil {
		ents, _ := extractWorkspaceEntities(wsCanon)
		if ref, ok := ents[entKey(kind, uid)]; ok {
			fallbackBase = ref.Fields
		}
	}

	ledger, err := e.loadRecordLedger(kind, uid, fallbackBase, txEnts)
	if err != nil {
		return nil, nil, nil, nil, err
	}
	switch op.Kind {
	case OpRecordCreate:
		if ledger.hasActiveDeleteDominatedBy(origin) {
			ledger.addDelete(origin, true)
		}
		ledger.addPatch(origin, op.Fields)
	case OpRecordPatch:
		ledger.addPatch(origin, op.Fields)
	case OpRecordDelete:
		ledger.addDelete(origin, false)
	case OpConflictResolve:
		if restore, _ := op.Resolution["restore"].(bool); restore {
			ledger.addDelete(origin, true)
		}
		if fields, ok := op.Resolution["fields"].(map[string]any); ok && len(fields) > 0 {
			ledger.addPatch(origin, fields)
		}
		if del, _ := op.Resolution["keepDeleted"].(bool); del {
			ledger.addDelete(origin, false)
		}
	}

	merged, deleted, tomb, conflicts := ledger.evaluate(e.repoID, kind, uid, e.epoch)
	recPrefix, delCID := conflictIDPrefix(kind, uid)
	active := map[string]bool{}
	for _, c := range conflicts {
		if c.Resolution == "" {
			active[c.ConflictID] = true
		}
	}
	var sup []string
	for k := range ledger.Fields {
		cid := recPrefix + k
		if !active[cid] {
			sup = append(sup, cid)
		}
	}
	if !active[delCID] {
		sup = append(sup, delCID)
	}
	if op.Kind == OpConflictResolve && op.ConflictID != "" && !active[op.ConflictID] {
		sup = append(sup, op.ConflictID)
	}

	if kind == "quick_note" {
		applyQuickNoteToCanon(qnCanon, uid, merged, deleted)
	} else {
		applyEntityToCanonWorkspace(wsCanon, kind, op.GoalID, uid, merged, deleted)
	}

	ledger.compact(kind)
	fvBytes, _ := json.Marshal(ledger)
	baseBytes, _ := syncproto.CanonicalJSON(ledger.Base)
	er := &EntityRow{
		RepoID: e.repoID, Kind: kind, UID: uid, LocalID: uid,
		BaseHash: syncproto.SHA256Hex(baseBytes), BaseValue: string(baseBytes), FieldVersions: string(fvBytes),
	}
	return er, conflicts, sup, tomb, nil
}
