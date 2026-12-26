package httpapi

import (
	"encoding/json"
	"errors"
	"os"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

func (s *Server) mutateWorkspaceSynced(
	now time.Time,
	loc *time.Location,
	fn func(*quota.WorkspaceData) error,
) (quota.WorkspaceData, error) {
	data, _, err := s.mutateWorkspaceSyncedWithChanged(now, loc, fn)
	return data, err
}

func (s *Server) mutateWorkspaceSyncedWithChanged(
	now time.Time,
	loc *time.Location,
	fn func(*quota.WorkspaceData) error,
) (quota.WorkspaceData, bool, error) {
	if !s.syncMgr.IsActive() {
		if fn == nil {
			return s.store.LoadWorkspaceWithChanged(now, loc)
		}
		data, err := s.store.MutateWorkspace(now, loc, fn)
		return data, err == nil, err
	}
	var out quota.WorkspaceData
	var didChange bool
	err := s.store.WithWriteLock(func() error {
		wsPath := s.store.WorkspacePath()
		raw, rerr := os.ReadFile(wsPath)
		var ws quota.WorkspaceData
		missing := errors.Is(rerr, os.ErrNotExist)
		if missing {
			ws = quota.NewDefaultWorkspace(now, loc)
		} else if rerr != nil {
			return rerr
		} else {
			if err := json.Unmarshal(raw, &ws); err != nil {
				return err
			}
			if ws.Version == 0 {
				ws.Version = 2
			}
		}
		prevDayKey := quota.DayKey(ws.CurrentDay.Time, loc)
		ws.AdoptLegacyGoal(now)
		ws.RestoreStoppedLearningHistory(loc)
		if ws.SelectedGoal() != nil {
			ws.AdvanceDay(now, true, loc)
		}
		if quota.DayKey(ws.CurrentDay.Time, loc) != prevDayKey {
			didChange = true
		}
		if fn != nil {
			if err := fn(&ws); err != nil {
				return err
			}
			didChange = true
		}
		afterRaw, err := json.MarshalIndent(ws, "", "  ")
		if err != nil {
			return err
		}
		afterRaw = append(afterRaw, '\n')
		if missing {
			if err := storage.WriteJSONAtomic(wsPath, ws); err != nil {
				return err
			}
			didChange = true
			out = ws
			return nil
		}
		_, committed, err := s.syncMgr.CommitWorkspaceDiff(afterRaw, loc.String())
		if err != nil {
			return err
		}
		if committed {
			didChange = true
		}
		if !committed && fn != nil {
			if err := storage.WriteJSONAtomic(wsPath, ws); err != nil {
				return err
			}
			out = ws
			return nil
		}
		if committed {
			if disk, err := os.ReadFile(wsPath); err == nil {
				_ = json.Unmarshal(disk, &ws)
			}
		}
		out = ws
		return nil
	})
	return out, didChange, err
}

func (s *Server) mutateQuickNotesSynced(fn func(*library.QuickNoteDocument) error) (library.QuickNoteDocument, error) {
	if !s.syncMgr.IsActive() {
		return s.store.MutateQuickNotes(fn)
	}
	var doc library.QuickNoteDocument
	err := s.store.WithWriteLock(func() error {
		qnPath := s.store.QuickNotesPath()
		doc = library.QuickNoteDocument{Version: 1, Notes: []library.QuickNote{}}
		if raw, rerr := os.ReadFile(qnPath); rerr == nil {
			_ = json.Unmarshal(raw, &doc)
			if doc.Version <= 0 {
				doc.Version = 1
			}
			if doc.Notes == nil {
				doc.Notes = []library.QuickNote{}
			}
		} else if !errors.Is(rerr, os.ErrNotExist) {
			return rerr
		}
		if err := fn(&doc); err != nil {
			return err
		}
		afterRaw, err := json.MarshalIndent(doc, "", "  ")
		if err != nil {
			return err
		}
		afterRaw = append(afterRaw, '\n')
		_, committed, err := s.syncMgr.CommitQuickNotesDiff(afterRaw)
		if err != nil {
			return err
		}
		if !committed {
			return storage.WriteJSONAtomic(qnPath, doc)
		}
		if disk, err := os.ReadFile(qnPath); err == nil {
			_ = json.Unmarshal(disk, &doc)
		}
		return nil
	})
	return doc, err
}
