import Foundation
import Testing
@testable import Way2Offer

private final class AdvanceRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}
@MainActor
private final class AdvancePublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}
@MainActor
struct AdvanceLearningTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 10))! }
    private func day(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: start)! }
    private func store(_ repository: AdvanceRepository = AdvanceRepository(), publisher: AdvancePublisher = AdvancePublisher()) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/advance-tests-unused"), preferences: nil,
                   now: start, repository: repository, widgetPublisher: publisher)
    }
    private func add(to store: QuotaStore, minutes: Bool = false) -> UUID {
        var draft = TaskDraft(); draft.title = "Study"
        if minutes { draft.selectUnit(.minutes) }
        store.addTask(draft, now: start)
        return store.tasks[0].id
    }
    @Test func repeatedTransfersCannotSpendTheSameSurplusTwice() {
        let store = store(), id = add(to: store)
        store.setProgress(id, value: 4)
        #expect(store.advanceToNextDay(id, amount: 1, now: start))
        #expect(store.advanceLimit(for: store.tasks[0], on: start) == 0)
        #expect(!store.advanceToNextDay(id, amount: 1, now: start))
        store.setProgress(id, value: 5)
        #expect(store.advanceLimit(for: store.tasks[0], on: start) == 1)
        #expect(store.advanceToNextDay(id, amount: 1, now: start))
        #expect(store.tasks[0].advanceSent == 2)
        store.setProgress(id, value: 4)
        #expect(store.tasks[0].advanceCredit == 1)
        store.setProgress(id, value: 8)
        #expect(store.tasks[0].advanceCredit == 1)
        #expect(store.advanceLimit(for: store.tasks[0], on: start) == 2)
    }
    @Test func incomingAndOutgoingStaySeparateAndWidgetProjectionAgrees() throws {
        let store = store(), id = add(to: store)
        store.setProgress(id, value: 5)
        #expect(store.advanceToNextDay(id, amount: 2, now: start))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try WidgetGoalCatalog(workspace: store.data, now: start).write(to: folder)
        let goalSnapshot = try #require(WidgetGoalCatalog.load(from: folder).goal(id: store.activeGoal?.id))
        let projected = goalSnapshot.projected(at: day(1))
        store.advanceDay(to: day(1))
        #expect(projected.tasks == store.tasks)
        #expect(projected.status(on: day(1)) == store.status(on: day(1)))
        store.setProgress(id, value: 3)
        #expect(store.advanceToNextDay(id, amount: 2, now: day(1)))
        let row = store.data.currentLearningRecord().tasks[0]
        #expect(row.advanceReceived == 2)
        #expect(row.advanceSent == 2)
        #expect(row.completed == 3)
        store.advanceDay(to: day(2))
        #expect(store.tasks[0].totalTarget == 1)
        #expect(store.tasks[0].completed == 0)
    }
    @Test func backfillNeverCreatesOrIncreasesManualTransfers() {
        let store = store(), id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 8)
        #expect(store.advanceToNextDay(id, amount: 1, now: day(1)))
        store.advanceDay(to: day(2)); store.setProgress(id, value: 8)
        store.advanceDay(to: day(3)); store.setProgress(id, value: 10)
        #expect(store.supplementProgress(on: start, amounts: [id: 5], now: day(3)))
        #expect(store.learningRecord(on: start).tasks[0].advanceSent == nil)
        #expect(store.learningRecord(on: day(1)).tasks[0].advanceSent == 1)
        #expect(store.learningRecord(on: day(2)).tasks[0].advanceSent == nil)
        #expect(store.tasks[0].advanceCredit == nil)
        #expect(store.tasks[0].advanceSent == nil)
        #expect(store.supplementProgress(on: day(1), amounts: [id: 20], now: day(3)))
        #expect(store.learningRecord(on: day(1)).tasks[0].advanceSent == 1)
    }
    @Test func liveBackfillClampsButDoesNotInventTransfer() {
        let store = store(), id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 8)
        #expect(store.supplementProgress(on: start, amounts: [id: 3], now: day(1)))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].advanceSent == nil)
        #expect(store.advanceToNextDay(id, amount: 2, now: day(1)))
        #expect(store.supplementProgress(on: start, amounts: [id: 0], now: day(1)))
        #expect(store.tasks[0].advanceCredit == 2)
        store.setProgress(id, value: 7)
        #expect(store.tasks[0].advanceCredit == 1)
    }
    @Test func editingQuotaClampsPendingTransferAndProtectsReceivedUnits() {
        let store = store(), id = add(to: store)
        store.setProgress(id, value: 5)
        #expect(store.advanceToNextDay(id, amount: 2, now: start))
        var edit = TaskDraft(task: store.tasks[0]); edit.amount = "4"
        #expect(store.updateTask(id, draft: edit, now: start))
        #expect(store.tasks[0].advanceCredit == 1)
        store.advanceDay(to: day(1))
        edit = TaskDraft(task: store.tasks[0]); edit.selectUnit(.minutes)
        #expect(!store.updateTask(id, draft: edit, now: day(1)))
        edit = TaskDraft(task: store.tasks[0]); edit.countUnit = "pages"
        #expect(!store.updateTask(id, draft: edit, now: day(1)))
        #expect(store.tasks[0].activeAdvance == 1)
    }
    @Test func reschedulingCancelsPendingAdvance() {
        let store = store(), id = add(to: store)
        store.setProgress(id, value: 5)
        #expect(store.advanceToNextDay(id, amount: 2, now: start))
        var edit = TaskDraft(task: store.tasks[0]); edit.daily = false; edit.date = day(2)
        #expect(store.updateTask(id, draft: edit, now: start))
        #expect(store.tasks[0].advanceCredit == nil)
        #expect(store.tasks[0].advanceSent == nil)
        #expect(store.tasks[0].completed == 5)
        #expect(!store.advanceToNextDay(id, amount: 1, now: start))
    }
    @Test func pauseFreezesReceivedQuotaAndLaterResumeDoesNotReuseIt() {
        let store = store(), id = add(to: store)
        store.setProgress(id, value: 5)
        #expect(store.advanceToNextDay(id, amount: 2, now: start))
        store.advanceDay(to: day(1))
        #expect(store.stopLearning(id, as: .paused, now: day(1)))
        store.advanceDay(to: day(3))
        #expect(store.tasks[0].activeAdvance == 2)
        #expect(store.tasks[0].totalTarget == 1)
        #expect(store.resumeLearning(id, now: day(3)))
        #expect(store.tasks[0].carryOver == 1)
        #expect(store.tasks[0].activeAdvance == nil)
        #expect(store.tasks[0].totalTarget == 4)
    }
    @Test func fullyPrepaidDayRemainsInHistoryAfterArchivingAndDeleting() {
        let store = store(), id = add(to: store)
        store.setProgress(id, value: 6)
        #expect(store.advanceToNextDay(id, amount: 3, now: start))
        store.advanceDay(to: day(1))
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.stopLearning(id, as: .finished, now: day(1)))
        store.deleteTask(id)
        #expect(store.learningRecord(on: day(1)).tasks[0].advanceReceived == 3)
        store.advanceDay(to: day(2))
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.learningRecord(on: day(1)).tasks[0].completed == 0)
    }
    @Test func leaveKeepsItsStatusAndCreditsDoNotBecomeOlderDebt() {
        for carryForward in [true, false] {
            let store = store(), id = add(to: store)
            store.setProgress(id, value: 5)
            #expect(store.advanceToNextDay(id, amount: 2, now: start))
            #expect(store.addLeave(start: day(1), days: 1, reason: "Busy", carryForward: carryForward))
            store.advanceDay(to: day(1))
            #expect(store.status(on: day(1)) == .leave)
            #expect(store.tasks[0].activeAdvance == 2)
            store.setProgress(id, value: 1); store.advanceDay(to: day(2))
            #expect(store.tasks[0].carryOver == 0)
            #expect(store.tasks[0].activeAdvance == nil)
            #expect(store.tasks[0].totalTarget == 3)
        }
    }
    @Test func legacyInferenceDoesNotCopyTodaysTransferAndZeroQuotaIsNotDone() {
        var workspace = WorkspaceData(); workspace.currentDay = day(1)
        workspace.tasks = [LearningTask(title: "Old", unit: .count, target: 3, createdAt: start,
                                        activeAdvance: 2, advanceSent: 1)]
        let row = workspace.learningRecord(on: start).tasks[0]
        #expect(row.advanceReceived == nil)
        #expect(row.advanceSent == nil)
        var task = workspace.tasks[0]; task.activeTarget = 0; task.activeAdvance = nil
        #expect(!task.isDone)
    }
    @Test func failedSavesRollbackAdvanceProgressAndEditingWithoutPublishing() {
        let repository = AdvanceRepository(), publisher = AdvancePublisher()
        let store = store(repository, publisher: publisher), id = add(to: store)
        store.setProgress(id, value: 5)
        let before = store.data, count = publisher.snapshots.count
        repository.fails = true
        #expect(!store.advanceToNextDay(id, amount: 2, now: start))
        #expect(store.data == before)
        store.setProgress(id, value: 4)
        #expect(store.data == before)
        var edit = TaskDraft(task: store.tasks[0]); edit.amount = "4"
        #expect(!store.updateTask(id, draft: edit, now: start))
        #expect(store.data == before)
        #expect(repository.workspace == before)
        #expect(publisher.snapshots.count == count)
    }
    @Test func minuteTaskAdvancesOnlyActualSurplusAndOnlyOnce() {
        let store = store(), id = add(to: store, minutes: true)
        store.setProgress(id, value: 50)
        #expect(store.advanceLimit(for: store.tasks[0], on: start) == 20)
        #expect(!store.advanceToNextDay(id, amount: 21, now: start))
        #expect(store.advanceToNextDay(id, amount: 20, now: start))
        store.advanceDay(to: day(1))
        #expect(store.tasks[0].totalTarget == 10)
        #expect(store.tasks[0].unit == .minutes)
        store.advanceDay(to: day(2))
        #expect(store.tasks[0].activeAdvance == nil)
        #expect(store.tasks[0].carryOver == 10)
        #expect(store.tasks[0].totalTarget == 40)
    }
}
