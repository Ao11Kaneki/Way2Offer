package interview

import "way2offer-web/internal/domain/library"

// JobDescription mirrors macOS data/job_descriptions.json (camelCase).
type JobDescription struct {
	ID        string `json:"id"`
	Company   string `json:"company"`
	Role      string `json:"role"`
	Content   string `json:"content"`
	CreatedAt string `json:"createdAt"`
	UpdatedAt string `json:"updatedAt"`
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
	ResultSummary    *FreeResultSummary `json:"resultSummary,omitempty"`
	Source           string             `json:"source,omitempty"` // "inApp" | "externalReceipt"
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
	Round           string   `json:"round"`           // firstRound | secondRound | pressure | coaching
	Topics          []string `json:"topics"`          // project | fundamentals | systemDesign | algorithm
	QuestionCount   int      `json:"questionCount"`   // 3..30
	FollowupDepth   string   `json:"followupDepth"`   // light | standard | deep
	FeedbackMode    string   `json:"feedbackMode"`    // endSummary | perQuestion
	PressureVerify  bool     `json:"pressureVerify"`
	ResumeText      string   `json:"resumeText"`
	ResumeTitle     string   `json:"resumeTitle"`
	JobDescription  string   `json:"jobDescription"`
	ProjectIDs      []string `json:"projectIDs"`
	ExperienceIDs   []string `json:"experienceIDs"`
	ProjectContexts []string `json:"projectContexts"`
	ExpContexts     []string `json:"expContexts"`
	Bank            library.Record
}
