import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskCountUnitTests {
    @Test func customUnitSurvivesEditingHistoryAndWidgetSnapshot() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaUnit-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft(); draft.title = "算法"; draft.countUnit = "  道  "
        store.addTask(draft, now: now)
        let id = try #require(store.tasks.first?.id)
        store.setProgress(id, value: 1)
        #expect(store.unitLabel(.count, countUnit: store.tasks[0].countUnit) == "道")
        var edit = TaskDraft(task: store.tasks[0]); edit.countUnit = "题"
        #expect(store.updateTask(id, draft: edit, now: now))
        #expect(store.tasks[0].completed == 1)
        #expect(store.tasks[0].totalTarget == 3)
        #expect(store.stopLearning(id, as: .paused, now: now))
        #expect(store.taskLifecycleRecords[0].countUnit == "题")
        let restored = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        #expect(restored.data == store.data)
        #expect(restored.tasks[0].countUnit == "题")
        #expect(restored.taskLifecycleRecords[0].countUnit == "题")
        try WidgetGoalCatalog(workspace: store.data, now: now).write(to: folder.appendingPathComponent("Widgets"))
        let catalog = try WidgetGoalCatalog.load(from: folder.appendingPathComponent("Widgets"))
        let todayRecord = try #require(catalog.goal(id: store.activeGoal?.id)?.workspace.dayRecords?[WorkspaceData.dayKey(now)])
        #expect(todayRecord.tasks.first?.countUnit == "题")
    }

    @Test func defaultsFollowLanguageAndTimeNeverUsesCountUnit() {
        #expect(TaskUnit.count.label(language: .chinese) == "个")
        #expect(TaskUnit.count.label(language: .english, countUnit: "  ") == "items")
        #expect(TaskUnit.count.label(language: .english, countUnit: "道") == "道")
        #expect(TaskUnit.minutes.label(language: .english, countUnit: "道") == "min")
        var draft = TaskDraft(); draft.title = "Study"
        #expect(draft.normalizedCountUnit == nil)
        draft.countUnit = String(repeating: "道", count: 13)
        #expect(!draft.isValid)
        draft.countUnit = "道\n节"
        #expect(!draft.isValid)
        draft.selectUnit(.minutes)
        #expect(draft.isValid)
        #expect(draft.normalizedCountUnit == nil)
    }

    @Test func oldWorkspacesAndLifecycleRecordsDecodeWithoutCustomUnit() throws {
        let task = LearningTask(title: "Legacy", unit: .count, target: 3)
        let restored = try JSONDecoder().decode(LearningTask.self, from: JSONEncoder().encode(task))
        #expect(restored.countUnit == nil)
        let record = TaskLifecycleRecord(task: task, action: .paused, date: Date())
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        json.removeValue(forKey: "countUnit")
        let restoredRecord = try JSONDecoder().decode(TaskLifecycleRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restoredRecord.countUnit == nil)
        #expect(restoredRecord.completed == record.completed)
    }
}
