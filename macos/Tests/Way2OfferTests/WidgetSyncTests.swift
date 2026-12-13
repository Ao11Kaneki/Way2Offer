import Foundation
import Testing
@testable import Way2Offer

@MainActor
private final class RecordingWidgetPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    var fails = false
    func publish(_ workspace: WorkspaceData) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        snapshots.append(workspace)
    }
}
private struct FailingWorkspaceRepository: WorkspaceRepository {
    func load(from url: URL) throws -> WorkspaceData? { nil }
    func write(_ data: WorkspaceData, to url: URL) throws { throw CocoaError(.fileWriteNoPermission) }
}
private final class ToggleWorkspaceRepository: WorkspaceRepository {
    var value: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { value }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        value = data
    }
}

@MainActor
struct WidgetSyncTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaWidget-\(UUID())", isDirectory: true)
    }
    @Test func successfulChangesPublishAndUnchangedStateDoesNot() {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let publisher = RecordingWidgetPublisher()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, widgetPublisher: publisher)
        #expect(publisher.snapshots.count == 1)
        var draft = TaskDraft(); draft.title = "Study"; store.addTask(draft)
        #expect(publisher.snapshots.count == 2)
        let id = store.tasks[0].id
        store.setProgress(id, value: 2)
        #expect(publisher.snapshots.last?.tasks[0].completed == 2)
        let count = publisher.snapshots.count
        store.save(); store.setProgress(id, value: 2)
        #expect(publisher.snapshots.count == count)
        var edit = TaskDraft(task: store.tasks[0]); edit.title = "Updated"
        #expect(store.updateTask(id, draft: edit))
        #expect(publisher.snapshots.last?.tasks[0].title == "Updated")
        store.setLanguage(.english)
        #expect(publisher.snapshots.last?.language == .english)
        store.deleteTask(id)
        #expect(publisher.snapshots.last?.tasks.isEmpty == true)
    }
    @Test func failedSaveNeverPublishesUncommittedProgress() {
        let publisher = RecordingWidgetPublisher()
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-dailyquota-widget.json"), preferences: nil,
                               repository: FailingWorkspaceRepository(), widgetPublisher: publisher)
        var draft = TaskDraft(); draft.title = "Unsaved"
        store.addTask(draft)
        #expect(publisher.snapshots.count == 1)
        #expect(publisher.snapshots.last?.tasks.isEmpty == true)
        #expect(store.errorMessage != nil)
    }
    @Test func widgetSnapshotRoundTripAndRolloverDoNotAlterSavedWorkspace() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let publisher = RecordingWidgetPublisher()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, widgetPublisher: publisher)
        var draft = TaskDraft(); draft.title = "Study"; store.addTask(draft)
        store.setProgress(store.tasks[0].id, value: 1)
        try WidgetGoalCatalog(workspace: store.data).write(to: folder)
        let catalog = try WidgetGoalCatalog.load(from: folder)
        let goal = try #require(catalog.goal(id: store.activeGoal?.id))
        let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: store.data.currentDay)!
        let projected = goal.projected(at: nextDay)
        #expect(projected.tasks[0].carryOver == 2)
        #expect(projected.tasks[0].completed == 0)
        #expect(try WidgetGoalCatalog.load(from: folder).goal(id: store.activeGoal?.id)?.workspace.tasks[0].completed == 1)
    }
    @Test func failedWidgetPublicationCanRetryAfterSuccessfulSave() {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let publisher = RecordingWidgetPublisher()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, widgetPublisher: publisher)
        publisher.fails = true
        var draft = TaskDraft(); draft.title = "Retry"; store.addTask(draft)
        #expect(publisher.snapshots.count == 1)
        #expect(store.errorMessage != nil)
        publisher.fails = false
        #expect(store.save())
        #expect(publisher.snapshots.last?.tasks[0].title == "Retry")
    }

    @Test func widgetActionQueueProjectsSequentialClicksAndConsumesOnlyAfterSave() throws {
        let cache = folder(); defer { try? FileManager.default.removeItem(at: cache) }
        let storage = folder(); defer { try? FileManager.default.removeItem(at: storage) }
        let store = QuotaStore(storageURL: storage.appendingPathComponent("DailyQuota.json"), preferences: nil)
        var draft = TaskDraft(); draft.title = "Algorithms"
        store.addTask(draft)
        let goalID = try #require(store.activeGoal?.id)
        let taskID = try #require(store.tasks.first?.id)
        let day = WorkspaceData.dayKey(Date())
        try WidgetGoalCatalog(workspace: store.data).write(to: cache)

        #expect(try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: taskID, day: day, in: cache))
        #expect(try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: taskID, day: day, in: cache))
        let actions = try WidgetActionQueue.pending(in: cache)
        #expect(actions.map(\.completed) == [1, 2])

        var projected = try #require(WidgetGoalCatalog.load(from: cache).goal(id: goalID)?.projected(at: Date()))
        WidgetActionQueue.project(actions, onto: &projected, goalID: goalID, day: day)
        #expect(projected.tasks.first?.completed == 2)

        #expect(!(try WidgetActionQueue.consume(in: cache) { _ in false }))
        #expect(try WidgetActionQueue.pending(in: cache) == actions)
        var consumedActions: [WidgetPendingTaskAction] = []
        let consumed = try WidgetActionQueue.consume(in: cache) { batch in
            consumedActions = batch
            return true
        }
        #expect(consumed)
        #expect(consumedActions == actions)
        #expect(try WidgetActionQueue.pending(in: cache).isEmpty)
    }

    @Test func appImportsQueuedValuesIdempotentlyAndRetainsQueueOnSaveFailure() throws {
        let cache = folder(), storage = folder()
        defer { try? FileManager.default.removeItem(at: cache); try? FileManager.default.removeItem(at: storage) }
        let repository = ToggleWorkspaceRepository()
        let store = QuotaStore(storageURL: storage.appendingPathComponent("DailyQuota.json"), preferences: nil, repository: repository)
        var draft = TaskDraft(); draft.title = "Algorithms"
        store.addTask(draft)
        let goalID = try #require(store.activeGoal?.id)
        let taskID = try #require(store.tasks.first?.id)
        let now = Date(), day = WorkspaceData.dayKey(now)
        try WidgetGoalCatalog(workspace: store.data).write(to: cache)
        #expect(try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: taskID, day: day, in: cache))
        #expect(try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: taskID, day: day, in: cache))

        repository.fails = true
        #expect(!store.importPendingWidgetActions(from: cache, now: now))
        #expect(try WidgetActionQueue.pending(in: cache).count == 2)
        #expect(store.tasks.first?.completed == 0)

        repository.fails = false
        #expect(store.importPendingWidgetActions(from: cache, now: now))
        #expect(store.tasks.first?.completed == 2)
        #expect(try WidgetActionQueue.pending(in: cache).isEmpty)
        #expect(store.importPendingWidgetActions(from: cache, now: now))
        #expect(store.tasks.first?.completed == 2)
    }
}
