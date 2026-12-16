package syncipc

import (
	"encoding/json"
	"os"
	"path/filepath"

	"way2offer-web/internal/syncengine"
)

func (s *helperSession) handleSyncDiffWorkspace(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		BeforeWorkspaceJSON string `json:"beforeWorkspaceJson"`
		WorkspaceJSON       string `json:"workspaceJson"`
		TimeZone            string `json:"timeZone"`
		IncludeMirror       bool   `json:"includeMirror"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.WorkspaceJSON == "" {
		return errResp(req.ID, "INVALID_PAYLOAD", "workspaceJson is required")
	}
	wsPath := filepath.Join(s.mirrorDir, "workspace.json")
	if _, err := os.Stat(wsPath); os.IsNotExist(err) {
		_ = os.WriteFile(wsPath, []byte(p.WorkspaceJSON), 0o600)
	}
	tx, committed, err := mgr.CommitWorkspaceDiffWithBefore([]byte(p.BeforeWorkspaceJSON), []byte(p.WorkspaceJSON), p.TimeZone)
	if err != nil {
		return errResp(req.ID, "DIFF_WORKSPACE_ERROR", err.Error())
	}
	out := map[string]any{
		"committed": committed,
		"txID":      tx.TxID,
		"status":    mgr.Status(),
	}
	if p.IncludeMirror {
		if wsOut, rerr := s.readMirrorForSwift(p.WorkspaceJSON); rerr == nil && wsOut != "" {
			out["workspaceJson"] = wsOut
		}
	}
	return okResp(req.ID, out)
}

func (s *helperSession) handleSyncDiffQuickNotes(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		BeforeQuickNotesJSON string `json:"beforeQuickNotesJson"`
		QuickNotesJSON       string `json:"quickNotesJson"`
		IncludeMirror        bool   `json:"includeMirror"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.QuickNotesJSON == "" {
		return errResp(req.ID, "INVALID_PAYLOAD", "quickNotesJson is required")
	}
	tx, committed, err := mgr.CommitQuickNotesDiffWithBefore([]byte(p.BeforeQuickNotesJSON), []byte(p.QuickNotesJSON))
	if err != nil {
		return errResp(req.ID, "DIFF_QUICKNOTES_ERROR", err.Error())
	}
	out := map[string]any{
		"committed": committed,
		"txID":      tx.TxID,
		"status":    mgr.Status(),
	}
	if p.IncludeMirror {
		if qnOut, rerr := s.readQuickNotesMirrorForSwift(); rerr == nil && qnOut != "" {
			out["quickNotesJson"] = qnOut
		}
	}
	return okResp(req.ID, out)
}

func (s *helperSession) handleSyncConflicts(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	rows, err := mgr.Conflicts()
	if err != nil {
		return errResp(req.ID, "CONFLICTS_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{"conflicts": rows})
}

func (s *helperSession) handleSyncResolveConflict(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Resolve            syncengine.ConflictResolveInput `json:"resolve"`
		LocalWorkspaceJSON string                          `json:"localWorkspaceJson"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil {
		return errResp(req.ID, "INVALID_PAYLOAD", err.Error())
	}
	if err := mgr.ResolveConflict(p.Resolve); err != nil {
		return errResp(req.ID, "RESOLVE_CONFLICT_ERROR", err.Error())
	}
	out := map[string]any{"status": mgr.Status()}
	if wsOut, err := s.readMirrorForSwift(p.LocalWorkspaceJSON); err == nil && wsOut != "" {
		out["workspaceJson"] = wsOut
	}
	if qnOut, err := s.readQuickNotesMirrorForSwift(); err == nil && qnOut != "" {
		out["quickNotesJson"] = qnOut
	}
	return okResp(req.ID, out)
}

func (s *helperSession) handleSyncScanLibrary(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		AllowMassDelete bool `json:"allowMassDelete"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	committed, err := mgr.ScanLibraryChanges(p.AllowMassDelete)
	if err != nil {
		return errResp(req.ID, "SCAN_LIBRARY_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{
		"committed": committed,
		"status":    mgr.Status(),
	})
}
