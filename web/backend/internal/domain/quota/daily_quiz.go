package quota

import (
	"errors"
	"math"
	"sort"
	"strings"
	"time"
)

var DailyQuizSectionOrder = []string{"项目", "八股", "算法", "实习/正职"}

func DefaultDailyQuizSpec() DailyQuizSpec {
	return DailyQuizSpec{
		ProjectQuota:         3,
		KnowledgeQuota:       5,
		AlgorithmQuota:       2,
		ExperienceQuota:      0,
		ReviewRatioCap:       0.4,
		OnlyMemorizationBank: true,
	}
}

func NormalizeDailyQuizSpec(in DailyQuizSpec) (DailyQuizSpec, error) {
	for _, q := range []int{in.ProjectQuota, in.KnowledgeQuota, in.AlgorithmQuota, in.ExperienceQuota} {
		if q < 0 || q > 100 {
			return DailyQuizSpec{}, errors.New("单项题数需在 0–100 之间")
		}
	}
	total := in.TotalQuota()
	if total < 1 || total > 100 {
		return DailyQuizSpec{}, errors.New("每日小测总题数需在 1–100 之间")
	}
	capRatio := in.ReviewRatioCap
	if math.IsNaN(capRatio) || math.IsInf(capRatio, 0) {
		capRatio = 0.4
	}
	capRatio = math.Round(min(1.0, max(0.0, capRatio))*100) / 100
	cleanList := func(xs []string) []string {
		seen := map[string]bool{}
		var out []string
		for _, raw := range xs {
			s := strings.TrimSpace(raw)
			if s != "" && !seen[s] {
				seen[s] = true
				out = append(out, s)
			}
		}
		sort.Strings(out)
		return out
	}
	return DailyQuizSpec{
		ProjectQuota:         in.ProjectQuota,
		KnowledgeQuota:       in.KnowledgeQuota,
		AlgorithmQuota:       in.AlgorithmQuota,
		ExperienceQuota:      in.ExperienceQuota,
		ReviewRatioCap:       capRatio,
		OnlyMemorizationBank: in.OnlyMemorizationBank,
		ProjectIDs:           cleanList(in.ProjectIDs),
		ExperienceIDs:        cleanList(in.ExperienceIDs),
	}, nil
}

func buildDailyQuizOptions(existing []TaskOption) []TaskOption {
	byTitle := make(map[string]string, len(existing))
	for _, o := range existing {
		byTitle[o.Title] = o.ID
	}
	opts := make([]TaskOption, 0, len(DailyQuizSectionOrder))
	for _, sec := range DailyQuizSectionOrder {
		id := byTitle[sec]
		if id == "" {
			id = NewUUID()
		}
		opts = append(opts, TaskOption{ID: id, Title: sec, Action: TaskOptionActionNone})
	}
	return opts
}

func (w *WorkspaceData) DailyQuizTask() *LearningTask {
	for i := range w.Tasks {
		if w.Tasks[i].IsDailyQuiz() {
			return &w.Tasks[i]
		}
	}
	return nil
}

func (w *WorkspaceData) ConfigureDailyQuiz(in DailyQuizSpec, enabled bool, completionRequired bool, categoryID *string, phaseIDs []string, now time.Time, loc *time.Location) (*LearningTask, error) {
	if len(w.Goals) > 0 && w.SelectedGoal() == nil {
		return nil, errors.New("当前无进行中目标")
	}
	spec, err := NormalizeDailyQuizSpec(in)
	if err != nil {
		return nil, err
	}
	w.AdvanceDay(now, true, loc)
	title := "每日小测"
	if w.Language == "en" {
		title = "Daily Quiz"
	}
	unitLabel := "题"
	if w.Language == "en" {
		unitLabel = "questions"
	}
	total := spec.TotalQuota()

	idx := -1
	for i := range w.Tasks {
		if w.Tasks[i].IsDailyQuiz() {
			idx = i
			break
		}
	}
	if idx < 0 {
		opts := buildDailyQuizOptions(nil)
		t := LearningTask{
			ID:                 NewUUID(),
			Title:              title,
			CategoryID:         categoryID,
			Unit:               TaskUnitCount,
			Target:             total,
			Daily:              true,
			ScheduledDate:      NewAppleTime(now),
			CreatedAt:          NewAppleTime(now),
			ActiveTarget:       ptrInt(total),
			CountUnit:          ptrStr(unitLabel),
			Options:            opts,
			SelectedOptionID:   ptrStr(opts[0].ID),
			CompletionRequired: ptrBool(completionRequired),
			PhaseIDs:           phaseIDs,
			DailyQuiz:          &spec,
		}
		if !enabled {
			st := TaskLearningStatePaused
			at := NewAppleTime(now)
			t.LearningState = &st
			t.StateChangedAt = &at
		}
		w.Tasks = append([]LearningTask{t}, w.Tasks...)
		return &w.Tasks[0], nil
	}

	taskID := w.Tasks[idx].ID
	if !enabled && w.Tasks[idx].IsLearningActive() {
		w.StopLearning(taskID, TaskLearningStatePaused, now, loc)
	} else if enabled && !w.Tasks[idx].IsLearningActive() {
		w.ResumeLearning(taskID, now, loc)
	}
	t := &w.Tasks[idx]
	t.DailyQuiz = &spec
	t.Unit = TaskUnitCount
	t.CountUnit = ptrStr(unitLabel)
	t.Daily = true
	t.Target = total
	t.ActiveTarget = ptrInt(total)
	t.CarryOver = 0
	t.Options = buildDailyQuizOptions(t.Options)
	if t.SelectedOptionID == nil && len(t.Options) > 0 {
		t.SelectedOptionID = ptrStr(t.Options[0].ID)
	}
	t.CompletionRequired = ptrBool(completionRequired)
	if categoryID != nil {
		t.CategoryID = categoryID
	}
	if phaseIDs != nil {
		t.PhaseIDs = phaseIDs
	}
	t.ReconcilePendingAdvance(w.CurrentDay.Time, loc)
	if idx > 0 {
		moved := w.Tasks[idx]
		copy(w.Tasks[1:idx+1], w.Tasks[0:idx])
		w.Tasks[0] = moved
		return &w.Tasks[0], nil
	}
	return &w.Tasks[idx], nil
}

func (w *WorkspaceData) SyncDailyQuizProgress(countsBySection map[string]int, loc *time.Location) bool {
	t := w.DailyQuizTask()
	if t == nil || !t.IsLearningActive() {
		return false
	}
	t.Options = buildDailyQuizOptions(t.Options)
	optValues := make(map[string]int, len(t.Options))
	for _, opt := range t.Options {
		if c := countsBySection[opt.Title]; c > 0 {
			optValues[opt.ID] = c
		}
	}
	return w.SetOptionProgress(t.ID, optValues, loc)
}
