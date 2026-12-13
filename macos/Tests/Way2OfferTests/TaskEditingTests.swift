import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskEditingTests {
    private func workspace() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaEdit-\(UUID())", isDirectory: true)
    }
    @Test func editPreservesIdentityProgressDebtAndHistory() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let next = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let url = folder.appendingPathComponent("DailyQuota.json")
        let store = QuotaStore(storageURL: url, preferences: nil, now: now)
        var draft = TaskDraft(); draft.title = "Before"; draft.goalAmount = "5"
        store.addTask(draft, now: now)
        store.setProgress(store.tasks[0].id, value: 1)
        #expect(store.saveNote(for: store.tasks[0].id, content: "First day", on: now, now: now))
        store.advanceDay(to: next)
        store.setProgress(store.tasks[0].id, value: 1)
        let original = store.tasks[0]
        #expect(store.saveNote(for: original.id, content: "Second day", on: next, now: next))
        let notes = store.taskNotes
        let history = store.data.history
        let dayRecords = store.data.dayRecords
        var edit = TaskDraft(task: original)
        edit.title = "After"; edit.amount = "4"; edit.goalAmount = "7"
        edit.categoryID = store.addCategory("Code")
        #expect(store.updateTask(original.id, draft: edit, now: next))
        let updated = store.tasks[0]
        #expect(store.tasks.count == 1)
        #expect(updated.id == original.id)
        #expect(updated.createdAt == original.createdAt)
        #expect(updated.completed == 1)
        #expect(updated.carryOver == 2)
        #expect(updated.totalTarget == 6)
        #expect(updated.totalGoalTarget == 9)
        #expect(updated.title == "After")
        #expect(updated.categoryID == edit.categoryID)
        #expect(store.data.history == history)
        #expect(store.data.dayRecords == dayRecords)
        #expect(store.taskNotes == notes)
        #expect(QuotaStore(storageURL: url, preferences: nil, now: next).data == store.data)
    }
    @Test func editPastOneTimeTaskDoesNotGenerateAnotherBaseline() {
        let folder = workspace(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(); let next = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft(); draft.title = "Once"; draft.daily = false; draft.date = now
        store.addTask(draft, now: now)
        store.advanceDay(to: next)
        let id = store.tasks[0].id
        var edit = TaskDraft(task: store.tasks[0]); edit.title = "Renamed"; edit.amount = "8"
        #expect(store.updateTask(id, draft: edit, now: next))
        #expect(store.tasks[0].activeTarget == 0)
        #expect(store.tasks[0].totalTarget == 3)
    }
    @Test func invalidEditAndUnitChangeWithProgressAreRejected() {
        let folder = workspace(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil)
        var draft = TaskDraft(); draft.title = "Study"; store.addTask(draft)
        let id = store.tasks[0].id
        store.setProgress(id, value: 1)
        let original = store.tasks[0]
        var edit = TaskDraft(task: original); edit.goalAmount = "2"
        #expect(!store.updateTask(id, draft: edit))
        #expect(store.tasks[0] == original)
        edit.selectUnit(.minutes)
        #expect(!store.updateTask(id, draft: edit))
        #expect(store.tasks[0] == original)
        store.setProgress(id, value: 0)
        #expect(store.updateTask(id, draft: edit))
        #expect(store.tasks[0].unit == .minutes)
        #expect(store.tasks[0].totalTarget == 30)
    }
    @Test func reschedulingChangesTodayAvailabilityAndKeepsProgress() {
        let folder = workspace(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(); let next = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft(); draft.title = "Study"; store.addTask(draft, now: now)
        let id = store.tasks[0].id
        var edit = TaskDraft(task: store.tasks[0]); edit.daily = false; edit.date = next
        #expect(store.updateTask(id, draft: edit, now: now))
        #expect(store.todayTasks(on: now).isEmpty)
        #expect(store.tasks[0].activeTarget == 0)
        edit.daily = true
        #expect(store.updateTask(id, draft: edit, now: now))
        #expect(store.todayTasks(on: now).count == 1)
        #expect(store.tasks[0].activeTarget == 3)
    }

    @Test func reschedulingKeepsRecordedWorkOnItsOriginalDay() {
        let folder = workspace(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(); let next = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft(); draft.title = "Study"
        store.addTask(draft, now: now)
        let id = store.tasks[0].id
        store.setProgress(id, value: 2)
        #expect(store.saveNote(for: id, content: "First day", on: now, now: now))
        let originalWork = store.accumulatedWork(for: id)
        var edit = TaskDraft(task: store.tasks[0])
        edit.daily = false; edit.date = next
        #expect(store.updateTask(id, draft: edit, now: now))
        #expect(store.todayTasks(on: now).isEmpty)
        #expect(store.accumulatedWork(for: id) == originalWork)
        store.advanceDay(to: next)
        #expect(store.todayTasks(on: next).map(\.id) == [id])
        #expect(store.tasks[0].completed == 0)
        #expect(store.accumulatedWork(for: id) == originalWork)
        #expect(store.note(for: id, on: now)?.content == "First day")
    }
}
