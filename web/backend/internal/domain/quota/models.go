package quota

import (
	"encoding/json"
	"fmt"
	"strings"
)

// UUIDIntMap decodes both Swift Codable's flat alternating array for [UUID: Int]
// (["UUID-1", 3, "UUID-2", 5]) and standard JSON objects ({"UUID-1": 3}).
// Marshals as a standard JSON object for Web API consumers.
type UUIDIntMap map[string]int

func (m *UUIDIntMap) UnmarshalJSON(data []byte) error {
	trimmed := strings.TrimSpace(string(data))
	if trimmed == "" || trimmed == "null" {
		*m = nil
		return nil
	}
	if strings.HasPrefix(trimmed, "[") {
		var raw []json.RawMessage
		if err := json.Unmarshal(data, &raw); err != nil {
			return err
		}
		if len(raw)%2 != 0 {
			return fmt.Errorf("invalid Swift dictionary array length %d", len(raw))
		}
		out := make(UUIDIntMap, len(raw)/2)
		for i := 0; i < len(raw); i += 2 {
			var k string
			var v int
			if err := json.Unmarshal(raw[i], &k); err != nil {
				return fmt.Errorf("invalid UUID key at index %d: %w", i, err)
			}
			if err := json.Unmarshal(raw[i+1], &v); err != nil {
				return fmt.Errorf("invalid int value at index %d: %w", i+1, err)
			}
			out[k] = v
		}
		*m = out
		return nil
	}
	var obj map[string]int
	if err := json.Unmarshal(data, &obj); err != nil {
		return err
	}
	*m = UUIDIntMap(obj)
	return nil
}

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
