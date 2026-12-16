package syncipc

import (
	"context"
	"encoding/json"
	"time"
)

func (s *helperSession) handleSyncDevices(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	devs, err := mgr.Devices()
	if err != nil {
		return errResp(req.ID, "DEVICES_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{"devices": devs})
}

func (s *helperSession) handleSyncHistory(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Limit int `json:"limit"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	rows, err := mgr.History(p.Limit)
	if err != nil {
		return errResp(req.ID, "HISTORY_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{"history": rows})
}

func (s *helperSession) handleSyncRecoveryDrill(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Passphrase  string `json:"passphrase"`
		RecoveryKey string `json:"recoveryKey"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	res, err := mgr.RunRecoveryDrill(ctx, p.Passphrase, p.RecoveryKey)
	if err != nil {
		return errResp(req.ID, "RECOVERY_DRILL_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{"drill": res})
}

func (s *helperSession) handleSyncSnapshot(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	man, err := mgr.CreateSnapshot(ctx)
	if err != nil {
		return errResp(req.ID, "SNAPSHOT_ERROR", err.Error())
	}
	return okResp(req.ID, map[string]any{"snapshot": man, "status": mgr.Status()})
}

func (s *helperSession) handleSyncRebuildEpoch(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Passphrase string `json:"passphrase"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	res, err := mgr.RebuildRemoteEpoch(ctx, p.Passphrase)
	if err != nil {
		return errResp(req.ID, "REBUILD_EPOCH_ERROR", err.Error())
	}
	return okResp(req.ID, res)
}

func (s *helperSession) handleSyncRejoinEpoch(req Request) Response {
	mgr, errR := s.requireMgr(req.ID)
	if errR != nil {
		return *errR
	}
	var p struct {
		Passphrase         string `json:"passphrase"`
		RecoveryKey        string `json:"recoveryKey"`
		LocalWorkspaceJSON string `json:"localWorkspaceJson"`
	}
	_ = json.Unmarshal(req.Payload, &p)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	replayed, st, err := mgr.RejoinNewEpoch(ctx, p.Passphrase, p.RecoveryKey)
	if err != nil {
		return errResp(req.ID, "REJOIN_EPOCH_ERROR", err.Error())
	}
	out := map[string]any{
		"replayedOfflineOps": replayed,
		"status":             st,
	}
	if wsOut, err := s.readMirrorForSwift(p.LocalWorkspaceJSON); err == nil && wsOut != "" {
		out["workspaceJson"] = wsOut
	}
	if qnOut, err := s.readQuickNotesMirrorForSwift(); err == nil && qnOut != "" {
		out["quickNotesJson"] = qnOut
	}
	return okResp(req.ID, out)
}
