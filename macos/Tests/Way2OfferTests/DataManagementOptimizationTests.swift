import Foundation
import Testing
@testable import Way2Offer

@MainActor
private final class CountingWidgetPublisher: WidgetPublishing {
    var publishCount = 0
    func publish(_ workspace: WorkspaceData) throws {
        publishCount += 1
    }
}

private final class CountingWorkspaceRepository: WorkspaceRepository {
    var value: WorkspaceData?
    var writeCount = 0
    func load(from url: URL) throws -> WorkspaceData? { value }
    func write(_ data: WorkspaceData, to url: URL) throws {
        writeCount += 1
        value = data
    }
}

@MainActor
struct DataManagementOptimizationTests {
    private func tempFolder(_ prefix: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func workspaceRollingDailyBackupsExportAndRestore() throws {
        let folder = tempFolder("WorkspaceBackup")
        defer { try? FileManager.default.removeItem(at: folder) }
        let storageURL = folder.appendingPathComponent(AppStoragePaths.workspaceFileName)
        let store = QuotaStore(storageURL: storageURL, preferences: nil)
        var draft = TaskDraft(); draft.title = "算法刷题"
        store.addTask(draft)
        store.setProgress(store.tasks[0].id, value: 2)

        // Daily automatic backup created on subsequent save.
        let backupFiles = try FileManager.default.contentsOfDirectory(atPath: store.backupsFolderURL.path)
        #expect(backupFiles.count == 1)

        // Rolling pruning enforces cap.
        let baseDay = Calendar.current.startOfDay(for: Date())
        for offset in 1...12 {
            let day = Calendar.current.date(byAdding: .day, value: offset, to: baseDay)!
            _ = WorkspaceBackupManager.createDailyBackupIfNeeded(for: storageURL, now: day, keep: 5)
        }
        let pruned = try FileManager.default.contentsOfDirectory(atPath: store.backupsFolderURL.path)
            .filter { $0.hasPrefix("workspace-") }
        #expect(pruned.count == 5)

        // Export JSON, mutate workspace, then restore from JSON backup.
        let exportURL = folder.appendingPathComponent("export.json")
        try store.exportWorkspaceBackup(to: exportURL)
        store.setProgress(store.tasks[0].id, value: 0)
        #expect(store.tasks[0].completed == 0)

        try store.restoreWorkspaceBackup(from: exportURL)
        #expect(store.tasks[0].completed == 2)
        let afterRestoreBackups = try FileManager.default.contentsOfDirectory(atPath: store.backupsFolderURL.path)
        #expect(afterRestoreBackups.contains { $0.contains("before-restore") })
    }

    @Test func widgetPendingActionsBatchIntoSingleSaveAndPublish() throws {
        let cache = tempFolder("WidgetBatchCache")
        defer { try? FileManager.default.removeItem(at: cache) }
        let repo = CountingWorkspaceRepository()
        let publisher = CountingWidgetPublisher()
        let store = QuotaStore(
            storageURL: cache.appendingPathComponent(AppStoragePaths.workspaceFileName),
            preferences: nil,
            repository: repo,
            widgetPublisher: publisher
        )
        var draft1 = TaskDraft(); draft1.title = "Task 1"; store.addTask(draft1)
        var draft2 = TaskDraft(); draft2.title = "Task 2"; store.addTask(draft2)
        let goalID = try #require(store.activeGoal?.id)
        let day = WorkspaceData.dayKey(Date())
        try WidgetGoalCatalog(workspace: store.data).write(to: cache)

        // Enqueue multiple actions across tasks.
        #expect(try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: store.tasks[0].id, day: day, in: cache))
        #expect(try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: store.tasks[0].id, day: day, in: cache))
        #expect(try WidgetActionQueue.enqueue(.setCompletion(true), goalID: goalID, taskID: store.tasks[1].id, day: day, in: cache))

        let writesBefore = repo.writeCount
        let publishesBefore = publisher.publishCount
        #expect(store.importPendingWidgetActions(from: cache))
        #expect(store.tasks[0].completed == 2)
        #expect(store.tasks[1].completed == 3)
        // Must batch into a single disk write and widget publish.
        #expect(repo.writeCount == writesBefore + 1)
        #expect(publisher.publishCount == publishesBefore + 1)
        #expect(try WidgetActionQueue.pending(in: cache).isEmpty)

        // Legacy WidgetWorkspace.json cleanup.
        let legacyFile = cache.appendingPathComponent(WidgetWorkspace.legacyFileName)
        try Data("legacy".utf8).write(to: legacyFile)
        WidgetWorkspace.removeLegacySnapshot(in: cache)
        #expect(!FileManager.default.fileExists(atPath: legacyFile.path))
    }

    @Test func interviewBackupThrottlesMemorizationAndPrunesToCap() throws {
        let root = tempFolder("InterviewBackup")
        defer { try? FileManager.default.removeItem(at: root) }
        let sample = Data("{\"questions\":[]}".utf8)
        let base = Date()

        // First memorization toggle creates a backup; second within 10 minutes is throttled.
        let first = try InterviewBackupManager.backupBytes(sample, root: root, reason: .memorization, now: base)
        #expect(first != nil)
        let second = try InterviewBackupManager.backupBytes(sample, root: root, reason: .memorization, now: base.addingTimeInterval(60))
        #expect(second == nil)

        // Edit backups always write and enforce the retention cap.
        for i in 1...8 {
            let url = try InterviewBackupManager.backupBytes(sample, root: root, reason: .edit, now: base.addingTimeInterval(Double(i)), keep: 5)
            #expect(url != nil)
        }
        let backupsFolder = root.appendingPathComponent(AppStoragePaths.interviewBackupsFolderPath)
        let files = try FileManager.default.contentsOfDirectory(atPath: backupsFolder.path).filter { $0.hasSuffix(".json") }
        #expect(files.count == 5)
    }

    @Test func obsidianDirectSyncAvoidsLocalBankDuplicateAndCleansOldMirror() async throws {
        let root = tempFolder("DirectObsidian")
        defer { try? FileManager.default.removeItem(at: root) }
        let cloud = root.appendingPathComponent("ObsidianVault/Way2Offer知识库", isDirectory: true)
        let local = root.appendingPathComponent("练习记录", isDirectory: true)
        let repo = InterviewRepository(root: root)
        let q: InterviewRecord = [
            "id": .string("BG-001"), "title": .string("Redis 持久化"),
            "section": .string("八股"), "project_id": .null, "topic": .string("Redis"),
            "answer": .string("RDB 与 AOF。"), "memorization_answer": .string("1. **结论**：RDB 与 AOF。"),
            "key_points": .strings(["RDB"]), "boundaries": .strings(["刷盘"]), "seen_in": .strings(["某厂"])
        ]
        try repo.write(["projects": .array([]), "questions": .array([.object(q)])], path: AppStoragePaths.interviewBankPath, create: true)
        try repo.write([:], path: AppStoragePaths.interviewConfigPath, create: true)

        let store = InterviewStore(preferences: UserDefaults(suiteName: "DirectSync-\(UUID().uuidString)")!)
        store.connect(root)

        // Simulate a legacy local mirror plus a user-authored note.
        try store.exportBank()
        let userNote = local.appendingPathComponent("01_总题库/个人笔记.md")
        try repo.writeText("手写笔记", to: userNote)
        #expect(FileManager.default.fileExists(atPath: local.appendingPathComponent("01_总题库/01_八股题库-数据库与缓存/01_Redis/BG-001.md").path))

        // Configure Obsidian output and sync: writes directly to Obsidian and removes managed local mirror.
        try store.saveOutputFolder(cloud)
        await store.synchronize()
        #expect(store.syncError == nil)
        #expect(FileManager.default.fileExists(atPath: cloud.appendingPathComponent("01_总题库/01_八股题库-数据库与缓存/01_Redis/BG-001.md").path))
        #expect(!FileManager.default.fileExists(atPath: local.appendingPathComponent("01_总题库/01_八股题库-数据库与缓存/01_Redis/BG-001.md").path))
        #expect(FileManager.default.fileExists(atPath: userNote.path))
    }

    @Test func unifiedBackupPrunesPracticeLinksPersonalLeaksAndObsidianDeadLinks() throws {
        let root = tempFolder("CrossModuleExport")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let repo = InterviewRepository(root: root)
        let linkedSrc = root.appendingPathComponent("external-arch.md")
        try "# 外部全景文档\n\n参见 OF-001。".write(to: linkedSrc, atomically: true, encoding: .utf8)

        let bank: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([.object(["id": .string("p1"), "name": .string("OrderFlow"), "prefix": .string("OF"), "source_root": .string("/Users/me/secret")])]),
            "questions": .array([
                .object([
                    "id": .string("BG-001"), "title": .string("缓存穿透"), "section": .string("八股"), "project_id": .null, "topic": .string("Redis"),
                    "answer": .string("布隆过滤器与空值缓存。"), "memorization_answer": .string("核心是布隆过滤器和空值缓存。"),
                    "related_ids": .strings(["BG-002", "OF-001"]),
                    "seen_in": .strings(["2026-03-01 公开面经", "2026-04-01 个人字节一面"]),
                    "personal_seen_in": .strings(["2026-04-01 个人字节一面"]),
                    "practice_links": .array([
                        InterviewPracticeLink(kind: "project", entityID: "p1", entityName: "OrderFlow", content: "OrderFlow 拦截非法请求。", oralHook: "在我的 OrderFlow 项目里用布隆拦截。", questionIDs: ["OF-001"]).rawValue
                    ])
                ]),
                .object([
                    "id": .string("BG-002"), "title": .string("线程池"), "section": .string("八股"), "project_id": .null, "topic": .string("Java并发"),
                    "answer": .string("七大参数。\n\n**项目实战联动（OrderFlow）**：OrderFlow 异步发券用了自定义线程池。"),
                    "memorization_answer": .string("线程池有七大参数。\n\n在我的 OrderFlow 项目里用它做了异步发券。")
                ]),
                .object(["id": .string("OF-001"), "title": .string("订单并发"), "section": .string("项目"), "project_id": .string("p1"), "topic": .string("架构"), "answer": .string("实现细节")])
            ]),
            "memorization_bank_ids": .strings(["BG-001", "OF-001"]),
            "personal_interviews": .array([.object(["id": .string("pi-1"), "source_name": .string("2026-04-01 个人字节一面"), "company": .string("字节"), "project_ids": .strings(["p1"])])])
        ]
        try repo.write(bank, path: AppStoragePaths.interviewBankPath, create: true)
        try InterviewProjectDocs.save(InterviewProjectDocsRegistry(schemaVersion: 1, linkQuestions: true, documents: [
            InterviewProjectDoc(id: "d1", projectID: "p1", title: "全景文档", mode: .linked, sourcePath: linkedSrc.path, addedAt: "2026-12-31T00:00:00Z")
        ]), to: root)
        try repo.writeText(#"{"source":{"name":"2026-04-01 个人字节一面","is_personal":true,"raw_file":"面经/原文/priv.md"}}"#, to: root.appendingPathComponent("面经/导入记录/priv.json"))
        try repo.writeText("个人面经隐私", to: root.appendingPathComponent("面经/原文/priv.md"))
        try repo.writeText(#"{"source":{"name":"2026-03-01 公开面经","is_personal":false,"raw_file":"面经/原文/pub.md"}}"#, to: root.appendingPathComponent("面经/导入记录/pub.json"))
        try repo.writeText("公开面经", to: root.appendingPathComponent("面经/原文/pub.md"))

        // 1. Knowledge-only share export strips practice_links, legacy linkage, oral tail, personal_seen_in, related OF-001, memorization_bank_ids
        let shareZip = root.appendingPathComponent("share.w2obackup")
        _ = try UnifiedBackupArchive.exportBundle(to: shareZip, workspace: nil, quickNotesData: nil, interviewRoot: root, preferences: nil, options: UnifiedBackupOptions(parts: [.knowledgeBank], excludeSensitive: true, shareMode: true))
        let dst = tempFolder("RestoreShare")
        defer { try? FileManager.default.removeItem(at: dst) }
        _ = try UnifiedBackupArchive.importBundle(from: shareZip, options: UnifiedBackupOptions(parts: [.knowledgeBank]), workspaceHandler: nil, quickNotesHandler: nil, interviewRoot: dst, preferencesHandler: nil)
        let restoredText = try String(contentsOf: dst.appendingPathComponent("data/bank.json"), encoding: .utf8)
        #expect(!restoredText.contains("OrderFlow"))
        #expect(!restoredText.contains("OF-001"))
        #expect(!restoredText.contains("个人字节一面"))
        #expect(!restoredText.contains("memorization_bank_ids"))
        #expect(restoredText.contains("公开面经"))

        // 2. External interviews without personal interviews must NOT include priv.json or priv.md
        let extZip = root.appendingPathComponent("ext.w2obackup")
        _ = try UnifiedBackupArchive.exportBundle(to: extZip, workspace: nil, quickNotesData: nil, interviewRoot: root, preferences: nil, options: UnifiedBackupOptions(parts: [.externalInterviews], excludeSensitive: true))
        let dstExt = tempFolder("RestoreExt")
        defer { try? FileManager.default.removeItem(at: dstExt) }
        _ = try UnifiedBackupArchive.importBundle(from: extZip, options: UnifiedBackupOptions(parts: [.externalInterviews]), workspaceHandler: nil, quickNotesHandler: nil, interviewRoot: dstExt, preferencesHandler: nil)
        #expect(FileManager.default.fileExists(atPath: dstExt.appendingPathComponent("面经/原文/pub.md").path))
        #expect(!FileManager.default.fileExists(atPath: dstExt.appendingPathComponent("面经/原文/priv.md").path))
        #expect(!FileManager.default.fileExists(atPath: dstExt.appendingPathComponent("面经/导入记录/priv.json").path))

        // 2b. Linked project doc is materialized as copied file in archive
        let docZip = root.appendingPathComponent("docs.w2obackup")
        _ = try UnifiedBackupArchive.exportBundle(to: docZip, workspace: nil, quickNotesData: nil, interviewRoot: root, preferences: nil, options: UnifiedBackupOptions(parts: [.projectDocs]))
        let dstDoc = tempFolder("RestoreDocs")
        defer { try? FileManager.default.removeItem(at: dstDoc) }
        _ = try UnifiedBackupArchive.importBundle(from: docZip, options: UnifiedBackupOptions(parts: [.projectDocs]), workspaceHandler: nil, quickNotesHandler: nil, interviewRoot: dstDoc, preferencesHandler: nil)
        #expect(FileManager.default.fileExists(atPath: dstDoc.appendingPathComponent("项目文档/external-arch.md").path))
        let docReg = try InterviewProjectDocs.load(from: dstDoc)
        #expect(docReg.documents.first?.mode == .copied)

        // 3. Obsidian wikilinkMap skips unselected projectBank and strips project practice_links in knowledge-only export
        let qs = bank.records("questions").map(InterviewQuestion.init(raw:))
        let projs = bank.records("projects")
        let linkMapDocsOnly = InterviewProjectDocs.wikilinkMap(questions: qs, projects: projs, enabledSections: [.projectDocs])
        #expect(linkMapDocsOnly["OF-001"] == nil)
        let kbOnlyDocs = InterviewBankExport.documents(questions: qs, projects: projs, selected: [], tag: "", enabledSections: [.knowledgeBank])
        let bg1 = kbOnlyDocs.first { $0.key.hasSuffix("BG-001.md") }?.value ?? ""
        #expect(!bg1.isEmpty && !bg1.contains("OrderFlow"))
        let kbWithProjDocs = InterviewBankExport.documents(questions: qs, projects: projs, selected: [], tag: "", enabledSections: [.knowledgeBank, .projectBank])
        let bg1WithProj = kbWithProjDocs.first { $0.key.hasSuffix("BG-001.md") }?.value ?? ""
        #expect(bg1WithProj.contains("项目实战联动（OrderFlow）"))
        #expect(bg1WithProj.contains("在我的 OrderFlow 项目里用布隆拦截"))
    }
}
