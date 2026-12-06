import Foundation
import Testing
@testable import Way2Offer

struct InterviewWidgetSnapshotTests {
    @Test func snapshotCountsFinishedSessionsScoresAndShanghaiMonth() throws {
        let old = InterviewSession(raw: [
            "session_id": .string("old"), "status": .string("finished"),
            "created_at": .string("2026-10-30T16:30:00Z"), "finished_at": .string("2026-10-30T17:00:00Z"),
            "role": .string("后端"), "events": .array([
                .object(["event_id": .string("Q1"), "disposition": .string("answered"), "score": .number(80)])
            ])
        ])
        let latest = InterviewSession(raw: [
            "session_id": .string("latest"), "status": .string("finished"),
            "created_at": .string("2026-11-02T02:00:00+08:00"), "finished_at": .string("2026-11-02T03:00:00+08:00"),
            "role": .string("Agent"), "events": .array([
                .object(["event_id": .string("Q1"), "disposition": .string("answered"), "score": .number(90)]),
                .object(["event_id": .string("Q2"), "disposition": .string("skipped")])
            ])
        ])
        let active = InterviewSession(raw: [
            "session_id": .string("active"), "status": .string("active"), "created_at": .string("2026-11-02T04:00:00+08:00"),
            "role": .string("Java"), "events": .array([])
        ])
        let now = try #require(InterviewClock.parse("2026-11-02T08:00:00+08:00"))
        let snapshot = InterviewWidgetSnapshotFactory.make(sessions: [active, latest, old], questions: [], dueReviews: 3, now: now)
        #expect(snapshot.finishedSessions == 2)
        #expect(snapshot.monthSessions == 1)
        #expect(snapshot.scoredAnswers == 2)
        #expect(snapshot.averageScore == 85)
        #expect(snapshot.activeRole == "Java")
        #expect(snapshot.latestRole == "Agent")
        #expect(snapshot.latestAverage == 90)
        #expect(snapshot.dueReviews == 3)
    }

}

@MainActor
struct InterviewWidgetWorkflowTests {
    @Test func widgetContinueResumesActiveSessionWithoutStartingAnother() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("InterviewWidgetLibrary-" + UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
        }
        let repo = InterviewRepository(root: root)
        try repo.write([
            "projects": .array([]),
            "questions": .array([.object([
                "id": .string("BG1"), "title": .string("缓存一致性"), "section": .string("八股"),
                "project_id": .string(""), "topic": .string("Redis"), "answer": .string("参考答案")
            ])])
        ], path: "data/bank.json", create: true)
        try repo.write(["default_role": .string("Agent 工程师"), "questions_per_session": .number(20)], path: "data/coach-config.json", create: true)
        let prefs = UserDefaults(suiteName: "InterviewWidget-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs)
        store.connect(root)
        #expect(!store.continueFromWidgetIfPossible())
        try store.start(role: "Agent 工程师", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        let activeID = try #require(store.current?.id)
        store.selectedSessionID = nil
        store.showPractice = false

        #expect(store.continueFromWidgetIfPossible())
        #expect(store.current?.active == true)
        #expect(store.current?.role == "Agent 工程师")
        #expect(store.current?.pending?.questionID == "BG1")
        #expect(store.showPractice)
        #expect(store.sessions.filter(\.active).map(\.id) == [activeID])
    }
}
