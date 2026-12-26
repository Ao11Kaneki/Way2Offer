package storage

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"time"

	"way2offer-web/internal/domain/quota"
)

func (s *Store) WorkspacePath() string {
	return filepath.Join(s.DataDir, "workspace.json")
}

// LoadWorkspace reads /data/workspace.json or initializes a clean default workspace.
// Automatically settles elapsed days if needed and persists the settled state.
func (s *Store) LoadWorkspace(now time.Time, loc *time.Location) (quota.WorkspaceData, error) {
	w, _, err := s.LoadWorkspaceWithChanged(now, loc)
	return w, err
}

// LoadWorkspaceWithChanged returns whether loading settled/migrated workspace state on disk.
func (s *Store) LoadWorkspaceWithChanged(now time.Time, loc *time.Location) (quota.WorkspaceData, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	w, changed, err := s.loadWorkspaceLocked(now, loc)
	if err != nil {
		return w, false, err
	}
	if changed {
		if err := WriteJSONAtomic(s.WorkspacePath(), w); err != nil {
			return w, false, err
		}
	}
	return w, changed, nil
}

// MutateWorkspace executes an atomic transactional mutation on workspace.json.
// If fn returns an error or save fails, disk state remains untouched.
func (s *Store) MutateWorkspace(now time.Time, loc *time.Location, fn func(w *quota.WorkspaceData) error) (quota.WorkspaceData, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	w, _, err := s.loadWorkspaceLocked(now, loc)
	if err != nil {
		return w, err
	}
	if err := fn(&w); err != nil {
		return w, err
	}
	if err := WriteJSONAtomic(s.WorkspacePath(), w); err != nil {
		return w, err
	}
	return w, nil
}

func (s *Store) loadWorkspaceLocked(now time.Time, loc *time.Location) (quota.WorkspaceData, bool, error) {
	path := s.WorkspacePath()
	raw, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		w := quota.NewDefaultWorkspace(now, loc)
		return w, true, nil
	}
	if err != nil {
		return quota.WorkspaceData{}, false, err
	}
	var w quota.WorkspaceData
	if err := json.Unmarshal(raw, &w); err != nil {
		return quota.WorkspaceData{}, false, err
	}
	if w.Version == 0 {
		w.Version = 2
	}
	if w.Categories == nil {
		w.Categories = []quota.TaskCategory{}
	}
	if w.Tasks == nil {
		w.Tasks = []quota.LearningTask{}
	}
	if w.Leaves == nil {
		w.Leaves = []quota.LeaveRecord{}
	}
	if w.History == nil {
		w.History = map[string]quota.DayStatus{}
	}
	changed := false
	if w.AdoptLegacyGoal(now) {
		changed = true
	}
	if w.RestoreStoppedLearningHistory(loc) {
		changed = true
	}
	prevDay := quota.DayKey(w.CurrentDay.Time, loc)
	if w.SelectedGoal() != nil {
		w.AdvanceDay(now, true, loc)
	}
	if quota.DayKey(w.CurrentDay.Time, loc) != prevDay {
		changed = true
	}
	return w, changed, nil
}
