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
        #expect(closed.map(\.label) == ["已投递", "评估", "未通过"])
        #expect(closed[0].outcome == "pass")
        #expect(closed[1].outcome == nil)

        // Legacy default "已结束" label migrates smoothly to "未通过" while custom labels remain untouched
        var legacyBoard = JobBoardSchema.defaultBoard
        if let idx = legacyBoard.statusOptions.firstIndex(where: { $0.id == "rejected" }) {
            legacyBoard.statusOptions[idx].label = "已结束"
        }
        #expect(JobBoardSchema.normalized(legacyBoard).statusOptions.first(where: { $0.id == "rejected" })?.label == "未通过")
        if let idx = legacyBoard.statusOptions.firstIndex(where: { $0.id == "rejected" }) {
            legacyBoard.statusOptions[idx].label = "已淘汰"
        }
        #expect(JobBoardSchema.normalized(legacyBoard).statusOptions.first(where: { $0.id == "rejected" })?.label == "已淘汰")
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

    @Test func sameDayTimedInterviewAndDateOnlyOfferOrderHealAndDeclinedOfferFunnel() throws {
        var board = makeBoard()

        // 1. Persisted inverted record [12-26 Offer, 12-26 21:00 一面] self-heals on load to Offer
        board.records = [
            JobApplicationRecord(
                id: "r-inv",
                sheetId: "sheet-daily",
                company: "优游科技信息",
                role: "开发工程师",
                status: "interview_1",
                nextInterviewDate: "2026-12-26 21:00",
                timeline: [
                    JobApplicationTimelineEntry(id: "t-offer", date: "2026-12-26", label: "Offer", statusId: "offer"),
                    JobApplicationTimelineEntry(id: "t-iv1", date: "2026-12-26 21:00", label: "一面", statusId: "interview_1")
                ],
                createdAt: "2026-12-26T10:00:00Z",
                updatedAt: "2026-12-26T13:30:00Z"
            )
        ]
        let healedBoard = JobBoardSchema.normalized(board)
        let healedRec = try #require(healedBoard.records?.first)
        #expect(healedRec.timeline?.map(\.label) == ["一面", "Offer"])
        #expect(healedRec.timeline?.first?.outcome == "pass")
        #expect(healedRec.status == "offer")
        #expect(healedRec.nextInterviewDate == nil)
        #expect(healedBoard.resolvedDisplayStatusOption(for: healedRec).label == "Offer")
        #expect(healedBoard.resolveStatusOption(for: healedRec.status).resolvedStage == .offer)

        // 2. Resurrected ("被捞") after an earlier failed round derives latest active/offer status
        let resurrectedTL = [
            JobApplicationTimelineEntry(id: "a1", date: "2026-12-10", label: "一面", statusId: "interview_1", outcome: "fail"),
            JobApplicationTimelineEntry(id: "a2", date: "2026-12-18", label: "一面", statusId: "interview_1", outcome: "pass"),
            JobApplicationTimelineEntry(id: "a3", date: "2026-12-26", label: "Offer", statusId: "offer")
        ]
        #expect(healedBoard.deriveStatusID(from: resurrectedTL, fallback: "applied") == "offer")

        // 3. One-click "Offer·已拒绝" keeps Offer funnel stage while displaying gray "Offer·已拒绝", and toggles back cleanly
        var offerRec = JobApplicationRecord(
            id: "r-dec",
            sheetId: "sheet-daily",
            company: "测试公司",
            role: "后端开发",
            status: "interview_1",
            timeline: [
                JobApplicationTimelineEntry(id: "d1", date: "2026-12-25 16:40", label: "一面", statusId: "interview_1")
            ],
            createdAt: "2026-12-25T00:00:00Z",
            updatedAt: "2026-12-25T00:00:00Z"
        )
        healedBoard.applyStatusSelection(to: &offerRec, statusToken: JobBoardSchema.offerDeclinedStatusToken, today: "2026-12-26")
        #expect(offerRec.status == "offer")
        #expect(healedBoard.resolveStatusOption(for: offerRec.status).resolvedStage == .offer)
        #expect(offerRec.timeline?.first?.outcome == "pass")
        #expect(offerRec.timeline?.last?.outcome == "declined")
        let decDisp = healedBoard.resolvedDisplayStatus(for: offerRec)
        #expect(decDisp.option.label == "Offer·已拒绝")
        #expect(decDisp.option.color == "gray")

        healedBoard.applyStatusSelection(to: &offerRec, statusToken: "offer", today: "2026-12-26")
        #expect(offerRec.timeline?.last?.outcome == nil)
        #expect(healedBoard.resolvedDisplayStatus(for: offerRec).option.label == "Offer")

        // 4. Offer filter matches both active Offer and Offer·已拒绝 internal state; label:Offer·已拒绝 still filters sub-state
        var declinedCopy = offerRec
        healedBoard.applyStatusSelection(to: &declinedCopy, statusToken: JobBoardSchema.offerDeclinedStatusToken, today: "2026-12-26")
        let offerStageFilter = JobBoardFilter(id: "f1", column: "status", op: "in", values: ["offer"])
        let onlyDeclinedOfferFilter = JobBoardFilter(id: "f2", column: "status", op: "in", values: ["label:Offer·已拒绝"])
        #expect(healedBoard.matches(filter: offerStageFilter, item: healedRec) == true)
        #expect(healedBoard.matches(filter: offerStageFilter, item: declinedCopy) == true)
        #expect(healedBoard.matches(filter: onlyDeclinedOfferFilter, item: healedRec) == false)
        #expect(healedBoard.matches(filter: onlyDeclinedOfferFilter, item: declinedCopy) == true)

        // 5. Summary status pills aggregate 评估 / 初筛 / 复筛 into one 1-click pill while keeping 笔试测评 & 一面 separate
        var screenBoard = healedBoard
        screenBoard.statusOptions.insert(JobBoardOption(id: "st-rescreen", label: "复筛", color: "blue", stage: "in_progress"), at: 4)
        let sampleRows: [JobApplicationRecord] = [
            JobApplicationRecord(id: "x1", sheetId: "sheet-daily", company: "阿里", role: "开发", status: "st-eval", createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"),
            JobApplicationRecord(id: "x2", sheetId: "sheet-daily", company: "腾讯", role: "开发", status: "st-screen", createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"),
            JobApplicationRecord(id: "x3", sheetId: "sheet-daily", company: "米哈游", role: "开发", status: "st-screen", createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"),
            JobApplicationRecord(id: "x4", sheetId: "sheet-daily", company: "美团", role: "开发", status: "written_test", createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"),
            JobApplicationRecord(id: "x5", sheetId: "sheet-daily", company: "字节", role: "开发", status: "interview_1", createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"),
            healedRec,
            declinedCopy
        ]
        let summaryPills = screenBoard.summaryStatusPills(in: sampleRows)
        #expect(summaryPills.map(\.label) == ["评估/初筛", "笔试测评", "一面", "Offer"])
        #expect(summaryPills.map(\.count) == [3, 1, 1, 2])
        #expect(summaryPills.first?.filterValues == ["st-eval", "st-screen", "st-rescreen"])

        // 6. Label inference handles "录用" / "意向书" / "一面挂"
        #expect(healedBoard.inferStatusID(forLabel: "正式录用") == "offer")
        #expect(healedBoard.inferStatusID(forLabel: "意向书") == "offer")
        #expect(healedBoard.inferStatusID(forLabel: "一面挂") == "rejected")
    }

    @Test func appliedThenClosedDisplaysAppliedFailAndNormalizesLegacyEndBadge() {
        let board = JobBoardSchema.defaultBoard

        // 1. Applied -> legacy "已结束" closed node (never entered screening) => table shows "投递挂", timeline pill aligns to "未通过"
        let legacyEnd = JobApplicationTimelineEntry(id: "e2", date: "2026-12-23", label: "已结束", statusId: "rejected")
        let xiaomiRec = JobApplicationRecord(
            id: "rec-xiaomi",
            sheetId: "sheet-daily",
            company: "小米",
            role: "软件开发工程师实习生",
            status: "rejected",
            appliedDate: "2026-12-18",
            timeline: [
                JobApplicationTimelineEntry(id: "e1", date: "2026-12-18", label: "已投递", statusId: "applied"),
                legacyEnd
            ],
            createdAt: "2026-12-18T00:00:00Z",
            updatedAt: "2026-12-23T00:00:00Z"
        )
        #expect(board.resolvedDisplayStatusOption(for: xiaomiRec).label == "投递挂")
        #expect(board.resolvedTimelineEntryBadge(legacyEnd).label == "未通过")

        // 2. Marking "已投递" directly as fail also formats cleanly as "投递挂" (not "已投递挂")
        let appliedFailNode = JobApplicationTimelineEntry(id: "e3", date: "2026-12-18", label: "已投递", statusId: "applied", outcome: "fail")
        let directFailRec = JobApplicationRecord(
            id: "rec-direct-fail",
            sheetId: "sheet-daily",
            company: "测试公司",
            role: "后端",
            status: "rejected",
            timeline: [appliedFailNode],
            createdAt: "2026-12-18T00:00:00Z",
            updatedAt: "2026-12-18T00:00:00Z"
        )
        #expect(board.resolvedTimelineEntryBadge(appliedFailNode).label == "投递挂")
        #expect(board.resolvedDisplayStatusOption(for: directFailRec).label == "投递挂")

        // 3. Never-applied (planned -> rejected without appliedDate) stays "未通过"
        let plannedClosedRec = JobApplicationRecord(
            id: "rec-planned-closed",
            sheetId: "sheet-daily",
            company: "未投递公司",
            role: "后端",
            status: "rejected",
            timeline: [
                JobApplicationTimelineEntry(id: "p1", date: "2026-12-18", label: "待投递", statusId: "planned"),
                JobApplicationTimelineEntry(id: "p2", date: "2026-12-20", label: "未通过", statusId: "rejected")
            ],
            createdAt: "2026-12-18T00:00:00Z",
            updatedAt: "2026-12-20T00:00:00Z"
        )
        #expect(board.resolvedDisplayStatusOption(for: plannedClosedRec).label == "未通过")
    }

    @Test func inlineStatusOutcomeContextAndApplyCoverPendingPassFailRecoverMaterializeAndOffer() throws {
        let board = makeBoard()
        let now = try #require(InterviewClock.parse("2026-12-24T14:00:00+08:00"))
        let today = "2026-12-24"

        // 1. Past interview auto-awaiting -> effectiveOutcome is "pending", isAutoAwaiting is true
        var rec = JobApplicationRecord(
            id: "r1", sheetId: "sheet-daily", company: "字节", role: "后端", status: "interview_1",
            nextInterviewDate: "2026-12-23 15:00",
            timeline: [JobApplicationTimelineEntry(id: "e1", date: "2026-12-23 15:00", label: "一面", statusId: "interview_1")],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-23T00:00:00Z"
        )
        let ctx1 = try #require(board.editableStatusOutcomeContext(for: rec, now: now))
        #expect(ctx1.stageLabel == "一面")
        #expect(ctx1.isAutoAwaiting == true)
        #expect(ctx1.effectiveOutcome == "pending")

        // 2. Mark pass -> stays interview_1, shows "一面通过" with green dot
        board.applyStatusOutcome(to: &rec, outcome: "pass", today: today, now: now)
        #expect(rec.status == "interview_1")
        #expect(rec.timeline?.last?.outcome == "pass")
        let passDisp = board.resolvedDisplayStatus(for: rec, now: now)
        #expect(passDisp.option.label == "一面通过")
        #expect(passDisp.dotPalette == .green)

        // 3. Mark fail -> derives rejected, clears nextInterviewDate, shows "一面挂", and remains recoverable
        board.applyStatusOutcome(to: &rec, outcome: "fail", today: today, now: now)
        #expect(rec.status == "rejected")
        #expect(rec.nextInterviewDate == nil)
        #expect(board.resolvedDisplayStatusOption(for: rec, now: now).label == "一面挂")
        let failCtx = try #require(board.editableStatusOutcomeContext(for: rec, now: now))
        #expect(failCtx.stageLabel == "一面")
        #expect(failCtx.currentOutcome == "fail")

        // 4. Recover from "一面挂" back to pass -> restores interview_1
        board.applyStatusOutcome(to: &rec, outcome: "pass", today: today, now: now)
        #expect(rec.status == "interview_1")
        #expect(board.resolvedDisplayStatusOption(for: rec, now: now).label == "一面通过")

        // 5. Planned and separate closed node hide outcome strip
        let plannedRec = JobApplicationRecord(
            id: "r2", sheetId: "sheet-daily", company: "A", role: "后端", status: "planned",
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"
        )
        #expect(board.editableStatusOutcomeContext(for: plannedRec, now: now) == nil)
        let separateClosedRec = JobApplicationRecord(
            id: "r3", sheetId: "sheet-daily", company: "B", role: "后端", status: "rejected",
            timeline: [
                JobApplicationTimelineEntry(id: "c1", date: "2026-12-20", label: "一面", statusId: "interview_1"),
                JobApplicationTimelineEntry(id: "c2", date: "2026-12-23", label: "未通过", statusId: "rejected")
            ],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-23T00:00:00Z"
        )
        #expect(board.editableStatusOutcomeContext(for: separateClosedRec, now: now) == nil)

        // 6. Legacy record without timeline materializes node preserving nextInterviewDate
        var legacy = JobApplicationRecord(
            id: "r4", sheetId: "sheet-daily", company: "美团", role: "后端", status: "interview_1",
            nextInterviewDate: "2026-12-22 10:00",
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-20T00:00:00Z"
        )
        let legacyCtx = try #require(board.editableStatusOutcomeContext(for: legacy, now: now))
        #expect(legacyCtx.targetEntryID == nil)
        #expect(legacyCtx.isAutoAwaiting == true)
        board.applyStatusOutcome(to: &legacy, outcome: "pass", today: today, now: now)
        #expect(legacy.timeline?.count == 1)
        #expect(legacy.timeline?.first?.date == "2026-12-22 10:00")
        #expect(legacy.timeline?.first?.outcome == "pass")

        // 7. Offer stage exposes offer outcomes and keeps offer funnel on decline
        var offerRec = JobApplicationRecord(
            id: "r5", sheetId: "sheet-daily", company: "腾讯", role: "后端", status: "offer",
            timeline: [JobApplicationTimelineEntry(id: "o1", date: "2026-12-24", label: "Offer", statusId: "offer")],
            createdAt: "2026-12-20T00:00:00Z", updatedAt: "2026-12-24T00:00:00Z"
        )
        let offerCtx = try #require(board.editableStatusOutcomeContext(for: offerRec, now: now))
        #expect(offerCtx.isOfferStage == true)
        board.applyStatusOutcome(to: &offerRec, outcome: "pass", today: today, now: now)
        #expect(board.resolvedDisplayStatusOption(for: offerRec, now: now).label == "Offer·已接受")
        board.applyStatusOutcome(to: &offerRec, outcome: "declined", today: today, now: now)
        #expect(offerRec.status == "offer")
        #expect(board.resolvedDisplayStatusOption(for: offerRec, now: now).label == "Offer·已拒绝")
    }
}
