package syncengine_test

import (
	"testing"

	"way2offer-web/internal/syncengine"
)

func TestM5FreeSessionMemorizationORSetAndT08PlanRewrite(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)
	c := newPeerWithRemote(t, rem, "devC", "zh", testGoal1, 3)

	// 1. Seed bank with memorization_bank_ids=["BG-001","BG-002"] + a FreeSession with 2 weak review items.
	freePath := "练习记录/free_sessions/free-m5-1.json"
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{
		"schema_version":1,"memorization_bank_ids":["BG-001","BG-002"],"starred_question_ids":["BG-001","BG-002"],
		"questions":[
			{"id":"BG-001","section":"八股","title":"Q1"},
			{"id":"BG-002","section":"八股","title":"Q2"},
			{"id":"BG-003","section":"八股","title":"Q3"}
		]
	}`))
	writeLibFile(t, a.eng.LibraryDir(), freePath, []byte(`{
		"id":"free-m5-1","createdAt":"2026-12-14T04:00:00Z","finishedAt":"2026-12-14T04:20:00Z",
		"role":"后端","roundTitle":"一面","questionCount":2,"topicsSummary":"八股","profileID":"mac-prof",
		"providerName":"OpenAI","modelName":"gpt-4o","systemPrompt":"sys","active":false,"source":"externalReceipt",
		"messages":[{"id":"11111111-1111-4111-8111-111111111111","role":"assistant","content":"回执正文","createdAt":"2026-12-14T04:00:00Z"}],
		"resultSummary":{"overallScore":80,"summary":"不错","questions":[
			{"id":"22222222-2222-4222-8222-222222222221","title":"Q1","score":55,"mastered":false},
			{"id":"22222222-2222-4222-8222-222222222222","title":"Q2","score":50,"mastered":false}
		]}
	}`))
	_, _, _ = a.eng.CommitLibraryScan(false)
	syncAll(t, a, b, c)

	// 2. Concurrent OR-Set edit on memorization_bank_ids (A removes BG-001; B adds BG-003)
	// AND concurrent disjoint mastered toggles on FreeSession weak questions (A masters Q1; B masters Q2)!
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{
		"schema_version":1,"memorization_bank_ids":["BG-002"],"starred_question_ids":["BG-002"],
		"questions":[
			{"id":"BG-001","section":"八股","title":"Q1"},
			{"id":"BG-002","section":"八股","title":"Q2"},
			{"id":"BG-003","section":"八股","title":"Q3"}
		]
	}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{
		"schema_version":1,"memorization_bank_ids":["BG-001","BG-002","BG-003"],"starred_question_ids":["BG-001","BG-002","BG-003"],
		"questions":[
			{"id":"BG-001","section":"八股","title":"Q1"},
			{"id":"BG-002","section":"八股","title":"Q2"},
			{"id":"BG-003","section":"八股","title":"Q3"}
		]
	}`))
	writeLibFile(t, a.eng.LibraryDir(), freePath, []byte(`{
		"id":"free-m5-1","createdAt":"2026-12-14T04:00:00Z","finishedAt":"2026-12-14T04:20:00Z",
		"role":"后端","roundTitle":"一面","questionCount":2,"topicsSummary":"八股","profileID":"mac-prof",
		"providerName":"OpenAI","modelName":"gpt-4o","systemPrompt":"sys","active":false,"source":"externalReceipt",
		"messages":[{"id":"11111111-1111-4111-8111-111111111111","role":"assistant","content":"回执正文","createdAt":"2026-12-14T04:00:00Z"}],
		"resultSummary":{"overallScore":80,"summary":"不错","questions":[
			{"id":"22222222-2222-4222-8222-222222222221","title":"Q1","score":55,"mastered":true},
			{"id":"22222222-2222-4222-8222-222222222222","title":"Q2","score":50,"mastered":false}
		]}
	}`))
	writeLibFile(t, b.eng.LibraryDir(), freePath, []byte(`{
		"id":"free-m5-1","createdAt":"2026-12-14T04:00:00Z","finishedAt":"2026-12-14T04:20:00Z",
		"role":"后端","roundTitle":"一面","questionCount":2,"topicsSummary":"八股","profileID":"web-prof",
		"providerName":"OpenAI","modelName":"gpt-4o","systemPrompt":"sys","active":false,"source":"externalReceipt",
		"messages":[{"id":"11111111-1111-4111-8111-111111111111","role":"assistant","content":"回执正文","createdAt":"2026-12-14T04:00:00Z"}],
		"resultSummary":{"overallScore":80,"summary":"不错","questions":[
			{"id":"22222222-2222-4222-8222-222222222221","title":"Q1","score":55,"mastered":false},
			{"id":"22222222-2222-4222-8222-222222222222","title":"Q2","score":50,"mastered":true}
		]}
	}`))
	_, _, _ = a.eng.CommitLibraryScan(false)
	_, _, _ = b.eng.CommitLibraryScan(false)
	syncAll(t, a, b, c)

	for name, eng := range map[string]*syncengine.Engine{"A": a.eng, "B": b.eng, "C": c.eng} {
		bank := readBankDoc(t, eng.LibraryDir())
		mids := bank["memorization_bank_ids"].([]any)
		if len(mids) != 2 || mids[0] != "BG-002" || mids[1] != "BG-003" {
			t.Fatalf("%s OR-Set memorization_bank_ids mismatch: want [BG-002 BG-003], got %v", name, mids)
		}
		sids := bank["starred_question_ids"].([]any)
		if len(sids) != 2 || sids[0] != "BG-002" || sids[1] != "BG-003" {
			t.Fatalf("%s OR-Set starred_question_ids mismatch: want [BG-002 BG-003], got %v", name, sids)
		}
		fs := readJSONMap(t, eng.LibraryDir(), freePath)
		qs := fs["resultSummary"].(map[string]any)["questions"].([]any)
		if qs[0].(map[string]any)["mastered"] != true || qs[1].(map[string]any)["mastered"] != true {
			t.Fatalf("%s disjoint mastered toggles did not merge: %+v", name, qs)
		}
		if cs, _ := eng.Conflicts(true); len(cs) != 0 {
			t.Fatalf("%s expected 0 conflicts, got %d", name, len(cs))
		}
	}
	// Verify local device_config profileID was preserved on A ("mac-prof") and B ("web-prof")!
	if readJSONMap(t, a.eng.LibraryDir(), freePath)["profileID"] != "mac-prof" {
		t.Fatalf("peer A lost local profileID")
	}
	if readJSONMap(t, b.eng.LibraryDir(), freePath)["profileID"] != "web-prof" {
		t.Fatalf("peer B lost local profileID")
	}

	// 3. T08: Offline A & B both create BG-301 AND a plan referencing BG-301 -> reassigned device's plan rewritten!
	writeLibFile(t, a.eng.LibraryDir(), "data/bank.json", []byte(`{
		"schema_version":1,"memorization_bank_ids":["BG-002","BG-003"],
		"questions":[{"id":"BG-001","section":"八股","title":"Q1"},{"id":"BG-002","section":"八股","title":"Q2"},{"id":"BG-003","section":"八股","title":"Q3"},{"id":"BG-301","section":"八股","title":"A-301"}]
	}`))
	writeLibFile(t, a.eng.LibraryDir(), "data/plans/plan-a.json", []byte(`{"title":"A卷","items":["BG-301"],"reviews":["BG-301"]}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/bank.json", []byte(`{
		"schema_version":1,"memorization_bank_ids":["BG-002","BG-003"],
		"questions":[{"id":"BG-001","section":"八股","title":"Q1"},{"id":"BG-002","section":"八股","title":"Q2"},{"id":"BG-003","section":"八股","title":"Q3"},{"id":"BG-301","section":"八股","title":"B-301"}]
	}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/plans/plan-b.json", []byte(`{"title":"B卷","items":["BG-301"],"reviews":["BG-301"]}`))
	_, _, _ = a.eng.CommitLibraryScan(false)
	_, _, _ = b.eng.CommitLibraryScan(false)
	syncAll(t, a, b, c)

	planAC := readJSONMap(t, c.eng.LibraryDir(), "data/plans/plan-a.json")
	planBC := readJSONMap(t, c.eng.LibraryDir(), "data/plans/plan-b.json")
	idA := planAC["items"].([]any)[0].(string)
	idB := planBC["items"].([]any)[0].(string)
	if idA == idB || (idA != "BG-301" && idB != "BG-301") || (idA != "BG-302" && idB != "BG-302") {
		t.Fatalf("expected T08 plan question refs rewritten to {BG-301, BG-302}, got A=%s B=%s", idA, idB)
	}
}
