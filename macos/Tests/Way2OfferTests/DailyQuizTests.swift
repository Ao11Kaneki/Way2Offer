import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct DailyQuizTests {
    @Test func quotaAutoTopUpAndZeroCarryoverOnAdvanceDay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dq-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let bankDir = dir.appendingPathComponent("library/data")
        try FileManager.default.createDirectory(at: bankDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("library/练习记录/sessions"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("library/练习记录/memorization"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("library/data/plans"), withIntermediateDirectories: true)

        let bankJSON = """
        {
          "schema_version": 1,
          "projects": [{"id": "p1", "name": "OrderFlow"}],
          "memorization_bank_ids": ["P-001", "BG-001", "BG-002", "BG-003", "ALG-001"],
          "questions": [
            {"id": "P-001", "section": "项目", "project_id": "p1", "title": "库存防超卖", "answer": "Lua"},
            {"id": "BG-001", "section": "八股", "topic": "Redis", "title": "缓存穿透", "answer": "Bloom"},
            {"id": "BG-002", "section": "八股", "topic": "MySQL", "title": "MVCC", "answer": "ReadView"},
            {"id": "BG-003", "section": "八股", "topic": "Go", "title": "GMP", "answer": "Scheduler"},
            {"id": "ALG-001", "section": "算法", "topic": "链表", "title": "反转链表", "solutions": [{"id": "s1", "name": "双指针", "code": "prev=nil"}]}
          ]
        }
        """
        try Data(bankJSON.utf8).write(to: bankDir.appendingPathComponent("bank.json"))
        try Data("{}".utf8).write(to: bankDir.appendingPathComponent("coach-config.json"))

        let suiteName = "dq.test.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suiteName)!
        defer { prefs.removePersistentDomain(forName: suiteName) }

        let interview = InterviewStore(preferences: prefs)
        interview.connect(dir.appendingPathComponent("library"), remember: false)

        let wsURL = dir.appendingPathComponent("Way2Offer.w2odata")
        let quota = QuotaStore(storageURL: wsURL, preferences: prefs)
        // Request 3 Project + 1 Knowledge + 1 Algorithm = 5; only 1 Project exists -> auto-tops-up to 5 total!
        let spec = DailyQuizSpec(projectQuota: 3, knowledgeQuota: 1, algorithmQuota: 1, experienceQuota: 0)
        #expect(quota.configureDailyQuiz(spec: spec, enabled: true, completionRequired: true))
        #expect(quota.dailyQuizTask?.totalTarget == 5)

        let dayKey = WorkspaceData.dayKey(quota.data.currentDay)
        let sess = try interview.startOrResumeDailyQuiz(spec: spec, dayKey: dayKey)
        #expect(sess.events.count == 5)
        #expect(sess.displayTitle == "每日小测")
        #expect(!sess.isDailyQuizCompleted)

        let updated = try interview.assessDailyQuizEvent(sessionID: sess.id, eventID: "Q001", disposition: "vague")
        #expect(updated.events.first?.reviewScore == 60)
        #expect(!updated.isDailyQuizCompleted)
        quota.syncDailyQuizProgress(interview.todayDailyQuizCounts(dayKey: dayKey))
        #expect(quota.dailyQuizTask?.completed == 1)

        // Complete all remaining questions -> session becomes fully completed for history display
        var latest = updated
        for eid in ["Q002", "Q003", "Q004", "Q005"] {
            latest = try interview.assessDailyQuizEvent(sessionID: sess.id, eventID: eid, disposition: eid == "Q005" ? "unknown" : "known")
        }
        #expect(latest.isDailyQuizCompleted)
        #expect(latest.dailyQuizMasterySummary == "5 题 · 熟练 3 / 模糊 1 / 不会 1")

        // Repeated untouched extra quiz rounds must prune prior empty extra stubs
        let extra1 = try interview.startOrResumeDailyQuiz(spec: spec, dayKey: dayKey, extra: true)
        #expect(extra1.displayTitle == "每日小测 · 加练")
        #expect(!extra1.isDailyQuizCompleted)
        let extra2 = try interview.startOrResumeDailyQuiz(spec: spec, dayKey: dayKey, extra: true)
        #expect(interview.sessions.contains(where: { $0.id == extra2.id }))
        #expect(!interview.sessions.contains(where: { $0.id == extra1.id }))

        // Advance day -> daily quiz task must NOT accumulate carryover debt
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: quota.data.currentDay)!
        quota.advanceDay(to: tomorrow)
        #expect(quota.dailyQuizTask?.carryOver == 0)
        #expect(quota.dailyQuizTask?.completed == 0)
    }
}
