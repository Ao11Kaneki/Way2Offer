package syncengine_test

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"testing"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncengine"
)

type memSecrets struct {
	mu sync.Mutex
	m  map[string]string
}

func newMemSecrets() *memSecrets { return &memSecrets{m: map[string]string{}} }
func (s *memSecrets) Get(k string) (string, error) {
	s.mu.Lock(); defer s.mu.Unlock(); return s.m[k], nil
}
func (s *memSecrets) Set(k, v string) error {
	s.mu.Lock(); defer s.mu.Unlock(); s.m[k] = v; return nil
}
func (s *memSecrets) Delete(k string) error {
	s.mu.Lock(); defer s.mu.Unlock(); delete(s.m, k); return nil
}

func TestM2ManagerFirstConnectPreviewStaleRecoveryAndTwoWaySync(t *testing.T) {
	ctx := context.Background()
	root := t.TempDir()
	sharedFolder := filepath.Join(root, "shared-sync-folder")
	_ = os.MkdirAll(sharedFolder, 0o755)

	dataA := filepath.Join(root, "devA", "data")
	stateA := filepath.Join(root, "devA", "state")
	_ = os.MkdirAll(dataA, 0o755)
	_ = os.WriteFile(filepath.Join(dataA, "workspace.json"), seedWorkspaceJSON(t, "zh", testGoal1, 3), 0o644)

	var appliedA int
	mgrA, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataA, StateDir: stateA, Secrets: newMemSecrets(),
		OnRemoteApplied: func(_ []string, _ []string) { appliedA++ },
	})
	if err != nil {
		t.Fatalf("NewManager A: %v", err)
	}
	t.Cleanup(func() { _ = mgrA.Close() })

	// 1. Non-empty non-repo folder MUST be rejected!
	stray := filepath.Join(sharedFolder, "unrelated.txt")
	_ = os.WriteFile(stray, []byte("hello"), 0o644)
	if _, err := mgrA.PreviewConnect(ctx, syncengine.ConnectInput{
		Provider: "folder", FolderPath: sharedFolder, Passphrase: "strong-pass-1",
	}); !errors.Is(err, syncengine.ErrRemoteNotEmpty) {
		t.Fatalf("expected ErrRemoteNotEmpty, got %v", err)
	}
	_ = os.Remove(stray)

	// 2. Preview + Connect A (init_empty)
	prevA, err := mgrA.PreviewConnect(ctx, syncengine.ConnectInput{
		Provider: "folder", FolderPath: sharedFolder, Passphrase: "strong-pass-1", DeviceName: "Mac-A",
	})
	if err != nil || prevA.Mode != "init_empty" {
		t.Fatalf("PreviewConnect A failed: mode=%s err=%v", prevA.Mode, err)
	}
	resA, err := mgrA.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevA.PreviewID})
	if err != nil || resA.RecoveryKey == "" || resA.BackupPath == "" {
		t.Fatalf("Connect A failed: %+v err=%v", resA, err)
	}
	if st := mgrA.Status(); st.State != "synced" || !st.HasPassphrase {
		t.Fatalf("unexpected status A: %+v", st)
	}

	// 3. Device B starts EMPTY, tries wrong passphrase -> fails; unlocks with recovery key!
	dataB := filepath.Join(root, "devB", "data")
	stateB := filepath.Join(root, "devB", "state")
	_ = os.MkdirAll(dataB, 0o755)
	mgrB, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataB, StateDir: stateB, Secrets: newMemSecrets(),
	})
	if err != nil {
		t.Fatalf("NewManager B: %v", err)
	}
	t.Cleanup(func() { _ = mgrB.Close() })

	if _, err := mgrB.PreviewConnect(ctx, syncengine.ConnectInput{
		Provider: "folder", FolderPath: sharedFolder, Passphrase: "wrong-password",
	}); !errors.Is(err, syncengine.ErrWrongPassphrase) {
		t.Fatalf("expected ErrWrongPassphrase, got %v", err)
	}

	// Preview B with recovery key, then mutate A & push to prove stale preview returns ErrPreviewStale!
	prevBStale, err := mgrB.PreviewConnect(ctx, syncengine.ConnectInput{
		Provider: "folder", FolderPath: sharedFolder, RecoveryKey: resA.RecoveryKey, DeviceName: "Web-B",
	})
	if err != nil || prevBStale.Mode != "join_existing" {
		t.Fatalf("PreviewConnect B failed: %+v err=%v", prevBStale, err)
	}
	_, _ = mgrA.CommitTaskIntent(syncengine.Operation{
		OpID: "m-a-1", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 2,
	})
	_, _ = mgrA.RunSync(ctx)
	if _, err := mgrB.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevBStale.PreviewID}); !errors.Is(err, syncengine.ErrPreviewStale) {
		t.Fatalf("expected ErrPreviewStale when remote vector drifted, got %v", err)
	}

	// Fresh preview + connect B -> restores initial snapshot (3) and pulls A's +2 (=5)!
	prevB, err := mgrB.PreviewConnect(ctx, syncengine.ConnectInput{
		Provider: "folder", FolderPath: sharedFolder, RecoveryKey: resA.RecoveryKey, DeviceName: "Web-B",
	})
	if err != nil {
		t.Fatalf("fresh PreviewConnect B: %v", err)
	}
	if _, err := mgrB.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevB.PreviewID}); err != nil {
		t.Fatalf("Connect B: %v", err)
	}
	// B adds +1 -> pushes -> A pulls -> both 6 and OnRemoteApplied fires on A!
	if _, err := mgrB.CommitTaskIntent(syncengine.Operation{
		OpID: "m-b-1", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 1,
	}); err != nil {
		t.Fatalf("CommitTaskIntent B: %v", err)
	}
	_, _ = mgrB.RunSync(ctx)
	_, _ = mgrA.RunSync(ctx)
	if appliedA == 0 {
		t.Fatalf("expected OnRemoteApplied callback to fire on A")
	}
	for name, dir := range map[string]string{"A": dataA, "B": dataB} {
		raw, _ := os.ReadFile(filepath.Join(dir, "workspace.json"))
		var ws quota.WorkspaceData
		_ = json.Unmarshal(raw, &ws)
		if len(ws.Tasks) == 0 || ws.Tasks[0].Completed != 6 {
			t.Fatalf("%s expected completed=6, got %+v", name, ws.Tasks)
		}
	}

	// Pause blocks RunSync; Disconnect preserves local workspace!
	_ = mgrA.Pause()
	if _, err := mgrA.RunSync(ctx); !errors.Is(err, syncengine.ErrSyncPaused) {
		t.Fatalf("expected ErrSyncPaused, got %v", err)
	}
	if _, err := mgrA.Disconnect(); err != nil {
		t.Fatalf("Disconnect A: %v", err)
	}
	if st := mgrA.Status(); st.State != "disconnected" {
		t.Fatalf("expected disconnected after Disconnect, got %s", st.State)
	}
	if _, err := os.Stat(filepath.Join(dataA, "workspace.json")); err != nil {
		t.Fatalf("Disconnect must keep local workspace.json intact: %v", err)
	}
}
