package quota

import (
	"errors"
	"slices"
	"strings"
	"time"
)

type TaskMergeHistorySource string

const (
	MergeKeepPrimary   TaskMergeHistorySource = "keepPrimary"
	MergeKeepSecondary TaskMergeHistorySource = "keepSecondary"
	MergeCombineBoth   TaskMergeHistorySource = "combineBoth"
	MergeFresh         TaskMergeHistorySource = "fresh"
)

type TaskMergePlan struct {
	PrimaryID     string                 `json:"primaryID"`
	SecondaryID   string                 `json:"secondaryID"`
	Draft         TaskDraft              `json:"draft"`
	HistorySource TaskMergeHistorySource `json:"historySource"`
}

func (w *WorkspaceData) MergeTasks(plan TaskMergePlan, now time.Time, loc *time.Location) (string, error) {
	if plan.PrimaryID == plan.SecondaryID {
		return "", errors.New("不能合并同一个待办")
	}
	title, cu, opts, phaseIDs, err := validateDraft(plan.Draft, w.GoalPhases)
	if err != nil {
		return "", err
	}
	w.AdvanceDay(now, true, loc)
	pIdx, sIdx := -1, -1
	for i := range w.Tasks {
		if w.Tasks[i].ID == plan.PrimaryID && w.Tasks[i].IsLearningActive() {
			pIdx = i
		}
		if w.Tasks[i].ID == plan.SecondaryID && w.Tasks[i].IsLearningActive() {
			sIdx = i
		}
	}
	if pIdx < 0 || sIdx < 0 {
		return "", errors.New("仅可合并活动中的待办")
	}
	primary, secondary := w.Tasks[pIdx], w.Tasks[sIdx]
	insertIdx := min(pIdx, sIdx)
	sched := now
	if plan.Draft.ScheduledDate != nil && !plan.Draft.ScheduledDate.Time.IsZero() {
		sched = plan.Draft.ScheduledDate.ResolveIn(loc)
	} else if !plan.Draft.Daily {
		switch plan.HistorySource {
		case MergeKeepSecondary:
			sched = secondary.ScheduledDate.Time
		case MergeKeepPrimary, MergeCombineBoth:
			sched = primary.ScheduledDate.Time
		}
	}
	sameMeasure := func(t LearningTask) bool {
		return t.Unit == plan.Draft.Unit && (plan.Draft.Unit != TaskUnitCount || equalStrPtr(t.CountUnit, cu))
	}

	var merged LearningTask
	switch plan.HistorySource {
	case MergeKeepPrimary:
		w.RetainLearningProgress(secondary, loc)
		merged = w.buildInheritedTask(primary, title, plan.Draft, cu, opts, phaseIDs, sched, sameMeasure(primary), loc)
	case MergeKeepSecondary:
		w.RetainLearningProgress(primary, loc)
		merged = w.buildInheritedTask(secondary, title, plan.Draft, cu, opts, phaseIDs, sched, sameMeasure(secondary), loc)
	case MergeFresh:
		w.RetainLearningProgress(primary, loc)
		w.RetainLearningProgress(secondary, loc)
		at := 0
		if plan.Draft.Daily || SameDay(sched, w.CurrentDay.Time, loc) {
			at = plan.Draft.Target
		}
		merged = LearningTask{
			ID: NewUUID(), Title: title, CategoryID: plan.Draft.CategoryID, Unit: plan.Draft.Unit,
			Target: plan.Draft.Target, GoalTarget: plan.Draft.GoalTarget, Daily: plan.Draft.Daily,
			ScheduledDate: NewAppleTime(sched), CreatedAt: NewAppleTime(now), ActiveTarget: ptrInt(at),
			CountUnit: cu, Options: opts, SelectedOptionID: pickSelectedOption(opts, nil),
			CompletionRequired: ptrBool(plan.Draft.CompletionRequired), PhaseIDs: phaseIDs,
		}
	case MergeCombineBoth:
		pMatch, sMatch := sameMeasure(primary), sameMeasure(secondary)
		merged = buildCombinedTask(primary, secondary, title, plan.Draft, cu, opts, phaseIDs, sched, pMatch, sMatch, w.CurrentDay.Time, loc)
		if !pMatch {
			w.RetainLearningProgress(primary, loc)
		}
		if !sMatch {
			w.RetainLearningProgress(secondary, loc)
		}
		if !merged.IsActionable(w.CurrentDay.Time, loc) {
			if pMatch && primary.IsActionable(w.CurrentDay.Time, loc) {
				w.RetainLearningProgress(primary, loc)
			}
			if sMatch && secondary.IsActionable(w.CurrentDay.Time, loc) {
				w.RetainLearningProgress(secondary, loc)
			}
		}
		merged.ReconcilePendingAdvance(w.CurrentDay.Time, loc)
		w.mergeHistoryRecords(secondary, primary, title, plan.Draft.Unit, loc)
	default:
		return "", errors.New("无效的合并历史策略")
	}

	w.Tasks = slices.DeleteFunc(w.Tasks, func(t LearningTask) bool { return t.ID == primary.ID || t.ID == secondary.ID })
	if insertIdx > len(w.Tasks) {
		insertIdx = len(w.Tasks)
	}
	w.Tasks = slices.Insert(w.Tasks, insertIdx, merged)

	switch plan.HistorySource {
	case MergeKeepPrimary:
		w.ReconcileOptionAllocationsForUpdatedOptions(primary.ID, opts)
		w.ReconcileOptionAllocations(primary.ID, loc)
	case MergeKeepSecondary:
		w.ReconcileOptionAllocationsForUpdatedOptions(secondary.ID, opts)
		w.ReconcileOptionAllocations(secondary.ID, loc)
	case MergeCombineBoth:
		w.mergeOptionAllocations(secondary.ID, primary.ID, opts, loc)
	}
	return merged.ID, nil
}

func (w *WorkspaceData) buildInheritedTask(base LearningTask, title string, d TaskDraft, cu *string, opts []TaskOption, phaseIDs []string, sched time.Time, keepProgress bool, loc *time.Location) LearningTask {
	upd := base
	upd.Title = title
	upd.CategoryID = d.CategoryID
	upd.Unit = d.Unit
	upd.CountUnit = cu
	upd.Options = opts
	upd.SelectedOptionID = pickSelectedOption(opts, base.SelectedOptionID)
	upd.Target = d.Target
	upd.GoalTarget = d.GoalTarget
	upd.Daily = d.Daily
	upd.CompletionRequired = ptrBool(d.CompletionRequired)
	upd.ScheduledDate = NewAppleTime(sched)
	upd.PhaseIDs = phaseIDs
	if keepProgress {
		upd.OptionCompleted = remapOptionCompleted(base.OptionCompleted, base.Completed, opts, upd.SelectedOptionID)
	} else {
		w.RetainLearningProgress(base, loc)
		upd.Completed = 0
		upd.CarryOver = 0
		upd.ActiveAdvance = nil
		upd.AdvanceCredit = nil
		upd.AdvanceDate = nil
		upd.AdvanceSent = nil
		upd.OptionCompleted = nil
	}
	scheduleChanged := base.Daily != d.Daily || (!d.Daily && !SameDay(base.ScheduledDate.Time, sched, loc))
	if scheduleChanged {
		if upd.IsScheduled(w.CurrentDay.Time, loc) {
			upd.ActiveTarget = ptrInt(d.Target)
		} else {
			upd.ActiveTarget = ptrInt(0)
		}
	} else if base.EffectiveActiveTarget() > 0 {
		upd.ActiveTarget = ptrInt(d.Target)
	}
	upd.ReconcilePendingAdvance(w.CurrentDay.Time, loc)
	if keepProgress && base.IsActionable(w.CurrentDay.Time, loc) && !upd.IsActionable(w.CurrentDay.Time, loc) {
		w.RetainLearningProgress(base, loc)
	}
	return upd
}

func buildCombinedTask(primary, secondary LearningTask, title string, d TaskDraft, cu *string, opts []TaskOption, phaseIDs []string, sched time.Time, pMatch, sMatch bool, currentDay time.Time, loc *time.Location) LearningTask {
	comb := primary
	if secondary.CreatedAt.Time.Before(primary.CreatedAt.Time) {
		comb.CreatedAt = secondary.CreatedAt
	}
	comb.Title = title
	comb.CategoryID = d.CategoryID
	comb.Unit = d.Unit
	comb.CountUnit = cu
	comb.Options = opts
	sel := pickSelectedOption(opts, primary.SelectedOptionID)
	if sel == nil {
		sel = pickSelectedOption(opts, secondary.SelectedOptionID)
	}
	comb.SelectedOptionID = sel
	comb.Target = d.Target
	comb.GoalTarget = d.GoalTarget
	comb.Daily = d.Daily
	comb.ScheduledDate = NewAppleTime(sched)
	comb.CompletionRequired = ptrBool(d.CompletionRequired)
	comb.PhaseIDs = phaseIDs
	if d.Daily || SameDay(sched, currentDay, loc) {
		comb.ActiveTarget = ptrInt(d.Target)
	} else {
		comb.ActiveTarget = ptrInt(0)
	}

	var matching []LearningTask
	if pMatch {
		matching = append(matching, primary)
	}
	if sMatch {
		matching = append(matching, secondary)
	}
	if len(matching) == 0 {
		comb.Completed, comb.CarryOver = 0, 0
		comb.ActiveAdvance, comb.AdvanceCredit, comb.AdvanceDate, comb.AdvanceSent, comb.OptionCompleted = nil, nil, nil, nil, nil
		return comb
	}
	comp, carry, actAdv, credit, sent := 0, 0, 0, 0, 0
	nextDay := AddDays(currentDay, 1, loc)
	rawOpts := make(map[string]int)
	for _, t := range matching {
		comp = min(1_000_000, comp+t.Completed)
		carry = min(1_000_000, carry+t.CarryOver)
		actAdv += derefInt(t.ActiveAdvance)
		if t.AdvanceDate != nil && SameDay(t.AdvanceDate.Time, nextDay, loc) {
			credit += derefInt(t.AdvanceCredit)
			sent += derefInt(t.AdvanceSent)
		}
		if len(t.OptionCompleted) > 0 {
			for k, v := range t.OptionCompleted {
				if v > 0 {
					rawOpts[k] += v
				}
			}
		} else if t.Completed > 0 {
			if fb := t.SelectedOption(); fb != nil {
				rawOpts[fb.ID] += t.Completed
			} else if len(opts) > 0 {
				rawOpts[opts[0].ID] += t.Completed
			}
		}
	}
	comb.Completed = comp
	comb.CarryOver = carry
	if actAdv > 0 {
		comb.ActiveAdvance = ptrInt(actAdv)
	} else {
		comb.ActiveAdvance = nil
	}
	if credit > 0 {
		at := NewAppleTime(nextDay)
		comb.AdvanceCredit = ptrInt(credit)
		comb.AdvanceDate = &at
	} else {
		comb.AdvanceCredit, comb.AdvanceDate = nil, nil
	}
	if sent > 0 {
		comb.AdvanceSent = ptrInt(sent)
	} else {
		comb.AdvanceSent = nil
	}
	comb.OptionCompleted = remapOptionCompleted(rawOpts, comp, opts, comb.SelectedOptionID)
	return comb
}

func (w *WorkspaceData) mergeHistoryRecords(secondary, primary LearningTask, mergedTitle string, preferredUnit TaskUnit, loc *time.Location) {
	for k, rec := range w.DayRecords {
		if SameDay(rec.Date.Time, w.CurrentDay.Time, loc) {
			continue
		}
		idxA, idxB := -1, -1
		for i, row := range rec.Tasks {
			if row.ID == primary.ID {
				idxA = i
			}
			if row.ID == secondary.ID {
				idxB = i
			}
		}
		if idxA < 0 && idxB >= 0 {
			rec.Tasks[idxB].ID = primary.ID
			rec.DeletedTaskIDs = slices.DeleteFunc(rec.DeletedTaskIDs, func(s string) bool { return s == primary.ID })
			if c, ok := rec.LegacyCredit[secondary.ID]; ok {
				delete(rec.LegacyCredit, secondary.ID)
				rec.LegacyCredit[primary.ID] += c
			}
			w.DayRecords[k] = rec
		} else if idxA >= 0 && idxB >= 0 {
			rowA, rowB := rec.Tasks[idxA], rec.Tasks[idxB]
			sameUnit := rowA.Unit == rowB.Unit && (rowA.Unit != TaskUnitCount || equalStrPtr(rowA.CountUnit, rowB.CountUnit))
			if sameUnit {
				rec.Tasks[idxA] = combineDayRow(rowA, rowB, mergedTitle, rec)
				rec.Tasks = slices.Delete(rec.Tasks, idxB, idxB+1)
				if c, ok := rec.LegacyCredit[secondary.ID]; ok {
					delete(rec.LegacyCredit, secondary.ID)
					rec.LegacyCredit[primary.ID] += c
				}
			} else if rowB.Unit == preferredUnit && rowA.Unit != preferredUnit {
				rec.Tasks[idxA].ID = secondary.ID
				rec.Tasks[idxB].ID = primary.ID
			}
			w.DayRecords[k] = rec
		}
	}
	// Merge task notes
	var mergedNotes []TaskNote
	for _, n := range w.TaskNotes {
		if n.TaskID == secondary.ID {
			n.TaskID = primary.ID
			n.Title = mergedTitle
		}
		if n.TaskID == primary.ID {
			mergedInto := false
			for j := range mergedNotes {
				if mergedNotes[j].TaskID == primary.ID && SameDay(mergedNotes[j].Day.Time, n.Day.Time, loc) {
					combined := mergedNotes[j].Content + "\n\n" + n.Content
					if len([]rune(combined)) > 10_000 {
						combined = string([]rune(combined)[:10_000])
					}
					mergedNotes[j].Content = combined
					if n.UpdatedAt.Time.After(mergedNotes[j].UpdatedAt.Time) {
						mergedNotes[j].UpdatedAt = n.UpdatedAt
					}
					mergedInto = true
					break
				}
			}
			if !mergedInto {
				mergedNotes = append(mergedNotes, n)
			}
		} else {
			mergedNotes = append(mergedNotes, n)
		}
	}
	w.TaskNotes = mergedNotes
	for i := range w.TaskWorkConversions {
		if w.TaskWorkConversions[i].TaskID == secondary.ID {
			w.TaskWorkConversions[i].TaskID = primary.ID
		}
	}
	for i := range w.TaskLifecycleRecords {
		if w.TaskLifecycleRecords[i].TaskID == secondary.ID {
			w.TaskLifecycleRecords[i].TaskID = primary.ID
		}
	}
}

func combineDayRow(a, b DayTaskRecord, title string, rec DayLearningRecord) DayTaskRecord {
	c := a
	c.Title = title
	c.Baseline += b.Baseline
	if a.Goal != nil || b.Goal != nil {
		ga, gb := a.Baseline, b.Baseline
		if a.Goal != nil {
			ga = *a.Goal
		}
		if b.Goal != nil {
			gb = *b.Goal
		}
		c.Goal = ptrInt(ga + gb)
	}
	c.CarryOver = min(1_000_000, a.CarryOver+b.CarryOver)
	c.Completed = min(1_000_000, a.Completed+b.Completed)
	if a.ProgressRecorded != nil || b.ProgressRecorded != nil {
		c.ProgressRecorded = ptrBool(rec.HasProgress(a) || rec.HasProgress(b))
	}
	if a.AdvanceSent != nil || b.AdvanceSent != nil {
		c.AdvanceSent = ptrInt(derefInt(a.AdvanceSent) + derefInt(b.AdvanceSent))
	}
	if a.AdvanceReceived != nil || b.AdvanceReceived != nil {
		c.AdvanceReceived = ptrInt(derefInt(a.AdvanceReceived) + derefInt(b.AdvanceReceived))
	}
	if a.CompletionRequired != nil || b.CompletionRequired != nil {
		c.CompletionRequired = ptrBool(a.IsRequired() || b.IsRequired())
	}
	var mergedOpts []TaskOption
	seenOptIDs := make(map[string]bool)
	for _, opt := range append(append([]TaskOption(nil), a.Options...), b.Options...) {
		if !seenOptIDs[opt.ID] {
			seenOptIDs[opt.ID] = true
			mergedOpts = append(mergedOpts, opt)
		}
	}
	c.Options = mergedOpts

	var progOrder []string
	progByID := make(map[string]TaskOptionProgress)
	for _, entry := range append(append([]TaskOptionProgress(nil), a.OptionProgress...), b.OptionProgress...) {
		if existing, ok := progByID[entry.ID]; ok {
			existing.Completed = min(1_000_000, existing.Completed+entry.Completed)
			progByID[entry.ID] = existing
		} else {
			progOrder = append(progOrder, entry.ID)
			progByID[entry.ID] = entry
		}
	}
	if len(progOrder) > 0 {
		mergedProg := make([]TaskOptionProgress, 0, len(progOrder))
		for _, id := range progOrder {
			mergedProg = append(mergedProg, progByID[id])
		}
		c.OptionProgress = mergedProg
	} else {
		c.OptionProgress = nil
	}
	return c
}

func (w *WorkspaceData) mergeOptionAllocations(secondaryID, primaryID string, mergedOpts []TaskOption, loc *time.Location) {
	if len(w.TaskOptionAllocations) == 0 {
		return
	}
	byID := make(map[string]TaskOption, len(mergedOpts))
	byTitle := make(map[string]TaskOption, len(mergedOpts))
	for _, o := range mergedOpts {
		byID[o.ID] = o
		byTitle[strings.ToLower(strings.TrimSpace(o.Title))] = o
	}
	var out []TaskOptionAllocation
	for _, e := range w.TaskOptionAllocations {
		if e.TaskID != primaryID && e.TaskID != secondaryID {
			out = append(out, e)
			continue
		}
		if len(mergedOpts) == 0 || e.Amount <= 0 {
			continue
		}
		target, ok := byID[e.OptionID]
		if !ok {
			target, ok = byTitle[strings.ToLower(strings.TrimSpace(e.OptionTitle))]
		}
		if !ok {
			continue
		}
		cu := NormalizedCountUnit(e.Unit, e.CountUnit)
		uk := UnitKey(e.Unit, cu)
		merged := false
		for j := range out {
			if out[j].TaskID == primaryID && out[j].UnitKey() == uk && out[j].OptionID == target.ID {
				out[j].Amount = min(1_000_000, out[j].Amount+e.Amount)
				merged = true
				break
			}
		}
		if !merged {
			out = append(out, TaskOptionAllocation{
				TaskID: primaryID, Unit: e.Unit, CountUnit: cu,
				OptionID: target.ID, OptionTitle: target.Title, Amount: e.Amount,
			})
		}
	}
	w.TaskOptionAllocations = out
	w.ReconcileOptionAllocations(primaryID, loc)
}
