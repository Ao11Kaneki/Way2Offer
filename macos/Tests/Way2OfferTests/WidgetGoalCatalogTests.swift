import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct WidgetGoalCatalogTests {
    private var day: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 24))! }
    private func next(_ count: Int) -> Date { Calendar.current.date(byAdding: .day, value: count, to: day)! }
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaWidgetGoals-\(UUID())") }
    private func add(_ title: String, to store: QuotaStore) -> UUID {
        var draft = TaskDraft(); draft.title = title; store.addTask(draft, now: day)
        return store.tasks.last!.id
    }

    @Test func taskOrderMatchesAppAfterCompletionAndManualReorder() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let a = add("A", to: store), b = add("B", to: store), c = add("C", to: store)
        store.setProgress(a, value: 3)
        #expect(WidgetGoalCatalog(workspace: store.data, now: day).goal(id: nil)?.tasks(on: day).map(\.id) == [a, b, c])
        #expect(store.reorderTasks([c, a, b]))
        let goal = try #require(WidgetGoalCatalog(workspace: store.data, now: day).goal(id: nil))
        #expect(goal.tasks(on: day).map(\.id) == store.todayTasks(on: day).map(\.id))
        #expect(goal.tasks(on: day).map(\.id) == [c, a, b])
        #expect(goal.workspace.tasks[1].isDone)
    }

    @Test func independentGoalSelectionSurvivesAppSwitchRenameAndDuplicateTitles() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let first = try #require(store.activeGoal?.id), a = add("算法", to: store)
        store.setProgress(a, value: 2)
        let second = try #require(store.addGoal(title: "考研", now: day)), b = add("数学", to: store)
        var catalog = WidgetGoalCatalog(workspace: store.data, now: day)
        #expect(catalog.goal(id: first)?.tasks(on: day).map(\.id) == [a])
        #expect(catalog.goal(id: second)?.tasks(on: day).map(\.id) == [b])
        #expect(catalog.defaultGoalID == second)
        #expect(store.selectGoal(first, now: day))
        #expect(store.renameGoal(second, title: "我的学习"))
        catalog = WidgetGoalCatalog(workspace: store.data, now: day)
        #expect(catalog.goal(id: second)?.title == "我的学习")
        #expect(catalog.goal(id: second)?.tasks(on: day).map(\.id) == [b])
        #expect(catalog.goal(id: first)?.workspace.tasks[0].completed == 2)
    }

    @Test func inactiveGoalsProjectRolloverWithoutWritingOrCopyingJournals() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let first = try #require(store.activeGoal?.id), a = add("算法", to: store)
        store.setProgress(a, value: 1)
        #expect(store.saveNote(for: a, content: "私有备注", on: day, now: day))
        #expect(store.addGoalNote(first, content: "私有目标记录", now: day))
        #expect(store.addGoal(title: "考研", now: day) != nil)
        let original = store.data
        let catalog = WidgetGoalCatalog(workspace: original, now: next(2))
        let goal = try #require(catalog.goal(id: first))
        #expect(goal.workspace.currentDay == next(2))
        #expect(goal.workspace.tasks[0].carryOver == 5)
        #expect(goal.workspace.studiedDayCount == 1)
        #expect(goal.workspace.dayRecords == nil)
        #expect(goal.workspace.history[WorkspaceData.dayKey(day)] == .missed)
        #expect(goal.workspace.taskNotes == nil && goal.workspace.taskLifecycleRecords == nil)
        #expect(goal.workspace.goals == nil && goal.workspace.selectedGoalID == nil)
        #expect(goal.projected(at: next(3)).tasks[0].carryOver == 8)
        #expect(goal.projected(at: next(3)).studiedDayCount == 1)
        #expect(store.data == original)
        #expect(!String(decoding: try JSONEncoder().encode(catalog), as: UTF8.self).contains("私有"))
    }

    @Test func archivedWorkAndPrepaidRolloverKeepGoalDayCountsCorrect() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let a = add("算法", to: store), b = add("已学完", to: store)
        store.setProgress(a, value: 6); store.setProgress(b, value: 3)
        #expect(store.advanceToNextDay(a, amount: 3, now: day))
        #expect(store.stopLearning(b, as: .finished, now: day))
        let goal = try #require(WidgetGoalCatalog(workspace: store.data, now: day).goal(id: nil))
        #expect(goal.workspace.studiedDayCount == 1)
        #expect(goal.tasks(on: day).map(\.id) == [a])
        let tomorrow = goal.projected(at: next(1))
        #expect(tomorrow.tasks[0].activeAdvance == 3)
        #expect(tomorrow.tasks[0].isDone)
        #expect(tomorrow.studiedDayCount == 1)
        #expect(goal.projected(at: next(2)).studiedDayCount == 1)
    }

    @Test func completedGoalFreezesWhileOtherGoalContinuesAndDeletedIDNeverFallsBack() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let first = try #require(store.activeGoal?.id), a = add("算法", to: store)
        store.setProgress(a, value: 3)
        #expect(store.completeGoal(first, now: day))
        let second = try #require(store.addGoal(title: "考研", now: day))
        _ = add("数学", to: store)
        let catalog = WidgetGoalCatalog(workspace: store.data, now: next(5))
        let frozen = try #require(catalog.goal(id: first))
        #expect(frozen.workspace.currentDay == day)
        #expect(frozen.projected(at: next(10)) == frozen.workspace)
        #expect(frozen.tasks(on: next(5)).isEmpty)
        #expect(frozen.workspace.studiedDayCount == 1)
        #expect(catalog.goal(id: second)?.workspace.tasks[0].carryOver == 15)
        #expect(store.deleteGoal(first, now: day))
        let updated = WidgetGoalCatalog(workspace: store.data, now: day)
        #expect(updated.goal(id: first) == nil)
        #expect(updated.goal(id: nil)?.id == second)
    }

    @Test func catalogWritesAtomicallyRoundTripsAndDropsDeletedGoals() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder.appendingPathComponent("data"), preferences: nil, now: day)
        let first = try #require(store.activeGoal?.id)
        _ = add("算法", to: store)
        let second = try #require(store.addGoal(title: "考研", now: day))
        _ = add("数学", to: store)
        var catalog = WidgetGoalCatalog(workspace: store.data, now: day)
        try catalog.write(to: folder)
        #expect(try WidgetGoalCatalog.load(from: folder) == catalog)
        #expect(store.deleteGoal(first, now: day))
        catalog = WidgetGoalCatalog(workspace: store.data, now: day)
        try catalog.write(to: folder)
        #expect(try WidgetGoalCatalog.load(from: folder).goals.map(\.id) == [second])
        #expect(store.deleteGoal(second, now: day))
        try WidgetGoalCatalog(workspace: store.data, now: day).write(to: folder)
        #expect(try WidgetGoalCatalog.load(from: folder).goal(id: nil) == nil)
    }

    @Test func elapsedDaysProjectsAcrossMonthsAndFreezesOnCompletion() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let first = try #require(store.activeGoal?.id)
        _ = add("算法", to: store)
        let nextMonth = next(10) // Nov 3, across month boundary from Oct 24
        let catalog = WidgetGoalCatalog(workspace: store.data, now: nextMonth)
        let active = try #require(catalog.goal(id: first))
        #expect(active.learningStartDay == Calendar.current.startOfDay(for: day))
        #expect(active.elapsedDays(at: nextMonth) == 11)
        #expect(active.elapsedDays(at: next(15)) == 16)

        #expect(store.completeGoal(first, now: next(5)))
        let completedCatalog = WidgetGoalCatalog(workspace: store.data, now: next(20))
        let frozen = try #require(completedCatalog.goal(id: first))
        #expect(frozen.elapsedDays(at: next(20)) == 6)
    }

    @Test func phaseSummariesPreserveAllPhaseStudyDaysAndLiveTodayProgress() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: day)
        let studyID = try #require(store.addGoalPhase(name: "学习中", note: "备战日常实习", activate: true, now: day))
        let taskID = add("算法", to: store)
        store.setProgress(taskID, value: 3)

        // Advance to next day, add a second phase and make it active without studying yet today.
        store.advanceDay(to: next(1))
        let internID = try #require(store.addGoalPhase(name: "实习中", activate: true, now: next(1)))

        let catalog = WidgetGoalCatalog(workspace: store.data, now: next(1))
        let goal = try #require(catalog.goal(id: nil))
        let summaries = try #require(goal.phaseSummaries)
        // Active phase comes first, paused phase second.
        #expect(summaries.map(\.id) == [internID, studyID])
        #expect(summaries[0].name == "实习中")
        #expect(summaries[0].isActive)
        #expect(summaries[0].studiedDays(in: goal.workspace) == 0)
        #expect(summaries[1].name == "学习中")
        #expect(summaries[1].trimmedNote == "备战日常实习")
        #expect(summaries[1].studiedDays(in: goal.workspace) == 1)

        // Simulating a widget completion on today immediately increments active phase count.
        var liveToday = goal.projected(at: next(1))
        liveToday.tasks[0].applyCompleted(3)
        #expect(summaries[0].studiedDays(in: liveToday) == 1)

        // Projecting into a future day preserves snapshot-day progress and prior counts.
        store.setProgress(taskID, value: 3)
        let afterStudyCatalog = WidgetGoalCatalog(workspace: store.data, now: next(1))
        let afterGoal = try #require(afterStudyCatalog.goal(id: nil))
        let afterSummaries = try #require(afterGoal.phaseSummaries)
        let tomorrow = afterGoal.projected(at: next(2))
        #expect(afterSummaries[0].studiedDays(in: tomorrow) == 1)
        #expect(afterSummaries[1].studiedDays(in: tomorrow) == 1)
    }
}
