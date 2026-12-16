package syncengine_test

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/syncengine"
)

func TestM1WALCrashRecoveryEveryPhaseAndTimeoutRetry(t *testing.T) {
	ctx := context.Background()
	remote := syncengine.NewMemoryRemote()
	a := newPeer(t, remote, "devA", "zh", testGoal1, 3)
	b := newPeer(t, remote, "devB", "zh", testGoal1, 3)

	// 1. Crash after prepared (before rename): Recover rolls back cleanly without seq gap.
	a.eng.FailAfterPhase = "prepared"
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "op-prep"); !errors.Is(err, syncengine.ErrSimulatedCrash) {
		t.Fatalf("expected simulated crash at prepared, got %v", err)
	}
	a.restart()
	if err := a.eng.Recover(); err != nil {
		t.Fatalf("Recover(prepared): %v", err)
	}
	if got := a.task1Completed(); got != 3 {
		t.Fatalf("prepared rollback should keep completed=3, got %d", got)
	}

	// 2. Crash right after atomic rename (before filesWritten): Recover promotes & commits once.
	a.eng.FailAfterPhase = "afterRename"
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "op-rename"); !errors.Is(err, syncengine.ErrSimulatedCrash) {
		t.Fatalf("expected simulated crash at afterRename, got %v", err)
	}
	a.restart()
	if err := a.eng.Recover(); err != nil {
		t.Fatalf("Recover(afterRename): %v", err)
	}
	if got := a.task1Completed(); got != 5 {
		t.Fatalf("afterRename recovery should keep completed=5, got %d", got)
	}

	// 3. Crash after filesWritten (before SQLite commit): Recover commits metadata without double-counting.
	a.eng.FailAfterPhase = "filesWritten"
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "op-fw"); !errors.Is(err, syncengine.ErrSimulatedCrash) {
		t.Fatalf("expected simulated crash at filesWritten, got %v", err)
	}
	a.restart()
	if err := a.eng.Recover(); err != nil {
		t.Fatalf("Recover(filesWritten): %v", err)
	}
	if got := a.task1Completed(); got != 6 {
		t.Fatalf("filesWritten recovery should keep completed=6, got %d", got)
	}

	// 4. Crash after committed (before staging cleanup) + timeout AFTER remote head write.
	a.eng.FailAfterPhase = "committed"
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "op-comm"); !errors.Is(err, syncengine.ErrSimulatedCrash) {
		t.Fatalf("expected simulated crash at committed, got %v", err)
	}
	a.restart()
	if err := a.eng.Recover(); err != nil {
		t.Fatalf("Recover(committed): %v", err)
	}
	networkDownAfterHeadWrite := false
	remote.FaultHook = func(op, p string) (error, bool) {
		if networkDownAfterHeadWrite {
			return syncengine.ErrTemporary, false
		}
		if op == "put_conditional" && strings.Contains(p, "heads/devA") {
			networkDownAfterHeadWrite = true
			return syncengine.ErrTemporary, true // head written on server, then connection drops!
		}
		return nil, false
	}
	if _, err := a.eng.Push(ctx); err == nil {
		t.Fatalf("expected first Push to fail when connection drops right after head write")
	}
	remote.FaultHook = nil
	if _, err := a.eng.Push(ctx); err != nil {
		t.Fatalf("retry Push after write-before-disconnect should confirm remote head & succeed: %v", err)
	}
	syncAll(t, a, b)
	if a.task1Completed() != 7 || b.task1Completed() != 7 {
		t.Fatalf("post-crash-and-retry convergence failed: A=%d B=%d want 7", a.task1Completed(), b.task1Completed())
	}

	// 5. External modification during prepared crash pauses recovery and preserves external copy.
	a.eng.FailAfterPhase = "prepared"
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "op-ext")
	_ = os.WriteFile(filepath.Join(a.dataDir, "workspace.json"), []byte(`{"external":"tampered"}`), 0o644)
	a.restart()
	if err := a.eng.Recover(); !errors.Is(err, syncengine.ErrExternalConflictRecovery) {
		t.Fatalf("expected ErrExternalConflictRecovery, got %v", err)
	}
}

func TestM1ProtocolSafetyCorruptionForkRollbackAndUpgrade(t *testing.T) {
	ctx := context.Background()
	remote := syncengine.NewMemoryRemote()
	a := newPeer(t, remote, "devA", "zh", testGoal1, 3)
	b := newPeer(t, remote, "devB", "zh", testGoal1, 3)

	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "op-a-1")
	_, _ = a.eng.Push(ctx)

	// Find A's pack path and hide it (head arrived before pack).
	entries, _ := remote.List(ctx, "v1/1/changes/devA/")
	packPath := entries[0].Path
	remote.SetHidden(packPath, true)
	if pulled, _, err := b.eng.Pull(ctx); err != nil || pulled != 0 {
		t.Fatalf("delayed pack should wait without error: pulled=%d err=%v", pulled, err)
	}

	// Corrupt/truncate pack bytes -> ErrCorruptedPack without advancing cursor.
	origPack, _, _ := remote.Get(ctx, "v1/1/heads/devA")
	_ = origPack
	remote.SetHidden(packPath, false)
	goodPack, _, _ := remote.Get(ctx, packPath)
	remote.CorruptBytes(packPath, goodPack[:len(goodPack)/2])
	if _, _, err := b.eng.Pull(ctx); !errors.Is(err, syncengine.ErrCorruptedPack) {
		t.Fatalf("expected ErrCorruptedPack on truncated pack, got %v", err)
	}

	// Restore pack -> B pulls cleanly.
	remote.CorruptBytes(packPath, goodPack)
	if pulled, _, err := b.eng.Pull(ctx); err != nil || pulled != 1 {
		t.Fatalf("expected clean pull after restore, pulled=%d err=%v", pulled, err)
	}

	// Remote head rollback -> ErrPeerForkDetected!
	headBytes, _, _ := remote.Get(ctx, "v1/1/heads/devA")
	var h syncengine.Head
	_ = json.Unmarshal(headBytes, &h)
	h.Seq = 0
	badHead, _ := json.Marshal(h)
	remote.CorruptBytes("v1/1/heads/devA", badHead)
	if _, _, err := b.eng.Pull(ctx); !errors.Is(err, syncengine.ErrPeerForkDetected) {
		t.Fatalf("expected ErrPeerForkDetected on rollback, got %v", err)
	}

	// Higher protocol major version -> ErrUpgradeRequired!
	h.Seq = 2
	h.Protocol = 2
	futureHead, _ := json.Marshal(h)
	remote.CorruptBytes("v1/1/heads/devA", futureHead)
	if _, _, err := b.eng.Pull(ctx); !errors.Is(err, syncengine.ErrUpgradeRequired) {
		t.Fatalf("expected ErrUpgradeRequired on protocol v2, got %v", err)
	}

	// Reusing opID with different digest -> ErrOpDigestMismatch!
	if _, err := a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 99, "", "op-a-1"); !errors.Is(err, syncengine.ErrOpDigestMismatch) {
		t.Fatalf("expected ErrOpDigestMismatch on tampered opID reuse, got %v", err)
	}

	// Cloned device overwrites devA's head -> A's next Push detects ErrDeviceForkDetected!
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "op-a-2")
	if _, err := a.eng.Push(ctx); !errors.Is(err, syncengine.ErrDeviceForkDetected) {
		t.Fatalf("expected ErrDeviceForkDetected on diverged own head, got %v", err)
	}
}
