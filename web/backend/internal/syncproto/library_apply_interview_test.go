package syncproto

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestApplyCanonicalInterviewRoundTrip(t *testing.T) {
	fixtureDir := filepath.Join("testdata", "m0-fixture", "library")
	canon, _, _, err := CanonicalizeLibraryDir(fixtureDir)
	if err != nil {
		t.Fatalf("CanonicalizeLibraryDir: %v", err)
	}
	docs := canon["documents"].(map[string]any)
	m, err := DefaultManifest()
	if err != nil {
		t.Fatalf("DefaultManifest: %v", err)
	}

	// 1. Plan round-trip
	planRel := "data/plans/2026-12-14-plan.json"
	planBytes, err := ApplyCanonicalPlan(docs[planRel].(map[string]any))
	if err != nil {
		t.Fatalf("ApplyCanonicalPlan: %v", err)
	}
	planRT, err := canonicalizePlan(m, planRel, planBytes)
	if err != nil {
		t.Fatalf("re-canonicalize plan: %v", err)
	}
	b1, _ := CanonicalJSON(docs[planRel])
	b2, _ := CanonicalJSON(planRT)
	if string(b1) != string(b2) {
		t.Fatalf("plan round-trip mismatch:\nwant=%s\ngot=%s", b1, b2)
	}

	// 2. Bank interview session round-trip + local report preservation
	sessRel := "练习记录/sessions/2026-12-14-100000-abc123.json"
	origSess, _ := os.ReadFile(filepath.Join(fixtureDir, filepath.FromSlash(sessRel)))
	sessBytes, err := ApplyCanonicalSession(docs[sessRel].(map[string]any), origSess)
	if err != nil {
		t.Fatalf("ApplyCanonicalSession: %v", err)
	}
	var sessObj map[string]any
	if err := json.Unmarshal(sessBytes, &sessObj); err != nil {
		t.Fatalf("unmarshal session: %v", err)
	}
	if sessObj["report"] != "练习记录/2026-12-14-100000-abc123-面试复盘.md" {
		t.Fatalf("expected local report cache preserved, got %v", sessObj["report"])
	}
	sessRT, err := canonicalizeSession(m, sessRel, sessBytes)
	if err != nil {
		t.Fatalf("re-canonicalize session: %v", err)
	}
	s1, _ := CanonicalJSON(docs[sessRel])
	s2, _ := CanonicalJSON(sessRT)
	if string(s1) != string(s2) {
		t.Fatalf("session round-trip mismatch:\nwant=%s\ngot=%s", s1, s2)
	}

	// 3. Memorization round-trip
	memRel := "练习记录/memorization/2026-12-14-110000-def456.json"
	memBytes, err := ApplyCanonicalMemorization(docs[memRel].(map[string]any))
	if err != nil {
		t.Fatalf("ApplyCanonicalMemorization: %v", err)
	}
	memRT, err := canonicalizeMemorization(m, memRel, memBytes)
	if err != nil {
		t.Fatalf("re-canonicalize memorization: %v", err)
	}
	m1, _ := CanonicalJSON(docs[memRel])
	m2, _ := CanonicalJSON(memRT)
	if string(m1) != string(m2) {
		t.Fatalf("memorization round-trip mismatch:\nwant=%s\ngot=%s", m1, m2)
	}

	// 4. Free session round-trip + local profileID preservation & default ""
	freeRel := "练习记录/free_sessions/free-2026-12-14-01.json"
	origFree, _ := os.ReadFile(filepath.Join(fixtureDir, filepath.FromSlash(freeRel)))
	freeBytes, err := ApplyCanonicalFreeSession(docs[freeRel].(map[string]any), origFree)
	if err != nil {
		t.Fatalf("ApplyCanonicalFreeSession: %v", err)
	}
	var freeObj map[string]any
	_ = json.Unmarshal(freeBytes, &freeObj)
	if freeObj["profileID"] != "prof-local-mac" {
		t.Fatalf("expected local profileID preserved, got %v", freeObj["profileID"])
	}
	freeRemoteBytes, err := ApplyCanonicalFreeSession(docs[freeRel].(map[string]any), nil)
	if err != nil {
		t.Fatalf("ApplyCanonicalFreeSession(nil): %v", err)
	}
	var freeRemoteObj map[string]any
	_ = json.Unmarshal(freeRemoteBytes, &freeRemoteObj)
	if pid, ok := freeRemoteObj["profileID"].(string); !ok || pid != "" {
		t.Fatalf("expected default empty string profileID on fresh device, got %#v", freeRemoteObj["profileID"])
	}
	freeRT, err := canonicalizeFreeSession(m, freeRel, freeRemoteBytes)
	if err != nil {
		t.Fatalf("re-canonicalize free session: %v", err)
	}
	f1, _ := CanonicalJSON(docs[freeRel])
	f2, _ := CanonicalJSON(freeRT)
	if string(f1) != string(f2) {
		t.Fatalf("free session round-trip mismatch:\nwant=%s\ngot=%s", f1, f2)
	}
}

func TestApplyCanonicalJDMemorizationRoundTrip(t *testing.T) {
	m, err := DefaultManifest()
	if err != nil {
		t.Fatalf("DefaultManifest: %v", err)
	}
	raw := []byte(`{
		"record_version": 1,
		"memorization_id": "2026-12-15-164110-51c231",
		"day": "2026-12-15",
		"created_at": "2026-12-15T16:41:10+08:00",
		"source_mode": "jd",
		"title": "字节跳动 · AI Agent 工程师 · JD 背诵试卷",
		"role": "AI Agent 工程师",
		"jd_id": "jd-20261215-abcd1234",
		"jd_title": "字节跳动 · AI Agent 工程师",
		"jd_summary": "聚焦 RAG 混合检索与 Agent 编排",
		"jd_requirements": ["RAG 混合检索", "Agent 编排"],
		"jd_gaps": ["Kubernetes"],
		"jd_matches": {
			"BG-001": {"score": 95, "requirement": "RAG 混合检索", "reason": "直接命中 RAG 检索链路"}
		},
		"projects": ["agenthub"],
		"experiences": [],
		"sections": ["项目", "八股"],
		"total": 1,
		"max_total": 20,
		"candidate_count": 650,
		"review_limit": 0,
		"plan_id": "",
		"reviews": [],
		"questions": [
			{"id": "BG-001", "section": "八股", "topic": "RAG", "title": "混合检索与重排", "answer": "BM25 + 向量 RRF"}
		]
	}`)
	path := "练习记录/memorization/2026-12-15-164110-51c231.json"
	canon, err := canonicalizeMemorization(m, path, raw)
	if err != nil {
		t.Fatalf("canonicalizeMemorization(JD): %v", err)
	}
	mat, err := ApplyCanonicalMemorization(canon)
	if err != nil {
		t.Fatalf("ApplyCanonicalMemorization(JD): %v", err)
	}
	rt, err := canonicalizeMemorization(m, path, mat)
	if err != nil {
		t.Fatalf("re-canonicalize JD memorization: %v", err)
	}
	b1, _ := CanonicalJSON(canon)
	b2, _ := CanonicalJSON(rt)
	if string(b1) != string(b2) {
		t.Fatalf("JD memorization round-trip mismatch:\nwant=%s\ngot=%s", b1, b2)
	}

	// Reject unknown nested key inside jd_matches
	bad := []byte(`{"memorization_id":"m2","day":"2026-12-15","created_at":"2026-12-15T16:41:10Z","jd_matches":{"BG-001":{"score":90,"reason":"ok","rogue":1}}}`)
	if _, err := canonicalizeMemorization(m, path, bad); err == nil {
		t.Fatalf("expected unclassified nested field inside jd_matches to be rejected")
	}
}
