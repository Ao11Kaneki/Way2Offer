package quota

import (
	"testing"
	"time"
)

func TestLeaveBackdatedAndSplitCancel(t *testing.T) {
	loc := time.UTC
	d1 := testDay(2026, 12, 1)
	d2 := testDay(2026, 12, 2)
	d3 := testDay(2026, 12, 3)

	w := NewDefaultWorkspace(d1, loc)
	task, _ := w.AddTask(TaskDraft{Title: "Algo", Unit: TaskUnitCount, Target: 3, Daily: true, CompletionRequired: true}, d1, loc)
	// Do 0 on day1 & day2 -> on day3 carryOver should be 6
	w.AdvanceDay(d3, true, loc)
	if w.Tasks[0].CarryOver != 6 {
		t.Fatalf("expected carryOver=6 before backdated leave, got %d", w.Tasks[0].CarryOver)
	}

	// Backdate skip-quota leave for day1..day2 (2 days) -> downstream carryOver must shrink to 0!
	if !w.AddLeave(d1, 2, "生病", false, loc) {
		t.Fatal("AddLeave failed")
	}
	if w.Tasks[0].CarryOver != 0 || w.History["2026-12-01"] != DayStatusLeave || w.History["2026-12-02"] != DayStatusLeave {
		t.Fatalf("backdated skip leave failed: carry=%d h1=%s h2=%s", w.Tasks[0].CarryOver, w.History["2026-12-01"], w.History["2026-12-02"])
	}

	// Cancel ONLY day2 -> day1 stays leave, day2 reverts to missed & carries 3 to day3
	if !w.CancelLeaveOn(d2, loc) {
		t.Fatal("CancelLeaveOn failed")
	}
	if w.StatusOn(d1, loc) != DayStatusLeave || w.History["2026-12-02"] != DayStatusMissed || w.Tasks[0].CarryOver != 3 {
		t.Fatalf("after cancelling day2 leave: d1=%s d2=%s carry=%d", w.StatusOn(d1, loc), w.History["2026-12-02"], w.Tasks[0].CarryOver)
	}
	_ = task
}

func TestRestStreakOfferAndCancel(t *testing.T) {
	loc := time.UTC
	start := testDay(2026, 12, 1)
	w := NewDefaultWorkspace(start, loc)
	task, _ := w.AddTask(TaskDraft{Title: "Bagus", Unit: TaskUnitCount, Target: 2, Daily: true, CompletionRequired: true}, start, loc)

	for i := 0; i < 5; i++ {
		day := AddDays(start, i, loc)
		w.AdvanceDay(day, true, loc)
		w.SetProgress(task.ID, 2, nil, loc)
	}
	day6 := AddDays(start, 5, loc)
	w.AdvanceDay(day6, true, loc)
	if !w.ShouldOfferRestToday(loc) || w.ConsecutiveQualifyingStudyDaysBeforeToday(loc) != 5 {
		t.Fatalf("expected rest offer after 5-day streak")
	}
	if !w.TakeRestOn(day6, loc) || !w.IsRestDay(day6, loc) || w.ShouldOfferRestToday(loc) {
		t.Fatalf("TakeRestOn failed")
	}
	// Cancelling rest today dismisses prompt for today
	if !w.CancelRestOn(day6, loc) || w.ShouldOfferRestToday(loc) {
		t.Fatalf("CancelRestOn should dismiss prompt for today")
	}
}

func TestBackfillCarryChainAndDeletePastRecord(t *testing.T) {
	loc := time.UTC
	d1 := testDay(2026, 12, 1)
	d2 := testDay(2026, 12, 2)
	d3 := testDay(2026, 12, 3)

	w := NewDefaultWorkspace(d1, loc)
	task, _ := w.AddTask(TaskDraft{Title: "LeetCode", Unit: TaskUnitCount, Target: 3, GoalTarget: ptrInt(5), Daily: true, CompletionRequired: true}, d1, loc)
	w.AdvanceDay(d3, true, loc)
	if w.Tasks[0].CarryOver != 6 {
		t.Fatalf("expected carryOver=6, got %d", w.Tasks[0].CarryOver)
	}

	// Backfill day1 with completed=5 (excellent!) -> day2 carry drops 3->0, day3 carry drops 6->3!
	if !w.SaveSupplementRecord(d1, []BackfillRowInput{{TaskID: task.ID, Completed: ptrInt(5)}}, []BackfillNoteInput{{TaskID: task.ID, Content: "补记完成"}}, false, d3, loc) {
		t.Fatal("SaveSupplementRecord failed")
	}
	if w.History["2026-12-01"] != DayStatusExcellent || w.Tasks[0].CarryOver != 3 {
		t.Fatalf("expected day1 excellent & today carry=3, got st=%s carry=%d", w.History["2026-12-01"], w.Tasks[0].CarryOver)
	}

	// Delete day2's record -> day2 no longer contributes fresh quota (3), so today's carry drops to 0!
	if !w.DeleteLearningRecord(task.ID, d2, d3, loc) {
		t.Fatal("DeleteLearningRecord failed")
	}
	if w.Tasks[0].CarryOver != 0 {
		t.Fatalf("expected carry=0 after deleting day2 row, got %d", w.Tasks[0].CarryOver)
	}

	// Check week summary (2026-12-01 is Tuesday -> Monday-first week covers Nov 30 .. Dec 6)
	sum := w.LearningSummary(PeriodWeek, d3, loc)
	if sum.Excellent != 1 || sum.NoteCount != 1 || len(sum.LearningAmounts) != 1 || sum.LearningAmounts[0].Completed != 5 {
		t.Fatalf("unexpected week summary: %+v", sum)
	}
}

func TestAddLeaveMarksPastDayWithoutDayRecords(t *testing.T) {
	loc := time.UTC
	d1 := testDay(2026, 12, 1)
	d3 := testDay(2026, 12, 3)

	w := NewDefaultWorkspace(d3, loc)
	if !w.AddLeave(d1, 1, "历史请假", false, loc) {
		t.Fatal("AddLeave failed")
	}
	if w.History["2026-12-01"] != DayStatusLeave {
		t.Fatalf("expected History[2026-12-01]=leave for past day without DayRecords, got %q", w.History["2026-12-01"])
	}
	if st := w.StatusOn(d1, loc); st != DayStatusLeave {
		t.Fatalf("expected StatusOn(d1)=leave, got %q", st)
	}
}

func TestHistoryStatsMergesRenamedOptionByID(t *testing.T) {
	loc := time.UTC
	d1 := testDay(2026, 12, 1)
	d2 := testDay(2026, 12, 2)

	w := NewDefaultWorkspace(d1, loc)
	optA := TaskOption{ID: "OPT-A-1", Title: "刷题"}
	optB := TaskOption{ID: "OPT-B-2", Title: "复习"}
	task, err := w.AddTask(TaskDraft{
		Title:              "算法",
		Unit:               TaskUnitCount,
		Target:             3,
		Daily:              true,
		CompletionRequired: true,
		Options:            []TaskOption{optA, optB},
	}, d1, loc)
	if err != nil {
		t.Fatalf("AddTask failed: %v", err)
	}
	if !w.SetOptionProgress(task.ID, map[string]int{optA.ID: 2}, loc) {
		t.Fatal("SetOptionProgress on d1 failed")
	}
	w.AdvanceDay(d2, true, loc)
	// Rename optA on day 2
	if err := w.UpdateTask(task.ID, TaskDraft{
		Title:              "算法",
		Unit:               TaskUnitCount,
		Target:             3,
		Daily:              true,
		CompletionRequired: true,
		Options:            []TaskOption{{ID: optA.ID, Title: "手撕刷题"}, optB},
	}, nil, d2, loc); err != nil {
		t.Fatalf("UpdateTask rename failed: %v", err)
	}
	if !w.SetOptionProgress(task.ID, map[string]int{optA.ID: 3}, loc) {
		t.Fatal("SetOptionProgress on d2 failed")
	}

	sum := w.LearningSummary(PeriodMonth, d2, loc)
	if len(sum.LearningAmounts) != 1 {
		t.Fatalf("expected 1 task learning amount, got %d", len(sum.LearningAmounts))
	}
	opts := sum.LearningAmounts[0].OptionProgress
	if len(opts) != 1 || opts[0].Completed != 5 || opts[0].Title != "手撕刷题" {
		t.Fatalf("expected renamed option merged by ID into single 5/'手撕刷题' entry, got %+v", opts)
	}
}
