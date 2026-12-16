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

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

func (m *Manager) buildRawRemote(in ConnectInput, disableCond bool) (RemoteStore, error) {
	switch in.Provider {
	case "folder":
		return NewFolderRemote(in.FolderPath, m.dataDir)
	case "webdav":
		return NewWebDAVRemote(WebDAVConfig{
			BaseURL:               in.BaseURL,
			Username:              in.Username,
			Password:              in.Password,
			RemoteDir:             in.RemoteDir,
			DisableConditionalPut: disableCond,
		})
	default:
		return nil, fmt.Errorf("不支持的同步存储类型：%q（首批支持 webdav 与 folder）", in.Provider)
	}
}

func (m *Manager) TestConnection(ctx context.Context, in ConnectInput) (ProbeResult, error) {
	r, err := m.buildRawRemote(in, false)
	if err != nil {
		return ProbeResult{OK: false, Provider: in.Provider, Error: err.Error()}, err
	}
	return ProbeRemote(ctx, in.Provider, r), nil
}

func (m *Manager) localWorkspaceDigestAndCount() (string, int, int64, error) {
	wsPath := filepath.Join(m.dataDir, "workspace.json")
	raw, err := os.ReadFile(wsPath)
	if os.IsNotExist(err) {
		return "empty", 0, 0, nil
	}
	if err != nil {
		return "", 0, 0, err
	}
	_, _, sha, err := syncproto.CanonicalizeWorkspace(raw)
	if err != nil {
		return "", 0, 0, err
	}
	var ws quota.WorkspaceData
	_ = json.Unmarshal(raw, &ws)
	count := len(ws.Tasks)
	for _, g := range ws.Goals {
		if g.Workspace != nil {
			count += len(g.Workspace.Tasks)
		}
	}
	return sha, count, int64(len(raw)), nil
}

func (m *Manager) PreviewConnect(ctx context.Context, in ConnectInput) (ConnectPreview, error) {
	rawRemote, err := m.buildRawRemote(in, false)
	if err != nil {
		return ConnectPreview{}, err
	}
	probe := ProbeRemote(ctx, in.Provider, rawRemote)
	if !probe.OK {
		return ConnectPreview{Probe: probe}, errors.New(probe.Error)
	}
	if !probe.SupportsConditionalWrite && in.Provider == "webdav" {
		rawRemote, _ = m.buildRawRemote(in, true)
	}

	localDigest, localTasks, estBytes, err := m.localWorkspaceDigestAndCount()
	if err != nil {
		return ConnectPreview{}, err
	}
	strategy := in.Strategy
	if strategy != "replace_local" {
		strategy = "merge"
	}

	var manifest *RepositoryManifest
	var kr *KeyRing
	mode := "init_empty"
	remoteVec := map[string]uint64{}
	var repoID string
	var epoch int64 = 1

	manBytes, _, err := rawRemote.Get(ctx, "repository.json")
	if errors.Is(err, ErrNotFound) {
		// Check directory is empty before allowing init!
		existing, lerr := rawRemote.List(ctx, "")
		if lerr == nil && len(existing) > 0 {
			return ConnectPreview{}, ErrRemoteNotEmpty
		}
		if len(in.Passphrase) < 6 {
			return ConnectPreview{}, errors.New("新建同步仓库请设置至少 6 位加密口令")
		}
	} else if err != nil {
		return ConnectPreview{}, fmt.Errorf("检查远端 repository.json 失败：%w", err)
	} else {
		var parsed RepositoryManifest
		if err := json.Unmarshal(manBytes, &parsed); err != nil || parsed.RepoID == "" || parsed.Protocol == 0 {
			return ConnectPreview{}, ErrRemoteNotEmpty
		}
		if parsed.Protocol > ProtocolVersion {
			return ConnectPreview{}, ErrUpgradeRequired
		}
		if in.RecoveryKey != "" {
			kr, err = UnlockWithRecoveryKey(parsed, strings.TrimSpace(in.RecoveryKey))
		} else {
			kr, err = UnlockWithPassphrase(parsed, in.Passphrase)
		}
		if err != nil {
			return ConnectPreview{}, err
		}
		mode = "join_existing"
		manifest = &parsed
		repoID = parsed.RepoID
		epoch = parsed.Epoch
		enc := NewEncryptedRemote(rawRemote, kr)
		heads, _ := enc.List(ctx, fmt.Sprintf("v1/%d/heads/", epoch))
		for _, h := range heads {
			if hb, _, gerr := enc.Get(ctx, h.Path); gerr == nil {
				var head Head
				if json.Unmarshal(hb, &head) == nil {
					remoteVec[head.DeviceID] = uint64(head.Seq)
				}
			}
		}
	}

	prevID := "prev-" + strings.ToLower(quota.NewUUID())[:12]
	preview := ConnectPreview{
		PreviewID:        prevID,
		Mode:             mode,
		Provider:         in.Provider,
		RepoID:           repoID,
		Epoch:            epoch,
		Strategy:         strategy,
		LocalDigest:      localDigest,
		LocalTaskCount:   localTasks,
		RemoteVector:     remoteVec,
		EstimatedBytes:   estBytes,
		ScopeNotice:      M2ScopeNotice,
		EncryptionNotice: "默认启用客户端端到端加密（Argon2id + HKDF + AES-256-GCM），口令与恢复密钥仅保存在本机凭据库。",
		Probe:            probe,
	}

	m.mu.Lock()
	m.previews[prevID] = pendingPreview{
		input: in, preview: preview, rawRemote: rawRemote, manifest: manifest, keyRing: kr, createdAt: time.Now(),
	}
	m.mu.Unlock()
	return preview, nil
}
