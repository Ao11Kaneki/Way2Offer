package quota

import (
	"sort"
	"strings"
	"time"
)

type HistoryPeriod string

const (
	PeriodWeek  HistoryPeriod = "week"
	PeriodMonth HistoryPeriod = "month"
	PeriodYear  HistoryPeriod = "year"
)

type LearningHistoryDay struct {
	DayKey         string             `json:"dayKey"`
	Date           AppleTime          `json:"date"`
	Status         DayStatus          `json:"status"`
	Record         *DayLearningRecord `json:"record,omitempty"`
	Notes          []TaskNote         `json:"notes"`
	IsToday        bool               `json:"isToday"`
	IsInProgress   bool               `json:"isInProgress"`
	CompletedTasks int                `json:"completedTasks"`
	RequiredTasks  int                `json:"requiredTasks"`
}

type TaskLearningAmount struct {
	TaskID         string               `json:"taskID"`
	Title          string               `json:"title"`
	Unit           TaskUnit             `json:"unit"`
	CountUnit      *string              `json:"countUnit,omitempty"`
	Completed      int                  `json:"completed"`
	OptionProgress []TaskOptionProgress `json:"optionProgress"`
}

type LearningHistorySummary struct {
	Period          HistoryPeriod        `json:"period"`
	StartDay        string               `json:"startDay"`
	EndDay          string               `json:"endDay"`
	Met             int                  `json:"met"`
	Excellent       int                  `json:"excellent"`
	Missed          int                  `json:"missed"`
	Leave           int                  `json:"leave"`
	Rest            int                  `json:"rest"`
	NoteCount       int                  `json:"noteCount"`
	CompletedTasks  int                  `json:"completedTasks"`
	RequiredTasks   int                  `json:"requiredTasks"`
	Days            []LearningHistoryDay `json:"days"`
	LearningAmounts []TaskLearningAmount `json:"learningAmounts"`
}

func PeriodInterval(period HistoryPeriod, anchor time.Time, loc *time.Location) (start, endExclusive time.Time) {
	d := StartOfDay(anchor, loc)
	l := ResolveLoc(loc)
	switch period {
	case PeriodWeek:
		// Monday-first week
		wd := int(d.Weekday())
		offset := (wd + 6) % 7
		start = AddDays(d, -offset, l)
		endExclusive = AddDays(start, 7, l)
	case PeriodMonth:
		start = time.Date(d.Year(), d.Month(), 1, 0, 0, 0, 0, l)
		endExclusive = time.Date(d.Year(), d.Month()+1, 1, 0, 0, 0, 0, l)
	case PeriodYear:
		start = time.Date(d.Year(), time.January, 1, 0, 0, 0, 0, l)
		endExclusive = time.Date(d.Year()+1, time.January, 1, 0, 0, 0, 0, l)
	default:
		start = d
		endExclusive = AddDays(d, 1, l)
	}
	return start, endExclusive
}

func (w *WorkspaceData) RecordedLearningDay(date time.Time, loc *time.Location) LearningHistoryDay {
	day := StartOfDay(date, loc)
	key := DayKey(day, loc)
	isToday := SameDay(day, w.CurrentDay.Time, loc)
	var rec *DayLearningRecord
	if isToday {
		r := w.CurrentLearningRecord(loc)
		rec = &r
	} else if stored, ok := w.DayRecords[key]; ok {
		if stored.Tasks == nil {
			stored.Tasks = []DayTaskRecord{}
		}
		rec = &stored
	}
	notes := make([]TaskNote, 0)
	for _, n := range w.TaskNotes {
		if SameDay(n.Day.Time, day, loc) {
			notes = append(notes, n)
		}
	}
	st := w.StatusOn(day, loc)
	completed, required := 0, 0
	if rec != nil {
		for _, row := range rec.Tasks {
			if row.IsRequired() && rec.HasProgress(row) && (row.Baseline > 0 || row.TotalTarget() > 0) {
				required++
				if row.Completed >= row.TotalTarget() {
					completed++
				}
			}
		}
	}
	return LearningHistoryDay{
		DayKey:         key,
		Date:           NewAppleTime(day),
		Status:         st,
		Record:         rec,
		Notes:          notes,
		IsToday:        isToday,
		IsInProgress:   isToday && st == DayStatusMissed,
		CompletedTasks: completed,
		RequiredTasks:  required,
	}
}

func (w *WorkspaceData) LearningSummary(period HistoryPeriod, anchor time.Time, loc *time.Location) LearningHistorySummary {
	start, endExcl := PeriodInterval(period, anchor, loc)
	today := StartOfDay(w.CurrentDay.Time, loc)
	notesByDay := make(map[string][]TaskNote)
	for _, n := range w.TaskNotes {
		k := DayKey(n.Day.Time, loc)
		notesByDay[k] = append(notesByDay[k], n)
	}

	days := make([]LearningHistoryDay, 0)
	var met, exc, missed, leave, rest, noteCount, compTasks, reqTasks int
	for cur := start; cur.Before(endExcl) && !cur.After(today); cur = AddDays(cur, 1, loc) {
		k := DayKey(cur, loc)
		isToday := SameDay(cur, today, loc)
		var rec *DayLearningRecord
		if isToday {
			r := w.CurrentLearningRecord(loc)
			rec = &r
		} else if stored, ok := w.DayRecords[k]; ok {
			if stored.Tasks == nil {
				stored.Tasks = []DayTaskRecord{}
			}
			rec = &stored
		}
		notes := notesByDay[k]
		if notes == nil {
			notes = []TaskNote{}
		}
		st := w.StatusOn(cur, loc)
		hasContent := (rec != nil && len(rec.Tasks) > 0) || len(notes) > 0 || st != DayStatusNeutral
		if !hasContent {
			continue
		}
		cT, rT := 0, 0
		if rec != nil {
			for _, row := range rec.Tasks {
				if row.IsRequired() && rec.HasProgress(row) && (row.Baseline > 0 || row.TotalTarget() > 0) {
					rT++
					if row.Completed >= row.TotalTarget() {
						cT++
					}
				}
			}
		}
		d := LearningHistoryDay{
			DayKey:         k,
			Date:           NewAppleTime(cur),
			Status:         st,
			Record:         rec,
			Notes:          notes,
			IsToday:        isToday,
			IsInProgress:   isToday && st == DayStatusMissed,
			CompletedTasks: cT,
			RequiredTasks:  rT,
		}
		days = append(days, d)
		switch st {
		case DayStatusComplete:
			met++
		case DayStatusExcellent:
			exc++
		case DayStatusMissed:
			if !isToday {
				missed++
			}
		case DayStatusLeave:
			leave++
		case DayStatusRest:
			rest++
		}
		noteCount += len(notes)
		compTasks += cT
		reqTasks += rT
	}

	// Aggregate learning amounts newest-first (matches Swift LearningHistory.swift)
	type amtKey struct {
		taskID string
		unit   TaskUnit
		cu     string
	}
	amounts := make([]TaskLearningAmount, 0)
	idxByKey := make(map[amtKey]int)
	sortedDays := append([]LearningHistoryDay(nil), days...)
	sort.Slice(sortedDays, func(i, j int) bool { return sortedDays[i].Date.Time.After(sortedDays[j].Date.Time) })
	for _, d := range sortedDays {
		if d.Record == nil {
			continue
		}
		for _, row := range d.Record.Tasks {
			if !d.Record.HasProgress(row) || row.Completed <= 0 {
				continue
			}
			cu := NormalizedCountUnit(row.Unit, row.CountUnit)
			cuStr := ""
			if cu != nil {
				cuStr = *cu
			}
			k := amtKey{taskID: row.ID, unit: row.Unit, cu: cuStr}
			idx, ok := idxByKey[k]
			if !ok {
				idx = len(amounts)
				idxByKey[k] = idx
				amounts = append(amounts, TaskLearningAmount{
					TaskID: row.ID, Title: row.Title, Unit: row.Unit, CountUnit: cu,
					Completed: row.Completed, OptionProgress: []TaskOptionProgress{},
				})
			} else {
				amounts[idx].Completed += row.Completed
			}
			for _, op := range row.OptionProgress {
				if op.Completed <= 0 {
					continue
				}
				found := false
				for oi := range amounts[idx].OptionProgress {
					existing := &amounts[idx].OptionProgress[oi]
					same := (existing.ID != "" && op.ID != "" && strings.EqualFold(existing.ID, op.ID)) ||
						((existing.ID == "" || op.ID == "") && existing.Title == op.Title)
					if same {
						existing.Completed += op.Completed
						if existing.Title == "" && op.Title != "" {
							existing.Title = op.Title
						}
						found = true
						break
					}
				}
				if !found {
					amounts[idx].OptionProgress = append(amounts[idx].OptionProgress, op)
				}
			}
		}
	}

	return LearningHistorySummary{
		Period:          period,
		StartDay:        DayKey(start, loc),
		EndDay:          DayKey(AddDays(endExcl, -1, loc), loc),
		Met:             met,
		Excellent:       exc,
		Missed:          missed,
		Leave:           leave,
		Rest:            rest,
		NoteCount:       noteCount,
		CompletedTasks:  compTasks,
		RequiredTasks:   reqTasks,
		Days:            days,
		LearningAmounts: amounts,
	}
}
