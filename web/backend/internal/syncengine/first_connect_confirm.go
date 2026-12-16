package syncengine

import (
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

func (m *Manager) Connect(ctx context.Context, confirm ConnectConfirm) (ConnectResult, error) {
	m.mu.Lock()
	pp, ok := m.previews[confirm.PreviewID]
	if ok {
		delete(m.previews, confirm.PreviewID)
	}
	m.mu.Unlock()
	if !ok || time.Since(pp.createdAt) > 15*time.Minute {
		return ConnectResult{}, ErrPreviewStale
	}

	// Re-verify local digest has not drifted since preview (returns 409 Conflict).
	curLocalDigest, _, _, err := m.localWorkspaceDigestAndCount()
	if err != nil {
		return ConnectResult{}, err
	}
	if curLocalDigest != pp.preview.LocalDigest {
		return ConnectResult{}, ErrPreviewStale
	}

	// Pre-connect rollback copy of workspace.json and quick-notes.json
	backupPath := ""
	wsPath := filepath.Join(m.dataDir, "workspace.json")
	qnPath := filepath.Join(m.dataDir, "quick-notes.json")
	rbDir := filepath.Join(m.stateDir, "rollback")
	tsNow := time.Now().Unix()
	if raw, rerr := os.ReadFile(wsPath); rerr == nil && len(raw) > 0 {
		_ = os.MkdirAll(rbDir, 0o755)
		backupPath = filepath.Join(rbDir, fmt.Sprintf("workspace-pre-connect-%d.json", tsNow))
		_ = os.WriteFile(backupPath, raw, 0o600)
	}
	if raw, rerr := os.ReadFile(qnPath); rerr == nil && len(raw) > 0 {
		_ = os.MkdirAll(rbDir, 0o755)
		_ = os.WriteFile(filepath.Join(rbDir, fmt.Sprintf("quick-notes-pre-connect-%d.json", tsNow)), raw, 0o600)
	}
	pruneOldRollbacks(rbDir, 6)

	strategy := confirm.Strategy
	if strategy == "" {
		strategy = pp.preview.Strategy
	}
	autoSync := true
	if confirm.AutoSync != nil {
		autoSync = *confirm.AutoSync
	}

	var repoID string
	var epoch int64 = 1
	var kr *KeyRing
	var recoveryKey string
	var encRemote *EncryptedRemote

	tel := NewTelemetryRemote(pp.rawRemote)
	if pp.preview.Mode == "init_empty" {
		repoID = "repo-" + strings.ToLower(quota.NewUUID())[:12]
		var cm CryptoManifest
		kr, cm, recoveryKey, err = CreateRepoCrypto(repoID, epoch, pp.input.Passphrase)
		if err != nil {
			return ConnectResult{}, err
		}
		man := RepositoryManifest{
			Protocol: ProtocolVersion, RepoID: repoID, Epoch: epoch,
			CreatedAtMs: time.Now().UTC().UnixMilli(), Crypto: cm,
		}
		manBytes, _ := json.MarshalIndent(man, "", "  ")
		if _, err := tel.PutConditional(ctx, "repository.json", manBytes, ""); err != nil {
			return ConnectResult{}, fmt.Errorf("初始化仓库失败（可能已被其他设备抢先创建）：%w", err)
		}
		// Read-back verify repository.json
		rb, _, err := tel.Get(ctx, "repository.json")
		if err != nil {
			return ConnectResult{}, fmt.Errorf("读回校验 repository.json 失败：%w", err)
		}
		var verified RepositoryManifest
		if err := json.Unmarshal(rb, &verified); err != nil || verified.RepoID != repoID {
			return ConnectResult{}, fmt.Errorf("repository.json 读回指纹不匹配")
		}
		encRemote = NewEncryptedRemote(tel, kr)
		// Upload initial encrypted canonical workspace & quick-notes baseline snapshots.
		if wsRaw, rerr := os.ReadFile(wsPath); rerr == nil && len(wsRaw) > 0 {
			if _, canonBytes, _, cerr := syncproto.CanonicalizeWorkspace(wsRaw); cerr == nil {
				_, _ = encRemote.PutImmutable(ctx, fmt.Sprintf("v1/%d/snapshots/initial.json", epoch), canonBytes)
			}
		}
		if qnRaw, rerr := os.ReadFile(qnPath); rerr == nil && len(qnRaw) > 0 {
			if _, canonBytes, _, cerr := syncproto.CanonicalizeQuickNotes(qnRaw); cerr == nil {
				_, _ = encRemote.PutImmutable(ctx, fmt.Sprintf("v1/%d/snapshots/initial-quicknotes.json", epoch), canonBytes)
			}
		}
	} else {
		repoID = pp.manifest.RepoID
		epoch = pp.manifest.Epoch
		kr = pp.keyRing
		encRemote = NewEncryptedRemote(tel, kr)

		// Re-verify remote vector did not drift since preview!
		curVec := map[string]uint64{}
		heads, _ := encRemote.List(ctx, fmt.Sprintf("v1/%d/heads/", epoch))
		for _, h := range heads {
			if hb, _, gerr := encRemote.Get(ctx, h.Path); gerr == nil {
				var head Head
				if json.Unmarshal(hb, &head) == nil {
					curVec[head.DeviceID] = uint64(head.Seq)
				}
			}
		}
		if !maps.Equal(curVec, pp.preview.RemoteVector) {
			return ConnectResult{}, ErrPreviewStale
		}

		// Apply initial baseline snapshot if local workspace is empty or strategy is replace_local.
		if curLocalDigest == "empty" || strategy == "replace_local" {
			if snapBytes, _, serr := encRemote.Get(ctx, fmt.Sprintf("v1/%d/snapshots/initial.json", epoch)); serr == nil {
				var canon map[string]any
				if json.Unmarshal(snapBytes, &canon) == nil {
					localRaw, _ := os.ReadFile(wsPath)
					if applied, aerr := syncproto.ApplyCanonicalWorkspace(canon, localRaw, m.forSwift); aerr == nil {
						_ = os.MkdirAll(filepath.Dir(wsPath), 0o755)
						_ = os.WriteFile(wsPath, applied, 0o644)
					}
				}
			}
			if qnSnap, _, qerr := encRemote.Get(ctx, fmt.Sprintf("v1/%d/snapshots/initial-quicknotes.json", epoch)); qerr == nil {
				var canon map[string]any
				if json.Unmarshal(qnSnap, &canon) == nil {
					if applied, aerr := syncproto.ApplyCanonicalQuickNotes(canon, m.forSwift); aerr == nil {
						_ = os.MkdirAll(filepath.Dir(qnPath), 0o755)
						_ = os.WriteFile(qnPath, applied, 0o644)
					}
				}
			}
		}
	}

	devID := "dev-" + strings.ToLower(quota.NewUUID())[:8]
	devName := strings.TrimSpace(pp.input.DeviceName)
	if devName == "" {
		if h, err := os.Hostname(); err == nil && h != "" {
			devName = h
		} else {
			devName = devID
		}
	}
	cfg := PersistedSyncConfig{
		Enabled:               true,
		Provider:              pp.input.Provider,
		BaseURL:               pp.input.BaseURL,
		Username:              pp.input.Username,
		RemoteDir:             pp.input.RemoteDir,
		FolderPath:            pp.input.FolderPath,
		DeviceID:              devID,
		DeviceName:            devName,
		RepoID:                repoID,
		Epoch:                 epoch,
		Paused:                false,
		AutoSync:              autoSync,
		DisableConditionalPut: !pp.preview.Probe.SupportsConditionalWrite && pp.input.Provider == "webdav",
	}

	if err := m.saveConfigAndBind(cfg, pp.input.Passphrase, pp.input.Password, pp.input.RecoveryKey, tel, tel, kr, encRemote); err != nil {
		return ConnectResult{}, err
	}
	// If initializing a new repo with existing local library data, commit the initial atomic library baseline.
	if pp.preview.Mode == "init_empty" {
		_, _ = m.ScanLibraryChanges(true)
	} else if curLocalDigest == "empty" || strategy == "replace_local" {
		// Prefer restoring from the latest verified sharded snapshot (with fallback) if present!
		m.mu.Lock()
		eng := m.eng
		m.mu.Unlock()
		if eng != nil {
			if snapMan, _, _, serr := eng.RestoreFromSnapshotPreservingOfflineOps(ctx, nil); serr == nil {
				m.mu.Lock()
				m.activeSnapshotID = snapMan.SnapshotID
				m.lastSnapshotAtMs = snapMan.CreatedAtMs
				m.mu.Unlock()
			}
		}
	}
	// Run initial sync so init_empty uploads initial library & joining device pulls peer changes.
	_, _ = m.RunSync(ctx)
	return ConnectResult{
		Status:      m.Status(),
		RecoveryKey: recoveryKey,
		BackupPath:  backupPath,
	}, nil
}

func pruneOldRollbacks(rbDir string, keep int) {
	entries, err := os.ReadDir(rbDir)
	if err != nil || len(entries) <= keep {
		return
	}
	type item struct {
		path  string
		mtime int64
	}
	var items []item
	for _, e := range entries {
		info, err := e.Info()
		if err != nil {
			continue
		}
		items = append(items, item{path: filepath.Join(rbDir, e.Name()), mtime: info.ModTime().UnixNano()})
	}
	sort.Slice(items, func(i, j int) bool { return items[i].mtime > items[j].mtime })
	for i := keep; i < len(items); i++ {
		_ = os.RemoveAll(items[i].path)
	}
}
