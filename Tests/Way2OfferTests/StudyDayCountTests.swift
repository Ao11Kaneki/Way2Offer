import Foundation
import Testing
@testable import Way2Offer

struct StudyDayCountTests {
    private func date(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day))!
    }
    private func task(on day: Date, completed: Int) -> LearningTask {
        LearningTask(title: "算法", unit: .count, target: 3, createdAt: day, completed: completed)
    }
    private func record(on day: Date, completed: Int) -> DayLearningRecord {
        DayLearningRecord(date: day, tasks: [DayTaskRecord(task: task(on: day, completed: completed))],
                          onLeave: false, skipFreshQuota: false)
    }

    @Test func countsActualActivityAcrossMonthsOncePerDayAndIncludesPartialLeaveDays() {
        let today = date(10, 24)
        var workspace = WorkspaceData(); workspace.currentDay = today
        workspace.tasks = [task(on: today, completed: 1), task(on: today, completed: 2)]
        let previous = date(9, 30), leave = date(10, 23)
        var leaveRecord = record(on: leave, completed: 1); leaveRecord.onLeave = true
        workspace.dayRecords = [WorkspaceData.dayKey(previous): record(on: previous, completed: 3),
                                WorkspaceData.dayKey(leave): leaveRecord,
                                WorkspaceData.dayKey(today): workspace.currentLearningRecord(),
                                "2026-10-22": record(on: date(10, 22), completed: 0),
                                "2026-10-25": record(on: date(10, 25), completed: 9)]
        #expect(workspace.studiedDayCount == 3)
        workspace.tasks[0].completed = 0; workspace.tasks[1].completed = 0
        #expect(workspace.studiedDayCount == 2)
        var corrected = workspace.dayRecords!["2026-10-22"]!
        corrected.tasks[0].completed = 1
        workspace.correctLearningRecord(corrected)
        #expect(workspace.studiedDayCount == 3)
        corrected.tasks[0].completed = 0
        workspace.correctLearningRecord(corrected)
        #expect(workspace.studiedDayCount == 2)
    }

    @Test func prepaidAndLegacyColoursNeverInventStudyActivity() {
        var workspace = WorkspaceData(); workspace.currentDay = date(10, 24)
        var prepaid = task(on: workspace.currentDay, completed: 0)
        prepaid.activeAdvance = 3
        workspace.tasks = [prepaid]
        workspace.history = ["2026-10-21": .complete, "2026-10-22": .excellent]
        var inferred = record(on: date(10, 23), completed: 8)
        inferred.inferred = true; inferred.tasks[0].progressRecorded = false
        workspace.dayRecords = ["2026-10-23": inferred]
        #expect(workspace.studiedDayCount == 0)
        inferred.tasks[0].progressRecorded = true
        workspace.dayRecords?["2026-10-23"] = inferred
        #expect(workspace.studiedDayCount == 1)
    }

    @Test func archivedRowsCountOnceAndCompactSnapshotKeepsCountAcrossRollover() throws {
        let today = date(10, 31)
        var workspace = WorkspaceData(); workspace.currentDay = today
        workspace.tasks = [task(on: today, completed: 2), task(on: today, completed: 3)]
        workspace.retainLearningProgress(workspace.tasks[1])
        workspace.tasks.removeLast()
        workspace.dayRecords?["2026-09-30"] = record(on: date(9, 30), completed: 4)
        #expect(workspace.studiedDayCount == 2)
        var snapshot = WidgetWorkspace.displaySnapshot(workspace)
        #expect(snapshot.studiedDayCount == 2)
        #expect(snapshot.dayRecords?["2026-09-30"] == nil)
        #expect(snapshot.studyDaysBeforeCurrentDay == 1)
        for day in 1...3 {
            let next = date(11, day)
            workspace.advanceDay(to: next)
            snapshot.advanceDay(to: next, recordDetails: false)
            #expect(snapshot.studiedDayCount == workspace.studiedDayCount)
            #expect(snapshot.studiedDayCount == 2)
        }
        let encoded = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(WorkspaceData.self, from: encoded).studiedDayCount == 2)
        #expect(WidgetWorkspace.displaySnapshot(snapshot).studiedDayCount == 2)
    }

    @Test func oldWorkspacesDecodeWithoutSummaryAndResumeUsesLiveProgress() throws {
        var workspace = WorkspaceData(); workspace.currentDay = date(10, 24)
        workspace.tasks = [task(on: workspace.currentDay, completed: 3)]
        workspace.retainLearningProgress(workspace.tasks[0])
        #expect(workspace.studiedDayCount == 1)
        workspace.tasks[0].completed = 0
        #expect(workspace.studiedDayCount == 0)
        let encoded = try JSONEncoder().encode(workspace)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("studyDaysBeforeCurrentDay"))
        let restored = try JSONDecoder().decode(WorkspaceData.self, from: encoded)
        #expect(restored.studyDaysBeforeCurrentDay == nil)
        #expect(restored.studiedDayCount == 0)
    }
}
