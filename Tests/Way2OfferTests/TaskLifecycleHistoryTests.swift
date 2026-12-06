import Foundation
import Testing
@testable import Way2Offer

private final class LifecycleHistoryRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}

@MainActor
private final class LifecycleHistoryPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

@MainActor
struct TaskLifecycleHistoryTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 17))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }
    private func store(_ repository: LifecycleHistoryRepository = LifecycleHistoryRepository(),
                       publisher: LifecycleHistoryPublisher = LifecycleHistoryPublisher(), now: Date? = nil) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-lifecycle-history"), preferences: nil,
                   now: now ?? start, repository: repository, widgetPublisher: publisher)
    }
    private func add(to store: QuotaStore, goal: Bool = false) -> UUID {
        var draft = TaskDraft(); draft.title = "Java"; draft.amount = "3"
        draft.goalAmount = goal ? "5" : ""
        store.addTask(draft, now: start)
        return store.tasks.last!.id
    }

    @Test func finishedWorkRemainsInTodayHistoryAndSurvivesRolloverAndReload() throws {
        let repository = LifecycleHistoryRepository()
        let store = store(repository); let id = add(to: store, goal: true)
        store.setProgress(id, value: 5)
        #expect(store.saveNote(for: id, content: "学完泛型", on: start, now: start))
        let before = store.data.recordedLearningDay(on: start)
        #expect(store.stopLearning(id, as: .finished, now: start))
        #expect(store.todayTasks(on: start).isEmpty)
        let after = store.data.recordedLearningDay(on: start)
        #expect(after.record == before.record)
        #expect(after.notes == before.notes)
        #expect(after.status == .excellent)
        #expect(after.completedTasks == 1)
        for period in HistoryPeriod.allCases {
            let summary = store.data.learningSummary(period: period, containing: start)
            #expect(summary.completedTasks == 1)
            #expect(summary.requiredTasks == 1)
            #expect(summary.excellent == 1)
            #expect(summary.noteCount == 1)
        }
        let restored = self.store(repository)
        #expect(restored.learningRecord(on: start).tasks[0].completed == 5)
        #expect(restored.status(on: start) == .excellent)
        store.advanceDay(to: day(3))
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
        #expect(store.status(on: start) == .excellent)
        #expect(store.tasks[0].carryOver == 0)
        for offset in 1...3 {
            #expect(store.todayTasks(on: day(offset)).isEmpty)
            #expect(store.learningRecord(on: day(offset)).tasks.isEmpty)
            #expect(store.status(on: day(offset)) == .neutral)
        }
        #expect(try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data)) == store.data)
    }

    @Test func retiredAndLiveRowsMergeWithoutFreezingOtherProgressOrOldDays() {
        let store = store(); let finished = add(to: store), active = add(to: store)
        store.setProgress(finished, value: 3); store.setProgress(active, value: 3)
        store.advanceDay(to: day(1))
        let previous = store.learningRecord(on: start)
        store.setProgress(finished, value: 3)
        #expect(store.stopLearning(finished, as: .finished, now: day(1)))
        #expect(store.learningRecord(on: day(1)).tasks.map(\.completed) == [3, 0])
        #expect(store.status(on: day(1)) == .missed)
        store.setProgress(active, value: 3)
        #expect(store.learningRecord(on: day(1)).tasks.map(\.completed) == [3, 3])
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.learningRecord(on: start) == previous)
        store.advanceDay(to: day(2))
        #expect(store.learningRecord(on: day(1)).tasks.count == 2)
        #expect(store.learningRecord(on: day(2)).tasks.map(\.id) == [active])
        #expect(store.tasks.first(where: { $0.id == finished })?.carryOver == 0)
    }

    @Test func sameDayPauseResumeFinishUsesLatestProgressExactlyOnce() {
        let store = store(); let id = add(to: store, goal: true)
        store.setProgress(id, value: 2)
        #expect(store.stopLearning(id, as: .paused, now: start))
        #expect(store.learningRecord(on: start).tasks[0].completed == 2)
        #expect(store.resumeLearning(id, now: start))
        store.setProgress(id, value: 5)
        #expect(store.learningRecord(on: start).tasks.count == 1)
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
        #expect(store.stopLearning(id, as: .finished, now: start))
        #expect(store.learningRecord(on: start).tasks.count == 1)
        #expect(store.status(on: start) == .excellent)
        store.advanceDay(to: day(1))
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
    }

    @Test func finishedTaskCanResumeSameDayWithoutDuplicatingProgressOrAdvance() throws {
        let repository = LifecycleHistoryRepository(), publisher = LifecycleHistoryPublisher()
        let store = store(repository, publisher: publisher), id = add(to: store, goal: true)
        let categoryID = try #require(store.addCategory("Code"))
        var draft = TaskDraft(task: store.tasks[0]); draft.categoryID = categoryID; draft.countUnit = "道"
        #expect(store.updateTask(id, draft: draft, now: start))
        store.setProgress(id, value: 7)
        #expect(store.advanceToNextDay(id, amount: 2, now: start))
        #expect(store.saveNote(for: id, content: "泛型复习", on: start, now: start))
        let before = store.data.recordedLearningDay(on: start)
        #expect(store.stopLearning(id, as: .finished, now: start))
        #expect(store.resumeLearning(id, now: start))
        #expect(store.todayTasks(on: start).map(\.id) == [id])
        #expect(store.tasks[0].categoryID == categoryID)
        #expect(store.tasks[0].countUnit == "道")
        #expect(store.tasks[0].advanceSent == 2)
        #expect(store.tasks[0].advanceCredit == 2)
        #expect(store.data.recordedLearningDay(on: start).record == before.record)
        #expect(store.data.recordedLearningDay(on: start).notes == before.notes)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 7)
        #expect(store.taskLifecycleRecords.map(\.action) == [.finished, .resumed])
        #expect(publisher.snapshots.last?.orderedWidgetTasks(on: start).map(\.id) == [id])
        let unchanged = store.data, count = publisher.snapshots.count
        #expect(!store.resumeLearning(id, now: start))
        #expect(store.data == unchanged)
        #expect(publisher.snapshots.count == count)
        #expect(self.store(repository).tasks[0].isLearningActive)
    }

    @Test func finishedTaskResumesAfterSeveralDaysWithOnlyFrozenRemainderAndTodayQuota() throws {
        let repository = LifecycleHistoryRepository()
        let store = store(repository), id = add(to: store, goal: true)
        let originalGoal = try #require(store.activeGoal?.id)
        store.advanceDay(to: day(1))
        store.setProgress(id, value: 2)
        #expect(store.saveNote(for: id, content: "未完的章节", on: day(1), now: day(1)))
        #expect(store.stopLearning(id, as: .finished, now: day(1)))
        let archivedDay = store.learningRecord(on: day(1))
        // Restoration belongs to the selected goal, even if another goal has tasks.
        _ = try #require(store.addGoal(title: "Other", now: day(1)))
        let otherGoal = store.data
        #expect(!store.resumeLearning(id, now: day(1)))
        #expect(store.data == otherGoal)
        #expect(store.selectGoal(originalGoal, now: day(1)))
        #expect(store.resumeLearning(id, now: day(6)))
        #expect(store.tasks[0].completed == 0)
        #expect(store.tasks[0].carryOver == 4)
        #expect(store.tasks[0].totalTarget == 7)
        #expect(store.tasks[0].totalGoalTarget == 9)
        #expect(store.learningRecord(on: day(1)) == archivedDay)
        #expect(store.note(for: id, on: day(1))?.content == "未完的章节")
        for offset in 2..<6 { #expect(store.learningRecord(on: day(offset)).tasks.isEmpty) }
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 2)
        let restored = self.store(repository, now: day(6))
        #expect(restored.tasks == store.tasks)
        #expect(restored.taskLifecycleRecords.map(\.action) == [.finished, .resumed])
        restored.deleteTask(id)
        #expect(!restored.resumeLearning(id, now: day(6)))
    }

    @Test func failedArchiveRestorationRollsBackRolloverAndDoesNotPublish() {
        for state in [TaskLearningState.paused, .finished] {
            let repository = LifecycleHistoryRepository(), publisher = LifecycleHistoryPublisher()
            let store = store(repository, publisher: publisher), id = add(to: store)
            store.setProgress(id, value: 2)
            #expect(store.stopLearning(id, as: state, now: start))
            let original = store.data, count = publisher.snapshots.count
            repository.fails = true
            #expect(!store.resumeLearning(id, now: day(4)))
            #expect(store.data == original)
            #expect(repository.workspace == original)
            #expect(publisher.snapshots.count == count)
            repository.fails = false
            #expect(store.resumeLearning(id, now: day(4)))
            #expect(store.tasks[0].carryOver == 1)
            #expect(store.tasks[0].completed == 0)
            #expect(store.tasks[0].totalTarget == 4)
            #expect(store.taskLifecycleRecords.count == 2)
        }
    }

    @Test func undoAfterResumeDoesNotResurrectStaleCompletedWork() {
        let store = store(); let id = add(to: store)
        store.setProgress(id, value: 3)
        #expect(store.stopLearning(id, as: .paused, now: start))
        #expect(store.resumeLearning(id, now: start))
        store.setProgress(id, value: 0)
        #expect(store.learningRecord(on: start).tasks[0].completed == 0)
        #expect(store.stopLearning(id, as: .finished, now: start))
        #expect(store.learningRecord(on: start).tasks.isEmpty)
        #expect(store.status(on: start) == .neutral)
    }

    @Test func deletingArchivedTaskKeepsItsDailyQuotaAndNotes() {
        let repository = LifecycleHistoryRepository()
        let store = store(repository); let id = add(to: store, goal: true)
        store.setProgress(id, value: 5)
        #expect(store.saveNote(for: id, content: "完成课程", on: start, now: start))
        #expect(store.stopLearning(id, as: .finished, now: start))
        store.deleteTask(id)
        #expect(store.tasks.isEmpty)
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
        #expect(store.status(on: start) == .excellent)
        #expect(self.store(repository).learningRecord(on: start).tasks[0].title == "Java")
        store.advanceDay(to: day(1))
        #expect(store.learningRecord(on: start).tasks[0].goal == 5)
        #expect(store.note(for: id, on: start)?.content == "完成课程")
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(1)))
        #expect(store.status(on: start) == .complete)
    }

    @Test func oldBuildStoppedTodayRecoversFromFrozenTaskWithoutGuessingOlderDays() {
        var data = WorkspaceData(); data.currentDay = start
        data.tasks = [LearningTask(title: "Old finished", unit: .count, target: 3, goalTarget: 5,
                                   createdAt: start, completed: 5, learningState: .finished, stateChangedAt: start)]
        let repository = LifecycleHistoryRepository(); repository.workspace = data
        let store = store(repository)
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
        #expect(store.status(on: start) == .excellent)
        store.advanceDay(to: day(1))
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
        #expect(store.learningRecord(on: day(1)).tasks.isEmpty)
    }

    @Test func widgetCalendarKeepsRetiredDayWithoutShowingOrRepeatingArchivedTask() {
        let store = store(); let id = add(to: store, goal: true)
        store.setProgress(id, value: 5)
        #expect(store.saveNote(for: id, content: "Private note", on: start, now: start))
        #expect(store.stopLearning(id, as: .finished, now: start))
        store.deleteTask(id)
        var snapshot = WidgetWorkspace.displaySnapshot(store.data)
        #expect(snapshot.tasks.isEmpty)
        #expect(snapshot.status(on: start) == .excellent)
        #expect(snapshot.dayRecords?.count == 1)
        #expect(snapshot.taskNotes == nil)
        #expect(snapshot.taskLifecycleRecords == nil)
        snapshot.advanceDay(to: day(2), recordDetails: false)
        #expect(snapshot.history[WorkspaceData.dayKey(start)] == .excellent)
        #expect(snapshot.status(on: day(1)) == .neutral)
        #expect(snapshot.status(on: day(2)) == .neutral)
        #expect(snapshot.tasks.isEmpty)
    }

    @Test func failedStopRollsBackRetainedRowsAndDoesNotPublish() {
        let repository = LifecycleHistoryRepository(), publisher = LifecycleHistoryPublisher()
        let store = store(repository, publisher: publisher); let id = add(to: store)
        store.setProgress(id, value: 3)
        let original = store.data, count = publisher.snapshots.count
        repository.fails = true
        #expect(!store.stopLearning(id, as: .finished, now: start))
        #expect(store.data == original)
        #expect(repository.workspace == original)
        #expect(publisher.snapshots.count == count)
        #expect(store.todayTasks(on: start).map(\.id) == [id])
    }

    @Test func oldBuildOmittedSettledRowIsRecoveredOnlyFromMatchingFrozenData() {
        var data = WorkspaceData(); data.currentDay = day(2)
        let task = LearningTask(title: "Finished yesterday", unit: .count, target: 3, goalTarget: 5,
                                createdAt: start, completed: 5, learningState: .finished, stateChangedAt: start)
        data.tasks = [task]
        data.taskLifecycleRecords = [TaskLifecycleRecord(task: task, action: .finished, date: start)]
        data.dayRecords = [WorkspaceData.dayKey(start): DayLearningRecord(date: start, tasks: [], onLeave: false, skipFreshQuota: false)]
        data.history[WorkspaceData.dayKey(start)] = .neutral
        let repository = LifecycleHistoryRepository(); repository.workspace = data
        let store = store(repository, now: day(2))
        #expect(store.learningRecord(on: start).tasks[0].completed == 5)
        #expect(store.status(on: start) == .excellent)
        #expect(repository.workspace == store.data)
        let original = store.data
        #expect(self.store(repository, now: day(2)).data == original)
        repository.workspace = data
        repository.fails = true
        let failed = self.store(repository, now: day(2))
        #expect(failed.data == data)
        #expect(failed.errorMessage != nil)
        #expect(repository.workspace == data)
        data.tasks[0].completed = 6
        let repaired = data.restoreStoppedLearningHistory()
        #expect(!repaired)
        #expect(data.dayRecords?[WorkspaceData.dayKey(start)]?.tasks.isEmpty == true)
    }
}
