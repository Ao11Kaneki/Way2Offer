import Foundation
import Testing
@testable import Way2Offer

private struct SyncM5NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}

struct SyncM5EndToEndTests {
    private static func resolveOrBuildHelper(in tempDir: URL) throws -> URL {
        if let envPath = ProcessInfo.processInfo.environment["WAY2OFFER_SYNC_HELPER"],
           FileManager.default.isExecutableFile(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }
        let binaryURL = tempDir.appendingPathComponent("way2offer-sync-helper")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["go", "build", "-o", binaryURL.path, "./cmd/way2offer-sync-helper"]
        proc.currentDirectoryURL = SyncM0FieldAuditTests.repoRoot.appendingPathComponent("web/backend")
        var env = ProcessInfo.processInfo.environment
        env["CGO_ENABLED"] = "0"
        proc.environment = env
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw SyncHelperError.protocolError("go build helper exited \(proc.terminationStatus)")
        }
        return binaryURL
    }

    private static func writeFile(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    @MainActor
    @Test func macInterviewCrossDeviceResumeReceiptMemorizationAndPlanSyncT16() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Way2Offer-M5-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let helperURL = try Self.resolveOrBuildHelper(in: root)
        let syncFolder = root.appendingPathComponent("SharedM5Folder", isDirectory: true)
        try fm.createDirectory(at: syncFolder, withIntermediateDirectories: true)

        let libA = root.appendingPathComponent("libA", isDirectory: true)
        let libB = root.appendingPathComponent("libB", isDirectory: true)
        let bankSeed = Data(#"{"schema_version":1,"projects":[],"memorization_bank_ids":["BG-001","BG-002"],"questions":[{"id":"BG-001","section":"八股","topic":"Redis","title":"缓存穿透怎么处理？","answer":"空值+布隆过滤器"},{"id":"BG-002","section":"八股","topic":"MySQL","title":"MVCC 原理是什么？","answer":"ReadView + UndoLog"}]}"#.utf8)
        try Self.writeFile(bankSeed, to: libA.appendingPathComponent("data/bank.json"))
        try Self.writeFile(Data(#"{"schema_version":1,"projects":[],"questions":[]}"#.utf8), to: libB.appendingPathComponent("data/bank.json"))

        let suiteA = "way2offer.m5.testA.\(UUID().uuidString)"
        let suiteB = "way2offer.m5.testB.\(UUID().uuidString)"
        let prefsA = try #require(UserDefaults(suiteName: suiteA))
        let prefsB = try #require(UserDefaults(suiteName: suiteB))
        defer {
            prefsA.removePersistentDomain(forName: suiteA)
            prefsB.removePersistentDomain(forName: suiteB)
        }

        let storeA = QuotaStore(storageURL: root.appendingPathComponent("devA/Way2Offer.w2odata"), preferences: nil, widgetPublisher: SyncM5NoopWidgetPublisher())
        let ivA = InterviewStore(preferences: prefsA)
        ivA.connect(libA, remember: false)
        let syncA = SyncCoordinator(stateDir: root.appendingPathComponent("stateA", isDirectory: true), libraryDir: libA, helperURL: helperURL, useKeychain: false)
        syncA.attach(to: storeA, interviewStore: ivA)
        defer { syncA.shutdown() }

        let storeB = QuotaStore(storageURL: root.appendingPathComponent("devB/Way2Offer.w2odata"), preferences: nil, widgetPublisher: SyncM5NoopWidgetPublisher())
        let ivB = InterviewStore(preferences: prefsB)
        ivB.connect(libB, remember: false)
        let syncB = SyncCoordinator(stateDir: root.appendingPathComponent("stateB", isDirectory: true), libraryDir: libB, helperURL: helperURL, useKeychain: false)
        syncB.attach(to: storeB, interviewStore: ivB)
        defer { syncB.shutdown() }

        // 1. Connect Mac A & Mac B over encrypted folder sync.
        let prevA = try await syncA.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m5-pass-99", deviceName: "Mac-A"))
        _ = try await syncA.confirmConnect(previewID: prevA.previewID)
        #expect(syncA.status.scopeNotice.contains("面试"))

        let prevB = try await syncB.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m5-pass-99", deviceName: "Mac-B"))
        _ = try await syncB.confirmConnect(previewID: prevB.previewID, strategy: "replace_local")

        // 2. Mac A creates JD, plan, active bank session (+ Q1 answer), memorization list, and external receipt!
        let jd = ivA.saveJobDescription(existingID: nil, company: "示例科技", role: "后端研发", content: "熟悉 Go 与 Redis")
        #expect(jd != nil)
        let plan = try ivA.generatePlan(role: "后端研发", projects: [], sections: ["八股"], total: 2, reviews: 0, fresh: 2, ratio: nil)
        try ivA.start(role: "后端研发", projects: [], sections: ["八股"], mode: "daily", plan: plan)
        try ivA.answer("Mac A 先回答第 1 题")
        try ivA.generateDailyMemorization(role: "后端研发", projects: [], sections: ["八股"], total: 2, reviews: 0, fresh: 2, ratio: nil)
        let receipt = try ivA.importExternalInterviewReceipt(
            rawText: "总结\n```way2offer-receipt\n{\"overall_score\":82,\"summary\":\"基础扎实\",\"questions\":[{\"title\":\"缓存穿透\",\"score\":55,\"feedback\":\"需补充布隆过滤器\"}]}\n```",
            companyName: "示例科技", role: "后端研发", roundTitle: "一面", questionCount: 1,
            topicsSummary: "八股", providerName: "ChatGPT", modelName: "gpt-4o",
            jobDescriptionID: jd?.id, jobDescription: jd?.content ?? ""
        )

        _ = try await syncA.syncNow()
        let pullB = try await syncB.syncNow()
        #expect(pullB.interviewChanged == true)
        #expect(ivB.jobDescriptions.count == 1)
        #expect(ivB.plans.count == 1)
        #expect(ivB.memorizationLists.count == 1)
        #expect(ivB.sessions.count == 1 && ivB.sessions[0].active)
        #expect(ivB.freeSessions.count == 1)
        #expect(ivB.freeSessions[0].resultSummary?.overallScore == 82)

        // 3. T16: Mac B resumes active bank session, answers Q2, finishes, and marks weak receipt question mastered!
        let activeID = try #require(ivB.sessions.first?.id)
        ivB.resumeActiveSession(activeID)
        try ivB.next()
        try ivB.answer("Mac B 续答第 2 题")
        try ivB.finish(allowUngraded: true)
        let weakQID = try #require(ivB.freeSessions.first?.resultSummary?.questions?.first?.id)
        ivB.setFreeQuestionMastered(sessionID: receipt.id, questionID: weakQID, mastered: true)

        _ = try await syncB.syncNow()
        let pullA = try await syncA.syncNow()
        #expect(pullA.interviewChanged == true)
        let syncedSessionA = try #require(ivA.sessions.first(where: { $0.id == activeID }))
        #expect(!syncedSessionA.active)
        #expect(syncedSessionA.events.count == 2)
        #expect(ivA.freeSessions.first(where: { $0.id == receipt.id })?.resultSummary?.questions?.first?.mastered == true)
    }
}
