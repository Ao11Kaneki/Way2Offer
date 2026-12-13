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

    @Test func snapshotIncludesFreeSessionsMemorizationDocsAndDecodesLegacyJSON() throws {
        let bank = InterviewSession(raw: [
            "session_id": .string("b1"), "status": .string("finished"),
            "created_at": .string("2026-11-02T02:00:00+08:00"), "finished_at": .string("2026-11-02T03:00:00+08:00"),
            "role": .string("后端"), "events": .array([
                .object(["event_id": .string("Q1"), "disposition": .string("answered"), "score": .number(88)])
            ])
        ])
        let finishedFree = FreeAIInterviewSession(
            id: "free-1", createdAt: "2026-11-03T10:00:00+08:00", finishedAt: "2026-11-03T10:40:00+08:00",
            role: "AI Agent 工程师", roundTitle: "项目深挖", questionCount: 6, topicsSummary: "项目4·八股2",
            resumeTitle: "默认简历", profileID: "p1", providerName: "OpenAI", modelName: "gpt-4o",
            systemPrompt: "prompt", messages: [], active: false
        )
        let activeFree = FreeAIInterviewSession(
            id: "free-2", createdAt: "2026-11-04T09:00:00+08:00", finishedAt: nil,
            role: "大模型应用开发", roundTitle: "综合一面", questionCount: 8, topicsSummary: "项目4·算法4",
            resumeTitle: nil, profileID: "p1", providerName: "OpenAI", modelName: "gpt-4o",
            systemPrompt: "prompt", messages: [], active: true
        )
        let memo = InterviewMemorization(raw: ["id": .string("m1"), "day": .string("2026-11-04")])
        let now = try #require(InterviewClock.parse("2026-11-04T12:00:00+08:00"))
        let snapshot = InterviewWidgetSnapshotFactory.make(
            sessions: [bank],
            questions: [],
            dueReviews: 4,
            freeSessions: [activeFree, finishedFree],
            memorizationLists: [memo],
            memorizationBankCount: 42,
            projectDocCount: 3,
            now: now
        )
        #expect(snapshot.totalFinishedPracticeSessions == 2)
        #expect(snapshot.totalMonthPracticeSessions == 2)
        #expect(snapshot.activeFreeRole == "大模型应用开发")
        #expect(snapshot.activeFreeSessionID == "free-2")
        #expect(snapshot.latestKind == "free")
        #expect(snapshot.latestRole == "AI Agent 工程师")
        #expect(snapshot.memorizationDays == 1)
        #expect(snapshot.memorizationBankCount == 42)
        #expect(snapshot.projectDocCount == 3)
        #expect(snapshot.hasActiveSession)

        // Legacy JSON missing all new fields must still decode cleanly.
        let legacyJSON = """
        {"finishedSessions":5,"monthSessions":2,"scoredAnswers":20,"dueReviews":1,"questionCount":60,"updatedAt":0}
        """
        let decoded = try JSONDecoder().decode(InterviewWidgetSnapshot.self, from: Data(legacyJSON.utf8))
        #expect(decoded.finishedSessions == 5)
        #expect(decoded.freeSessionsCount == 0)
        #expect(decoded.memorizationDays == 0)
        #expect(decoded.latestKind == nil)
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

    @Test func widgetContinuePrioritizesActiveFreeSessionAndRequestsMultiModeRoutes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("InterviewWidgetFree-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = InterviewRepository(root: root)
        try repo.write(["projects": .array([]), "questions": .array([])], path: "data/bank.json", create: true)
        let activeFree = FreeAIInterviewSession(
            id: "free-live", createdAt: "2026-12-06T10:00:00+08:00", finishedAt: nil,
            role: "后端开发", roundTitle: "一面", questionCount: 5, topicsSummary: "项目5",
            resumeTitle: nil, profileID: "p1", providerName: "OpenAI", modelName: "gpt-4o",
            systemPrompt: "sys", messages: [], active: true
        )
        try FreeAIInterviewStorage.save(activeFree, to: root)

        let prefs = UserDefaults(suiteName: "InterviewWidgetFree-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs)
        store.connect(root)

        #expect(store.continueFreeInterviewFromWidgetIfPossible())
        #expect(store.activeFreeSessionID == "free-live")
        #expect(store.showPractice)

        let quota = QuotaStore(storageURL: root.appendingPathComponent("workspace.json"), preferences: prefs, widgetPublisher: NoopWidgetPublisher())
        quota.requestInterviewFromWidget(.free)
        #expect(quota.route == .interview)
        #expect(quota.interviewWidgetRequest?.action == .free)

        quota.requestInterviewFromWidget(.memorize)
        #expect(quota.interviewWidgetRequest?.action == .memorize)

        quota.requestInterviewFromWidget(.review)
        #expect(quota.interviewWidgetRequest?.action == .review)
    }
}

private struct NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}
