import Foundation
import Testing
@testable import Way2Offer

private final class RecordDeletionRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}

@MainActor
private final class RecordDeletionPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

@MainActor
struct LearningRecordDeletionTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 1))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }
    private func store(_ repository: RecordDeletionRepository = RecordDeletionRepository(),
                       publisher: RecordDeletionPublisher = RecordDeletionPublisher(), now: Date? = nil) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/record-deletion-unused"), preferences: nil,
                   now: now ?? start, repository: repository, widgetPublisher: publisher)
    }
    private func add(_ title: String = "Java", to store: QuotaStore) -> UUID {
        var draft = TaskDraft(); draft.title = title; draft.goalAmount = "5"
        store.addTask(draft, now: start)
        return store.tasks.last!.id
    }

    @Test func removesOnlySelectedDayAndTaskIncludingNotesAndUpdatesTotals() throws {
        let repository = RecordDeletionRepository(), publisher = RecordDeletionPublisher()
        let store = store(repository, publisher: publisher)
        let first = add(to: store), second = add("Algorithms", to: store)
        store.setProgress(first, value: 5); store.setProgress(second, value: 3)
        #expect(store.saveNote(for: first, content: "Remove", on: start, now: start))
        #expect(store.saveNote(for: second, content: "Keep task", on: start, now: start))
        store.advanceDay(to: day(1))
        store.setProgress(first, value: 3)
        #expect(store.saveNote(for: first, content: "Keep date", on: day(1), now: day(1)))
        store.advanceDay(to: day(2))
        store.setProgress(first, value: 2)
        let later = store.learningRecord(on: day(1)), tasks = store.tasks
        let count = publisher.snapshots.count

        #expect(store.deleteLearningRecord(for: first, on: start, now: day(2)))
        #expect(store.learningRecord(on: start).tasks.map(\.id) == [second])
        #expect(store.note(for: first, on: start) == nil)
        #expect(store.note(for: second, on: start)?.content == "Keep task")
        #expect(store.note(for: first, on: day(1))?.content == "Keep date")
        #expect(store.learningRecord(on: day(1)) == later)
        #expect(store.tasks == tasks)
        #expect(store.status(on: start) == .complete)
        #expect(store.data.accumulatedWork(for: first).totalsByUnit.first?.total == 5)
        #expect(store.data.learningSummary(period: .month, containing: start).learningAmounts
            .first { $0.id.taskID == first }?.completed == 5)
        #expect(repository.workspace == store.data)
        #expect(publisher.snapshots.count == count + 1)
        #expect(publisher.snapshots.last?.status(on: start) == .complete)
        let decoded = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        #expect(decoded == store.data)
    }

    @Test func removingUnfinishedQuotaReplaysCarryAndKeepsTodaysProgress() {
        let store = store(), id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 3)
        store.advanceDay(to: day(2)); store.setProgress(id, value: 1)
        store.advanceDay(to: day(3)); store.setProgress(id, value: 2)
        #expect(store.tasks[0].carryOver == 5)

        #expect(store.deleteLearningRecord(for: id, on: start, now: day(3)))
        #expect(store.learningRecord(on: start).tasks.isEmpty)
        #expect(store.status(on: start) == .neutral)
        #expect(store.learningRecord(on: day(1)).tasks[0].carryOver == 0)
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.learningRecord(on: day(2)).tasks[0].carryOver == 0)
        #expect(store.tasks[0].carryOver == 2)
        #expect(store.tasks[0].completed == 2)
    }

    @Test func removingCompletionPreservesEarlierDebtAndCancelsOutgoingPrepay() {
        let store = store(), id = add(to: store)
        store.advanceDay(to: day(1))
        store.setProgress(id, value: 8)
        #expect(store.advanceToNextDay(id, amount: 2, now: day(1)))
        store.advanceDay(to: day(2)); store.setProgress(id, value: 1)
        #expect(store.tasks[0].activeAdvance == 2)

        #expect(store.deleteLearningRecord(for: id, on: day(1), now: day(2)))
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.tasks[0].activeAdvance == nil)
        #expect(store.tasks[0].completed == 1)
        #expect(store.learningRecord(on: start).tasks[0].completed == 0)
    }

    @Test func archivedRemovalSurvivesRestartGoalSwitchAndBackfillWithoutResurrection() throws {
        let repository = RecordDeletionRepository()
        let store = store(repository), id = add(to: store)
        let goalID = store.activeGoal!.id
        store.setProgress(id, value: 5)
        #expect(store.stopLearning(id, as: .finished, now: start))
        store.advanceDay(to: day(1))
        #expect(store.deleteLearningRecord(for: id, on: start, now: day(1)))
        #expect(store.tasks[0].completed == 5)
        #expect(store.taskLifecycleRecords.count == 1)
        #expect(store.data.studiedDayCount == 0)
        #expect(!store.supplementProgress(on: start, amounts: [id: 5], now: day(1)))

        // Persist the optional deletion marker and exercise the old-data repair.
        repository.workspace = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        let reopened = self.store(repository, now: day(1))
        #expect(reopened.learningRecord(on: start).tasks.isEmpty)
        #expect(reopened.status(on: start) == .neutral)
        #expect(reopened.addGoal(title: "Other", now: day(1)) != nil)
        #expect(reopened.selectGoal(goalID, now: day(1)))
        #expect(reopened.learningRecord(on: start).tasks.isEmpty)
    }

    @Test func lastRowRemovalClearsStudyDayCountButKeepsLeave() {
        let publisher = RecordDeletionPublisher()
        let store = store(publisher: publisher), id = add(to: store)
        #expect(store.addLeave(start: start, days: 1, reason: "Rest", carryForward: false))
        store.setProgress(id, value: 2)
        store.advanceDay(to: day(1))
        #expect(store.data.studiedDayCount == 1)

        #expect(store.deleteLearningRecord(for: id, on: start, now: day(1)))
        #expect(store.data.studiedDayCount == 0)
        #expect(store.status(on: start) == .leave)
        #expect(store.leave(on: start)?.reason == "Rest")
        #expect(store.learningRecord(on: start).tasks.isEmpty)
        #expect(WidgetWorkspace.displaySnapshot(publisher.snapshots.last!).studiedDayCount == 0)
    }

    @Test func noteWithoutSnapshotCanBeDeletedWithoutInventingLegacyRows() {
        let repository = RecordDeletionRepository()
        var data = WorkspaceData(); data.currentDay = day(1)
        let task = LearningTask(title: "Legacy", unit: .count, target: 3, createdAt: start)
        data.tasks = [task]
        data.history[WorkspaceData.dayKey(start)] = .excellent
        data.setNote(taskID: task.id, title: task.title, content: "Only note", on: start, now: start)
        repository.workspace = data
        let store = store(repository, now: day(1))

        #expect(store.deleteLearningRecord(for: task.id, on: start, now: day(1)))
        #expect(store.note(for: task.id, on: start) == nil)
        #expect(store.data.dayRecords == nil)
        #expect(store.status(on: start) == .excellent)
        #expect(store.data.recordedLearningDay(on: start).record == nil)
    }

    @Test func legacyDeletionDoesNotGuessCarryAndMissingFieldsRemainCompatible() throws {
        let repository = RecordDeletionRepository()
        var data = WorkspaceData(); data.currentDay = day(1)
        let task = LearningTask(title: "Legacy", unit: .count, target: 3, createdAt: start, carryOver: 8)
        data.tasks = [task]
        repository.workspace = data
        let store = store(repository, now: day(1))
        #expect(store.supplementProgress(on: start, amounts: [task.id: 2], now: day(1)))
        let encoded = try JSONEncoder().encode(store.data)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("deletedTaskIDs"))
        #expect(try JSONDecoder().decode(WorkspaceData.self, from: encoded) == store.data)

        #expect(store.deleteLearningRecord(for: task.id, on: start, now: day(1)))
        #expect(store.tasks[0].carryOver == 8)
        #expect(store.learningRecord(on: start).tasks.isEmpty)
    }

    @Test func invalidOrRepeatedDeletionDoesNotSaveOrPublish() {
        let repository = RecordDeletionRepository(), publisher = RecordDeletionPublisher()
        let store = store(repository, publisher: publisher), id = add(to: store)
        store.advanceDay(to: day(1))
        let original = store.data, count = publisher.snapshots.count
        #expect(!store.deleteLearningRecord(for: id, on: day(1), now: day(1)))
        #expect(!store.deleteLearningRecord(for: id, on: day(2), now: day(1)))
        #expect(!store.deleteLearningRecord(for: UUID(), on: start, now: day(2)))
        #expect(store.data == original)
        #expect(repository.workspace == original)
        #expect(publisher.snapshots.count == count)
        #expect(store.deleteLearningRecord(for: id, on: start, now: day(1)))
        let deleted = store.data, published = publisher.snapshots.count
        #expect(!store.deleteLearningRecord(for: id, on: start, now: day(1)))
        #expect(store.data == deleted)
        #expect(publisher.snapshots.count == published)
    }

    @Test func saveFailureRollsBackDeletionNotesAndPendingRolloverWithoutPublishing() {
        let repository = RecordDeletionRepository(), publisher = RecordDeletionPublisher()
        let store = store(repository, publisher: publisher), id = add(to: store)
        store.setProgress(id, value: 3)
        #expect(store.saveNote(for: id, content: "Keep on failure", on: start, now: start))
        store.advanceDay(to: day(1)); store.setProgress(id, value: 1)
        let original = store.data, count = publisher.snapshots.count
        repository.fails = true

        #expect(!store.deleteLearningRecord(for: id, on: start, now: day(2)))
        #expect(store.data == original)
        #expect(repository.workspace == original)
        #expect(publisher.snapshots.count == count)
        #expect(store.errorMessage != nil)
        repository.fails = false
        #expect(store.deleteLearningRecord(for: id, on: start, now: day(2)))
        #expect(store.data.currentDay == day(2))
        #expect(publisher.snapshots.count == count + 1)
    }

    @Test func completedGoalsStayReadOnlyAndOtherGoalsRemainUntouched() {
        let repository = RecordDeletionRepository()
        let store = store(repository), id = add(to: store)
        let goalID = store.activeGoal!.id
        store.setProgress(id, value: 3)
        store.advanceDay(to: day(1))
        #expect(store.completeGoal(goalID, now: day(1)))
        let completed = store.data.workspace(for: goalID)
        #expect(!store.deleteLearningRecord(for: id, on: start, now: day(1)))
        #expect(store.addGoal(title: "Other", now: day(1)) != nil)
        #expect(!store.deleteLearningRecord(for: id, on: start, now: day(1)))
        #expect(store.data.workspace(for: goalID) == completed)
    }
}
