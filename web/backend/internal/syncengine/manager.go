package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"time"
)

const (
	secretKeyPassphrase = "sync.passphrase"
	secretKeyPassword   = "sync.webdav.password"
	secretKeyRecovery   = "sync.recoveryKey"
)

type ManagerOptions struct {
	DataDir         string
	LibraryDir      string
	StateDir        string
	Secrets         SecretKV
	ForSwift        bool
	OnRemoteApplied func(scopes []string, ids []string)
}

type Manager struct {
	mu              sync.Mutex
	runMu           sync.Mutex
	dataDir         string
	libraryDir      string
	stateDir        string
	secrets         SecretKV
	forSwift        bool
	onRemoteApplied func(scopes []string, ids []string)

	cfg              PersistedSyncConfig
	eng              *Engine
	rawRemote        RemoteStore
	telemetry        *TelemetryRemote
	keyRing          *KeyRing
	repoManETag      string
	previews         map[string]pendingPreview
	running          bool
	lastCheckAtMs    int64
	lastSuccessAtMs  int64
	lastError        string
	lastErrCode      string
	consecutiveErrs  int
	backoffUntilMs   int64
	idleRounds       int
	activeSnapshotID string
	lastSnapshotAtMs int64
	pendingVerify    bool
	debounceTimer    *time.Timer
	stopCh           chan struct{}
}

func NewManager(opts ManagerOptions) (*Manager, error) {
	if opts.DataDir == "" || opts.StateDir == "" {
		return nil, errors.New("syncengine.NewManager: dataDir and stateDir are required")
	}
	libDir := opts.LibraryDir
	if libDir == "" && !opts.ForSwift {
		libDir = filepath.Join(opts.DataDir, "library")
	}
	_ = os.MkdirAll(opts.StateDir, 0o755)
	m := &Manager{
		dataDir:         opts.DataDir,
		libraryDir:      libDir,
		stateDir:        opts.StateDir,
		secrets:         opts.Secrets,
		forSwift:        opts.ForSwift,
		onRemoteApplied: opts.OnRemoteApplied,
		previews:        map[string]pendingPreview{},
		stopCh:          make(chan struct{}),
	}
	_ = m.tryRestoreConfig()
	return m, nil
}

func (m *Manager) configPath() string { return filepath.Join(m.stateDir, "sync-config.json") }
func (m *Manager) stateDBPath() string { return filepath.Join(m.stateDir, "sync.sqlite") }

func (m *Manager) Close() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.debounceTimer != nil {
		m.debounceTimer.Stop()
	}
	select {
	case <-m.stopCh:
	default:
		close(m.stopCh)
	}
	if m.eng != nil {
		err := m.eng.Close()
		m.eng = nil
		return err
	}
	return nil
}

func (m *Manager) tryRestoreConfig() error {
	raw, err := os.ReadFile(m.configPath())
	if err != nil {
		return err
	}
	var cfg PersistedSyncConfig
	if err := json.Unmarshal(raw, &cfg); err != nil || !cfg.Enabled || cfg.RepoID == "" {
		return err
	}
	passphrase, password, recKey := "", "", ""
	if m.secrets != nil {
		passphrase, _ = m.secrets.Get(secretKeyPassphrase)
		password, _ = m.secrets.Get(secretKeyPassword)
		recKey, _ = m.secrets.Get(secretKeyRecovery)
	}
	rawRemote, err := m.buildRawRemote(ConnectInput{
		Provider: cfg.Provider, BaseURL: cfg.BaseURL, Username: cfg.Username,
		Password: password, RemoteDir: cfg.RemoteDir, FolderPath: cfg.FolderPath,
	}, cfg.DisableConditionalPut)
	if err != nil {
		m.cfg = cfg
		m.lastError = err.Error()
		return err
	}
	tel := NewTelemetryRemote(rawRemote)
	m.rawRemote = tel
	m.telemetry = tel
	var encRemote RemoteStore
	if manBytes, etag, gerr := tel.Get(context.Background(), "repository.json"); gerr == nil {
		var man RepositoryManifest
		if json.Unmarshal(manBytes, &man) == nil {
			m.repoManETag = etag
			if man.Protocol > ProtocolVersion {
				m.cfg = cfg
				m.recordError(ErrUpgradeRequired)
				return m.bindEngineLocked(cfg, nil)
			}
			if man.Epoch != cfg.Epoch {
				m.cfg = cfg
				m.recordError(ErrEpochChanged)
				return m.bindEngineLocked(cfg, nil)
			}
			var kr *KeyRing
			if recKey != "" {
				kr, _ = UnlockWithRecoveryKey(man, recKey)
			}
			if kr == nil && passphrase != "" {
				kr, _ = UnlockWithPassphrase(man, passphrase)
			}
			if kr != nil {
				m.keyRing = kr
				encRemote = NewEncryptedRemote(tel, kr)
			}
		}
	}
	if encRemote == nil {
		// Never attach unencrypted remote; bind engine with Remote=nil so offline ops queue locally until unlock succeeds.
		m.lastError = "等待联网并解锁远端仓库"
	}
	return m.bindEngineLocked(cfg, encRemote)
}

func (m *Manager) ensureEncryptedRemote(ctx context.Context) error {
	m.mu.Lock()
	eng := m.eng
	cfg := m.cfg
	rawRem := m.rawRemote
	m.mu.Unlock()
	if eng == nil {
		return ErrNotConnected
	}
	if eng.remote != nil && rawRem != nil {
		return nil
	}
	passphrase, password, recKey := "", "", ""
	if m.secrets != nil {
		passphrase, _ = m.secrets.Get(secretKeyPassphrase)
		password, _ = m.secrets.Get(secretKeyPassword)
		recKey, _ = m.secrets.Get(secretKeyRecovery)
	}
	builtRaw, err := m.buildRawRemote(ConnectInput{
		Provider: cfg.Provider, BaseURL: cfg.BaseURL, Username: cfg.Username,
		Password: password, RemoteDir: cfg.RemoteDir, FolderPath: cfg.FolderPath,
	}, cfg.DisableConditionalPut)
	if err != nil {
		return err
	}
	tel := NewTelemetryRemote(builtRaw)
	manBytes, etag, err := tel.Get(ctx, "repository.json")
	if err != nil {
		return err
	}
	var man RepositoryManifest
	if err := json.Unmarshal(manBytes, &man); err != nil {
		return err
	}
	if man.Protocol > ProtocolVersion {
		return ErrUpgradeRequired
	}
	if man.Epoch != cfg.Epoch {
		return ErrEpochChanged
	}
	var kr *KeyRing
	if recKey != "" {
		kr, _ = UnlockWithRecoveryKey(man, recKey)
	}
	if kr == nil {
		kr, err = UnlockWithPassphrase(man, passphrase)
		if err != nil {
			return err
		}
	}
	m.mu.Lock()
	m.rawRemote = tel
	m.telemetry = tel
	m.keyRing = kr
	m.repoManETag = etag
	if m.eng != nil {
		m.eng.remote = NewEncryptedRemote(tel, kr)
	}
	m.mu.Unlock()
	return nil
}

func (m *Manager) verifyRemoteManifest(ctx context.Context) error {
	m.mu.Lock()
	rawRem := m.rawRemote
	cfg := m.cfg
	prevETag := m.repoManETag
	m.mu.Unlock()
	if rawRem == nil {
		return nil
	}
	manBytes, etag, err := rawRem.GetIfChanged(ctx, "repository.json", prevETag)
	if errors.Is(err, ErrNotModified) {
		return nil
	}
	if err != nil {
		return err
	}
	var man RepositoryManifest
	if err := json.Unmarshal(manBytes, &man); err != nil {
		return err
	}
	if man.Protocol > ProtocolVersion {
		return ErrUpgradeRequired
	}
	if man.RepoID != cfg.RepoID {
		return ErrRemoteNotEmpty
	}
	if man.Epoch != cfg.Epoch {
		return ErrEpochChanged
	}
	m.mu.Lock()
	m.repoManETag = etag
	m.mu.Unlock()
	return nil
}

func (m *Manager) saveConfigAndBind(cfg PersistedSyncConfig, passphrase, password, recKey string, rawRem RemoteStore, tel *TelemetryRemote, kr *KeyRing, encRemote RemoteStore) error {
	if m.secrets != nil {
		if passphrase != "" {
			if err := m.secrets.Set(secretKeyPassphrase, passphrase); err != nil {
				return err
			}
		}
		if password != "" {
			if err := m.secrets.Set(secretKeyPassword, password); err != nil {
				return err
			}
		}
		if recKey != "" {
			if err := m.secrets.Set(secretKeyRecovery, recKey); err != nil {
				return err
			}
		}
	}
	raw, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		return err
	}
	if err := os.WriteFile(m.configPath(), append(raw, '\n'), 0o600); err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.rawRemote = rawRem
	m.telemetry = tel
	m.keyRing = kr
	m.repoManETag = ""
	return m.bindEngineLocked(cfg, encRemote)
}

func (m *Manager) bindEngineLocked(cfg PersistedSyncConfig, remote RemoteStore) error {
	if m.eng != nil {
		_ = m.eng.Close()
		m.eng = nil
	}
	eng, err := NewEngine(EngineConfig{
		RepoID: cfg.RepoID, Epoch: cfg.Epoch, DeviceID: cfg.DeviceID,
		DataDir: m.dataDir, LibraryDir: m.libraryDir, StateDB: m.stateDBPath(), Remote: remote, ForSwift: m.forSwift,
	})
	if err != nil {
		return err
	}
	_ = eng.Recover()
	_ = eng.store.Maintain(cfg.RepoID)
	_, _ = eng.PruneObjectCache()
	m.cfg = cfg
	m.eng = eng
	if repo, rerr := eng.store.LoadRepo(eng.store.db, cfg.RepoID); rerr == nil {
		m.activeSnapshotID = repo.ActiveSnapshot
	}
	if m.lastErrCode != "UPGRADE_REQUIRED" && m.lastErrCode != "EPOCH_MISMATCH" {
		m.lastError = ""
		m.lastErrCode = ""
	}
	return nil
}
