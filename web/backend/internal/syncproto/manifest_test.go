package syncproto_test

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/backup"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncproto"
)

func TestAllGoPersistedStructFieldsClassified(t *testing.T) {
	m, err := syncproto.DefaultManifest()
	if err != nil {
		t.Fatalf("load manifest: %v", err)
	}
	checks := map[string]reflect.Type{
		"WorkspaceData":         reflect.TypeOf(quota.WorkspaceData{}),
		"GoalWorkspace":         reflect.TypeOf(quota.GoalWorkspace{}),
		"LearningGoal":          reflect.TypeOf(quota.LearningGoal{}),
		"GoalRecord":            reflect.TypeOf(quota.GoalRecord{}),
		"GoalPhase":             reflect.TypeOf(quota.GoalPhase{}),
		"GoalPhaseInterval":     reflect.TypeOf(quota.GoalPhaseInterval{}),
		"TaskCategory":          reflect.TypeOf(quota.TaskCategory{}),
		"LearningTask":          reflect.TypeOf(quota.LearningTask{}),
		"DailyQuizSpec":         reflect.TypeOf(quota.DailyQuizSpec{}),
		"TaskOption":            reflect.TypeOf(quota.TaskOption{}),
		"TaskOptionProgress":    reflect.TypeOf(quota.TaskOptionProgress{}),
		"TaskOptionAllocation":  reflect.TypeOf(quota.TaskOptionAllocation{}),
		"TaskLifecycleRecord":   reflect.TypeOf(quota.TaskLifecycleRecord{}),
		"TaskNote":              reflect.TypeOf(quota.TaskNote{}),
		"LeaveRecord":           reflect.TypeOf(quota.LeaveRecord{}),
		"TaskWorkUnitTotal":     reflect.TypeOf(quota.TaskWorkUnitTotal{}),
		"TaskWorkConversion":    reflect.TypeOf(quota.TaskWorkConversion{}),
		"DayTaskRecord":         reflect.TypeOf(quota.DayTaskRecord{}),
		"DayLearningRecord":     reflect.TypeOf(quota.DayLearningRecord{}),
		"QuickNoteDocument":     reflect.TypeOf(library.QuickNoteDocument{}),
		"QuickNote":             reflect.TypeOf(library.QuickNote{}),
		"ProjectDocsRegistry":   reflect.TypeOf(library.ProjectDocsRegistry{}),
		"ProjectDoc":            reflect.TypeOf(library.ProjectDoc{}),
		"ExperienceDocsRegistry": reflect.TypeOf(library.ExperienceDocsRegistry{}),
		"ExperienceDoc":         reflect.TypeOf(library.ExperienceDoc{}),
		"ResumesRegistry":       reflect.TypeOf(library.ResumesRegistry{}),
		"Resume":                reflect.TypeOf(library.Resume{}),
		"JobDescription":        reflect.TypeOf(interview.JobDescription{}),
		"JobBoard":              reflect.TypeOf(interview.JobBoard{}),
		"JobBoardSheet":         reflect.TypeOf(interview.JobBoardSheet{}),
		"JobBoardOption":        reflect.TypeOf(interview.JobBoardOption{}),
		"JobBoardField":         reflect.TypeOf(interview.JobBoardField{}),
		"JobBoardFilter":        reflect.TypeOf(interview.JobBoardFilter{}),
		"JobApplication":              reflect.TypeOf(interview.JobApplication{}),
		"JobApplicationTimelineEntry": reflect.TypeOf(interview.JobApplicationTimelineEntry{}),
		"JDQuestionMatch":             reflect.TypeOf(interview.JDQuestionMatch{}),
		"Plan":                  reflect.TypeOf(interview.Plan{}),
		"FreeSession":           reflect.TypeOf(interview.FreeSession{}),
		"FreeTurn":              reflect.TypeOf(interview.FreeTurn{}),
		"FreeResultSummary":     reflect.TypeOf(interview.FreeResultSummary{}),
		"FreeQuestionReview":    reflect.TypeOf(interview.FreeQuestionReview{}),
		"FreeFollowUpAnswer":    reflect.TypeOf(interview.FreeFollowUpAnswer{}),
		"FreeWeakNote":          reflect.TypeOf(interview.FreeWeakNote{}),
		"Preferences":           reflect.TypeOf(storage.Preferences{}),
		"AIProfilesDocument":    reflect.TypeOf(ai.ProfilesDocument{}),
		"AIProfile":             reflect.TypeOf(ai.Profile{}),
		"BackupPreferences":     reflect.TypeOf(backup.BackupPreferences{}),
	}
	for entity, typ := range checks {
		rules, ok := m.Entities[entity]
		if !ok {
			t.Fatalf("entity %q missing from field_manifest.json", entity)
		}
		for i := 0; i < typ.NumField(); i++ {
			f := typ.Field(i)
			if !f.IsExported() {
				continue
			}
			tag := f.Tag.Get("json")
			if tag == "-" {
				continue
			}
			name := strings.Split(tag, ",")[0]
			if name == "" {
				name = f.Name
			}
			if _, ok := rules[name]; !ok {
				t.Errorf("unclassified Go persisted field %s.%s (json:%q) — classify it in field_manifest.json", entity, f.Name, name)
			}
		}
	}
}

func TestBankSchemaPropertiesClassified(t *testing.T) {
	m, err := syncproto.DefaultManifest()
	if err != nil {
		t.Fatalf("load manifest: %v", err)
	}
	schemaPath := filepath.Join("..", "..", "assets", "interview-agent", "schemas", "bank.schema.json")
	raw, err := os.ReadFile(schemaPath)
	if err != nil {
		t.Fatalf("read bank.schema.json: %v", err)
	}
	var doc map[string]any
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatalf("parse bank.schema.json: %v", err)
	}
	props := doc["properties"].(map[string]any)
	checkProps := func(entity string, mProps map[string]any) {
		rules := m.Entities[entity]
		for k := range mProps {
			if _, ok := rules[k]; !ok {
				t.Errorf("unclassified schema field %s.%s in bank.schema.json", entity, k)
			}
		}
	}
	checkProps("Bank", props)
	checkProps("BankProject", props["projects"].(map[string]any)["items"].(map[string]any)["properties"].(map[string]any))
	checkProps("BankExperience", props["experiences"].(map[string]any)["items"].(map[string]any)["properties"].(map[string]any))
	qProps := props["questions"].(map[string]any)["items"].(map[string]any)["properties"].(map[string]any)
	checkProps("BankQuestion", qProps)
	checkProps("BankAlgorithmSolution", qProps["solutions"].(map[string]any)["items"].(map[string]any)["properties"].(map[string]any))
	if fuOneOf, ok := qProps["followups"].(map[string]any)["items"].(map[string]any)["oneOf"].([]any); ok {
		for _, opt := range fuOneOf {
			if om, ok := opt.(map[string]any); ok {
				if fp, ok := om["properties"].(map[string]any); ok {
					checkProps("BankFollowup", fp)
				}
			}
		}
	}
	if pl, ok := qProps["practice_links"].(map[string]any); ok {
		checkProps("BankPracticeLink", pl["items"].(map[string]any)["properties"].(map[string]any))
	}
	piProps := props["personal_interviews"].(map[string]any)["items"].(map[string]any)["properties"].(map[string]any)
	checkProps("PersonalInterview", piProps)
	piItemProps := piProps["items"].(map[string]any)["items"].(map[string]any)["properties"].(map[string]any)
	checkProps("PersonalInterviewItem", piItemProps)
	if pf, ok := piItemProps["followups"].(map[string]any); ok {
		if oneOf, ok := pf["items"].(map[string]any)["oneOf"].([]any); ok {
			for _, opt := range oneOf {
				if om, ok := opt.(map[string]any); ok {
					if fp, ok := om["properties"].(map[string]any); ok {
						checkProps("PersonalInterviewFollowup", fp)
					}
				}
			}
		}
	}
	if lf, ok := piItemProps["linked_followups"].(map[string]any); ok {
		checkProps("PersonalInterviewFollowupRef", lf["items"].(map[string]any)["properties"].(map[string]any))
	}
}

func TestImportRecordTimestampFieldsClassified(t *testing.T) {
	raw := []byte(`{"workflow_version":2,"imported_at":"2026-09-01T10:00:00+08:00","practice_count":3,"source":{"name":"2026-09 华为 一面","company":"华为","kind":"interview"},"question_ids":[],"coverage":[],"reviews":[]}`)
	if err := syncproto.ValidateDocument("ImportRecord", raw); err != nil {
		t.Fatalf("expected ImportRecord with imported_at and practice_count to validate: %v", err)
	}
}
