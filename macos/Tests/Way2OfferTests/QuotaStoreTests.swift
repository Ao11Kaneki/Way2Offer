import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct QuotaStoreTests {
    private func workspace() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaTests-\(UUID())", isDirectory: true)
    }
    private func tomorrow(_ date: Date) -> Date { Calendar.current.date(byAdding: .day, value: 1, to: date)! }

    @Test func emptyWorkspaceAndInputDefaults() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil)
        #expect(store.tasks.isEmpty)
        #expect(store.categories.isEmpty)
        var draft = TaskDraft()
        #expect(draft.amount == "3")
        draft.selectUnit(.minutes)
        #expect(draft.amount == "30")
        draft.title = "Focus"
        draft.amount = "0"
        #expect(!draft.isValid)
        draft.amount = "2.5"
        #expect(!draft.isValid)
        draft.amount = "30"
        #expect(draft.isValid)
    }

    @Test func categoriesAreIndependentOfCommitment() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil)
        let code = try #require(store.addCategory("Code"))
        let everyday = try #require(store.addCategory("日常"))
        var draft = TaskDraft()
        draft.title = "Algorithm"
        draft.categoryID = code
        store.addTask(draft)
        draft.title = "Java"
        draft.goalAmount = "10"
        store.addTask(draft)
        #expect(store.tasks.count == 2)
        #expect(store.baseline().count == 2)
        store.moveTask(store.tasks[0].id, to: everyday)
        #expect(store.tasks[0].categoryID == everyday)
        #expect(store.baseline().count == 2)
        store.deleteCategory(code)
        #expect(store.tasks.count == 2)
        #expect(store.tasks[1].categoryID == nil)
        #expect(store.addCategory("日常") == nil)
    }

    @Test func persistenceRestoresTasksAndLanguage() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("DailyQuota.json")
        let store = QuotaStore(storageURL: url, preferences: nil)
        var draft = TaskDraft()
        draft.title = "Custom task"
        draft.categoryID = store.addCategory("My code")
        store.addTask(draft)
        store.setProgress(store.tasks[0].id, value: 2)
        store.setLanguage(.english)
        let restored = QuotaStore(storageURL: url, preferences: nil)
        #expect(restored.data == store.data)
        #expect(restored.tasks[0].completed == 2)
        #expect(restored.language == .english)
    }

    @Test func relocationCopiesAndNeverOverwrites() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("original/DailyQuota.json")
        let store = QuotaStore(storageURL: original, preferences: nil)
        store.setLanguage(.english)
        let destination = folder.appendingPathComponent("new")
        try store.relocate(to: destination)
        #expect(FileManager.default.fileExists(atPath: original.path))
        #expect(store.storageURL == destination.appendingPathComponent("DailyQuota.json"))
        // JSON object key order can differ between encodings; compare the data.
        let decoder = JSONDecoder()
        let originalData = try decoder.decode(WorkspaceData.self, from: Data(contentsOf: original))
        let relocatedData = try decoder.decode(WorkspaceData.self, from: Data(contentsOf: store.storageURL))
        #expect(originalData == relocatedData)
        #expect(throws: (any Error).self) { try store.relocate(to: original.deletingLastPathComponent()) }
        #expect(store.storageURL == destination.appendingPathComponent("DailyQuota.json"))
    }

    @Test func corruptWorkspaceIsPreserved() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("DailyQuota.json")
        let original = Data("invalid json".utf8)
        try original.write(to: url)
        let store = QuotaStore(storageURL: url, preferences: nil)
        #expect(store.errorMessage != nil)
        store.setLanguage(.english)
        #expect(try Data(contentsOf: url) == original)
    }

    @Test func dayRolloverCarriesOnlyBaselineNotRecommendedGoal() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Required"
        store.addTask(draft, now: now)
        store.setProgress(store.tasks[0].id, value: 1)
        draft.title = "Recommended"
        draft.goalAmount = "10"
        store.addTask(draft, now: now)
        let next = tomorrow(now)
        store.advanceDay(to: next)
        #expect(store.tasks[0].carryOver == 2)
        #expect(store.tasks[0].totalTarget == 5)
        #expect(store.tasks[0].completed == 0)
        #expect(store.tasks[1].carryOver == 3)
        #expect(store.tasks[1].goalTarget == 10)
        #expect(store.tasks[1].totalGoalTarget == 13)
        let snapshot = store.data
        store.advanceDay(to: next)
        #expect(store.data == snapshot)
        store.advanceDay(to: tomorrow(next))
        #expect(store.tasks[0].carryOver == 5)
        #expect(store.tasks[0].totalTarget == 8)
    }

    @Test func activeAdvanceIsMarkedAndReducesOnlyNextDaysQuotaAndGoal() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Java"
        draft.goalAmount = "5"
        store.addTask(draft, now: now)
        let id = try #require(store.tasks.first?.id)
        store.setProgress(id, value: 8)

        #expect(store.advanceLimit(for: store.tasks[0], on: now) == 3)
        #expect(store.advanceToNextDay(id, amount: 2, now: now))
        #expect(store.advanceToNextDay(id, amount: 2, now: now) == false)
        #expect(store.data.currentLearningRecord().tasks[0].advanceSent == 2)
        #expect(store.tasks[0].totalTarget == 3)

        store.advanceDay(to: tomorrow(now))
        let task = try #require(store.tasks.first)
        #expect(task.activeAdvance == 2)
        #expect(task.totalTarget == 1)
        #expect(task.totalGoalTarget == 3)
        #expect(store.learningRecord(on: now).tasks[0].advanceSent == 2)
        let todayRecord = store.data.currentLearningRecord().tasks[0]
        #expect(todayRecord.advanceReceived == 2)
        #expect(todayRecord.totalTarget == 1)
        #expect(todayRecord.totalGoal == 3)
        #expect(store.status(on: tomorrow(now)) == .missed)

        let restored = QuotaStore(storageURL: store.storageURL, preferences: nil, now: tomorrow(now))
        #expect(restored.tasks[0].activeAdvance == 2)
        #expect(restored.data.currentLearningRecord().tasks[0].advanceReceived == 2)
    }

    @Test func advanceDoesNotReduceExistingCarryOverAndShowsFullyPrepaidTaskAsDone() {
        var task = LearningTask(title: "Algorithms", unit: .count, target: 3)
        task.carryOver = 4
        task.activeAdvance = 2
        #expect(task.totalTarget == 5)
        task.activeAdvance = 3
        #expect(task.totalTarget == 4)
        task.carryOver = 0
        #expect(task.totalTarget == 0)
        #expect(task.isDone)
        #expect(task.progress == 1)
    }

    @Test func unusedAdvanceExpiresWhenRepeatingTaskIsStopped() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Study"
        store.addTask(draft, now: now)
        let id = store.tasks[0].id
        store.setProgress(id, value: 5)
        #expect(store.advanceToNextDay(id, amount: 2, now: now))
        #expect(store.stopLearning(id, as: .paused, now: now))
        store.advanceDay(to: tomorrow(now))
        #expect(store.tasks[0].advanceCredit == nil)
        #expect(store.tasks[0].activeAdvance == nil)
        #expect(store.learningRecord(on: now).tasks[0].advanceSent == 2)
    }

    @Test func skippedLeavePreservesEarlierDebtAndRejectsOverlap() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Study"
        store.addTask(draft, now: now)
        let next = tomorrow(now)
        store.advanceDay(to: next)
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.addLeave(start: next, days: 2, reason: "Rest", carryForward: false))
        #expect(!store.addLeave(start: tomorrow(next), days: 1, reason: "Overlap", carryForward: true))
        store.advanceDay(to: tomorrow(tomorrow(next)))
        #expect(store.tasks[0].carryOver == 3)
        #expect(store.status(on: next) == .leave)
    }

    @Test func oneTimeTaskCarriesOnlyItsRemainder() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "One-time"
        draft.daily = false
        draft.date = now
        store.addTask(draft, now: now)
        store.setProgress(store.tasks[0].id, value: 1)
        store.advanceDay(to: tomorrow(now))
        #expect(store.tasks[0].totalTarget == 2)
        #expect(store.todayTasks(on: tomorrow(now)).count == 1)
        store.advanceDay(to: tomorrow(tomorrow(now)))
        #expect(store.tasks[0].totalTarget == 2)
    }

    @Test func mixedUnitsDoNotAddUpAndHistoryIsReal() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Count"
        store.addTask(draft, now: now)
        draft.title = "Time"
        draft.selectUnit(.minutes)
        store.addTask(draft, now: now)
        store.setProgress(store.tasks[0].id, value: 3)
        store.setProgress(store.tasks[1].id, value: 15)
        #expect(store.progress(on: now) == 0.75)
        store.setProgress(store.tasks[1].id, value: 30)
        #expect(store.status(on: now) == .complete)
        store.advanceDay(to: tomorrow(now))
        #expect(store.status(on: now) == .complete)
        #expect(store.data.history.count == 1)
    }
    @Test func baselineRequiredAndRecommendationOptional() {
        var draft = TaskDraft()
        draft.title = "Practice"
        #expect(draft.isValid)
        #expect(draft.validGoalTarget == nil)
        draft.amount = ""
        draft.goalAmount = "10"
        #expect(!draft.isValid)
        draft.amount = "3"
        #expect(draft.isValid)
        draft.goalAmount = "2"
        #expect(!draft.isValid)
        draft.goalAmount = "0"
        #expect(!draft.isValid)
        draft.goalAmount = "5.5"
        #expect(!draft.isValid)
        draft.goalAmount = "   "
        #expect(draft.isValid)
        draft.selectUnit(.minutes)
        #expect(draft.amount == "30")
        #expect(draft.goalAmount.isEmpty)
    }

    @Test func meetingBaselineNeverCreatesRecommendedDebt() {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let url = folder.appendingPathComponent("DailyQuota.json")
        let store = QuotaStore(storageURL: url, preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Practice"
        draft.goalAmount = "5"
        store.addTask(draft, now: now)
        #expect(store.tasks[0].target == 3)
        #expect(store.tasks[0].goalTarget == 5)
        #expect(store.tasks[0].totalGoalTarget == 5)
        store.setProgress(store.tasks[0].id, value: 3)
        #expect(store.tasks[0].isDone)
        #expect(!store.tasks[0].goalMet)
        #expect(store.status(on: now) == .complete)
        let restored = QuotaStore(storageURL: url, preferences: nil, now: now)
        #expect(restored.tasks[0].goalTarget == 5)
        store.setProgress(store.tasks[0].id, value: 5)
        #expect(store.tasks[0].goalMet)
        #expect(store.status(on: now) == .excellent)
        store.setProgress(store.tasks[0].id, value: 3)
        store.advanceDay(to: tomorrow(now))
        #expect(store.tasks[0].carryOver == 0)
        #expect(store.tasks[0].totalTarget == 3)
        #expect(store.tasks[0].totalGoalTarget == 5)
    }

    @Test func legacyWorkspaceMigratesWithoutLosingTasks() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("DailyQuota.json")
        let now = Date()
        let originalStore = QuotaStore(storageURL: url, preferences: nil, now: now)
        var draft = TaskDraft()
        draft.title = "Old task"
        originalStore.addTask(draft, now: now)
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["version"] = 1
        var tasks = try #require(json["tasks"] as? [[String: Any]])
        tasks[0]["recommended"] = true
        tasks[0].removeValue(forKey: "recommendedTarget")
        json["tasks"] = tasks
        let legacy = try JSONSerialization.data(withJSONObject: json)
        try legacy.write(to: url)
        let migrated = QuotaStore(storageURL: url, preferences: nil, now: now)
        #expect(migrated.errorMessage == nil)
        #expect(migrated.data.version == 2)
        #expect(migrated.tasks.count == 1)
        #expect(migrated.tasks[0].title == "Old task")
        #expect(migrated.tasks[0].target == 3)
        #expect(migrated.baseline(on: now).count == 1)
        let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("Way2Offer-v1-") }
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: backups[0]) == legacy)
        #expect(QuotaStore(storageURL: url, preferences: nil, now: now).data.version == 2)
    }

    @Test func inlineBackfillTrimsWhitespaceInput() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let day1 = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!
        let day2 = Calendar.current.startOfDay(for: Date())
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: day1)
        var taskDraft = TaskDraft()
        taskDraft.title = "LeetCode"
        taskDraft.amount = "5"
        store.addTask(taskDraft, now: day1)
        let taskID = try #require(store.tasks.first?.id)
        store.advanceDay(to: day2)

        var backfill = InlineBackfillDraft.load(on: day1, from: store)
        let row = try #require(backfill.record.tasks.first(where: { $0.id == taskID }))
        backfill.setTask(row, value: " 5 ")
        #expect(backfill.valid)
        #expect(backfill.save(to: store))
        #expect(store.learningRecord(on: day1).tasks.first(where: { $0.id == taskID })?.completed == 5)
    }

    @Test func setOptionProgressNoOpAndToggleCompleteUndoRestoresAttribution() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let store = QuotaStore(storageURL: folder.appendingPathComponent("DailyQuota.json"), preferences: nil, now: now)
        let optA = TaskOption(title: "刷题")
        let optB = TaskOption(title: "复盘")
        var draft = TaskDraft()
        draft.title = "算法"
        draft.amount = "3"
        draft.optionsEnabled = true
        draft.options = [optA, optB]
        store.addTask(draft, now: now)
        let taskID = try #require(store.tasks.first?.id)

        store.setOptionProgress(taskID, optionValues: [optA.id: 2, optB.id: 1])
        #expect(store.tasks[0].completed == 3)
        #expect(store.tasks[0].optionCompleted?[optA.id] == 2)
        // No-op write should keep exact state intact
        let beforeNoOp = store.data
        store.setOptionProgress(taskID, optionValues: [optA.id: 2, optB.id: 1])
        #expect(store.data == beforeNoOp)

        // Unchecking completed task posts an Undo toast; performUndo restores completed & optionCompleted
        store.toggleComplete(store.tasks[0])
        #expect(store.tasks[0].completed == 0)
        #expect(store.toast?.actionTitle != nil)
        #expect(store.performUndo())
        #expect(store.tasks[0].completed == 3)
        #expect(store.tasks[0].optionCompleted?[optA.id] == 2)
        #expect(store.tasks[0].optionCompleted?[optB.id] == 1)
    }

    @Test func linkifiedAttributedAttachesURLForHTTPS() {
        let attributed = DQLinkified.attributed("参考 https://example.com/path 复习")
        var foundURLs: [URL] = []
        for run in attributed.runs {
            if let link = run.link {
                foundURLs.append(link)
            }
        }
        #expect(foundURLs.map(\.absoluteString) == ["https://example.com/path"])
    }

}
