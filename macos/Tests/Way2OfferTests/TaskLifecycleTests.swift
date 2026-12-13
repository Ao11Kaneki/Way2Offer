import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskLifecycleTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaLifecycle-\(UUID())")
    }
    private func next(_ date: Date, days: Int = 1) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date)!
    }
    private func add(_ title: String, to store: QuotaStore, now: Date) -> UUID {
        var draft = TaskDraft(); draft.title = title
        store.addTask(draft, now: now)
        return store.tasks.last!.id
    }

    @Test func orderingSurvivesReloadAndDoesNotMoveHiddenTasks() {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let a = add("A", to: store, now: now)
        let hidden = add("Hidden", to: store, now: now)
        let b = add("B", to: store, now: now)
        let c = add("C", to: store, now: now)
        store.setProgress(a, value: 2)
        #expect(store.reorderTasks([c, a, b]))
        #expect(store.tasks.map(\.id) == [c, hidden, a, b])
        #expect(store.tasks.first(where: { $0.id == a })?.completed == 2)
        let restored = QuotaStore(storageURL: folder, preferences: nil, now: now)
        #expect(restored.tasks == store.tasks)
        #expect(!store.reorderTasks([a, a]))
        #expect(!store.reorderTasks([UUID()]))
    }

    @Test func pausedTasksFreezeAndResumeWithoutAccumulatingPauseDays() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let id = add("Study", to: store, now: now)
        store.advanceDay(to: next(now))
        store.setProgress(id, value: 2)
        let frozen = store.tasks[0]
        #expect(store.stopLearning(id, as: .paused, now: next(now)))
        store.advanceDay(to: next(now, days: 6))
        #expect(store.todayTasks(on: next(now, days: 6)).isEmpty)
        #expect(store.tasks[0].completed == frozen.completed)
        #expect(store.tasks[0].carryOver == frozen.carryOver)
        #expect(store.tasks[0].activeTarget == frozen.activeTarget)
        store.setProgress(id, value: 99)
        #expect(store.tasks[0].completed == 2)
        let snapshot = try JSONDecoder().decode(WorkspaceData.self, from: JSONEncoder().encode(store.data))
        #expect(snapshot.tasks[0].learningState == .paused)
        #expect(store.resumeLearning(id, now: next(now, days: 6)))
        #expect(store.tasks[0].carryOver == 4)
        #expect(store.tasks[0].totalTarget == 7)
        #expect(store.tasks[0].completed == 0)
        #expect(store.taskLifecycleRecords.map(\.action) == [.paused, .resumed])
        #expect(store.taskLifecycleRecords[0].completed == 2)
    }

    @Test func sameDayResumePreservesProgressAndStopsAreIdempotent() {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let id = add("Study", to: store, now: now)
        store.setProgress(id, value: 1)
        #expect(store.stopLearning(id, as: .paused, now: now))
        #expect(!store.stopLearning(id, as: .finished, now: now))
        #expect(store.taskLifecycleRecords.count == 1)
        #expect(store.resumeLearning(id, now: now))
        #expect(store.tasks[0].completed == 1)
        #expect(store.tasks[0].totalTarget == 3)
        #expect(!store.resumeLearning(id, now: now))
    }

    @Test func finishedTasksLeaveDailyQuotaAndRecordsSurviveDeletion() {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let finished = add("Finished course", to: store, now: now)
        let active = add("Active", to: store, now: now)
        store.setProgress(active, value: 3)
        #expect(store.stopLearning(finished, as: .finished, now: now))
        #expect(store.progress(on: now) == 1)
        #expect(store.todayTasks(on: now).map(\.id) == [active])
        #expect(!store.resumeLearning(active, now: now))
        #expect(!store.reorderTasks([finished, active]))
        store.advanceDay(to: next(now, days: 3))
        #expect(store.tasks.first(where: { $0.id == finished })?.carryOver == 0)
        #expect(store.status(on: now) == .complete)
        store.deleteTask(finished)
        #expect(store.taskLifecycleRecords[0].title == "Finished course")
        let restored = QuotaStore(storageURL: folder, preferences: nil, now: next(now, days: 3))
        #expect(restored.taskLifecycleRecords == store.taskLifecycleRecords)
    }

    @Test func legacyTasksDefaultToActiveAndSingleDateTasksCannotStop() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        let id = add("Legacy", to: store, now: now)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.data)) as? [String: Any])
        object.removeValue(forKey: "taskLifecycleRecords")
        var tasks = try #require(object["tasks"] as? [[String: Any]])
        tasks[0].removeValue(forKey: "learningState")
        tasks[0].removeValue(forKey: "stateChangedAt")
        object["tasks"] = tasks
        let legacy = try JSONDecoder().decode(WorkspaceData.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.tasks[0].isLearningActive)
        #expect(legacy.taskLifecycleRecords == nil)
        var edit = TaskDraft(task: store.tasks[0]); edit.daily = false
        #expect(store.updateTask(id, draft: edit, now: now))
        #expect(!store.stopLearning(id, as: .finished, now: now))
    }
}
