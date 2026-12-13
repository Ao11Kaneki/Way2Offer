import Foundation
import Testing
@testable import Way2Offer

private final class GoalTestRepository: WorkspaceRepository {
    var stored: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { stored }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        stored = data
    }
}

@MainActor
private final class GoalTestPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

@MainActor
struct LearningGoalTests {
    private var now: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 10))! }
    private func later(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: now)! }
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaGoals-\(UUID())") }
    private func task(_ store: QuotaStore, title: String = "算法") -> UUID {
        var draft = TaskDraft(); draft.title = title
        store.addTask(draft, now: now)
        return store.tasks.last!.id
    }

    @Test func legacyAdoptionDoesNotChangeAnyLearningDataAndRunsOnce() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        var legacy = WorkspaceData(); legacy.currentDay = Calendar.current.startOfDay(for: now)
        legacy.tasks = [LearningTask(title: "旧任务", unit: .count, target: 3, createdAt: now, completed: 2)]
        legacy.setNote(taskID: legacy.tasks[0].id, title: "旧任务", content: "第十章", on: now, now: now)
        legacy.advanceDay(to: later(1))
        let url = folder.appendingPathComponent("Way2Offer.w2odata")
        try LocalWorkspaceRepository().write(legacy, to: url)
        let store = QuotaStore(storageURL: url, preferences: nil, now: later(1))
        #expect(GoalWorkspace(store.data) == GoalWorkspace(legacy))
        #expect(store.goals.count == 1)
        #expect(store.activeGoal?.title == "我的学习")
        #expect(store.activeGoal?.workspace == nil)
        #expect(QuotaStore(storageURL: url, preferences: nil, now: later(1)).data == store.data)
    }

    @Test func learningPeriodIncludesStartDayAndPredatesLegacyGoalCreation() {
        var data = WorkspaceData()
        data.currentDay = Calendar.current.startOfDay(for: now)
        data.adoptLegacyGoal(now: now)
        #expect(data.learningPeriod.days == 1)

        let firstRecord = Calendar.current.startOfDay(for: later(-12))
        data.history[WorkspaceData.dayKey(firstRecord)] = .complete
        #expect(data.learningPeriod.start == firstRecord)
        #expect(data.learningPeriod.days == 13)
    }

    @Test func switchingIsolatesTasksCollectionsNotesLeavesAndHistory() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let first = try #require(store.activeGoal?.id)
        let id = task(store)
        store.setProgress(id, value: 2)
        #expect(store.saveNote(for: id, content: "二叉树", on: now, now: now))
        #expect(store.addCategory("Code") != nil)
        #expect(store.addLeave(start: now, days: 1, reason: "出差", carryForward: false))
        let original = GoalWorkspace(store.data)
        let second = try #require(store.addGoal(title: "考研", now: now))
        #expect(store.tasks.isEmpty && store.categories.isEmpty && store.taskNotes.isEmpty)
        #expect(store.data.leaves.isEmpty && store.data.history.isEmpty)
        let other = task(store, title: "数学")
        store.setProgress(other, value: 3)
        #expect(store.selectGoal(first, now: now))
        #expect(GoalWorkspace(store.data) == original)
        #expect(store.data.goals?.first(where: { $0.id == first })?.workspace == nil)
        #expect(store.selectGoal(second, now: now))
        #expect(store.tasks.map(\.id) == [other])
        #expect(store.tasks[0].completed == 3)
        #expect(QuotaStore(storageURL: store.storageURL, preferences: nil, now: now).data == store.data)
    }

    @Test func inactiveGoalsSettleExactlyOnceWhenSelectedAndKeepPrepaidWork() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let first = try #require(store.activeGoal?.id)
        let id = task(store)
        store.setProgress(id, value: 5)
        #expect(store.advanceToNextDay(id, amount: 2, now: now))
        #expect(store.addGoal(title: "English", now: now) != nil)
        #expect(store.selectGoal(first, now: later(1)))
        #expect(store.tasks[0].activeAdvance == 2)
        #expect(store.tasks[0].totalTarget == 1)
        #expect(store.learningRecord(on: now).tasks[0].completed == 5)
        #expect(store.data.studiedDayCount == 1)
        let settled = store.data
        #expect(store.selectGoal(first, now: later(1)))
        #expect(store.data == settled)
        #expect(store.addGoal(title: "Another", now: later(1)) != nil)
        #expect(store.selectGoal(first, now: later(3)))
        #expect(store.tasks[0].carryOver == 4)
        #expect(store.tasks[0].totalTarget == 7)
    }

    @Test func completingGoalFreezesItsRecordsAndSelectsNextWithoutDeletingHistory() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let first = try #require(store.activeGoal?.id)
        let id = task(store)
        store.setProgress(id, value: 3)
        #expect(store.saveNote(for: id, content: "学完", on: now, now: now))
        let second = try #require(store.addGoal(title: "考研", now: now))
        #expect(store.selectGoal(first, now: now))
        #expect(store.completeGoal(first, now: now))
        #expect(store.activeGoal?.id == second)
        #expect(!store.selectGoal(first, now: later(5)))
        let frozen = try #require(store.data.workspace(for: first))
        #expect(frozen.currentLearningRecord().tasks[0].completed == 3)
        #expect(frozen.studiedDayCount == 1)
        #expect(frozen.taskNotes?.first?.content == "学完")
        store.advanceDay(to: later(5))
        #expect(GoalWorkspace(try #require(store.data.workspace(for: first))) == GoalWorkspace(frozen))
        #expect(!store.completeGoal(first, now: later(5)))
        #expect(store.goals.first(where: { $0.id == first })?.records.last?.kind == .finished)
    }

    @Test func completingInactiveGoalSettlesUntilCompletionThenFreezes() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let first = try #require(store.activeGoal?.id)
        let id = task(store); store.setProgress(id, value: 1)
        let second = try #require(store.addGoal(title: "考研", now: now))
        #expect(store.completeGoal(first, now: later(2)))
        #expect(store.activeGoal?.id == second)
        let stopped = try #require(store.data.workspace(for: first))
        #expect(stopped.tasks[0].carryOver == 5)
        #expect(stopped.dayRecords?[WorkspaceData.dayKey(now)]?.tasks[0].completed == 1)
        #expect(stopped.currentDay == Calendar.current.startOfDay(for: later(2)))
    }

    @Test func deletingLastGoalDoesNotRecreateItAndNewGoalStartsClean() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let first = try #require(store.activeGoal?.id)
        _ = task(store)
        #expect(store.deleteGoal(first, now: now))
        #expect(store.activeGoal == nil && store.goals.isEmpty && store.tasks.isEmpty)
        let restored = QuotaStore(storageURL: store.storageURL, preferences: nil, now: later(3))
        #expect(restored.goals.isEmpty && restored.activeGoal == nil)
        var draft = TaskDraft(); draft.title = "No owner"
        restored.addTask(draft, now: later(3))
        #expect(restored.tasks.isEmpty)
        #expect(restored.addGoal(title: "New start", now: later(3)) != nil)
        #expect(restored.goals.count == 1 && restored.tasks.isEmpty)
        #expect(restored.data.currentDay == Calendar.current.startOfDay(for: later(3)))
    }

    @Test func goalNotesAndRenamePersistAcrossCompletionAndValidateInputs() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let id = try #require(store.activeGoal?.id)
        #expect(store.renameGoal(id, title: "后端 / Agent 开发"))
        #expect(!store.renameGoal(id, title: " \n"))
        #expect(store.addGoal(title: String(repeating: "A", count: 121), now: now) == nil)
        #expect(store.addGoalNote(id, content: "  完成 RAG 实验  ", now: now))
        #expect(!store.addGoalNote(id, content: " ", now: now))
        let entry = try #require(store.goals[0].records.last)
        #expect(entry.content == "完成 RAG 实验")
        #expect(store.completeGoal(id, now: now))
        #expect(store.activeGoal == nil && store.tasks.isEmpty)
        #expect(store.addGoalNote(id, content: "复盘", now: later(1)))
        #expect(store.deleteGoalNote(entry.id, goalID: id))
        #expect(!store.deleteGoalNote(store.goals[0].records[0].id, goalID: id))
        let restored = QuotaStore(storageURL: store.storageURL, preferences: nil, now: later(3))
        #expect(restored.goals == store.goals)
        #expect(restored.activeGoal == nil)
    }

    @Test func failedGoalMutationsRollbackSelectionHistoryAndWidgetPublication() throws {
        let repository = GoalTestRepository()
        let publisher = GoalTestPublisher()
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-goals"), preferences: nil, now: now,
                               repository: repository, widgetPublisher: publisher)
        let first = try #require(store.activeGoal?.id)
        _ = task(store)
        let second = try #require(store.addGoal(title: "Second", now: now))
        let before = store.data
        let count = publisher.snapshots.count
        repository.fails = true
        #expect(!store.selectGoal(first, now: later(2)))
        #expect(!store.completeGoal(second, now: later(2)))
        #expect(!store.deleteGoal(second, now: now))
        #expect(store.addGoal(title: "Unsaved", now: now) == nil)
        #expect(!store.addGoalNote(first, content: "Unsaved", now: now))
        #expect(!store.renameGoal(first, title: "Unsaved"))
        #expect(store.data == before)
        #expect(publisher.snapshots.count == count)
        #expect(repository.stored == before)
    }

    @Test func archivedDeletionKeepsDailyProgressNotesAndSurvivesReload() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let id = task(store); store.setProgress(id, value: 3)
        #expect(store.saveNote(for: id, content: "第 8 节", on: now, now: now))
        #expect(store.stopLearning(id, as: .finished, now: now))
        let record = store.learningRecord(on: now)
        #expect(store.deleteArchivedTask(id))
        #expect(store.tasks.isEmpty && store.taskLifecycleRecords.isEmpty)
        #expect(store.learningRecord(on: now) == record)
        #expect(store.note(for: id, on: now)?.content == "第 8 节")
        #expect(store.data.studiedDayCount == 1)
        let restored = QuotaStore(storageURL: store.storageURL, preferences: nil, now: later(1))
        #expect(restored.learningRecord(on: now).tasks[0].completed == 3)
        #expect(restored.taskLifecycleRecords.isEmpty)
        #expect(restored.data.accumulatedWork(for: id).totalsByUnit.first?.total == 3)
    }

    @Test func archiveRecordDeletionProtectsActiveTaskAndFailureRollsBack() throws {
        let repository = GoalTestRepository()
        let publisher = GoalTestPublisher()
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-archive-goals"), preferences: nil, now: now,
                               repository: repository, widgetPublisher: publisher)
        let id = task(store)
        #expect(!store.deleteArchivedTask(id))
        #expect(store.stopLearning(id, as: .paused, now: now))
        let original = store.data; let count = publisher.snapshots.count
        repository.fails = true
        #expect(!store.deleteArchivedTask(id))
        #expect(store.data == original && publisher.snapshots.count == count)
        repository.fails = false
        #expect(store.resumeLearning(id, now: now))
        #expect(store.deleteArchivedTask(id))
        #expect(store.tasks[0].id == id && store.tasks[0].isLearningActive)
        #expect(store.taskLifecycleRecords.isEmpty)
    }

    @Test func lifecycleRecordDeletionRemovesOnlyThatEntry() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let id = task(store); store.setProgress(id, value: 2)
        #expect(store.stopLearning(id, as: .finished, now: now))
        let first = store.taskLifecycleRecords[0]
        #expect(store.resumeLearning(id, now: now))
        #expect(store.stopLearning(id, as: .paused, now: later(1)))
        #expect(store.taskLifecycleRecords.map(\.action) == [.finished, .resumed, .paused])
        // Deleting one status-change entry must not fall through to deleting the
        // archived task and every other record of it.
        #expect(store.deleteTaskLifecycleRecord(first.id))
        #expect(store.taskLifecycleRecords.map(\.action) == [.resumed, .paused])
        #expect(store.taskLifecycleRecords.allSatisfy { $0.taskID == id })
        #expect(store.tasks.contains { $0.id == id && !$0.isLearningActive })
        #expect(!store.deleteTaskLifecycleRecord(first.id))
        let restored = QuotaStore(storageURL: store.storageURL, preferences: nil, now: later(2))
        #expect(restored.taskLifecycleRecords.count == 2 && restored.tasks.count == 1)
    }

    @Test func widgetSnapshotContainsOnlySelectedGoalAndCompressedFileKeepsAllGoals() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let firstTask = task(store)
        store.setProgress(firstTask, value: 1)
        let second = try #require(store.addGoal(title: "考研", now: now))
        let secondTask = task(store, title: "数学")
        #expect(store.addGoalNote(second, content: "私有目标记录", now: now))
        let snapshot = WidgetWorkspace.displaySnapshot(store.data)
        #expect(snapshot.tasks.map(\.id) == [secondTask])
        #expect(snapshot.goals == nil && snapshot.selectedGoalID == nil)
        #expect(snapshot.taskNotes == nil && snapshot.taskLifecycleRecords == nil)
        #expect(snapshot.studiedDayCount == 0)
        #expect(try LocalWorkspaceRepository().load(from: store.storageURL) == store.data)
        #expect(store.goals.filter { $0.workspace != nil }.count == store.goals.count - 1)
    }
}
