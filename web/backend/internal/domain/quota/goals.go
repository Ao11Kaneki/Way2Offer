package quota

import (
	"slices"
	"strings"
	"time"
)

func (w *WorkspaceData) ToGoalWorkspace() GoalWorkspace { return w.toGoalWorkspace() }

func (w *WorkspaceData) toGoalWorkspace() GoalWorkspace {
	return GoalWorkspace{
		Categories:             w.Categories,
		Tasks:                  w.Tasks,
		Leaves:                 w.Leaves,
		History:                w.History,
		CurrentDay:             w.CurrentDay,
		TaskLifecycleRecords:   w.TaskLifecycleRecords,
		TaskNotes:              w.TaskNotes,
		DayRecords:             w.DayRecords,
		TaskWorkConversions:    w.TaskWorkConversions,
		TaskOptionAllocations:  w.TaskOptionAllocations,
		RestDays:               w.RestDays,
		RestPromptDismissedDay: w.RestPromptDismissedDay,
		GoalPhases:             w.GoalPhases,
		ActivePhaseID:          w.ActivePhaseID,
	}
}

func (gw GoalWorkspace) applyTo(w *WorkspaceData) {
	w.Categories = gw.Categories
	if w.Categories == nil {
		w.Categories = []TaskCategory{}
	}
	w.Tasks = gw.Tasks
	if w.Tasks == nil {
		w.Tasks = []LearningTask{}
	}
	w.Leaves = gw.Leaves
	if w.Leaves == nil {
		w.Leaves = []LeaveRecord{}
	}
	w.History = gw.History
	if w.History == nil {
		w.History = map[string]DayStatus{}
	}
	w.CurrentDay = gw.CurrentDay
	w.TaskLifecycleRecords = gw.TaskLifecycleRecords
	w.TaskNotes = gw.TaskNotes
	w.DayRecords = gw.DayRecords
	w.TaskWorkConversions = gw.TaskWorkConversions
	w.TaskOptionAllocations = gw.TaskOptionAllocations
	w.RestDays = gw.RestDays
	w.RestPromptDismissedDay = gw.RestPromptDismissedDay
	w.GoalPhases = gw.GoalPhases
	w.ActivePhaseID = gw.ActivePhaseID
	w.StudyDaysBeforeCurrentDay = nil
}

func (gw GoalWorkspace) asWorkspace(lang string) WorkspaceData {
	w := WorkspaceData{Version: 2, Language: lang}
	gw.applyTo(&w)
	return w
}

func (w *WorkspaceData) SelectedGoal() *LearningGoal {
	if w.SelectedGoalID == nil {
		return nil
	}
	for i := range w.Goals {
		if w.Goals[i].ID == *w.SelectedGoalID {
			return &w.Goals[i]
		}
	}
	return nil
}

func (w *WorkspaceData) AdoptLegacyGoal(now time.Time) bool {
	if w.Goals != nil {
		return false
	}
	title := "我的学习"
	if w.Language == "en" {
		title = "My learning"
	}
	g := LearningGoal{
		ID:        NewUUID(),
		Title:     title,
		CreatedAt: NewAppleTime(now),
		Records:   []GoalRecord{{ID: NewUUID(), Date: NewAppleTime(now), Kind: GoalRecordCreated, Content: ""}},
	}
	w.Goals = []LearningGoal{g}
	w.SelectedGoalID = ptrStr(g.ID)
	return true
}

func (w *WorkspaceData) WorkspaceForGoal(goalID string) *WorkspaceData {
	for i := range w.Goals {
		if w.Goals[i].ID == goalID {
			if w.SelectedGoalID != nil && *w.SelectedGoalID == goalID {
				cp := *w
				return &cp
			}
			if w.Goals[i].Workspace != nil {
				ws := w.Goals[i].Workspace.asWorkspace(w.Language)
				return &ws
			}
		}
	}
	return nil
}

func (w *WorkspaceData) SelectGoalPayload(id *string, now time.Time, loc *time.Location) {
	if w.SelectedGoalID != nil {
		for i := range w.Goals {
			if w.Goals[i].ID == *w.SelectedGoalID {
				outgoing := w.toGoalWorkspace()
				w.Goals[i].Workspace = &outgoing
				break
			}
		}
	}
	incoming := WorkspaceData{
		Version:    2,
		Language:   w.Language,
		Categories: []TaskCategory{},
		Tasks:      []LearningTask{},
		Leaves:     []LeaveRecord{},
		History:    map[string]DayStatus{},
		CurrentDay: NewAppleTime(StartOfDay(now, loc)),
	}
	if id != nil {
		for i := range w.Goals {
			if w.Goals[i].ID == *id && w.Goals[i].Workspace != nil {
				incoming = w.Goals[i].Workspace.asWorkspace(w.Language)
				incoming.RestoreStoppedLearningHistory(loc)
				incoming.AdvanceDay(now, true, loc)
				w.Goals[i].Workspace = nil
				break
			}
		}
	}
	incoming.toGoalWorkspace().applyTo(w)
	w.SelectedGoalID = id
}

func (w *WorkspaceData) AddGoal(title string, now time.Time, loc *time.Location) *string {
	trimmed := strings.TrimSpace(title)
	if trimmed == "" || len([]rune(trimmed)) > 120 {
		return nil
	}
	w.AdoptLegacyGoal(now)
	w.AdvanceDay(now, true, loc)
	g := LearningGoal{
		ID:        NewUUID(),
		Title:     trimmed,
		CreatedAt: NewAppleTime(now),
		Records:   []GoalRecord{{ID: NewUUID(), Date: NewAppleTime(now), Kind: GoalRecordCreated, Content: ""}},
	}
	w.Goals = append(w.Goals, g)
	id := g.ID
	w.SelectGoalPayload(&id, now, loc)
	return &id
}

func (w *WorkspaceData) RenameGoal(id, title string) bool {
	trimmed := strings.TrimSpace(title)
	if trimmed == "" || len([]rune(trimmed)) > 120 {
		return false
	}
	for i := range w.Goals {
		if w.Goals[i].ID == id {
			w.Goals[i].Title = trimmed
			return true
		}
	}
	return false
}

func (w *WorkspaceData) SelectGoal(id string, now time.Time, loc *time.Location) bool {
	found := false
	for _, g := range w.Goals {
		if g.ID == id && !g.IsComplete() {
			found = true
			break
		}
	}
	if !found {
		return false
	}
	if w.SelectedGoalID == nil || *w.SelectedGoalID != id {
		w.AdvanceDay(now, true, loc)
		w.SelectGoalPayload(&id, now, loc)
	}
	return true
}

func (w *WorkspaceData) CompleteGoal(id string, now time.Time, loc *time.Location) bool {
	idx := -1
	for i, g := range w.Goals {
		if g.ID == id && !g.IsComplete() {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	isSelected := w.SelectedGoalID != nil && *w.SelectedGoalID == id
	if isSelected {
		w.AdvanceDay(now, true, loc)
	} else if ws := w.WorkspaceForGoal(id); ws != nil {
		ws.RestoreStoppedLearningHistory(loc)
		ws.AdvanceDay(now, true, loc)
		gw := ws.toGoalWorkspace()
		w.Goals[idx].Workspace = &gw
	}
	at := NewAppleTime(now)
	w.Goals[idx].CompletedAt = &at
	w.Goals[idx].Records = append(w.Goals[idx].Records, GoalRecord{
		ID: NewUUID(), Date: at, Kind: GoalRecordFinished, Content: "",
	})
	if isSelected {
		var next *string
		for _, g := range w.Goals {
			if !g.IsComplete() {
				nid := g.ID
				next = &nid
				break
			}
		}
		w.SelectGoalPayload(next, now, loc)
	}
	return true
}

func (w *WorkspaceData) DeleteGoal(id string, now time.Time, loc *time.Location) bool {
	idx := -1
	for i, g := range w.Goals {
		if g.ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	if w.SelectedGoalID != nil && *w.SelectedGoalID == id {
		var next *string
		for _, g := range w.Goals {
			if g.ID != id && !g.IsComplete() {
				nid := g.ID
				next = &nid
				break
			}
		}
		w.SelectGoalPayload(next, now, loc)
	}
	w.Goals = slices.Delete(w.Goals, idx, idx+1)
	if w.Goals == nil {
		w.Goals = []LearningGoal{}
	}
	return true
}

func (w *WorkspaceData) AddGoalNote(goalID, content string, now time.Time) bool {
	trimmed := strings.TrimSpace(content)
	if trimmed == "" || len([]rune(trimmed)) > 10_000 {
		return false
	}
	for i := range w.Goals {
		if w.Goals[i].ID == goalID {
			w.Goals[i].Records = append(w.Goals[i].Records, GoalRecord{
				ID: NewUUID(), Date: NewAppleTime(now), Kind: GoalRecordNote, Content: trimmed,
			})
			return true
		}
	}
	return false
}

func (w *WorkspaceData) DeleteGoalNote(goalID, recordID string) bool {
	for i := range w.Goals {
		if w.Goals[i].ID == goalID {
			for j, rec := range w.Goals[i].Records {
				if rec.ID == recordID && rec.Kind == GoalRecordNote {
					w.Goals[i].Records = slices.Delete(w.Goals[i].Records, j, j+1)
					return true
				}
			}
		}
	}
	return false
}

func (w *WorkspaceData) AppendPhaseRecord(kind GoalRecordKind, content string, now time.Time) {
	if w.SelectedGoalID == nil {
		return
	}
	for i := range w.Goals {
		if w.Goals[i].ID == *w.SelectedGoalID {
			w.Goals[i].Records = append(w.Goals[i].Records, GoalRecord{
				ID: NewUUID(), Date: NewAppleTime(now), Kind: kind, Content: content,
			})
			return
		}
	}
}

func (w *WorkspaceData) AddCategory(name string) *string {
	trimmed := strings.TrimSpace(name)
	if trimmed == "" {
		return nil
	}
	for _, c := range w.Categories {
		if strings.EqualFold(c.Name, trimmed) {
			return nil
		}
	}
	cat := TaskCategory{ID: NewUUID(), Name: trimmed}
	w.Categories = append(w.Categories, cat)
	return &cat.ID
}

func (w *WorkspaceData) RenameCategory(id, name string) bool {
	trimmed := strings.TrimSpace(name)
	if trimmed == "" {
		return false
	}
	idx := -1
	for i, c := range w.Categories {
		if c.ID == id {
			idx = i
		} else if strings.EqualFold(c.Name, trimmed) {
			return false
		}
	}
	if idx < 0 {
		return false
	}
	w.Categories[idx].Name = trimmed
	return true
}

func (w *WorkspaceData) DeleteCategory(id string) bool {
	idx := -1
	for i, c := range w.Categories {
		if c.ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	for i := range w.Tasks {
		if w.Tasks[i].CategoryID != nil && *w.Tasks[i].CategoryID == id {
			w.Tasks[i].CategoryID = nil
		}
	}
	w.Categories = slices.Delete(w.Categories, idx, idx+1)
	return true
}

func (w *WorkspaceData) ReorderCategories(orderedIDs []string) bool {
	if len(orderedIDs) == 0 || len(orderedIDs) != len(w.Categories) {
		return false
	}
	byID := make(map[string]TaskCategory, len(w.Categories))
	for _, c := range w.Categories {
		byID[c.ID] = c
	}
	next := make([]TaskCategory, 0, len(w.Categories))
	seen := make(map[string]bool, len(w.Categories))
	for _, id := range orderedIDs {
		cat, ok := byID[id]
		if !ok || seen[id] {
			return false
		}
		seen[id] = true
		next = append(next, cat)
	}
	w.Categories = next
	return true
}
