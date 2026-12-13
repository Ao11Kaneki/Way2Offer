package httpapi

import (
	"net/http"
	"slices"
	"strings"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func (s *Server) respondQuickNotes(w http.ResponseWriter, r *http.Request, doc library.QuickNoteDocument) {
	loc := clientLocation(r)
	todayKey := quota.DayKey(time.Now(), loc)
	todayCount := 0
	for _, n := range doc.Notes {
		if n.DayKey == todayKey {
			todayCount++
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"notes":      doc.Notes,
		"todayKey":   todayKey,
		"todayCount": todayCount,
	})
}

func (s *Server) handleGetQuickNotes(w http.ResponseWriter, r *http.Request) {
	doc, err := s.store.LoadQuickNotes()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc)
}

func (s *Server) handleCreateQuickNote(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Title   string `json:"title"`
		Content string `json:"content"`
		DayKey  string `json:"dayKey"`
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
		ID:        quota.NewUUID(),
		Title:     req.Title,
		Content:   req.Content,
		DayKey:    dayKey,
		CreatedAt: now,
		UpdatedAt: now,
	}
	doc, err := s.store.MutateQuickNotes(func(d *library.QuickNoteDocument) error {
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
	writeJSON(w, http.StatusOK, map[string]any{
		"note":       created,
		"notes":      doc.Notes,
		"todayKey":   todayKey,
		"todayCount": todayCount,
	})
}

func (s *Server) handleUpdateQuickNote(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Title   *string `json:"title"`
		Content *string `json:"content"`
		DayKey  *string `json:"dayKey"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	now := time.Now().UTC()
	doc, err := s.store.MutateQuickNotes(func(d *library.QuickNoteDocument) error {
		for i := range d.Notes {
			if d.Notes[i].ID == id {
				changed := false
				if req.Title != nil && d.Notes[i].Title != *req.Title {
					d.Notes[i].Title = *req.Title
					changed = true
				}
				if req.Content != nil && d.Notes[i].Content != *req.Content {
					d.Notes[i].Content = *req.Content
					changed = true
				}
				if req.DayKey != nil && strings.TrimSpace(*req.DayKey) != "" && d.Notes[i].DayKey != strings.TrimSpace(*req.DayKey) {
					d.Notes[i].DayKey = strings.TrimSpace(*req.DayKey)
					changed = true
				}
				if changed {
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
	s.respondQuickNotes(w, r, doc)
}

func (s *Server) handleDeleteQuickNote(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	doc, err := s.store.MutateQuickNotes(func(d *library.QuickNoteDocument) error {
		d.Notes = slices.DeleteFunc(d.Notes, func(n library.QuickNote) bool { return n.ID == id })
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc)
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
		set[id] = true
	}
	doc, err := s.store.MutateQuickNotes(func(d *library.QuickNoteDocument) error {
		d.Notes = slices.DeleteFunc(d.Notes, func(n library.QuickNote) bool { return set[n.ID] })
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondQuickNotes(w, r, doc)
}
