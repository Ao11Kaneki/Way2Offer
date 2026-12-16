package httpapi

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"time"

	"way2offer-web/internal/syncengine"
)

func (s *Server) requireSyncAdmin(next http.HandlerFunc) http.HandlerFunc {
	return s.requireAuth(func(w http.ResponseWriter, r *http.Request) {
		if !s.authRequired() && !isLoopbackRequest(r) {
			writeJSON(w, http.StatusForbidden, map[string]any{
				"code":  "FORBIDDEN_UNAUTHENTICATED_REMOTE",
				"error": "免密部署下仅允许本机回环地址管理多端同步，公网访问请先配置 WAY2OFFER_ACCESS_TOKEN",
			})
			return
		}
		next(w, r)
	})
}

func writeSyncErr(w http.ResponseWriter, err error) {
	code := "SYNC_ERROR"
	status := http.StatusBadRequest
	retryable := false
	switch {
	case errors.Is(err, syncengine.ErrPreviewStale):
		code, status = "PREVIEW_STALE", http.StatusConflict
	case errors.Is(err, syncengine.ErrConflictStale):
		code, status = "CONFLICT_STALE", http.StatusConflict
	case errors.Is(err, syncengine.ErrRemoteNotEmpty):
		code, status = "REMOTE_NOT_EMPTY", http.StatusConflict
	case errors.Is(err, syncengine.ErrWrongPassphrase), errors.Is(err, syncengine.ErrUnauthorized):
		code, status = "AUTH_FAILED", http.StatusUnauthorized
	case errors.Is(err, syncengine.ErrNotConnected):
		code, status = "NOT_CONNECTED", http.StatusConflict
	case errors.Is(err, syncengine.ErrSyncPaused):
		code, status = "SYNC_PAUSED", http.StatusConflict
	case errors.Is(err, syncengine.ErrEpochChanged):
		code, status = "EPOCH_MISMATCH", http.StatusConflict
	case errors.Is(err, syncengine.ErrUpgradeRequired):
		code, status = "UPGRADE_REQUIRED", http.StatusUpgradeRequired
	case errors.Is(err, syncengine.ErrQuotaExceeded):
		code, status = "QUOTA_EXCEEDED", http.StatusInsufficientStorage
	case errors.Is(err, syncengine.ErrFolderUnavailable):
		code, status, retryable = "FOLDER_UNAVAILABLE", http.StatusServiceUnavailable, true
	case errors.Is(err, syncengine.ErrRateLimited):
		code, status, retryable = "RATE_LIMITED", http.StatusTooManyRequests, true
		if d := syncengine.RetryAfterDuration(err); d > 0 {
			w.Header().Set("Retry-After", strconv.Itoa(max(1, int(d.Seconds()))))
		}
	case errors.Is(err, syncengine.ErrTemporary):
		code, status, retryable = "TEMPORARY_ERROR", http.StatusServiceUnavailable, true
	}
	writeJSON(w, status, map[string]any{
		"code":      code,
		"retryable": retryable,
		"error":     err.Error(),
	})
}

func (s *Server) handleSyncStatus(w http.ResponseWriter, r *http.Request) {
	st := s.syncMgr.Status()
	writeJSON(w, http.StatusOK, map[string]any{
		"status":          st,
		"localRevision":   strconv.FormatUint(s.events.CurrentRevision(), 10),
	})
}

func (s *Server) handleSyncTest(w http.ResponseWriter, r *http.Request) {
	var in syncengine.ConnectInput
	if !decodeBody(w, r, &in) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	probe, _ := s.syncMgr.TestConnection(ctx, in)
	writeJSON(w, http.StatusOK, map[string]any{"probe": probe})
}

func (s *Server) handleSyncPreview(w http.ResponseWriter, r *http.Request) {
	var in syncengine.ConnectInput
	if !decodeBody(w, r, &in) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 25*time.Second)
	defer cancel()
	prev, err := s.syncMgr.PreviewConnect(ctx, in)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"preview": prev})
}

func (s *Server) handleSyncConnect(w http.ResponseWriter, r *http.Request) {
	var req syncengine.ConnectConfirm
	if !decodeBody(w, r, &req) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
	defer cancel()
	res, err := s.syncMgr.Connect(ctx, req)
	if err != nil {
		writeSyncErr(w, err)
		return
	}
	s.events.Publish([]string{"tasks", "history", "quick_notes", "library", "interview"}, nil)
	writeJSON(w, http.StatusOK, res)
}
