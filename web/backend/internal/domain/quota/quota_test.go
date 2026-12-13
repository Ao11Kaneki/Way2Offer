package quota

import (
	"encoding/json"
	"testing"
	"time"
)

func testDay(y int, m time.Month, d int) time.Time {
	return time.Date(y, m, d, 9, 0, 0, 0, time.UTC)
}

func TestAppleTimeAndMacOSJSONCompat(t *testing.T) {
	// Swift encodes 2026-12-14T00:00:00Z as seconds since 2001-01-01T00:00:00Z
	ref := time.Date(2026, 12, 14, 0, 0, 0, 0, time.UTC)
	expectedSecs := ref.Sub(AppleReferenceEpoch).Seconds()
	raw, err := json.Marshal(NewAppleTime(ref))
	if err != nil {
		t.Fatal(err)
	}
	var gotSecs float64
	if err := json.Unmarshal(raw, &gotSecs); err != nil {
		t.Fatalf("expected numeric Apple reference seconds, got %s", string(raw))
	}
	if gotSecs != expectedSecs {
		t.Fatalf("expected %v, got %v", expectedSecs, gotSecs)
	}

	// Must also decode RFC3339 strings seamlessly
	var parsed AppleTime
	if err := json.Unmarshal([]byte(`"2026-12-14T00:00:00Z"`), &parsed); err != nil {
		t.Fatal(err)
	}
	if !parsed.Time.Equal(ref) {
		t.Fatalf("expected %v, got %v", ref, parsed.Time)
	}

	// Verify exact macOS CodingKeys ("recommendedTarget" and "extra")
	task := LearningTask{ID: "T1", Title: "Algo", Unit: TaskUnitCount, Target: 3, GoalTarget: ptrInt(5), Daily: true}
	tb, _ := json.Marshal(task)
	var m map[string]any
	_ = json.Unmarshal(tb, &m)
	if m["recommendedTarget"] != float64(5) {
		t.Fatalf("expected recommendedTarget=5 in JSON, got %v", m)
	}
	if string(DayStatusExcellent) != "extra" {
		t.Fatalf("expected DayStatusExcellent='extra', got %q", DayStatusExcellent)
	}
}

func TestExcellenceThresholdAcrossTaskCounts(t *testing.T) {
	// Swift rule: excellenceThreshold = max(1, requiredCount / 2)
	// e.g. 1->1, 2->1, 3->1, 4->2, 5->2, 6->3
	cases := []struct {
		total    int
		goalsMet int
		want     DayStatus
	}{
		{1, 0, DayStatusComplete},
		{1, 1, DayStatusExcellent},
		{2, 1, DayStatusExcellent},
		{3, 1, DayStatusExcellent},
		{4, 1, DayStatusComplete},
		{4, 2, DayStatusExcellent},
		{5, 1, DayStatusComplete},
		{5, 2, DayStatusExcellent},
		{6, 2, DayStatusComplete},
		{6, 3, DayStatusExcellent},
	}
	for _, tc := range cases {
		var rows []DayTaskRecord
		for i := 0; i < tc.total; i++ {
			comp := 3
			if i < tc.goalsMet {
				comp = 5
			}
			rows = append(rows, DayTaskRecord{
				ID: NewUUID(), Title: "T", Unit: TaskUnitCount,
				Baseline: 3, Goal: ptrInt(5), Completed: comp,
			})
		}
		rec := DayLearningRecord{Date: NewAppleTime(testDay(2026, 12, 1)), Tasks: rows}
		if got := rec.Status(); got != tc.want {
			t.Fatalf("total=%d goalsMet=%d: want %s, got %s", tc.total, tc.goalsMet, tc.want, got)
		}
	}
}

func TestSettlementCarryoverOptionalAndAdvancePrepayment(t *testing.T) {
	loc := time.UTC
	day1 := testDay(2026, 12, 1)
	day2 := testDay(2026, 12, 2)
	day3 := testDay(2026, 12, 3)

	w := NewDefaultWorkspace(day1, loc)
	reqTask, err := w.AddTask(TaskDraft{
		Title: "LeetCode", Unit: TaskUnitCount, Target: 3, GoalTarget: ptrInt(5), Daily: true, CompletionRequired: true,
	}, day1, loc)
	if err != nil {
		t.Fatal(err)
	}
	optTask, err := w.AddTask(TaskDraft{
		Title: "Reading", Unit: TaskUnitMinutes, Target: 30, Daily: true, CompletionRequired: false,
	}, day1, loc)
	if err != nil {
		t.Fatal(err)
	}

	// Day 1: complete 5 on required (surplus 2), 0 on optional
	w.SetProgress(reqTask.ID, 5, nil, loc)
	if lim := w.AdvanceLimit(w.Tasks[0], day1, loc); lim != 2 {
		t.Fatalf("expected advance limit 2, got %d", lim)
	}
	if !w.AdvanceToNextDay(reqTask.ID, 2, day1, loc) {
		t.Fatal("AdvanceToNextDay(2) failed")
	}
	// Reducing completed from 5 to 4 must shrink pending advance from 2 to 1
	w.SetProgress(reqTask.ID, 4, nil, loc)
	if derefInt(w.Tasks[0].AdvanceCredit) != 1 || derefInt(w.Tasks[0].AdvanceSent) != 1 {
		t.Fatalf("expected reconciled advance 1, got credit=%v sent=%v", w.Tasks[0].AdvanceCredit, w.Tasks[0].AdvanceSent)
	}

	// Advance to Day 2: reqTask receives activeAdvance=1 (effective totalTarget=2, totalGoal=4)
	// Optional task must NOT accrue carryover debt!
	w.AdvanceDay(day2, true, loc)
	if w.History["2026-12-01"] != DayStatusComplete {
		t.Fatalf("day1 expected complete (4 < goal 5), got %s", w.History["2026-12-01"])
	}
	if derefInt(w.Tasks[0].ActiveAdvance) != 1 || w.Tasks[0].TotalTarget() != 2 || derefInt(w.Tasks[0].TotalGoalTarget()) != 4 {
		t.Fatalf("day2 prepayment mismatch: adv=%v target=%d goal=%v", w.Tasks[0].ActiveAdvance, w.Tasks[0].TotalTarget(), w.Tasks[0].TotalGoalTarget())
	}
	if w.Tasks[1].CarryOver != 0 || optTask.ID != w.Tasks[1].ID {
		t.Fatalf("optional task must not carry debt, got carry=%d", w.Tasks[1].CarryOver)
	}

	// Day 2: do nothing on reqTask -> settles missed, carries over 2 (not 3, because prepaid 1 covered part)
	w.AdvanceDay(day3, true, loc)
	if w.History["2026-12-02"] != DayStatusMissed {
		t.Fatalf("day2 expected missed, got %s", w.History["2026-12-02"])
	}
	if w.Tasks[0].CarryOver != 2 || w.Tasks[0].TotalTarget() != 5 {
		t.Fatalf("day3 expected carryOver=2 totalTarget=5, got carry=%d total=%d", w.Tasks[0].CarryOver, w.Tasks[0].TotalTarget())
	}
}

func TestStopAndSameDayVsCrossDayResume(t *testing.T) {
	loc := time.UTC
	day1 := testDay(2026, 12, 1)
	day3 := testDay(2026, 12, 3)

	w := NewDefaultWorkspace(day1, loc)
	task, _ := w.AddTask(TaskDraft{Title: "Bagus", Unit: TaskUnitCount, Target: 4, Daily: true, CompletionRequired: true}, day1, loc)
	w.SetProgress(task.ID, 2, nil, loc)

	// Stop and resume on SAME day -> preserves progress=2, carryOver=0
	if !w.StopLearning(task.ID, TaskLearningStatePaused, day1, loc) {
		t.Fatal("StopLearning failed")
	}
	if !w.ResumeLearning(task.ID, day1, loc) {
		t.Fatal("same-day ResumeLearning failed")
	}
	if w.Tasks[0].Completed != 2 || w.Tasks[0].CarryOver != 0 {
		t.Fatalf("same-day resume should keep progress=2 carry=0, got comp=%d carry=%d", w.Tasks[0].Completed, w.Tasks[0].CarryOver)
	}

	// Pause on day1, resume on day3 -> carries remainder (4-2=2), adds fresh daily target (4), no skipped-day inflation
	w.StopLearning(task.ID, TaskLearningStatePaused, day1, loc)
	w.ResumeLearning(task.ID, day3, loc)
	if w.Tasks[0].Completed != 0 || w.Tasks[0].CarryOver != 2 || w.Tasks[0].TotalTarget() != 6 {
		t.Fatalf("cross-day resume expected comp=0 carry=2 total=6, got comp=%d carry=%d total=%d",
			w.Tasks[0].Completed, w.Tasks[0].CarryOver, w.Tasks[0].TotalTarget())
	}
}

func TestGoalPhasesAndMultiGoalSwitching(t *testing.T) {
	loc := time.UTC
	day1 := testDay(2026, 12, 1)
	day2 := testDay(2026, 12, 2)

	w := NewDefaultWorkspace(day1, loc)
	g1ID := *w.SelectedGoalID
	p1 := w.AddPhase("基础刷题", nil, true, day1, loc)
	p2 := w.AddPhase("秋招冲刺", nil, false, day1, loc)
	if p1 == nil || p2 == nil {
		t.Fatal("AddPhase failed")
	}
	_, _ = w.AddTask(TaskDraft{
		Title: "冲刺项目", Unit: TaskUnitCount, Target: 2, Daily: true, CompletionRequired: true, PhaseIDs: []string{*p2},
	}, day1, loc)

	// Off-phase task must NOT create carryover debt on settlement!
	w.AdvanceDay(day2, true, loc)
	if w.Tasks[0].CarryOver != 0 {
		t.Fatalf("off-phase task must not carry over debt, got %d", w.Tasks[0].CarryOver)
	}
	// Create second goal and switch back to first
	g2ID := w.AddGoal("考研", day2, loc)
	if g2ID == nil || len(w.Tasks) != 0 {
		t.Fatal("new goal should start with clean empty workspace")
	}
	if !w.SelectGoal(g1ID, day2, loc) || len(w.Tasks) != 1 {
		t.Fatal("switching back to goal 1 should restore its tasks")
	}
	if !w.CompleteGoal(g1ID, day2, loc) {
		t.Fatal("CompleteGoal failed")
	}
	if w.SelectedGoalID == nil || *w.SelectedGoalID != *g2ID {
		t.Fatalf("completing active goal should auto-select remaining active goal")
	}
}

func TestOptionsAllocationsUnitConversionAndMerge(t *testing.T) {
	loc := time.UTC
	day1 := testDay(2026, 12, 1)
	day2 := testDay(2026, 12, 2)

	w := NewDefaultWorkspace(day1, loc)
	optA := TaskOption{ID: NewUUID(), Title: "完整面试", Action: TaskOptionActionInterview}
	optB := TaskOption{ID: NewUUID(), Title: "直接背诵", Action: TaskOptionActionMemorize}
	t1, _ := w.AddTask(TaskDraft{
		Title: "面试准备", Unit: TaskUnitCount, Target: 2, Daily: true, CompletionRequired: true,
		Options: []TaskOption{optA, optB},
	}, day1, loc)
	t2, _ := w.AddTask(TaskDraft{
		Title: "八股补充", Unit: TaskUnitCount, Target: 1, Daily: true, CompletionRequired: true,
	}, day1, loc)

	w.SetProgress(t1.ID, 2, &optA.ID, loc)
	w.SetProgress(t1.ID, 3, &optB.ID, loc)
	w.SetProgress(t2.ID, 2, nil, loc)
	w.AdvanceDay(day2, true, loc)

	// Merge combineBoth on day2
	mergedID, err := w.MergeTasks(TaskMergePlan{
		PrimaryID: t1.ID, SecondaryID: t2.ID, HistorySource: MergeCombineBoth,
		Draft: TaskDraft{
			Title: "面试总复习", Unit: TaskUnitCount, Target: 3, Daily: true, CompletionRequired: true,
			Options: []TaskOption{optA, optB},
		},
	}, day2, loc)
	if err != nil || mergedID != t1.ID || len(w.Tasks) != 1 {
		t.Fatalf("MergeTasks failed: id=%s err=%v len=%d", mergedID, err, len(w.Tasks))
	}
	// Combined day1 history should show 3 + 2 = 5 total, with 3 recorded on options and 2 unattributed pool
	acc := w.AccumulatedWorkFor(mergedID, loc)
	if len(acc.TotalsByUnit) != 1 || acc.TotalsByUnit[0].Total != 5 {
		t.Fatalf("expected merged total 5, got %+v", acc.TotalsByUnit)
	}
	if len(acc.OptionBreakdowns) != 1 || acc.OptionBreakdowns[0].UnattributedPool != 2 {
		t.Fatalf("expected unattributedPool=2, got %+v", acc.OptionBreakdowns)
	}
	// Allocate the 2 unattributed units to optB
	if !w.SetOptionAllocations(mergedID, TaskUnitCount, nil, map[string]int{optB.ID: 2}, loc) {
		t.Fatal("SetOptionAllocations failed")
	}
	// Convert count -> minutes (5 count => 150 minutes); allocations should scale proportionally!
	err = w.UpdateTask(mergedID, TaskDraft{
		Title: "面试总复习", Unit: TaskUnitMinutes, Target: 60, Daily: true, CompletionRequired: true,
		Options: []TaskOption{optA, optB},
	}, []TaskWorkConversionInput{{Source: acc.TotalsByUnit[0], ConvertedTotal: 150}}, day2, loc)
	if err != nil {
		t.Fatalf("UpdateTask with unit conversion failed: %v", err)
	}
	acc2 := w.AccumulatedWorkFor(mergedID, loc)
	if len(acc2.TotalsByUnit) != 1 || acc2.TotalsByUnit[0].Unit != TaskUnitMinutes || acc2.TotalsByUnit[0].Total != 150 {
		t.Fatalf("expected converted total 150 minutes, got %+v", acc2.TotalsByUnit)
	}
}
