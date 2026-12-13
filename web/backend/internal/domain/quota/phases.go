package quota

import (
	"slices"
	"strings"
	"time"
)

func (iv GoalPhaseInterval) Contains(date time.Time, loc *time.Location) bool {
	day := StartOfDay(date, loc)
	first := StartOfDay(iv.Start.Time, loc)
	if day.Before(first) {
		return false
	}
	if iv.End != nil {
		return !day.After(StartOfDay(iv.End.Time, loc))
	}
	return true
}

func (w *WorkspaceData) ActivePhase() *GoalPhase {
	if w.ActivePhaseID == nil {
		return nil
	}
	for i := range w.GoalPhases {
		if w.GoalPhases[i].ID == *w.ActivePhaseID && !w.GoalPhases[i].IsEnded() {
			return &w.GoalPhases[i]
		}
	}
	return nil
}

func (w *WorkspaceData) ActivePhaseIDPtr() *string {
	if ap := w.ActivePhase(); ap != nil {
		return &ap.ID
	}
	return nil
}

func (w *WorkspaceData) IsTaskActiveInCurrentPhase(task LearningTask) bool {
	return task.MatchesPhase(w.ActivePhaseIDPtr())
}

func (w *WorkspaceData) IsTaskRequiredInCurrentPhase(task LearningTask) bool {
	return task.IsRequiredInPhase(w.ActivePhaseIDPtr())
}

func (w *WorkspaceData) closeActivePhaseInterval(day time.Time, loc *time.Location) {
	if w.ActivePhaseID == nil {
		return
	}
	for i := range w.GoalPhases {
		if w.GoalPhases[i].ID == *w.ActivePhaseID {
			n := len(w.GoalPhases[i].Intervals)
			if n > 0 && w.GoalPhases[i].Intervals[n-1].End == nil {
				start := StartOfDay(w.GoalPhases[i].Intervals[n-1].Start.Time, loc)
				end := day
				if end.Before(start) {
					end = start
				}
				at := NewAppleTime(end)
				w.GoalPhases[i].Intervals[n-1].End = &at
			}
			return
		}
	}
}

func (w *WorkspaceData) AddPhase(name string, note *string, activate bool, now time.Time, loc *time.Location) *string {
	trimmed := strings.TrimSpace(name)
	if trimmed == "" || len([]rune(trimmed)) > 30 {
		return nil
	}
	var cleanNote *string
	if note != nil {
		tn := strings.TrimSpace(*note)
		if len([]rune(tn)) > 60 {
			return nil
		}
		if tn != "" {
			cleanNote = &tn
		}
	}
	for _, p := range w.GoalPhases {
		if strings.EqualFold(p.Name, trimmed) {
			return nil
		}
	}
	day := StartOfDay(now, loc)
	shouldActivate := activate || w.ActivePhase() == nil
	if shouldActivate {
		w.closeActivePhaseInterval(day, loc)
	}
	var intervals []GoalPhaseInterval
	if shouldActivate {
		intervals = []GoalPhaseInterval{{Start: NewAppleTime(day)}}
	} else {
		intervals = []GoalPhaseInterval{}
	}
	phase := GoalPhase{
		ID:        NewUUID(),
		Name:      trimmed,
		Note:      cleanNote,
		Intervals: intervals,
	}
	w.GoalPhases = append(w.GoalPhases, phase)
	if shouldActivate {
		w.ActivePhaseID = ptrStr(phase.ID)
	}
	return &phase.ID
}

func (w *WorkspaceData) UpdatePhase(id string, name string, note *string) bool {
	trimmed := strings.TrimSpace(name)
	if trimmed == "" || len([]rune(trimmed)) > 30 {
		return false
	}
	var cleanNote *string
	if note != nil {
		tn := strings.TrimSpace(*note)
		if len([]rune(tn)) > 60 {
			return false
		}
		if tn != "" {
			cleanNote = &tn
		}
	}
	idx := -1
	for i, p := range w.GoalPhases {
		if p.ID == id {
			idx = i
		} else if strings.EqualFold(p.Name, trimmed) {
			return false
		}
	}
	if idx < 0 {
		return false
	}
	w.GoalPhases[idx].Name = trimmed
	w.GoalPhases[idx].Note = cleanNote
	return true
}

func (w *WorkspaceData) ActivatePhase(id string, now time.Time, loc *time.Location) bool {
	idx := -1
	for i, p := range w.GoalPhases {
		if p.ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	day := StartOfDay(now, loc)
	if w.ActivePhaseID != nil && *w.ActivePhaseID == id && !w.GoalPhases[idx].IsEnded() {
		return true
	}
	w.closeActivePhaseInterval(day, loc)
	w.GoalPhases[idx].EndedAt = nil
	n := len(w.GoalPhases[idx].Intervals)
	if n > 0 && w.GoalPhases[idx].Intervals[n-1].End == nil {
		// already open
	} else if n > 0 && w.GoalPhases[idx].Intervals[n-1].End != nil && SameDay(w.GoalPhases[idx].Intervals[n-1].End.Time, day, loc) {
		w.GoalPhases[idx].Intervals[n-1].End = nil
	} else {
		w.GoalPhases[idx].Intervals = append(w.GoalPhases[idx].Intervals, GoalPhaseInterval{Start: NewAppleTime(day)})
	}
	w.ActivePhaseID = ptrStr(id)
	return true
}

func (w *WorkspaceData) EndPhase(id string, now time.Time, loc *time.Location) bool {
	idx := -1
	for i, p := range w.GoalPhases {
		if p.ID == id {
			idx = i
			break
		}
	}
	if idx < 0 || w.GoalPhases[idx].IsEnded() {
		return false
	}
	day := StartOfDay(now, loc)
	n := len(w.GoalPhases[idx].Intervals)
	if n > 0 && w.GoalPhases[idx].Intervals[n-1].End == nil {
		start := StartOfDay(w.GoalPhases[idx].Intervals[n-1].Start.Time, loc)
		end := day
		if end.Before(start) {
			end = start
		}
		at := NewAppleTime(end)
		w.GoalPhases[idx].Intervals[n-1].End = &at
	} else if n == 0 {
		at := NewAppleTime(day)
		w.GoalPhases[idx].Intervals = append(w.GoalPhases[idx].Intervals, GoalPhaseInterval{Start: at, End: &at})
	}
	at := NewAppleTime(day)
	w.GoalPhases[idx].EndedAt = &at
	if w.ActivePhaseID != nil && *w.ActivePhaseID == id {
		switched := false
		for _, p := range w.GoalPhases {
			if !p.IsEnded() {
				w.ActivatePhase(p.ID, now, loc)
				switched = true
				break
			}
		}
		if !switched {
			w.ActivePhaseID = nil
		}
	}
	return true
}

func (w *WorkspaceData) ReopenPhase(id string, activate bool, now time.Time, loc *time.Location) bool {
	idx := -1
	for i, p := range w.GoalPhases {
		if p.ID == id {
			idx = i
			break
		}
	}
	if idx < 0 || !w.GoalPhases[idx].IsEnded() {
		return false
	}
	w.GoalPhases[idx].EndedAt = nil
	if activate || w.ActivePhase() == nil {
		return w.ActivatePhase(id, now, loc)
	}
	return true
}

func (w *WorkspaceData) DeletePhase(id string, now time.Time, loc *time.Location) bool {
	idx := -1
	for i, p := range w.GoalPhases {
		if p.ID == id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return false
	}
	w.GoalPhases = slices.Delete(w.GoalPhases, idx, idx+1)
	if len(w.GoalPhases) == 0 {
		w.GoalPhases = nil
	}
	for i := range w.Tasks {
		if len(w.Tasks[i].PhaseIDs) > 0 {
			var keep []string
			for _, pid := range w.Tasks[i].PhaseIDs {
				if pid != id {
					keep = append(keep, pid)
				}
			}
			w.Tasks[i].PhaseIDs = keep
		}
	}
	if w.ActivePhaseID != nil && *w.ActivePhaseID == id {
		w.ActivePhaseID = nil
		for _, p := range w.GoalPhases {
			if !p.IsEnded() {
				w.ActivatePhase(p.ID, now, loc)
				break
			}
		}
	}
	return true
}

type PhaseStats struct {
	StudiedDays      int `json:"studiedDays"`
	Met              int `json:"met"`
	Excellent        int `json:"excellent"`
	Missed           int `json:"missed"`
	Leave            int `json:"leave"`
	Rest             int `json:"rest"`
	BoundTaskCount   int `json:"boundTaskCount"`
	GeneralTaskCount int `json:"generalTaskCount"`
}

func (w *WorkspaceData) StudiedDayCountForPhase(phaseID string, loc *time.Location) int {
	var phase *GoalPhase
	for i := range w.GoalPhases {
		if w.GoalPhases[i].ID == phaseID {
			phase = &w.GoalPhases[i]
			break
		}
	}
	if phase == nil {
		return 0
	}
	taskPhases := make(map[string][]string, len(w.Tasks))
	for _, t := range w.Tasks {
		taskPhases[t.ID] = t.PhaseIDs
	}
	keys := make(map[string]bool)
	for _, rec := range w.DayRecords {
		if SameDay(rec.Date.Time, w.CurrentDay.Time, loc) {
			continue
		}
		day := StartOfDay(rec.Date.Time, loc)
		inPhase := false
		for _, iv := range phase.Intervals {
			if iv.Contains(day, loc) {
				inPhase = true
				break
			}
		}
		for _, row := range rec.Tasks {
			if !rec.HasProgress(row) || row.Completed <= 0 {
				continue
			}
			assigned := taskPhases[row.ID]
			if slices.Contains(assigned, phaseID) || (len(assigned) == 0 && inPhase) {
				keys[DayKey(day, loc)] = true
				break
			}
		}
	}
	todayRec := w.CurrentLearningRecord(loc)
	isActive := w.ActivePhase() != nil && w.ActivePhase().ID == phaseID
	for _, row := range todayRec.Tasks {
		if !todayRec.HasProgress(row) || row.Completed <= 0 {
			continue
		}
		assigned := taskPhases[row.ID]
		if slices.Contains(assigned, phaseID) || (len(assigned) == 0 && isActive) {
			keys[DayKey(w.CurrentDay.Time, loc)] = true
			break
		}
	}
	return len(keys)
}

func (w *WorkspaceData) PhaseStatsFor(phaseID string, loc *time.Location) PhaseStats {
	var phase *GoalPhase
	for i := range w.GoalPhases {
		if w.GoalPhases[i].ID == phaseID {
			phase = &w.GoalPhases[i]
			break
		}
	}
	if phase == nil {
		return PhaseStats{}
	}
	var st PhaseStats
	tally := func(s DayStatus) {
		switch s {
		case DayStatusComplete:
			st.Met++
		case DayStatusExcellent:
			st.Excellent++
		case DayStatusMissed:
			st.Missed++
		case DayStatusLeave:
			st.Leave++
		case DayStatusRest:
			st.Rest++
		}
	}
	todayKey := DayKey(w.CurrentDay.Time, loc)
	if ap := w.ActivePhase(); ap != nil && ap.ID == phaseID {
		ts := w.CurrentLearningRecord(loc).Status()
		if ts != DayStatusMissed {
			tally(ts)
		}
	}
	for k, s := range w.History {
		if k == todayKey {
			continue
		}
		d, ok := ParseDayKey(k, loc)
		if !ok {
			continue
		}
		for _, iv := range phase.Intervals {
			if iv.Contains(d, loc) {
				tally(s)
				break
			}
		}
	}
	for _, t := range w.Tasks {
		if !t.IsLearningActive() {
			continue
		}
		if len(t.PhaseIDs) == 0 {
			st.GeneralTaskCount++
		} else if slices.Contains(t.PhaseIDs, phaseID) {
			st.BoundTaskCount++
		}
	}
	st.StudiedDays = w.StudiedDayCountForPhase(phaseID, loc)
	return st
}
