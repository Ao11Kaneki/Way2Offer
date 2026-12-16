package syncengine

import (
	"fmt"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
)

func resolveOpLocation(tz string) *time.Location {
	if tz != "" {
		if loc, err := time.LoadLocation(tz); err == nil {
			return loc
		}
	}
	return time.Local
}

func applyDaySettleOp(ws *quota.WorkspaceData, op Operation) error {
	loc := resolveOpLocation(op.TimeZone)
	target, ok := quota.ParseDayKey(op.Day, loc)
	if !ok {
		return fmt.Errorf("invalid day.settle day %q", op.Day)
	}
	advanceGoalInWorkspace(ws, op.GoalID, target, loc)
	return nil
}

func loadGoalWorkspaceCopy(ws *quota.WorkspaceData, goalID string) (*quota.WorkspaceData, bool, int) {
	want := strings.ToLower(goalID)
	sel := ""
	if ws.SelectedGoalID != nil {
		sel = strings.ToLower(*ws.SelectedGoalID)
	}
	if want == "" || sel == want || len(ws.Goals) == 0 {
		return ws, true, -1
	}
	for i := range ws.Goals {
		if strings.EqualFold(ws.Goals[i].ID, want) {
			return ws.WorkspaceForGoal(ws.Goals[i].ID), false, i
		}
	}
	return nil, false, -1
}

func saveGoalWorkspaceCopy(ws *quota.WorkspaceData, sub *quota.WorkspaceData, isTop bool, goalIdx int) {
	if isTop || goalIdx < 0 {
		return
	}
	gw := sub.ToGoalWorkspace()
	ws.Goals[goalIdx].Workspace = &gw
}

func (e *Engine) applyProgressOpCrossDay(
	ws *quota.WorkspaceData,
	origin opOrigin,
	op Operation,
	txEnts map[string]EntityRow,
) (*EntityRow, []ConflictRow, []string, bool, error) {
	if op.Day == "" {
		return nil, nil, nil, false, nil
	}
	loc := resolveOpLocation(op.TimeZone)
	opDate, ok := quota.ParseDayKey(op.Day, loc)
	if !ok {
		return nil, nil, nil, false, nil
	}
	sub, isTop, gIdx := loadGoalWorkspaceCopy(ws, op.GoalID)
	if sub == nil {
		return nil, nil, nil, false, nil
	}
	curDayKey := quota.DayKey(sub.CurrentDay.Time, loc)
	if op.Day == curDayKey {
		return nil, nil, nil, false, nil
	}
	if op.Day > curDayKey {
		// Future day progress arrives before rollover: settle idempotently up to op.Day first.
		sub.AdvanceDay(opDate, true, loc)
		saveGoalWorkspaceCopy(ws, sub, isTop, gIdx)
		return nil, nil, nil, false, nil
	}

	// Late-arriving progress for a past day: evaluate progressLedger against dayRecords[op.Day]
	// and call CorrectLearningRecord to propagate carryOver & status to today (Section 7 / T05).
	rec := sub.LearningRecordOn(opDate, loc)
	rowIdx := -1
	for i := range rec.Tasks {
		if strings.EqualFold(rec.Tasks[i].ID, op.UID) {
			rowIdx = i
			break
		}
	}
	if rowIdx < 0 {
		return nil, nil, nil, true, nil
	}
	row := &rec.Tasks[rowIdx]
	uid := fmt.Sprintf("%s|%s|%s", strings.ToLower(op.GoalID), strings.ToLower(op.UID), op.Day)
	ledger, err := e.loadProgressLedger(uid, row.Completed, optionProgressToMap(row.OptionProgress), txEnts)
	if err != nil {
		return nil, nil, nil, true, err
	}
	ledger.addOp(progressOpEntry{
		opOrigin: origin, Kind: op.Kind, Delta: op.Delta, Value: op.Value,
		Completed: op.Completed, OptionID: strings.ToLower(op.OptionID),
	}, op.TargetOpID)

	newCompleted, optMap, conflict := ledger.evaluate(e.repoID, uid, row.Baseline+row.CarryOver)
	row.Completed = newCompleted
	tTrue := true
	row.ProgressRecorded = &tTrue
	applyOptionProgressMap(row, optMap)
	sub.CorrectLearningRecord(rec, false, loc)
	saveGoalWorkspaceCopy(ws, sub, isTop, gIdx)

	er, cs, sup := buildProgressLedgerResult(e.repoID, uid, row.ID, ledger, conflict)
	return er, cs, sup, true, nil
}
