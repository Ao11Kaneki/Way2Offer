import Foundation
import Testing
@testable import Way2Offer

struct JobBoardTimelineTests {
    private func makeBoard() -> JobBoardSchema {
        var board = JobBoardSchema.defaultBoard
        board.statusOptions.insert(JobBoardOption(id: "st-eval", label: "评估", color: "blue", stage: "in_progress"), at: 2)
        board.statusOptions.insert(JobBoardOption(id: "st-screen", label: "初筛", color: "blue", stage: "in_progress"), at: 3)
        return board
    }

    @Test func timelineColumnReflectsLatestSameDayStatusAndFutureSchedule() throws {
        let board = makeBoard()
        let now = try #require(InterviewClock.parse("2026-12-21T15:00:00+08:00"))
        let record = JobApplicationRecord(
            id: "r1",
            sheetId: "sheet-daily",
            company: "百度",
            role: "研发",
            status: "st-screen",
            timeline: [
                JobApplicationTimelineEntry(id: "t1", date: "2026-12-21", label: "已投递", statusId: "applied"),
                JobApplicationTimelineEntry(id: "t2", date: "2026-12-21", label: "评估", statusId: "st-eval"),
                JobApplicationTimelineEntry(id: "t3", date: "2026-12-21", label: "初筛", statusId: "st-screen")
            ],
            createdAt: "2026-12-21T10:00:00+08:00",
            updatedAt: "2026-12-21T15:00:00+08:00"
        )
        let display = board.resolveTimelineColumnDisplay(for: record, now: now)
        #expect(display.isUpcoming == false)
        #expect(display.primaryText == "12-21")

        var todayInterview = record
        todayInterview.status = "interview_1"
        todayInterview.timeline?.append(JobApplicationTimelineEntry(id: "t3b", date: "2026-12-21", label: "一面", statusId: "interview_1"))
        let todayIvDisplay = board.resolveTimelineColumnDisplay(for: todayInterview, now: now)
        #expect(todayIvDisplay.isUpcoming == true)
        #expect(todayIvDisplay.upcomingLabel == "一面")

        var futureTest = record
        futureTest.status = "written_test"
        futureTest.timeline?.append(JobApplicationTimelineEntry(id: "t3c", date: "2026-12-21 19:00", label: "笔试测评", statusId: "written_test"))
        let futureTestDisplay = board.resolveTimelineColumnDisplay(for: futureTest, now: now)
        #expect(futureTestDisplay.isUpcoming == true)
        #expect(futureTestDisplay.upcomingLabel == "笔试测评")
        #expect(futureTestDisplay.primaryText == "12-21 19:00")

        var futureRecord = record
        futureRecord.status = "interview_1"
        futureRecord.timeline?.append(JobApplicationTimelineEntry(id: "t4", date: "2026-12-23 17:00", label: "一面", statusId: "interview_1"))
        let futureDisplay = board.resolveTimelineColumnDisplay(for: futureRecord, now: now)
        #expect(futureDisplay.isUpcoming == true)
        #expect(futureDisplay.upcomingLabel == "一面")
        #expect(futureDisplay.primaryText == "12-23 17:00")
    }

    @Test func inlineStatusSyncReplacesSameDayInProgressAndAutoPassesPrecedingNodes() {
        let board = makeBoard()
        let evalOpt = board.resolveStatusOption(for: "st-eval")
        let screenOpt = board.resolveStatusOption(for: "st-screen")
        let appliedOpt = board.resolveStatusOption(for: "applied")
        let iv1Opt = board.resolveStatusOption(for: "interview_1")
        let iv2Opt = board.resolveStatusOption(for: "interview_2")
        let rejectedOpt = board.resolveStatusOption(for: "rejected")

        let initial = [JobApplicationTimelineEntry(id: "t1", date: "2026-12-21", label: "已投递", statusId: "applied")]
        let toEval = board.syncTimelineForStatusChange(initial, to: evalOpt, today: "2026-12-21")
        #expect(toEval.map(\.label) == ["已投递", "评估"])
        #expect(toEval[0].outcome == "pass")
        #expect(toEval[1].outcome == nil)

        // Switching 评估 -> 初筛 on the same day replaces in-place instead of leaving stale 评估
        let toScreen = board.syncTimelineForStatusChange(toEval, to: screenOpt, today: "2026-12-21")
        #expect(toScreen.map(\.label) == ["已投递", "初筛"])
        #expect(toScreen[0].outcome == "pass")
        #expect(toScreen[1].outcome == nil)

        // Rolling back to 已投递 drops 初筛 and clears auto-pass on 已投递
        let rolledBack = board.syncTimelineForStatusChange(toScreen, to: appliedOpt, today: "2026-12-21")
        #expect(rolledBack.map(\.label) == ["已投递"])
        #expect(rolledBack[0].outcome == nil)

        // Same-day interview progression keeps both rounds and auto-passes 一面
        let toIv1 = board.syncTimelineForStatusChange(toScreen, to: iv1Opt, today: "2026-12-21")
        let toIv2 = board.syncTimelineForStatusChange(toIv1, to: iv2Opt, today: "2026-12-21")
        #expect(toIv2.map(\.label) == ["已投递", "初筛", "一面", "二面"])
        #expect(toIv2[2].outcome == "pass")
        #expect(toIv2[3].outcome == nil)

        // Closing after 评估 does NOT mark 评估 as pass
        let closed = board.syncTimelineForStatusChange(toEval, to: rejectedOpt, today: "2026-12-21")
        #expect(closed.map(\.label) == ["已投递", "评估", "已结束"])
        #expect(closed[0].outcome == "pass")
        #expect(closed[1].outcome == nil)
    }
}
