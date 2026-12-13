package quota

import (
	"slices"
	"time"
)

func (r DayTaskRecord) IsRequired() bool {
	if r.CompletionRequired == nil {
		return true
	}
	return *r.CompletionRequired
}

func (r DayTaskRecord) TotalTarget() int {
	return max(0, r.Baseline-derefInt(r.AdvanceReceived)) + r.CarryOver
}

func (r DayTaskRecord) TotalGoal() *int {
	if r.Baseline <= 0 || r.Goal == nil {
		return nil
	}
	v := max(0, *r.Goal-derefInt(r.AdvanceReceived)) + r.CarryOver
	return &v
}

func NewDayTaskRecord(t LearningTask, requiredOverride *bool) DayTaskRecord {
	req := t.CompletionRequired
	if requiredOverride != nil {
		req = ptrBool(*requiredOverride)
	}
	opts := make([]TaskOption, len(t.Options))
	copy(opts, t.Options)
	var goal *int
	if t.GoalTarget != nil {
		goal = ptrInt(*t.GoalTarget)
	}
	return DayTaskRecord{
		ID:                 t.ID,
		Title:              t.Title,
		Unit:               t.Unit,
		CountUnit:          t.CountUnit,
		Baseline:           t.EffectiveActiveTarget(),
		Goal:               goal,
		CarryOver:          t.CarryOver,
		Completed:          t.Completed,
		AdvanceSent:        t.AdvanceSent,
		AdvanceReceived:    t.ActiveAdvance,
		CompletionRequired: req,
		Options:            opts,
		OptionProgress:     t.ActiveOptionProgress(),
	}
}

func (r DayTaskRecord) OutgoingCarry(skipFreshQuota bool) int {
	due := r.TotalTarget()
	if skipFreshQuota || !r.IsRequired() {
		due = r.CarryOver
	}
	return max(0, due-r.Completed)
}

func (r DayTaskRecord) ValidAdvanceSent() int {
	return min(max(0, derefInt(r.AdvanceSent)), max(0, r.Completed-r.TotalTarget()))
}

func (d DayLearningRecord) IsRestDay() bool {
	return d.OnRest != nil && *d.OnRest
}

func (d DayLearningRecord) HasProgress(row DayTaskRecord) bool {
	if row.ProgressRecorded != nil {
		return *row.ProgressRecorded
	}
	return !d.Inferred || row.Completed > 0
}

func (d DayLearningRecord) HasStudyActivity() bool {
	for _, row := range d.Tasks {
		if d.HasProgress(row) && row.Completed > 0 {
			return true
		}
	}
	return false
}

func (d DayLearningRecord) Status() DayStatus {
	if d.OnLeave {
		return DayStatusLeave
	}
	if d.IsRestDay() {
		return DayStatusRest
	}
	var required []DayTaskRecord
	for _, row := range d.Tasks {
		if row.IsRequired() && (row.Baseline > 0 || row.TotalTarget() > 0) {
			required = append(required, row)
		}
	}
	if len(required) == 0 {
		return DayStatusNeutral
	}
	for _, row := range required {
		if !d.HasProgress(row) {
			if d.OriginalStatus != nil {
				return *d.OriginalStatus
			}
			return DayStatusNeutral
		}
	}
	for _, row := range required {
		if row.Completed < row.TotalTarget() {
			return DayStatusMissed
		}
	}
	goalsMet := 0
	for _, row := range required {
		if tg := row.TotalGoal(); tg != nil && row.Completed >= *tg {
			goalsMet++
		}
	}
	excellenceThreshold := max(1, len(required)/2)
	if goalsMet >= excellenceThreshold {
		return DayStatusExcellent
	}
	return DayStatusComplete
}

func (l LeaveRecord) Contains(date time.Time, loc *time.Location) bool {
	d := StartOfDay(date, loc)
	first := StartOfDay(l.Start.Time, loc)
	end := AddDays(first, l.Days, loc)
	return !d.Before(first) && d.Before(end)
}

func (w *WorkspaceData) LeaveOn(date time.Time, loc *time.Location) *LeaveRecord {
	d := StartOfDay(date, loc)
	for i := range w.Leaves {
		if w.Leaves[i].Contains(d, loc) {
			return &w.Leaves[i]
		}
	}
	return nil
}

func (w *WorkspaceData) IsRestDay(date time.Time, loc *time.Location) bool {
	return slices.Contains(w.RestDays, DayKey(date, loc))
}

func (w *WorkspaceData) StatusOn(date time.Time, loc *time.Location) DayStatus {
	if SameDay(date, w.CurrentDay.Time, loc) {
		return w.CurrentLearningRecord(loc).Status()
	}
	if w.LeaveOn(date, loc) != nil {
		return DayStatusLeave
	}
	if w.IsRestDay(date, loc) {
		return DayStatusRest
	}
	if st, ok := w.History[DayKey(date, loc)]; ok {
		return st
	}
	return DayStatusNeutral
}

func (w *WorkspaceData) CurrentLearningRecord(loc *time.Location) DayLearningRecord {
	key := DayKey(w.CurrentDay.Time, loc)
	var retained []DayTaskRecord
	if w.DayRecords != nil {
		if rec, ok := w.DayRecords[key]; ok {
			retained = rec.Tasks
		}
	}
	retainedByID := make(map[string]DayTaskRecord, len(retained))
	for _, row := range retained {
		retainedByID[row.ID] = row
	}
	rows := make([]DayTaskRecord, 0, len(w.Tasks)+len(retained))
	liveIDs := make(map[string]bool, len(w.Tasks))
	for _, task := range w.Tasks {
		liveIDs[task.ID] = true
		if task.IsActionable(w.CurrentDay.Time, loc) {
			req := w.IsTaskRequiredInCurrentPhase(task)
			rows = append(rows, NewDayTaskRecord(task, &req))
		} else if row, ok := retainedByID[task.ID]; ok {
			rows = append(rows, row)
		} else if !task.IsLearningActive() && task.Completed > 0 && task.StateChangedAt != nil && SameDay(task.StateChangedAt.Time, w.CurrentDay.Time, loc) {
			req := w.IsTaskRequiredInCurrentPhase(task)
			rows = append(rows, NewDayTaskRecord(task, &req))
		}
	}
	for _, row := range retained {
		if !liveIDs[row.ID] {
			rows = append(rows, row)
		}
	}
	leave := w.LeaveOn(w.CurrentDay.Time, loc)
	rest := leave == nil && w.IsRestDay(w.CurrentDay.Time, loc)
	skipFresh := (leave != nil && !leave.CarryForward) || rest
	var onRest *bool
	if rest {
		onRest = ptrBool(true)
	}
	return DayLearningRecord{
		Date:           w.CurrentDay,
		Tasks:          rows,
		OnLeave:        leave != nil,
		SkipFreshQuota: skipFresh,
		OnRest:         onRest,
	}
}

func (w *WorkspaceData) RetainLearningProgress(task LearningTask, loc *time.Location) {
	key := DayKey(w.CurrentDay.Time, loc)
	rec, existed := w.DayRecords[key]
	if !existed {
		rec = DayLearningRecord{Date: w.CurrentDay, Tasks: []DayTaskRecord{}}
	}
	filtered := rec.Tasks[:0]
	for _, row := range rec.Tasks {
		if row.ID != task.ID {
			filtered = append(filtered, row)
		}
	}
	rec.Tasks = filtered
	if task.Completed > 0 || derefInt(task.ActiveAdvance) > 0 {
		req := w.IsTaskRequiredInCurrentPhase(task)
		rec.Tasks = append(rec.Tasks, NewDayTaskRecord(task, &req))
	}
	if len(rec.Tasks) == 0 && !existed {
		return
	}
	if w.DayRecords == nil {
		w.DayRecords = make(map[string]DayLearningRecord)
	}
	w.DayRecords[key] = rec
}
