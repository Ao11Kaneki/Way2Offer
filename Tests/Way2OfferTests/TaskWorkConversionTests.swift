import Foundation
import Testing
@testable import Way2Offer

private final class ConversionRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}

@MainActor
private final class ConversionPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

@MainActor
struct TaskWorkConversionTests {
    private var today: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 17))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }

    private func legacyWorkspace() -> WorkspaceData {
        var data = WorkspaceData()
        data.currentDay = today
        let task = LearningTask(title: "题库背诵", unit: .count, target: 1, createdAt: day(-3), activeTarget: 1, countUnit: "类", completionRequired: true)
        data.tasks = [task]
        data.dayRecords = [:]
        for (offset, amount, label) in [(-3, 6, "次"), (-2, 8, "篇"), (-1, 3, "类")] {
            var row = DayTaskRecord(task: task)
            row.countUnit = label; row.completed = amount
            let record = DayLearningRecord(date: day(offset), tasks: [row], onLeave: false, skipFreshQuota: false)
            data.dayRecords?[WorkspaceData.dayKey(record.date)] = record
            data.history[WorkspaceData.dayKey(record.date)] = record.status
        }
        return data
    }

    private func store(_ repository: ConversionRepository, publisher: ConversionPublisher = ConversionPublisher()) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/dailyquota-unit-conversion-test.json"), preferences: nil,
                   now: today, repository: repository, widgetPublisher: publisher)
    }

    private func inputs(_ store: QuotaStore, taskID: UUID, unit: String = "类") -> [TaskWorkConversionInput] {
        store.data.workConversionSources(for: taskID, unit: .count, countUnit: unit).map {
            TaskWorkConversionInput(source: $0, convertedTotal: $0.countUnit == "次" ? 3 : 0)
        }
    }

    @Test func editingWithNoConversionPreservesTotalsInTheirOriginalUnits() {
        let repository = ConversionRepository(); repository.workspace = legacyWorkspace()
        let store = store(repository), id = store.tasks[0].id
        let originalWork = store.accumulatedWork(for: id)
        var draft = TaskDraft(task: store.tasks[0])
        draft.title = "八股题库背诵"
        draft.countUnit = "组"
        #expect(store.updateTask(id, draft: draft, now: today))
        #expect(store.tasks.map(\.id) == [id])
        #expect(store.accumulatedWork(for: id) == originalWork)
        #expect(store.tasks[0].countUnit == "组")
    }

    @Test func convertsAndDiscardsLegacyTotalsWithoutChangingDailyHistory() throws {
        let repository = ConversionRepository(); repository.workspace = legacyWorkspace()
        let store = store(repository), id = store.tasks[0].id
        let original = store.data
        let choices = inputs(store, taskID: id)
        #expect(choices.count == 2)
        #expect(store.data == original) // Opening or cancelling the prompt is read-only.
        #expect(store.updateTask(id, draft: TaskDraft(task: store.tasks[0]), workConversions: choices, now: today))
        let work = store.data.accumulatedWork(for: id)
        #expect(work.totalsByUnit == [TaskWorkUnitTotal(unit: .count, countUnit: "类", total: 6)])
        #expect(work.days.map(\.completed) == [3, 8, 6])
        #expect(work.activeDays == 3)
        #expect(store.data.dayRecords == original.dayRecords)
        #expect(store.data.history == original.history)
        #expect(store.tasks == original.tasks)
        #expect(store.data.workConversionSources(for: id, unit: .count, countUnit: "类").isEmpty)

        let saved = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        #expect(saved == store.data)
        repository.workspace = saved
        #expect(self.store(repository).data.accumulatedWork(for: id).totalsByUnit == work.totalsByUnit)
    }

    @Test func excludesTodayFromConversionAndCountsFutureProgressOnce() throws {
        let repository = ConversionRepository(); repository.workspace = legacyWorkspace()
        let store = store(repository), id = store.tasks[0].id
        store.setProgress(id, value: 2)
        var draft = TaskDraft(task: store.tasks[0]); draft.countUnit = "组"
        let sources = store.data.workConversionSources(for: id, unit: .count, countUnit: "组")
        #expect(sources.first(where: { $0.countUnit == "类" })?.total == 3)
        let choices = sources.map { TaskWorkConversionInput(source: $0, convertedTotal: $0.countUnit == "类" ? 1 : 0) }
        #expect(store.updateTask(id, draft: draft, workConversions: choices, now: today))
        #expect(store.tasks[0].completed == 2)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 3)
        store.setProgress(id, value: 4)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 5)
        store.advanceDay(to: day(1))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 5)
        store.setProgress(id, value: 1)
        draft = TaskDraft(task: store.tasks[0]); draft.countUnit = "次"
        let next = try #require(store.data.workConversionSources(for: id, unit: .count, countUnit: "次").first)
        #expect(next.total == 5)
        #expect(store.updateTask(id, draft: draft, workConversions: [.init(source: next, convertedTotal: 2)], now: day(1)))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit == [.init(unit: .count, countUnit: "次", total: 3)])
    }

    @Test func backfillsAndDeletionsUpdateConvertedTotals() {
        let repository = ConversionRepository(); repository.workspace = legacyWorkspace()
        let store = store(repository), id = store.tasks[0].id
        #expect(store.updateTask(id, draft: TaskDraft(task: store.tasks[0]), workConversions: inputs(store, taskID: id), now: today))
        #expect(store.supplementProgress(on: day(-3), amounts: [id: 4], now: today))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 5)
        #expect(store.supplementProgress(on: day(-2), amounts: [id: 10], now: today))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 5)
        #expect(store.deleteLearningRecord(for: id, on: day(-3), now: today))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 3)
        #expect(store.deleteLearningRecord(for: id, on: day(-1), now: today))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.isEmpty)
    }

    @Test func conversionsFollowTheirGoalAndSurviveTaskDeletion() throws {
        let repository = ConversionRepository(); repository.workspace = legacyWorkspace()
        let store = store(repository), id = store.tasks[0].id
        let goalID = try #require(store.activeGoal?.id)
        #expect(store.updateTask(id, draft: TaskDraft(task: store.tasks[0]), workConversions: inputs(store, taskID: id), now: today))
        let secondGoal = try #require(store.addGoal(title: "第二个目标", now: today))
        #expect(store.data.taskWorkConversions == nil)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.isEmpty)
        #expect(store.selectGoal(goalID, now: today))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 6)
        store.deleteTask(id)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 6)
        #expect(store.selectGoal(secondGoal, now: today))
        #expect(store.data.taskWorkConversions == nil)
        #expect(store.selectGoal(goalID, now: today))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 6)
    }

    @Test func invalidOrStaleChoicesAndFailedSavesPreserveTheWorkspace() {
        let repository = ConversionRepository(); repository.workspace = legacyWorkspace()
        let publisher = ConversionPublisher(), store = store(repository, publisher: publisher), id = store.tasks[0].id
        let original = store.data, draft = TaskDraft(task: store.tasks[0])
        let choices = inputs(store, taskID: id)
        #expect(!store.updateTask(id, draft: draft, workConversions: [], now: today))
        var invalid = choices; invalid[0].convertedTotal = -1
        #expect(!store.updateTask(id, draft: draft, workConversions: invalid, now: today))
        invalid = choices; invalid[0].source.total += 1
        #expect(!store.updateTask(id, draft: draft, workConversions: invalid, now: today))
        #expect(!store.updateTask(id, draft: draft, workConversions: [choices[0], choices[0]], now: today))
        #expect(store.data == original)

        repository.fails = true
        let published = publisher.snapshots.count
        var changed = draft; changed.countUnit = "组"
        let allSources = store.data.workConversionSources(for: id, unit: .count, countUnit: "组")
        #expect(!store.updateTask(id, draft: changed, workConversions: allSources.map { .init(source: $0, convertedTotal: 1) }, now: today))
        #expect(store.data == original)
        #expect(publisher.snapshots.count == published)
        #expect(repository.workspace == original)
    }

    @Test func choiceRequiresAnExplicitAmountOrDiscard() {
        var choice = TaskWorkConversionChoice(source: .init(unit: .count, countUnit: "次", total: 6))
        #expect(choice.input == nil)
        for value in ["-1", "1.5", "1000001", "abc"] {
            choice.amount = value
            #expect(choice.input == nil)
        }
        choice.amount = " 3 "
        #expect(choice.input?.convertedTotal == 3)
        choice.discarded = true; choice.amount = ""
        #expect(choice.input?.convertedTotal == 0)
    }
}
