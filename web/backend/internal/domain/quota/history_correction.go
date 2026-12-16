package quota

import (
	"slices"
	"sort"
	"time"
)

func cloneDayRecord(rec DayLearningRecord) DayLearningRecord {
	cp := rec
	cp.Tasks = make([]DayTaskRecord, len(rec.Tasks))
	copy(cp.Tasks, rec.Tasks)
	if rec.DeletedTaskIDs != nil {
		cp.DeletedTaskIDs = append([]string(nil), rec.DeletedTaskIDs...)
	}
	if rec.LegacyCredit != nil {
		cp.LegacyCredit = make(map[string]int, len(rec.LegacyCredit))
		for k, v := range rec.LegacyCredit {
			cp.LegacyCredit[k] = v
		}
	}
	return cp
}

func (w *WorkspaceData) LearningRecordOn(date time.Time, loc *time.Location) DayLearningRecord {
	day := StartOfDay(date, loc)
	if SameDay(day, w.CurrentDay.Time, loc) {
		return w.CurrentLearningRecord(loc)
	}
	key := DayKey(day, loc)
	if rec, ok := w.DayRecords[key]; ok {
		rec = cloneDayRecord(rec)
		if rec.Inferred && rec.OriginalStatus == nil {
			if st, has := w.History[key]; has {
				rec.OriginalStatus = &st
			}
		}
		return rec
	}
	// Inferred snapshot for past dates without a stored daily record (never guesses completed amounts).
	end := AddDays(day, 1, loc)
	records := make([]DayTaskRecord, 0)
	for _, task := range w.Tasks {
		if StartOfDay(task.CreatedAt.Time, loc).After(day) {
			continue
		}
		if !task.Daily && !SameDay(task.ScheduledDate.Time, day, loc) {
			continue
		}
		var actions []TaskLifecycleRecord
		for _, lr := range w.TaskLifecycleRecords {
			if lr.TaskID == task.ID && lr.Date.Time.Before(end) {
				actions = append(actions, lr)
			}
		}
		sort.Slice(actions, func(i, j int) bool { return actions[i].Date.Time.Before(actions[j].Date.Time) })
		if len(actions) > 0 && actions[len(actions)-1].Action != TaskLifecycleResumed {
			continue
		}
		if len(actions) == 0 && !task.IsLearningActive() && task.StateChangedAt != nil && task.StateChangedAt.Time.Before(day) {
			continue
		}
		r := NewDayTaskRecord(task, nil)
		r.Baseline = task.Target
		r.CarryOver = 0
		r.Completed = 0
		r.AdvanceSent = nil
		r.AdvanceReceived = nil
		r.ProgressRecorded = ptrBool(false)
		r.OptionProgress = nil
		records = append(records, r)
	}
	leave := w.LeaveOn(day, loc)
	rest := leave == nil && w.IsRestDay(day, loc)
	skipFresh := (leave != nil && !leave.CarryForward) || rest
	var origStatus *DayStatus
	if st, ok := w.History[key]; ok {
		origStatus = &st
	}
	var onRest *bool
	if rest {
		onRest = ptrBool(true)
	}
	return DayLearningRecord{
		Date:           NewAppleTime(day),
		Tasks:          records,
		OnLeave:        leave != nil,
		SkipFreshQuota: skipFresh,
		Inferred:       true,
		OriginalStatus: origStatus,
		OnRest:         onRest,
	}
}

func (w *WorkspaceData) CorrectLearningRecord(record DayLearningRecord, creditLegacyCarry bool, loc *time.Location) {
	key := DayKey(record.Date.Time, loc)
	old, hasOld := w.DayRecords[key]
	if record.Inferred && creditLegacyCarry && !record.SkipFreshQuota {
		for _, row := range record.Tasks {
			if !row.IsRequired() {
				continue
			}
			boundary := min(row.Baseline, row.Completed)
			credited := 0
			if hasOld && old.LegacyCredit != nil {
				credited = old.LegacyCredit[row.ID]
			}
			if boundary <= credited {
				continue
			}
			for i := range w.Tasks {
				if w.Tasks[i].ID == row.ID && w.Tasks[i].Unit == row.Unit {
					w.Tasks[i].CarryOver = max(0, w.Tasks[i].CarryOver-(boundary-credited))
					if record.LegacyCredit == nil {
						record.LegacyCredit = make(map[string]int)
					}
					record.LegacyCredit[row.ID] = boundary
					break
				}
			}
		}
	}
	if w.DayRecords == nil {
		w.DayRecords = make(map[string]DayLearningRecord)
	}
	if w.History == nil {
		w.History = make(map[string]DayStatus)
	}
	w.DayRecords[key] = record
	w.History[key] = record.Status()
	if !hasOld || old.Inferred {
		return
	}

	// Build removed rows so deleting a row preserves incoming debt without fresh quota or completion.
	present := make(map[string]bool, len(record.Tasks))
	for _, r := range record.Tasks {
		present[r.ID] = true
	}
	var removed []DayTaskRecord
	for _, prior := range old.Tasks {
		if slices.Contains(record.DeletedTaskIDs, prior.ID) && !present[prior.ID] {
			row := prior
			row.Baseline = 0
			row.Goal = nil
			row.Completed = 0
			row.AdvanceSent = nil
			row.AdvanceReceived = nil
			removed = append(removed, row)
		}
	}

	today := StartOfDay(w.CurrentDay.Time, loc)
	for _, row := range append(append([]DayTaskRecord(nil), record.Tasks...), removed...) {
		var prior *DayTaskRecord
		for i := range old.Tasks {
			if old.Tasks[i].ID == row.ID {
				prior = &old.Tasks[i]
				break
			}
		}
		if prior == nil {
			continue
		}
		prevCarry := prior.OutgoingCarry(old.SkipFreshQuota)
		corrCarry := row.OutgoingCarry(record.SkipFreshQuota)
		prevAdv := derefInt(prior.AdvanceSent)
		corrAdv := derefInt(row.AdvanceSent)
		cursor := AddDays(record.Date.Time, 1, loc)

		for cursor.Before(today) && (prevCarry != corrCarry || prevAdv != corrAdv) {
			nextKey := DayKey(cursor, loc)
			next, ok := w.DayRecords[nextKey]
			if !ok || next.Inferred {
				break
			}
			idx := -1
			for i := range next.Tasks {
				if next.Tasks[i].ID == row.ID {
					idx = i
					break
				}
			}
			if idx < 0 || next.Tasks[idx].Unit != row.Unit ||
				next.Tasks[idx].CarryOver != prevCarry ||
				derefInt(next.Tasks[idx].AdvanceReceived) != prevAdv {
				break
			}
			origRow := next.Tasks[idx]
			next.Tasks[idx].CarryOver = corrCarry
			if corrAdv > 0 {
				next.Tasks[idx].AdvanceReceived = ptrInt(corrAdv)
			} else {
				next.Tasks[idx].AdvanceReceived = nil
			}
			if vs := next.Tasks[idx].ValidAdvanceSent(); vs > 0 {
				next.Tasks[idx].AdvanceSent = ptrInt(vs)
			} else {
				next.Tasks[idx].AdvanceSent = nil
			}
			prevCarry = origRow.OutgoingCarry(next.SkipFreshQuota)
			corrCarry = next.Tasks[idx].OutgoingCarry(next.SkipFreshQuota)
			prevAdv = derefInt(origRow.AdvanceSent)
			corrAdv = derefInt(next.Tasks[idx].AdvanceSent)
			w.DayRecords[nextKey] = next
			w.History[nextKey] = next.Status()
			cursor = AddDays(cursor, 1, loc)
		}

		if SameDay(cursor, today, loc) {
			for i := range w.Tasks {
				if w.Tasks[i].ID == row.ID && w.Tasks[i].IsLearningActive() &&
					w.Tasks[i].Unit == row.Unit && w.Tasks[i].CarryOver == prevCarry &&
					derefInt(w.Tasks[i].ActiveAdvance) == prevAdv {
					w.Tasks[i].CarryOver = corrCarry
					if corrAdv > 0 {
						w.Tasks[i].ActiveAdvance = ptrInt(corrAdv)
					} else {
						w.Tasks[i].ActiveAdvance = nil
					}
					w.Tasks[i].ReconcilePendingAdvance(today, loc)
					break
				}
			}
		}
	}
}

type BackfillRowInput struct {
	TaskID         string               `json:"taskID"`
	Completed      *int                 `json:"completed"` // nil = unrecorded/blank, 0 = explicitly 0
	OptionProgress []TaskOptionProgress `json:"optionProgress,omitempty"`
}

type BackfillNoteInput struct {
	TaskID  string `json:"taskID"`
	Title   string `json:"title"`
	Content string `json:"content"`
}

func (w *WorkspaceData) BackfillOptions(row DayTaskRecord) []TaskOption {
	if len(row.Options) > 0 {
		out := make([]TaskOption, len(row.Options))
		copy(out, row.Options)
		return out
	}
	var options []TaskOption
	for _, t := range w.Tasks {
		if t.ID == row.ID && t.Unit == row.Unit && equalStrPtr(t.CountUnit, row.CountUnit) {
			options = append(options, t.Options...)
			break
		}
	}
	for _, p := range row.OptionProgress {
		found := false
		for i := range options {
			if options[i].ID == p.ID {
				options[i].Title = p.Title
				found = true
				break
			}
		}
		if !found {
			options = append(options, TaskOption{ID: p.ID, Title: p.Title, Action: TaskOptionActionNone})
		}
	}
	return options
}

func (w *WorkspaceData) SaveSupplementRecord(
	date time.Time,
	rows []BackfillRowInput,
	notes []BackfillNoteInput,
	creditLegacyCarry bool,
	now time.Time,
	loc *time.Location,
) bool {
	day := StartOfDay(date, loc)
	if !day.Before(StartOfDay(w.CurrentDay.Time, loc)) {
		return false
	}
	rec := w.LearningRecordOn(day, loc)
	rowIdxByID := make(map[string]int, len(rec.Tasks))
	for i, r := range rec.Tasks {
		rowIdxByID[r.ID] = i
	}
	for _, n := range notes {
		if _, ok := rowIdxByID[n.TaskID]; !ok || len([]rune(n.Content)) > 10_000 {
			return false
		}
	}
	type preparedRow struct {
		input   BackfillRowInput
		options []TaskOption
		prog    []TaskOptionProgress
	}
	prepared := make(map[string]preparedRow, len(rows))
	for _, r := range rows {
		idx, ok := rowIdxByID[r.TaskID]
		if !ok {
			return false
		}
		if _, dup := prepared[r.TaskID]; dup {
			return false
		}
		if r.Completed == nil {
			if len(r.OptionProgress) > 0 {
				return false
			}
			prepared[r.TaskID] = preparedRow{input: r}
			continue
		}
		amt := *r.Completed
		if amt < 0 || amt > 1_000_000 {
			return false
		}
		var validOpts []TaskOption
		var cleanProg []TaskOptionProgress
		if len(r.OptionProgress) > 0 {
			validOpts = w.BackfillOptions(rec.Tasks[idx])
			if len(validOpts) == 0 {
				return false
			}
			optByID := make(map[string]TaskOption, len(validOpts))
			for _, o := range validOpts {
				optByID[o.ID] = o
			}
			seenOpt := make(map[string]int, len(r.OptionProgress))
			sum := 0
			for _, op := range r.OptionProgress {
				if _, ok := optByID[op.ID]; !ok {
					return false
				}
				if _, dup := seenOpt[op.ID]; dup {
					return false
				}
				if op.Completed < 0 || op.Completed > amt {
					return false
				}
				sum += op.Completed
				if sum > amt {
					return false
				}
				seenOpt[op.ID] = op.Completed
			}
			for _, o := range validOpts {
				if c := seenOpt[o.ID]; c > 0 {
					cleanProg = append(cleanProg, TaskOptionProgress{ID: o.ID, Title: o.Title, Completed: c})
				}
			}
		}
		prepared[r.TaskID] = preparedRow{input: r, options: validOpts, prog: cleanProg}
	}

	anyProgressTouched := false
	optionDeductions := make(map[string]map[string]map[string]int)
	for i := range rec.Tasks {
		pr, ok := prepared[rec.Tasks[i].ID]
		if !ok {
			continue
		}
		if pr.input.Completed == nil {
			rec.Tasks[i].Completed = 0
			rec.Tasks[i].ProgressRecorded = ptrBool(false)
			rec.Tasks[i].OptionProgress = nil
			rec.Tasks[i].AdvanceSent = nil
		} else {
			anyProgressTouched = true
			prevByOpt := make(map[string]int, len(rec.Tasks[i].OptionProgress))
			for _, op := range rec.Tasks[i].OptionProgress {
				prevByOpt[op.ID] = op.Completed
			}
			rec.Tasks[i].Completed = *pr.input.Completed
			rec.Tasks[i].ProgressRecorded = ptrBool(true)
			if len(pr.options) > 0 {
				rec.Tasks[i].Options = pr.options
			}
			rec.Tasks[i].OptionProgress = pr.prog
			if len(pr.prog) > 0 {
				uk := UnitKey(rec.Tasks[i].Unit, NormalizedCountUnit(rec.Tasks[i].Unit, rec.Tasks[i].CountUnit))
				deltaMap := make(map[string]int)
				for _, item := range pr.prog {
					if gain := item.Completed - prevByOpt[item.ID]; gain > 0 {
						deltaMap[item.ID] = gain
					}
				}
				if len(deltaMap) > 0 {
					if optionDeductions[rec.Tasks[i].ID] == nil {
						optionDeductions[rec.Tasks[i].ID] = make(map[string]map[string]int)
					}
					optionDeductions[rec.Tasks[i].ID][uk] = deltaMap
				}
			}
			if vs := rec.Tasks[i].ValidAdvanceSent(); vs > 0 {
				rec.Tasks[i].AdvanceSent = ptrInt(vs)
			} else {
				rec.Tasks[i].AdvanceSent = nil
			}
		}
	}

	prevPoolsByTask := make(map[string]map[string]int, len(optionDeductions))
	for taskID := range optionDeductions {
		acc := w.AccumulatedWorkFor(taskID, loc)
		pools := make(map[string]int, len(acc.OptionBreakdowns))
		for _, b := range acc.OptionBreakdowns {
			pools[b.ID] = b.UnattributedPool
		}
		prevPoolsByTask[taskID] = pools
	}

	if anyProgressTouched || w.DayRecords[DayKey(day, loc)].Tasks != nil {
		at := NewAppleTime(now)
		rec.UpdatedAt = &at
		w.CorrectLearningRecord(rec, creditLegacyCarry, loc)
	}
	for _, n := range notes {
		title := n.Title
		if title == "" {
			for _, r := range rec.Tasks {
				if r.ID == n.TaskID {
					title = r.Title
					break
				}
			}
		}
		w.SetNote(n.TaskID, title, n.Content, day, now, loc)
	}
	for _, r := range rows {
		w.ReconcileOptionAllocationsWithDeductions(r.TaskID, optionDeductions[r.TaskID], prevPoolsByTask[r.TaskID], loc)
	}
	return true
}

func (w *WorkspaceData) DeleteLearningRecord(taskID string, date, now time.Time, loc *time.Location) bool {
	day := StartOfDay(date, loc)
	if !day.Before(StartOfDay(w.CurrentDay.Time, loc)) {
		return false
	}
	key := DayKey(day, loc)
	rec, hasRec := w.DayRecords[key]
	hasRow := false
	if hasRec {
		for _, r := range rec.Tasks {
			if r.ID == taskID {
				hasRow = true
				break
			}
		}
	}
	hasNote := false
	for _, n := range w.TaskNotes {
		if n.TaskID == taskID && SameDay(n.Day.Time, day, loc) {
			hasNote = true
			break
		}
	}
	if !hasRow && !hasNote {
		return false
	}
	if hasRec {
		rec = cloneDayRecord(rec)
		rec.Tasks = slices.DeleteFunc(rec.Tasks, func(r DayTaskRecord) bool { return r.ID == taskID })
		if !slices.Contains(rec.DeletedTaskIDs, taskID) {
			rec.DeletedTaskIDs = append(rec.DeletedTaskIDs, taskID)
		}
		at := NewAppleTime(now)
		rec.UpdatedAt = &at
		if hasRow {
			w.CorrectLearningRecord(rec, false, loc)
		} else {
			w.DayRecords[key] = rec
		}
	}
	w.TaskNotes = slices.DeleteFunc(w.TaskNotes, func(n TaskNote) bool {
		return n.TaskID == taskID && SameDay(n.Day.Time, day, loc)
	})
	w.ReconcileOptionAllocations(taskID, loc)
	return true
}
