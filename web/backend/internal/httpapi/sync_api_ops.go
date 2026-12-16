package httpapi

import (
	"context"
	"net/http"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncengine"
)

func (s *Server) handleSyncRun(w http.ResponseWriter, r *http.Request) {
	if !s.syncMgr.IsActive() {
		writeSyncErr(w, errMsg("尚未连接多端同步仓库"))
		return
	}
	jobID := "sync-" + strings.ToLower(quota.NewUUID())[:8]
	if r.URL.Query().Get("wait") == "1" {
		ctx, cancel := context.WithTimeout(r.Context(), 90*time.Second)
		defer cancel()
		res, err := s.syncMgr.RunSync(ctx)
		if err != nil {
			writeSyncErr(w, err)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"jobID":  jobID,
			"result": res,
			"status": s.syncMgr.Status(),
		})
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
		defer cancel()
		_, _ = s.syncMgr.RunSync(ctx)
	}()
	writeJSON(w, http.StatusAccepted, map[string]any{
		"jobID":  jobID,
		"status": s.syncMgr.Status(),
	})
}

func (s *Server) handleSyncPause(w http.ResponseWriter, r *http.Request) {
	if err := s.syncMgr.Pause(); err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"status": s.syncMgr.Status()})
}

func (s *Server) handleSyncResume(w http.ResponseWriter, r *http.Request) {
	if err := s.syncMgr.Resume(); err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"status": s.syncMgr.Status()})
}

func (s *Server) handleSyncDisconnect(w http.ResponseWriter, r *http.Request) {
	pending, err := s.syncMgr.Disconnect()
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"pendingUnsent": pending,
		"status":        s.syncMgr.Status(),
	})
}

func (s *Server) handleSyncDevices(w http.ResponseWriter, r *http.Request) {
	devices, err := s.syncMgr.Devices()
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"devices": devices})
}

func (s *Server) handleSyncConflicts(w http.ResponseWriter, r *http.Request) {
	conflicts, err := s.syncMgr.Conflicts()
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"conflicts": conflicts})
}

func (s *Server) handleSyncResolveConflict(w http.ResponseWriter, r *http.Request) {
	var req struct {
		syncengine.ConflictResolveInput
		GoalID string `json:"goalID"`
		TaskID string `json:"taskID"`
		Day    string `json:"day"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if req.ConflictID == "" {
		req.ConflictID = r.PathValue("id")
	}
	if req.TimeZone == "" {
		req.TimeZone = clientLocation(r).String()
	}
	if req.OpID == "" {
		req.OpID = "resolve-" + strings.ToLower(quota.NewUUID())[:8]
	}
	var err error
	_ = s.store.WithWriteLock(func() error {
		if req.ConflictID != "" {
			err = s.syncMgr.ResolveConflict(req.ConflictResolveInput)
		} else {
			v := 0
			if req.ChosenValue != nil {
				v = *req.ChosenValue
			}
			err = s.syncMgr.ResolveProgressConflict(req.GoalID, req.TaskID, req.Day, req.TimeZone, v, req.OpID)
		}
		return nil
	})
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	s.events.Publish([]string{"tasks", "history", "quick_notes", "library", "interview"}, nil)
	writeJSON(w, http.StatusOK, map[string]any{"status": s.syncMgr.Status()})
}
