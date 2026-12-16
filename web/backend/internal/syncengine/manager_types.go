package syncengine

import (
	"errors"
	"time"
)

var (
	ErrPreviewStale        = errors.New("sync preview expired or baseline changed; please preview again")
	ErrRemoteNotEmpty      = errors.New("remote directory is not empty and has no valid repository.json; choose an empty subfolder")
	ErrNotConnected        = errors.New("sync is not connected")
	ErrSyncPaused          = errors.New("sync is paused")
)

const ReleaseScopeNotice = "全业务端到端加密增量同步（待办/目标/历史/便签/资料库/面试）· 支持 WebDAV 与本地同步文件夹"
const M5ScopeNotice = ReleaseScopeNotice
const M4ScopeNotice = ReleaseScopeNotice
const M3ScopeNotice = ReleaseScopeNotice
const M2ScopeNotice = ReleaseScopeNotice

type SecretKV interface {
	Get(key string) (string, error)
	Set(key, val string) error
	Delete(key string) error
}

type ConnectInput struct {
	Provider    string `json:"provider"` // "webdav" | "folder"
	BaseURL     string `json:"baseURL,omitempty"`
	Username    string `json:"username,omitempty"`
	Password    string `json:"password,omitempty"`
	RemoteDir   string `json:"remoteDir,omitempty"`
	FolderPath  string `json:"folderPath,omitempty"`
	Passphrase  string `json:"passphrase,omitempty"`
	RecoveryKey string `json:"recoveryKey,omitempty"`
	DeviceName  string `json:"deviceName,omitempty"`
	Strategy    string `json:"strategy,omitempty"` // "merge" | "replace_local"
}

type ConnectPreview struct {
	PreviewID        string            `json:"previewID"`
	Mode             string            `json:"mode"` // "init_empty" | "join_existing"
	Provider         string            `json:"provider"`
	RepoID           string            `json:"repoID,omitempty"`
	Epoch            int64             `json:"epoch"`
	Strategy         string            `json:"strategy"`
	LocalDigest      string            `json:"localDigest"`
	LocalTaskCount   int               `json:"localTaskCount"`
	RemoteVector     map[string]uint64 `json:"remoteVector"`
	EstimatedBytes   int64             `json:"estimatedBytes"`
	ScopeNotice      string            `json:"scopeNotice"`
	EncryptionNotice string            `json:"encryptionNotice"`
	Probe            ProbeResult       `json:"probe"`
}

type ConnectConfirm struct {
	PreviewID string `json:"previewID"`
	Strategy  string `json:"strategy,omitempty"`
	AutoSync  *bool  `json:"autoSync,omitempty"`
}

type ConnectResult struct {
	Status      SyncStatus `json:"status"`
	RecoveryKey string     `json:"recoveryKey,omitempty"` // Returned ONCE on init_empty
	BackupPath  string     `json:"backupPath,omitempty"`
}

type PersistedSyncConfig struct {
	Enabled               bool   `json:"enabled"`
	Provider              string `json:"provider"`
	BaseURL               string `json:"baseURL,omitempty"`
	Username              string `json:"username,omitempty"`
	RemoteDir             string `json:"remoteDir,omitempty"`
	FolderPath            string `json:"folderPath,omitempty"`
	DeviceID              string `json:"deviceID"`
	DeviceName            string `json:"deviceName"`
	RepoID                string `json:"repoID"`
	Epoch                 int64  `json:"epoch"`
	Paused                bool   `json:"paused"`
	AutoSync              bool   `json:"autoSync"`
	DisableConditionalPut bool   `json:"disableConditionalPut,omitempty"`
}

type SyncStatus struct {
	State           string   `json:"state"`
	Enabled         bool     `json:"enabled"`
	Paused          bool     `json:"paused"`
	AutoSync        bool     `json:"autoSync"`
	Provider        string   `json:"provider,omitempty"`
	RemoteSummary   string   `json:"remoteSummary,omitempty"`
	RepoID          string   `json:"repoID,omitempty"`
	Epoch           int64    `json:"epoch,omitempty"`
	DeviceID        string   `json:"deviceID,omitempty"`
	DeviceName      string   `json:"deviceName,omitempty"`
	HasPassword     bool     `json:"hasPassword"`
	HasPassphrase   bool     `json:"hasPassphrase"`
	LastCheckAtMs       int64  `json:"lastCheckAtMs,omitempty"`
	LastSuccessAtMs     int64  `json:"lastSuccessAtMs,omitempty"`
	PendingCount        int    `json:"pendingCount"`
	ConflictCount       int    `json:"conflictCount"`
	PendingVerification bool   `json:"pendingVerification"`
	DegradedMode        string `json:"degradedMode,omitempty"`
	BackoffUntilMs      int64  `json:"backoffUntilMs,omitempty"`
	ActiveSnapshotID    string `json:"activeSnapshotID,omitempty"`
	LastSnapshotAtMs    int64  `json:"lastSnapshotAtMs,omitempty"`
	ErrorCode           string `json:"errorCode,omitempty"`
	LastError           string `json:"lastError,omitempty"`
	ScopeNotice         string `json:"scopeNotice"`
}

type DeviceInfo struct {
	DeviceID   string `json:"deviceID"`
	IsSelf     bool   `json:"isSelf"`
	AppliedSeq uint64 `json:"appliedSeq"`
	SeenHead   uint64 `json:"seenHead"`
}

type pendingPreview struct {
	input       ConnectInput
	preview     ConnectPreview
	rawRemote   RemoteStore
	manifest    *RepositoryManifest
	keyRing     *KeyRing
	createdAt   time.Time
}
