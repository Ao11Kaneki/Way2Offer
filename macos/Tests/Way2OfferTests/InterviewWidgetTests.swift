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
        #expect(decoded.sheets.isEmpty)
        #expect(decoded.scheduleItems.isEmpty)
    }

    @Test func schedulePrioritizesUpcomingThenAwaitingResultAndFiltersBySheet() throws {
        var board = JobBoardSchema.defaultBoard
        board.statusOptions.insert(JobBoardOption(id: "st-screen", label: "初筛", color: "blue", stage: "in_progress"), at: 2)
        board.records = [
            // Daily sheet: today 14:00 upcoming interview
            JobApplicationRecord(
                id: "r-today", sheetId: "sheet-daily", company: "字节跳动", role: "多模态后端",
                status: "interview_1",
                timeline: [JobApplicationTimelineEntry(id: "t1", date: "2026-12-24 14:00", label: "一面", statusId: "interview_1")],
                createdAt: "2026-12-20T10:00:00+08:00", updatedAt: "2026-12-24T10:00:00+08:00"
            ),
            // Daily sheet: yesterday completed interview awaiting result
            JobApplicationRecord(
                id: "r-await-daily", sheetId: "sheet-daily", company: "小红书", role: "全栈实习",
                status: "interview_1",
                timeline: [JobApplicationTimelineEntry(id: "t2", date: "2026-12-23", label: "一面", statusId: "interview_1")],
                createdAt: "2026-12-18T10:00:00+08:00", updatedAt: "2026-12-23T18:00:00+08:00"
            ),
            // Daily sheet: today non-test screening (counted in funnel, excluded from interview schedule)
            JobApplicationRecord(
                id: "r-screen", sheetId: "sheet-daily", company: "腾讯", role: "后台开发",
                status: "st-screen",
                timeline: [JobApplicationTimelineEntry(id: "t3", date: "2026-12-24", label: "初筛", statusId: "st-screen")],
                createdAt: "2026-12-24T09:00:00+08:00", updatedAt: "2026-12-24T09:00:00+08:00"
            ),
            // Daily sheet: rejected after 一面 (still counts in cumulative interviewCount, excluded from schedule)
            JobApplicationRecord(
                id: "r-rejected-iv", sheetId: "sheet-daily", company: "快手", role: "后端实习",
                status: "rejected",
                timeline: [
                    JobApplicationTimelineEntry(id: "t4b", date: "2026-12-19", label: "一面", statusId: "interview_1", outcome: "fail")
                ],
                createdAt: "2026-12-12T10:00:00+08:00", updatedAt: "2026-12-19T18:00:00+08:00"
            ),
            // Daily sheet: offer (counted in funnel, excluded from schedule)
            JobApplicationRecord(
                id: "r-offer", sheetId: "sheet-daily", company: "阿里", role: "Java实习",
                status: "offer",
                timeline: [JobApplicationTimelineEntry(id: "t4", date: "2026-12-22", label: "Offer", statusId: "offer")],
                createdAt: "2026-12-10T10:00:00+08:00", updatedAt: "2026-12-22T10:00:00+08:00"
            ),
            // Summer sheet: tomorrow upcoming written test
            JobApplicationRecord(
                id: "r-summer-test", sheetId: "sheet-summer", company: "美团", role: "后端研发",
                status: "written_test",
                timeline: [JobApplicationTimelineEntry(id: "t5", date: "2026-12-25 19:00", label: "笔试测评", statusId: "written_test")],
                createdAt: "2026-12-21T10:00:00+08:00", updatedAt: "2026-12-24T09:00:00+08:00"
            ),
            // Summer sheet: older awaiting-result interview
            JobApplicationRecord(
                id: "r-summer-await", sheetId: "sheet-summer", company: "京东", role: "研发",
                status: "interview_2",
                timeline: [JobApplicationTimelineEntry(id: "t6", date: "2026-12-21", label: "二面", statusId: "interview_2")],
                createdAt: "2026-12-15T10:00:00+08:00", updatedAt: "2026-12-21T15:00:00+08:00"
            )
        ]

        let now = try #require(InterviewClock.parse("2026-12-24T13:30:00+08:00"))
        let snapshot = InterviewWidgetSnapshotFactory.make(
            sessions: [], questions: [], dueReviews: 0, jobBoard: board, now: now
        )
        #expect(snapshot.sheets.map(\.id) == ["sheet-summer", "sheet-daily", "sheet-autumn"])

        // All sheets: upcoming sorted asc (today -> tomorrow), then awaiting sorted desc (12-23 -> 12-21)
        let all = snapshot.resolvedSchedule(sheetID: nil, at: now, calendar: InterviewClock.calendar)
        #expect(all.todayUpcomingCount == 1)
        #expect(all.upcoming.map(\.recordID) == ["r-today", "r-summer-test"])
        #expect(all.awaitingResult.map(\.recordID) == ["r-await-daily", "r-summer-await"])
        #expect(all.orderedItems.map(\.recordID) == ["r-today", "r-summer-test", "r-await-daily", "r-summer-await"])
        // All 3 medium slots filled by interviews -> fallback screening yields completely
        #expect(all.displayRows(limit: 3).map(\.item.recordID) == ["r-today", "r-summer-test", "r-await-daily"])
        #expect(all.displayRows(limit: 3).allSatisfy { $0.status != .inProgress })
        #expect(all.stats.totalCount == 7)
        #expect(all.stats.inProgressCount == 2)
        // Cumulative interviews include r-today, r-await-daily, r-rejected-iv (一面挂), and r-summer-await
        #expect(all.stats.interviewCount == 4)
        #expect(all.stats.offerCount == 1)

        // Daily sheet only: only 2 interviews -> 3rd slot auto-fills with in-progress screening (r-screen)
        let daily = snapshot.resolvedSchedule(sheetID: "sheet-daily", at: now, calendar: InterviewClock.calendar)
        #expect(daily.sheet?.name == "日常实习")
        #expect(daily.orderedItems.map(\.recordID) == ["r-today", "r-await-daily"])
        #expect(daily.inProgressFallback.map(\.recordID) == ["r-screen"])
        #expect(daily.displayRows(limit: 3).map(\.item.recordID) == ["r-today", "r-await-daily", "r-screen"])
        #expect(daily.displayRows(limit: 3).map(\.status) == [.upcoming, .awaitingResult, .inProgress])
        #expect(daily.stats.totalCount == 5)
        #expect(daily.stats.inProgressCount == 1)
        #expect(daily.stats.interviewCount == 3)
        #expect(daily.stats.offerCount == 1)

        // Summer sheet only
        let summer = snapshot.resolvedSchedule(sheetID: "sheet-summer", at: now, calendar: InterviewClock.calendar)
        #expect(summer.sheet?.name == "暑期实习")
        #expect(summer.orderedItems.map(\.recordID) == ["r-summer-test", "r-summer-await"])
        #expect(summer.stats.totalCount == 2)
        #expect(summer.stats.inProgressCount == 1)
        #expect(summer.stats.interviewCount == 1)
        #expect(summer.stats.offerCount == 0)

        // Time rollover: after 14:00 passes, r-today flips automatically from upcoming -> awaitingResult (top of awaiting!)
        let afterInterview = try #require(InterviewClock.parse("2026-12-24T14:05:00+08:00"))
        let rolled = snapshot.resolvedSchedule(sheetID: "sheet-daily", at: afterInterview, calendar: InterviewClock.calendar)
        #expect(rolled.todayUpcomingCount == 0)
        #expect(rolled.upcoming.isEmpty)
        #expect(rolled.awaitingResult.map(\.recordID) == ["r-today", "r-await-daily"])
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
