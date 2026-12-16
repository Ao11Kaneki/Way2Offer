package syncproto_test

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"testing"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

func TestJCSCanonicalVectors(t *testing.T) {
	in := map[string]any{
		"b":    []any{},
		"a":    nil,
		"\ufb33": 1,
		"\U0001f4cc": "pin", // U+1F4CC surrogate pair 0xD83D 0xDCCC sorts before 0xFB33 in RFC 8785 UTF-16 order
		"html": "<a>&b",
		"neg0": -0.0,
		"int":  float64(42),
	}
	got, err := syncproto.CanonicalJSON(in)
	if err != nil {
		t.Fatalf("CanonicalJSON: %v", err)
	}
	want := `{"a":null,"b":[],"html":"<a>&b","int":42,"neg0":0,"📌":"pin","דּ":1}`
	if string(got) != want {
		t.Fatalf("JCS mismatch:\ngot:  %s\nwant: %s", got, want)
	}
}

func TestWorkspaceSwiftAndWebGoalSwitchedCanonicalEquivalence(t *testing.T) {
	fixtureDir := filepath.Join("testdata", "m0-fixture")
	swiftRaw, err := os.ReadFile(filepath.Join(fixtureDir, "workspace_swift.json"))
	if err != nil {
		t.Fatalf("read swift fixture: %v", err)
	}
	webRaw, err := os.ReadFile(filepath.Join(fixtureDir, "workspace_web_switched_goal.json"))
	if err != nil {
		t.Fatalf("read web fixture: %v", err)
	}
	canonSwift, bytesSwift, shaSwift, err := syncproto.CanonicalizeWorkspace(swiftRaw)
	if err != nil {
		t.Fatalf("canonicalize swift: %v", err)
	}
	_, bytesWeb, shaWeb, err := syncproto.CanonicalizeWorkspace(webRaw)
	if err != nil {
		t.Fatalf("canonicalize web: %v", err)
	}
	if shaSwift != shaWeb || string(bytesSwift) != string(bytesWeb) {
		t.Fatalf("Swift and Web goal-switched workspaces diverged:\nswift(%s): %s\nweb  (%s): %s", shaSwift, bytesSwift, shaWeb, bytesWeb)
	}

	// Apply Swift canonical workspace onto Web device with different language/selectedGoalID/selectedOptionID
	appliedWeb, err := syncproto.ApplyCanonicalWorkspace(canonSwift, webRaw, false)
	if err != nil {
		t.Fatalf("ApplyCanonicalWorkspace(web): %v", err)
	}
	var ws quota.WorkspaceData
	if err := json.Unmarshal(appliedWeb, &ws); err != nil {
		t.Fatalf("unmarshal applied web workspace into quota.WorkspaceData: %v", err)
	}
	if ws.Language != "en" {
		t.Fatalf("expected target language preserved as en, got %q", ws.Language)
	}
	if ws.SelectedGoalID == nil || *ws.SelectedGoalID != "22222222-2222-4222-8222-222222222222" {
		t.Fatalf("expected target selectedGoalID preserved, got %v", ws.SelectedGoalID)
	}
	if ws.StudyDaysBeforeCurrentDay == nil || *ws.StudyDaysBeforeCurrentDay != 999 {
		t.Fatalf("expected local cache field preserved, got %v", ws.StudyDaysBeforeCurrentDay)
	}
	_, _, shaApplied, err := syncproto.CanonicalizeWorkspace(appliedWeb)
	if err != nil || shaApplied != shaSwift {
		t.Fatalf("applied workspace canonical digest changed: got %s want %s err=%v", shaApplied, shaSwift, err)
	}

	// Also verify Swift-format apply round-trips cleanly back to identical canonical digest.
	appliedSwift, err := syncproto.ApplyCanonicalWorkspace(canonSwift, swiftRaw, true)
	if err != nil {
		t.Fatalf("ApplyCanonicalWorkspace(swift): %v", err)
	}
	_, _, shaAppliedSwift, err := syncproto.CanonicalizeWorkspace(appliedSwift)
	if err != nil || shaAppliedSwift != shaSwift {
		t.Fatalf("swift-format applied workspace digest changed: got %s want %s err=%v", shaAppliedSwift, shaSwift, err)
	}
}

func TestUnknownFieldBlocksSyncWriteBack(t *testing.T) {
	bad := []byte(`{"version":2,"language":"zh","categories":[],"tasks":[],"leaves":[],"history":{},"currentDay":818899200,"futureUnclassifiedField":123}`)
	_, _, _, err := syncproto.CanonicalizeWorkspace(bad)
	var ufe *syncproto.UnknownFieldError
	if !errors.As(err, &ufe) || ufe.Field != "futureUnclassifiedField" {
		t.Fatalf("expected UnknownFieldError for futureUnclassifiedField, got %v", err)
	}
	// Apply over a local workspace with an unknown field must also refuse lossy overwrite.
	swiftRaw, _ := os.ReadFile(filepath.Join("testdata", "m0-fixture", "workspace_swift.json"))
	canon, _, _, err := syncproto.CanonicalizeWorkspace(swiftRaw)
	if err != nil {
		t.Fatalf("canonicalize: %v", err)
	}
	if _, err := syncproto.ApplyCanonicalWorkspace(canon, bad, false); !errors.As(err, &ufe) {
		t.Fatalf("expected UnknownFieldError blocking lossy overwrite, got %v", err)
	}
}
