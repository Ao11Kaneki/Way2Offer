package quota

import "time"

func ptrInt(v int) *int       { return &v }
func ptrBool(v bool) *bool    { return &v }
func ptrStr(v string) *string { return &v }
func derefInt(p *int) int {
	if p == nil {
		return 0
	}
	return *p
}

func (t LearningTask) IsRequired() bool {
	if t.CompletionRequired == nil {
		return true
	}
	return *t.CompletionRequired
}

func (t LearningTask) IsLearningActive() bool { return t.LearningState == nil }

func (t LearningTask) EffectiveActiveTarget() int {
	if t.ActiveTarget != nil {
		return *t.ActiveTarget
	}
	return t.Target
}

func (t LearningTask) SelectedOption() *TaskOption {
	if len(t.Options) == 0 {
		return nil
	}
	if t.SelectedOptionID != nil {
		for i := range t.Options {
			if t.Options[i].ID == *t.SelectedOptionID {
				return &t.Options[i]
			}
		}
	}
	return &t.Options[0]
}

func (t LearningTask) ActiveOptionProgress() []TaskOptionProgress {
	if len(t.Options) == 0 {
		return nil
	}
	var rows []TaskOptionProgress
	for _, opt := range t.Options {
		if amt := t.OptionCompleted[opt.ID]; amt > 0 {
			rows = append(rows, TaskOptionProgress{ID: opt.ID, Title: opt.Title, Completed: amt})
		}
	}
	return rows
}

func (t *LearningTask) ApplyCompleted(newCompleted int, optionID *string) {
	clamped := max(0, min(newCompleted, 1_000_000))
	delta := clamped - t.Completed
	t.Completed = clamped
	if len(t.Options) == 0 || clamped == 0 {
		t.OptionCompleted = nil
		return
	}
	targetID := t.Options[0].ID
	if sel := t.SelectedOption(); sel != nil {
		targetID = sel.ID
	}
	if optionID != nil {
		for _, opt := range t.Options {
			if opt.ID == *optionID {
				targetID = opt.ID
				break
			}
		}
	}
	valid := make(map[string]bool, len(t.Options))
	for _, opt := range t.Options {
		valid[opt.ID] = true
	}
	m := make(map[string]int)
	existingSum := 0
	for k, v := range t.OptionCompleted {
		if valid[k] && v > 0 {
			m[k] = v
			existingSum += v
		}
	}
	if existingSum != clamped-delta {
		if unattributed := max(0, (clamped-delta)-existingSum); unattributed > 0 {
			m[targetID] += unattributed
		}
	}
	if delta > 0 {
		m[targetID] += delta
	} else if delta < 0 {
		rem := -delta
		if cur := m[targetID]; cur > 0 {
			take := min(cur, rem)
			m[targetID] -= take
			if m[targetID] == 0 {
				delete(m, targetID)
			}
			rem -= take
		}
		for i := len(t.Options) - 1; i >= 0 && rem > 0; i-- {
			oid := t.Options[i].ID
			if cur := m[oid]; cur > 0 {
				take := min(cur, rem)
				m[oid] -= take
				if m[oid] == 0 {
					delete(m, oid)
				}
				rem -= take
			}
		}
	}
	if len(m) == 0 {
		t.OptionCompleted = nil
	} else {
		t.OptionCompleted = m
	}
}

func (t LearningTask) TotalTarget() int {
	return max(0, t.EffectiveActiveTarget()-derefInt(t.ActiveAdvance)) + t.CarryOver
}

func (t LearningTask) Progress() float64 {
	tt := t.TotalTarget()
	if tt == 0 && derefInt(t.ActiveAdvance) > 0 {
		return 1
	}
	denom := max(tt, 1)
	p := float64(t.Completed) / float64(denom)
	if p > 1 {
		return 1
	}
	if p < 0 {
		return 0
	}
	return p
}

func (t LearningTask) IsDone() bool {
	tt := t.TotalTarget()
	return (tt == 0 && t.EffectiveActiveTarget() > 0 && derefInt(t.ActiveAdvance) > 0) ||
		(tt > 0 && t.Completed >= tt)
}

func (t LearningTask) TotalGoalTarget() *int {
	if t.GoalTarget == nil || t.EffectiveActiveTarget() <= 0 {
		return nil
	}
	v := max(0, *t.GoalTarget-derefInt(t.ActiveAdvance)) + t.CarryOver
	return &v
}

func (t LearningTask) GoalMet() bool {
	tg := t.TotalGoalTarget()
	return tg != nil && t.Completed >= *tg
}

func (t *LearningTask) ReconcilePendingAdvance(day time.Time, loc *time.Location) {
	next := AddDays(day, 1, loc)
	matches := t.AdvanceDate != nil && SameDay(t.AdvanceDate.Time, next, loc)
	amount := 0
	if t.Daily && t.IsScheduled(day, loc) && matches {
		amount = min(max(0, derefInt(t.AdvanceSent)), max(0, derefInt(t.AdvanceCredit)), t.Target, max(0, t.Completed-t.TotalTarget()))
	}
	if amount > 0 {
		t.AdvanceSent = ptrInt(amount)
		t.AdvanceCredit = ptrInt(amount)
		at := NewAppleTime(next)
		t.AdvanceDate = &at
	} else {
		t.AdvanceSent = nil
		t.AdvanceCredit = nil
		t.AdvanceDate = nil
	}
}

func (t LearningTask) IsScheduled(date time.Time, loc *time.Location) bool {
	if !t.IsLearningActive() {
		return false
	}
	if StartOfDay(t.CreatedAt.Time, loc).After(StartOfDay(date, loc)) {
		return false
	}
	return t.Daily || SameDay(t.ScheduledDate.Time, date, loc)
}

func (t LearningTask) IsActionable(date time.Time, loc *time.Location) bool {
	return t.IsLearningActive() && (t.IsScheduled(date, loc) || t.CarryOver > 0)
}

func (t LearningTask) MatchesPhase(activePhaseID *string) bool {
	if activePhaseID == nil || len(t.PhaseIDs) == 0 {
		return true
	}
	for _, id := range t.PhaseIDs {
		if id == *activePhaseID {
			return true
		}
	}
	return false
}

func (t LearningTask) IsRequiredInPhase(activePhaseID *string) bool {
	return t.IsRequired() && t.MatchesPhase(activePhaseID)
}
