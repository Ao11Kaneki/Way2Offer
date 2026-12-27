package httpapi

import (
	"net/http"
	"slices"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func (s *Server) respondQuickNotes(w http.ResponseWriter, r *http.Request, doc library.QuickNoteDocument, changed bool) {
	loc := clientLocation(r)
	todayKey := quota.DayKey(time.Now(), loc)
	todayCount := 0
	for _, n := range doc.Notes {
		if n.DayKey == todayKey {
			todayCount++
		}
	}
	rev := s.events.CurrentRevision()
	if changed {
		rev = s.events.Publish([]string{"quick_notes"}, nil)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"notes":      doc.Notes,
		"todayKey":   todayKey,
		"todayCount": todayCount,
		"revision":   strconv.FormatUint(rev, 10),
	})
}

func (s *Server) handleGetQuickNotes(w http.ResponseWriter, r *http.Request) {
	doc, err := s.store.LoadQuickNotes()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc, false)
}

func (s *Server) handleCreateQuickNote(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Title   string `json:"title"`
		Content string `json:"content"`
		DayKey  string `json:"dayKey"`
		Pinned  bool   `json:"pinned"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	loc := clientLocation(r)
	now := time.Now().UTC()
	dayKey := strings.TrimSpace(req.DayKey)
	if dayKey == "" {
		dayKey = quota.DayKey(time.Now(), loc)
	}
	created := library.QuickNote{
		ID:        strings.ToLower(quota.NewUUID()),
		Title:     req.Title,
		Content:   req.Content,
		DayKey:    dayKey,
		Pinned:    req.Pinned,
		CreatedAt: now,
		UpdatedAt: now,
	}
	doc, err := s.mutateQuickNotesSynced(func(d *library.QuickNoteDocument) error {
		d.Notes = append([]library.QuickNote{created}, d.Notes...)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	todayKey := quota.DayKey(time.Now(), loc)
	todayCount := 0
	for _, n := range doc.Notes {
		if n.DayKey == todayKey {
			todayCount++
		}
	}
	rev := s.events.Publish([]string{"quick_notes"}, []string{created.ID})
	writeJSON(w, http.StatusOK, map[string]any{
		"note":       created,
		"notes":      doc.Notes,
		"todayKey":   todayKey,
		"todayCount": todayCount,
		"revision":   strconv.FormatUint(rev, 10),
	})
}

func (s *Server) handleUpdateQuickNote(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Title   *string `json:"title"`
		Content *string `json:"content"`
		DayKey  *string `json:"dayKey"`
		Pinned  *bool   `json:"pinned"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	now := time.Now().UTC()
	doc, err := s.mutateQuickNotesSynced(func(d *library.QuickNoteDocument) error {
		for i := range d.Notes {
			if strings.EqualFold(d.Notes[i].ID, id) {
				contentChanged := false
				if req.Title != nil && d.Notes[i].Title != *req.Title {
					d.Notes[i].Title = *req.Title
					contentChanged = true
				}
				if req.Content != nil && d.Notes[i].Content != *req.Content {
					d.Notes[i].Content = *req.Content
					contentChanged = true
				}
				if req.DayKey != nil && strings.TrimSpace(*req.DayKey) != "" && d.Notes[i].DayKey != strings.TrimSpace(*req.DayKey) {
					d.Notes[i].DayKey = strings.TrimSpace(*req.DayKey)
					contentChanged = true
				}
				if req.Pinned != nil && d.Notes[i].Pinned != *req.Pinned {
					d.Notes[i].Pinned = *req.Pinned
				}
				if contentChanged {
					d.Notes[i].UpdatedAt = now
				}
				return nil
			}
		}
		return errMsg("便签不存在")
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc, true)
}

func (s *Server) handleDeleteQuickNote(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	doc, err := s.mutateQuickNotesSynced(func(d *library.QuickNoteDocument) error {
		d.Notes = slices.DeleteFunc(d.Notes, func(n library.QuickNote) bool { return strings.EqualFold(n.ID, id) })
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc, true)
}

func (s *Server) handleBatchDeleteQuickNotes(w http.ResponseWriter, r *http.Request) {
	var req struct {
		IDs []string `json:"ids"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	set := make(map[string]bool, len(req.IDs))
	for _, id := range req.IDs {
		set[strings.ToLower(id)] = true
	}
	doc, err := s.mutateQuickNotesSynced(func(d *library.QuickNoteDocument) error {
		d.Notes = slices.DeleteFunc(d.Notes, func(n library.QuickNote) bool { return set[strings.ToLower(n.ID)] })
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc, true)
}
