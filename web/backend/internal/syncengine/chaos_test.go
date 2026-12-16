package syncengine_test

import (
	"context"
	"fmt"
	"math/rand"
	"testing"

	"way2offer-web/internal/syncengine"
)

// TestM1RandomizedChaosConvergenceRegressionGate is the Section 12 / 13.1 protocol regression gate:
// 3 isolated peers, 1 shared MemoryRemote, random concurrent ops (add, negative add, undo, set,
// boolean complete, field patch), random packet drop/faults, and WAL crash/restart recovery.
func TestM1RandomizedChaosConvergenceRegressionGate(t *testing.T) {
	for _, seed := range []int64{20261214, 1, 7, 42, 99} {
		t.Run(fmt.Sprintf("seed_%d", seed), func(t *testing.T) {
			runChaosSeed(t, seed)
		})
	}
}

func runChaosSeed(t *testing.T, seed int64) {
	ctx := context.Background()
	rng := rand.New(rand.NewSource(seed))
	remote := syncengine.NewMemoryRemote()

	peers := []*peerHarness{
		newPeer(t, remote, "devA", "zh", testGoal1, 5),
		newPeer(t, remote, "devB", "en", testGoal2, 5),
		newPeer(t, remote, "devC", "zh", testGoal1, 5),
	}

	var addOpIDs []string
	for step := 1; step <= 45; step++ {
		p := peers[rng.Intn(len(peers))]
		opID := fmt.Sprintf("chaos-%s-%d", p.devID, step)

		// Occasionally inject a WAL crash and immediately recover + restart.
		if step%11 == 0 {
			phases := []string{"prepared", "afterRename", "filesWritten"}
			p.eng.FailAfterPhase = phases[rng.Intn(len(phases))]
			_, _ = p.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", opID)
			p.restart()
			if err := p.eng.Recover(); err != nil {
				t.Fatalf("step %d Recover(%s): %v", step, p.devID, err)
			}
			continue
		}

		switch rng.Intn(6) {
		case 0, 1:
			delta := []int{1, 2, 3, -1}[rng.Intn(4)]
			if _, err := p.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, delta, "", opID); err != nil {
				t.Fatalf("step %d add: %v", step, err)
			}
			addOpIDs = append(addOpIDs, opID)
		case 2:
			if len(addOpIDs) > 0 {
				target := addOpIDs[rng.Intn(len(addOpIDs))]
				if _, err := p.eng.UndoTaskProgress(testGoal1, testTask1, testDay, testTZ, target, opID); err != nil {
					t.Fatalf("step %d undo: %v", step, err)
				}
			}
		case 3:
			val := rng.Intn(25)
			if _, err := p.eng.SetTaskProgress(testGoal1, testTask1, testDay, testTZ, val, "", opID); err != nil {
				t.Fatalf("step %d set: %v", step, err)
			}
		case 4:
			if _, err := p.eng.SetTaskComplete(testGoal1, testTask1, testDay, testTZ, rng.Intn(2) == 1, opID); err != nil {
				t.Fatalf("step %d complete: %v", step, err)
			}
		case 5:
			if rng.Intn(2) == 0 {
				if _, err := p.eng.PatchTaskRecord(testGoal1, testTask1, map[string]any{"title": fmt.Sprintf("任务-%d", rng.Intn(4))}, opID); err != nil {
					t.Fatalf("step %d patch title: %v", step, err)
				}
			} else {
				if _, err := p.eng.PatchTaskRecord(testGoal1, testTask1, map[string]any{"target": 8 + rng.Intn(6)}, opID); err != nil {
					t.Fatalf("step %d patch target: %v", step, err)
				}
			}
		}

		// Randomly sync a subset of peers with occasional transient network fault.
		if rng.Intn(3) != 0 {
			sp := peers[rng.Intn(len(peers))]
			if rng.Intn(5) == 0 {
				remote.FaultHook = func(op, _ string) (error, bool) {
					return syncengine.ErrTemporary, op == "put_conditional"
				}
				_, _ = sp.eng.SyncOnce(ctx)
				remote.FaultHook = nil
			} else {
				if _, err := sp.eng.SyncOnce(ctx); err != nil {
					t.Fatalf("step %d SyncOnce(%s): %v", step, sp.devID, err)
				}
			}
		}
	}

	// Quiesce: clear faults, restart all peers, recover, and sync to convergence.
	remote.FaultHook = nil
	for _, p := range peers {
		p.restart()
		if err := p.eng.Recover(); err != nil {
			t.Fatalf("final Recover(%s): %v", p.devID, err)
		}
	}
	syncAll(t, peers...)

	refSHA, refBytes, err := peers[0].eng.CanonicalWorkspaceDigest()
	if err != nil {
		t.Fatalf("ref digest: %v", err)
	}
	refConflicts, err := peers[0].eng.Conflicts(true)
	if err != nil {
		t.Fatalf("ref conflicts: %v", err)
	}
	refVec, err := peers[0].eng.KnownVector()
	if err != nil {
		t.Fatalf("ref vector: %v", err)
	}

	for _, p := range peers[1:] {
		sha, b, err := p.eng.CanonicalWorkspaceDigest()
		if err != nil {
			t.Fatalf("digest(%s): %v", p.devID, err)
		}
		if sha != refSHA {
			t.Fatalf("CHAOS DIVERGENCE between devA and %s:\ndevA(%s): %s\n%s(%s): %s", p.devID, refSHA, refBytes, p.devID, sha, b)
		}
		cs, _ := p.eng.Conflicts(true)
		if len(cs) != len(refConflicts) {
			t.Fatalf("conflict count mismatch devA=%d %s=%d", len(refConflicts), p.devID, len(cs))
		}
		for i := range cs {
			if cs[i].ConflictID != refConflicts[i].ConflictID || cs[i].Variants != refConflicts[i].Variants {
				t.Fatalf("conflict[%d] mismatch devA=%+v %s=%+v", i, refConflicts[i], p.devID, cs[i])
			}
		}
		vec, _ := p.eng.KnownVector()
		for dev, seq := range refVec {
			if vec[dev] != seq {
				t.Fatalf("cursor mismatch on %s for %s: got %d want %d", p.devID, dev, vec[dev], seq)
			}
		}
	}
}
