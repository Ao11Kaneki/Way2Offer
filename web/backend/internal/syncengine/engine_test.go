package syncengine_test

import (
	"context"
	"testing"

	"way2offer-web/internal/syncengine"
)

func TestM1ConcurrentAddReplayAndDeviceSettingsPreserved(t *testing.T) {
	remote := syncengine.NewMemoryRemote()
	// Peer A uses zh + Goal1; Peer B uses en + Goal2 (different local settings, same base completed=3)
	a := newPeer(t, remote, "devA", "zh", testGoal1, 3)
	b := newPeer(t, remote, "devB", "en", testGoal2, 3)

	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "op-a-1"); err != nil {
		t.Fatalf("A add: %v", err)
	}
	if _, err := b.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "op-b-1"); err != nil {
		t.Fatalf("B add: %v", err)
	}

	syncAll(t, a, b)

	// Replay sync 3 more times (including after restarting both peers) -> idempotent, still 6.
	for i := 0; i < 3; i++ {
		a.restart()
		b.restart()
		syncAll(t, a, b)
	}
	if got := a.task1Completed(); got != 6 {
		t.Fatalf("peer A completed = %d, want 6", got)
	}
	if got := b.task1Completed(); got != 6 {
		t.Fatalf("peer B completed = %d, want 6", got)
	}
	shaA, _, err := a.eng.CanonicalWorkspaceDigest()
	if err != nil {
		t.Fatalf("digest A: %v", err)
	}
	shaB, _, err := b.eng.CanonicalWorkspaceDigest()
	if err != nil {
		t.Fatalf("digest B: %v", err)
	}
	if shaA != shaB {
		t.Fatalf("canonical workspace diverged: A=%s B=%s", shaA, shaB)
	}

	// Verify local settings preserved independently on each peer.
	wsA, _ := a.eng.LoadWorkspace()
	wsB, _ := b.eng.LoadWorkspace()
	if wsA.Language != "zh" || *wsA.SelectedGoalID != testGoal1 {
		t.Fatalf("peer A local settings clobbered: lang=%s goal=%v", wsA.Language, wsA.SelectedGoalID)
	}
	if wsB.Language != "en" || *wsB.SelectedGoalID != testGoal2 {
		t.Fatalf("peer B local settings clobbered: lang=%s goal=%v", wsB.Language, wsB.SelectedGoalID)
	}

	// Empty check: unchanged remote triggers ZERO GET calls.
	getsBefore := remote.GetCalls.Load()
	if _, err := a.eng.SyncOnce(context.Background()); err != nil {
		t.Fatalf("no-op sync: %v", err)
	}
	if remote.GetCalls.Load() != getsBefore {
		t.Fatalf("expected 0 remote GETs on unchanged sync, got %d", remote.GetCalls.Load()-getsBefore)
	}
}

func TestM1CausalDependencyBarrierAndOutOfOrderDelivery(t *testing.T) {
	ctx := context.Background()
	remote := syncengine.NewMemoryRemote()
	a := newPeer(t, remote, "devA", "zh", testGoal1, 3)
	b := newPeer(t, remote, "devB", "zh", testGoal1, 3)
	c := newPeer(t, remote, "devC", "zh", testGoal1, 3)

	// B:1 (+1), C:1 (+2). B pulls C:1 and produces B:2 (+3, dependsOn {devB:1, devC:1}).
	_, _ = b.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "op-b-1")
	_, _ = c.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "op-c-1")
	_, _ = c.eng.Push(ctx)
	_, _, _ = b.eng.Pull(ctx)
	_, _ = b.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 3, "", "op-b-2")
	_, _ = b.eng.Push(ctx)

	// Hide C's head so A sees B:1..2 before C:1 arrives!
	remote.SetHidden("v1/1/heads/devC", true)
	res, err := a.eng.SyncOnce(ctx)
	if err != nil {
		t.Fatalf("A pull while C hidden: %v", err)
	}
	if res.PulledTxs != 1 || res.PendingBlocked != 1 {
		t.Fatalf("expected A to apply B:1 and block B:2, got pulled=%d blocked=%d", res.PulledTxs, res.PendingBlocked)
	}
	if got := a.task1Completed(); got != 4 {
		t.Fatalf("A completed with only B:1 = %d, want 4", got)
	}

	// Restart A mid-gap, reveal C's head -> A applies C:1 and immediately unblocks B:2!
	a.restart()
	remote.SetHidden("v1/1/heads/devC", false)
	syncAll(t, a, b, c)
	for _, p := range []*peerHarness{a, b, c} {
		if got := p.task1Completed(); got != 9 {
			t.Fatalf("peer %s completed = %d, want 9", p.devID, got)
		}
	}
}

func TestM1SetConflictUndoIdempotencyBooleanCompleteAndRecordMerge(t *testing.T) {
	remote := syncengine.NewMemoryRemote()
	a := newPeer(t, remote, "devA", "zh", testGoal1, 3)
	b := newPeer(t, remote, "devB", "zh", testGoal1, 3)

	// Concurrent set(10) on B vs add(+2) on A -> conflict recorded, both converge identically.
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "op-a-add")
	_, _ = b.eng.SetTaskProgress(testGoal1, testTask1, testDay, testTZ, 10, "", "op-b-set")
	syncAll(t, a, b)

	ca, _ := a.eng.Conflicts(true)
	cb, _ := b.eng.Conflicts(true)
	if len(ca) != 1 || len(cb) != 1 || ca[0].Variants != cb[0].Variants {
		t.Fatalf("expected identical progress conflict on A & B, got A=%+v B=%+v", ca, cb)
	}
	if a.task1Completed() != b.task1Completed() {
		t.Fatalf("expected deterministic convergence under conflict: A=%d B=%d", a.task1Completed(), b.task1Completed())
	}

	// Resolve conflict causally to 12 -> both converge to 12 with 0 unresolved conflicts.
	_, _ = a.eng.ResolveProgressConflict(testGoal1, testTask1, testDay, testTZ, 12, "op-a-resolve")
	syncAll(t, a, b)
	if a.task1Completed() != 12 || b.task1Completed() != 12 {
		t.Fatalf("expected resolved completed=12, got A=%d B=%d", a.task1Completed(), b.task1Completed())
	}
	if ca, _ = a.eng.Conflicts(true); len(ca) != 0 {
		t.Fatalf("expected 0 unresolved conflicts after resolve, got %+v", ca)
	}

	// Undo idempotency: add +4 then undo twice -> net 0!
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 4, "", "op-a-plus4")
	syncAll(t, a, b)
	_, _ = a.eng.UndoTaskProgress(testGoal1, testTask1, testDay, testTZ, "op-a-plus4", "op-a-undo-1")
	_, _ = b.eng.UndoTaskProgress(testGoal1, testTask1, testDay, testTZ, "op-a-plus4", "op-b-undo-2")
	syncAll(t, a, b)
	if a.task1Completed() != 12 || b.task1Completed() != 12 {
		t.Fatalf("undo applied more than once: A=%d B=%d want 12", a.task1Completed(), b.task1Completed())
	}

	// Boolean complete concurrent on both peers -> idempotent, zero double count, zero conflict.
	_, _ = a.eng.SetTaskComplete(testGoal1, testTask1, testDay, testTZ, true, "op-a-done")
	_, _ = b.eng.SetTaskComplete(testGoal1, testTask1, testDay, testTZ, true, "op-b-done")
	syncAll(t, a, b)
	if a.task1Completed() != 10 || b.task1Completed() != 10 {
		t.Fatalf("boolean complete mismatch: A=%d B=%d want 10", a.task1Completed(), b.task1Completed())
	}
	if ca, _ = a.eng.Conflicts(true); len(ca) != 0 {
		t.Fatalf("unexpected conflict on identical concurrent boolean complete: %+v", ca)
	}

	// Disjoint field 3-way merge: A edits title, B edits target -> auto-merged!
	_, _ = a.eng.PatchTaskRecord(testGoal1, testTask1, map[string]any{"title": "高频八股"}, "op-a-title")
	_, _ = b.eng.PatchTaskRecord(testGoal1, testTask1, map[string]any{"target": 20}, "op-b-target")
	syncAll(t, a, b)
	wsA, _ := a.eng.LoadWorkspace()
	if wsA.Tasks[0].Title != "高频八股" || wsA.Tasks[0].Target != 20 {
		t.Fatalf("disjoint 3-way merge failed: %+v", wsA.Tasks[0])
	}

	// Delete vs edit concurrent -> tombstone prevents resurrection & records delete conflict!
	_, _ = a.eng.DeleteTaskRecord(testGoal1, testTask1, "op-a-del")
	_, _ = b.eng.PatchTaskRecord(testGoal1, testTask1, map[string]any{"title": "编辑副本"}, "op-b-edit-vs-del")
	syncAll(t, a, b)
	wsA, _ = a.eng.LoadWorkspace()
	wsB, _ := b.eng.LoadWorkspace()
	if len(wsA.Tasks) != 0 || len(wsB.Tasks) != 0 {
		t.Fatalf("deleted task resurrected: A=%d B=%d", len(wsA.Tasks), len(wsB.Tasks))
	}
	if ca, _ = a.eng.Conflicts(true); len(ca) != 1 || ca[0].ConflictID != "delete:"+testGoal1+"|"+testTask1 {
		t.Fatalf("expected delete-vs-edit conflict, got %+v", ca)
	}
}
