package syncengine_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"testing"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncengine"
)

// TestM6PerformanceBudgetMeasurement measures the real Section 13.2 budgets on a synthetic
// benchmark dataset: 3,000 questions, 365 days history, 100 interview sessions, and reusable images.
func TestM6PerformanceBudgetMeasurement(t *testing.T) {
	ctx := context.Background()
	baseRem := syncengine.NewMemoryRemote()
	tel := syncengine.NewTelemetryRemote(baseRem)

	dataA, libA, stateA := t.TempDir(), t.TempDir(), t.TempDir()
	// 1. Seed valid workspace with 365 days of history records.
	var ws quota.WorkspaceData
	_ = json.Unmarshal(seedWorkspaceJSON(t, "zh", testGoal1, 3), &ws)
	ws.History = map[string]quota.DayStatus{}
	baseDay := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	for i := 0; i < 365; i++ {
		d := baseDay.AddDate(0, 0, i).Format("2006-01-02")
		ws.History[d] = quota.DayStatus("completed")
	}
	wsBytes, _ := json.Marshal(ws)
	writeLibFile(t, dataA, "workspace.json", wsBytes)
	writeLibFile(t, dataA, "quick-notes.json", []byte(`{"version":1,"notes":[]}`))

	// 2. Seed 3,000 bank questions + 100 interview sessions + reusable 256 KiB image.
	qs := make([]map[string]any, 3000)
	for i := 0; i < 3000; i++ {
		qs[i] = map[string]any{
			"id": fmt.Sprintf("BG-%04d", i+1), "section": "八股", "topic": "Go",
			"title": fmt.Sprintf("基准测试题目 #%d", i+1), "answer": "标准解析要点与底层实现说明",
		}
	}
	bankBytes, _ := json.Marshal(map[string]any{"schema_version": 1, "projects": []any{}, "questions": qs})
	writeLibFile(t, libA, "data/bank.json", bankBytes)
	for i := 0; i < 100; i++ {
		sid := fmt.Sprintf("2026-12-14-10%04d", i)
		sb, _ := json.Marshal(map[string]any{
			"record_version": 1, "session_id": sid, "status": "finished",
			"created_at": "2026-12-14T02:00:00Z", "finished_at": "2026-12-14T02:30:00Z",
			"role": "后端", "sections": []string{"八股"}, "mode": "daily",
			"events": []map[string]any{{"event_id": "Q001", "question_id": "BG-0001", "title": "基准测试题目 #1", "section": "八股", "asked_at": "2026-12-14T02:00:00Z", "disposition": "answered", "answer_text": "回答要点", "score": 85}},
		})
		writeLibFile(t, libA, "练习记录/sessions/"+sid+".json", sb)
	}
	imgBytes := bytes.Repeat([]byte{0x89, 0x50, 0x4E, 0x47}, 65536) // 256 KiB
	writeLibFile(t, libA, "项目文档/p1/arch.png", imgBytes)
	writeLibFile(t, libA, "项目文档/p1/doc1.md", []byte("# Doc1\n![a](arch.png)\n"))
	writeLibFile(t, libA, "项目文档/p2/arch-copy.png", imgBytes) // identical image reused!

	kr, _, _, _ := syncengine.CreateRepoCrypto("bench-repo", 1, "bench-pass-132")
	enc := syncengine.NewEncryptedRemote(tel, kr)
	engA, err := syncengine.NewEngine(syncengine.EngineConfig{
		RepoID: "bench-repo", Epoch: 1, DeviceID: "bench-A",
		DataDir: dataA, LibraryDir: libA, StateDB: stateA + "/sync.sqlite", Remote: enc,
	})
	if err != nil {
		t.Fatal(err)
	}
	defer engA.Close()

	// Measure initial scan on 3,000 questions + 100 sessions + 2x256 KiB deduped images.
	tScan0 := time.Now()
	if _, _, err := engA.CommitLibraryScan(true); err != nil {
		t.Fatalf("initial library scan: %v", err)
	}
	scanMs := time.Since(tScan0).Milliseconds()
	initRes, err := engA.SyncOnce(ctx)
	if err != nil {
		t.Fatalf("initial push: %v", err)
	}

	// Metric 1: Single task progress +1 -> MUST be < 5 KiB, 0 attachment bytes!
	s1 := tel.Snapshot()
	_, _ = engA.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "bench-add-1")
	r1, err := engA.SyncOnce(ctx)
	if err != nil {
		t.Fatal(err)
	}
	s2 := tel.Snapshot()
	taskBytesUp := s2.BytesUp - s1.BytesUp
	if taskBytesUp >= 5*1024 || r1.ObjectsUploaded != 0 {
		t.Fatalf("13.2 budget failed: single task +1 uploaded %d bytes (limit 5120) objs=%d", taskBytesUp, r1.ObjectsUploaded)
	}

	// Metric 2: Edit ONLY 1 of 3,000 questions -> MUST transmit ONLY 1 record, other 2,999 untouched!
	qs[42]["answer"] = "更新后的第43题答案要点"
	bankBytes2, _ := json.Marshal(map[string]any{"schema_version": 1, "projects": []any{}, "questions": qs})
	writeLibFile(t, libA, "data/bank.json", bankBytes2)
	tEditScan := time.Now()
	txQ, committed, err := engA.CommitLibraryScan(false)
	editScanMs := time.Since(tEditScan).Milliseconds()
	if err != nil || !committed || len(txQ.Operations) != 1 {
		t.Fatalf("expected 1 op for 1 edited question, got ops=%d err=%v", len(txQ.Operations), err)
	}
	s3 := tel.Snapshot()
	r2, err := engA.SyncOnce(ctx)
	if err != nil {
		t.Fatal(err)
	}
	s4 := tel.Snapshot()
	qEditBytesUp := s4.BytesUp - s3.BytesUp
	if qEditBytesUp >= 8*1024 || r2.ObjectsUploaded != 0 {
		t.Fatalf("13.2 single-question edit too large: %d bytes, objs=%d", qEditBytesUp, r2.ObjectsUploaded)
	}

	// Metric 3: Empty no-op check -> 0 business object downloads!
	s5 := tel.Snapshot()
	r3, err := engA.SyncOnce(ctx)
	if err != nil || r3.PulledTxs != 0 || r3.PushedTxs != 0 {
		t.Fatalf("noop sync unexpected: %+v err=%v", r3, err)
	}
	s6 := tel.Snapshot()
	if s6.BizObjDownloads-s5.BizObjDownloads != 0 || s6.BytesDown-s5.BytesDown != 0 {
		t.Fatalf("13.2 noop check downloaded %d objs / %d bytes", s6.BizObjDownloads-s5.BizObjDownloads, s6.BytesDown-s5.BytesDown)
	}

	// Metric 4: Snapshot creation -> 0 unchanged attachment re-upload!
	tSnap := time.Now()
	snapMan, snapUpObjs, err := engA.CreateSnapshot(ctx)
	snapMs := time.Since(tSnap).Milliseconds()
	if err != nil || snapUpObjs != 0 {
		t.Fatalf("13.2 snapshot failed or re-uploaded attachments: snapUpObjs=%d err=%v", snapUpObjs, err)
	}

	t.Logf("[M6-BENCH 13.2] dataset=3000q/365d/100sess | initScan=%dms initObjsUp=%d (2x256KiB deduped to 1 img + 1 md) | singleTaskAdd=%dB (<5KiB) | singleQEditScan=%dms singleQEditWire=%dB (1/3000q) | noopReqs=%d noopDown=%dB noopObjDown=%d | snapshot=%dms snapID=%s snapReuploadObjs=%d",
		scanMs, initRes.ObjectsUploaded, taskBytesUp, editScanMs, qEditBytesUp,
		s6.TotalRequests()-s5.TotalRequests(), s6.BytesDown-s5.BytesDown, s6.BizObjDownloads-s5.BizObjDownloads,
		snapMs, snapMan.SnapshotID, snapUpObjs)
}
