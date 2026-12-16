package syncengine

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"way2offer-web/internal/syncproto"
)

type EpochRebuildResult struct {
	OldEpoch    int64      `json:"oldEpoch"`
	NewEpoch    int64      `json:"newEpoch"`
	RecoveryKey string     `json:"recoveryKey"`
	SnapshotID  string     `json:"snapshotID"`
	BackupPath  string     `json:"backupPath"`
	Status      SyncStatus `json:"status"`
}

func (m *Manager) CreateSnapshot(ctx context.Context) (SnapshotManifest, error) {
	m.runMu.Lock()
	defer m.runMu.Unlock()
	if err := m.ensureEncryptedRemote(ctx); err != nil {
		m.recordError(err)
		return SnapshotManifest{}, err
	}
	if err := m.verifyRemoteManifest(ctx); err != nil {
		m.recordError(err)
		return SnapshotManifest{}, err
	}
	m.mu.Lock()
	eng := m.eng
	m.mu.Unlock()
	if eng == nil {
		return SnapshotManifest{}, ErrNotConnected
	}
	man, _, err := eng.CreateSnapshot(ctx)
	if err != nil {
		m.recordError(err)
		return SnapshotManifest{}, err
	}
	m.mu.Lock()
	m.activeSnapshotID = man.SnapshotID
	m.lastSnapshotAtMs = man.CreatedAtMs
	m.mu.Unlock()
	return man, nil
}

// RebuildRemoteEpoch archives old repository.json, advances epoch = old + 1 with a fresh key ring,
// publishes the current device's state as the new epoch snapshot, and returns the new recovery key (Section 9.1 / T14).
func (m *Manager) RebuildRemoteEpoch(ctx context.Context, newPassphrase string) (EpochRebuildResult, error) {
	m.runMu.Lock()
	defer m.runMu.Unlock()

	m.mu.Lock()
	cfg := m.cfg
	rawRem := m.rawRemote
	m.mu.Unlock()
	if !cfg.Enabled || cfg.RepoID == "" {
		return EpochRebuildResult{}, ErrNotConnected
	}
	if rawRem == nil {
		if err := m.ensureEncryptedRemote(ctx); err != nil && err != ErrEpochChanged {
			return EpochRebuildResult{}, err
		}
		m.mu.Lock()
		rawRem = m.rawRemote
		m.mu.Unlock()
	}
	if rawRem == nil {
		return EpochRebuildResult{}, fmt.Errorf("remote store unavailable")
	}

	pass := newPassphrase
	if pass == "" && m.secrets != nil {
		pass, _ = m.secrets.Get(secretKeyPassphrase)
	}
	if len(pass) < 6 {
		return EpochRebuildResult{}, fmt.Errorf("重建仓库需要至少 6 位加密口令")
	}

	// 1. Archive old remote repository.json & create local rollback backup.
	oldManBytes, oldETag, err := rawRem.Get(ctx, "repository.json")
	if err != nil {
		return EpochRebuildResult{}, fmt.Errorf("读取旧 repository.json 失败：%w", err)
	}
	var oldMan RepositoryManifest
	if err := json.Unmarshal(oldManBytes, &oldMan); err != nil {
		return EpochRebuildResult{}, err
	}
	_, _ = rawRem.PutImmutable(ctx, fmt.Sprintf("v1/%d/archived-repository.json", oldMan.Epoch), oldManBytes)
	backupDir := m.backupLocalStateForEpoch(oldMan.Epoch)

	// 2. Mint new epoch key ring & conditionally publish repository.json.
	newEpoch := oldMan.Epoch + 1
	kr, cm, newRecKey, err := CreateRepoCrypto(cfg.RepoID, newEpoch, pass)
	if err != nil {
		return EpochRebuildResult{}, err
	}
	newMan := RepositoryManifest{
		Protocol:    ProtocolVersion,
		RepoID:      cfg.RepoID,
		Epoch:       newEpoch,
		CreatedAtMs: time.Now().UTC().UnixMilli(),
		Crypto:      cm,
	}
	newManBytes, _ := json.MarshalIndent(newMan, "", "  ")
	if _, err := rawRem.PutConditional(ctx, "repository.json", newManBytes, oldETag); err != nil {
		return EpochRebuildResult{}, fmt.Errorf("发布新 epoch repository.json 失败：%w", err)
	}

	// 3. Archive old SQLite & rebind engine on newEpoch with fresh encrypted remote.
	m.archiveSQLiteLocked(oldMan.Epoch)
	tel, ok := rawRem.(*TelemetryRemote)
	if !ok {
		tel = NewTelemetryRemote(rawRem)
	}
	encRemote := NewEncryptedRemote(tel, kr)
	cfg.Epoch = newEpoch
	if err := m.saveConfigAndBind(cfg, pass, "", "", tel, tel, kr, encRemote); err != nil {
		return EpochRebuildResult{}, err
	}

	// 4. Upload initial baseline + full verified snapshot on newEpoch.
	if wsRaw, rerr := os.ReadFile(filepath.Join(m.dataDir, "workspace.json")); rerr == nil && len(wsRaw) > 0 {
		if _, canon, _, cerr := syncproto.CanonicalizeWorkspace(wsRaw); cerr == nil {
			_, _ = encRemote.PutImmutable(ctx, fmt.Sprintf("v1/%d/snapshots/initial.json", newEpoch), canon)
		}
	}
	if qnRaw, rerr := os.ReadFile(filepath.Join(m.dataDir, "quick-notes.json")); rerr == nil && len(qnRaw) > 0 {
		if _, canon, _, cerr := syncproto.CanonicalizeQuickNotes(qnRaw); cerr == nil {
			_, _ = encRemote.PutImmutable(ctx, fmt.Sprintf("v1/%d/snapshots/initial-quicknotes.json", newEpoch), canon)
		}
	}
	m.mu.Lock()
	eng := m.eng
	m.mu.Unlock()
	_, _, _ = eng.CommitLibraryScan(true)
	snapMan, _, err := eng.CreateSnapshot(ctx)
	if err != nil {
		return EpochRebuildResult{}, fmt.Errorf("生成新 epoch 初始快照失败：%w", err)
	}
	m.mu.Lock()
	m.activeSnapshotID = snapMan.SnapshotID
	m.lastSnapshotAtMs = snapMan.CreatedAtMs
	m.lastError = ""
	m.lastErrCode = ""
	m.mu.Unlock()

	return EpochRebuildResult{
		OldEpoch:    oldMan.Epoch,
		NewEpoch:    newEpoch,
		RecoveryKey: newRecKey,
		SnapshotID:  snapMan.SnapshotID,
		BackupPath:  backupDir,
		Status:      m.Status(),
	}, nil
}

// RejoinNewEpoch migrates an old-epoch client after detecting ErrEpochChanged:
// captures local unpublished offline operations, backs up local state, joins the new epoch snapshot,
// and re-applies the preserved offline operations so nothing is silently overwritten (T14).
func (m *Manager) RejoinNewEpoch(ctx context.Context, passphrase, recoveryKey string) (int, SyncStatus, error) {
	m.runMu.Lock()
	defer m.runMu.Unlock()

	m.mu.Lock()
	cfg := m.cfg
	oldEng := m.eng
	rawRem := m.rawRemote
	m.mu.Unlock()
	if !cfg.Enabled || oldEng == nil {
		return 0, m.Status(), ErrNotConnected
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
			return 0, m.Status(), err
		}
		rawRem = NewTelemetryRemote(built)
	}

	// 1. Extract all unpublished offline operations from old epoch BEFORE touching local state!
	var preservedOps []Operation
	if unpub, err := oldEng.store.ListUnpublishedOutbox(cfg.RepoID, cfg.DeviceID); err == nil {
		for _, ob := range unpub {
			var tx Transaction
			if json.Unmarshal([]byte(ob.PayloadJSON), &tx) == nil {
				preservedOps = append(preservedOps, tx.Operations...)
			}
		}
	}
	_ = m.backupLocalStateForEpoch(cfg.Epoch)

	// 2. Read & unlock new epoch manifest.
	manBytes, etag, err := rawRem.Get(ctx, "repository.json")
	if err != nil {
		return 0, m.Status(), err
	}
	var newMan RepositoryManifest
	if err := json.Unmarshal(manBytes, &newMan); err != nil {
		return 0, m.Status(), err
	}
	if newMan.Protocol > ProtocolVersion {
		return 0, m.Status(), ErrUpgradeRequired
	}
	if passphrase == "" && recoveryKey == "" && m.secrets != nil {
		recoveryKey, _ = m.secrets.Get(secretKeyRecovery)
		passphrase, _ = m.secrets.Get(secretKeyPassphrase)
	}
	var kr *KeyRing
	if recoveryKey != "" {
		kr, err = UnlockWithRecoveryKey(newMan, recoveryKey)
	} else {
		kr, err = UnlockWithPassphrase(newMan, passphrase)
	}
	if err != nil {
		return 0, m.Status(), err
	}

	// 3. Archive old-epoch SQLite and bind fresh engine on newMan.Epoch.
	m.archiveSQLiteLocked(cfg.Epoch)
	tel, ok := rawRem.(*TelemetryRemote)
	if !ok {
		tel = NewTelemetryRemote(rawRem)
	}
	encRemote := NewEncryptedRemote(tel, kr)
	cfg.Epoch = newMan.Epoch
	if err := m.saveConfigAndBind(cfg, passphrase, "", recoveryKey, tel, tel, kr, encRemote); err != nil {
		return 0, m.Status(), err
	}
	m.mu.Lock()
	m.repoManETag = etag
	newEng := m.eng
	m.mu.Unlock()

	// Re-stage any preserved library_file objects under the new epoch's KeyRing HMAC ID.
	for i := range preservedOps {
		if preservedOps[i].EntityKind == "library_file" {
			if oid, ok := preservedOps[i].Fields["objectID"].(string); ok && oid != "" {
				if plain, rerr := newEng.readCachedObject(oid); rerr == nil {
					if newOID, _, serr := newEng.stageObjectBytes(plain); serr == nil {
						preservedOps[i].Fields["objectID"] = newOID
					}
				}
			}
		}
	}

	// 4. Restore verified new-epoch snapshot + re-apply all preserved offline ops + push!
	snapMan, _, replayed, err := newEng.RestoreFromSnapshotPreservingOfflineOps(ctx, preservedOps)
	if err != nil {
		return replayed, m.Status(), err
	}
	if replayed > 0 {
		_, _ = newEng.Push(ctx)
	}
	m.mu.Lock()
	m.activeSnapshotID = snapMan.SnapshotID
	m.lastSnapshotAtMs = snapMan.CreatedAtMs
	m.lastError = ""
	m.lastErrCode = ""
	m.mu.Unlock()
	return replayed, m.Status(), nil
}

func (m *Manager) backupLocalStateForEpoch(oldEpoch int64) string {
	dir := filepath.Join(m.stateDir, "rollback", fmt.Sprintf("epoch-%d-%d", oldEpoch, time.Now().Unix()))
	_ = os.MkdirAll(dir, 0o755)
	for _, name := range []string{"workspace.json", "quick-notes.json"} {
		if raw, err := os.ReadFile(filepath.Join(m.dataDir, name)); err == nil {
			_ = os.WriteFile(filepath.Join(dir, name), raw, 0o600)
		}
	}
	return dir
}

func (m *Manager) archiveSQLiteLocked(oldEpoch int64) {
	m.mu.Lock()
	if m.eng != nil {
		_ = m.eng.Close()
		m.eng = nil
	}
	m.mu.Unlock()
	rbDir := filepath.Join(m.stateDir, "rollback")
	_ = os.MkdirAll(rbDir, 0o755)
	dbPath := m.stateDBPath()
	dst := filepath.Join(rbDir, fmt.Sprintf("sync-epoch-%d-%d.sqlite", oldEpoch, time.Now().UnixNano()))
	_ = os.Rename(dbPath, dst)
	_ = os.Remove(dbPath + "-wal")
	_ = os.Remove(dbPath + "-shm")
}
