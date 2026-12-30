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
}
