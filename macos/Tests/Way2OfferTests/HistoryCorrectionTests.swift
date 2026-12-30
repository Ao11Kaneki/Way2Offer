import Foundation
import Testing
@testable import Way2Offer

@MainActor
private final class HistoryPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}
private final class HistoryRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}

@MainActor
struct HistoryCorrectionTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 10))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }
    private func store(_ repository: HistoryRepository = HistoryRepository(), publisher: HistoryPublisher = HistoryPublisher()) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/history-test-unused.json"), preferences: nil, now: start,
                   repository: repository, widgetPublisher: publisher)
    }
    private func add(to store: QuotaStore) -> UUID {
        var draft = TaskDraft(); draft.title = "Java"; draft.goalAmount = "5"
        store.addTask(draft, now: start)
        return store.tasks[0].id
    }

    @Test func yesterdayCorrectionPreservesTodayProgressAndPublishesOnce() {
        let repository = HistoryRepository(), publisher = HistoryPublisher()
        let store = store(repository, publisher: publisher); let id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 1)
        #expect(store.tasks[0].carryOver == 3)
        let count = publisher.snapshots.count
        #expect(store.supplementProgress(on: start, amounts: [id: 5], now: day(1)))
        #expect(store.status(on: start) == .excellent)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].completed == 1)
        #expect(store.tasks[0].totalTarget == 3)
        #expect(publisher.snapshots.count == count + 1)
        #expect(repository.workspace == store.data)
        #expect(store.supplementProgress(on: start, amounts: [id: 0], now: day(1)))
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.tasks[0].completed == 1)
        #expect(store.status(on: start) == .missed)
    }

    @Test func optionBackfillUsesHistoricalChoicesAndRecalculatesTheTask() throws {
        let repository = HistoryRepository()
        let store = store(repository)
        var draft = TaskDraft()
        draft.title = "Study"
        let read = TaskOption(title: "Read")
        let practice = TaskOption(title: "Practice")
        draft.optionsEnabled = true
        draft.options = [read, practice]
        store.addTask(draft, now: start)
        let id = try #require(store.tasks.first?.id)
        store.setProgress(id, value: 1, optionID: read.id)
        store.advanceDay(to: day(1))

        var edit = TaskDraft(task: store.tasks[0])
        edit.options = [TaskOption(id: read.id, title: "Renamed"), TaskOption(title: "New")]
        #expect(store.updateTask(id, draft: edit, now: day(1)))
        store.setProgress(id, value: 1, optionID: read.id)
        #expect(store.tasks[0].carryOver == 2)

        let original = store.data
        #expect(!store.supplementProgress(on: start, amounts: [id: 1],
                                          optionAmounts: [id: [read.id: 1, practice.id: 1]], now: day(1)))
        #expect(!store.supplementProgress(on: start, amounts: [id: 1],
                                          optionAmounts: [id: [edit.options[1].id: 1]], now: day(1)))
        #expect(store.data == original)

        let breakdown = [TaskOptionProgress(id: read.id, title: read.title, completed: 1),
                         TaskOptionProgress(id: practice.id, title: practice.title, completed: 2)]
        let correct = { store.supplementProgress(on: start, amounts: [id: 3],
                                                 optionAmounts: [id: [read.id: 1, practice.id: 2]],
                                                 notes: [id: "Reviewed"], now: day(1)) }
        repository.fails = true
        #expect(!correct())
        #expect(store.data == original)
        repository.fails = false
        #expect(correct())
        let row = try #require(store.learningRecord(on: start).tasks.first)
        #expect(row.completed == 3)
        #expect(row.optionProgress == breakdown)
        #expect(store.note(for: id, on: start)?.content == "Reviewed")
        #expect(store.status(on: start) == .complete)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].completed(for: read.id) == 1)
        #expect(store.tasks[0].selectedOption?.id == read.id)
        #expect(store.accumulatedWork(for: id).optionTotals.contains { $0.title == practice.title && $0.total == 2 })
        let decoded = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        #expect(decoded.learningRecord(on: start).tasks.first == row)
    }

    @Test func legacyOptionBackfillPreservesUnassignedWorkAndRecordedNames() throws {
        let read = TaskOption(title: "Renamed")
        let practice = TaskOption(title: "Practice")
        let task = LearningTask(title: "Study", unit: .count, target: 3, createdAt: start,
                                completed: 1, options: [read, practice], optionCompleted: [read.id: 1])
        var workspace = WorkspaceData()
        workspace.currentDay = day(1)
        workspace.tasks = [task]
        #expect(workspace.learningRecord(on: start).tasks.first?.optionProgress == nil)

        var legacyRow = DayTaskRecord(task: task)
        legacyRow.options = nil
        legacyRow.completed = 4
        legacyRow.optionProgress = [TaskOptionProgress(id: read.id, title: "Original", completed: 1)]
        workspace.dayRecords = [WorkspaceData.dayKey(start): DayLearningRecord(
            date: start, tasks: [legacyRow], onLeave: false, skipFreshQuota: false)]
        let repository = HistoryRepository()
        repository.workspace = workspace
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-legacy-options.json"),
                               preferences: nil, now: day(1), repository: repository)
        #expect(store.data.backfillOptions(for: legacyRow).map(\.title) == ["Original", "Practice"])
        #expect(store.supplementProgress(on: start, amounts: [task.id: 6],
                                         optionAmounts: [task.id: [read.id: 1, practice.id: 2]], now: day(1)))
        let row = try #require(store.learningRecord(on: start).tasks.first)
        #expect(row.completed == 6)
        #expect(row.optionProgress?.map(\.title) == ["Original", "Practice"])
        #expect(row.optionProgress?.map(\.completed) == [1, 2])
        #expect(store.supplementProgress(on: start, amounts: [task.id: 0],
                                         optionAmounts: [task.id: [:]], now: day(1)))
        let cleared = try #require(store.learningRecord(on: start).tasks.first)
        #expect(cleared.completed == 0)
        #expect(cleared.optionProgress == nil)
        #expect(store.data.backfillOptions(for: cleared).map(\.title) == ["Original", "Practice"])
    }

    @Test func arbitraryPastCorrectionReplaysDebtAndDependentDayColours() {
        let store = store(); let id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 3)
        store.advanceDay(to: day(2)); store.setProgress(id, value: 2)
        store.advanceDay(to: day(3)); store.setProgress(id, value: 1)
        #expect(store.tasks[0].carryOver == 4)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(3)))
        #expect(store.learningRecord(on: day(1)).tasks[0].carryOver == 0)
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.learningRecord(on: day(2)).tasks[0].carryOver == 0)
        #expect(store.tasks[0].carryOver == 1)
        #expect(store.tasks[0].completed == 1)
        #expect(store.data.currentDay == day(3))
    }

    @Test func correctingPrepaidWorkReplaysCreditAndCarryThroughFollowingDays() {
        let store = store(); let id = add(to: store)
        store.setProgress(id, value: 6)
        #expect(store.advanceToNextDay(id, amount: 2, now: start))
        store.advanceDay(to: day(1))
        store.advanceDay(to: day(2))
        store.advanceDay(to: day(3))
        #expect(store.learningRecord(on: start).tasks[0].advanceSent == 2)
        #expect(store.learningRecord(on: day(1)).tasks[0].advanceReceived == 2)
        #expect(store.learningRecord(on: day(2)).tasks[0].carryOver == 1)
        #expect(store.tasks[0].carryOver == 4)

        #expect(store.supplementProgress(on: start, amounts: [id: 4], now: day(3)))
        #expect(store.learningRecord(on: start).tasks[0].advanceSent == 1)
        #expect(store.learningRecord(on: day(1)).tasks[0].advanceReceived == 1)
        #expect(store.learningRecord(on: day(1)).tasks[0].totalTarget == 2)
        #expect(store.learningRecord(on: day(2)).tasks[0].carryOver == 2)
        #expect(store.tasks[0].carryOver == 5)
    }

    @Test func pastSnapshotKeepsOldQuotaAfterEditingOrDeletingTask() {
        let store = store(); let id = add(to: store)
        store.advanceDay(to: day(1))
        var edit = TaskDraft(task: store.tasks[0]); edit.amount = "8"; edit.goalAmount = "10"; edit.title = "Renamed"
        #expect(store.updateTask(id, draft: edit, now: day(1)))
        #expect(store.learningRecord(on: start).tasks[0].baseline == 3)
        #expect(store.supplementProgress(on: start, amounts: [id: 5], now: day(1)))
        #expect(store.tasks[0].target == 8)
        #expect(store.tasks[0].carryOver == 0)
        store.deleteTask(id)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(1)))
        #expect(store.learningRecord(on: start).tasks[0].title == "Java")
        #expect(store.status(on: start) == .complete)
    }

    @Test func skippedLeavePreservesLeaveStatusAndDoesNotBillFreshQuota() {
        let store = store(); let id = add(to: store)
        #expect(store.addLeave(start: start, days: 1, reason: "Rest", carryForward: false))
        store.advanceDay(to: day(1))
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(1)))
        #expect(store.status(on: start) == .leave)
        #expect(store.tasks[0].carryOver == 0)
    }

    @Test func invalidInputsAndSaveFailureNeverChangeHistoryOrPublish() {
        let repository = HistoryRepository(), publisher = HistoryPublisher()
        let store = store(repository, publisher: publisher); let id = add(to: store)
        store.advanceDay(to: day(1))
        let original = store.data, count = publisher.snapshots.count
        #expect(!store.supplementProgress(on: day(1), amounts: [id: 3], now: day(1)))
        #expect(!store.supplementProgress(on: day(2), amounts: [id: 3], now: day(1)))
        #expect(!store.supplementProgress(on: start, amounts: [id: -1], now: day(1)))
        #expect(!store.supplementProgress(on: start, amounts: [UUID(): 3], now: day(1)))
        repository.fails = true
        #expect(!store.supplementProgress(on: start, amounts: [id: 3], now: day(1)))
        #expect(store.data == original)
        #expect(publisher.snapshots.count == count)
        #expect(repository.workspace == original)
    }

    @Test func legacyBackfillIsExplicitAndCannotOffsetSameQuotaTwice() throws {
        var workspace = WorkspaceData(); workspace.currentDay = day(1)
        workspace.tasks = [LearningTask(title: "Old", unit: .count, target: 3, createdAt: start,
                                        completed: 1, carryOver: 3)]
        let id = workspace.tasks[0].id
        let repository = HistoryRepository(); repository.workspace = workspace
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-legacy.json"), preferences: nil,
                               now: day(1), repository: repository)
        #expect(store.learningRecord(on: start).inferred)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(1)))
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], creditLegacyCarry: true, now: day(1)))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].completed == 1)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], creditLegacyCarry: true, now: day(1)))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.learningRecord(on: start).legacyCredit?[id] == 3)
        let decoded = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        #expect(decoded == store.data)
        #expect(QuotaStore.yesterday(relativeTo: day(1)) == start)
        #expect(store.learningRecord(on: day(-1)).tasks.isEmpty)
    }

    @Test func settlementGapDoesNotGuessCarryAfterPauseOrUnitChange() {
        let store = store(); let id = add(to: store)
        store.advanceDay(to: day(1))
        #expect(store.stopLearning(id, as: .paused, now: day(1)))
        store.advanceDay(to: day(3))
        #expect(store.resumeLearning(id, now: day(3)))
        let carry = store.tasks[0].carryOver
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(3)))
        #expect(store.tasks[0].carryOver == carry)
    }

    @Test func correctingOneTimeTaskClearsLaterDebtOnlyDays() {
        let store = store()
        var draft = TaskDraft(); draft.title = "Once"; draft.daily = false; draft.date = start
        store.addTask(draft, now: start)
        let id = store.tasks[0].id
        store.advanceDay(to: day(3))
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(3)))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.status(on: day(1)) == .neutral)
        #expect(store.status(on: day(2)) == .neutral)
    }

    @Test func laterCompletionAbsorbsCorrectionWithoutCreatingNegativeDebt() {
        let store = store(); let id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 6)
        store.advanceDay(to: day(2)); store.setProgress(id, value: 2)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(2)))
        #expect(store.status(on: day(1)) == .excellent)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].completed == 2)
    }

    @Test func inlineBackfillDraftStepTaskSupportsDecrementAndOptionFallback() {
        let opt1 = TaskOption(title: "复习")
        let opt2 = TaskOption(title: "做题")
        var task = LearningTask(
            title: "CodeTop",
            unit: .count,
            target: 6,
            daily: true,
            scheduledDate: start,
            createdAt: start,
            activeTarget: 6,
            options: [opt1, opt2],
            selectedOptionID: opt2.id
        )
        task.completed = 3
        task.optionCompleted = [opt1.id: 2]
        let row = DayTaskRecord(task: task)
        let record = DayLearningRecord(date: start, tasks: [row], onLeave: false, skipFreshQuota: false)
        var draft = InlineBackfillDraft(
            date: start,
            record: record,
            optionInputs: [
                row.id: InlineBackfillDraft.OptionInputs(
                    options: [opt1, opt2],
                    amounts: [opt1.id: "2", opt2.id: "0"],
                    unassigned: "1"
                )
            ],
            selectedOptions: [row.id: opt2.id]
        )

        // Active option opt2 is 0; decrementing falls back to unassigned first, then non-zero opt1.
        draft.stepTask(row, delta: -1)
        #expect(draft.currentCompleted(for: row) == 2)
        #expect(draft.optionInputs[row.id]?.unassigned == "0")

        draft.stepTask(row, delta: -1)
        #expect(draft.currentCompleted(for: row) == 1)
        #expect(draft.optionInputs[row.id]?.amounts[opt1.id] == "1")

        // Incrementing adds to the selected active option opt2.
        draft.stepTask(row, delta: 1)
        #expect(draft.currentCompleted(for: row) == 2)
        #expect(draft.optionInputs[row.id]?.amounts[opt2.id] == "1")

        // Decrementing now targets active non-zero opt2 first.
        draft.stepTask(row, delta: -1)
        #expect(draft.currentCompleted(for: row) == 1)
        #expect(draft.optionInputs[row.id]?.amounts[opt2.id] == "0")
    }
}
