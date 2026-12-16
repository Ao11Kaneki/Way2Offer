package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"way2offer-web/internal/syncproto"
)

type RecoveryDrillResult struct {
	OK               bool   `json:"ok"`
	UsedKeyType      string `json:"usedKeyType"` // "recovery_key" | "passphrase"
	RepoID           string `json:"repoID"`
	Epoch            int64  `json:"epoch"`
	SnapshotID       string `json:"snapshotID,omitempty"`
	SnapshotFallback bool   `json:"snapshotFallback"`
	ReplayedTxs      int    `json:"replayedTxs"`
	VerifiedObjects  int    `json:"verifiedObjects"`
	TaskCount        int    `json:"taskCount"`
	NoteCount        int    `json:"noteCount"`
	QuestionCount    int    `json:"questionCount"`
	SessionCount     int    `json:"sessionCount"`
	ConflictCount    int    `json:"conflictCount"`
	WorkspaceDigest  string `json:"workspaceDigest,omitempty"`
	LibraryDigest    string `json:"libraryDigest,omitempty"`
	DurationMs       int64  `json:"durationMs"`
}

// VerifyRecovery performs a read-only end-to-end recovery drill inside an isolated temp dir
// without touching live business files or SQLite state (Section 10 / T17).
func VerifyRecovery(ctx context.Context, rawRemote RemoteStore, passphrase, recoveryKey string) (RecoveryDrillResult, error) {
	start := time.Now()
	manBytes, _, err := rawRemote.Get(ctx, "repository.json")
	if err != nil {
		return RecoveryDrillResult{}, fmt.Errorf("读取 repository.json 失败：%w", err)
	}
	var man RepositoryManifest
	if err := json.Unmarshal(manBytes, &man); err != nil {
		return RecoveryDrillResult{}, fmt.Errorf("%w: repository.json 损坏：%v", ErrCorruptedPack, err)
	}
	if man.Protocol > ProtocolVersion {
		return RecoveryDrillResult{}, fmt.Errorf("%w: remote protocol %d > %d", ErrUpgradeRequired, man.Protocol, ProtocolVersion)
	}
	var kr *KeyRing
	usedKey := ""
	if strings.TrimSpace(recoveryKey) != "" {
		kr, err = UnlockWithRecoveryKey(man, recoveryKey)
		usedKey = "recovery_key"
	} else {
		kr, err = UnlockWithPassphrase(man, passphrase)
		usedKey = "passphrase"
	}
	if err != nil {
		return RecoveryDrillResult{}, err
	}

	tmpDir, err := os.MkdirTemp("", "way2offer-recovery-drill-*")
	if err != nil {
		return RecoveryDrillResult{}, err
	}
	defer os.RemoveAll(tmpDir)

	dataDir := filepath.Join(tmpDir, "data")
	libDir := filepath.Join(tmpDir, "library")
	stateDB := filepath.Join(tmpDir, "state", "drill.sqlite")
	_ = os.MkdirAll(dataDir, 0o755)
	_ = os.MkdirAll(libDir, 0o755)
	_ = os.WriteFile(filepath.Join(dataDir, "workspace.json"), []byte(`{"version":2,"language":"zh","tasks":[]}`), 0o644)
	_ = os.WriteFile(filepath.Join(dataDir, "quick-notes.json"), []byte(`{"version":1,"notes":[]}`), 0o644)

	encRemote := NewEncryptedRemote(rawRemote, kr)
	eng, err := NewEngine(EngineConfig{
		RepoID: man.RepoID, Epoch: man.Epoch, DeviceID: "drill-verifier",
		DataDir: dataDir, LibraryDir: libDir, StateDB: stateDB, Remote: encRemote,
	})
	if err != nil {
		return RecoveryDrillResult{}, err
	}
	defer eng.Close()

	res := RecoveryDrillResult{
		UsedKeyType: usedKey,
		RepoID:      man.RepoID,
		Epoch:       man.Epoch,
	}

	// Prefer latest verified snapshot (with automatic bad-snapshot fallback); otherwise initial snapshots.
	if snapMan, fallback, _, serr := eng.RestoreFromSnapshotPreservingOfflineOps(ctx, nil); serr == nil {
		res.SnapshotID = snapMan.SnapshotID
		res.SnapshotFallback = fallback
		res.VerifiedObjects += len(snapMan.Objects)
	} else if !errors.Is(serr, ErrNotFound) {
		return res, fmt.Errorf("快照恢复校验失败：%w", serr)
	} else {
		if snapBytes, _, gerr := encRemote.Get(ctx, fmt.Sprintf("v1/%d/snapshots/initial.json", man.Epoch)); gerr == nil {
			var canon map[string]any
			if json.Unmarshal(snapBytes, &canon) == nil {
				if out, aerr := syncproto.ApplyCanonicalWorkspace(canon, nil, false); aerr == nil {
					_ = os.WriteFile(eng.WorkspacePath(), out, 0o644)
				}
			}
		}
		if qnBytes, _, gerr := encRemote.Get(ctx, fmt.Sprintf("v1/%d/snapshots/initial-quicknotes.json", man.Epoch)); gerr == nil {
			var canon map[string]any
			if json.Unmarshal(qnBytes, &canon) == nil {
				if out, aerr := syncproto.ApplyCanonicalQuickNotes(canon, false); aerr == nil {
					_ = os.WriteFile(eng.QuickNotesPath(), out, 0o644)
				}
			}
		}
	}

	pulled, blocked, dlObjs, err := eng.pullWithStats(ctx)
	if err != nil {
		return res, fmt.Errorf("重放同步日志失败：%w", err)
	}
	if blocked > 0 {
		return res, fmt.Errorf("%w: %d transactions blocked by missing dependencies or objects", ErrCorruptedPack, blocked)
	}
	res.ReplayedTxs = pulled
	res.VerifiedObjects += dlObjs

	if wsRaw, rerr := os.ReadFile(eng.WorkspacePath()); rerr == nil && len(wsRaw) > 0 {
		if wsMap, _, sha, cerr := syncproto.CanonicalizeWorkspace(wsRaw); cerr == nil {
			res.WorkspaceDigest = sha
			res.TaskCount = countCanonicalTasks(wsMap)
		}
	}
	if qnRaw, rerr := os.ReadFile(eng.QuickNotesPath()); rerr == nil && len(qnRaw) > 0 {
		if qnMap, _, _, cerr := syncproto.CanonicalizeQuickNotes(qnRaw); cerr == nil {
			if notes, ok := qnMap["notes"].([]any); ok {
				res.NoteCount = len(notes)
			}
		}
	}
	if libMap, _, sha, cerr := syncproto.CanonicalizeLibraryDir(libDir); cerr == nil {
		res.LibraryDigest = sha
		docs, _ := libMap["documents"].(map[string]any)
		if bank, ok := docs["data/bank.json"].(map[string]any); ok {
			if qs, ok := bank["questions"].([]any); ok {
				res.QuestionCount = len(qs)
			}
		}
		for rel := range docs {
			if strings.HasPrefix(rel, "练习记录/sessions/") || strings.HasPrefix(rel, "练习记录/free_sessions/") {
				res.SessionCount++
			}
		}
	}
	if cs, cerr := eng.Conflicts(true); cerr == nil {
		res.ConflictCount = len(cs)
	}
	res.OK = true
	res.DurationMs = time.Since(start).Milliseconds()
	return res, nil
}

// RunRecoveryDrill validates that the given recovery key (or passphrase) can fully decrypt
// and reconstruct the currently bound remote repository in an isolated sandbox.
func (m *Manager) RunRecoveryDrill(ctx context.Context, passphrase, recoveryKey string) (RecoveryDrillResult, error) {
	m.mu.Lock()
	cfg := m.cfg
	rawRem := m.rawRemote
	m.mu.Unlock()
	if !cfg.Enabled {
		return RecoveryDrillResult{}, ErrNotConnected
	}
	if rawRem == nil {
		password := ""
		if m.secrets != nil {
			password, _ = m.secrets.Get(secretKeyPassword)
		}
		built, err := m.buildRawRemote(ConnectInput{
			Provider: cfg.Provider, BaseURL: cfg.BaseURL, Username: cfg.Username,
			Password: password, RemoteDir: cfg.RemoteDir, FolderPath: cfg.FolderPath,
		}, cfg.DisableConditionalPut)
		if err != nil {
			return RecoveryDrillResult{}, err
		}
		rawRem = built
	}
	if passphrase == "" && recoveryKey == "" && m.secrets != nil {
		recoveryKey, _ = m.secrets.Get(secretKeyRecovery)
		if recoveryKey == "" {
			passphrase, _ = m.secrets.Get(secretKeyPassphrase)
		}
	}
	return VerifyRecovery(ctx, rawRem, passphrase, recoveryKey)
}
