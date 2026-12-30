import Foundation
import Testing
@testable import Way2Offer

struct PreOpenSourceRegressionTests {
    private func tempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2Offer-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func docRendererBlocksTraversalAbsoluteAndNonImageAndEmitsCSP() throws {
        let root = try tempDir("DocSec")
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try "TOP_SECRET".write(to: root.appendingPathComponent("secret.png"), atomically: true, encoding: .utf8)
        try "NOT_AN_IMAGE".write(to: docs.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        try "<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>".write(to: docs.appendingPathComponent("ok.svg"), atomically: true, encoding: .utf8)

        let md = """
        ![escape](../secret.png)
        ![abs](/etc/hosts)
        ![txt](./notes.txt)
        ![ok](./ok.svg)
        """
        let processed = InterviewProjectDocRenderer.preprocessMarkdown(md, sourceDirectory: docs, questionDisplayIDs: [])
        #expect(!processed.contains("VE9QX1NFQ1JFVA==")) // base64("TOP_SECRET")
        #expect(!processed.contains("Tk9UX0FOX0lNQUdF")) // base64("NOT_AN_IMAGE")
        #expect(!processed.contains("application/octet-stream"))
        #expect(processed.contains("data:image/svg+xml;base64,"))

        let html = InterviewProjectDocRenderer.buildHTML(preprocessedMarkdown: processed, isDark: false)
        #expect(html.contains("Content-Security-Policy"))
        #expect(html.contains("connect-src 'none'"))
        #expect(html.contains("securityLevel: 'strict'"))
        #expect(html.contains("sanitizeInto(root, renderedHTML)"))
    }

    @Test func localWorkspaceRepositoryReadsLegacyDailyQuotaAndCommitDayBackups() throws {
        let dir = try tempDir("LegacyMagic")
        defer { try? FileManager.default.removeItem(at: dir) }
        var ws = WorkspaceData()
        ws.tasks = [LearningTask(title: "LegacyTask", unit: .count, target: 3)]
        let json = try JSONEncoder().encode(ws)
        let compressed = try (json as NSData).compressed(using: .lzfse) as Data

        for (ext, magic) in [("dqdata", "DailyQuota-LZFSE-1\n"), ("cddata", "CommitDay-LZFSE-1\n")] {
            var payload = Data(magic.utf8)
            payload.append(compressed)
            let url = dir.appendingPathComponent("backup.\(ext)")
            try payload.write(to: url)
            let loaded = try LocalWorkspaceRepository().load(from: url)
            #expect(loaded?.tasks.first?.title == "LegacyTask")
        }
    }

    @Test func unifiedBackupRoundtripSanitizationAndTamperDetection() throws {
        let dir = try tempDir("UnifiedBackup")
        defer { try? FileManager.default.removeItem(at: dir) }
        let lib = dir.appendingPathComponent("InterviewLibrary", isDirectory: true)
        try FileManager.default.createDirectory(at: lib.appendingPathComponent("data"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lib.appendingPathComponent("个人简历"), withIntermediateDirectories: true)
        try "PDFDATA".write(to: lib.appendingPathComponent("个人简历/my.pdf"), atomically: true, encoding: .utf8)

        let bank: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([.object(["id": .string("of"), "name": .string("OrderFlow"), "prefix": .string("OF"), "source_root": .string("/nonexistent/repo")])]),
            "experiences": .array([.object(["id": .string("exp1"), "name": .string("核心实习"), "kind": .string("internship"), "prefix": .string("SX1"), "company": .string("SecretCorp"), "team": .string("CoreTeam"), "confidentiality": .string("strict")])]),
            "questions": .array([.object(["id": .string("OF-001"), "title": .string("核心链路"), "section": .string("项目"), "project_id": .string("of"), "topic": .string("架构"), "answer": .string("核心答案")])])
        ]
        try JSONEncoder().encode(bank).write(to: lib.appendingPathComponent("data/bank.json"))
        try "{\"resumes\":[]}".write(to: lib.appendingPathComponent("data/resumes.json"), atomically: true, encoding: .utf8)

        var ws = WorkspaceData()
        ws.tasks = [LearningTask(title: "刷题", unit: .count, target: 5)]
        let notesBytes = Data("{\"version\":1,\"notes\":[]}".utf8)
        let prefs = UnifiedBackupPreferences(appearance: "dark", aiProfiles: nil, activeAIProfileID: nil)

        let sanitizedZip = dir.appendingPathComponent("sanitized.w2obackup")
        var opts = UnifiedBackupOptions.full
        opts.excludeSensitive = true
        let manifest = try UnifiedBackupArchive.exportBundle(
            to: sanitizedZip, workspace: ws, quickNotesData: notesBytes,
            interviewRoot: lib, preferences: prefs, options: opts
        )
        #expect(manifest.sanitizedExport == true)
        #expect(manifest.checksums["interview/个人简历/my.pdf"] == nil)
        #expect(manifest.checksums["interview/data/resumes.json"] == nil)

        let targetLib = dir.appendingPathComponent("RestoredLib", isDirectory: true)
        var restoredWS: WorkspaceData?
        let result = try UnifiedBackupArchive.importBundle(
            from: sanitizedZip,
            workspaceHandler: { restoredWS = $0 },
            quickNotesHandler: { _ in },
            interviewRoot: targetLib,
            preferencesHandler: { _ in }
        )
        #expect(restoredWS?.tasks.first?.title == "刷题")
        #expect(result.missingLocalPaths.contains { $0.contains("/nonexistent/repo") })
        let importedBank = try InterviewRepository(root: targetLib).read("data/bank.json")
        #expect(importedBank.records("experiences").first?.text("company") == "")
        #expect(importedBank.records("experiences").first?.text("team") == "")
    }

    @Test func engineExcludesDeprecatedRecyclesPracticedPoolAndHonorsZeroRatio() {
        let now = Date()
        let qActive = InterviewQuestion(raw: ["id": .string("OF-001"), "title": .string("现行架构"), "section": .string("项目"), "project_id": .string("of"), "topic": .string("架构"), "answer": .string("答案")])
        let qDeprecated = InterviewQuestion(raw: ["id": .string("OF-002"), "title": .string("已删除旧模块"), "section": .string("项目"), "project_id": .string("of"), "topic": .string("架构"), "answer": .string("旧答案"), "status": .string("deprecated")])
        let qBG = InterviewQuestion(raw: ["id": .string("BG-001"), "title": .string("Redis 持久化"), "section": .string("八股"), "topic": .string("Redis"), "answer": .string("RDB 和 AOF")])

        let session = InterviewSession(raw: [
            "session_id": .string("s1"),
            "status": .string("finished"),
            "events": .array([
                .object(["event_id": .string("E1"), "question_id": .string("OF-001"), "disposition": .string("answered"), "score": .number(90), "assessed_at": .string(InterviewClock.timestamp(now))]),
                .object(["event_id": .string("E2"), "question_id": .string("OF-002"), "disposition": .string("answered"), "score": .number(40), "assessed_at": .string(InterviewClock.timestamp(now.addingTimeInterval(-86400 * 5)))]),
                .object(["event_id": .string("E3"), "question_id": .string("BG-001"), "disposition": .string("answered"), "score": .number(95), "assessed_at": .string(InterviewClock.timestamp(now))])
            ])
        ])
        let engine = InterviewEngine(questions: [qActive, qDeprecated, qBG], sessions: [session], config: [:])
        // Deprecated question must not appear in due reviews or eligible pool.
        #expect(!engine.due(on: now).contains { $0.id == "OF-002" })
        let eligible = engine.eligible(projects: ["of"], sections: ["项目", "八股"])
        #expect(eligible.map(\.id) == ["OF-001", "BG-001"])

        // Direct memorization (allowRecycle: true) recycles practiced questions instead of returning an empty plan.
        let plan = engine.makePlan(role: "后端", projects: ["of"], sections: ["项目", "八股"], date: now, total: 2, reviews: 0, newCount: 2, ratio: 0.0, allowRecycle: true)
        #expect(!plan.items.isEmpty)
        #expect(plan.items.contains("BG-001"))
    }

    @Test func personalInterviewExportHandlesDuplicateQuestionIDsWithoutCrashing() {
        let q = InterviewQuestion(raw: ["id": .string("BG-001"), "title": .string("Redis 持久化"), "section": .string("八股"), "topic": .string("Redis"), "answer": .string("RDB/AOF")])
        let pi = PersonalInterview(raw: [
            "id": .string("PI-1"),
            "company": .string("示例公司"),
            "round": .string("一面"),
            "date": .string("2026-12-01"),
            "items": .array([
                .object(["raw_question": .string("RDB 和 AOF 区别？"), "question_id": .string("BG-001")]),
                .object(["raw_question": .string("AOF 重写机制？"), "question_id": .string("BG-001")])
            ])
        ])
        let files = InterviewBankExport.documents(
            questions: [q], projects: [], experiences: [], selected: [],
            tag: "重点高频", personalInterviews: [pi]
        )
        let exported = files.first { $0.key.hasPrefix(InterviewBankExport.personalInterviewsDirectory + "/") }?.value
        #expect(exported != nil)
        #expect(exported?.contains("RDB 和 AOF 区别？") == true)
        #expect(exported?.contains("AOF 重写机制？") == true)
    }

    @MainActor
    @Test func corruptQuickNotesPreservesOriginalFileOnWrite() throws {
        let dir = try tempDir("CorruptNotes")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("quick-notes.json")
        let corrupt = Data("{ not valid json".utf8)
        try corrupt.write(to: file)

        let store = QuickNoteStore(storageURL: file)
        #expect(store.canSave == false)
        _ = store.createNote(title: "New", content: "Should not overwrite")
        store.flushPendingSave()
        #expect(try Data(contentsOf: file) == corrupt)
    }

    @MainActor
    @Test func widgetCompletionsFromYesterdaySurviveMidnightRollover() throws {
        let dir = try tempDir("WidgetMidnight")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cal = Calendar.current
        let day1 = cal.startOfDay(for: Date().addingTimeInterval(-86400))
        let day2 = cal.date(byAdding: .day, value: 1, to: day1)!
        let task = LearningTask(title: "背八股", unit: .count, target: 2, daily: true, createdAt: day1, activeTarget: 2)
        var ws = WorkspaceData(tasks: [task], currentDay: day1)
        _ = ws.adoptLegacyGoal(now: day1)
        let goalID = try #require(ws.selectedGoalID)
        let storeURL = dir.appendingPathComponent("Way2Offer.w2odata")
        try LocalWorkspaceRepository().write(ws, to: storeURL)

        let widgetDir = dir.appendingPathComponent("Widgets", isDirectory: true)
        let catalog = WidgetGoalCatalog(workspace: ws, now: day1)
        try catalog.write(to: widgetDir)
        let enqueued = try WidgetActionQueue.enqueue(.setCompletion(true), goalID: goalID, taskID: task.id, day: WorkspaceData.dayKey(day1), in: widgetDir)
        #expect(enqueued)

        // Widget timeline rollover projection preserves Day 1 completion (no fake carryover on Day 2).
        let actions = try WidgetActionQueue.pending(in: widgetDir)
        let snapshot = try #require(catalog.goal(id: goalID))
        let projectedDay2 = WidgetActionQueue.projectWithRollover(actions, onto: snapshot, at: day2)
        #expect(projectedDay2.tasks.first?.carryOver == 0)
        #expect(projectedDay2.history[WorkspaceData.dayKey(day1)] == .complete)

        // Main app import before advanceDay also preserves Day 1 completion.
        let store = QuotaStore(storageURL: storeURL, preferences: nil, now: day1, widgetPublisher: NoopWidgetPublisher())
        #expect(store.importPendingWidgetActions(from: widgetDir, now: day2))
        store.advanceDay(to: day2)
        #expect(store.data.history[WorkspaceData.dayKey(day1)] == .complete)
        #expect(store.tasks.first?.carryOver == 0)
    }

    @MainActor
    @Test func libraryExcludesDeprecatedQuestionsAcrossStoreExportCompanyAndDuplicates() throws {
        let dir = try tempDir("DeprecatedFilter")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = InterviewRepository(root: dir)
        let bank: InterviewRecord = [
            "projects": .array([]),
            "memorization_bank_ids": .strings(["BG-219", "BG-374"]),
            "questions": .array([
                .object([
                    "id": .string("BG-219"),
                    "section": .string("八股"),
                    "topic": .string("Agent框架与MCP/Skill设计"),
                    "title": .string("Agent Skill 怎么设计和执行？"),
                    "answer": .string("详细解析"),
                    "memorization_answer": .string("口述速答"),
                    "seen_in": .strings(["2026-03-22 字节跳动一面"])
                ]),
                .object([
                    "id": .string("BG-374"),
                    "section": .string("八股"),
                    "topic": .string("Agent框架与MCP/Skill与MCP"),
                    "title": .string("Skill 和 MCP 在加载和调用方式上有什么不同？"),
                    "answer": .string("旧卡详细解析"),
                    "status": .string("deprecated"),
                    "seen_in": .strings(["2026-03-22 字节跳动一面", "2026-03-30 腾讯一面"])
                ])
            ])
        ]
        try repo.write(bank, path: AppStoragePaths.interviewBankPath, create: true)

        let prefs = UserDefaults(suiteName: "DeprecatedFilter-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs)
        store.connect(dir)

        #expect(store.error == nil)
        #expect(store.questions.map(\.id) == ["BG-219"])
        #expect(store.allQuestions.map(\.id) == ["BG-219", "BG-374"])
        #expect(store.cachedMemorizationBank.map(\.id) == ["BG-219"])
        #expect(store.cachedGroupCounts.values.reduce(0, +) == 1)
        #expect(store.cachedAvailableCompanies.map(\.name) == ["字节跳动"])

        let companyRes = InterviewCompanyCatalog.query("腾讯", questions: store.allQuestions)
        #expect(companyRes?.matches.isEmpty == true)

        let docs = InterviewBankExport.documents(
            questions: store.allQuestions, projects: [], experiences: [],
            selected: ["BG-219", "BG-374"], tag: ""
        )
        #expect(docs.keys.contains { $0.contains("BG-219") })
        #expect(!docs.keys.contains { $0.contains("BG-374") })

        let dups = InterviewQuestionDraft.findDuplicates(
            title: "Skill 和 MCP 在加载和调用方式上有什么不同？",
            in: store.allQuestions
        )
        #expect(dups.isEmpty)

        // Disk bank.json preserves deprecated records after active question edits.
        var draft = InterviewQuestionDraft()
        draft.section = "八股"
        draft.topic = "Agent框架与MCP"
        draft.title = "Skill 和 MCP 在加载和调用方式上有什么不同？"
        draft.answer = "新建活跃题"
        let createdID = try store.createQuestion(draft: draft)
        #expect(createdID != "BG-374")
        let diskIDs = try repo.read(AppStoragePaths.interviewBankPath).records("questions").map { $0.text("id") }
        #expect(diskIDs.contains("BG-374"))
    }

    @Test func unifiedBackupPartialExportAndSectionPreservingImport() throws {
        let dir = try tempDir("PartialBackup")
        defer { try? FileManager.default.removeItem(at: dir) }
        let srcLib = dir.appendingPathComponent("SrcLib", isDirectory: true)
        try FileManager.default.createDirectory(at: srcLib.appendingPathComponent("data"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: srcLib.appendingPathComponent("练习记录/free_sessions"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: srcLib.appendingPathComponent("题目图片"), withIntermediateDirectories: true)
        try Data("BGIMG".utf8).write(to: srcLib.appendingPathComponent("题目图片/bg.png"))
        try Data("PRJIMG".utf8).write(to: srcLib.appendingPathComponent("题目图片/prj.png"))
        try Data("{\"id\":\"fs-new\",\"title\":\"新自由复盘\"}".utf8).write(to: srcLib.appendingPathComponent("练习记录/free_sessions/fs-new.json"))

        let srcBank: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([.object(["id": .string("p1"), "name": .string("SrcProj"), "prefix": .string("SP")])]),
            "questions": .array([
                .object(["id": .string("BG-101"), "title": .string("新八股题"), "section": .string("八股"), "topic": .string("Redis"), "answer": .string("![图](题目图片/bg.png)")]),
                .object(["id": .string("SP-001"), "title": .string("源项目题"), "section": .string("项目"), "project_id": .string("p1"), "topic": .string("架构"), "answer": .string("![图](题目图片/prj.png)")]),
                .object(["id": .string("ALG-001"), "title": .string("两数之和"), "section": .string("算法"), "topic": .string("数组"), "answer": .string("哈希")])
            ]),
            "memorization_bank_ids": .strings(["BG-101", "SP-001"])
        ]
        try JSONEncoder().encode(srcBank).write(to: srcLib.appendingPathComponent("data/bank.json"))
        try Data("{\"schemaVersion\":1,\"sheets\":[],\"statusOptions\":[],\"channelOptions\":[],\"jobTypeOptions\":[],\"customFields\":[],\"records\":[{\"id\":\"r1\",\"sheetId\":\"s1\",\"company\":\"NewCo\",\"role\":\"BE\",\"status\":\"applied\",\"channel\":\"官网\",\"jobType\":\"summer_intern\",\"createdAt\":\"2026-12-01\",\"updatedAt\":\"2026-12-01\"}]}".utf8)
            .write(to: srcLib.appendingPathComponent("data/job_board.json"))

        // 1. Export ONLY 八股题库 + 自由模拟复盘
        let partialZip = dir.appendingPathComponent("partial.w2obackup")
        let manifest = try UnifiedBackupArchive.exportBundle(
            to: partialZip, workspace: nil, quickNotesData: nil, interviewRoot: srcLib, preferences: nil,
            options: UnifiedBackupOptions(parts: [.knowledgeBank, .freeSessions])
        )
        #expect(manifest.schemaVersion == 2)
        #expect(manifest.includedParts == ["knowledge_bank", "free_sessions"])
        #expect(manifest.checksums["interview/题目图片/bg.png"] != nil)
        #expect(manifest.checksums["interview/题目图片/prj.png"] == nil)
        #expect(manifest.checksums["interview/data/job_board.json"] == nil)

        let insp = try UnifiedBackupArchive.inspectBundle(at: partialZip)
        #expect(insp.availableParts == [.knowledgeBank, .freeSessions])
        #expect(insp.partCounts[.knowledgeBank] == 1)
        #expect(insp.partCounts[.freeSessions] == 1)

        // 2. Prepare populated target library and import partial archive -> untouched sections MUST survive
        let dstLib = dir.appendingPathComponent("DstLib", isDirectory: true)
        try FileManager.default.createDirectory(at: dstLib.appendingPathComponent("data"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstLib.appendingPathComponent("个人简历"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstLib.appendingPathComponent("题目图片"), withIntermediateDirectories: true)
        try Data("KEEPIMG".utf8).write(to: dstLib.appendingPathComponent("题目图片/dst-prj.png"))
        try Data("KEEPPDF".utf8).write(to: dstLib.appendingPathComponent("个人简历/keep.pdf"))
        let dstBank: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([.object(["id": .string("dp"), "name": .string("DstProj"), "prefix": .string("DP")])]),
            "questions": .array([
                .object(["id": .string("BG-OLD"), "title": .string("旧八股题"), "section": .string("八股"), "topic": .string("MySQL"), "answer": .string("旧答案")]),
                .object(["id": .string("DP-001"), "title": .string("目标项目题"), "section": .string("项目"), "project_id": .string("dp"), "topic": .string("架构"), "answer": .string("保留")])
            ]),
            "memorization_bank_ids": .strings(["BG-OLD", "DP-001"])
        ]
        try JSONEncoder().encode(dstBank).write(to: dstLib.appendingPathComponent("data/bank.json"))

        let res = try UnifiedBackupArchive.importBundle(
            from: partialZip,
            options: UnifiedBackupOptions(parts: [.knowledgeBank, .freeSessions]),
            workspaceHandler: nil, quickNotesHandler: nil, interviewRoot: dstLib, preferencesHandler: nil
        )
        #expect(res.restoredParts == [.knowledgeBank, .freeSessions])
        let merged = try InterviewRepository(root: dstLib).read("data/bank.json")
        let qIDs = Set(merged.records("questions").map { $0.text("id") })
        #expect(qIDs == Set(["BG-101", "DP-001"]))
        #expect(Set(merged.strings("memorization_bank_ids")) == Set(["BG-101", "DP-001"]))
        #expect(FileManager.default.fileExists(atPath: dstLib.appendingPathComponent("个人简历/keep.pdf").path))
        #expect(FileManager.default.fileExists(atPath: dstLib.appendingPathComponent("题目图片/dst-prj.png").path))
        #expect(FileManager.default.fileExists(atPath: dstLib.appendingPathComponent("题目图片/bg.png").path))
        #expect(FileManager.default.fileExists(atPath: dstLib.appendingPathComponent("练习记录/free_sessions/fs-new.json").path))

        // 3. Export ONLY job_board (no bank.json in archive) and restore without touching bank.json
        let boardZip = dir.appendingPathComponent("board.w2obackup")
        let boardManifest = try UnifiedBackupArchive.exportBundle(
            to: boardZip, workspace: nil, quickNotesData: nil, interviewRoot: srcLib, preferences: nil,
            options: UnifiedBackupOptions(parts: [.jobBoard])
        )
        #expect(boardManifest.schemaVersion == 2)
        #expect(boardManifest.checksums["interview/data/bank.json"] == nil)
        let boardInsp = try UnifiedBackupArchive.inspectBundle(at: boardZip)
        #expect(boardInsp.containsInterviewLibrary == true)
        #expect(boardInsp.availableParts == [.jobBoard])
        _ = try UnifiedBackupArchive.importBundle(
            from: boardZip, options: UnifiedBackupOptions(parts: [.jobBoard]),
            workspaceHandler: nil, quickNotesHandler: nil, interviewRoot: dstLib, preferencesHandler: nil
        )
        #expect(FileManager.default.fileExists(atPath: dstLib.appendingPathComponent("data/job_board.json").path))
        let bankAfterBoard = try InterviewRepository(root: dstLib).read("data/bank.json")
        #expect(Set(bankAfterBoard.records("questions").map { $0.text("id") }) == Set(["BG-101", "DP-001"]))
    }
}

private struct NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}
