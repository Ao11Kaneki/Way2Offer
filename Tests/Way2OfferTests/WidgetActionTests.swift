import Foundation
import Testing
@testable import Way2Offer

@MainActor
private final class ActionWidgetPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

private final class ActionRepository: WorkspaceRepository {
    var value: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { value }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        value = data
    }
}

@MainActor
struct WidgetActionTests {
    private func store(repository: ActionRepository = ActionRepository(), publisher: ActionWidgetPublisher = ActionWidgetPublisher()) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-widget-action"), preferences: nil,
                   repository: repository, widgetPublisher: publisher)
    }
    private func addTask(_ store: QuotaStore, now: Date = Date()) -> UUID {
        var draft = TaskDraft(); draft.title = "Study"; draft.goalAmount = "5"
        store.addTask(draft, now: now)
        return store.tasks.last!.id
    }

    @Test func completionPreservesNotesExcessAndAdvanceAndPublishesBothWidgets() throws {
        let publisher = ActionWidgetPublisher()
        let store = store(publisher: publisher)
        let now = Date(), id = addTask(store)
        let goal = try #require(store.activeGoal?.id)
        store.setProgress(id, value: 1)
        #expect(store.saveNote(for: id, content: "Chapter 2"))
        #expect(store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now), now: now))
        #expect(store.tasks[0].completed == 3)
        #expect(store.note(for: id)?.content == "Chapter 2")
        #expect(publisher.snapshots.last?.status(on: now) == .complete)
        let count = publisher.snapshots.count
        #expect(store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now), now: now))
        #expect(publisher.snapshots.count == count)
        store.setProgress(id, value: 6)
        #expect(store.advanceToNextDay(id, amount: 2, now: now))
        let original = store.data
        #expect(store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now), now: now))
        #expect(store.data == original)
    }

    @Test func widgetCompletionCanBeCancelledAndIncrementMatchesTaskRowSteps() throws {
        let store = store(), now = Date()
        let countID = addTask(store), goal = try #require(store.activeGoal?.id)
        let day = QuotaStore.dayKey(now)
        #expect(store.applyWidgetTaskAction(.increment, goalID: goal, taskID: countID, day: day, now: now))
        #expect(store.tasks[0].completed == 1)
        #expect(store.applyWidgetTaskAction(.setCompletion(true), goalID: goal, taskID: countID, day: day, now: now))
        #expect(store.tasks[0].completed == 3)
        #expect(store.applyWidgetTaskAction(.setCompletion(false), goalID: goal, taskID: countID, day: day, now: now))
        #expect(store.tasks[0].completed == 0)

        var draft = TaskDraft(); draft.title = "Time"; draft.selectUnit(.minutes)
        store.addTask(draft, now: now)
        let timeID = store.tasks[1].id
        #expect(store.applyWidgetTaskAction(.increment, goalID: goal, taskID: timeID, day: day, now: now))
        #expect(store.tasks[1].completed == 5)
        #expect(store.applyWidgetTaskAction(.increment, goalID: goal, taskID: timeID, day: day, now: now))
        #expect(store.tasks[1].completed == 10)
        #expect(store.applyWidgetTaskAction(.setCompletion(true), goalID: goal, taskID: timeID, day: day, now: now))
        #expect(store.tasks[1].completed == 30)
        #expect(store.applyWidgetTaskAction(.setCompletion(false), goalID: goal, taskID: timeID, day: day, now: now))
        #expect(store.tasks[1].completed == 0)
    }

    @Test func actionUsesWidgetGoalWithoutSwitchingAppSelectionOrClosingEditor() throws {
        let repository = ActionRepository(), publisher = ActionWidgetPublisher()
        let store = store(repository: repository, publisher: publisher)
        let now = Date(), id = addTask(store)
        let first = try #require(store.activeGoal?.id)
        let second = try #require(store.addGoal(title: "Second"))
        let other = addTask(store)
        store.sheet = .editTask(other)
        #expect(store.completeWidgetTask(goalID: first, taskID: id, day: QuotaStore.dayKey(now), now: now))
        #expect(store.activeGoal?.id == second)
        #expect(store.sheet?.id == PresentedSheet.editTask(other).id)
        #expect(store.tasks[0].completed == 0)
        #expect(store.data.workspace(for: first)?.tasks[0].completed == 3)
        #expect(repository.value == store.data)
        #expect(publisher.snapshots.last?.workspace(for: first)?.status(on: now) == .complete)
        #expect(!store.completeWidgetTask(goalID: second, taskID: id, day: QuotaStore.dayKey(now), now: now))
    }

    @Test func midnightSettlesCarryBeforeCompletionAndRejectsOldWidgetDay() throws {
        let store = store()
        let now = Date(), id = addTask(store)
        let goal = try #require(store.activeGoal?.id)
        store.setProgress(id, value: 1)
        let next = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        #expect(!store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now), now: next))
        #expect(store.tasks[0].completed == 1)
        #expect(store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(next), now: next))
        #expect(store.tasks[0].carryOver == 2)
        #expect(store.tasks[0].completed == 5)
        #expect(store.learningRecord(on: now).tasks[0].completed == 1)
    }

    @Test func stoppedDeletedCompletedAndNotYetScheduledTasksCannotBeCompleted() throws {
        let store = store(), now = Date()
        let id = addTask(store)
        let goal = try #require(store.activeGoal?.id)
        #expect(store.stopLearning(id, as: .paused, now: now))
        let frozen = store.data
        #expect(!store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now)))
        #expect(store.data == frozen)
        #expect(store.resumeLearning(id, now: now))
        var draft = TaskDraft(); draft.title = "Future"; draft.daily = false
        draft.date = Calendar.current.date(byAdding: .day, value: 2, to: now)!
        store.addTask(draft)
        #expect(!store.completeWidgetTask(goalID: goal, taskID: store.tasks.last!.id, day: QuotaStore.dayKey(now)))
        store.deleteTask(id)
        #expect(!store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now)))
        #expect(store.completeGoal(goal, now: now))
        #expect(!store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now)))
    }

    @Test func leaveAllowsCompletionAndSaveFailureRollsBackWithoutPublishing() throws {
        let repository = ActionRepository(), publisher = ActionWidgetPublisher()
        let store = store(repository: repository, publisher: publisher), now = Date()
        let id = addTask(store), goal = try #require(store.activeGoal?.id)
        #expect(store.addLeave(start: now, days: 1, reason: "Rest", carryForward: false))
        let original = store.data, count = publisher.snapshots.count
        repository.fails = true
        #expect(!store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now)))
        #expect(store.data == original)
        #expect(publisher.snapshots.count == count)
        repository.fails = false
        #expect(store.completeWidgetTask(goalID: goal, taskID: id, day: QuotaStore.dayKey(now)))
        #expect(store.tasks[0].completed == 3)
        #expect(store.status(on: now) == .leave)
    }

    @Test func calendarLinksRoundTripAndOpenCorrectGoalAndDateRepeatedly() throws {
        let store = store(), date = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 12))!
        let first = try #require(store.activeGoal?.id)
        let second = try #require(store.addGoal(title: "Second"))
        let destination = WidgetDestination.calendar(first, date)
        #expect(WidgetDestination(url: destination.url) == destination)
        #expect(store.openWidgetDestination(destination.url))
        #expect(store.activeGoal?.id == first)
        #expect(store.route == .workspace)
        #expect(store.sheet?.id == PresentedSheet.learningRecords(first, date).id)
        store.sheet = nil
        #expect(store.openWidgetDestination(destination.url))
        #expect(store.sheet?.id == PresentedSheet.learningRecords(first, date).id)
        #expect(store.completeGoal(first))
        #expect(store.activeGoal?.id == second)
        #expect(store.openWidgetDestination(destination.url))
        #expect(store.activeGoal?.id == second)
        #expect(store.sheet?.id == PresentedSheet.learningRecords(first, date).id)
        #expect(store.deleteGoal(first))
        #expect(!store.openWidgetDestination(destination.url))
    }

    @Test func malformedLinksNeverSwitchGoalsOrChangeData() throws {
        let store = store(), original = store.data
        for raw in ["https://calendar", "way2offer://unknown", "way2offer://workspace?goal=bad",
                    "way2offer://calendar?day=2026-02-30", "way2offer://calendar?goal=x&goal=y"] {
            #expect(!store.openWidgetDestination(URL(string: raw)!))
        }
        #expect(store.data == original)
        #expect(WidgetDestination(url: WidgetDestination.workspace(store.activeGoal?.id).url) == .workspace(store.activeGoal?.id))
        let goalID = try #require(store.activeGoal?.id)
        #expect(WidgetDestination.workspace(goalID).url.scheme == "way2offer")
        #expect(WidgetDestination(url: URL(string: "dailyquota://workspace?goal=\(goalID.uuidString)")!) == nil)
    }
}
