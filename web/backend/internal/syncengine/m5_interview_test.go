package syncengine_test

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"way2offer-web/internal/syncengine"
)

func readJSONMap(t *testing.T, libDir, rel string) map[string]any {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join(libDir, filepath.FromSlash(rel)))
	if err != nil {
		t.Fatalf("read %s: %v", rel, err)
	}
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatalf("decode %s: %v", rel, err)
	}
	return m
}

func TestM5InProgressSessionResumeIdempotentGradeAndBranchesT16(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)
	c := newPeerWithRemote(t, rem, "devC", "zh", testGoal1, 3)

	sessPath := "练习记录/sessions/2026-12-14-100000-s1.json"
	// 1. Peer A starts active session with Q001 answered; sync to B & C.
	writeLibFile(t, a.eng.LibraryDir(), sessPath, []byte(`{
		"record_version":1,"session_id":"2026-12-14-100000-s1","status":"active",
		"created_at":"2026-12-14T02:00:00Z","role":"后端","sections":["八股"],"mode":"daily",
		"events":[{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:00:00Z","disposition":"answered","answer_text":"空值缓存+布隆过滤器"}]
	}`))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A commit active session failed: %v", err)
	}
	syncAll(t, a, b, c)

	// 2. Concurrent continuation:
	// - B resumes, appends Q002, receives grade for Q001 (score=88) + Q002 (score=92), finishes session!
	// - A concurrently receives duplicate grade for Q001 (score=88) + adds followup Q003 (parent BG-001)!
	writeLibFile(t, b.eng.LibraryDir(), sessPath, []byte(`{
		"record_version":1,"session_id":"2026-12-14-100000-s1","status":"finished",
		"created_at":"2026-12-14T02:00:00Z","finished_at":"2026-12-14T02:20:00Z","role":"后端","sections":["八股"],"mode":"daily",
		"summary":"整体扎实",
		"events":[
			{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:00:00Z","disposition":"answered","answer_text":"空值缓存+布隆过滤器","score":88,"feedback":"完整","graded_at":"2026-12-14T02:19:00Z"},
			{"event_id":"Q002","question_id":"BG-002","title":"MVCC原理","section":"八股","asked_at":"2026-12-14T02:05:00Z","disposition":"answered","answer_text":"ReadView+UndoLog","score":92,"feedback":"清晰","graded_at":"2026-12-14T02:19:00Z"}
		]
	}`))
	writeLibFile(t, a.eng.LibraryDir(), sessPath, []byte(`{
		"record_version":1,"session_id":"2026-12-14-100000-s1","status":"active",
		"created_at":"2026-12-14T02:00:00Z","role":"后端","sections":["八股"],"mode":"daily",
		"events":[
			{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:00:00Z","disposition":"answered","answer_text":"空值缓存+布隆过滤器","score":88,"feedback":"完整","graded_at":"2026-12-14T02:19:00Z"},
			{"event_id":"Q003","parent_question_id":"BG-001","title":"布隆过滤器误判率怎么调？","section":"追问","topic":"追问","asked_at":"2026-12-14T02:06:00Z","disposition":"answered","answer_text":"根据预期元素数和k哈希计算bit数组长度"}
		]
	}`))
	if _, ok, err := b.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("B commit failed: %v", err)
	}
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A commit failed: %v", err)
	}
	syncAll(t, a, b, c)

	for name, eng := range map[string]*syncengine.Engine{"A": a.eng, "B": b.eng, "C": c.eng} {
		doc := readJSONMap(t, eng.LibraryDir(), sessPath)
		if doc["status"] != "finished" || doc["summary"] != "整体扎实" {
			t.Fatalf("%s expected finished session with summary, got %+v", name, doc)
		}
		evs := doc["events"].([]any)
		if len(evs) != 3 {
			t.Fatalf("%s expected 3 deduplicated events (Q001, Q003 followup, Q002), got %d: %+v", name, len(evs), evs)
		}
		// Parent-child ordering check: Q003 (parent BG-001) MUST follow Q001 (BG-001) before Q002!
		if evs[0].(map[string]any)["event_id"] != "Q001" ||
			evs[1].(map[string]any)["event_id"] != "Q003" ||
			evs[2].(map[string]any)["event_id"] != "Q002" {
			t.Fatalf("%s invalid parent-child ordering: %v, %v, %v", name,
				evs[0].(map[string]any)["event_id"], evs[1].(map[string]any)["event_id"], evs[2].(map[string]any)["event_id"])
		}
		if evs[0].(map[string]any)["score"].(float64) != 88 || evs[2].(map[string]any)["score"].(float64) != 92 {
			t.Fatalf("%s grades lost or altered: %+v", name, evs)
		}
		if cs, _ := eng.Conflicts(true); len(cs) != 0 {
			t.Fatalf("%s expected 0 conflicts on idempotent grade + disjoint continuation, got %d", name, len(cs))
		}
	}
}

func TestM5MutuallyExclusiveAnswersPreserveBranchesAndResolve(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)

	sessPath := "练习记录/sessions/2026-12-14-100500-s2.json"
	writeLibFile(t, a.eng.LibraryDir(), sessPath, []byte(`{
		"record_version":1,"session_id":"2026-12-14-100500-s2","status":"active",
		"created_at":"2026-12-14T02:05:00Z","role":"后端","sections":["八股"],"mode":"daily",
		"events":[{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:05:00Z"}]
	}`))
	_, _, _ = a.eng.CommitLibraryScan(false)
	syncAll(t, a, b)

	// Offline A answers Q001 ("答案A", graded 85) + asks Q002(BG-002); offline B answers Q001 ("答案B", ungraded) + asks Q002(OF-003)!
	writeLibFile(t, a.eng.LibraryDir(), sessPath, []byte(`{
		"record_version":1,"session_id":"2026-12-14-100500-s2","status":"active",
		"created_at":"2026-12-14T02:05:00Z","role":"后端","sections":["八股"],"mode":"daily",
		"events":[
			{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:05:00Z","disposition":"answered","answer_text":"答案A","score":85,"graded_at":"2026-12-14T02:09:00Z"},
			{"event_id":"Q002","question_id":"BG-002","title":"A问的题","section":"八股","asked_at":"2026-12-14T02:08:00Z","disposition":"answered","answer_text":"A答2"}
		]
	}`))
	writeLibFile(t, b.eng.LibraryDir(), sessPath, []byte(`{
		"record_version":1,"session_id":"2026-12-14-100500-s2","status":"active",
		"created_at":"2026-12-14T02:05:00Z","role":"后端","sections":["八股"],"mode":"daily",
		"events":[
			{"event_id":"Q001","question_id":"BG-001","title":"缓存穿透","section":"八股","asked_at":"2026-12-14T02:05:00Z","disposition":"answered","answer_text":"答案B"},
			{"event_id":"Q002","question_id":"OF-003","title":"B问的题","section":"项目","asked_at":"2026-12-14T02:08:30Z","disposition":"answered","answer_text":"B答2"}
		]
	}`))
	_, _, _ = a.eng.CommitLibraryScan(false)
	_, _, _ = b.eng.CommitLibraryScan(false)
	syncAll(t, a, b)

	docB := readJSONMap(t, b.eng.LibraryDir(), sessPath)
	evs := docB["events"].([]any)
	// Q001 primary keeps graded score=85 (never wiped!), plus BOTH distinct Q002 questions preserved with unique IDs!
	if len(evs) != 3 {
		t.Fatalf("expected 3 events (Q001 + both distinct Q002 branches), got %d: %+v", len(evs), evs)
	}
	if evs[0].(map[string]any)["score"].(float64) != 85 {
		t.Fatalf("graded Q001 score must not be wiped on concurrent branch: %+v", evs[0])
	}
	cs, _ := b.eng.Conflicts(true)
	if len(cs) != 1 || cs[0].UID != sessPath {
		t.Fatalf("expected 1 branch conflict for mutually exclusive Q001 answers, got %+v", cs)
	}
	var vars map[string]any
	_ = json.Unmarshal([]byte(cs[0].Variants), &vars)
	if len(vars) != 2 {
		t.Fatalf("expected 2 preserved branch variants in conflict, got %d", len(vars))
	}
	// Resolve choosing one branch and verify both peers converge with 0 conflicts.
	var pickKey string
	for k := range vars {
		pickKey = k
		break
	}
	if _, err := b.eng.ResolveConflict(syncengine.ConflictResolveInput{ConflictID: cs[0].ConflictID, VariantKey: pickKey}); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}
	syncAll(t, a, b)
	if ca, _ := a.eng.Conflicts(true); len(ca) != 0 {
		t.Fatalf("expected 0 unresolved conflicts on A after resolve, got %d", len(ca))
	}
}
