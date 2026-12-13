import Foundation
import Testing
@testable import Way2Offer

private final class LeaveRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    var fails = false
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        workspace = data
    }
}

@MainActor
private final class LeavePublisher: WidgetPublishing {
    var snapshots: [WorkspaceData] = []
    func publish(_ workspace: WorkspaceData) throws { snapshots.append(workspace) }
}

@MainActor
struct LeaveWorkflowTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 10))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }
    private func makeStore(_ repository: LeaveRepository = LeaveRepository(), publisher: LeavePublisher = LeavePublisher()) -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-leave-workflow"), preferences: nil, now: start,
                   repository: repository, widgetPublisher: publisher)
    }
    private func add(to store: QuotaStore) -> UUID {
        var draft = TaskDraft(); draft.title = "Java"; draft.amount = "10"; draft.goalAmount = "12"
        store.addTask(draft, now: start)
        return store.tasks[0].id
    }

    @Test(arguments: [true, false])
    func partialWorkBeforeAndAfterLeaveKeepsProgressAndNotes(carry: Bool) throws {
        let repository = LeaveRepository(), publisher = LeavePublisher()
        let store = makeStore(repository, publisher: publisher); let id = add(to: store)
        store.setProgress(id, value: 4)
        #expect(store.saveNote(for: id, content: "第4节", on: start, now: start))
        #expect(store.addLeave(start: start, days: 1, reason: "临时有事", carryForward: carry))
        #expect(store.tasks[0].completed == 4)
        #expect(store.todayTasks(on: start).map(\.id) == [id])
        store.setProgress(id, value: 6)
        #expect(store.saveNote(for: id, content: "第6节", on: start, now: start))
        #expect(store.tasks[0].completed == 6)
        #expect(store.status(on: start) == .leave)
        #expect(publisher.snapshots.last?.tasks[0].completed == 6)
        store.advanceDay(to: day(1))
        let record = store.learningRecord(on: start)
        #expect(record.onLeave)
        #expect(record.tasks[0].completed == 6)
        #expect(store.note(for: id, on: start)?.content == "第6节")
        #expect(store.tasks[0].carryOver == (carry ? 4 : 0))
        #expect(store.tasks[0].completed == 0)
        let restored = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-leave-workflow"), preferences: nil,
                                  now: day(1), repository: repository, widgetPublisher: LeavePublisher())
        #expect(restored.data == store.data)
        #expect(try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data)) == store.data)
    }

    @Test(arguments: [true, false])
    func leaveFirstThenFinishAndCancelRestoresAchievement(carry: Bool) {
        let publisher = LeavePublisher()
        let store = makeStore(publisher: publisher); let id = add(to: store)
        #expect(store.addLeave(start: start, days: 1, reason: "休息", carryForward: carry))
        store.toggleComplete(store.tasks[0])
        #expect(store.tasks[0].completed == 10)
        store.setProgress(id, value: 12)
        #expect(store.status(on: start) == .leave)
        #expect(store.cancelLeave(on: start))
        #expect(store.status(on: start) == .excellent)
        #expect(store.tasks[0].completed == 12)
        #expect(publisher.snapshots.last?.status(on: start) == .excellent)
        #expect(publisher.snapshots.last?.leaves.isEmpty == true)
        store.advanceDay(to: day(1))
        #expect(store.status(on: start) == .excellent)
        #expect(store.tasks[0].carryOver == 0)
    }

    @Test(arguments: [true, false])
    func cancellingPartialDayRestoresOnlyUnfinishedQuota(carry: Bool) {
        let store = makeStore(); let id = add(to: store)
        #expect(store.addLeave(start: start, days: 1, reason: "临时有事", carryForward: carry))
        store.setProgress(id, value: 4)
        #expect(store.saveNote(for: id, content: "进度保留", on: start, now: start))
        #expect(store.cancelLeave(on: start))
        #expect(store.status(on: start) == .missed)
        #expect(store.tasks[0].completed == 4)
        #expect(store.note(for: id, on: start)?.content == "进度保留")
        store.advanceDay(to: day(1))
        #expect(store.tasks[0].carryOver == 6)
        #expect(!store.learningRecord(on: start).onLeave)
    }

    @Test func skippedLeavePartialWorkPaysDownOldDebtOnly() {
        let store = makeStore(); let id = add(to: store)
        store.advanceDay(to: day(1))
        #expect(store.tasks[0].carryOver == 10)
        #expect(store.addLeave(start: day(1), days: 1, reason: "有事", carryForward: false))
        store.setProgress(id, value: 4)
        store.advanceDay(to: day(2))
        #expect(store.tasks[0].carryOver == 6)
        #expect(store.learningRecord(on: day(1)).tasks[0].completed == 4)
    }

    @Test func cancellingMiddleDaySplitsIntervalAndAllowsNewLeave() {
        let store = makeStore()
        #expect(store.addLeave(start: start, days: 5, reason: "出行", carryForward: false))
        let originalID = store.data.leaves[0].id
        #expect(store.cancelLeave(on: day(2)))
        #expect(store.data.leaves.count == 2)
        #expect(store.data.leaves[0].id == originalID)
        #expect(Set(store.data.leaves.map(\.id)).count == 2)
        #expect(store.data.leaves.map(\.days) == [2, 2])
        #expect(store.leave(on: day(1))?.reason == "出行")
        #expect(store.leave(on: day(2)) == nil)
        #expect(store.leave(on: day(3))?.carryForward == false)
        #expect(store.addLeave(start: day(2), days: 1, reason: "新安排", carryForward: true))
        #expect(!store.addLeave(start: day(1), days: 3, reason: "重叠", carryForward: true))
        #expect(store.cancelLeave(on: start))
        #expect(store.leave(on: start) == nil)
        #expect(store.leave(on: day(1)) != nil)
        #expect(store.cancelLeave(on: day(4)))
        #expect(store.leave(on: day(3)) != nil)
        #expect(store.leave(on: day(4)) == nil)
    }

    @Test func endingRemainingLeaveKeepsElapsedDaysAndTodayWork() {
        let store = makeStore(); let id = add(to: store)
        #expect(store.addLeave(start: start, days: 5, reason: "出行", carryForward: false))
        let leaveID = store.data.leaves[0].id
        store.advanceDay(to: day(2)); store.setProgress(id, value: 4)
        let yesterday = store.learningRecord(on: day(1))
        #expect(store.cancelRemainingLeave(leaveID, now: day(2)))
        #expect(store.data.leaves[0].days == 2)
        #expect(store.learningRecord(on: day(1)) == yesterday)
        #expect(store.status(on: day(1)) == .leave)
        #expect(store.leave(on: day(2)) == nil)
        #expect(store.leave(on: day(4)) == nil)
        #expect(store.tasks[0].completed == 4)
        store.advanceDay(to: day(3))
        #expect(store.tasks[0].carryOver == 6)
        #expect(!store.cancelRemainingLeave(leaveID, now: day(3)))
    }

    @Test func cancellingSettledSkippedDayRecalculatesDebtAndRetainsNotes() {
        let store = makeStore(); let id = add(to: store)
        #expect(store.addLeave(start: start, days: 1, reason: "有事", carryForward: false))
        store.setProgress(id, value: 4)
        #expect(store.saveNote(for: id, content: "第4节", on: start, now: start))
        store.advanceDay(to: day(1)); store.setProgress(id, value: 10)
        store.advanceDay(to: day(2)); store.setProgress(id, value: 2)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.cancelLeave(on: start))
        #expect(store.status(on: start) == .missed)
        #expect(store.status(on: day(1)) == .missed)
        #expect(store.tasks[0].carryOver == 6)
        #expect(store.tasks[0].completed == 2)
        #expect(store.note(for: id, on: start)?.content == "第4节")
        #expect(store.learningRecord(on: start).tasks[0].completed == 4)
    }

    @Test func failedChangesRollbackAndNeverPublish() {
        let repository = LeaveRepository(), publisher = LeavePublisher()
        let store = makeStore(repository, publisher: publisher); let id = add(to: store)
        store.setProgress(id, value: 4)
        let original = store.data, originalCount = publisher.snapshots.count
        repository.fails = true
        #expect(!store.addLeave(start: start, days: 2, reason: "有事", carryForward: true))
        #expect(store.data == original)
        #expect(publisher.snapshots.count == originalCount)
        repository.fails = false
        #expect(store.addLeave(start: start, days: 2, reason: "有事", carryForward: true))
        let onLeave = store.data, leaveCount = publisher.snapshots.count, leaveID = store.data.leaves[0].id
        repository.fails = true
        #expect(!store.cancelLeave(on: start))
        #expect(store.data == onLeave)
        #expect(!store.cancelRemainingLeave(leaveID, now: start))
        #expect(store.data == onLeave)
        #expect(repository.workspace == onLeave)
        #expect(publisher.snapshots.count == leaveCount)
        repository.fails = false
        #expect(!store.cancelLeave(on: day(4)))
        #expect(publisher.snapshots.count == leaveCount)
    }

    @Test(arguments: [true, false])
    func yesterdayLeaveRepairsDebtAndSurvivesReload(carry: Bool) {
        let repository = LeaveRepository(), publisher = LeavePublisher()
        let store = makeStore(repository, publisher: publisher); let id = add(to: store)
        store.setProgress(id, value: 4)
        #expect(store.saveNote(for: id, content: "昨天学到第4节", on: start, now: start))
        store.advanceDay(to: day(1)); store.setProgress(id, value: 2)
        let count = publisher.snapshots.count
        let afternoon = Calendar.current.date(byAdding: .hour, value: 15, to: start)!
        #expect(store.addLeave(start: afternoon, days: 1, reason: " 昨天忘记请假 ", carryForward: carry))
        #expect(store.data.leaves[0].start == start)
        #expect(store.leave(on: start)?.reason == "昨天忘记请假")
        #expect(store.learningRecord(on: start).onLeave)
        #expect(store.learningRecord(on: start).skipFreshQuota == !carry)
        #expect(store.data.history[WorkspaceData.dayKey(start)] == .leave)
        #expect(store.tasks[0].carryOver == (carry ? 6 : 0))
        #expect(store.tasks[0].completed == 2)
        #expect(store.learningRecord(on: start).tasks[0].completed == 4)
        #expect(store.note(for: id, on: start)?.content == "昨天学到第4节")
        #expect(store.data.learningSummary(period: .month, containing: start).leave == 1)
        #expect(publisher.snapshots.count == count + 1)
        #expect(publisher.snapshots.last == store.data)
        #expect(repository.workspace == store.data)
        let restored = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-leave-workflow"), preferences: nil,
                                  now: day(1), repository: repository, widgetPublisher: LeavePublisher())
        #expect(restored.data == store.data)
        #expect(restored.cancelLeave(on: start))
        #expect(restored.tasks[0].carryOver == 6)
        #expect(restored.tasks[0].completed == 2)
        #expect(restored.status(on: start) == .missed)
    }

    @Test func arbitraryPastLeaveUpdatesDependentDayStatusAndBackfill() {
        let store = makeStore(); let id = add(to: store)
        store.advanceDay(to: day(1)); store.setProgress(id, value: 10)
        store.advanceDay(to: day(2)); store.setProgress(id, value: 2)
        #expect(store.status(on: day(1)) == .missed)
        #expect(store.addLeave(start: start, days: 1, reason: "补请假", carryForward: false))
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.learningRecord(on: day(1)).tasks[0].completed == 10)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].completed == 2)
        #expect(store.supplementProgress(on: start, amounts: [id: 4], now: day(2)))
        #expect(store.learningRecord(on: start).onLeave)
        #expect(store.learningRecord(on: start).skipFreshQuota)
        #expect(store.status(on: start) == .leave)
        #expect(store.tasks[0].carryOver == 0)
    }

    @Test(arguments: [true, false])
    func backdatedIntervalSpansTodayAndFutureAndPreservesOlderDebt(carry: Bool) {
        let store = makeStore(); let id = add(to: store)
        store.advanceDay(to: day(3)); store.setProgress(id, value: 2)
        #expect(store.tasks[0].carryOver == 30)
        #expect(store.addLeave(start: day(1), days: 4, reason: "连续休息", carryForward: carry))
        #expect(store.data.leaves.count == 1)
        #expect(store.status(on: start) == .missed)
        #expect(store.tasks[0].carryOver == (carry ? 30 : 10))
        #expect(store.tasks[0].completed == 2)
        for offset in 1...4 { #expect(store.status(on: day(offset)) == .leave) }
        #expect(store.leave(on: day(5)) == nil)
        store.advanceDay(to: day(5))
        #expect(store.tasks[0].carryOver == (carry ? 48 : 8))
        for offset in 1...4 {
            #expect(store.learningRecord(on: day(offset)).onLeave)
            #expect(store.learningRecord(on: day(offset)).skipFreshQuota == !carry)
        }
        #expect(store.cancelLeave(on: day(2)))
        #expect(store.data.leaves.map(\.days) == [1, 2])
        #expect(store.tasks[0].carryOver == (carry ? 48 : 18))
    }

    @Test func backdatedLeaveUsesOriginalQuotaAfterTaskEdit() {
        let store = makeStore(); let id = add(to: store)
        store.advanceDay(to: day(1))
        var edit = TaskDraft(task: store.tasks[0]); edit.amount = "20"; edit.goalAmount = "24"
        #expect(store.updateTask(id, draft: edit, now: day(1)))
        #expect(store.addLeave(start: start, days: 1, reason: "补请假", carryForward: false))
        #expect(store.learningRecord(on: start).tasks[0].baseline == 10)
        #expect(store.learningRecord(on: start).tasks[0].goal == 12)
        #expect(store.tasks[0].target == 20)
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.cancelLeave(on: start))
        #expect(store.tasks[0].carryOver == 10)
        #expect(store.tasks[0].totalTarget == 30)
    }

    @Test func legacyDatesKeepOriginalStatusAndDoNotGuessDebt() {
        var workspace = WorkspaceData(); workspace.currentDay = day(2)
        let oldKey = WorkspaceData.dayKey(start), inferredKey = WorkspaceData.dayKey(day(1))
        workspace.history = [oldKey: .excellent, inferredKey: .missed]
        workspace.tasks = [LearningTask(title: "旧任务", unit: .count, target: 10, createdAt: start,
                                        completed: 2, carryOver: 17)]
        var inferred = workspace.learningRecord(on: day(1))
        inferred.originalStatus = nil
        workspace.dayRecords = [inferredKey: inferred]
        let repository = LeaveRepository(); repository.workspace = workspace
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-leave-workflow"), preferences: nil,
                               now: day(2), repository: repository, widgetPublisher: LeavePublisher())
        #expect(store.addLeave(start: start, days: 2, reason: "补请假", carryForward: false))
        #expect(store.data.dayRecords?[oldKey] == nil)
        #expect(store.status(on: start) == .leave)
        #expect(store.learningRecord(on: day(1)).onLeave)
        #expect(store.tasks[0].carryOver == 17)
        #expect(store.tasks[0].completed == 2)
        #expect(store.cancelLeave(on: start))
        #expect(store.status(on: start) == .excellent)
        #expect(store.cancelLeave(on: day(1)))
        #expect(store.status(on: day(1)) == .missed)
        #expect(store.tasks[0].carryOver == 17)
    }

    @Test func backdatedLeaveStopsDebtRepairAtMissingSnapshot() {
        let repository = LeaveRepository()
        let originalStore = makeStore(repository); _ = add(to: originalStore)
        originalStore.advanceDay(to: day(3))
        repository.workspace?.dayRecords?.removeValue(forKey: WorkspaceData.dayKey(day(1)))
        let store = QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/unused-leave-workflow"), preferences: nil,
                               now: day(3), repository: repository, widgetPublisher: LeavePublisher())
        #expect(store.addLeave(start: start, days: 1, reason: "补请假", carryForward: false))
        #expect(store.status(on: start) == .leave)
        #expect(store.tasks[0].carryOver == 30)
        #expect(store.learningRecord(on: day(2)).tasks[0].carryOver == 20)
    }

    @Test func backdatedLeaveFailureAndOverlapNeverPartiallyApply() {
        let repository = LeaveRepository(), publisher = LeavePublisher()
        let store = makeStore(repository, publisher: publisher); _ = add(to: store)
        store.advanceDay(to: day(3))
        let original = store.data, count = publisher.snapshots.count
        repository.fails = true
        #expect(!store.addLeave(start: start, days: 2, reason: "补请假", carryForward: false))
        #expect(store.data == original)
        #expect(repository.workspace == original)
        #expect(publisher.snapshots.count == count)
        repository.fails = false
        #expect(store.addLeave(start: day(1), days: 1, reason: "补请假", carryForward: false))
        let saved = store.data, savedCount = publisher.snapshots.count
        #expect(!store.addLeave(start: start, days: 3, reason: "包含已有请假", carryForward: false))
        #expect(!store.addLeave(start: day(1), days: 1, reason: "重复请假", carryForward: true))
        #expect(store.data == saved)
        #expect(publisher.snapshots.count == savedCount)
        #expect(store.addLeave(start: start, days: 1, reason: "相邻日期", carryForward: false))
        #expect(store.tasks[0].carryOver == 10)
    }
}
