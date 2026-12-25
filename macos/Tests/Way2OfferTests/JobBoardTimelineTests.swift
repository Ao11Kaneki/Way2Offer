import AppKit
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

    @Test func inlineDateEditUpdatesTargetTimelineNodeOrFallbackAppliedDate() throws {
        let board = makeBoard()
        let now = try #require(InterviewClock.parse("2026-12-21T15:00:00+08:00"))

        // 1. Upcoming interview node targeted and rescheduled without disturbing earlier applied node
        var upcomingRec = JobApplicationRecord(
            id: "r-up",
            sheetId: "sheet-daily",
            company: "小红书",
            role: "全栈开发",
            status: "interview_1",
            appliedDate: "2026-12-18",
            timeline: [
                JobApplicationTimelineEntry(id: "t-applied", date: "2026-12-18", label: "已投递", statusId: "applied", outcome: "pass"),
                JobApplicationTimelineEntry(id: "t-iv1", date: "2026-12-23 14:00", label: "一面", statusId: "interview_1", personalInterviewId: "pi-iv1")
            ],
            createdAt: "2026-12-18T10:00:00+08:00",
            updatedAt: "2026-12-21T15:00:00+08:00"
        )
        let upDisplay = board.resolveTimelineColumnDisplay(for: upcomingRec, now: now)
        #expect(upDisplay.targetTimelineEntryID == "t-iv1")
        board.applyInlineDateEdit(to: &upcomingRec, targetTimelineEntryID: upDisplay.targetTimelineEntryID, newDate: "2026-12-25 16:30")
        let updatedIv1 = try #require(upcomingRec.timeline?.first(where: { $0.id == "t-iv1" }))
        #expect(updatedIv1.date == "2026-12-25 16:30")
        #expect(updatedIv1.personalInterviewId == "pi-iv1")
        #expect(upcomingRec.timeline?.first(where: { $0.id == "t-applied" })?.date == "2026-12-18")
        #expect(upcomingRec.appliedDate == "2026-12-18")

        // 2. Latest node targeted when no upcoming interview exists, and empty date is ignored
        var singleRec = JobApplicationRecord(
            id: "r-single",
            sheetId: "sheet-daily",
            company: "小红书",
            role: "全栈开发",
            status: "planned",
            timeline: [JobApplicationTimelineEntry(id: "t-only", date: "2026-12-24", label: "未开始", statusId: "planned")],
            createdAt: "2026-12-24T02:00:00+08:00",
            updatedAt: "2026-12-24T02:00:00+08:00"
        )
        let singleDisplay = board.resolveTimelineColumnDisplay(for: singleRec, now: now)
        #expect(singleDisplay.targetTimelineEntryID == "t-only")
        board.applyInlineDateEdit(to: &singleRec, targetTimelineEntryID: singleDisplay.targetTimelineEntryID, newDate: "")
        #expect(singleRec.timeline?.first?.date == "2026-12-24")
        board.applyInlineDateEdit(to: &singleRec, targetTimelineEntryID: singleDisplay.targetTimelineEntryID, newDate: "2026-12-26")
        #expect(singleRec.timeline?.first?.date == "2026-12-26")
        #expect(singleRec.appliedDate == "2026-12-26")

        // 3. Fallback appliedDate edited & clearable when timeline is empty
        var emptyRec = JobApplicationRecord(
            id: "r-empty",
            sheetId: "sheet-daily",
            company: "字节",
            role: "后端",
            appliedDate: "2026-12-20",
            timeline: nil,
            createdAt: "2026-12-20T10:00:00+08:00",
            updatedAt: "2026-12-20T10:00:00+08:00"
        )
        let emptyDisplay = board.resolveTimelineColumnDisplay(for: emptyRec, now: now)
        #expect(emptyDisplay.targetTimelineEntryID == nil)
        board.applyInlineDateEdit(to: &emptyRec, targetTimelineEntryID: emptyDisplay.targetTimelineEntryID, newDate: "2026-12-22")
        #expect(emptyRec.appliedDate == "2026-12-22")
        board.applyInlineDateEdit(to: &emptyRec, targetTimelineEntryID: emptyDisplay.targetTimelineEntryID, newDate: "")
        #expect(emptyRec.appliedDate == nil)
    }

    @Test @MainActor func inlineEditNSTextFieldAcquiresFirstResponderOnAttach() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let field = InlineEditNSTextField(frame: NSRect(x: 10, y: 10, width: 200, height: 24))
        field.isEditable = true
        field.isSelectable = true
        field.stringValue = "小红书"
        #expect(!field.mouseDownCanMoveWindow)

        var attachCount = 0
        field.onAttachToWindow = {
            attachCount += 1
            DispatchQueue.main.async {
                window.makeFirstResponder(field)
                if let editor = field.currentEditor() as? NSTextView {
                    let len = (field.stringValue as NSString).length
                    editor.selectedRange = NSRange(location: len, length: 0)
                }
            }
        }
        window.contentView?.addSubview(field)
        #expect(attachCount == 1)

        try await Task.sleep(for: .milliseconds(30))
        let editor = try #require(field.currentEditor() as? NSTextView)
        #expect(window.firstResponder === editor)
        #expect(editor.selectedRange == NSRange(location: 3, length: 0))
    }

    @Test func styleBDisplayStatusCoversAutoAndManualPendingPassFailAndDeclinedAcrossStages() throws {
        let board = makeBoard()
        let now = try #require(InterviewClock.parse("2026-12-24T14:00:00+08:00"))

        // 1. Past interview without outcome -> auto "一面·待结果" with amber dot
        let pastIv = JobApplicationRecord(
            id: "s1", sheetId: "sheet-daily", company: "字节", role: "后端", status: "interview_1",
            timeline: [JobApplicationTimelineEntry(id: "e1", date: "2026-12-23", label: "一面", statusId: "interview_1")],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-23T00:00:00Z"
        )
        let pastIvRes = board.resolvedDisplayStatus(for: pastIv, now: now)
        #expect(pastIvRes.option.label == "一面·待结果")
        #expect(pastIvRes.option.color == "purple")
        #expect(pastIvRes.dotPalette == .amber)

        // 2. Future interview -> clean "一面" with no dot
        let futureIv = JobApplicationRecord(
            id: "s2", sheetId: "sheet-daily", company: "字节", role: "后端", status: "interview_1",
            timeline: [JobApplicationTimelineEntry(id: "e2", date: "2026-12-25 15:00", label: "一面", statusId: "interview_1")],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-24T00:00:00Z"
        )
        let futureIvRes = board.resolvedDisplayStatus(for: futureIv, now: now)
        #expect(futureIvRes.option.label == "一面")
        #expect(futureIvRes.dotPalette == nil)

        // 3. Past written test -> auto "笔试测评·待结果" with amber dot
        let pastTest = JobApplicationRecord(
            id: "s3", sheetId: "sheet-daily", company: "美团", role: "后端", status: "written_test",
            timeline: [JobApplicationTimelineEntry(id: "e3", date: "2026-12-24 10:00", label: "笔试测评", statusId: "written_test")],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-24T10:00:00Z"
        )
        let pastTestRes = board.resolvedDisplayStatus(for: pastTest, now: now)
        #expect(pastTestRes.option.label == "笔试测评·待结果")
        #expect(pastTestRes.dotPalette == .amber)

        // 4. Manual pending on non-interview evaluation -> "部门评估·待结果" with amber dot
        let manualEval = JobApplicationRecord(
            id: "s4", sheetId: "sheet-daily", company: "腾讯", role: "后台", status: "st-eval",
            timeline: [JobApplicationTimelineEntry(id: "e4", date: "2026-12-24", label: "部门评估", statusId: "st-eval", outcome: "pending")],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-24T10:00:00Z"
        )
        let manualEvalRes = board.resolvedDisplayStatus(for: manualEval, now: now)
        #expect(manualEvalRes.option.label == "部门评估·待结果")
        #expect(manualEvalRes.dotPalette == .amber)

        // 5. Declined interview or offer -> closed status, gray pill "一面·已拒绝" / "Offer·已拒绝"
        let declinedTL = [
            JobApplicationTimelineEntry(id: "e5a", date: "2026-12-22", label: "一面", statusId: "interview_1", outcome: "declined")
        ]
        #expect(board.deriveStatusID(from: declinedTL, fallback: "interview_1") == "rejected")
        let declinedRec = JobApplicationRecord(
            id: "s5", sheetId: "sheet-daily", company: "小米", role: "后端", status: "rejected",
            timeline: declinedTL, createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-22T00:00:00Z"
        )
        let declinedRes = board.resolvedDisplayStatus(for: declinedRec, now: now)
        #expect(declinedRes.option.label == "一面·已拒绝")
        #expect(declinedRes.option.color == "gray")
        #expect(declinedRes.dotPalette == nil)

        // 6. Auto-pass upgrades an earlier "pending" node once a next round is appended
        let upgraded = board.autoPassPrecedingTimelineNodes([
            JobApplicationTimelineEntry(id: "e6a", date: "2026-12-23", label: "一面", statusId: "interview_1", outcome: "pending"),
            JobApplicationTimelineEntry(id: "e6b", date: "2026-12-26", label: "二面", statusId: "interview_2")
        ])
        #expect(upgraded[0].outcome == "pass")
        #expect(upgraded[1].outcome == nil)
    }

    @Test func inlineURLCellSingleClickOpensAndDoubleClickEdits() {
        #expect(FeishuInlineURLCell.pillClickAction(forClickCount: 0) == .open)
        #expect(FeishuInlineURLCell.pillClickAction(forClickCount: 1) == .open)
        #expect(FeishuInlineURLCell.pillClickAction(forClickCount: 2) == .edit)
        #expect(FeishuInlineURLCell.pillClickAction(forClickCount: 3) == .edit)
        #expect(JobBoardSchema.normalizedURL("join.qq.com")?.absoluteString == "https://join.qq.com")
        #expect(JobBoardSchema.normalizedURL("https://jobs.mihoyo.com/#/campus")?.host == "jobs.mihoyo.com")
    }
}
