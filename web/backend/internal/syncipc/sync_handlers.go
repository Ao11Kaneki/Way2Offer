package syncipc

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
	"time"

	"way2offer-web/internal/syncengine"
	"way2offer-web/internal/syncproto"
)

type memorySecretKV struct {
	mu sync.Mutex
	m  map[string]string
}

func newMemorySecretKV() *memorySecretKV { return &memorySecretKV{m: map[string]string{}} }
func (s *memorySecretKV) Get(k string) (string, error) {
	s.mu.Lock(); defer s.mu.Unlock(); return s.m[k], nil
}
func (s *memorySecretKV) Set(k, v string) error {
	s.mu.Lock(); defer s.mu.Unlock(); s.m[k] = v; return nil
}
func (s *memorySecretKV) Delete(k string) error {
	s.mu.Lock(); defer s.mu.Unlock(); delete(s.m, k); return nil
}

type helperSession struct {
	mu        sync.Mutex
	mgr       *syncengine.Manager
	stateDir  string
	mirrorDir string
	secrets   *memorySecretKV
}

func (s *helperSession) close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.mgr != nil {
		_ = s.mgr.Close()
		s.mgr = nil
	}
}

func (s *helperSession) handleSyncInit(req Request) Response {
	var p struct {
		StateDir       string `json:"stateDir"`
		LibraryDir     string `json:"libraryDir"`
		WorkspaceJSON  string `json:"workspaceJson"`
		QuickNotesJSON string `json:"quickNotesJson"`
		Passphrase     string `json:"passphrase"`
		Password       string `json:"password"`
		RecoveryKey    string `json:"recoveryKey"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.StateDir == "" {
		return errResp(req.ID, "INVALID_PAYLOAD", "stateDir is required")
	}
	mirrorDir := filepath.Join(p.StateDir, "mirror")
	if err := os.MkdirAll(mirrorDir, 0o755); err != nil {
		return errResp(req.ID, "IO_ERROR", err.Error())
	}
	if p.WorkspaceJSON != "" {
		wsPath := filepath.Join(mirrorDir, "workspace.json")
		if _, err := os.Stat(wsPath); os.IsNotExist(err) {
			if err := os.WriteFile(wsPath, []byte(p.WorkspaceJSON), 0o600); err != nil {
				return errResp(req.ID, "IO_ERROR", err.Error())
			}
		}
	}
	if p.QuickNotesJSON != "" {
		qnPath := filepath.Join(mirrorDir, "quick-notes.json")
		if _, err := os.Stat(qnPath); os.IsNotExist(err) {
			_ = os.WriteFile(qnPath, []byte(p.QuickNotesJSON), 0o600)
		}
	}
	sec := newMemorySecretKV()
	if p.Passphrase != "" {
		_ = sec.Set("sync.passphrase", p.Passphrase)
	}
	if p.Password != "" {
		_ = sec.Set("sync.webdav.password", p.Password)
	}
	if p.RecoveryKey != "" {
		_ = sec.Set("sync.recoveryKey", p.RecoveryKey)
	}
	mgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir:    mirrorDir,
		LibraryDir: p.LibraryDir,
		StateDir:   p.StateDir,
		Secrets:    sec,
		ForSwift:   true,
	})
	if err != nil {
		return errResp(req.ID, "INIT_ERROR", err.Error())
	}
	s.mu.Lock()
	if s.mgr != nil {
		_ = s.mgr.Close()
	}
	s.mgr = mgr
	s.stateDir = p.StateDir
	s.mirrorDir = mirrorDir
	s.secrets = sec
	s.mu.Unlock()
	return okResp(req.ID, map[string]any{"status": mgr.Status()})
}

func (s *helperSession) requireMgr(id string) (*syncengine.Manager, *Response) {
	s.mu.Lock()
	mgr := s.mgr
	s.mu.Unlock()
	if mgr == nil {
		r := errResp(id, "NOT_INITIALIZED", "call sync_init first")
		return nil, &r
	}
	return mgr, nil
}

func (s *helperSession) readMirrorForSwift(localWSJSON string) (string, error) {
	mirrorRaw, err := os.ReadFile(filepath.Join(s.mirrorDir, "workspace.json"))
	if err != nil {
		return "", err
	}
	canon, _, _, err := syncproto.CanonicalizeWorkspace(mirrorRaw)
	if err != nil {
		return "", err
	}
	out, err := syncproto.ApplyCanonicalWorkspace(canon, []byte(localWSJSON), true)
	if err != nil {
		return "", err
	}
	return string(out), nil
}

func (s *helperSession) readQuickNotesMirrorForSwift() (string, error) {
	raw, err := os.ReadFile(filepath.Join(s.mirrorDir, "quick-notes.json"))
	if err != nil {
		return "", err
	}
	canon, _, _, err := syncproto.CanonicalizeQuickNotes(raw)
	if err != nil {
		return "", err
	}
	out, err := syncproto.ApplyCanonicalQuickNotes(canon, true)
	if err != nil {
		return "", err
	}
	return string(out), nil
}

func (s *helperSession) handleSyncTest(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var in syncengine.ConnectInput
	if err := json.Unmarshal(req.Payload, &in); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	probe, _ := mgr.TestConnection(ctx, in)
	return okResp(req.ID, map[string]any{"probe": probe})
}
