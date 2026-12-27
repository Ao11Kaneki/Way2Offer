package library

import (
	"encoding/json"
	"math"
	"strconv"
	"strings"
	"time"
)

// Record preserves arbitrary JSON keys so Agent/macOS-created fields survive round trips.
type Record map[string]any

func (r Record) Str(key string) string {
	if r == nil {
		return ""
	}
	v, ok := r[key]
	if !ok || v == nil {
		return ""
	}
	if s, ok := v.(string); ok {
		return s
	}
	return ""
}

func (r Record) StrFallback(key, fallback string) string {
	if s := r.Str(key); s != "" {
		return s
	}
	return fallback
}

func (r Record) Bool(key string) bool {
	if r == nil {
		return false
	}
	b, _ := r[key].(bool)
	return b
}

func (r Record) Int(key string) (int, bool) {
	if r == nil {
		return 0, false
	}
	v, ok := r[key]
	if !ok || v == nil {
		return 0, false
	}
	switch n := v.(type) {
	case float64:
		if math.IsNaN(n) || math.IsInf(n, 0) {
			return 0, false
		}
		return int(n), true
	case int:
		return n, true
	case json.Number:
		if i, err := n.Int64(); err == nil {
			return int(i), true
		}
	case string:
		if i, err := strconv.Atoi(strings.TrimSpace(n)); err == nil {
			return i, true
		}
	}
	return 0, false
}

func (r Record) Strings(key string) []string {
	if r == nil {
		return nil
	}
	raw, ok := r[key]
	if !ok || raw == nil {
		return nil
	}
	switch xs := raw.(type) {
	case []string:
		return append([]string(nil), xs...)
	case []any:
		out := make([]string, 0, len(xs))
		for _, item := range xs {
			if s, ok := item.(string); ok && s != "" {
				out = append(out, s)
			}
		}
		return out
	}
	return nil
}

func (r Record) Records(key string) []Record {
	if r == nil {
		return nil
	}
	raw, ok := r[key]
	if !ok || raw == nil {
		return nil
	}
	switch xs := raw.(type) {
	case []Record:
		return xs
	case []any:
		out := make([]Record, 0, len(xs))
		for _, item := range xs {
			if m, ok := item.(map[string]any); ok {
				out = append(out, Record(m))
			}
		}
		return out
	}
	return nil
}

func (r Record) Clone() Record {
	if r == nil {
		return Record{}
	}
	b, err := json.Marshal(r)
	if err != nil {
		return Record{}
	}
	var out Record
	_ = json.Unmarshal(b, &out)
	if out == nil {
		out = Record{}
	}
	return out
}

// ProjectDoc mirrors macOS InterviewProjectDoc (data/project-docs.json).
type ProjectDoc struct {
	ID           string  `json:"id"`
	ProjectID    string  `json:"project_id"`
	Title        string  `json:"title"`
	Mode         string  `json:"mode"` // "copied" | "linked"
	SourcePath   *string `json:"source_path,omitempty"`
	StoredFile   *string `json:"stored_file,omitempty"`
	AddedAt      string  `json:"added_at"`
	UpdatedAt    string  `json:"updated_at,omitempty"`
	SourceCommit string  `json:"source_commit,omitempty"`
}

type ProjectDocsRegistry struct {
	SchemaVersion int          `json:"schema_version"`
	LinkQuestions bool         `json:"link_questions"`
	Documents     []ProjectDoc `json:"documents"`
}

// ExperienceDoc mirrors macOS InterviewExperienceDoc (data/experience-docs.json).
type ExperienceDoc struct {
	ID           string  `json:"id"`
	ExperienceID string  `json:"experience_id"`
	Title        string  `json:"title"`
	Mode         string  `json:"mode"`
	SourcePath   *string `json:"source_path,omitempty"`
	StoredFile   *string `json:"stored_file,omitempty"`
	AddedAt      string  `json:"added_at"`
	UpdatedAt    string  `json:"updated_at,omitempty"`
}

type ExperienceDocsRegistry struct {
	SchemaVersion int             `json:"schema_version"`
	LinkQuestions bool            `json:"link_questions"`
	Documents     []ExperienceDoc `json:"documents"`
}

// Resume mirrors macOS InterviewResume (data/resumes.json).
type Resume struct {
	ID            string `json:"id"`
	Title         string `json:"title"`
	StoredFile    string `json:"stored_file"`
	FileExtension string `json:"file_extension"`
	AddedAt       string `json:"added_at"`
}

type ResumesRegistry struct {
	SchemaVersion int      `json:"schema_version"`
	Resumes       []Resume `json:"resumes"`
}

// QuickNote mirrors macOS QuickNote (quick-notes.json, ISO-8601 dates).
type QuickNote struct {
	ID        string    `json:"id"`
	Title     string    `json:"title"`
	Content   string    `json:"content"`
	DayKey    string    `json:"dayKey"`
	Pinned    bool      `json:"pinned"`
	CreatedAt time.Time `json:"createdAt"`
	UpdatedAt time.Time `json:"updatedAt"`
}

type QuickNoteDocument struct {
	Version int         `json:"version"`
	Notes   []QuickNote `json:"notes"`
}

type CodeTopCompany struct {
	ID   int    `json:"id"`
	Name string `json:"name"`
}

type CodeTopEntry struct {
	CodeTopRank int    `json:"codetop_rank"`
	LeetCodeID  string `json:"leetcode_id"`
	Title       string `json:"title"`
	Difficulty  string `json:"difficulty"`
	Topic       string `json:"topic"`
	Slug        string `json:"slug,omitempty"`
	ExternalURL string `json:"external_url,omitempty"`
	Frequency   int    `json:"frequency,omitempty"`
}

type CodeTopCatalog struct {
	Version     int            `json:"version"`
	Source      string         `json:"source"`
	UpdatedAt   string         `json:"updated_at"`
	CompanyID   int            `json:"company_id,omitempty"`
	CompanyName string         `json:"company_name,omitempty"`
	TotalCount  int            `json:"total_count,omitempty"`
	Questions   []CodeTopEntry `json:"questions"`
}

type Hot100Entry struct {
	Hot100Rank  int    `json:"hot100_rank"`
	Hot100Group string `json:"hot100_group"`
	LeetCodeID  string `json:"leetcode_id"`
	Title       string `json:"title"`
	Difficulty  string `json:"difficulty"`
	Slug        string `json:"slug,omitempty"`
}

type Hot100Catalog struct {
	Version   int           `json:"version"`
	Source    string        `json:"source"`
	UpdatedAt string        `json:"updated_at"`
	Questions []Hot100Entry `json:"questions"`
}

func TechStack(raw string) []string {
	values := []string{}
	for _, v := range strings.FieldsFunc(raw, func(r rune) bool { return strings.ContainsRune(",，/、", r) }) {
		if t := strings.TrimSpace(v); t != "" {
			values = append(values, t)
		}
	}
	return values
}
