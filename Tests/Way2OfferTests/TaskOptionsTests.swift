import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskOptionsTests {
    @Test func legacyTaskAndOptionalOptionsRoundTrip() throws {
        let original = LearningTask(title: "Old", unit: .count, target: 1)
        var raw = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        raw.removeValue(forKey: "options"); raw.removeValue(forKey: "selectedOptionID")
        let legacy = try JSONDecoder().decode(LearningTask.self, from: JSONSerialization.data(withJSONObject: raw))
        #expect(legacy.options == nil)
        #expect(!TaskDraft(task: legacy).optionsEnabled)
        #expect(legacy.totalTarget == 1)
    }

    @Test func optionSelectionAndEditingPreserveProgressAndSurviveRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil)
        var draft = TaskDraft(); draft.title = "AI 模拟面试"
        draft.optionsEnabled = true; draft.options = [TaskOption(title: "完整面试", action: .interview), TaskOption(title: "直接背诵", action: .memorize)]
        store.addTask(draft)
        let task = try #require(store.tasks.first)
        store.setProgress(task.id, value: 1)
        #expect(store.selectTaskOption(task.id, optionID: draft.options[1].id))
        #expect(store.tasks[0].selectedOption?.action == .memorize)
        #expect(store.tasks[0].completed == 1)
        #expect(!store.selectTaskOption(task.id, optionID: UUID()))
        var edit = TaskDraft(task: store.tasks[0]); edit.title = "Renamed"
        #expect(store.updateTask(task.id, draft: edit))
        #expect(store.tasks[0].selectedOption?.id == draft.options[1].id)
        let reloaded = QuotaStore(storageURL: folder, preferences: nil)
        #expect(reloaded.tasks == store.tasks)
        // Removing the selected option selects a surviving option without changing quota.
        edit.options[1] = TaskOption(title: "Other")
        #expect(store.updateTask(task.id, draft: edit))
        #expect(store.tasks[0].selectedOption?.id == edit.options[0].id)
        edit.optionsEnabled = false
        #expect(store.updateTask(task.id, draft: edit))
        #expect(store.tasks[0].options == nil)
        #expect(store.tasks[0].selectedOptionID == nil)
        #expect(store.tasks[0].completed == 1)
    }

    @Test func optionsValidateNamesCountsAndCanBeDisabled() {
        var draft = TaskDraft(); draft.title = "Task"; draft.optionsEnabled = true
        #expect(!draft.isValid)
        draft.options[0].title = "First"
        #expect(!draft.isValid)
        draft.options[1].title = "Second"
        #expect(draft.isValid)
        draft.options[1].title = "  first  "
        #expect(!draft.isValid)
        draft.options[1].title = "\n"
        #expect(!draft.isValid)
        draft.options = [TaskOption(title: String(repeating: "x", count: 31)), TaskOption(title: "Second")]
        #expect(!draft.isValid)
        draft.options = [TaskOption(title: "Only")]
        #expect(!draft.isValid)
        draft.optionsEnabled = false
        #expect(draft.isValid)
    }

    @Test func eightOptionsAreValidAndCanBeSelected() throws {
        var draft = TaskDraft(); draft.title = "Task"; draft.optionsEnabled = true
        draft.options = (1...8).map { TaskOption(title: "选择 \($0)") }
        #expect(draft.optionsAreValid)
        #expect(draft.normalizedOptions?.count == 8)
        draft.options.append(TaskOption(title: "Too many"))
        #expect(!draft.optionsAreValid)
    }

    @Test func actionRoutingDoesNotCompleteTaskAndCanBeConsumed() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil)
        let original = store.data
        store.requestInterviewEntry(.memorize)
        #expect(store.route == .interview)
        #expect(store.interviewEntryRequest?.action == .memorize)
        #expect(store.data == original)
        let id = store.interviewEntryRequest!.id
        store.consumeInterviewEntry(UUID())
        #expect(store.interviewEntryRequest?.id == id)
        store.consumeInterviewEntry(id)
        #expect(store.interviewEntryRequest == nil)
    }

    @Test func perOptionProgressSettlementAndAccumulatedBreakdown() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let today = Calendar.current.startOfDay(for: Date())
        let store = QuotaStore(storageURL: folder, preferences: nil, now: today)

        let nexus = TaskOption(title: "NexusAI")
        let quotaHub = TaskOption(title: "QuotaHub")
        var draft = TaskDraft()
        draft.title = "项目全景文档学习"
        draft.amount = "2"
        draft.optionsEnabled = true
        draft.options = [nexus, quotaHub]
        store.addTask(draft, now: today)

        let task = try #require(store.tasks.first)
        // Complete 1 unit under NexusAI
        store.incrementProgress(task.id)
        #expect(store.tasks[0].completed == 1)
        #expect(store.tasks[0].completed(for: nexus.id) == 1)
        #expect(store.tasks[0].completed(for: quotaHub.id) == 0)

        // Switch to QuotaHub and complete 1 unit
        #expect(store.selectTaskOption(task.id, optionID: quotaHub.id))
        store.incrementProgress(task.id)
        #expect(store.tasks[0].completed == 2)
        #expect(store.tasks[0].isDone)
        #expect(store.tasks[0].completed(for: nexus.id) == 1)
        #expect(store.tasks[0].completed(for: quotaHub.id) == 1)
        #expect(store.tasks[0].activeOptionProgress == [
            TaskOptionProgress(id: nexus.id, title: "NexusAI", completed: 1),
            TaskOptionProgress(id: quotaHub.id, title: "QuotaHub", completed: 1)
        ])

        // Advance day and verify daily history and accumulated work keep the breakdown
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today)!
        store.advanceDay(to: tomorrow)
        #expect(store.tasks[0].completed == 0)
        #expect(store.tasks[0].optionCompleted == nil)

        let yesterdayRecord = store.learningRecord(on: today)
        let row = try #require(yesterdayRecord.tasks.first)
        #expect(row.completed == 2)
        #expect(row.optionProgress == [
            TaskOptionProgress(id: nexus.id, title: "NexusAI", completed: 1),
            TaskOptionProgress(id: quotaHub.id, title: "QuotaHub", completed: 1)
        ])

        // Add 1 more under QuotaHub on tomorrow
        store.incrementProgress(task.id)
        let work = store.accumulatedWork(for: task.id)
        #expect(work.optionTotals.map { "\($0.title):\($0.total)" } == ["QuotaHub:2", "NexusAI:1"])
    }
}
