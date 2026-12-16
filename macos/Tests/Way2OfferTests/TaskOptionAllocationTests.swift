import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskOptionAllocationTests {
    private var today: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 9))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }

    private func makeStore(folder: URL, now: Date) -> QuotaStore {
        QuotaStore(storageURL: folder, preferences: nil, now: now)
    }

    @Test func customAllocationValidationRoundTripAndGoalSwitch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-2))

        // Day -2: task starts without options and completes 6
        var draft = TaskDraft()
        draft.title = "模拟面试"; draft.amount = "2"; draft.countUnit = "次"
        store.addTask(draft, now: day(-2))
        let taskID = try #require(store.tasks.first?.id)
        store.setProgress(taskID, value: 6)

        // Day -1: completes 4 more without options -> total 10 unattributed
        store.advanceDay(to: day(-1))
        store.setProgress(taskID, value: 4)

        // Today: enable options [Full, Memorize] and record 2 on Full
        store.advanceDay(to: today)
        let optFull = TaskOption(title: "完整面试")
        let optMemo = TaskOption(title: "直接背诵")
        var edit = TaskDraft(task: store.tasks[0])
        edit.optionsEnabled = true
        edit.options = [optFull, optMemo]
        #expect(store.updateTask(taskID, draft: edit, now: today))
        store.setProgress(taskID, value: 2, optionID: optFull.id)

        let before = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(before.total == 12)
        #expect(before.unattributedPool == 10)
        #expect(before.remainingUnattributed == 10)

        // Reject invalid allocations: exceeding pool, unknown option, negative
        #expect(!store.setOptionAllocations(taskID, unit: .count, countUnit: "次",
                                            allocations: [optFull.id: 7, optMemo.id: 4], now: today))
        #expect(!store.setOptionAllocations(taskID, unit: .count, countUnit: "次",
                                            allocations: [UUID(): 1], now: today))
        #expect(!store.setOptionAllocations(taskID, unit: .count, countUnit: "次",
                                            allocations: [optFull.id: -1], now: today))

        // Partial allocation: 6 to Full, 2 to Memorize -> 2 remaining
        #expect(store.setOptionAllocations(taskID, unit: .count, countUnit: "次",
                                           allocations: [optFull.id: 6, optMemo.id: 2], now: today))
        let partial = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(partial.items.first(where: { $0.optionID == optFull.id })?.recorded == 2)
        #expect(partial.items.first(where: { $0.optionID == optFull.id })?.allocated == 6)
        #expect(partial.items.first(where: { $0.optionID == optFull.id })?.total == 8)
        #expect(partial.items.first(where: { $0.optionID == optMemo.id })?.total == 2)
        #expect(partial.remainingUnattributed == 2)
        #expect(partial.items.reduce(0) { $0 + $1.total } + partial.remainingUnattributed == partial.total)

        // Reload from disk and verify persistence
        let reloaded = makeStore(folder: folder, now: today)
        #expect(reloaded.accumulatedWork(for: taskID).optionBreakdowns == store.accumulatedWork(for: taskID).optionBreakdowns)

        // Switch goals and switch back -> allocations survive GoalWorkspace swap
        let firstGoalID = try #require(reloaded.activeGoal?.id)
        let secondGoalID = try #require(reloaded.addGoal(title: "考研", now: today))
        #expect(reloaded.activeGoal?.id == secondGoalID)
        reloaded.selectGoal(firstGoalID)
        let afterSwitch = try #require(reloaded.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterSwitch.allocatedTotal == 8)
        #expect(afterSwitch.remainingUnattributed == 2)

        // Clearing allocations resets to unattributed
        #expect(reloaded.setOptionAllocations(taskID, unit: .count, countUnit: "次",
                                              allocations: [optFull.id: 0, optMemo.id: 0], now: today))
        #expect(reloaded.data.taskOptionAllocations == nil)
        #expect(reloaded.accumulatedWork(for: taskID).optionBreakdowns.first?.remainingUnattributed == 10)
    }

    @Test func optionRenameAndRemovalReconcileCleanly() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-1))

        let optA = TaskOption(title: "八股")
        let optB = TaskOption(title: "项目")
        let optC = TaskOption(title: "算法")
        var draft = TaskDraft()
        draft.title = "复习"; draft.amount = "1"
        store.addTask(draft, now: day(-1))
        let taskID = try #require(store.tasks.first?.id)
        store.setProgress(taskID, value: 8) // unattributed on day -1

        store.advanceDay(to: today)
        var edit = TaskDraft(task: store.tasks[0])
        edit.optionsEnabled = true
        edit.options = [optA, optB, optC]
        #expect(store.updateTask(taskID, draft: edit, now: today))
        store.setProgress(taskID, value: 1, optionID: optA.id)
        #expect(store.setOptionAllocations(taskID, unit: .count, countUnit: nil,
                                           allocations: [optA.id: 5, optB.id: 3], now: today))

        // Rename optA -> keeps UUID, merges recorded + allocated under new title
        var rename = TaskDraft(task: store.tasks[0])
        rename.options[0].title = "八股精讲"
        #expect(store.updateTask(taskID, draft: rename, now: today))
        let afterRename = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterRename.items.first(where: { $0.optionID == optA.id })?.title == "八股精讲")
        #expect(afterRename.items.first(where: { $0.optionID == optA.id })?.total == 6)

        // Remove optB -> its custom allocation (3) returns to remainingUnattributed
        var remove = TaskDraft(task: store.tasks[0])
        remove.options.removeAll { $0.id == optB.id }
        #expect(store.updateTask(taskID, draft: remove, now: today))
        let afterRemove = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterRemove.allocatedTotal == 5)
        #expect(afterRemove.remainingUnattributed == 3)
        #expect(afterRemove.items.reduce(0) { $0 + $1.total } + afterRemove.remainingUnattributed == 9)
    }

    @Test func backfillDeduplicatesWithoutDoubleCountAndDeletionClamps() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-2))

        var draft = TaskDraft()
        draft.title = "刷题"; draft.amount = "2"
        store.addTask(draft, now: day(-2))
        let taskID = try #require(store.tasks.first?.id)
        store.setProgress(taskID, value: 4) // day -2 unattributed

        store.advanceDay(to: day(-1))
        store.setProgress(taskID, value: 6) // day -1 unattributed

        // Today: enable options [Hot100, 手撕]
        store.advanceDay(to: today)
        // Simulate day -2 as a legacy snapshot (options == nil, no per-option breakdown) so backfill can attach options
        let keyMinus2 = WorkspaceData.dayKey(day(-2))
        var legacyData = store.data
        legacyData.dayRecords?[keyMinus2]?.tasks[0].options = nil
        try store.restoreWorkspaceData(legacyData, now: today)

        let optA = TaskOption(title: "Hot100")
        let optB = TaskOption(title: "手撕")
        var edit = TaskDraft(task: store.tasks[0])
        edit.optionsEnabled = true; edit.options = [optA, optB]
        #expect(store.updateTask(taskID, draft: edit, now: today))

        // Allocate all 10 unattributed: 6 to A, 4 to B
        #expect(store.setOptionAllocations(taskID, unit: .count, countUnit: nil,
                                           allocations: [optA.id: 6, optB.id: 4], now: today))

        // Backfill day -2 (4) with explicit options: A=3, B=1 -> deducts from allocations so totals stay 6 and 4!
        #expect(store.supplementProgress(on: day(-2), amounts: [taskID: 4],
                                         optionAmounts: [taskID: [optA.id: 3, optB.id: 1]], now: today))
        let afterBackfill = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterBackfill.unattributedPool == 6)
        #expect(afterBackfill.items.first(where: { $0.optionID == optA.id })?.recorded == 3)
        #expect(afterBackfill.items.first(where: { $0.optionID == optA.id })?.allocated == 3)
        #expect(afterBackfill.items.first(where: { $0.optionID == optB.id })?.recorded == 1)
        #expect(afterBackfill.items.first(where: { $0.optionID == optB.id })?.allocated == 3)
        #expect(afterBackfill.remainingUnattributed == 0)

        // Delete day -1 (6 unattributed) -> pool drops to 0, allocations clamp cleanly to 0
        #expect(store.deleteLearningRecord(for: taskID, on: day(-1), now: today))
        let afterDelete = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterDelete.total == 4)
        #expect(afterDelete.unattributedPool == 0)
        #expect(afterDelete.allocatedTotal == 0)
        #expect(afterDelete.items.first(where: { $0.optionID == optA.id })?.total == 3)
        #expect(afterDelete.items.first(where: { $0.optionID == optB.id })?.total == 1)
    }

    @Test func multiUnitIsolationAndUnitConversionScaleAllocations() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-2))

        let optA = TaskOption(title: "选项A")
        let optB = TaskOption(title: "选项B")
        var draft = TaskDraft()
        draft.title = "多单位任务"; draft.amount = "1"; draft.countUnit = "个"
        store.addTask(draft, now: day(-2))
        let taskID = try #require(store.tasks.first?.id)
        store.setProgress(taskID, value: 6) // 6 个 (unattributed)

        store.advanceDay(to: day(-1))
        var switchUnit = TaskDraft(task: store.tasks[0])
        switchUnit.countUnit = "次"
        switchUnit.optionsEnabled = true; switchUnit.options = [optA, optB]
        #expect(store.updateTask(taskID, draft: switchUnit, now: day(-1)))
        store.setProgress(taskID, value: 2, optionID: optA.id) // 2 次 recorded on A

        store.advanceDay(to: today)
        // Allocate 6 个 -> A: 4, B: 2
        #expect(store.setOptionAllocations(taskID, unit: .count, countUnit: "个",
                                           allocations: [optA.id: 4, optB.id: 2], now: today))
        #expect(store.accumulatedWork(for: taskID).optionBreakdowns.count == 2)

        // Convert 6 个 -> 3 次 -> A: 4->2, B: 2->1
        let sources = store.data.workConversionSources(for: taskID, unit: .count, countUnit: "次")
        #expect(sources.count == 1)
        let conv = [TaskWorkConversionInput(source: sources[0], convertedTotal: 3)]
        #expect(store.updateTask(taskID, draft: TaskDraft(task: store.tasks[0]), workConversions: conv, now: today))

        let breakdowns = store.accumulatedWork(for: taskID).optionBreakdowns
        #expect(breakdowns.count == 1)
        let merged = try #require(breakdowns.first)
        #expect(merged.total == 5)
        #expect(merged.items.first(where: { $0.optionID == optA.id })?.recorded == 2)
        #expect(merged.items.first(where: { $0.optionID == optA.id })?.allocated == 2)
        #expect(merged.items.first(where: { $0.optionID == optB.id })?.allocated == 1)
        #expect(merged.remainingUnattributed == 0)
    }

    @Test func mergeCombineBothMergesOptionAllocationsAcrossUUIDs() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-1))

        var d1 = TaskDraft(); d1.title = "任务1"; d1.amount = "1"
        var d2 = TaskDraft(); d2.title = "任务2"; d2.amount = "1"
        store.addTask(d1, now: day(-1))
        store.addTask(d2, now: day(-1))
        let id1 = store.tasks[0].id, id2 = store.tasks[1].id
        store.setProgress(id1, value: 4)
        store.setProgress(id2, value: 3)

        store.advanceDay(to: today)
        let pOptA = TaskOption(title: "完整面试"), pOptB = TaskOption(title: "直接背诵")
        let sOptA = TaskOption(title: "完整面试"), sOptC = TaskOption(title: "复盘")
        var e1 = TaskDraft(task: store.tasks[0]); e1.optionsEnabled = true; e1.options = [pOptA, pOptB]
        var e2 = TaskDraft(task: store.tasks[1]); e2.optionsEnabled = true; e2.options = [sOptA, sOptC]
        #expect(store.updateTask(id1, draft: e1, now: today))
        #expect(store.updateTask(id2, draft: e2, now: today))
        #expect(store.setOptionAllocations(id1, unit: .count, countUnit: nil, allocations: [pOptA.id: 3, pOptB.id: 1], now: today))
        #expect(store.setOptionAllocations(id2, unit: .count, countUnit: nil, allocations: [sOptA.id: 2, sOptC.id: 1], now: today))

        var mergeDraft = TaskDraft(task: store.tasks[0])
        mergeDraft.title = "合并任务"
        mergeDraft.optionsEnabled = true
        mergeDraft.options = WorkspaceData.mergedOptions(primary: [pOptA, pOptB], secondary: [sOptA, sOptC]) ?? []
        let mergedID = try #require(store.mergeTasks(id1, with: id2, draft: mergeDraft, historySource: .combineBoth, now: today))

        let breakdown = try #require(store.accumulatedWork(for: mergedID).optionBreakdowns.first)
        #expect(breakdown.total == 7)
        #expect(breakdown.items.first(where: { $0.title == "完整面试" })?.allocated == 5)
        #expect(breakdown.items.first(where: { $0.title == "直接背诵" })?.allocated == 1)
        #expect(breakdown.items.first(where: { $0.title == "复盘" })?.allocated == 1)
        #expect(breakdown.remainingUnattributed == 0)
    }

    @Test func directConvertWorkUnitsMergesLegacyUnitAndScalesOptionAllocations() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-2))

        let optA = TaskOption(title: "AgentHub")
        let optB = TaskOption(title: "OrderFlow")
        var draft = TaskDraft(); draft.title = "项目复习"; draft.amount = "1"; draft.countUnit = "个"
        store.addTask(draft, now: day(-2))
        let taskID = try #require(store.tasks.first?.id)
        store.setProgress(taskID, value: 7) // 7 个

        store.advanceDay(to: day(-1))
        var edit = TaskDraft(task: store.tasks[0])
        edit.countUnit = "次"; edit.optionsEnabled = true; edit.options = [optA, optB]
        #expect(store.updateTask(taskID, draft: edit, now: day(-1))) // keep original units -> 7 个 · 6 次
        store.setProgress(taskID, value: 2, optionID: optA.id)
        store.setProgress(taskID, value: 6, optionID: optB.id) // A: 2, B: 4

        store.advanceDay(to: today)
        let sources = store.data.workConversionSources(for: taskID, unit: .count, countUnit: "次")
        #expect(sources.count == 1 && sources[0].total == 7)
        // Direct 1:1 merge via convertWorkUnits without re-editing task
        #expect(store.convertWorkUnits(taskID, conversions: [TaskWorkConversionInput(source: sources[0], convertedTotal: 7)], now: today))
        let breakdowns = store.accumulatedWork(for: taskID).optionBreakdowns
        #expect(breakdowns.count == 1)
        #expect(breakdowns[0].total == 13)
        #expect(breakdowns[0].items.first(where: { $0.optionID == optA.id })?.total == 2)
        #expect(breakdowns[0].items.first(where: { $0.optionID == optB.id })?.total == 4)
        #expect(breakdowns[0].remainingUnattributed == 7)
        // Second call with stale source fails cleanly
        #expect(!store.convertWorkUnits(taskID, conversions: [TaskWorkConversionInput(source: sources[0], convertedTotal: 7)], now: today))
    }

    @Test func backfillingEmptyOrAttributedDayDoesNotShrinkHistoricalAllocations() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = makeStore(folder: folder, now: day(-3))

        var draft = TaskDraft(); draft.title = "算法练习"; draft.amount = "6"; draft.countUnit = "题"
        store.addTask(draft, now: day(-3))
        let taskID = try #require(store.tasks.first?.id)
        store.setProgress(taskID, value: 30) // day -3: 30 unattributed

        // Day -2: enable options and record 6 on 复习
        store.advanceDay(to: day(-2))
        let optReview = TaskOption(title: "复习")
        let optSolve = TaskOption(title: "做题")
        var edit = TaskDraft(task: store.tasks[0])
        edit.optionsEnabled = true; edit.options = [optReview, optSolve]
        #expect(store.updateTask(taskID, draft: edit, now: day(-2)))
        store.setProgress(taskID, value: 6, optionID: optReview.id)

        // Day -1: leave empty (0 completed)
        store.advanceDay(to: day(-1))
        // Today: manually allocate all 30 historical unattributed items to 做题
        store.advanceDay(to: today)
        #expect(store.setOptionAllocations(taskID, unit: .count, countUnit: "题",
                                           allocations: [optSolve.id: 30], now: today))

        // 1. Backfill empty day -1 with 做题=6 -> manual allocation must stay 30 (remainingUnattributed == 0)
        #expect(store.supplementProgress(on: day(-1), amounts: [taskID: 6],
                                         optionAmounts: [taskID: [optSolve.id: 6]], now: today))
        let afterEmptyBackfill = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterEmptyBackfill.total == 42)
        #expect(afterEmptyBackfill.unattributedPool == 30)
        #expect(afterEmptyBackfill.allocatedTotal == 30)
        #expect(afterEmptyBackfill.remainingUnattributed == 0)
        #expect(afterEmptyBackfill.items.first(where: { $0.optionID == optSolve.id })?.total == 36)

        // 2. Switch already-attributed day -2 from 复习=6 to 做题=6 -> manual allocation still stays 30
        #expect(store.supplementProgress(on: day(-2), amounts: [taskID: 6],
                                         optionAmounts: [taskID: [optSolve.id: 6]], now: today))
        let afterSwitch = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterSwitch.allocatedTotal == 30)
        #expect(afterSwitch.remainingUnattributed == 0)
        #expect(afterSwitch.items.first(where: { $0.optionID == optSolve.id })?.total == 42)

        // 3. Mixed edit on unattributed day -3 (30 -> 36 with 做题=36): pool drops 30->0, deducts 30 cleanly
        let keyMinus3 = WorkspaceData.dayKey(day(-3))
        var legacy = store.data
        legacy.dayRecords?[keyMinus3]?.tasks[0].options = nil
        try store.restoreWorkspaceData(legacy, now: today)
        #expect(store.supplementProgress(on: day(-3), amounts: [taskID: 36],
                                         optionAmounts: [taskID: [optSolve.id: 36]], now: today))
        let afterMixed = try #require(store.accumulatedWork(for: taskID).optionBreakdowns.first)
        #expect(afterMixed.unattributedPool == 0)
        #expect(afterMixed.allocatedTotal == 0)
        #expect(afterMixed.remainingUnattributed == 0)
        #expect(afterMixed.items.first(where: { $0.optionID == optSolve.id })?.total == 48)
    }
}
