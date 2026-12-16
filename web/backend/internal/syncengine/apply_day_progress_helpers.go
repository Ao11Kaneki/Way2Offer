package syncengine

import (
	"encoding/json"
	"strings"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

func optionProgressToMap(opts []quota.TaskOptionProgress) map[string]int {
	if len(opts) == 0 {
		return nil
	}
	m := make(map[string]int, len(opts))
	for _, o := range opts {
		if o.Completed > 0 {
			m[strings.ToLower(o.ID)] = o.Completed
		}
	}
	return m
}

func applyOptionProgressMap(row *quota.DayTaskRecord, optMap map[string]int) {
	if len(row.Options) == 0 || row.Completed == 0 || len(optMap) == 0 {
		row.OptionProgress = nil
		return
	}
	out := make([]quota.TaskOptionProgress, 0, len(row.Options))
	for _, o := range row.Options {
		if v := optMap[strings.ToLower(o.ID)]; v > 0 {
			out = append(out, quota.TaskOptionProgress{ID: o.ID, Title: o.Title, Completed: v})
		}
	}
	row.OptionProgress = out
}

func (e *Engine) loadProgressLedger(uid string, fallbackCompleted int, fallbackOpts map[string]int, txEnts map[string]EntityRow) (progressLedger, error) {
	if row, ok := txEnts[entKey("task_progress", uid)]; ok && row.FieldVersions != "" {
		var l progressLedger
		if err := json.Unmarshal([]byte(row.FieldVersions), &l); err != nil {
			return l, err
		}
		return l, nil
	}
	row, found, err := e.store.GetEntity(e.store.db, e.repoID, "task_progress", uid)
	if err != nil {
		return progressLedger{}, err
	}
	if found && row.FieldVersions != "" {
		var l progressLedger
		if err := json.Unmarshal([]byte(row.FieldVersions), &l); err != nil {
			return l, err
		}
		return l, nil
	}
	return progressLedger{BaseCompleted: fallbackCompleted, BaseOptionCompleted: fallbackOpts}, nil
}

func buildProgressLedgerResult(repoID, uid, localID string, ledger progressLedger, conflict *ConflictRow) (*EntityRow, []ConflictRow, []string) {
	fvBytes, _ := json.Marshal(ledger)
	baseBytes, _ := json.Marshal(map[string]any{"completed": ledger.BaseCompleted})
	er := &EntityRow{
		RepoID: repoID, Kind: "task_progress", UID: uid, LocalID: localID,
		BaseHash: syncproto.SHA256Hex(baseBytes), BaseValue: string(baseBytes), FieldVersions: string(fvBytes),
	}
	var cs []ConflictRow
	var sup []string
	if conflict != nil {
		cs = append(cs, *conflict)
	} else {
		sup = append(sup, "progress:"+uid)
	}
	return er, cs, sup
}
