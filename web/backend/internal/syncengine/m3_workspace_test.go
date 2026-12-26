package syncengine_test

import (
	"encoding/json"
	"testing"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncengine"
)

func TestM3SettingsZeroOpsT02AndFullWorkspaceEntities(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)

	// T02: Changing only language / selectedGoalID / restPromptDismissedDay produces ZERO ops.
	wsA, _ := a.eng.LoadWorkspace()
	wsA.Language = "en"
	dismiss := "2026-12-14"
	wsA.RestPromptDismissedDay = &dismiss
	rawA, _ := json.Marshal(wsA)
	if _, committed, err := a.eng.CommitWorkspaceDiff(rawA, testTZ); err != nil || committed {
		t.Fatalf("expected 0 ops for local-only settings change: committed=%v err=%v", committed, err)
	}

	// Mutate full workspace business entities on A: Goal, Phase, Category, Leave, RestDay, TaskNote.
	loc, _ := time.LoadLocation(testTZ)
	day14, _ := quota.ParseDayKey("2026-12-14", loc)
	wsA, _ = a.eng.LoadWorkspace()
	wsA.AddCategory("系统设计")
	wsA.AddPhase("冲刺阶段", nil, true, day14, loc)
	day16, _ := quota.ParseDayKey("2026-12-16", loc)
	wsA.AddLeave(day16, 1, "面试请假", true, loc)
	day18, _ := quota.ParseDayKey("2026-12-18", loc)
	wsA.AddRest(day18, 1, loc)
	wsA.SetNote(testTask1, "八股背诵", "重点复习分布式锁", day14, day14, loc)
	newGoal := wsA.AddGoal("秋招二轮", day14, loc)
	if newGoal == nil {
		t.Fatalf("AddGoal failed")
	}
	rawA, _ = json.Marshal(wsA)
	if _, committed, err := a.eng.CommitWorkspaceDiff(rawA, testTZ); err != nil || !committed {
		t.Fatalf("CommitWorkspaceDiff failed: committed=%v err=%v", committed, err)
	}

	syncAll(t, a, b)
	wsB, _ := b.eng.LoadWorkspace()
	if wsB.Language != "en" || wsB.SelectedGoalID == nil || *wsB.SelectedGoalID != testGoal1 {
		t.Fatalf("device B local settings clobbered: lang=%s sel=%v", wsB.Language, wsB.SelectedGoalID)
	}
	if len(wsB.Goals) != 3 || len(wsB.Categories) != 1 || len(wsB.GoalPhases) != 1 ||
		len(wsB.Leaves) != 1 || len(wsB.RestDays) != 1 || len(wsB.TaskNotes) != 1 {
		t.Fatalf("workspace entities did not sync to B: goals=%d cats=%d phases=%d leaves=%d rest=%d notes=%d",
			len(wsB.Goals), len(wsB.Categories), len(wsB.GoalPhases), len(wsB.Leaves), len(wsB.RestDays), len(wsB.TaskNotes))
	}
}

func TestM3CrossDaySettleAndLateWidgetProgressT05(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)

	loc, _ := time.LoadLocation(testTZ)
	day15, _ := quota.ParseDayKey("2026-12-15", loc)

	// Device B settles 2026-12-14 -> 2026-12-15 FIRST (with completed=3/10 -> carryOver=7).
	wsB, _ := b.eng.LoadWorkspace()
	wsB.AdvanceDay(day15, true, loc)
	rawB, _ := json.Marshal(wsB)
	if _, committed, err := b.eng.CommitWorkspaceDiff(rawB, testTZ); err != nil || !committed {
		t.Fatalf("B day rollover commit failed: committed=%v err=%v", committed, err)
	}

	// Device A receives late Widget +1 on 2026-12-14 (opID="widget-t05"), then rolls over to 2026-12-15.
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, "2026-12-14", testTZ, 1, "", "widget-t05"); err != nil {
		t.Fatalf("A widget progress failed: %v", err)
	}
	wsA, _ := a.eng.LoadWorkspace()
	wsA.AdvanceDay(day15, true, loc)
	rawA, _ := json.Marshal(wsA)
	if _, committed, err := a.eng.CommitWorkspaceDiff(rawA, testTZ); err != nil || !committed {
		t.Fatalf("A day rollover commit failed: committed=%v err=%v", committed, err)
	}

	syncAll(t, a, b)
	wsA, _ = a.eng.LoadWorkspace()
	wsB, _ = b.eng.LoadWorkspace()
	recA, okA := wsA.DayRecords["2026-12-14"]
	recB, okB := wsB.DayRecords["2026-12-14"]
	if !okA || !okB || recA.Tasks[0].Completed != 4 || recB.Tasks[0].Completed != 4 {
		t.Fatalf("past-day completed mismatch: A=%+v B=%+v", recA, recB)
	}
	if wsA.Tasks[0].CarryOver != 6 || wsB.Tasks[0].CarryOver != 6 || wsA.Tasks[0].Completed != 0 || wsB.Tasks[0].Completed != 0 {
		t.Fatalf("next-day carryOver mismatch after late widget sync: A=(%d,%d) B=(%d,%d) want (carry=6,comp=0)",
			wsA.Tasks[0].CarryOver, wsA.Tasks[0].Completed, wsB.Tasks[0].CarryOver, wsB.Tasks[0].Completed)
	}
}

func TestM3TaskProgressOptionAttributionAndZeroTargetComplete(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 0)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 0)

	const optA = "11111111-1111-4111-8111-111111111111"
	const optB = "22222222-2222-4222-8222-222222222222"

	// Add two options to testTask1 on A and sync to B.
	wsA, _ := a.eng.LoadWorkspace()
	wsA.Tasks[0].Options = []quota.TaskOption{
		{ID: optA, Title: "刷题"},
		{ID: optB, Title: "复盘"},
	}
	sel := optA
	wsA.Tasks[0].SelectedOptionID = &sel
	rawA, _ := json.Marshal(wsA)
	if _, committed, err := a.eng.CommitWorkspaceDiff(rawA, testTZ); err != nil || !committed {
		t.Fatalf("CommitWorkspaceDiff options failed: committed=%v err=%v", committed, err)
	}
	syncAll(t, a, b)

	// Device A adds +2 under optA, then marks complete -> option attribution must be preserved across sync.
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, "2026-12-14", testTZ, 2, optA, "op-add-opt"); err != nil {
		t.Fatalf("AddTaskProgress failed: %v", err)
	}
	if _, err := a.eng.SetTaskComplete(testGoal1, testTask1, "2026-12-14", testTZ, true, "op-complete-1"); err != nil {
		t.Fatalf("SetTaskComplete failed: %v", err)
	}
	syncAll(t, a, b)

	wsB, _ := b.eng.LoadWorkspace()
	if wsB.Tasks[0].Completed != 10 {
		t.Fatalf("expected B completed=10, got %d", wsB.Tasks[0].Completed)
	}
	if wsB.Tasks[0].OptionCompleted[optA] < 2 {
		t.Fatalf("expected B OptionCompleted[optA] preserved (>=2), got %+v", wsB.Tasks[0].OptionCompleted)
	}

	// Zero-target (fully prepaid via activeAdvance == target) complete must NOT overshoot to 1.
	wsA, _ = a.eng.LoadWorkspace()
	wsA.Tasks[0].Completed = 0
	wsA.Tasks[0].OptionCompleted = nil
	adv := wsA.Tasks[0].Target
	wsA.Tasks[0].ActiveAdvance = &adv
	rawA, _ = json.Marshal(wsA)
	if _, committed, err := a.eng.CommitWorkspaceDiff(rawA, testTZ); err != nil || !committed {
		t.Fatalf("CommitWorkspaceDiff prepaid failed: committed=%v err=%v", committed, err)
	}
	syncAll(t, a, b)

	if _, err := a.eng.SetTaskComplete(testGoal1, testTask1, "2026-12-14", testTZ, true, "op-complete-zero"); err != nil {
		t.Fatalf("SetTaskComplete zero-target failed: %v", err)
	}
	syncAll(t, a, b)
	wsB, _ = b.eng.LoadWorkspace()
	if wsB.Tasks[0].Completed != 0 {
		t.Fatalf("expected zero-target complete to stay 0 (not 1), got %d", wsB.Tasks[0].Completed)
	}
}
