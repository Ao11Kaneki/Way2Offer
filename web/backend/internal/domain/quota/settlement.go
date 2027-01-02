package quota

import (
	"math"
	"slices"
	"sort"
	"strings"
	"time"
)

func NewDefaultWorkspace(now time.Time, loc *time.Location) WorkspaceData {
	day := StartOfDay(now, loc)
	w := WorkspaceData{
		Version:    2,
		Language:   "zh",
		Categories: []TaskCategory{},
		Tasks:      []LearningTask{},
		Leaves:     []LeaveRecord{},
		History:    map[string]DayStatus{},
		CurrentDay: NewAppleTime(day),
	}
	w.AdoptLegacyGoal(now)
	return w
}

func (w *WorkspaceData) AdvanceDay(now time.Time, recordDetails bool, loc *time.Location) {
	today := StartOfDay(now, loc)
	w.CurrentDay = NewAppleTime(StartOfDay(w.CurrentDay.Time, loc))
	if !w.CurrentDay.Time.Before(today) {
		return
	}
	if w.History == nil {
		w.History = make(map[string]DayStatus)
	}
	for w.CurrentDay.Time.Before(today) {
		day := w.CurrentDay.Time
		leave := w.LeaveOn(day, loc)
		rest := leave == nil && w.IsRestDay(day, loc)
		record := w.CurrentLearningRecord(loc)
		if w.StudyDaysBeforeCurrentDay != nil && record.HasStudyActivity() {
			v := *w.StudyDaysBeforeCurrentDay + 1
			w.StudyDaysBeforeCurrentDay = &v
		}
		key := DayKey(day, loc)
		if recordDetails {
			if w.DayRecords == nil {
				w.DayRecords = make(map[string]DayLearningRecord)
			}
			w.DayRecords[key] = record
		}
		w.History[key] = record.Status()
		recordedIDs := make(map[string]bool, len(record.Tasks))
		for _, r := range record.Tasks {
			recordedIDs[r.ID] = true
		}
		skipFresh := (leave != nil && !leave.CarryForward) || rest
		for i := range w.Tasks {
			task := w.Tasks[i]
			w.Tasks[i].AdvanceSent = nil
			if !task.IsLearningActive() || !recordedIDs[task.ID] {
				continue
			}
			if task.IsDailyQuiz() {
				w.Tasks[i].CarryOver = 0
			} else if task.IsActionable(day, loc) {
				req := w.IsTaskRequiredInCurrentPhase(task)
				w.Tasks[i].CarryOver = NewDayTaskRecord(task, &req).OutgoingCarry(skipFresh)
			}
			w.Tasks[i].Completed = 0
			w.Tasks[i].OptionCompleted = nil
		}
		next := AddDays(day, 1, loc)
		w.CurrentDay = NewAppleTime(next)
		for i := range w.Tasks {
			task := w.Tasks[i]
			if task.IsLearningActive() {
				scheduled := task.IsScheduled(next, loc)
				if scheduled {
					w.Tasks[i].ActiveTarget = ptrInt(task.Target)
				} else {
					w.Tasks[i].ActiveTarget = ptrInt(0)
				}
				appliesToday := scheduled && task.Daily && task.AdvanceDate != nil && SameDay(task.AdvanceDate.Time, next, loc)
				if appliesToday && task.AdvanceCredit != nil && *task.AdvanceCredit > 0 {
					w.Tasks[i].ActiveAdvance = ptrInt(*task.AdvanceCredit)
				} else {
					w.Tasks[i].ActiveAdvance = nil
				}
			}
			w.Tasks[i].AdvanceCredit = nil
			w.Tasks[i].AdvanceDate = nil
		}
	}
}

func (w *WorkspaceData) RestoreStoppedLearningHistory(loc *time.Location) bool {
	changed := false
	for _, task := range w.Tasks {
		if task.IsLearningActive() || task.Completed <= 0 || task.StateChangedAt == nil {
			continue
		}
		stopped := task.StateChangedAt.Time
		if !stopped.Before(w.CurrentDay.Time) {
			continue
		}
		matched := false
		for _, lr := range w.TaskLifecycleRecords {
			if lr.TaskID == task.ID && lr.Date.Time.Equal(stopped) && lr.Action != TaskLifecycleResumed &&
				lr.Unit == task.Unit && equalStrPtr(lr.CountUnit, task.CountUnit) &&
				lr.Completed == task.Completed && lr.TotalTarget == task.TotalTarget() && lr.CarryOver == task.CarryOver {
				matched = true
				break
			}
		}
		if !matched {
			continue
		}
		key := DayKey(stopped, loc)
		rec, ok := w.DayRecords[key]
		if !ok || rec.Inferred || slices.Contains(rec.DeletedTaskIDs, task.ID) {
			continue
		}
		exists := false
		for _, r := range rec.Tasks {
			if r.ID == task.ID {
				exists = true
				break
			}
		}
		if exists {
			continue
		}
		rec.Tasks = append(rec.Tasks, NewDayTaskRecord(task, nil))
		w.DayRecords[key] = rec
		if w.History == nil {
			w.History = make(map[string]DayStatus)
		}
		w.History[key] = rec.Status()
		changed = true
	}
	return changed
}

func equalStrPtr(a, b *string) bool {
	if a == nil && b == nil {
		return true
	}
	if a == nil || b == nil {
		return false
	}
	return *a == *b
}

func (w *WorkspaceData) TodayTasks(loc *time.Location) []LearningTask {
	var out []LearningTask
	for _, t := range w.Tasks {
		if t.IsActionable(w.CurrentDay.Time, loc) {
			out = append(out, t)
		}
	}
	return out
}

func (w *WorkspaceData) Baseline(loc *time.Location) []LearningTask {
	var out []LearningTask
	for _, t := range w.TodayTasks(loc) {
		if w.IsTaskRequiredInCurrentPhase(t) && (t.EffectiveActiveTarget() > 0 || t.TotalTarget() > 0) {
			out = append(out, t)
		}
	}
	return out
}

func (w *WorkspaceData) Progress(loc *time.Location) float64 {
	base := w.Baseline(loc)
	if len(base) == 0 {
		return 0
	}
	sum := 0.0
	for _, t := range base {
		sum += t.Progress()
	}
	return sum / float64(len(base))
}

type StatusCounts struct {
	Studied   int `json:"studied"`
	Met       int `json:"met"`
	Excellent int `json:"excellent"`
	Missed    int `json:"missed"`
	Leave     int `json:"leave"`
	Rest      int `json:"rest"`
}

func (w *WorkspaceData) PastStudyDayCount(loc *time.Location) int {
	if w.StudyDaysBeforeCurrentDay != nil {
		return *w.StudyDaysBeforeCurrentDay
	}
	keys := make(map[string]bool)
	for _, rec := range w.DayRecords {
		if rec.Date.Time.Before(w.CurrentDay.Time) && rec.HasStudyActivity() {
			keys[DayKey(rec.Date.Time, loc)] = true
		}
	}
	return len(keys)
}

func (w *WorkspaceData) StudiedDayCount(loc *time.Location) int {
	add := 0
	if w.CurrentLearningRecord(loc).HasStudyActivity() {
		add = 1
	}
	return w.PastStudyDayCount(loc) + add
}

func (w *WorkspaceData) StatusCounts(loc *time.Location) StatusCounts {
	todayKey := DayKey(w.CurrentDay.Time, loc)
	todayRec := w.CurrentLearningRecord(loc)
	ts := todayRec.Status()
	var c StatusCounts
	switch ts {
	case DayStatusComplete:
		c.Met = 1
	case DayStatusExcellent:
		c.Excellent = 1
	case DayStatusLeave:
		c.Leave = 1
	case DayStatusRest:
		c.Rest = 1
	}
	for k, st := range w.History {
		if k == todayKey {
			continue
		}
		switch st {
		case DayStatusComplete:
			c.Met++
		case DayStatusExcellent:
			c.Excellent++
		case DayStatusMissed:
			c.Missed++
		case DayStatusLeave:
			c.Leave++
		case DayStatusRest:
			c.Rest++
		}
	}
	c.Studied = w.StudiedDayCount(loc)
	return c
}

type LearningPeriod struct {
	StartDay string `json:"startDay"`
	Days     int    `json:"days"`
}

func (w *WorkspaceData) LearningPeriodFor(createdAt *time.Time, loc *time.Location) LearningPeriod {
	today := StartOfDay(w.CurrentDay.Time, loc)
	start := today
	if createdAt != nil {
		c := StartOfDay(*createdAt, loc)
		if c.Before(start) {
			start = c
		}
	}
	for _, t := range w.Tasks {
		d := StartOfDay(t.CreatedAt.Time, loc)
		if d.Before(start) {
			start = d
		}
	}
	for _, rec := range w.DayRecords {
		d := StartOfDay(rec.Date.Time, loc)
		if d.Before(start) {
			start = d
		}
	}
	startKey := DayKey(start, loc)
	minKey := ""
	for k := range w.History {
		if minKey == "" || k < minKey {
			minKey = k
		}
	}
	if minKey != "" && minKey < startKey {
		if d, ok := ParseDayKey(minKey, loc); ok {
			start = d
		}
	}
	return LearningPeriod{
		StartDay: DayKey(start, loc),
		Days:     max(1, DaysBetween(start, today, loc)+1),
	}
}

// DistributeProportionally implements Hamilton's largest-remainder method so sum == targetSum.
func DistributeProportionally(weights []int, targetSum int) []int {
	res := make([]int, len(weights))
	if targetSum <= 0 || len(weights) == 0 {
		return res
	}
	sum := 0
	for _, w := range weights {
		if w > 0 {
			sum += w
		}
	}
	if sum <= 0 {
		return res
	}
	type rem struct {
		idx  int
		frac float64
	}
	rems := make([]rem, len(weights))
	floorSum := 0
	for i, w := range weights {
		if w < 0 {
			w = 0
		}
		exact := float64(w) * float64(targetSum) / float64(sum)
		fl := int(math.Floor(exact))
		res[i] = fl
		floorSum += fl
		rems[i] = rem{idx: i, frac: exact - float64(fl)}
	}
	leftover := max(0, targetSum-floorSum)
	sort.Slice(rems, func(i, j int) bool {
		if rems[i].frac == rems[j].frac {
			return rems[i].idx < rems[j].idx
		}
		return rems[i].frac > rems[j].frac
	})
	for i := 0; i < min(leftover, len(rems)); i++ {
		res[rems[i].idx]++
	}
	return res
}

type TaskWorkDay struct {
	DayKey         string               `json:"dayKey"`
	Date           AppleTime            `json:"date"`
	Title          string               `json:"title"`
	Completed      int                  `json:"completed"`
	Unit           TaskUnit             `json:"unit"`
	CountUnit      *string              `json:"countUnit,omitempty"`
	OptionProgress []TaskOptionProgress `json:"optionProgress,omitempty"`
}

type TaskOptionBreakdownItem struct {
	ID              string  `json:"id"`
	OptionID        *string `json:"optionID,omitempty"`
	Title           string  `json:"title"`
	Recorded        int     `json:"recorded"`
	Allocated       int     `json:"allocated"`
	Total           int     `json:"total"`
	IsCurrentOption bool    `json:"isCurrentOption"`
}

type TaskOptionUnitBreakdown struct {
	ID                    string                    `json:"id"`
	Unit                  TaskUnit                  `json:"unit"`
	CountUnit             *string                   `json:"countUnit,omitempty"`
	Total                 int                       `json:"total"`
	Items                 []TaskOptionBreakdownItem `json:"items"`
	UnattributedPool      int                       `json:"unattributedPool"`
	AllocatedTotal        int                       `json:"allocatedTotal"`
	RemainingUnattributed int                       `json:"remainingUnattributed"`
}

type TaskAccumulatedWork struct {
	Days             []TaskWorkDay             `json:"days"`
	TotalsByUnit     []TaskWorkUnitTotal       `json:"totalsByUnit"`
	OptionBreakdowns []TaskOptionUnitBreakdown `json:"optionBreakdowns"`
	ActiveDays       int                       `json:"activeDays"`
}

func (w *WorkspaceData) AccumulatedWorkFor(taskID string, loc *time.Location) TaskAccumulatedWork {
	days := make([]TaskWorkDay, 0)
	for _, rec := range w.DayRecords {
		if SameDay(rec.Date.Time, w.CurrentDay.Time, loc) {
			continue
		}
		dayDate := StartOfDay(rec.Date.Time, loc)
		for _, row := range rec.Tasks {
			if row.ID == taskID && rec.HasProgress(row) && row.Completed > 0 {
				days = append(days, TaskWorkDay{
					DayKey: DayKey(dayDate, loc), Date: NewAppleTime(dayDate),
					Title: row.Title, Completed: row.Completed, Unit: row.Unit,
					CountUnit: row.CountUnit, OptionProgress: row.OptionProgress,
				})
			}
		}
	}
	today := w.CurrentLearningRecord(loc)
	for _, row := range today.Tasks {
		if row.ID == taskID && today.HasProgress(row) && row.Completed > 0 {
			days = append(days, TaskWorkDay{
				DayKey: DayKey(w.CurrentDay.Time, loc), Date: w.CurrentDay,
				Title: row.Title, Completed: row.Completed, Unit: row.Unit,
				CountUnit: row.CountUnit, OptionProgress: row.OptionProgress,
			})
		}
	}
	sort.Slice(days, func(i, j int) bool { return days[i].Date.Time.After(days[j].Date.Time) })

	var conversions []TaskWorkConversion
	for _, c := range w.TaskWorkConversions {
		if c.TaskID == taskID {
			conversions = append(conversions, c)
		}
	}
	var allocations []TaskOptionAllocation
	for _, a := range w.TaskOptionAllocations {
		if a.TaskID == taskID {
			allocations = append(allocations, a)
		}
	}
	var currentOpts []TaskOption
	for _, t := range w.Tasks {
		if t.ID == taskID {
			currentOpts = t.Options
			break
		}
	}
	replayed := replayConversions(days, conversions)
	return TaskAccumulatedWork{
		Days:             days,
		TotalsByUnit:     computeTotalsByUnit(replayed),
		OptionBreakdowns: computeOptionBreakdowns(replayed, currentOpts, allocations),
		ActiveDays:       len(days),
	}
}

func replayConversions(days []TaskWorkDay, conversions []TaskWorkConversion) []TaskWorkDay {
	amounts := append([]TaskWorkDay(nil), days...)
	for _, conv := range conversions {
		if conv.Source.Total <= 0 {
			continue
		}
		srcID := conv.Source.ID()
		var matching []TaskWorkDay
		var remaining []TaskWorkDay
		for _, d := range amounts {
			if !d.Date.Time.After(conv.ThroughDay.Time) && UnitKey(d.Unit, d.CountUnit) == srcID {
				matching = append(matching, d)
			} else {
				remaining = append(remaining, d)
			}
		}
		if len(matching) == 0 {
			continue
		}
		total := 0
		for _, m := range matching {
			total += m.Completed
		}
		newTotal := int(math.Round(float64(total) * float64(conv.ConvertedTotal) / float64(conv.Source.Total)))
		if newTotal > 0 {
			combined := matching[0]
			combined.Date = conv.ThroughDay
			combined.Unit = conv.Unit
			combined.CountUnit = conv.CountUnit
			combined.Completed = newTotal
			combined.OptionProgress = scaleOptionProgress(matching, conv.Source.Total, conv.ConvertedTotal, newTotal)
			remaining = append(remaining, combined)
		}
		amounts = remaining
	}
	return amounts
}

func scaleOptionProgress(rows []TaskWorkDay, srcTotal, convTotal, cappedAt int) []TaskOptionProgress {
	if cappedAt <= 0 || srcTotal <= 0 || convTotal <= 0 {
		return nil
	}
	var order []string
	byID := make(map[string]TaskOptionProgress)
	for _, d := range rows {
		for _, opt := range d.OptionProgress {
			if opt.Completed <= 0 {
				continue
			}
			if cur, ok := byID[opt.ID]; ok {
				cur.Completed += opt.Completed
				byID[opt.ID] = cur
			} else {
				order = append(order, opt.ID)
				byID[opt.ID] = opt
			}
		}
	}
	rawSum := 0
	weights := make([]int, len(order))
	for i, id := range order {
		weights[i] = byID[id].Completed
		rawSum += weights[i]
	}
	if rawSum <= 0 {
		return nil
	}
	targetOptSum := min(cappedAt, int(math.Round(float64(rawSum)*float64(convTotal)/float64(srcTotal))))
	if targetOptSum <= 0 {
		return nil
	}
	scaled := DistributeProportionally(weights, targetOptSum)
	var out []TaskOptionProgress
	for i, id := range order {
		if scaled[i] > 0 {
			opt := byID[id]
			opt.Completed = scaled[i]
			out = append(out, opt)
		}
	}
	return out
}

func computeTotalsByUnit(replayed []TaskWorkDay) []TaskWorkUnitTotal {
	byKey := make(map[string]TaskWorkUnitTotal)
	for _, d := range replayed {
		cu := NormalizedCountUnit(d.Unit, d.CountUnit)
		k := UnitKey(d.Unit, cu)
		cur, ok := byKey[k]
		if !ok {
			cur = TaskWorkUnitTotal{Unit: d.Unit, CountUnit: cu}
		}
		cur.Total += d.Completed
		byKey[k] = cur
	}
	out := make([]TaskWorkUnitTotal, 0, len(byKey))
	for _, v := range byKey {
		out = append(out, v)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID() < out[j].ID() })
	return out
}

func computeOptionBreakdowns(replayed []TaskWorkDay, currentOpts []TaskOption, allocations []TaskOptionAllocation) []TaskOptionUnitBreakdown {
	groups := make(map[string][]TaskWorkDay)
	for _, d := range replayed {
		k := UnitKey(d.Unit, d.CountUnit)
		groups[k] = append(groups[k], d)
	}
	optByID := make(map[string]TaskOption, len(currentOpts))
	optByTitle := make(map[string]TaskOption, len(currentOpts))
	for _, o := range currentOpts {
		optByID[o.ID] = o
		optByTitle[strings.ToLower(strings.TrimSpace(o.Title))] = o
	}
	canonical := func(id, title string) (key string, optID *string, name string) {
		if m, ok := optByID[id]; ok {
			oid := m.ID
			return "id:" + m.ID, &oid, m.Title
		}
		norm := strings.TrimSpace(title)
		if m, ok := optByTitle[strings.ToLower(norm)]; ok {
			oid := m.ID
			return "id:" + m.ID, &oid, m.Title
		}
		if norm == "" {
			norm = title
		}
		return "legacy:" + strings.ToLower(norm), nil, norm
	}

	out := make([]TaskOptionUnitBreakdown, 0, len(groups))
	for unitID, rows := range groups {
		first := rows[0]
		cu := NormalizedCountUnit(first.Unit, first.CountUnit)
		total := 0
		recByKey := make(map[string]int)
		var legacyOrder []string
		legacyTitle := make(map[string]string)
		for _, d := range rows {
			total += d.Completed
			for _, opt := range d.OptionProgress {
				if opt.Completed <= 0 {
					continue
				}
				k, oid, title := canonical(opt.ID, opt.Title)
				recByKey[k] += opt.Completed
				if oid == nil {
					if _, seen := legacyTitle[k]; !seen {
						legacyOrder = append(legacyOrder, k)
						legacyTitle[k] = title
					}
				}
			}
		}
		orderedKeys := make([]string, 0, len(currentOpts)+len(legacyOrder))
		for _, o := range currentOpts {
			orderedKeys = append(orderedKeys, "id:"+o.ID)
		}
		orderedKeys = append(orderedKeys, legacyOrder...)

		rawRec := 0
		for _, v := range recByKey {
			rawRec += v
		}
		if excess := rawRec - total; excess > 0 {
			for i := len(orderedKeys) - 1; i >= 0 && excess > 0; i-- {
				k := orderedKeys[i]
				if val := recByKey[k]; val > 0 {
					take := min(val, excess)
					recByKey[k] = val - take
					excess -= take
				}
			}
		}
		recSum := 0
		for _, v := range recByKey {
			recSum += v
		}
		pool := max(0, total-recSum)

		allocByKey := make(map[string]int)
		for _, a := range allocations {
			if a.UnitKey() == unitID && a.Amount > 0 {
				k, oid, title := canonical(a.OptionID, a.OptionTitle)
				allocByKey[k] += a.Amount
				if oid == nil {
					if _, seen := legacyTitle[k]; !seen {
						legacyOrder = append(legacyOrder, k)
						legacyTitle[k] = title
						orderedKeys = append(orderedKeys, k)
					}
				}
			}
		}
		allocSum := 0
		for _, v := range allocByKey {
			allocSum += v
		}
		if excess := allocSum - pool; excess > 0 {
			for i := len(orderedKeys) - 1; i >= 0 && excess > 0; i-- {
				k := orderedKeys[i]
				if val := allocByKey[k]; val > 0 {
					take := min(val, excess)
					allocByKey[k] = val - take
					excess -= take
				}
			}
		}
		items := make([]TaskOptionBreakdownItem, 0, len(currentOpts)+len(legacyOrder))
		allocTotal := 0
		for _, o := range currentOpts {
			k := "id:" + o.ID
			rec, alc := recByKey[k], allocByKey[k]
			oid := o.ID
			allocTotal += alc
			items = append(items, TaskOptionBreakdownItem{
				ID: k, OptionID: &oid, Title: o.Title,
				Recorded: rec, Allocated: alc, Total: rec + alc, IsCurrentOption: true,
			})
		}
		for _, k := range legacyOrder {
			rec, alc := recByKey[k], allocByKey[k]
			if rec > 0 || alc > 0 {
				allocTotal += alc
				items = append(items, TaskOptionBreakdownItem{
					ID: k, Title: legacyTitle[k],
					Recorded: rec, Allocated: alc, Total: rec + alc, IsCurrentOption: false,
				})
			}
		}
		out = append(out, TaskOptionUnitBreakdown{
			ID: unitID, Unit: first.Unit, CountUnit: cu, Total: total, Items: items,
			UnattributedPool: pool, AllocatedTotal: allocTotal,
			RemainingUnattributed: max(0, pool-allocTotal),
		})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out
}

func (w *WorkspaceData) WorkConversionSources(taskID string, targetUnit TaskUnit, targetCountUnit *string, loc *time.Location) []TaskWorkUnitTotal {
	targetID := UnitKey(targetUnit, targetCountUnit)
	acc := w.AccumulatedWorkFor(taskID, loc)
	var out []TaskWorkUnitTotal
	for _, t := range acc.TotalsByUnit {
		if t.ID() != targetID && t.Total > 0 {
			out = append(out, t)
		}
	}
	return out
}
