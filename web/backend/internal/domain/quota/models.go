package quota

import "strings"

type DayStatus string

const (
	DayStatusComplete  DayStatus = "complete"
	DayStatusMissed    DayStatus = "missed"
	DayStatusLeave     DayStatus = "leave"
	DayStatusRest      DayStatus = "rest"
	DayStatusNeutral   DayStatus = "neutral"
	DayStatusExcellent DayStatus = "extra" // Preserves macOS CodingKeys
)

type TaskUnit string

const (
	TaskUnitCount   TaskUnit = "count"
	TaskUnitMinutes TaskUnit = "minutes"
)

func (u TaskUnit) IncrementStep() int {
	if u == TaskUnitMinutes {
		return 5
	}
	return 1
}

type TaskOptionAction string

const (
	TaskOptionActionNone      TaskOptionAction = "none"
	TaskOptionActionInterview TaskOptionAction = "interview"
	TaskOptionActionMemorize  TaskOptionAction = "memorize"
)

type TaskOption struct {
	ID     string           `json:"id"`
	Title  string           `json:"title"`
	Action TaskOptionAction `json:"action"`
}

type TaskOptionProgress struct {
	ID        string `json:"id"`
	Title     string `json:"title"`
	Completed int    `json:"completed"`
}

type TaskOptionAllocation struct {
	TaskID      string   `json:"taskID"`
	Unit        TaskUnit `json:"unit"`
	CountUnit   *string  `json:"countUnit,omitempty"`
	OptionID    string   `json:"optionID"`
	OptionTitle string   `json:"optionTitle"`
	Amount      int      `json:"amount"`
}

func (a TaskOptionAllocation) UnitKey() string {
	return UnitKey(a.Unit, a.CountUnit)
}

type TaskLearningState string

const (
	TaskLearningStatePaused   TaskLearningState = "paused"
	TaskLearningStateFinished TaskLearningState = "finished"
)

type TaskLifecycleAction string

const (
	TaskLifecyclePaused   TaskLifecycleAction = "paused"
	TaskLifecycleFinished TaskLifecycleAction = "finished"
	TaskLifecycleResumed  TaskLifecycleAction = "resumed"
)

type TaskLifecycleRecord struct {
	ID          string              `json:"id"`
	TaskID      string              `json:"taskID"`
	Title       string              `json:"title"`
	Date        AppleTime           `json:"date"`
	Action      TaskLifecycleAction `json:"action"`
	Unit        TaskUnit            `json:"unit"`
	CountUnit   *string             `json:"countUnit,omitempty"`
	Completed   int                 `json:"completed"`
	TotalTarget int                 `json:"totalTarget"`
	CarryOver   int                 `json:"carryOver"`
}

type TaskNote struct {
	ID        string    `json:"id"`
	TaskID    string    `json:"taskID"`
	Title     string    `json:"title"`
	Day       AppleTime `json:"day"`
	Content   string    `json:"content"`
	UpdatedAt AppleTime `json:"updatedAt"`
}

type TaskCategory struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

type LeaveRecord struct {
	ID           string    `json:"id"`
	Start        AppleTime `json:"start"`
	Days         int       `json:"days"`
	Reason       string    `json:"reason"`
	CarryForward bool      `json:"carryForward"`
}

type TaskWorkUnitTotal struct {
	Unit      TaskUnit `json:"unit"`
	CountUnit *string  `json:"countUnit,omitempty"`
	Total     int      `json:"total"`
}

func NormalizedCountUnit(unit TaskUnit, countUnit *string) *string {
	if unit != TaskUnitCount || countUnit == nil {
		return nil
	}
	trimmed := strings.TrimSpace(*countUnit)
	if trimmed == "" {
		return nil
	}
	return &trimmed
}

func UnitKey(unit TaskUnit, countUnit *string) string {
	cu := NormalizedCountUnit(unit, countUnit)
	if cu == nil {
		return string(unit) + "|"
	}
	return string(unit) + "|" + *cu
}

func (u TaskWorkUnitTotal) ID() string {
	return UnitKey(u.Unit, u.CountUnit)
}

type TaskWorkConversion struct {
	TaskID         string            `json:"taskID"`
	ThroughDay     AppleTime         `json:"throughDay"`
	Source         TaskWorkUnitTotal `json:"source"`
	Unit           TaskUnit          `json:"unit"`
	CountUnit      *string           `json:"countUnit,omitempty"`
	ConvertedTotal int               `json:"convertedTotal"`
}

type TaskWorkConversionInput struct {
	Source         TaskWorkUnitTotal `json:"source"`
	ConvertedTotal int               `json:"convertedTotal"`
}
