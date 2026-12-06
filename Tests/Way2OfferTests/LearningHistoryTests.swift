import Foundation
import Testing
@testable import Way2Offer

private final class RecordsRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    var writes = 0
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        writes += 1; workspace = data
    }
}
@MainActor
private final class RecordsPublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

@MainActor
struct LearningHistoryTests {
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func backfillNotesAndProgressCommitTogetherAndCalendarChangesImmediately() throws {
        let yesterday = date(2026, 10, 13), today = date(2026, 10, 14)
        let repository = RecordsRepository(), publisher = RecordsPublisher()
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-records"), preferences: nil,
                               now: yesterday, repository: repository, widgetPublisher: publisher)
        var draft = TaskDraft(); draft.title = "Algorithms"; draft.goalAmount = "5"
        store.addTask(draft, now: yesterday)
        let id = store.tasks[0].id
        store.advanceDay(to: today)
        store.setProgress(id, value: 1)
        #expect(store.status(on: yesterday) == .missed)
        let writes = repository.writes, publishes = publisher.snapshots.count
        #expect(store.supplementProgress(on: yesterday, amounts: [id: 3], notes: [id: "  Binary search\nChapter 2  "], now: today))
        #expect(repository.writes == writes + 1)
        #expect(publisher.snapshots.count == publishes + 1)
        #expect(store.status(on: yesterday) == .complete)
        #expect(publisher.snapshots.last?.status(on: yesterday) == .complete)
        #expect(store.tasks[0].completed == 1)
        #expect(store.note(for: id, on: yesterday)?.content == "Binary search\nChapter 2")
        #expect(store.note(for: id, on: today) == nil)
        let noteID = try #require(store.note(for: id, on: yesterday)?.id)
        #expect(store.data.recordedLearningDay(on: yesterday).notes.count == 1)
        repository.fails = true
        let original = store.data
        #expect(!store.supplementProgress(on: yesterday, amounts: [id: 5], notes: [id: "Changed"], now: today))
        #expect(store.data == original)
        #expect(publisher.snapshots.count == publishes + 1)
        repository.fails = false
        store.deleteTask(id)
        #expect(store.supplementProgress(on: yesterday, amounts: [id: 5], notes: [id: "Graphs"], now: today))
        #expect(store.status(on: yesterday) == .excellent)
        #expect(store.note(for: id, on: yesterday)?.id == noteID)
        #expect(store.note(for: id, on: yesterday)?.title == "Algorithms")
        #expect(!store.supplementProgress(on: yesterday, amounts: [id: 3], notes: [UUID(): "Unknown"], now: today))
        #expect(!store.supplementProgress(on: yesterday, amounts: [id: 3], notes: [id: String(repeating: "X", count: 10_001)], now: today))
        #expect(store.supplementProgress(on: yesterday, amounts: [id: 5], notes: [id: "  "], now: today))
        #expect(store.note(for: id, on: yesterday) == nil)
    }

    @Test func periodsUseMondayWeeksAndCorrectLeapMonthYearBoundaries() {
        let week = HistoryPeriod.week.interval(containing: date(2027, 1, 1))
        #expect(week.start == date(2026, 12, 28))
        #expect(week.end == date(2027, 1, 4))
        let month = HistoryPeriod.month.interval(containing: date(2024, 2, 29))
        #expect(month.start == date(2024, 2, 1)); #expect(month.end == date(2024, 3, 1))
        let year = HistoryPeriod.year.interval(containing: date(2024, 2, 29))
        #expect(year.start == date(2024, 1, 1)); #expect(year.end == date(2025, 1, 1))
    }

    @Test func overviewKeepsLegacyStatusWithoutInventingTotalsAndExcludesFutureAndOngoingMisses() {
        var workspace = WorkspaceData(); workspace.currentDay = date(2026, 10, 14)
        workspace.tasks = [LearningTask(title: "Time", unit: .minutes, target: 30, createdAt: date(2026, 10, 1))]
        workspace.history = ["2026-10-12": .complete, "2026-10-13": .missed, "2026-09-30": .excellent]
        let summary = workspace.learningSummary(period: .week, containing: workspace.currentDay)
        #expect(summary.met == 1); #expect(summary.missed == 1)
        #expect(summary.requiredTasks == 1); #expect(summary.completedTasks == 0)
        #expect(summary.days.count == 3)
        #expect(workspace.recordedLearningDay(on: date(2026, 10, 12)).record == nil)
        #expect(workspace.recordedLearningDay(on: workspace.currentDay).record?.tasks[0].completed == 0)
        #expect(workspace.learningSummary(period: .week, containing: date(2026, 10, 21)).days.isEmpty)
        workspace.tasks[0].completed = 30
        #expect(workspace.learningSummary(period: .month, containing: workspace.currentDay).completedTasks == 1)
        #expect(workspace.learningSummary(period: .year, containing: workspace.currentDay).excellent == 1)
    }

    @Test func widgetPayloadOmitsPrivateHistoryAndProjectionDoesNotGenerateDetails() {
        let start = date(2026, 10, 12)
        var workspace = WorkspaceData(); workspace.currentDay = start
        workspace.tasks = [LearningTask(title: "A", unit: .count, target: 3, createdAt: start, completed: 1)]
        workspace.advanceDay(to: date(2026, 10, 14))
        workspace.history["2025-01-01"] = .complete
        workspace.setNote(taskID: workspace.tasks[0].id, title: "A", content: "Private", on: start, now: start)
        var snapshot = WidgetWorkspace.displaySnapshot(workspace)
        #expect(snapshot.dayRecords == nil); #expect(snapshot.taskNotes == nil)
        #expect(snapshot.history["2025-01-01"] == nil)
        #expect(snapshot.status(on: start) == workspace.status(on: start))
        snapshot.advanceDay(to: date(2026, 10, 15), recordDetails: false)
        var full = workspace; full.advanceDay(to: date(2026, 10, 15))
        #expect(snapshot.tasks == full.tasks); #expect(snapshot.dayRecords == nil)
    }
    @Test func legacyUnknownProgressIsNotZeroAndNoteOnlyBackfillPreservesDayStatus() throws {
        let yesterday = date(2026, 10, 13), today = date(2026, 10, 14)
        var workspace = WorkspaceData(); workspace.currentDay = today
        workspace.tasks = [LearningTask(title: "Java", unit: .count, target: 8, createdAt: yesterday),
                           LearningTask(title: "Algorithms", unit: .count, target: 2, createdAt: yesterday)]
        workspace.history["2026-10-13"] = .complete
        let repository = RecordsRepository(); repository.workspace = workspace
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-partial-records"), preferences: nil,
                               now: today, repository: repository, widgetPublisher: RecordsPublisher())
        let java = workspace.tasks[0].id, algorithm = workspace.tasks[1].id
        let inferred = store.learningRecord(on: yesterday)
        #expect(!inferred.hasProgress(for: inferred.tasks[0]))
        #expect(store.supplementProgress(on: yesterday, amounts: [:], notes: [java: "Chapter 10"], now: today))
        #expect(store.status(on: yesterday) == .complete)
        #expect(store.learningRecord(on: yesterday).tasks.allSatisfy { !store.learningRecord(on: yesterday).hasProgress(for: $0) })
        #expect(store.data.recordedLearningDay(on: yesterday).requiredTasks == 0)
        #expect(store.supplementProgress(on: yesterday, amounts: [algorithm: 3], now: today))
        var record = store.learningRecord(on: yesterday)
        #expect(!record.hasProgress(for: record.tasks[0]))
        #expect(record.hasProgress(for: record.tasks[1]))
        #expect(store.note(for: java, on: yesterday)?.content == "Chapter 10")
        #expect(store.data.recordedLearningDay(on: yesterday).completedTasks == 1)
        // Explicitly entering zero is a real record, not an unknown quantity.
        #expect(store.supplementProgress(on: yesterday, amounts: [java: 0], now: today))
        record = store.learningRecord(on: yesterday)
        #expect(record.hasProgress(for: record.tasks[0]))
        #expect(store.status(on: yesterday) == .missed)
        #expect(store.supplementProgress(on: yesterday, amounts: [java: 10], now: today))
        #expect(store.status(on: yesterday) == .complete)
        #expect(store.learningRecord(on: yesterday).tasks[1].completed == 3)
        let restored = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        #expect(restored == store.data)
    }

    @Test func preMarkerLegacyRowsKeepNonzeroValuesAndDoNotInventZeroProgress() {
        let yesterday = date(2026, 10, 13)
        var task = LearningTask(title: "Old", unit: .count, target: 8, createdAt: yesterday)
        task.completed = 0
        let unknown = DayTaskRecord(task: task)
        task.title = "Algorithm"; task.id = UUID(); task.target = 2; task.completed = 3
        let known = DayTaskRecord(task: task)
        let legacy = DayLearningRecord(date: yesterday, tasks: [unknown, known], onLeave: false, skipFreshQuota: false, inferred: true)
        #expect(!legacy.hasProgress(for: unknown))
        #expect(legacy.hasProgress(for: known))
        let exact = DayLearningRecord(date: yesterday, tasks: [unknown], onLeave: false, skipFreshQuota: false)
        #expect(exact.hasProgress(for: unknown))
        #expect(exact.status == .missed)
    }

    @Test func dayStatusSummaryCategoriesDoNotCountExcellentTwice() {
        var workspace = WorkspaceData(); workspace.currentDay = date(2026, 10, 14)
        workspace.history = ["2026-10-10": .complete, "2026-10-11": .excellent,
                             "2026-10-12": .leave, "2026-10-13": .missed]
        let summary = workspace.learningSummary(period: .month, containing: workspace.currentDay)
        #expect(summary.met == 1)
        #expect(summary.excellent == 1)
        #expect(summary.missed == 1)
        #expect(summary.leave == 1)
        #expect(summary.met + summary.excellent + summary.missed + summary.leave == 4)
    }

    @Test func learningAmountsSumActualWorkByPeriodIncludingBackfillAndRetiredTasks() throws {
        let start = date(2026, 9, 30), today = date(2026, 10, 14)
        var workspace = WorkspaceData(); workspace.currentDay = start
        let algorithm = LearningTask(title: "算法", unit: .count, target: 3, createdAt: start,
                                     completed: 4, countUnit: "道题")
        workspace.tasks = [algorithm]
        workspace.advanceDay(to: date(2026, 10, 13))
        workspace.tasks[0].completed = 6
        workspace.advanceDay(to: today)
        workspace.tasks[0].completed = 4
        let week = workspace.learningSummary(period: .week, containing: today)
        #expect(week.learningAmounts.first?.completed == 10)
        #expect(week.learningAmounts.first?.id.countUnit == "道题")
        #expect(workspace.learningSummary(period: .month, containing: today).learningAmounts.first?.completed == 10)
        #expect(workspace.learningSummary(period: .year, containing: today).learningAmounts.first?.completed == 14)
        // The retained row replaces a retired live task, rather than counting twice.
        workspace.retainLearningProgress(workspace.tasks[0])
        workspace.tasks.removeAll()
        #expect(workspace.learningSummary(period: .week, containing: today).learningAmounts.first?.completed == 10)
        var corrected = workspace.learningRecord(on: date(2026, 10, 13))
        corrected.tasks[0].completed = 8
        workspace.correctLearningRecord(corrected, creditLegacyCarry: false)
        #expect(workspace.learningSummary(period: .week, containing: today).learningAmounts.first?.completed == 12)
        #expect(workspace.learningSummary(period: .month, containing: date(2026, 11, 1)).learningAmounts.isEmpty)
    }

    @Test func learningAmountsKeepTaskIdentityUnitsAndKnownProgressSeparate() {
        let yesterday = date(2026, 10, 13), today = date(2026, 10, 14)
        var workspace = WorkspaceData(); workspace.currentDay = yesterday
        workspace.tasks = [LearningTask(title: "旧名字", unit: .count, target: 3, createdAt: yesterday, completed: 2, countUnit: "道题"),
                           LearningTask(title: "同名", unit: .minutes, target: 30, createdAt: yesterday, completed: 15),
                           LearningTask(title: "同名", unit: .count, target: 3, createdAt: yesterday, completed: 1, countUnit: "章")]
        workspace.advanceDay(to: today)
        workspace.tasks[0].title = "算法"; workspace.tasks[0].completed = 3
        workspace.tasks[1].unit = .count; workspace.tasks[1].countUnit = "页"; workspace.tasks[1].completed = 4
        let amounts = workspace.learningSummary(period: .week, containing: today).learningAmounts
        #expect(amounts.count == 4)
        #expect(amounts.first?.title == "算法")
        #expect(amounts.first?.completed == 5)
        #expect(amounts.filter { $0.title == "同名" }.map(\.completed).sorted() == [1, 4, 15])
        // Colours and notes without a real quantity must not invent learning amounts.
        workspace.tasks.removeAll(); workspace.dayRecords = nil
        workspace.history[WorkspaceData.dayKey(yesterday)] = .excellent
        #expect(workspace.learningSummary(period: .week, containing: today).learningAmounts.isEmpty)
    }

}
