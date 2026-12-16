package syncengine_test

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"

	"way2offer-web/internal/syncengine"
)

type memSecretKV struct{ m map[string]string }

func (k *memSecretKV) Get(key string) (string, error) { return k.m[key], nil }
func (k *memSecretKV) Set(key, val string) error {
	if k.m == nil {
		k.m = map[string]string{}
	}
	k.m[key] = val
	return nil
}
func (k *memSecretKV) Delete(key string) error { delete(k.m, key); return nil }

func seedWSForMgr(t *testing.T, dir, lang string, completed int) {
	t.Helper()
	writeLibFile(t, dir, "workspace.json", seedWorkspaceJSON(t, lang, testGoal1, completed))
	writeLibFile(t, dir, "quick-notes.json", []byte(`{"version":1,"notes":[]}`))
}

func TestM6RateLimitAuthQuotaFolderUnmountT13(t *testing.T) {
	ctx := context.Background()
	// 1. Wrap mockDAVServer with fault injection (401, 429 + Retry-After, 507) while counting DELETEs.
	var injectStatus atomic.Int32
	var deleteCalls atomic.Int32
	inner := &mockDAVServer{files: map[string][]byte{}, dirs: map[string]bool{"/": true}, user: "u", pass: "p"}
	dav := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodDelete {
			deleteCalls.Add(1)
		}
		if st := injectStatus.Load(); st != 0 {
			if st == http.StatusTooManyRequests {
				w.Header().Set("Retry-After", "45")
			}
			w.WriteHeader(int(st))
			return
		}
		inner.serveHTTP(w, r)
	}))
	defer dav.Close()

	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataA, "zh", 3)
	mgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: &memSecretKV{},
	})
	if err != nil {
		t.Fatal(err)
	}
	defer mgr.Close()

	in := syncengine.ConnectInput{
		Provider: "webdav", BaseURL: dav.URL, Username: "u", Password: "p",
		RemoteDir: "/t13/", Passphrase: "strong-pass-t13", DeviceName: "Dev-T13",
	}
	prev, err := mgr.PreviewConnect(ctx, in)
	if err != nil {
		t.Fatalf("preview: %v", err)
	}
	autoOff := false
	if _, err := mgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prev.PreviewID, AutoSync: &autoOff}); err != nil {
		t.Fatalf("connect: %v", err)
	}
	// Reset delete count after probe cleanup.
	deleteCalls.Store(0)

	// Queue a local edit so outbox has pendingCount == 1!
	if _, err := mgr.CommitTaskIntent(syncengine.Operation{
		OpID: "t13-op-1", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 2,
	}); err != nil {
		t.Fatal(err)
	}

	// Case A: 429 with Retry-After: 45 -> backoff respected, outbox preserved!
	injectStatus.Store(http.StatusTooManyRequests)
	before := time.Now().UTC().UnixMilli()
	if _, err := mgr.RunSync(ctx); !errors.Is(err, syncengine.ErrRateLimited) {
		t.Fatalf("expected ErrRateLimited, got %v", err)
	}
	st := mgr.Status()
	if st.ErrorCode != "RATE_LIMITED" || st.PendingCount != 1 || st.BackoffUntilMs < before+40_000 {
		t.Fatalf("T13 429 state mismatch: %+v", st)
	}

	// Case B: 401 -> auth_required, outbox preserved!
	injectStatus.Store(http.StatusUnauthorized)
	if _, err := mgr.RunSync(ctx); !errors.Is(err, syncengine.ErrUnauthorized) {
		t.Fatalf("expected ErrUnauthorized, got %v", err)
	}
	if st := mgr.Status(); st.State != "auth_required" || st.PendingCount != 1 {
		t.Fatalf("T13 401 state mismatch: %+v", st)
	}

	// Case C: 507 -> quota_exceeded, outbox preserved, 0 deletes!
	injectStatus.Store(http.StatusInsufficientStorage)
	if _, err := mgr.RunSync(ctx); !errors.Is(err, syncengine.ErrQuotaExceeded) {
		t.Fatalf("expected ErrQuotaExceeded, got %v", err)
	}
	if st := mgr.Status(); st.State != "quota_exceeded" || st.PendingCount != 1 || deleteCalls.Load() != 0 {
		t.Fatalf("T13 507 state mismatch: %+v deletes=%d", st, deleteCalls.Load())
	}

	// Recover when remote comes back -> pending op publishes cleanly & sync_history records rounds!
	injectStatus.Store(0)
	if res, err := mgr.RunSync(ctx); err != nil || res.PushedTxs != 1 {
		t.Fatalf("recovery push failed: res=%+v err=%v", res, err)
	}
	hist, err := mgr.History(20)
	if err != nil || len(hist) < 4 {
		t.Fatalf("expected >=4 sync_history rows recorded, got %d err=%v", len(hist), err)
	}

	// Case D: Local folder unmounted/removed -> ErrFolderUnavailable, outbox preserved, never recreated empty!
	syncFolder := filepath.Join(t.TempDir(), "mountpoint")
	_ = os.MkdirAll(syncFolder, 0o755)
	dataF, libF, stateF := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataF, "zh", 3)
	mgrF, _ := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: dataF, LibraryDir: libF, StateDir: stateF, Secrets: &memSecretKV{},
	})
	defer mgrF.Close()
	prevF, _ := mgrF.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "folder-pass-13"})
	_, _ = mgrF.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevF.PreviewID, AutoSync: &autoOff})
	_, _ = mgrF.CommitTaskIntent(syncengine.Operation{
		OpID: "t13-folder-1", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 1,
	})
	_ = os.RemoveAll(syncFolder) // simulate unmounted volume!
	if _, err := mgrF.RunSync(ctx); !errors.Is(err, syncengine.ErrFolderUnavailable) {
		t.Fatalf("expected ErrFolderUnavailable on unmounted sync folder, got %v", err)
	}
	if st := mgrF.Status(); st.PendingCount != 1 || st.ErrorCode != "FOLDER_UNAVAILABLE" {
		t.Fatalf("unmounted folder should preserve outbox: %+v", st)
	}
	if _, err := os.Stat(syncFolder); !os.IsNotExist(err) {
		t.Fatalf("unmounted folder root must not be silently recreated")
	}
}

func TestM6SnapshotFallbackAndEpochMigrationPreservingOfflineEditsT14(t *testing.T) {
	ctx := context.Background()
	syncFolder := t.TempDir()
	autoOff := false

	// Setup Device A with workspace + library + attachment, create 2 snapshots, then corrupt newest snapshot!
	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataA, "zh", 3)
	writeLibFile(t, libA, "data/bank.json", []byte(`{"schema_version":1,"projects":[],"questions":[{"id":"BG-001","section":"八股","title":"Q1"}]}`))
	writeLibFile(t, libA, "项目文档/p1/img.png", []byte("PNG-BYTES-12345"))
	mgrA, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: dataA, LibraryDir: libA, StateDir: stateA, Secrets: &memSecretKV{}})
	defer mgrA.Close()
	prevA, _ := mgrA.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "epoch-pass-14", DeviceName: "DevA"})
	_, _ = mgrA.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevA.PreviewID, AutoSync: &autoOff})

	snap1, err := mgrA.CreateSnapshot(ctx)
	if err != nil || snap1.SnapshotID == "" {
		t.Fatalf("CreateSnapshot 1 failed: %v", err)
	}
	_, _ = mgrA.CommitTaskIntent(syncengine.Operation{
		OpID: "t14-a-add1", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 2,
	})
	snap2, err := mgrA.CreateSnapshot(ctx)
	if err != nil || snap2.PrevSnapshotID != snap1.SnapshotID {
		t.Fatalf("CreateSnapshot 2 failed or missing chain: %+v err=%v", snap2, err)
	}

	// Corrupt snap2 manifest file on disk -> fallback MUST load snap1 + replay post-snap1 pack!
	snap2File := filepath.Join(syncFolder, "v1", "1", "snapshots", snap2.SnapshotID+".json")
	_ = os.WriteFile(snap2File, []byte("CORRUPTED-CIPHERTEXT"), 0o644)

	// Verify recovery drill succeeds via automatic fallback to snap1 + pack replay (completed = 3+2 = 5)!
	drill, err := mgrA.RunRecoveryDrill(ctx, "epoch-pass-14", "")
	if err != nil || !drill.OK || !drill.SnapshotFallback || drill.SnapshotID != snap1.SnapshotID {
		t.Fatalf("expected bad-snapshot fallback to snap1, got drill=%+v err=%v", drill, err)
	}

	// Join Device C on Epoch 1 (before epoch rebuild) so C has valid Epoch 1 state.
	dataC, libC, stateC := t.TempDir(), t.TempDir(), t.TempDir()
	seedWSForMgr(t, dataC, "en", 0)
	mgrC, _ := syncengine.NewManager(syncengine.ManagerOptions{DataDir: dataC, LibraryDir: libC, StateDir: stateC, Secrets: &memSecretKV{}})
	defer mgrC.Close()
	prevC, _ := mgrC.PreviewConnect(ctx, syncengine.ConnectInput{Provider: "folder", FolderPath: syncFolder, Passphrase: "epoch-pass-14", DeviceName: "DevC"})
	_, _ = mgrC.Connect(ctx, syncengine.ConnectConfirm{PreviewID: prevC.PreviewID, Strategy: "replace_local", AutoSync: &autoOff})

	// Device C goes offline and makes an unpublished local edit (+4 -> local 9), while Device A rebuilds Epoch 1 -> 2!
	_, _ = mgrC.CommitTaskIntent(syncengine.Operation{
		OpID: "t14-c-offline", Kind: syncengine.OpTaskProgressAdd, GoalID: testGoal1, UID: testTask1, Day: testDay, TimeZone: testTZ, Delta: 4,
	})
	reb, err := mgrA.RebuildRemoteEpoch(ctx, "epoch-pass-22")
	if err != nil || reb.OldEpoch != 1 || reb.NewEpoch != 2 || reb.RecoveryKey == "" {
		t.Fatalf("RebuildRemoteEpoch failed: res=%+v err=%v", reb, err)
	}

	// Device C attempts sync on old epoch 1 -> MUST fail with ErrEpochChanged & preserve pending outbox!
	if _, err := mgrC.RunSync(ctx); !errors.Is(err, syncengine.ErrEpochChanged) {
		t.Fatalf("old epoch client MUST block with ErrEpochChanged, got %v", err)
	}
	if st := mgrC.Status(); st.State != "epoch_mismatch" || st.PendingCount != 1 {
		t.Fatalf("expected epoch_mismatch with preserved outbox=1, got %+v", st)
	}

	// Device C explicitly rejoins Epoch 2 -> preserves offline +4 (5 + 4 = 9) and syncs it to A!
	replayed, stC, err := mgrC.RejoinNewEpoch(ctx, "epoch-pass-22", "")
	if err != nil || replayed != 1 || stC.Epoch != 2 {
		t.Fatalf("RejoinNewEpoch failed: replayed=%d st=%+v err=%v", replayed, stC, err)
	}
	if _, err := mgrA.RunSync(ctx); err != nil {
		t.Fatalf("A pull after C rejoin failed: %v", err)
	}
	readCompleted := func(dataDir string) int {
		raw, _ := os.ReadFile(filepath.Join(dataDir, "workspace.json"))
		var ws struct{ Tasks []struct{ Completed int } }
		_ = json.Unmarshal(raw, &ws)
		return ws.Tasks[0].Completed
	}
	if gotA, gotC := readCompleted(dataA), readCompleted(dataC); gotA != 9 || gotC != 9 {
		t.Fatalf("T14 offline edit lost during epoch migration: A=%d C=%d want 9", gotA, gotC)
	}
}
