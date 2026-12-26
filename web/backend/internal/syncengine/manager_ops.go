package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"time"
)

func (m *Manager) IsActive() bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.cfg.Enabled && m.eng != nil
}

func (m *Manager) CommitTaskIntent(op Operation) (Transaction, error) {
	m.mu.Lock()
	eng := m.eng
	auto := m.cfg.Enabled && !m.cfg.Paused && m.cfg.AutoSync
	m.mu.Unlock()
	if eng == nil {
		return Transaction{}, ErrNotConnected
	}
	tx, err := eng.CommitLocalOps([]Operation{op})
	if err != nil {
		return tx, err
	}
	if auto {
		m.scheduleDebouncedSync(1500 * time.Millisecond)
	}
	return tx, nil
}

func (m *Manager) CommitWorkspaceDiff(afterRaw []byte, tz string) (Transaction, bool, error) {
	return m.CommitWorkspaceDiffWithBefore(nil, afterRaw, tz)
}

func (m *Manager) CommitWorkspaceDiffWithBefore(beforeRaw, afterRaw []byte, tz string) (Transaction, bool, error) {
	m.mu.Lock()
	eng := m.eng
	auto := m.cfg.Enabled && !m.cfg.Paused && m.cfg.AutoSync
	m.mu.Unlock()
	if eng == nil {
		return Transaction{}, false, ErrNotConnected
	}
	tx, committed, err := eng.CommitWorkspaceDiffWithBefore(beforeRaw, afterRaw, tz)
	if err != nil || !committed {
		return tx, committed, err
	}
	if auto {
		m.scheduleDebouncedSync(1500 * time.Millisecond)
	}
	return tx, true, nil
}

func (m *Manager) CommitQuickNotesDiff(afterRaw []byte) (Transaction, bool, error) {
	return m.CommitQuickNotesDiffWithBefore(nil, afterRaw)
}

func (m *Manager) CommitQuickNotesDiffWithBefore(beforeRaw, afterRaw []byte) (Transaction, bool, error) {
	m.mu.Lock()
	eng := m.eng
	auto := m.cfg.Enabled && !m.cfg.Paused && m.cfg.AutoSync
	m.mu.Unlock()
	if eng == nil {
		return Transaction{}, false, ErrNotConnected
	}
	tx, committed, err := eng.CommitQuickNotesDiffWithBefore(beforeRaw, afterRaw)
	if err != nil || !committed {
		return tx, committed, err
	}
	if auto {
		m.scheduleDebouncedSync(1500 * time.Millisecond)
	}
	return tx, true, nil
}

func (m *Manager) ScanLibraryChanges(allowMassDelete bool) (bool, error) {
	m.mu.Lock()
	eng := m.eng
	auto := m.cfg.Enabled && !m.cfg.Paused && m.cfg.AutoSync
	unlocked := m.keyRing != nil && eng != nil && eng.remote != nil
	m.mu.Unlock()
	if eng == nil {
		return false, ErrNotConnected
	}
	if !unlocked {
		return false, nil
	}
	_, committed, err := eng.CommitLibraryScan(allowMassDelete)
	if err != nil {
		if errors.Is(err, ErrLibraryPendingVerification) {
			m.mu.Lock()
			m.pendingVerify = true
			m.mu.Unlock()
			return false, err
		}
		return false, err
	}
	m.mu.Lock()
	m.pendingVerify = false
	m.mu.Unlock()
	if committed && auto {
		m.scheduleDebouncedSync(1500 * time.Millisecond)
	}
	return committed, nil
}

func (m *Manager) scheduleDebouncedSync(delay time.Duration) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.debounceTimer != nil {
		m.debounceTimer.Stop()
	}
	m.debounceTimer = time.AfterFunc(delay, func() {
		ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
		defer cancel()
		_, _ = m.RunSync(ctx)
	})
}

func (m *Manager) isFatalErrCode(code string) bool {
	switch code {
	case "AUTH_REQUIRED", "UPGRADE_REQUIRED", "QUOTA_EXCEEDED", "EPOCH_MISMATCH", "FOLDER_UNAVAILABLE":
		return true
	default:
		return false
	}
}

func (m *Manager) nextSchedulerInterval(base time.Duration) time.Duration {
	if base <= 0 {
		base = 30 * time.Second
	}
	m.mu.Lock()
	idle := m.idleRounds
	backoffUntil := m.backoffUntilMs
	m.mu.Unlock()
	delay := base
	if idle >= 6 {
		delay = min(5*time.Minute, base*6)
	} else if idle >= 3 {
		delay = min(2*time.Minute, base*4)
	}
	if backoffUntil > 0 {
		if rem := time.Until(time.UnixMilli(backoffUntil)); rem > delay {
			delay = rem
		}
	}
	return delay
}

func (m *Manager) StartScheduler(interval time.Duration) {
	if interval <= 0 {
		interval = 30 * time.Second
	}
	go func() {
		for {
			wait := m.nextSchedulerInterval(interval)
			timer := time.NewTimer(wait)
			select {
			case <-m.stopCh:
				timer.Stop()
				return
			case <-timer.C:
				m.mu.Lock()
				nowMs := time.Now().UTC().UnixMilli()
				shouldRun := m.cfg.Enabled && !m.cfg.Paused && m.cfg.AutoSync && m.eng != nil &&
					!m.isFatalErrCode(m.lastErrCode) && nowMs >= m.backoffUntilMs
				m.mu.Unlock()
				if shouldRun {
					ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
					_, _ = m.RunSync(ctx)
					cancel()
				}
			}
		}
	}()
}

func (m *Manager) RunSync(ctx context.Context) (SyncResult, error) {
	m.runMu.Lock()
	defer m.runMu.Unlock()

	m.mu.Lock()
	if !m.cfg.Enabled || m.eng == nil {
		m.mu.Unlock()
		return SyncResult{}, ErrNotConnected
	}
	if m.cfg.Paused {
		m.mu.Unlock()
		return SyncResult{}, ErrSyncPaused
	}
	eng := m.eng
	repoID := m.cfg.RepoID
	devID := m.cfg.DeviceID
	tel := m.telemetry
	m.running = true
	start := time.Now()
	m.lastCheckAtMs = start.UTC().UnixMilli()
	m.mu.Unlock()

	var beforeStats RemoteStats
	if tel != nil {
		beforeStats = tel.Snapshot()
	}

	defer func() {
		m.mu.Lock()
		m.running = false
		m.mu.Unlock()
	}()

	recordHist := func(res SyncResult, err error) {
		var afterStats RemoteStats
		m.mu.Lock()
		curTel := m.telemetry
		errCode := m.lastErrCode
		m.mu.Unlock()
		if curTel != nil {
			afterStats = curTel.Snapshot()
		}
		h := SyncHistoryRow{
			RepoID:            repoID,
			TimestampMs:       start.UTC().UnixMilli(),
			DurationMs:        time.Since(start).Milliseconds(),
			PushedTxs:         res.PushedTxs,
			PulledTxs:         res.PulledTxs,
			ObjectsUploaded:   res.ObjectsUploaded,
			ObjectsDownloaded: res.ObjectsDownloaded,
			BytesUp:           max(0, afterStats.BytesUp-beforeStats.BytesUp),
			BytesDown:         max(0, afterStats.BytesDown-beforeStats.BytesDown),
			Requests:          max(0, afterStats.TotalRequests()-beforeStats.TotalRequests()),
			OK:                err == nil,
		}
		if err != nil {
			h.ErrorCode = errCode
			h.ErrorSummary = err.Error()
		}
		_ = eng.store.AppendSyncHistory(h)
	}

	if err := m.ensureEncryptedRemote(ctx); err != nil {
		m.recordError(err)
		recordHist(SyncResult{}, err)
		return SyncResult{}, err
	}
	if err := m.verifyRemoteManifest(ctx); err != nil {
		m.recordError(err)
		recordHist(SyncResult{}, err)
		return SyncResult{}, err
	}
	if err := eng.Recover(); err != nil {
		m.recordError(err)
		recordHist(SyncResult{}, err)
		return SyncResult{}, err
	}
	// When this device has not yet synced any library baseline, pull remote changes first so
	// a joining peer inherits the repo's authoritative bank instead of racing stale local backup data.
	var preRes SyncResult
	_, _, prevLibQ := eng.loadLibraryBaselineEntities()
	if prevLibQ == 0 {
		pr, perr := eng.PullWithChangeSummary(ctx)
		preRes = pr
		if perr != nil {
			if pr.PulledTxs > 0 || pr.ObjectsDownloaded > 0 {
				m.mu.Lock()
				m.consecutiveErrs = 0
				m.mu.Unlock()
			}
			m.recordError(perr)
			recordHist(pr, perr)
			if pr.PulledTxs > 0 {
				m.mu.Lock()
				cb := m.onRemoteApplied
				m.mu.Unlock()
				if cb != nil {
					cb([]string{"tasks", "history", "quick_notes", "library", "interview"}, nil)
				}
			}
			return pr, perr
		}
	}
	var libScanErr error
	if preRes.PendingBlocked == 0 {
		if _, _, scanErr := eng.CommitLibraryScan(false); scanErr != nil {
			if errors.Is(scanErr, ErrLibraryPendingVerification) {
				m.mu.Lock()
				m.pendingVerify = true
				m.mu.Unlock()
			} else if !errors.Is(scanErr, ErrLibraryLocked) {
				libScanErr = scanErr
				m.recordError(scanErr)
			}
		} else {
			m.mu.Lock()
			m.pendingVerify = false
			m.mu.Unlock()
		}
	}

	res, err := eng.SyncOnce(ctx)
	res.PulledTxs += preRes.PulledTxs
	res.ObjectsDownloaded += preRes.ObjectsDownloaded
	res.WorkspaceChanged = res.WorkspaceChanged || preRes.WorkspaceChanged
	res.QuickNotesChanged = res.QuickNotesChanged || preRes.QuickNotesChanged
	res.LibraryChanged = res.LibraryChanged || preRes.LibraryChanged
	res.InterviewChanged = res.InterviewChanged || preRes.InterviewChanged
	if err != nil {
		if res.PushedTxs > 0 || res.PulledTxs > 0 || res.ObjectsUploaded > 0 || res.ObjectsDownloaded > 0 {
			m.mu.Lock()
			m.consecutiveErrs = 0
			m.mu.Unlock()
		}
		m.recordError(err)
		recordHist(res, err)
		return res, err
	}
	pendingLeft := 0
	if items, perr := eng.store.ListUnpublishedOutbox(repoID, devID); perr == nil {
		pendingLeft = len(items)
	}
	m.mu.Lock()
	if pendingLeft == 0 && libScanErr == nil {
		m.lastError = ""
		m.lastErrCode = ""
	}
	if libScanErr == nil {
		m.consecutiveErrs = 0
		m.backoffUntilMs = 0
	}
	if res.PushedTxs == 0 && res.PulledTxs == 0 {
		m.idleRounds++
	} else {
		m.idleRounds = 0
	}
	m.lastSuccessAtMs = time.Now().UTC().UnixMilli()
	cb := m.onRemoteApplied
	m.mu.Unlock()

	recordHist(res, libScanErr)
	if res.PushedTxs > 0 || res.PulledTxs > 0 || res.ObjectsUploaded > 0 || res.ObjectsDownloaded > 0 {
		_, _ = eng.PruneObjectCache()
		_ = eng.store.Maintain(repoID)
	}

	if res.PulledTxs > 0 && cb != nil {
		var scopes []string
		if res.WorkspaceChanged {
			scopes = append(scopes, "tasks", "history")
		}
		if res.QuickNotesChanged {
			scopes = append(scopes, "quick_notes")
		}
		if res.LibraryChanged {
			scopes = append(scopes, "library")
		}
		if res.InterviewChanged {
			scopes = append(scopes, "interview")
		}
		if len(scopes) == 0 {
			scopes = []string{"tasks", "history", "quick_notes", "library", "interview"}
		}
		cb(scopes, nil)
	}
	return res, nil
}

func (m *Manager) recordError(err error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.lastError = err.Error()
	m.consecutiveErrs++
	now := time.Now().UTC()
	switch {
	case errors.Is(err, ErrUnauthorized), errors.Is(err, ErrWrongPassphrase):
		m.lastErrCode = "AUTH_REQUIRED"
		m.backoffUntilMs = 0
	case errors.Is(err, ErrUpgradeRequired):
		m.lastErrCode = "UPGRADE_REQUIRED"
		m.backoffUntilMs = 0
	case errors.Is(err, ErrQuotaExceeded):
		m.lastErrCode = "QUOTA_EXCEEDED"
		m.backoffUntilMs = 0
	case errors.Is(err, ErrEpochChanged):
		m.lastErrCode = "EPOCH_MISMATCH"
		m.backoffUntilMs = 0
	case errors.Is(err, ErrFolderUnavailable):
		m.lastErrCode = "FOLDER_UNAVAILABLE"
		m.backoffUntilMs = now.Add(30 * time.Second).UnixMilli()
	case errors.Is(err, ErrRateLimited):
		m.lastErrCode = "RATE_LIMITED"
		d := RetryAfterDuration(err)
		if d <= 0 {
			d = time.Duration(1<<min(m.consecutiveErrs, 5)) * 15 * time.Second
		}
		if d > 10*time.Minute {
			d = 10 * time.Minute
		}
		m.backoffUntilMs = now.Add(d).UnixMilli()
	default:
		m.lastErrCode = "TEMPORARY"
		d := time.Duration(1<<min(m.consecutiveErrs, 5)) * 5 * time.Second
		if d > 5*time.Minute {
			d = 5 * time.Minute
		}
		m.backoffUntilMs = now.Add(d).UnixMilli()
	}
}

func (m *Manager) History(limit int) ([]SyncHistoryRow, error) {
	m.mu.Lock()
	eng := m.eng
	repoID := m.cfg.RepoID
	m.mu.Unlock()
	if eng == nil {
		return []SyncHistoryRow{}, nil
	}
	return eng.store.ListSyncHistory(repoID, limit)
}

func (m *Manager) TelemetrySnapshot() RemoteStats {
	m.mu.Lock()
	tel := m.telemetry
	m.mu.Unlock()
	if tel == nil {
		return RemoteStats{}
	}
	return tel.Snapshot()
}

func (m *Manager) Pause() error { return m.setPaused(true) }
func (m *Manager) Resume() error { return m.setPaused(false) }

func (m *Manager) setPaused(paused bool) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if !m.cfg.Enabled {
		return ErrNotConnected
	}
	m.cfg.Paused = paused
	raw, _ := json.MarshalIndent(m.cfg, "", "  ")
	return os.WriteFile(m.configPath(), append(raw, '\n'), 0o600)
}

func (m *Manager) Disconnect() (int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	pending := 0
	if m.eng != nil {
		if items, err := m.eng.store.ListUnpublishedOutbox(m.cfg.RepoID, m.cfg.DeviceID); err == nil {
			pending = len(items)
		}
		_ = m.eng.Close()
		m.eng = nil
	}
	m.cfg = PersistedSyncConfig{}
	m.lastError = ""
	m.lastErrCode = ""
	_ = os.Remove(m.configPath())
	_ = os.Remove(m.stateDBPath())
	_ = os.Remove(m.stateDBPath() + "-wal")
	_ = os.Remove(m.stateDBPath() + "-shm")
	_ = os.RemoveAll(filepath.Join(m.stateDir, "object-cache"))
	_ = os.RemoveAll(filepath.Join(m.stateDir, "pack-cache"))
	if m.secrets != nil {
		_ = m.secrets.Delete(secretKeyPassphrase)
		_ = m.secrets.Delete(secretKeyPassword)
		_ = m.secrets.Delete(secretKeyRecovery)
	}
	return pending, nil
}

func (m *Manager) Status() SyncStatus {
	m.mu.Lock()
	defer m.mu.Unlock()
	st := SyncStatus{
		Enabled:             m.cfg.Enabled,
		Paused:              m.cfg.Paused,
		AutoSync:            m.cfg.AutoSync,
		Provider:            m.cfg.Provider,
		RepoID:              m.cfg.RepoID,
		Epoch:               m.cfg.Epoch,
		DeviceID:            m.cfg.DeviceID,
		DeviceName:          m.cfg.DeviceName,
		LastCheckAtMs:       m.lastCheckAtMs,
		LastSuccessAtMs:     m.lastSuccessAtMs,
		PendingVerification: m.pendingVerify,
		BackoffUntilMs:      m.backoffUntilMs,
		ActiveSnapshotID:    m.activeSnapshotID,
		LastSnapshotAtMs:    m.lastSnapshotAtMs,
		ErrorCode:           m.lastErrCode,
		LastError:           m.lastError,
		ScopeNotice:         ReleaseScopeNotice,
	}
	if m.cfg.DisableConditionalPut && m.cfg.Provider == "webdav" {
		st.DegradedMode = "WebDAV 服务器不支持条件写入（If-Match），已降级为无条件写入模式"
	}
	if m.cfg.Provider == "webdav" {
		st.RemoteSummary = m.cfg.BaseURL + m.cfg.RemoteDir
	} else if m.cfg.Provider == "folder" {
		st.RemoteSummary = m.cfg.FolderPath
	}
	if m.secrets != nil {
		if v, _ := m.secrets.Get(secretKeyPassword); v != "" {
			st.HasPassword = true
		}
		if v, _ := m.secrets.Get(secretKeyPassphrase); v != "" {
			st.HasPassphrase = true
		}
	}
	if !m.cfg.Enabled || m.eng == nil {
		st.State = "disconnected"
		return st
	}
	if items, err := m.eng.store.ListUnpublishedOutbox(m.cfg.RepoID, m.cfg.DeviceID); err == nil {
		st.PendingCount = len(items)
	}
	if cs, err := m.eng.store.ListConflicts(m.cfg.RepoID, true); err == nil {
		st.ConflictCount = len(cs)
	}
	switch {
	case m.cfg.Paused:
		st.State = "paused"
	case m.running:
		st.State = "checking"
	case m.lastErrCode == "AUTH_REQUIRED":
		st.State = "auth_required"
	case m.lastErrCode == "UPGRADE_REQUIRED":
		st.State = "upgrade_required"
	case m.lastErrCode == "EPOCH_MISMATCH":
		st.State = "epoch_mismatch"
	case m.lastErrCode == "QUOTA_EXCEEDED":
		st.State = "quota_exceeded"
	case st.ConflictCount > 0:
		st.State = "conflict"
	case m.pendingVerify:
		st.State = "pending_verification"
	case st.PendingCount > 0:
		st.State = "offline_pending"
	case m.lastError != "":
		st.State = "offline_pending"
	default:
		st.State = "synced"
	}
	return st
}

func (m *Manager) Devices() ([]DeviceInfo, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.eng == nil {
		return []DeviceInfo{}, nil
	}
	repo, err := m.eng.store.LoadRepo(m.eng.store.db, m.cfg.RepoID)
	if err != nil {
		return nil, err
	}
	peers, err := m.eng.store.ListPeers(m.eng.store.db, m.cfg.RepoID)
	if err != nil {
		return nil, err
	}
	out := []DeviceInfo{{DeviceID: m.cfg.DeviceID, IsSelf: true, AppliedSeq: repo.NextSeq - 1, SeenHead: repo.NextSeq - 1}}
	for _, p := range peers {
		out = append(out, DeviceInfo{DeviceID: p.DeviceID, AppliedSeq: p.AppliedSeq, SeenHead: p.SeenHead})
	}
	return out, nil
}

func (m *Manager) Conflicts() ([]ConflictRow, error) {
	m.mu.Lock()
	eng := m.eng
	m.mu.Unlock()
	if eng == nil {
		return []ConflictRow{}, nil
	}
	return eng.Conflicts(true)
}

func (m *Manager) ResolveProgressConflict(goalID, taskID, day, tz string, chosenValue int, opID string) error {
	m.mu.Lock()
	eng := m.eng
	m.mu.Unlock()
	if eng == nil {
		return ErrNotConnected
	}
	_, err := eng.ResolveProgressConflict(goalID, taskID, day, tz, chosenValue, opID)
	return err
}

func (m *Manager) ResolveConflict(req ConflictResolveInput) error {
	m.mu.Lock()
	eng := m.eng
	auto := m.cfg.Enabled && !m.cfg.Paused && m.cfg.AutoSync
	m.mu.Unlock()
	if eng == nil {
		return ErrNotConnected
	}
	if _, err := eng.ResolveConflict(req); err != nil {
		return err
	}
	if auto {
		m.scheduleDebouncedSync(1000 * time.Millisecond)
	}
	return nil
}
