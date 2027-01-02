package quota

type GoalRecordKind string

const (
	GoalRecordCreated      GoalRecordKind = "created"
	GoalRecordNote         GoalRecordKind = "note"
	GoalRecordFinished     GoalRecordKind = "finished"
	GoalRecordPhaseChanged GoalRecordKind = "phaseChanged"
	GoalRecordPhaseEnded   GoalRecordKind = "phaseEnded"
)

type GoalRecord struct {
	ID      string         `json:"id"`
	Date    AppleTime      `json:"date"`
	Kind    GoalRecordKind `json:"kind"`
	Content string         `json:"content"`
}

type GoalPhaseInterval struct {
	Start AppleTime  `json:"start"`
	End   *AppleTime `json:"end,omitempty"`
}

type GoalPhase struct {
	ID        string              `json:"id"`
	Name      string              `json:"name"`
	Note      *string             `json:"note,omitempty"`
	Intervals []GoalPhaseInterval `json:"intervals"`
	EndedAt   *AppleTime          `json:"endedAt,omitempty"`
}

func (p GoalPhase) IsEnded() bool { return p.EndedAt != nil }

type LearningGoal struct {
	ID          string         `json:"id"`
	Title       string         `json:"title"`
	CreatedAt   AppleTime      `json:"createdAt"`
	CompletedAt *AppleTime     `json:"completedAt,omitempty"`
	Records     []GoalRecord   `json:"records"`
	Workspace   *GoalWorkspace `json:"workspace,omitempty"`
}

func (g LearningGoal) IsComplete() bool { return g.CompletedAt != nil }

type GoalWorkspace struct {
	Categories             []TaskCategory               `json:"categories"`
	Tasks                  []LearningTask               `json:"tasks"`
	Leaves                 []LeaveRecord                `json:"leaves"`
	History                map[string]DayStatus         `json:"history"`
	CurrentDay             AppleTime                    `json:"currentDay"`
	TaskLifecycleRecords   []TaskLifecycleRecord        `json:"taskLifecycleRecords,omitempty"`
	TaskNotes              []TaskNote                   `json:"taskNotes,omitempty"`
	DayRecords             map[string]DayLearningRecord `json:"dayRecords,omitempty"`
	TaskWorkConversions    []TaskWorkConversion         `json:"taskWorkConversions,omitempty"`
	TaskOptionAllocations  []TaskOptionAllocation       `json:"taskOptionAllocations,omitempty"`
	RestDays               []string                     `json:"restDays,omitempty"`
	RestPromptDismissedDay *string                      `json:"restPromptDismissedDay,omitempty"`
	GoalPhases             []GoalPhase                  `json:"goalPhases,omitempty"`
	ActivePhaseID          *string                      `json:"activePhaseID,omitempty"`
}

type DailyQuizSpec struct {
	ProjectQuota         int      `json:"projectQuota"`
	KnowledgeQuota       int      `json:"knowledgeQuota"`
	AlgorithmQuota       int      `json:"algorithmQuota"`
	ExperienceQuota      int      `json:"experienceQuota"`
	ReviewRatioCap       float64  `json:"reviewRatioCap"`
	OnlyMemorizationBank bool     `json:"onlyMemorizationBank"`
	ProjectIDs           []string `json:"projectIDs,omitempty"`
	ExperienceIDs        []string `json:"experienceIDs,omitempty"`
}

func (s DailyQuizSpec) TotalQuota() int {
	return max(0, s.ProjectQuota) + max(0, s.KnowledgeQuota) + max(0, s.AlgorithmQuota) + max(0, s.ExperienceQuota)
}

type LearningTask struct {
	ID                 string             `json:"id"`
	Title              string             `json:"title"`
	CategoryID         *string            `json:"categoryID,omitempty"`
	Unit               TaskUnit           `json:"unit"`
	Target             int                `json:"target"`
	GoalTarget         *int               `json:"recommendedTarget,omitempty"`
	Daily              bool               `json:"daily"`
	ScheduledDate      AppleTime          `json:"scheduledDate"`
	CreatedAt          AppleTime          `json:"createdAt"`
	Completed          int                `json:"completed"`
	CarryOver          int                `json:"carryOver"`
	ActiveTarget       *int               `json:"activeTarget,omitempty"`
	LearningState      *TaskLearningState `json:"learningState,omitempty"`
	StateChangedAt     *AppleTime         `json:"stateChangedAt,omitempty"`
	CountUnit          *string            `json:"countUnit,omitempty"`
	AdvanceCredit      *int               `json:"advanceCredit,omitempty"`
	AdvanceDate        *AppleTime         `json:"advanceDate,omitempty"`
	ActiveAdvance      *int               `json:"activeAdvance,omitempty"`
	AdvanceSent        *int               `json:"advanceSent,omitempty"`
	Options            []TaskOption       `json:"options,omitempty"`
	SelectedOptionID   *string            `json:"selectedOptionID,omitempty"`
	OptionCompleted    UUIDIntMap         `json:"optionCompleted,omitempty"`
	CompletionRequired *bool              `json:"completionRequired,omitempty"`
	PhaseIDs           []string           `json:"phaseIDs,omitempty"`
	DailyQuiz          *DailyQuizSpec     `json:"dailyQuiz,omitempty"`
}

func (t LearningTask) IsDailyQuiz() bool { return t.DailyQuiz != nil }

type DayTaskRecord struct {
	ID                 string               `json:"id"`
	Title              string               `json:"title"`
	Unit               TaskUnit             `json:"unit"`
	CountUnit          *string              `json:"countUnit,omitempty"`
	Baseline           int                  `json:"baseline"`
	Goal               *int                 `json:"goal,omitempty"`
	CarryOver          int                  `json:"carryOver"`
	Completed          int                  `json:"completed"`
	ProgressRecorded   *bool                `json:"progressRecorded,omitempty"`
	AdvanceSent        *int                 `json:"advanceSent,omitempty"`
	AdvanceReceived    *int                 `json:"advanceReceived,omitempty"`
	CompletionRequired *bool                `json:"completionRequired,omitempty"`
	Options            []TaskOption         `json:"options,omitempty"`
	OptionProgress     []TaskOptionProgress `json:"optionProgress,omitempty"`
}

type DayLearningRecord struct {
	Date           AppleTime      `json:"date"`
	Tasks          []DayTaskRecord `json:"tasks"`
	OnLeave        bool           `json:"onLeave"`
	SkipFreshQuota bool           `json:"skipFreshQuota"`
	Inferred       bool           `json:"inferred"`
	UpdatedAt      *AppleTime     `json:"updatedAt,omitempty"`
	LegacyCredit   UUIDIntMap     `json:"legacyCredit,omitempty"`
	OriginalStatus *DayStatus     `json:"originalStatus,omitempty"`
	DeletedTaskIDs []string       `json:"deletedTaskIDs,omitempty"`
	OnRest         *bool          `json:"onRest,omitempty"`
}

type WorkspaceData struct {
	Version                   int                          `json:"version"`
	Language                  string                       `json:"language"`
	Categories                []TaskCategory               `json:"categories"`
	Tasks                     []LearningTask               `json:"tasks"`
	Leaves                    []LeaveRecord                `json:"leaves"`
	History                   map[string]DayStatus         `json:"history"`
	CurrentDay                AppleTime                    `json:"currentDay"`
	TaskLifecycleRecords      []TaskLifecycleRecord        `json:"taskLifecycleRecords,omitempty"`
	TaskNotes                 []TaskNote                   `json:"taskNotes,omitempty"`
	DayRecords                map[string]DayLearningRecord `json:"dayRecords,omitempty"`
	TaskWorkConversions       []TaskWorkConversion         `json:"taskWorkConversions,omitempty"`
	TaskOptionAllocations     []TaskOptionAllocation       `json:"taskOptionAllocations,omitempty"`
	StudyDaysBeforeCurrentDay *int                         `json:"studyDaysBeforeCurrentDay,omitempty"`
	Goals                     []LearningGoal               `json:"goals"`
	SelectedGoalID            *string                      `json:"selectedGoalID,omitempty"`
	RestDays                  []string                     `json:"restDays,omitempty"`
	RestPromptDismissedDay    *string                      `json:"restPromptDismissedDay,omitempty"`
	GoalPhases                []GoalPhase                  `json:"goalPhases,omitempty"`
	ActivePhaseID             *string                      `json:"activePhaseID,omitempty"`
}
