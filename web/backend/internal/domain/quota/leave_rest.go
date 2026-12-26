package quota

import (
	"slices"
	"sort"
	"strings"
	"time"
)

func (w *WorkspaceData) AddLeave(start time.Time, days int, reason string, carryForward bool, loc *time.Location) bool {
	trimmed := strings.TrimSpace(reason)
	if trimmed == "" || days < 1 || days > 365 {
		return false
	}
	first := StartOfDay(start, loc)
	end := AddDays(first, days, loc)
	leave := LeaveRecord{
		ID:           NewUUID(),
		Start:        NewAppleTime(first),
		Days:         days,
		Reason:       trimmed,
		CarryForward: carryForward,
	}
	for _, existing := range w.Leaves {
		if existing.Contains(first, loc) || leave.Contains(StartOfDay(existing.Start.Time, loc), loc) {
			return false
		}
	}
	w.Leaves = append(w.Leaves, leave)

	curDay := StartOfDay(w.CurrentDay.Time, loc)
	limit := end
	if curDay.Before(limit) {
		limit = curDay
	}
	for day := first; day.Before(limit); day = AddDays(day, 1, loc) {
		key := DayKey(day, loc)
		if _, exists := w.DayRecords[key]; exists {
			rec := w.LearningRecordOn(day, loc)
			rec.OnLeave = true
			rec.OnRest = nil
			rec.SkipFreshQuota = !carryForward
			w.CorrectLearningRecord(rec, false, loc)
		} else {
			if w.History == nil {
				w.History = make(map[string]DayStatus)
			}
			w.History[key] = DayStatusLeave
		}
	}
	if len(w.RestDays) > 0 {
		overlap := make(map[string]bool, days)
		for day := first; day.Before(end); day = AddDays(day, 1, loc) {
			overlap[DayKey(day, loc)] = true
		}
		w.RestDays = slices.DeleteFunc(w.RestDays, func(k string) bool { return overlap[k] })
		if len(w.RestDays) == 0 {
			w.RestDays = nil
		}
	}
	return true
}

func (w *WorkspaceData) CancelLeaveOn(date time.Time, loc *time.Location) bool {
	day := StartOfDay(date, loc)
	idx := -1
	for i := range w.Leaves {
		if w.Leaves[i].Contains(day, loc) {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	leave := w.Leaves[idx]
	w.Leaves = slices.Delete(w.Leaves, idx, idx+1)
	first := StartOfDay(leave.Start.Time, loc)
	before := DaysBetween(first, day, loc)
	after := leave.Days - before - 1
	var remaining []LeaveRecord
	if before > 0 {
		prefix := leave
		prefix.Days = before
		remaining = append(remaining, prefix)
	}
	if after > 0 {
		suffix := leave
		if before > 0 {
			suffix.ID = NewUUID()
		}
		suffix.Start = NewAppleTime(AddDays(day, 1, loc))
		suffix.Days = after
		remaining = append(remaining, suffix)
	}
	w.Leaves = slices.Insert(w.Leaves, idx, remaining...)

	if day.Before(StartOfDay(w.CurrentDay.Time, loc)) {
		key := DayKey(day, loc)
		if rec, ok := w.DayRecords[key]; ok {
			rec.OnLeave = false
			rec.SkipFreshQuota = false
			if rec.OriginalStatus != nil && *rec.OriginalStatus == DayStatusLeave {
				rec.OriginalStatus = nil
			}
			w.CorrectLearningRecord(rec, false, loc)
		} else if w.History[key] == DayStatusLeave {
			w.History[key] = DayStatusNeutral
		}
	}
	return true
}

func (w *WorkspaceData) CancelRemainingLeave(id string, now time.Time, loc *time.Location) bool {
	day := StartOfDay(now, loc)
	idx := -1
	for i := range w.Leaves {
		if w.Leaves[i].ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	first := StartOfDay(w.Leaves[idx].Start.Time, loc)
	elapsed := max(0, DaysBetween(first, day, loc))
	if elapsed >= w.Leaves[idx].Days {
		return false
	}
	if elapsed == 0 {
		w.Leaves = slices.Delete(w.Leaves, idx, idx+1)
	} else {
		w.Leaves[idx].Days = elapsed
	}
	return true
}

func (w *WorkspaceData) QualifiesForRestStreak(date time.Time, loc *time.Location) bool {
	day := StartOfDay(date, loc)
	if !day.Before(StartOfDay(w.CurrentDay.Time, loc)) {
		return false
	}
	st := w.StatusOn(day, loc)
	return st == DayStatusComplete || st == DayStatusExcellent
}

func (w *WorkspaceData) ConsecutiveQualifyingStudyDaysBeforeToday(loc *time.Location) int {
	count := 0
	cursor := AddDays(w.CurrentDay.Time, -1, loc)
	for w.QualifiesForRestStreak(cursor, loc) {
		count++
		cursor = AddDays(cursor, -1, loc)
	}
	return count
}

func (w *WorkspaceData) ShouldOfferRestToday(loc *time.Location) bool {
	today := StartOfDay(w.CurrentDay.Time, loc)
	if w.LeaveOn(today, loc) != nil || w.IsRestDay(today, loc) {
		return false
	}
	todayKey := DayKey(today, loc)
	if w.RestPromptDismissedDay != nil && *w.RestPromptDismissedDay == todayKey {
		return false
	}
	ts := w.CurrentLearningRecord(loc).Status()
	if ts == DayStatusComplete || ts == DayStatusExcellent {
		return false
	}
	return w.ConsecutiveQualifyingStudyDaysBeforeToday(loc) >= 5
}

func (w *WorkspaceData) TakeRestOn(date time.Time, loc *time.Location) bool {
	day := StartOfDay(date, loc)
	if w.LeaveOn(day, loc) != nil || w.IsRestDay(day, loc) {
		return false
	}
	key := DayKey(day, loc)
	set := make(map[string]bool, len(w.RestDays)+1)
	for _, k := range w.RestDays {
		set[k] = true
	}
	set[key] = true
	keys := make([]string, 0, len(set))
	for k := range set {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	w.RestDays = keys

	today := StartOfDay(w.CurrentDay.Time, loc)
	if SameDay(day, today, loc) {
		w.RestPromptDismissedDay = nil
	} else if day.Before(today) {
		if _, exists := w.DayRecords[key]; exists {
			rec := w.LearningRecordOn(day, loc)
			rec.OnRest = ptrBool(true)
			rec.SkipFreshQuota = true
			w.CorrectLearningRecord(rec, false, loc)
		} else {
			if w.History == nil {
				w.History = make(map[string]DayStatus)
			}
			w.History[key] = DayStatusRest
		}
	}
	return true
}

func (w *WorkspaceData) AddRest(start time.Time, days int, loc *time.Location) bool {
	if days < 1 || days > 365 {
		return false
	}
	first := StartOfDay(start, loc)
	dates := make([]time.Time, 0, days)
	for i := 0; i < days; i++ {
		d := AddDays(first, i, loc)
		if w.LeaveOn(d, loc) != nil || w.IsRestDay(d, loc) {
			return false
		}
		dates = append(dates, d)
	}
	for _, d := range dates {
		w.TakeRestOn(d, loc)
	}
	return true
}

func (w *WorkspaceData) CancelRestOn(date time.Time, loc *time.Location) bool {
	day := StartOfDay(date, loc)
	key := DayKey(day, loc)
	idx := slices.Index(w.RestDays, key)
	if idx < 0 {
		return false
	}
	w.RestDays = slices.Delete(w.RestDays, idx, idx+1)
	if len(w.RestDays) == 0 {
		w.RestDays = nil
	}
	today := StartOfDay(w.CurrentDay.Time, loc)
	if SameDay(day, today, loc) {
		w.RestPromptDismissedDay = ptrStr(key)
	} else if day.Before(today) {
		if rec, exists := w.DayRecords[key]; exists {
			rec.OnRest = nil
			rec.SkipFreshQuota = false
			if rec.OriginalStatus != nil && *rec.OriginalStatus == DayStatusRest {
				rec.OriginalStatus = nil
			}
			w.CorrectLearningRecord(rec, false, loc)
		} else if w.History[key] == DayStatusRest {
			w.History[key] = DayStatusNeutral
		}
	}
	return true
}

func (w *WorkspaceData) DismissRestPromptToday(loc *time.Location) {
	w.RestPromptDismissedDay = ptrStr(DayKey(w.CurrentDay.Time, loc))
}
