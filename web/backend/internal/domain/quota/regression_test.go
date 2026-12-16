package quota

import (
	"encoding/json"
	"testing"
	"time"
)

func TestCalendarDateInNegativeTimezone(t *testing.T) {
	ny, err := time.LoadLocation("America/New_York")
	if err != nil {
		t.Skip("America/New_York tz unavailable")
	}
	now := time.Date(2026, 12, 15, 10, 0, 0, 0, ny)
	w := NewDefaultWorkspace(now, ny)

	var draft TaskDraft
	if err := json.Unmarshal([]byte(`{"title":"NY Task","unit":"count","target":2,"daily":false,"scheduledDate":"2026-12-15","completionRequired":true}`), &draft); err != nil {
		t.Fatalf("unmarshal draft: %v", err)
	}
	task, err := w.AddTask(draft, now, ny)
	if err != nil {
		t.Fatalf("AddTask: %v", err)
	}
	if got := DayKey(task.ScheduledDate.Time, ny); got != "2026-12-15" {
		t.Fatalf("expected NY day 2026-12-15, got %s", got)
	}
	if !task.IsActionable(w.CurrentDay.Time, ny) {
		t.Fatalf("expected task scheduled for 2026-12-15 to be actionable on 2026-12-15 in NY")
	}
}

func TestRejectInvalidEnumsAndMergeOptionsAndBackfillDeductions(t *testing.T) {
	loc := time.UTC
	d1 := time.Date(2026, 12, 10, 9, 0, 0, 0, loc)
	d2 := time.Date(2026, 12, 11, 9, 0, 0, 0, loc)
	w := NewDefaultWorkspace(d1, loc)

	// P1-04: invalid option action rejected
	_, err := w.AddTask(TaskDraft{
		Title: "BadOpt", Unit: TaskUnitCount, Target: 2, Daily: true, CompletionRequired: true,
		Options: []TaskOption{{Title: "A", Action: "bogus"}, {Title: "B", Action: TaskOptionActionNone}},
	}, d1, loc)
	if err == nil {
		t.Fatal("expected error for invalid option action")
	}

	optA, optB := NewUUID(), NewUUID()
	t1, err := w.AddTask(TaskDraft{
		Title: "T1", Unit: TaskUnitCount, Target: 3, Daily: true, CompletionRequired: true,
		Options: []TaskOption{{ID: optA, Title: "OptA", Action: TaskOptionActionNone}, {ID: optB, Title: "OptB", Action: TaskOptionActionInterview}},
	}, d1, loc)
	if err != nil {
		t.Fatal(err)
	}
	// P1-04: invalid learningState rejected
	if w.StopLearning(t1.ID, TaskLearningState("bogus"), d1, loc) {
		t.Fatal("expected StopLearning to reject bogus state")
	}

	// P1-06: backfill rejects unknown option / overflow, and deducts preferred allocations
	w.SetProgress(t1.ID, 3, nil, loc)
	w.Tasks[0].OptionCompleted = nil // simulate unattributed historical day
	w.AdvanceDay(d2, true, loc)
	if !w.SetOptionAllocations(t1.ID, TaskUnitCount, nil, map[string]int{optA: 2}, loc) {
		t.Fatal("SetOptionAllocations failed")
	}
	if w.SaveSupplementRecord(d1, []BackfillRowInput{{TaskID: t1.ID, Completed: ptrInt(3), OptionProgress: []TaskOptionProgress{{ID: "unknown", Completed: 1}}}}, nil, false, d2, loc) {
		t.Fatal("expected unknown option ID to be rejected")
	}
	if w.SaveSupplementRecord(d1, []BackfillRowInput{{TaskID: t1.ID, Completed: ptrInt(2), OptionProgress: []TaskOptionProgress{{ID: optA, Completed: 3}}}}, nil, false, d2, loc) {
		t.Fatal("expected option > completed to be rejected")
	}
	if !w.SaveSupplementRecord(d1, []BackfillRowInput{{TaskID: t1.ID, Completed: ptrInt(3), OptionProgress: []TaskOptionProgress{{ID: optA, Completed: 2}}}}, nil, false, d2, loc) {
		t.Fatal("expected valid backfill to succeed")
	}
	for _, a := range w.TaskOptionAllocations {
		if a.TaskID == t1.ID && a.OptionID == optA && a.Amount > 0 {
			t.Fatalf("expected manual allocation for optA to be deducted to 0, got %d", a.Amount)
		}
	}

	// P1-05: combineDayRow merges options and optionProgress
	rowA := DayTaskRecord{ID: "1", Options: []TaskOption{{ID: optA, Title: "A"}}, OptionProgress: []TaskOptionProgress{{ID: optA, Title: "A", Completed: 2}}}
	rowB := DayTaskRecord{ID: "2", Options: []TaskOption{{ID: optA, Title: "A"}, {ID: optB, Title: "B"}}, OptionProgress: []TaskOptionProgress{{ID: optA, Title: "A", Completed: 1}, {ID: optB, Title: "B", Completed: 3}}}
	comb := combineDayRow(rowA, rowB, "Merged", DayLearningRecord{})
	if len(comb.Options) != 2 || len(comb.OptionProgress) != 2 || comb.OptionProgress[0].Completed != 3 || comb.OptionProgress[1].Completed != 3 {
		t.Fatalf("unexpected combined options/progress: opts=%+v prog=%+v", comb.Options, comb.OptionProgress)
	}
}

func TestBackfillEmptyOrAttributedDayPreservesHistoricalOptionAllocations(t *testing.T) {
	loc := time.UTC
	d1 := time.Date(2026, 12, 13, 9, 0, 0, 0, loc)
	d2 := time.Date(2026, 12, 14, 9, 0, 0, 0, loc)
	d3 := time.Date(2026, 12, 15, 9, 0, 0, 0, loc)
	d4 := time.Date(2026, 12, 16, 9, 0, 0, 0, loc)
	w := NewDefaultWorkspace(d1, loc)

	optReview, optSolve := NewUUID(), NewUUID()
	task, err := w.AddTask(TaskDraft{
		Title: "算法练习", Unit: TaskUnitCount, CountUnit: ptrStr("题"), Target: 6, Daily: true, CompletionRequired: true,
		Options: []TaskOption{{ID: optReview, Title: "复习", Action: TaskOptionActionNone}, {ID: optSolve, Title: "做题", Action: TaskOptionActionNone}},
	}, d1, loc)
	if err != nil {
		t.Fatal(err)
	}
	// Day 1: 30 unattributed
	w.SetProgress(task.ID, 30, nil, loc)
	w.Tasks[0].OptionCompleted = nil
	w.AdvanceDay(d2, true, loc)
	// Day 2: 6 attributed to 复习
	w.SetProgress(task.ID, 6, &optReview, loc)
	w.AdvanceDay(d3, true, loc)
	// Day 3: empty (0 completed)
	w.AdvanceDay(d4, true, loc)

	if !w.SetOptionAllocations(task.ID, TaskUnitCount, ptrStr("题"), map[string]int{optSolve: 30}, loc) {
		t.Fatal("SetOptionAllocations failed")
	}
	// Backfill empty Day 3 with 做题=6 -> must NOT deduct from historical 30 allocation
	if !w.SaveSupplementRecord(d3, []BackfillRowInput{{
		TaskID: task.ID, Completed: ptrInt(6),
		OptionProgress: []TaskOptionProgress{{ID: optSolve, Title: "做题", Completed: 6}},
	}}, nil, false, d4, loc) {
		t.Fatal("SaveSupplementRecord on empty day failed")
	}
	bd := w.AccumulatedWorkFor(task.ID, loc).OptionBreakdowns[0]
	if bd.UnattributedPool != 30 || bd.AllocatedTotal != 30 || bd.RemainingUnattributed != 0 {
		t.Fatalf("unexpected breakdown after empty-day backfill: %+v", bd)
	}
	// Switch attributed Day 2 from 复习=6 to 做题=6 -> must NOT deduct from historical 30 allocation
	if !w.SaveSupplementRecord(d2, []BackfillRowInput{{
		TaskID: task.ID, Completed: ptrInt(6),
		OptionProgress: []TaskOptionProgress{{ID: optSolve, Title: "做题", Completed: 6}},
	}}, nil, false, d4, loc) {
		t.Fatal("SaveSupplementRecord switching option failed")
	}
	bd = w.AccumulatedWorkFor(task.ID, loc).OptionBreakdowns[0]
	if bd.AllocatedTotal != 30 || bd.RemainingUnattributed != 0 {
		t.Fatalf("unexpected breakdown after option switch: %+v", bd)
	}
	// Mixed edit on Day 1 (30 unattributed -> 34 with 做题=34): pool shrinks by 30, deducts 30
	if !w.SaveSupplementRecord(d1, []BackfillRowInput{{
		TaskID: task.ID, Completed: ptrInt(34),
		OptionProgress: []TaskOptionProgress{{ID: optSolve, Title: "做题", Completed: 34}},
	}}, nil, false, d4, loc) {
		t.Fatal("SaveSupplementRecord mixed edit failed")
	}
	bd = w.AccumulatedWorkFor(task.ID, loc).OptionBreakdowns[0]
	if bd.UnattributedPool != 0 || bd.AllocatedTotal != 0 || bd.RemainingUnattributed != 0 {
		t.Fatalf("unexpected breakdown after mixed edit: %+v", bd)
	}
}
