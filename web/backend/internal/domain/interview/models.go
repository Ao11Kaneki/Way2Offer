package interview

import "way2offer-web/internal/domain/library"

// JobDescription mirrors macOS data/job_descriptions.json (camelCase).
type JobDescription struct {
	ID                string            `json:"id"`
	Company           string            `json:"company"`
	Role              string            `json:"role"`
	Content           string            `json:"content"`
	SheetID           string            `json:"sheetId,omitempty"`
	Department        string            `json:"department,omitempty"`
	JobType           string            `json:"jobType,omitempty"`
	Location          string            `json:"location,omitempty"`
	Status            string            `json:"status,omitempty"`
	AppliedDate       string            `json:"appliedDate,omitempty"`
	NextInterviewDate string            `json:"nextInterviewDate,omitempty"`
	Channel           string            `json:"channel,omitempty"`
	URL               string            `json:"url,omitempty"`
	Notes             string            `json:"notes,omitempty"`
	CustomFields      map[string]string `json:"customFields,omitempty"`
	CreatedAt         string            `json:"createdAt"`
	UpdatedAt         string            `json:"updatedAt"`
}

// JobBoardOption defines a single colored option pill (Feishu Bitable style).
type JobBoardOption struct {
	ID    string `json:"id"`
	Label string `json:"label"`
	Color string `json:"color"`
	Stage string `json:"stage,omitempty"` // planned | applied | in_progress | interview | offer | closed
}

// JobBoardSheet defines a sub-table tab (e.g. 暑期实习, 日常实习, 秋招).
type JobBoardSheet struct {
	ID             string            `json:"id"`
	Name           string            `json:"name"`
	Color          string            `json:"color"`
	DefaultJobType string            `json:"defaultJobType,omitempty"`
	Defaults       map[string]string `json:"defaults,omitempty"`
}

// JobBoardField defines a user-created custom column.
type JobBoardField struct {
	ID           string           `json:"id"`
	Name         string           `json:"name"`
	Kind         string           `json:"kind"` // text | note | select | multi_select | date | number | url
	SheetID      string           `json:"sheetId,omitempty"`
	DefaultValue string           `json:"defaultValue,omitempty"`
	Options      []JobBoardOption `json:"options,omitempty"`
}

// JobApplicationTimelineEntry tracks a single dated milestone on an application (e.g. 03-11 初筛, 03-13 一面).
type JobApplicationTimelineEntry struct {
	ID                  string `json:"id"`
	Date                string `json:"date"`
	Label               string `json:"label"`
	StatusID            string `json:"statusId,omitempty"`
	Outcome             string `json:"outcome,omitempty"` // "" | "pending" | "pass" | "fail" | "declined"
	Note                string `json:"note,omitempty"`
	PersonalInterviewID string `json:"personalInterviewId,omitempty"`
}

// JobApplication is an independent application tracker row stored inside data/job_board.json.
type JobApplication struct {
	ID                string                        `json:"id"`
	SheetID           string                        `json:"sheetId"`
	Company           string                        `json:"company"`
	Department        string                        `json:"department,omitempty"`
	Role              string                        `json:"role"`
	Location          string                        `json:"location,omitempty"`
	Status            string                        `json:"status,omitempty"`
	AppliedDate       string                        `json:"appliedDate,omitempty"`
	NextInterviewDate string                        `json:"nextInterviewDate,omitempty"`
	Channel           string                        `json:"channel,omitempty"`
	URL               string                        `json:"url,omitempty"`
	Notes             string                        `json:"notes,omitempty"`
	JDID              string                        `json:"jdId,omitempty"`
	CustomFields      map[string]string             `json:"customFields,omitempty"`
	Timeline          []JobApplicationTimelineEntry `json:"timeline,omitempty"`
	CreatedAt         string                        `json:"createdAt"`
	UpdatedAt         string                        `json:"updatedAt"`
}

// JobBoardFilter defines a persisted column filter rule on the application board.
type JobBoardFilter struct {
	ID     string   `json:"id"`
	Column string   `json:"column"`
	Op     string   `json:"op"` // in | not_in | contains | not_contains | equals | gte | lte | is_empty | is_not_empty
	Values []string `json:"values,omitempty"`
	Value  string   `json:"value,omitempty"`
}

// JobBoard mirrors macOS data/job_board.json (camelCase).
type JobBoard struct {
	SchemaVersion  int               `json:"schemaVersion"`
	Sheets         []JobBoardSheet   `json:"sheets"`
	StatusOptions   []JobBoardOption  `json:"statusOptions"`
	ChannelOptions  []JobBoardOption  `json:"channelOptions"`
	LocationOptions []JobBoardOption  `json:"locationOptions,omitempty"`
	JobTypeOptions  []JobBoardOption  `json:"jobTypeOptions"`
	CustomFields   []JobBoardField   `json:"customFields"`
	Records        []JobApplication  `json:"records"`
	ColumnLabels    map[string]string `json:"columnLabels,omitempty"`
	HiddenColumns   []string          `json:"hiddenColumns,omitempty"`
	ColumnWidths    map[string]int    `json:"columnWidths,omitempty"`
	ColumnOrder     []string          `json:"columnOrder,omitempty"`
	RowDensity      string            `json:"rowDensity,omitempty"` // compact | normal | tall
	SortKey         string            `json:"sortKey,omitempty"`
	SortAscending   *bool             `json:"sortAscending,omitempty"`
	Filters         []JobBoardFilter  `json:"filters,omitempty"`
	UpdatedAt       string            `json:"updatedAt,omitempty"`
}

func DefaultJobBoard() JobBoard {
	return JobBoard{
		SchemaVersion: 1,
		Sheets: []JobBoardSheet{
			{
				ID: "sheet-summer", Name: "暑期实习", Color: "blue", DefaultJobType: "summer_intern",
				Defaults: map[string]string{"status": "applied", "appliedDate": "@today"},
			},
			{
				ID: "sheet-daily", Name: "日常实习", Color: "teal", DefaultJobType: "daily_intern",
				Defaults: map[string]string{"status": "applied", "appliedDate": "@today"},
			},
			{
				ID: "sheet-autumn", Name: "秋招", Color: "purple", DefaultJobType: "autumn_campus",
				Defaults: map[string]string{"status": "applied", "appliedDate": "@today"},
			},
		},
		StatusOptions: []JobBoardOption{
			{ID: "planned", Label: "待投递", Color: "gray", Stage: "planned"},
			{ID: "applied", Label: "已投递", Color: "blue", Stage: "applied"},
			{ID: "written_test", Label: "笔试测评", Color: "indigo", Stage: "in_progress"},
			{ID: "interview_1", Label: "一面", Color: "purple", Stage: "interview"},
			{ID: "interview_2", Label: "二面", Color: "pink", Stage: "interview"},
			{ID: "interview_3", Label: "三面", Color: "orange", Stage: "interview"},
			{ID: "hr", Label: "HR面", Color: "amber", Stage: "interview"},
			{ID: "offer", Label: "Offer", Color: "green", Stage: "offer"},
			{ID: "rejected", Label: "未通过", Color: "red", Stage: "closed"},
		},
		ChannelOptions: []JobBoardOption{
			{ID: "官网", Label: "官网", Color: "blue"},
			{ID: "内推", Label: "内推", Color: "green"},
			{ID: "Boss直聘", Label: "Boss直聘", Color: "teal"},
			{ID: "实习僧", Label: "实习僧", Color: "orange"},
			{ID: "牛客", Label: "牛客", Color: "purple"},
			{ID: "猎聘", Label: "猎聘", Color: "amber"},
		},
		LocationOptions: []JobBoardOption{
			{ID: "北京", Label: "北京", Color: "orange"},
			{ID: "上海", Label: "上海", Color: "blue"},
			{ID: "深圳", Label: "深圳", Color: "teal"},
			{ID: "杭州", Label: "杭州", Color: "green"},
			{ID: "广州", Label: "广州", Color: "amber"},
			{ID: "成都", Label: "成都", Color: "purple"},
			{ID: "南京", Label: "南京", Color: "pink"},
			{ID: "武汉", Label: "武汉", Color: "indigo"},
			{ID: "西安", Label: "西安", Color: "red"},
			{ID: "远程", Label: "远程", Color: "gray"},
		},
		JobTypeOptions: []JobBoardOption{
			{ID: "summer_intern", Label: "暑期实习", Color: "blue"},
			{ID: "daily_intern", Label: "日常实习", Color: "teal"},
			{ID: "autumn_campus", Label: "秋招", Color: "purple"},
			{ID: "spring_campus", Label: "春招", Color: "pink"},
			{ID: "social", Label: "社招", Color: "orange"},
			{ID: "other", Label: "其他", Color: "gray"},
		},
		CustomFields: []JobBoardField{},
		Records:      []JobApplication{},
	}
}

// FreeTurn mirrors FreeAIInterviewTurn (camelCase).
type FreeTurn struct {
	ID        string `json:"id"`
	Role      string `json:"role"` // "assistant" | "user"
	Content   string `json:"content"`
	CreatedAt string `json:"createdAt"`
}

type FreeFollowUpAnswer struct {
	Question string `json:"question"`
	Answer   string `json:"answer"`
}

// FreeQuestionReview mirrors FreeAIInterviewQuestionReview (camelCase).
type FreeQuestionReview struct {
	ID              string               `json:"id"`
	Title           string               `json:"title"`
	Topic           string               `json:"topic,omitempty"`
	Score           *int                 `json:"score,omitempty"`
	AskedQuestion   string               `json:"askedQuestion,omitempty"`
	FollowUps       []string             `json:"followUps,omitempty"`
	FollowUpAnswers []FreeFollowUpAnswer `json:"followUpAnswers,omitempty"`
	CoveredPoints   []string             `json:"coveredPoints,omitempty"`
	AnswerSummary   string               `json:"answerSummary,omitempty"`
	Feedback        string               `json:"feedback,omitempty"`
	Missed          []string             `json:"missed,omitempty"`
	ReferenceAnswer string               `json:"referenceAnswer,omitempty"`
	Improved        string               `json:"improved,omitempty"`
	Mastered        *bool                `json:"mastered,omitempty"`
}

type FreeWeakNote struct {
	ID        string `json:"id"`
	Question  string `json:"question"`
	KeyPoints string `json:"keyPoints"`
}

type FreeResultSummary struct {
	OverallScore        *int                 `json:"overallScore,omitempty"`
	JDMatchScore        *int                 `json:"jdMatchScore,omitempty"`
	HireRecommendation  string               `json:"hireRecommendation,omitempty"`
	Summary             string               `json:"summary,omitempty"`
	JDMatchedHighlights []string             `json:"jdMatchedHighlights,omitempty"`
	JDGapItems          []string             `json:"jdGapItems,omitempty"`
	Questions           []FreeQuestionReview `json:"questions,omitempty"`
	WeakNotes           []FreeWeakNote       `json:"weakNotes,omitempty"`
}

// FreeSession mirrors FreeAIInterviewSession (练习记录/free_sessions/<id>.json, camelCase).
type FreeSession struct {
	ID               string             `json:"id"`
	CreatedAt        string             `json:"createdAt"`
	FinishedAt       string             `json:"finishedAt,omitempty"`
	Role             string             `json:"role"`
	RoundTitle       string             `json:"roundTitle"`
	QuestionCount    int                `json:"questionCount"`
	TopicsSummary    string             `json:"topicsSummary"`
	ResumeTitle      string             `json:"resumeTitle,omitempty"`
	ProfileID        string             `json:"profileID"`
	ProviderName     string             `json:"providerName"`
	ModelName        string             `json:"modelName"`
	SystemPrompt     string             `json:"systemPrompt"`
	Messages         []FreeTurn         `json:"messages"`
	Active           bool               `json:"active"`
	CompanyName      string             `json:"companyName,omitempty"`
	JobDescriptionID string             `json:"jobDescriptionID,omitempty"`
	JobDescription   string             `json:"jobDescription,omitempty"`
	ResultSummary     *FreeResultSummary `json:"resultSummary,omitempty"`
	Source            string             `json:"source,omitempty"` // "inApp" | "externalReceipt"
	PreviousSessionID string             `json:"previousSessionID,omitempty"`
}

// Plan mirrors data/plans/<id>-plan.json (snake_case).
type Plan struct {
	ID      string   `json:"id,omitempty"`
	Title   string   `json:"title"`
	Items   []string `json:"items"`
	Reviews []string `json:"reviews"`
}

// EventGrade & GradePacket mirror way2offer-interview-1 rubric output JSON.
type EventGrade struct {
	EventID  string   `json:"event_id"`
	Score    int      `json:"score"`
	Feedback string   `json:"feedback"`
	Missed   []string `json:"missed"`
	Improved string   `json:"improved"`
}

type GradePacket struct {
	Grades  []EventGrade `json:"grades"`
	Summary string       `json:"summary"`
}

type DueItem struct {
	QuestionID string  `json:"questionID"`
	DisplayID  string  `json:"displayID"`
	Title      string  `json:"title"`
	Section    string  `json:"section"`
	Topic      string  `json:"topic"`
	DueDate    string  `json:"dueDate"`
	LastScore  int     `json:"lastScore"`
	Attempts   int     `json:"attempts"`
	Average    float64 `json:"average"`
}

type WeakItem struct {
	Source          string              `json:"source"` // "bank" | "free" | "external"
	ID              string              `json:"id"`
	DisplayID       string              `json:"displayID,omitempty"`
	SessionID       string              `json:"sessionID,omitempty"`
	SessionTitle    string              `json:"sessionTitle,omitempty"`
	SessionDate     string              `json:"sessionDate,omitempty"`
	Title           string              `json:"title"`
	Section         string              `json:"section,omitempty"`
	Topic           string              `json:"topic,omitempty"`
	Score           int                 `json:"score"`
	Attempts        int                 `json:"attempts,omitempty"`
	FreeReview      *FreeQuestionReview `json:"freeReview,omitempty"`
}

type ExternalPromptConfig struct {
	Company         string   `json:"company"`
	Role            string   `json:"role"`
	Round                string   `json:"round"`           // firstRound | secondRound | thirdRound | pressure | coaching
	Topics               []string `json:"topics"`          // project | fundamentals | systemDesign | algorithm
	QuestionCount        int      `json:"questionCount"`   // 3..30
	FollowupDepth        string   `json:"followupDepth"`   // light | standard | deep
	FeedbackMode         string   `json:"feedbackMode"`    // endSummary | perQuestion
	ExtraFocus           string   `json:"extraFocus"`
	PressureVerify       bool     `json:"pressureVerify"`
	ResumeText           string   `json:"resumeText"`
	ResumeTitle          string   `json:"resumeTitle"`
	JobDescription       string   `json:"jobDescription"`
	ProjectIDs           []string `json:"projectIDs"`
	ExperienceIDs        []string `json:"experienceIDs"`
	ProjectContexts      []string `json:"projectContexts"`
	ExpContexts          []string `json:"expContexts"`
	PreviousRoundContext string   `json:"previousRoundContext"`
	CompanyHintsContext  string   `json:"companyHintsContext"`
	RealInterviewTitle   string   `json:"realInterviewTitle"`
	RealInterviewScript  string   `json:"realInterviewScript"`
	Bank                 library.Record
}
