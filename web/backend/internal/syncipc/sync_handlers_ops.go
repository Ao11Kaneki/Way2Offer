package syncipc

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"time"

	"way2offer-web/internal/syncengine"
)

func (s *helperSession) handleSyncPreview(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Input          syncengine.ConnectInput `json:"input"`
		WorkspaceJSON  string                  `json:"workspaceJson"`
		QuickNotesJSON string                  `json:"quickNotesJson"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	if p.WorkspaceJSON != "" {
		_ = os.WriteFile(filepath.Join(s.mirrorDir, "workspace.json"), []byte(p.WorkspaceJSON), 0o600)
	}
	if p.QuickNotesJSON != "" {
		_ = os.WriteFile(filepath.Join(s.mirrorDir, "quick-notes.json"), []byte(p.QuickNotesJSON), 0o600)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	prev, err := mgr.PreviewConnect(ctx, p.Input)
	if err != nil {
		return errResp(req.ID, "PREVIEW_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{"preview": prev})
}

func (s *helperSession) handleSyncConnect(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Confirm            syncengine.ConnectConfirm `json:"confirm"`
		LocalWorkspaceJSON string                    `json:"localWorkspaceJson"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	res, err := mgr.Connect(ctx, p.Confirm)
	if err != nil {
		return errResp(req.ID, "CONNECT_ERROR", err.Error())
	}
	wsOut, _ := s.readMirrorForSwift(p.LocalWorkspaceJSON)
	qnOut, _ := s.readQuickNotesMirrorForSwift()
	return okResp(req.ID, map[string]any{
		"status":         res.Status,
		"recoveryKey":    res.RecoveryKey,
		"backupPath":     res.BackupPath,
		"workspaceJson":  wsOut,
		"quickNotesJson": qnOut,
	})
}

func (s *helperSession) handleSyncCommitIntent(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		WorkspaceJSON string               `json:"workspaceJson"`
		Op            syncengine.Operation `json:"op"`
		IncludeMirror bool                 `json:"includeMirror"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	if p.WorkspaceJSON != "" {
		wsPath := filepath.Join(s.mirrorDir, "workspace.json")
		if _, err := os.Stat(wsPath); os.IsNotExist(err) {
			_ = os.WriteFile(wsPath, []byte(p.WorkspaceJSON), 0o600)
		}
	}
	tx, err := mgr.CommitTaskIntent(p.Op)
	if err != nil {
		return errResp(req.ID, "COMMIT_ERROR", err.Error())
	}
	out := map[string]any{
		"txID":   tx.TxID,
		"seq":    tx.Seq,
		"status": mgr.Status(),
	}
	if p.IncludeMirror {
		if wsOut, rerr := s.readMirrorForSwift(p.WorkspaceJSON); rerr == nil && wsOut != "" {
			out["workspaceJson"] = wsOut
		}
	}
	return okResp(req.ID, out)
}

func (s *helperSession) handleSyncRun(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		LocalWorkspaceJSON string `json:"localWorkspaceJson"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	res, err := mgr.RunSync(ctx)
	if err != nil {
		return errResp(req.ID, "SYNC_RUN_ERROR", err.Error())
	}
	out := map[string]any{
		"pushedTxs":         res.PushedTxs,
		"pulledTxs":         res.PulledTxs,
		"pendingBlocked":    res.PendingBlocked,
		"changed":           res.PulledTxs > 0,
		"workspaceChanged":  res.WorkspaceChanged,
		"quickNotesChanged": res.QuickNotesChanged,
		"libraryChanged":    res.LibraryChanged,
		"interviewChanged":  res.InterviewChanged,
		"objectsUploaded":   res.ObjectsUploaded,
		"objectsDownloaded": res.ObjectsDownloaded,
		"status":            mgr.Status(),
	}
	if res.PulledTxs > 0 {
		if res.WorkspaceChanged {
			wsOut, rerr := s.readMirrorForSwift(p.LocalWorkspaceJSON)
			if rerr != nil {
				return classifyErr(req.ID, rerr)
			}
			out["workspaceJson"] = wsOut
		}
		if res.QuickNotesChanged {
			if qnOut, qerr := s.readQuickNotesMirrorForSwift(); qerr == nil {
				out["quickNotesJson"] = qnOut
			}
		}
	}
	return okResp(req.ID, out)
}

func (s *helperSession) handleSyncControl(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	switch req.Method {
	case "sync_status":
		return okResp(req.ID, map[string]any{"status": mgr.Status()})
	case "sync_pause":
		if err := mgr.Pause(); err != nil {
			return errResp(req.ID, "CONTROL_ERROR", err.Error())
		}
		return okResp(req.ID, map[string]any{"status": mgr.Status()})
	case "sync_resume":
		if err := mgr.Resume(); err != nil {
			return errResp(req.ID, "CONTROL_ERROR", err.Error())
		}
		return okResp(req.ID, map[string]any{"status": mgr.Status()})
	case "sync_disconnect":
		pending, err := mgr.Disconnect()
		if err != nil {
			return errResp(req.ID, "CONTROL_ERROR", err.Error())
		}
		return okResp(req.ID, map[string]any{"pendingUnsent": pending, "status": mgr.Status()})
	default:
		return errResp(req.ID, "UNKNOWN_METHOD", req.Method)
	}
}
