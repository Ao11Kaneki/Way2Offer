package storage

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"

	"way2offer-web/internal/domain/library"
)

func (s *Store) QuickNotesPath() string {
	return filepath.Join(s.DataDir, "quick-notes.json")
}

func (s *Store) LoadQuickNotes() (library.QuickNoteDocument, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadQuickNotesLocked()
}

func (s *Store) loadQuickNotesLocked() (library.QuickNoteDocument, error) {
	doc := library.QuickNoteDocument{Version: 1, Notes: []library.QuickNote{}}
	raw, err := os.ReadFile(s.QuickNotesPath())
	if errors.Is(err, os.ErrNotExist) {
		return doc, nil
	}
	if err != nil {
		return doc, err
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		return doc, err
	}
	if doc.Version <= 0 {
		doc.Version = 1
	}
	if doc.Notes == nil {
		doc.Notes = []library.QuickNote{}
	}
	return doc, nil
}

func (s *Store) MutateQuickNotes(fn func(doc *library.QuickNoteDocument) error) (library.QuickNoteDocument, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	doc, err := s.loadQuickNotesLocked()
	if err != nil {
		return doc, err
	}
	if err := fn(&doc); err != nil {
		return doc, err
	}
	if err := WriteJSONAtomic(s.QuickNotesPath(), doc); err != nil {
		return doc, err
	}
	return doc, nil
}
