package quota

import (
	"errors"
	"math"
	"slices"
	"strings"
	"time"
)

type TaskDraft struct {
	Title              string       `json:"title"`
	CategoryID         *string      `json:"categoryID,omitempty"`
	Unit               TaskUnit     `json:"unit"`
	CountUnit          *string      `json:"countUnit,omitempty"`
	Target             int          `json:"target"`
	GoalTarget         *int         `json:"goalTarget,omitempty"`
	Daily              bool         `json:"daily"`
	ScheduledDate      *AppleTime   `json:"scheduledDate,omitempty"`
	CompletionRequired bool         `json:"completionRequired"`
	Options            []TaskOption `json:"options,omitempty"`
	PhaseIDs           []string     `json:"phaseIDs,omitempty"`
}

func validateDraft(d TaskDraft, phases []GoalPhase) (title string, cu *string, opts []TaskOption, phaseIDs []string, err error) {
	title = strings.TrimSpace(d.Title)
	if title == "" {
		return "", nil, nil, nil, errors.New("任务名称不能为空")
	}
	if d.Unit != TaskUnitCount && d.Unit != TaskUnitMinutes {
		return "", nil, nil, nil, errors.New("无效的计量单位")
	}
	if d.Target < 1 || d.Target > 100_000 {
		return "", nil, nil, nil, errors.New("基本量需在 1–100000 之间")
	}
	if d.GoalTarget != nil && (*d.GoalTarget < d.Target || *d.GoalTarget > 100_000) {
		return "", nil, nil, nil, errors.New("目标量不能小于基本量")
	}
	cu = NormalizedCountUnit(d.Unit, d.CountUnit)
	if cu != nil && (len([]rune(*cu)) > 12 || strings.ContainsAny(*cu, "\r\n")) {
		return "", nil, nil, nil, errors.New("自定义单位最多 12 字且不能换行")
	}
	if len(d.Options) > 0 {
		if len(d.Options) < 2 || len(d.Options) > 8 {
			return "", nil, nil, nil, errors.New("内部选项需设置 2–8 项")
		}
		seenTitle := make(map[string]bool)
		seenID := make(map[string]bool)
		opts = make([]TaskOption, 0, len(d.Options))
		for _, o := range d.Options {
			ot := strings.TrimSpace(o.Title)
			if ot == "" || len([]rune(ot)) > 30 || strings.ContainsAny(ot, "\r\n") {
				return "", nil, nil, nil, errors.New("选项名称不能为空且最多 30 字")
			}
			low := strings.ToLower(ot)
			if seenTitle[low] {
				return "", nil, nil, nil, errors.New("选项名称不能重复")
			}
			seenTitle[low] = true
			oid := o.ID
			if oid == "" {
				oid = NewUUID()
			}
			if seenID[oid] {
				return "", nil, nil, nil, errors.New("选项 ID 重复")
			}
			seenID[oid] = true
			act := o.Action
			if act == "" {
				act = TaskOptionActionNone
			}
			if act != TaskOptionActionNone && act != TaskOptionActionInterview && act != TaskOptionActionMemorize {
				return "", nil, nil, nil, errors.New("无效的选项动作")
			}
			opts = append(opts, TaskOption{ID: oid, Title: ot, Action: act})
		}
	}
	if len(d.PhaseIDs) > 0 {
		set := make(map[string]bool, len(d.PhaseIDs))
		for _, id := range d.PhaseIDs {
			set[id] = true
		}
		for _, p := range phases {
			if set[p.ID] {
				phaseIDs = append(phaseIDs, p.ID)
			}
		}
	}
	return title, cu, opts, phaseIDs, nil
}

func (w *WorkspaceData) AddTask(d TaskDraft, now time.Time, loc *time.Location) (*LearningTask, error) {
	if len(w.Goals) > 0 && w.SelectedGoal() == nil {
		return nil, errors.New("当前无进行中目标")
	}
	title, cu, opts, phaseIDs, err := validateDraft(d, w.GoalPhases)
	if err != nil {
		return nil, err
	}
	sched := now
	if d.ScheduledDate != nil && !d.ScheduledDate.Time.IsZero() {
		sched = d.ScheduledDate.ResolveIn(loc)
	}
	activeTarget := 0
	if d.Daily || SameDay(sched, now, loc) {
		activeTarget = d.Target
	}
	var selOpt *string
	if len(opts) > 0 {
		selOpt = ptrStr(opts[0].ID)
	}
	task := LearningTask{
		ID:                 NewUUID(),
		Title:              title,
		CategoryID:         d.CategoryID,
		Unit:               d.Unit,
		Target:             d.Target,
		GoalTarget:         d.GoalTarget,
		Daily:              d.Daily,
		ScheduledDate:      NewAppleTime(sched),
		CreatedAt:          NewAppleTime(now),
		ActiveTarget:       ptrInt(activeTarget),
		CountUnit:          cu,
		Options:            opts,
		SelectedOptionID:   selOpt,
		CompletionRequired: ptrBool(d.CompletionRequired),
		PhaseIDs:           phaseIDs,
	}
	w.Tasks = append(w.Tasks, task)
	return &w.Tasks[len(w.Tasks)-1], nil
}

func (w *WorkspaceData) UpdateTask(id string, d TaskDraft, workConversions []TaskWorkConversionInput, now time.Time, loc *time.Location) error {
	title, cu, opts, phaseIDs, err := validateDraft(d, w.GoalPhases)
	if err != nil {
		return err
	}
	w.AdvanceDay(now, true, loc)
	idx := -1
	for i := range w.Tasks {
		if w.Tasks[i].ID == id && w.Tasks[i].IsLearningActive() {
			idx = i
			break
		}
	}
	if idx < 0 {
		return errors.New("未找到对应活动待办")
	}
	orig := w.Tasks[idx]
	hasAdvance := derefInt(orig.ActiveAdvance) > 0 || derefInt(orig.AdvanceCredit) > 0
	sameUnit := orig.Unit == d.Unit && (!hasAdvance || orig.Unit != TaskUnitCount || equalStrPtr(orig.CountUnit, cu))
	if !sameUnit && (orig.Completed != 0 || orig.CarryOver != 0 || hasAdvance) {
		return errors.New("已有进度、结转或预付时不能更改计量单位")
	}
	if workConversions != nil {
		sources := w.WorkConversionSources(id, d.Unit, cu, loc)
		if !validateConversions(workConversions, sources) {
			return errors.New("历史累计已变化，请重新选择换算数量")
		}
	}
	sched := orig.ScheduledDate.Time
	if d.ScheduledDate != nil && !d.ScheduledDate.Time.IsZero() {
		sched = d.ScheduledDate.ResolveIn(loc)
	}
	upd := orig
	upd.Title = title
	upd.CategoryID = d.CategoryID
	upd.Unit = d.Unit
	upd.CountUnit = cu
	upd.Options = opts
	upd.SelectedOptionID = pickSelectedOption(opts, orig.SelectedOptionID)
	upd.OptionCompleted = remapOptionCompleted(orig.OptionCompleted, upd.Completed, opts, upd.SelectedOptionID)
	upd.Target = d.Target
	upd.GoalTarget = d.GoalTarget
	upd.Daily = d.Daily
	upd.CompletionRequired = ptrBool(d.CompletionRequired)
	upd.PhaseIDs = phaseIDs
	upd.ScheduledDate = NewAppleTime(sched)

	scheduleChanged := orig.Daily != d.Daily || (!d.Daily && !SameDay(orig.ScheduledDate.Time, sched, loc))
	if scheduleChanged {
		if upd.IsScheduled(w.CurrentDay.Time, loc) {
			upd.ActiveTarget = ptrInt(d.Target)
		} else {
			upd.ActiveTarget = ptrInt(0)
		}
	} else if orig.EffectiveActiveTarget() > 0 {
		upd.ActiveTarget = ptrInt(d.Target)
	}
	upd.ReconcilePendingAdvance(w.CurrentDay.Time, loc)
	if orig.IsActionable(w.CurrentDay.Time, loc) && !upd.IsActionable(w.CurrentDay.Time, loc) {
		retained := orig
		retained.AdvanceSent = upd.AdvanceSent
		w.RetainLearningProgress(retained, loc)
	}
	w.Tasks[idx] = upd

	if len(workConversions) > 0 {
		throughDay := AddDays(w.CurrentDay.Time, -1, loc)
		var added []TaskWorkConversion
		for _, c := range workConversions {
			added = append(added, TaskWorkConversion{
				TaskID: id, ThroughDay: NewAppleTime(throughDay),
				Source: c.Source, Unit: d.Unit, CountUnit: cu, ConvertedTotal: c.ConvertedTotal,
			})
		}
		w.TaskWorkConversions = append(w.TaskWorkConversions, added...)
		w.MigrateOptionAllocationsOnConversion(id, added, loc)
	}
	w.ReconcileOptionAllocationsForUpdatedOptions(id, upd.Options)
	w.ReconcileOptionAllocations(id, loc)
	return nil
}

func pickSelectedOption(opts []TaskOption, prev *string) *string {
	if len(opts) == 0 {
		return nil
	}
	if prev != nil {
		for _, o := range opts {
			if o.ID == *prev {
				return ptrStr(o.ID)
			}
		}
	}
	return ptrStr(opts[0].ID)
}

func remapOptionCompleted(raw map[string]int, totalCompleted int, opts []TaskOption, selectedID *string) map[string]int {
	if len(opts) == 0 {
		return nil
	}
	fallback := opts[0].ID
	if selectedID != nil {
		fallback = *selectedID
	}
	if len(raw) > 0 {
		valid := make(map[string]bool, len(opts))
		for _, o := range opts {
			valid[o.ID] = true
		}
		mapped := make(map[string]int)
		orphaned := 0
		for k, v := range raw {
			if v <= 0 {
				continue
			}
			if valid[k] {
				mapped[k] += v
			} else {
				orphaned += v
			}
		}
		if orphaned > 0 {
			mapped[fallback] += orphaned
		}
		if len(mapped) == 0 {
			return nil
		}
		return mapped
	}
	if totalCompleted > 0 {
		return map[string]int{fallback: totalCompleted}
	}
	return nil
}

func validateConversions(inputs []TaskWorkConversionInput, sources []TaskWorkUnitTotal) bool {
	if len(inputs) != len(sources) {
		return false
	}
	srcByID := make(map[string]int, len(sources))
	for _, s := range sources {
		srcByID[s.ID()] = s.Total
	}
	seen := make(map[string]bool, len(inputs))
	for _, in := range inputs {
		id := in.Source.ID()
		if seen[id] || in.ConvertedTotal < 0 || in.ConvertedTotal > 1_000_000 {
			return false
		}
		expected, ok := srcByID[id]
		if !ok || expected != in.Source.Total {
			return false
		}
		seen[id] = true
	}
	return true
}

func (w *WorkspaceData) SetProgress(id string, value int, optionID *string, loc *time.Location) bool {
	for i := range w.Tasks {
		if w.Tasks[i].ID == id && w.Tasks[i].IsLearningActive() {
			amount := max(0, min(value, 1_000_000))
			if w.Tasks[i].Completed == amount {
				return true
			}
			w.Tasks[i].ApplyCompleted(amount, optionID)
			w.Tasks[i].ReconcilePendingAdvance(w.CurrentDay.Time, loc)
			return true
		}
	}
	return false
}

func (w *WorkspaceData) SetOptionProgress(id string, optionValues map[string]int, loc *time.Location) bool {
	for i := range w.Tasks {
		if w.Tasks[i].ID == id && w.Tasks[i].IsLearningActive() && len(w.Tasks[i].Options) > 0 {
			cleaned := make(map[string]int)
			sum := 0
			for _, o := range w.Tasks[i].Options {
				val := max(0, min(optionValues[o.ID], 1_000_000))
				if val > 0 {
					cleaned[o.ID] = val
					sum = min(1_000_000, sum+val)
				}
			}
			w.Tasks[i].Completed = sum
			if len(cleaned) == 0 {
				w.Tasks[i].OptionCompleted = nil
			} else {
				w.Tasks[i].OptionCompleted = cleaned
			}
			w.Tasks[i].ReconcilePendingAdvance(w.CurrentDay.Time, loc)
			return true
		}
	}
	return false
}

func (w *WorkspaceData) SetComplete(id string, done bool, loc *time.Location) bool {
	for _, t := range w.Tasks {
		if t.ID == id && t.IsLearningActive() {
			next := 0
			if done {
				next = max(t.Completed, min(t.TotalTarget(), 1_000_000))
			}
			return w.SetProgress(id, next, nil, loc)
		}
	}
	return false
}

func (w *WorkspaceData) ToggleComplete(id string, loc *time.Location) bool {
	for _, t := range w.Tasks {
		if t.ID == id && t.IsLearningActive() {
			return w.SetComplete(id, !t.IsDone(), loc)
		}
	}
	return false
}

func (w *WorkspaceData) IncrementProgress(id string, loc *time.Location) bool {
	for _, t := range w.Tasks {
		if t.ID == id && t.IsLearningActive() {
			step := t.Unit.IncrementStep()
			next := min(max(0, t.Completed), 1_000_000-step) + step
			return w.SetProgress(id, next, nil, loc)
		}
	}
	return false
}

func (w *WorkspaceData) SelectTaskOption(taskID, optionID string) bool {
	for i := range w.Tasks {
		if w.Tasks[i].ID == taskID {
			for _, o := range w.Tasks[i].Options {
				if o.ID == optionID {
					w.Tasks[i].SelectedOptionID = ptrStr(optionID)
					return true
				}
			}
		}
	}
	return false
}

func (w *WorkspaceData) AdvanceLimit(t LearningTask, now time.Time, loc *time.Location) int {
	if !t.Daily || !t.IsLearningActive() || !t.IsActionable(w.CurrentDay.Time, loc) || !SameDay(w.CurrentDay.Time, now, loc) {
		return 0
	}
	nextDay := AddDays(w.CurrentDay.Time, 1, loc)
	already := 0
	if t.AdvanceDate != nil && SameDay(t.AdvanceDate.Time, nextDay, loc) {
		already = derefInt(t.AdvanceCredit)
	}
	return min(max(0, t.Completed-t.TotalTarget()-already), max(0, t.Target-already))
}

func (w *WorkspaceData) AdvanceToNextDay(id string, amount int, now time.Time, loc *time.Location) bool {
	w.AdvanceDay(now, true, loc)
	if amount < 1 || amount > 1_000_000 || !SameDay(w.CurrentDay.Time, now, loc) {
		return false
	}
	nextDay := AddDays(w.CurrentDay.Time, 1, loc)
	for i := range w.Tasks {
		if w.Tasks[i].ID != id {
			continue
		}
		if w.Tasks[i].AdvanceDate != nil && !SameDay(w.Tasks[i].AdvanceDate.Time, nextDay, loc) {
			return false
		}
		if amount > w.AdvanceLimit(w.Tasks[i], now, loc) {
			return false
		}
		w.Tasks[i].AdvanceCredit = ptrInt(derefInt(w.Tasks[i].AdvanceCredit) + amount)
		at := NewAppleTime(nextDay)
		w.Tasks[i].AdvanceDate = &at
		w.Tasks[i].AdvanceSent = ptrInt(derefInt(w.Tasks[i].AdvanceSent) + amount)
		return true
	}
	return false
}

func (w *WorkspaceData) DeleteTask(id string, loc *time.Location) bool {
	idx := -1
	for i := range w.Tasks {
		if w.Tasks[i].ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	task := w.Tasks[idx]
	if task.IsActionable(w.CurrentDay.Time, loc) || (task.StateChangedAt != nil && SameDay(task.StateChangedAt.Time, w.CurrentDay.Time, loc)) {
		w.RetainLearningProgress(task, loc)
	}
	w.Tasks = slices.Delete(w.Tasks, idx, idx+1)
	return true
}

func (w *WorkspaceData) ReorderTasks(orderedIDs []string) bool {
	seen := make(map[string]bool, len(orderedIDs))
	for _, id := range orderedIDs {
		if seen[id] {
			return false
		}
		seen[id] = true
	}
	var slots []int
	lookup := make(map[string]LearningTask, len(w.Tasks))
	for i, t := range w.Tasks {
		lookup[t.ID] = t
		if seen[t.ID] {
			if !t.IsLearningActive() {
				return false
			}
			slots = append(slots, i)
		}
	}
	if len(slots) != len(orderedIDs) {
		return false
	}
	for i, slot := range slots {
		w.Tasks[slot] = lookup[orderedIDs[i]]
	}
	return true
}

func (w *WorkspaceData) StopLearning(id string, state TaskLearningState, now time.Time, loc *time.Location) bool {
	if state != TaskLearningStatePaused && state != TaskLearningStateFinished {
		return false
	}
	w.AdvanceDay(now, true, loc)
	for i := range w.Tasks {
		if w.Tasks[i].ID == id && w.Tasks[i].Daily && w.Tasks[i].IsLearningActive() {
			w.RetainLearningProgress(w.Tasks[i], loc)
			action := TaskLifecyclePaused
			if state == TaskLearningStateFinished {
				action = TaskLifecycleFinished
			}
			rec := TaskLifecycleRecord{
				ID: NewUUID(), TaskID: w.Tasks[i].ID, Title: w.Tasks[i].Title,
				Date: NewAppleTime(now), Action: action, Unit: w.Tasks[i].Unit,
				CountUnit: w.Tasks[i].CountUnit, Completed: w.Tasks[i].Completed,
				TotalTarget: w.Tasks[i].TotalTarget(), CarryOver: w.Tasks[i].CarryOver,
			}
			w.TaskLifecycleRecords = append(w.TaskLifecycleRecords, rec)
			st := state
			at := NewAppleTime(now)
			w.Tasks[i].LearningState = &st
			w.Tasks[i].StateChangedAt = &at
			return true
		}
	}
	return false
}

func (w *WorkspaceData) ResumeLearning(id string, now time.Time, loc *time.Location) bool {
	w.AdvanceDay(now, true, loc)
	for i := range w.Tasks {
		if w.Tasks[i].ID == id && !w.Tasks[i].IsLearningActive() {
			task := w.Tasks[i]
			w.TaskLifecycleRecords = append(w.TaskLifecycleRecords, TaskLifecycleRecord{
				ID: NewUUID(), TaskID: task.ID, Title: task.Title,
				Date: NewAppleTime(now), Action: TaskLifecycleResumed, Unit: task.Unit,
				CountUnit: task.CountUnit, Completed: task.Completed,
				TotalTarget: task.TotalTarget(), CarryOver: task.CarryOver,
			})
			if task.StateChangedAt == nil || !SameDay(task.StateChangedAt.Time, now, loc) {
				if task.IsDailyQuiz() {
					w.Tasks[i].CarryOver = 0
				} else {
					w.Tasks[i].CarryOver = NewDayTaskRecord(task, nil).OutgoingCarry(false)
				}
				w.Tasks[i].Completed = 0
				w.Tasks[i].OptionCompleted = nil
				w.Tasks[i].ActiveTarget = ptrInt(task.Target)
				w.Tasks[i].ActiveAdvance = nil
			}
			at := NewAppleTime(now)
			w.Tasks[i].LearningState = nil
			w.Tasks[i].StateChangedAt = &at
			return true
		}
	}
	return false
}

func (w *WorkspaceData) DeleteArchivedTask(id string, loc *time.Location) bool {
	hasArchivedTask := false
	hasLifecycle := false
	for _, t := range w.Tasks {
		if t.ID == id && !t.IsLearningActive() {
			hasArchivedTask = true
			if t.StateChangedAt != nil && SameDay(t.StateChangedAt.Time, w.CurrentDay.Time, loc) {
				w.RetainLearningProgress(t, loc)
			}
		}
	}
	for _, lr := range w.TaskLifecycleRecords {
		if lr.TaskID == id {
			hasLifecycle = true
			break
		}
	}
	if !hasArchivedTask && !hasLifecycle {
		return false
	}
	w.Tasks = slices.DeleteFunc(w.Tasks, func(t LearningTask) bool { return t.ID == id && !t.IsLearningActive() })
	w.TaskLifecycleRecords = slices.DeleteFunc(w.TaskLifecycleRecords, func(r TaskLifecycleRecord) bool { return r.TaskID == id })
	return true
}

func (w *WorkspaceData) DeleteLifecycleRecord(recordID string) bool {
	before := len(w.TaskLifecycleRecords)
	w.TaskLifecycleRecords = slices.DeleteFunc(w.TaskLifecycleRecords, func(r TaskLifecycleRecord) bool { return r.ID == recordID })
	return len(w.TaskLifecycleRecords) != before
}

func (w *WorkspaceData) SetNote(taskID, title, content string, date, now time.Time, loc *time.Location) {
	trimmed := strings.TrimSpace(content)
	if len([]rune(trimmed)) > 10_000 {
		trimmed = string([]rune(trimmed)[:10_000])
	}
	for i := range w.TaskNotes {
		if w.TaskNotes[i].TaskID == taskID && SameDay(w.TaskNotes[i].Day.Time, date, loc) {
			if trimmed == "" {
				w.TaskNotes = slices.Delete(w.TaskNotes, i, i+1)
			} else if w.TaskNotes[i].Content != trimmed {
				w.TaskNotes[i].Content = trimmed
				w.TaskNotes[i].UpdatedAt = NewAppleTime(now)
			}
			return
		}
	}
	if trimmed != "" {
		w.TaskNotes = append(w.TaskNotes, TaskNote{
			ID: NewUUID(), TaskID: taskID, Title: title,
			Day: NewAppleTime(StartOfDay(date, loc)), Content: trimmed, UpdatedAt: NewAppleTime(now),
		})
	}
}

func (w *WorkspaceData) SetOptionAllocations(taskID string, unit TaskUnit, countUnit *string, values map[string]int, loc *time.Location) bool {
	var task *LearningTask
	for i := range w.Tasks {
		if w.Tasks[i].ID == taskID {
			task = &w.Tasks[i]
			break
		}
	}
	if task == nil || len(task.Options) == 0 {
		return false
	}
	valid := make(map[string]bool, len(task.Options))
	for _, o := range task.Options {
		valid[o.ID] = true
	}
	reqSum := 0
	for k, v := range values {
		if !valid[k] || v < 0 || v > 1_000_000 {
			return false
		}
		reqSum += v
	}
	cu := NormalizedCountUnit(unit, countUnit)
	unitID := UnitKey(unit, cu)
	if reqSum > 0 {
		acc := w.AccumulatedWorkFor(taskID, loc)
		foundPool := false
		for _, b := range acc.OptionBreakdowns {
			if b.ID == unitID && reqSum <= b.UnattributedPool {
				foundPool = true
				break
			}
		}
		if !foundPool {
			return false
		}
	}
	var updated []TaskOptionAllocation
	for _, a := range w.TaskOptionAllocations {
		if !(a.TaskID == taskID && a.UnitKey() == unitID) {
			updated = append(updated, a)
		}
	}
	for _, o := range task.Options {
		if amt := values[o.ID]; amt > 0 {
			updated = append(updated, TaskOptionAllocation{
				TaskID: taskID, Unit: unit, CountUnit: cu, OptionID: o.ID, OptionTitle: o.Title, Amount: amt,
			})
		}
	}
	w.TaskOptionAllocations = updated
	return true
}

func (w *WorkspaceData) ReconcileOptionAllocations(taskID string, loc *time.Location) {
	w.ReconcileOptionAllocationsWithDeductions(taskID, nil, nil, loc)
}

func (w *WorkspaceData) ReconcileOptionAllocationsWithDeductions(taskID string, preferredDeductions map[string]map[string]int, previousPools map[string]int, loc *time.Location) {
	if len(w.TaskOptionAllocations) == 0 {
		return
	}
	acc := w.AccumulatedWorkFor(taskID, loc)
	pools := make(map[string]int, len(acc.OptionBreakdowns))
	for _, b := range acc.OptionBreakdowns {
		pools[b.ID] = b.UnattributedPool
	}
	if len(preferredDeductions) > 0 {
		// Only deduct up to each unit's actual unattributed-pool shrinkage so backfilling new attributed work leaves manual allocations intact.
		var budgetByUnit map[string]int
		if previousPools != nil {
			budgetByUnit = make(map[string]int, len(preferredDeductions))
			for uk := range preferredDeductions {
				budgetByUnit[uk] = max(0, previousPools[uk]-pools[uk])
			}
		}
		for i := range w.TaskOptionAllocations {
			if w.TaskOptionAllocations[i].TaskID != taskID {
				continue
			}
			uk := w.TaskOptionAllocations[i].UnitKey()
			byOpt := preferredDeductions[uk]
			if byOpt == nil {
				continue
			}
			delta := byOpt[w.TaskOptionAllocations[i].OptionID]
			if delta <= 0 {
				continue
			}
			take := min(w.TaskOptionAllocations[i].Amount, delta)
			if budgetByUnit != nil {
				take = min(take, budgetByUnit[uk])
				budgetByUnit[uk] -= take
			}
			w.TaskOptionAllocations[i].Amount -= take
		}
		w.TaskOptionAllocations = slices.DeleteFunc(w.TaskOptionAllocations, func(a TaskOptionAllocation) bool { return a.Amount <= 0 })
		if len(w.TaskOptionAllocations) == 0 {
			return
		}
	}
	unitKeys := make(map[string]bool)
	for _, a := range w.TaskOptionAllocations {
		if a.TaskID == taskID {
			unitKeys[a.UnitKey()] = true
		}
	}
	for uid := range unitKeys {
		pool := pools[uid]
		var idxs []int
		sum := 0
		for i, a := range w.TaskOptionAllocations {
			if a.TaskID == taskID && a.UnitKey() == uid {
				idxs = append(idxs, i)
				sum += a.Amount
			}
		}
		excess := sum - pool
		for i := len(idxs) - 1; i >= 0 && excess > 0; i-- {
			idx := idxs[i]
			take := min(w.TaskOptionAllocations[idx].Amount, excess)
			w.TaskOptionAllocations[idx].Amount -= take
			excess -= take
		}
	}
	w.TaskOptionAllocations = slices.DeleteFunc(w.TaskOptionAllocations, func(a TaskOptionAllocation) bool { return a.Amount <= 0 })
}

func (w *WorkspaceData) ReconcileOptionAllocationsForUpdatedOptions(taskID string, newOptions []TaskOption) {
	if len(w.TaskOptionAllocations) == 0 {
		return
	}
	if len(newOptions) == 0 {
		w.TaskOptionAllocations = slices.DeleteFunc(w.TaskOptionAllocations, func(a TaskOptionAllocation) bool { return a.TaskID == taskID })
		return
	}
	byID := make(map[string]string, len(newOptions))
	for _, o := range newOptions {
		byID[o.ID] = o.Title
	}
	var out []TaskOptionAllocation
	for _, a := range w.TaskOptionAllocations {
		if a.TaskID != taskID {
			out = append(out, a)
			continue
		}
		if title, ok := byID[a.OptionID]; ok && a.Amount > 0 {
			a.OptionTitle = title
			out = append(out, a)
		}
	}
	w.TaskOptionAllocations = out
}

func (w *WorkspaceData) MigrateOptionAllocationsOnConversion(taskID string, conversions []TaskWorkConversion, loc *time.Location) {
	if len(w.TaskOptionAllocations) == 0 || len(conversions) == 0 {
		return
	}
	for _, conv := range conversions {
		srcID := conv.Source.ID()
		var matching []TaskOptionAllocation
		var keep []TaskOptionAllocation
		for _, a := range w.TaskOptionAllocations {
			if a.TaskID == taskID && a.UnitKey() == srcID && a.Amount > 0 {
				matching = append(matching, a)
			} else {
				keep = append(keep, a)
			}
		}
		if len(matching) == 0 {
			continue
		}
		w.TaskOptionAllocations = keep
		if conv.ConvertedTotal <= 0 || conv.Source.Total <= 0 {
			continue
		}
		weights := make([]int, len(matching))
		rawSum := 0
		for i, m := range matching {
			weights[i] = m.Amount
			rawSum += m.Amount
		}
		scaledSum := int(math.Round(float64(rawSum) * float64(conv.ConvertedTotal) / float64(conv.Source.Total)))
		if scaledSum <= 0 {
			continue
		}
		scaled := DistributeProportionally(weights, scaledSum)
		targetCU := NormalizedCountUnit(conv.Unit, conv.CountUnit)
		targetKey := UnitKey(conv.Unit, targetCU)
		for i, entry := range matching {
			if scaled[i] <= 0 {
				continue
			}
			merged := false
			for j := range w.TaskOptionAllocations {
				if w.TaskOptionAllocations[j].TaskID == taskID && w.TaskOptionAllocations[j].UnitKey() == targetKey && w.TaskOptionAllocations[j].OptionID == entry.OptionID {
					w.TaskOptionAllocations[j].Amount += scaled[i]
					merged = true
					break
				}
			}
			if !merged {
				w.TaskOptionAllocations = append(w.TaskOptionAllocations, TaskOptionAllocation{
					TaskID: taskID, Unit: conv.Unit, CountUnit: targetCU,
					OptionID: entry.OptionID, OptionTitle: entry.OptionTitle, Amount: scaled[i],
				})
			}
		}
	}
	w.ReconcileOptionAllocations(taskID, loc)
}

func (w *WorkspaceData) ConvertWorkUnits(taskID string, conversions []TaskWorkConversionInput, now time.Time, loc *time.Location) error {
	if len(conversions) == 0 {
		return errors.New("未提供换算项")
	}
	w.AdvanceDay(now, true, loc)
	var task *LearningTask
	for i := range w.Tasks {
		if w.Tasks[i].ID == taskID {
			task = &w.Tasks[i]
			break
		}
	}
	if task == nil {
		return errors.New("未找到任务")
	}
	sources := w.WorkConversionSources(taskID, task.Unit, task.CountUnit, loc)
	if !validateConversions(conversions, sources) {
		return errors.New("历史累计已变化，请重新确认合并数量")
	}
	throughDay := AddDays(w.CurrentDay.Time, -1, loc)
	var added []TaskWorkConversion
	for _, c := range conversions {
		added = append(added, TaskWorkConversion{
			TaskID: taskID, ThroughDay: NewAppleTime(throughDay),
			Source: c.Source, Unit: task.Unit, CountUnit: task.CountUnit, ConvertedTotal: c.ConvertedTotal,
		})
	}
	w.TaskWorkConversions = append(w.TaskWorkConversions, added...)
	w.MigrateOptionAllocationsOnConversion(taskID, added, loc)
	w.ReconcileOptionAllocations(taskID, loc)
	return nil
}
