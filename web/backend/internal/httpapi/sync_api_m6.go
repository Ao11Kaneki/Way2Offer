package httpapi

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"
	"time"
)

func (s *Server) handleSyncHistory(w http.ResponseWriter, r *http.Request) {
	limit := 50
	if raw := r.URL.Query().Get("limit"); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			limit = n
		}
	}
	rows, err := s.syncMgr.History(limit)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"history": rows})
}

func (s *Server) handleSyncRecoveryDrill(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Passphrase  string `json:"passphrase"`
		RecoveryKey string `json:"recoveryKey"`
	}
	_ = decodeBodyOptional(r, &req)
	ctx, cancel := context.WithTimeout(r.Context(), 60*time.Second)
	defer cancel()
	res, err := s.syncMgr.RunRecoveryDrill(ctx, req.Passphrase, req.RecoveryKey)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"drill": res})
}

func (s *Server) handleSyncSnapshot(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 60*time.Second)
	defer cancel()
	man, err := s.syncMgr.CreateSnapshot(ctx)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"snapshot": man, "status": s.syncMgr.Status()})
}

func (s *Server) handleSyncRebuildEpoch(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Passphrase string `json:"passphrase"`
	}
	_ = decodeBodyOptional(r, &req)
	ctx, cancel := context.WithTimeout(r.Context(), 60*time.Second)
	defer cancel()
	res, err := s.syncMgr.RebuildRemoteEpoch(ctx, req.Passphrase)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleSyncRejoinEpoch(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Passphrase  string `json:"passphrase"`
		RecoveryKey string `json:"recoveryKey"`
	}
	_ = decodeBodyOptional(r, &req)
	ctx, cancel := context.WithTimeout(r.Context(), 60*time.Second)
	defer cancel()
	replayed, st, err := s.syncMgr.RejoinNewEpoch(ctx, req.Passphrase, req.RecoveryKey)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	s.events.Publish([]string{"tasks", "history", "quick_notes", "library", "interview"}, nil)
	writeJSON(w, http.StatusOK, map[string]any{
		"replayedOfflineOps": replayed,
		"status":             st,
	})
}

func decodeBodyOptional(r *http.Request, dst any) error {
	if r.Body == nil || r.ContentLength == 0 {
		return nil
	}
	return json.NewDecoder(r.Body).Decode(dst)
}
