import Foundation
import Testing
@testable import Way2Offer

struct JobBoardFilterTests {
    private func makeFixture() -> (JobBoardSchema, [JobApplicationRecord]) {
        var board = JobBoardSchema.defaultBoard
        board.customFields = [
            JobBoardField(id: "cf-prio", name: "优先级", kind: "select", options: [
                JobBoardOption(id: "high", label: "高", color: "red"),
                JobBoardOption(id: "mid", label: "中", color: "blue")
            ]),
            JobBoardField(id: "cf-pay", name: "日薪", kind: "number"),
            JobBoardField(id: "cf-tag", name: "标签", kind: "multi_select", options: [
                JobBoardOption(id: "ai", label: "AI", color: "purple"),
                JobBoardOption(id: "be", label: "后端", color: "teal")
            ])
        ]
        let r1 = JobApplicationRecord(
            id: "r1", sheetId: "sheet-daily", company: "小红书", department: "内容安全",
            role: "Agent 开发实习生", location: "上海 / 北京", status: "applied",
            appliedDate: "2026-12-24", channel: "官网", url: "https://job.xiaohongshu.com",
            notes: "", customFields: ["cf-prio": "high", "cf-pay": "400", "cf-tag": "ai / be"],
            createdAt: "2026-12-24T10:00:00Z", updatedAt: "2026-12-24T10:00:00Z"
        )
        let r2 = JobApplicationRecord(
            id: "r2", sheetId: "sheet-daily", company: "字节跳动", department: nil,
            role: "多模态后端实习生", location: "北京", status: "rejected",
            appliedDate: "2026-12-20", channel: "内推", url: nil,
            notes: "一面表现不错", customFields: ["cf-prio": "mid", "cf-pay": "500", "cf-tag": "be"],
            timeline: [
                JobApplicationTimelineEntry(id: "t1", date: "2026-12-20", label: "已投递", statusId: "applied", outcome: "pass"),
                JobApplicationTimelineEntry(id: "t2", date: "2026-12-23", label: "一面", statusId: "interview_1", outcome: "fail")
            ],
            createdAt: "2026-12-20T10:00:00Z", updatedAt: "2026-12-23T10:00:00Z"
        )
        let r3 = JobApplicationRecord(
            id: "r3", sheetId: "sheet-daily", company: "Kimi", department: nil,
            role: "后端研发实习生", location: nil, status: "applied",
            appliedDate: "2026-12-22", channel: "官网", url: "https://app.mokahr.com",
            notes: nil, customFields: [:],
            createdAt: "2026-12-22T10:00:00Z", updatedAt: "2026-12-22T10:00:00Z"
        )
        return (board, [r1, r2, r3])
    }

    @Test func optionAndDisplayStatusFiltersWork() {
        let (board, rows) = makeFixture()
        let fStatusBase = JobBoardFilter(id: "f1", column: "status", op: "in", values: ["applied"])
        #expect(rows.filter { board.matches(filter: fStatusBase, item: $0) }.map(\.id) == ["r1", "r3"])

        let fDisplayFail = JobBoardFilter(id: "f2", column: "status", op: "in", values: ["label:一面挂"])
        #expect(rows.filter { board.matches(filter: fDisplayFail, item: $0) }.map(\.id) == ["r2"])

        let fStatusText = JobBoardFilter(id: "f3", column: "status", op: "contains", value: "挂")
        #expect(rows.filter { board.matches(filter: fStatusText, item: $0) }.map(\.id) == ["r2"])

        let fLoc = JobBoardFilter(id: "f4", column: "location", op: "in", values: ["北京"])
        #expect(rows.filter { board.matches(filter: fLoc, item: $0) }.map(\.id) == ["r1", "r2"])

        let fLocEmpty = JobBoardFilter(id: "f5", column: "location", op: "is_empty")
        #expect(rows.filter { board.matches(filter: fLocEmpty, item: $0) }.map(\.id) == ["r3"])
    }

    @Test func textDateNumberAndCustomFieldFiltersWork() {
        let (board, rows) = makeFixture()
        let fComp = JobBoardFilter(id: "f1", column: "company", op: "contains", value: "内容安全")
        #expect(rows.filter { board.matches(filter: fComp, item: $0) }.map(\.id) == ["r1"])

        let fCompPick = JobBoardFilter(id: "f2", column: "company", op: "in", values: ["小红书", "Kimi"])
        #expect(rows.filter { board.matches(filter: fCompPick, item: $0) }.map(\.id) == ["r1", "r3"])

        let fDateGte = JobBoardFilter(id: "f3", column: "appliedDate", op: "gte", value: "2026-12-23")
        #expect(rows.filter { board.matches(filter: fDateGte, item: $0) }.map(\.id) == ["r1", "r2"])

        let fNum = JobBoardFilter(id: "f4", column: "cf:cf-pay", op: "gte", value: "450")
        #expect(rows.filter { board.matches(filter: fNum, item: $0) }.map(\.id) == ["r2"])

        let fMulti = JobBoardFilter(id: "f5", column: "cf:cf-tag", op: "in", values: ["ai"])
        #expect(rows.filter { board.matches(filter: fMulti, item: $0) }.map(\.id) == ["r1"])

        let fNotesNotEmpty = JobBoardFilter(id: "f6", column: "notes", op: "is_not_empty")
        #expect(rows.filter { board.matches(filter: fNotesNotEmpty, item: $0) }.map(\.id) == ["r2"])

        let summary = board.filterPillSummary(for: fCompPick)
        #expect(summary.contains("小红书"))
        #expect(summary.contains("Kimi"))
    }

    @Test func filtersPersistAndDisappearWhenCleared() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("job-board-filter-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        var (board, _) = makeFixture()
        board.filters = [JobBoardFilter(id: "flt-1", column: "location", op: "in", values: ["杭州", "北京"])]
        try JobBoardSchema.save(board, to: tmp)

        let loaded = JobBoardSchema.load(from: tmp)
        #expect(loaded.filters == board.filters)

        var cleared = loaded
        cleared.filters = nil
        try JobBoardSchema.save(cleared, to: tmp)
        let raw = try String(contentsOf: JobBoardSchema.fileURL(in: tmp), encoding: .utf8)
        #expect(!raw.contains("\"filters\""))
    }
}
