package syncengine_test

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncengine"
)

const (
	testGoal1 = "11111111-1111-4111-8111-111111111111"
	testGoal2 = "22222222-2222-4222-8222-222222222222"
	testTask1 = "55555555-5555-4555-8555-555555555555"
	testDay   = "2026-12-14"
	testTZ    = "Asia/Shanghai"
)

func seedWorkspaceJSON(t *testing.T, lang, selectedGoal string, initialCompleted int) []byte {
	t.Helper()
	day := quota.NewAppleTime(time.Date(2026, 12, 14, 0, 0, 0, 0, time.UTC))
	goal1WS := quota.GoalWorkspace{
		Categories: []quota.TaskCategory{},
		Tasks: []quota.LearningTask{
			{
				ID:            testTask1,
				Title:         "八股背诵",
				Unit:          quota.TaskUnitCount,
				Target:        10,
				Daily:         true,
				ScheduledDate: day,
				CreatedAt:     day,
				Completed:     initialCompleted,
				CarryOver:     0,
			},
		},
		Leaves:     []quota.LeaveRecord{},
		History:    map[string]quota.DayStatus{},
		CurrentDay: day,
	}
	goal2WS := quota.GoalWorkspace{
		Categories: []quota.TaskCategory{},
		Tasks:      []quota.LearningTask{},
		Leaves:     []quota.LeaveRecord{},
		History:    map[string]quota.DayStatus{},
		CurrentDay: day,
	}

	ws := quota.WorkspaceData{
		Version:        2,
		Language:       lang,
		SelectedGoalID: &selectedGoal,
		Goals: []quota.LearningGoal{
			{ID: testGoal1, Title: "秋招冲刺", CreatedAt: day, Records: []quota.GoalRecord{}},
			{ID: testGoal2, Title: "算法专项", CreatedAt: day, Records: []quota.GoalRecord{}},
		},
	}
	if selectedGoal == testGoal1 {
		ws.Categories, ws.Tasks, ws.Leaves, ws.History, ws.CurrentDay = goal1WS.Categories, goal1WS.Tasks, goal1WS.Leaves, goal1WS.History, goal1WS.CurrentDay
		ws.Goals[1].Workspace = &goal2WS
	} else {
		ws.Categories, ws.Tasks, ws.Leaves, ws.History, ws.CurrentDay = goal2WS.Categories, goal2WS.Tasks, goal2WS.Leaves, goal2WS.History, goal2WS.CurrentDay
		ws.Goals[0].Workspace = &goal1WS
	}
	raw, err := json.MarshalIndent(ws, "", "  ")
	if err != nil {
		t.Fatalf("marshal seed workspace: %v", err)
	}
	return append(raw, '\n')
}

type peerHarness struct {
	t       *testing.T
	devID   string
	dataDir string
	stateDB string
	remote  syncengine.RemoteStore
	eng     *syncengine.Engine
}

func newPeer(t *testing.T, remote *syncengine.MemoryRemote, devID, lang, selectedGoal string, initialCompleted int) *peerHarness {
	return newPeerWithRemote(t, remote, devID, lang, selectedGoal, initialCompleted)
}

func newPeerWithRemote(t *testing.T, remote syncengine.RemoteStore, devID, lang, selectedGoal string, initialCompleted int) *peerHarness {
	t.Helper()
	root := t.TempDir()
	dataDir := filepath.Join(root, "data")
	stateDB := filepath.Join(root, "sync-state", "sync.sqlite")
	if err := os.MkdirAll(dataDir, 0o755); err != nil {
		t.Fatalf("mkdir dataDir: %v", err)
	}
	if err := os.WriteFile(filepath.Join(dataDir, "workspace.json"), seedWorkspaceJSON(t, lang, selectedGoal, initialCompleted), 0o644); err != nil {
		t.Fatalf("write seed workspace: %v", err)
	}
	eng, err := syncengine.NewEngine(syncengine.EngineConfig{
		RepoID: "repo-m1", Epoch: 1, DeviceID: devID, DataDir: dataDir, StateDB: stateDB, Remote: remote,
	})
	if err != nil {
		t.Fatalf("NewEngine(%s): %v", devID, err)
	}
	t.Cleanup(func() { _ = eng.Close() })
	return &peerHarness{t: t, devID: devID, dataDir: dataDir, stateDB: stateDB, remote: remote, eng: eng}
}

func (p *peerHarness) restart() {
	p.t.Helper()
	_ = p.eng.Close()
	eng, err := syncengine.NewEngine(syncengine.EngineConfig{
		RepoID: "repo-m1", Epoch: 1, DeviceID: p.devID, DataDir: p.dataDir, StateDB: p.stateDB, Remote: p.remote,
	})
	if err != nil {
		p.t.Fatalf("restart NewEngine(%s): %v", p.devID, err)
	}
	p.eng = eng
}

func (p *peerHarness) task1Completed() int {
	p.t.Helper()
	ws, err := p.eng.LoadWorkspace()
	if err != nil {
		p.t.Fatalf("LoadWorkspace: %v", err)
	}
	for _, tk := range ws.Tasks {
		if tk.ID == testTask1 {
			return tk.Completed
		}
	}
	for _, g := range ws.Goals {
		if g.ID == testGoal1 && g.Workspace != nil {
			for _, tk := range g.Workspace.Tasks {
				if tk.ID == testTask1 {
					return tk.Completed
				}
			}
		}
	}
	p.t.Fatalf("task %s not found on peer %s", testTask1, p.devID)
	return -1
}

func syncAll(t *testing.T, peers ...*peerHarness) {
	t.Helper()
	ctx := context.Background()
	for round := 0; round < 4; round++ {
		for _, p := range peers {
			if _, err := p.eng.SyncOnce(ctx); err != nil {
				t.Fatalf("SyncOnce(%s): %v", p.devID, err)
			}
		}
	}
}
