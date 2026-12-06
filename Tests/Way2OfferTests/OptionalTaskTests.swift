import Foundation
import Testing
@testable import Way2Offer

private final class OptionalTaskRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}

@MainActor
struct OptionalTaskTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 10))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }
    private func store(_ repository: OptionalTaskRepository = OptionalTaskRepository()) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/optional-task-test-unused.json"), preferences: nil,
                   now: start, repository: repository)
    }
    private func draft(required: Bool = false) -> TaskDraft {
        var draft = TaskDraft()
        draft.title = "Reading"; draft.completionRequired = required; draft.date = start
        return draft
    }

    @Test func oldTasksAndDailyRowsDefaultToRequired() throws {
        let task = LearningTask(title: "Legacy", unit: .count, target: 3, createdAt: start)
        let encoded = try JSONEncoder().encode(task)
        let raw = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(raw["completionRequired"] == nil)
        let restored = try JSONDecoder().decode(LearningTask.self, from: encoded)
        #expect(restored.isRequired)
        #expect(TaskDraft(task: restored).completionRequired)
        #expect(TaskDraft().completionRequired)
        let row = try JSONDecoder().decode(DayTaskRecord.self, from: JSONEncoder().encode(DayTaskRecord(task: task)))
        #expect(row.isRequired)
        #expect(row.outgoingCarry(skipFreshQuota: false) == 3)
    }

    @Test func optionalCreationPersistsAndStaysOutOfOverallProgress() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("DailyQuota.json")
        let store = QuotaStore(storageURL: url, preferences: nil, now: start)
        store.addTask(draft(), now: start)
        store.addTask(draft(required: true), now: start)
        let optional = store.tasks[0], required = store.tasks[1]
        #expect(store.todayTasks(on: start).count == 2)
        #expect(store.baseline(on: start).map(\.id) == [required.id])
        store.setProgress(required.id, value: 3)
        #expect(store.progress(on: start) == 1)
        #expect(store.status(on: start) == .complete)
        store.setProgress(optional.id, value: 1)
        #expect(store.progress(on: start) == 1)
        let restored = QuotaStore(storageURL: url, preferences: nil, now: start)
        #expect(restored.tasks == store.tasks)
        #expect(!TaskDraft(task: restored.tasks[0]).completionRequired)
    }

    @Test func optionalTasksDoNotBlockAchievementOrChangeExcellenceThreshold() {
        var data = WorkspaceData(); data.currentDay = start
        data.tasks = (0..<4).map {
            LearningTask(title: "Required \($0)", unit: .count, target: 3, goalTarget: 5,
                         createdAt: start, completed: $0 == 0 ? 5 : 3)
        }
        data.tasks += (0..<3).map {
            LearningTask(title: "Optional \($0)", unit: .count, target: 3, goalTarget: 5,
                         createdAt: start, completed: $0 == 0 ? 0 : 5, completionRequired: false)
        }
        #expect(data.status(on: start) == .complete)
        data.tasks[1].completed = 5
        #expect(data.status(on: start) == .excellent)
        var snapshot = WidgetWorkspace.displaySnapshot(data)
        #expect(snapshot.status(on: start) == .excellent)
        let history = LearningHistoryDay(date: start, status: .excellent, record: data.currentLearningRecord(), notes: [], isToday: true)
        #expect(history.requiredTasks == 4)
        #expect(history.completedTasks == 4)
        data.tasks[2].completed = 2
        #expect(data.status(on: start) == .missed)
        snapshot.advanceDay(to: day(1), recordDetails: false)
        #expect(snapshot.status(on: start) == .excellent)
        #expect(snapshot.tasks[4].carryOver == 0)
    }

    @Test(arguments: [true, false]) func optionalRolloverRecordsWorkWithoutNewDebt(daily: Bool) {
        let store = store()
        var draft = draft(); draft.daily = daily
        store.addTask(draft, now: start)
        let id = store.tasks[0].id
        store.setProgress(id, value: 1)
        store.advanceDay(to: day(3))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].completed == 0)
        #expect(store.tasks[0].activeTarget == (daily ? 3 : 0))
        #expect(store.todayTasks(on: day(3)).count == (daily ? 1 : 0))
        let record = store.learningRecord(on: start)
        #expect(record.tasks[0].completed == 1)
        #expect(!record.tasks[0].isRequired)
        #expect(record.status == .neutral)
        #expect(store.data.studiedDayCount == 1)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 1)
        #expect(store.data.recordedLearningDay(on: start).requiredTasks == 0)
        #expect(store.data.recordedLearningDay(on: start).completedTasks == 0)
    }

    @Test func requirementEditsAndBackfillUseEachDaysRuleAndPreserveOlderDebt() {
        let store = store()
        store.addTask(draft(required: true), now: start)
        let id = store.tasks[0].id
        store.advanceDay(to: day(1))
        store.setProgress(id, value: 1)
        var edit = TaskDraft(task: store.tasks[0]); edit.completionRequired = false
        #expect(store.updateTask(id, draft: edit, now: day(1)))
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.tasks[0].completed == 1)
        #expect(store.learningRecord(on: start).tasks[0].isRequired)
        store.advanceDay(to: day(3))
        #expect(store.tasks[0].carryOver == 2)
        #expect(store.status(on: day(1)) == .neutral)
        edit = TaskDraft(task: store.tasks[0]); edit.completionRequired = true
        #expect(store.updateTask(id, draft: edit, now: day(3)))
        #expect(store.tasks[0].totalTarget == 5)
        #expect(store.supplementProgress(on: day(1), amounts: [id: 2], now: day(3)))
        #expect(!store.learningRecord(on: day(1)).tasks[0].isRequired)
        #expect(store.status(on: day(1)) == .neutral)
        #expect(store.learningRecord(on: day(2)).tasks[0].carryOver == 1)
        #expect(store.tasks[0].carryOver == 1)
        #expect(store.tasks[0].totalTarget == 4)
        #expect(store.status(on: start) == .missed)
    }

    @Test func backfillingOptionalWorkCannotCreateDebtWhenLaterMadeRequired() {
        let store = store()
        store.addTask(draft(), now: start)
        let id = store.tasks[0].id
        store.setProgress(id, value: 3)
        store.advanceDay(to: day(1))
        var edit = TaskDraft(task: store.tasks[0]); edit.completionRequired = true
        #expect(store.updateTask(id, draft: edit, now: day(1)))
        #expect(store.supplementProgress(on: start, amounts: [id: 0], now: day(1)))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.status(on: start) == .neutral)
        #expect(store.tasks[0].totalTarget == 3)
    }

    @Test(arguments: [true, false]) func optionalTaskDoesNotAccumulateDebtOnLeave(carryForward: Bool) {
        let store = store()
        store.addTask(draft(), now: start)
        #expect(store.addLeave(start: start, days: 2, reason: "Rest", carryForward: carryForward))
        store.advanceDay(to: day(2))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.status(on: start) == .leave)
        #expect(store.status(on: day(1)) == .leave)
    }

    @Test func optionalArchiveResumeAndDeleteKeepWorkWithoutCreatingDebt() {
        let store = store()
        store.addTask(draft(), now: start)
        let id = store.tasks[0].id
        store.setProgress(id, value: 1)
        #expect(store.stopLearning(id, as: .paused, now: start))
        #expect(store.status(on: start) == .neutral)
        #expect(store.resumeLearning(id, now: day(3)))
        #expect(!store.tasks[0].isRequired)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.learningRecord(on: start).tasks[0].completed == 1)
        store.setProgress(id, value: 2)
        store.deleteTask(id)
        #expect(store.learningRecord(on: day(3)).tasks[0].completed == 2)
        #expect(!store.learningRecord(on: day(3)).tasks[0].isRequired)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 3)
    }

    @Test func failedRequirementEditLeavesSavedTaskAndDailyStatusIntact() {
        let repository = OptionalTaskRepository(), store = store(repository)
        store.addTask(draft(required: true), now: start)
        let before = store.data
        var edit = TaskDraft(task: store.tasks[0]); edit.completionRequired = false
        repository.fails = true
        #expect(!store.updateTask(store.tasks[0].id, draft: edit, now: start))
        #expect(store.data == before)
        #expect(repository.workspace == before)
        #expect(store.status(on: start) == .missed)
    }
}
