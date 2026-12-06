import Foundation
import Testing
@testable import Way2Offer

struct DayAchievementTests {
    @Test func excellenceRequiresAllBaselinesAndRoundedDownHalfOfTasksAtGoal() {
        let now = Date()
        var data = WorkspaceData(); data.currentDay = Calendar.current.startOfDay(for: now)
        data.tasks = [LearningTask(title: "A", unit: .count, target: 2, goalTarget: 4, completed: 3),
                      LearningTask(title: "B", unit: .minutes, target: 30, goalTarget: 40, completed: 39),
                      LearningTask(title: "C", unit: .count, target: 3, completed: 3)]
        #expect(data.status(on: now) == .complete)
        data.tasks[1].completed = 40
        #expect(data.status(on: now) == .excellent)
        data.tasks[2].completed = 2
        #expect(data.status(on: now) == .missed)
        data.tasks[2].completed = 3
        data.advanceDay(to: Calendar.current.date(byAdding: .day, value: 1, to: now)!)
        #expect(data.history[WorkspaceData.dayKey(now)] == .excellent)
    }

    @Test(arguments: 1...10) func thresholdUsesAllTasksAndRoundsOddCountsDown(count: Int) {
        let day = Calendar.current.startOfDay(for: Date())
        let threshold = max(1, count / 2)
        var tasks = (0..<count).map { index in
            LearningTask(title: String(index), unit: index.isMultiple(of: 2) ? .count : .minutes,
                         target: 3, goalTarget: 5, createdAt: day, completed: 3)
        }
        func record(_ tasks: [LearningTask]) -> DayLearningRecord {
            DayLearningRecord(date: day, tasks: tasks.map(DayTaskRecord.init(task:)),
                              onLeave: false, skipFreshQuota: false)
        }
        #expect(record(tasks).status == .complete)
        for index in 0..<threshold { tasks[index].completed = 5 }
        #expect(record(tasks).status == .excellent)
        tasks[threshold - 1].completed = 4
        #expect(record(tasks).status == .complete)
        tasks[threshold - 1].completed = 5
        tasks[count - 1].completed = 2
        #expect(record(tasks).status == .missed)
    }

    @Test func tasksWithoutGoalsStillCountInDenominatorAndDoNotEarnExcellenceByOverrun() {
        let day = Calendar.current.startOfDay(for: Date())
        var tasks = (0..<6).map { LearningTask(title: String($0), unit: .count, target: 3, createdAt: day, completed: 30) }
        tasks[0].goalTarget = 5; tasks[1].goalTarget = 5
        var record = DayLearningRecord(date: day, tasks: tasks.map(DayTaskRecord.init(task:)), onLeave: false, skipFreshQuota: false)
        #expect(record.status == .complete)
        tasks[2].goalTarget = 5
        record.tasks = tasks.map(DayTaskRecord.init(task:))
        #expect(record.status == .excellent)
        record.onLeave = true
        #expect(record.status == .leave)
        record.onLeave = false; record.inferred = true
        record.tasks[4].progressRecorded = false
        record.originalStatus = .complete
        #expect(record.status == .complete)
        record.tasks = []
        #expect(record.status == .neutral)
    }

    @Test func correctionRolloverAndWidgetUseSameFiveTaskThreshold() {
        let day = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        var data = WorkspaceData(); data.currentDay = day
        data.tasks = (0..<5).map { index in
            LearningTask(title: String(index), unit: .count, target: 3, goalTarget: 5,
                         createdAt: day, completed: index < 2 ? 5 : 3)
        }
        var snapshot = WidgetWorkspace.displaySnapshot(data)
        #expect(data.status(on: day) == .excellent)
        #expect(snapshot.status(on: day) == .excellent)
        data.advanceDay(to: tomorrow)
        snapshot.advanceDay(to: tomorrow, recordDetails: false)
        #expect(data.status(on: day) == .excellent)
        #expect(snapshot.status(on: day) == .excellent)
        var record = data.learningRecord(on: day)
        record.tasks[0].completed = 4
        data.correctLearningRecord(record)
        #expect(data.status(on: day) == .complete)
        record.tasks[0].completed = 5
        data.correctLearningRecord(record)
        #expect(data.status(on: day) == .excellent)
    }

    @Test func noGoalOverrunRemainsCompleteAndCarryoverIsIncluded() {
        let now = Date()
        var data = WorkspaceData(); data.currentDay = Calendar.current.startOfDay(for: now)
        data.tasks = [LearningTask(title: "A", unit: .count, target: 2, completed: 20)]
        #expect(data.status(on: now) == .complete)
        data.tasks[0].goalTarget = 4; data.tasks[0].carryOver = 2; data.tasks[0].completed = 4
        #expect(data.status(on: now) == .complete)
        data.tasks[0].completed = 6
        #expect(data.status(on: now) == .excellent)
        data.leaves = [LeaveRecord(start: now, days: 1, reason: "休息", carryForward: false)]
        #expect(data.status(on: now) == .leave)
    }

    @Test func oldExtraHistoryKeepsItsStoredKey() throws {
        #expect(try JSONDecoder().decode(DayStatus.self, from: Data("\"extra\"".utf8)) == .excellent)
        #expect(String(data: try JSONEncoder().encode(DayStatus.excellent), encoding: .utf8) == "\"extra\"")
    }
}
