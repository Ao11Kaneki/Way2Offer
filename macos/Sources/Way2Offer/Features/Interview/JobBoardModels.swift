import AppKit
import SwiftUI

enum JobBoardPalette: String, CaseIterable, Identifiable, Sendable {
    case blue, teal, green, amber, orange, red, pink, purple, indigo, gray

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blue: "飞书蓝"
        case .teal: "青碧"
        case .green: "翡翠绿"
        case .amber: "琥珀黄"
        case .orange: "暖阳橙"
        case .red: "珊瑚红"
        case .pink: "莓果粉"
        case .purple: "葡萄紫"
        case .indigo: "靛青"
        case .gray: "高级灰"
        }
    }

    var fg: Color {
        switch self {
        case .blue: DQStyle.adaptive(light: 0x1456F0, dark: 0x73A8FF)
        case .teal: DQStyle.adaptive(light: 0x0A7E78, dark: 0x5AD6CC)
        case .green: DQStyle.adaptive(light: 0x1F7A3E, dark: 0x5ED389)
        case .amber: DQStyle.adaptive(light: 0x9C6500, dark: 0xF0C05A)
        case .orange: DQStyle.adaptive(light: 0xC2510A, dark: 0xFF9D5C)
        case .red: DQStyle.adaptive(light: 0xC9353F, dark: 0xFF7D85)
        case .pink: DQStyle.adaptive(light: 0xC22D74, dark: 0xFF82BE)
        case .purple: DQStyle.adaptive(light: 0x6E38D5, dark: 0xB692FF)
        case .indigo: DQStyle.adaptive(light: 0x3A4CD1, dark: 0x8E9EFF)
        case .gray: DQStyle.adaptive(light: 0x4E5969, dark: 0x9AA8BC)
        }
    }

    var bg: Color {
        switch self {
        case .blue: DQStyle.adaptive(light: 0xE8F1FF, dark: 0x172D52)
        case .teal: DQStyle.adaptive(light: 0xE4F7F5, dark: 0x13383B)
        case .green: DQStyle.adaptive(light: 0xE7F8EE, dark: 0x143828)
        case .amber: DQStyle.adaptive(light: 0xFDF4DC, dark: 0x3B2F13)
        case .orange: DQStyle.adaptive(light: 0xFFEDE0, dark: 0x402414)
        case .red: DQStyle.adaptive(light: 0xFDE9EB, dark: 0x421C24)
        case .pink: DQStyle.adaptive(light: 0xFDEAF3, dark: 0x401B32)
        case .purple: DQStyle.adaptive(light: 0xF1ECFD, dark: 0x2B1F4D)
        case .indigo: DQStyle.adaptive(light: 0xECEFFE, dark: 0x1E2652)
        case .gray: DQStyle.adaptive(light: 0xEDF0F5, dark: 0x1F2B3F)
        }
    }

    var dot: Color { fg }

    static func resolve(_ raw: String?) -> JobBoardPalette {
        JobBoardPalette(rawValue: (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .blue
    }

    static func stable(for seed: String) -> JobBoardPalette {
        let choices: [JobBoardPalette] = [.blue, .teal, .green, .amber, .orange, .red, .pink, .purple, .indigo]
        var hash: UInt32 = 5381
        for scalar in seed.unicodeScalars {
            hash = hash &* 31 &+ scalar.value
        }
        return choices[Int(hash % UInt32(choices.count))]
    }
}

enum JobBoardStage: String, CaseIterable, Identifiable, Sendable {
    case planned = "planned"
    case applied = "applied"
    case inProgress = "in_progress"
    case interview = "interview"
    case offer = "offer"
    case closed = "closed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .planned: "待投递"
        case .applied: "已投递"
        case .inProgress: "筛评 / 笔试"
        case .interview: "面试中"
        case .offer: "Offer"
        case .closed: "未通过"
        }
    }

    static func resolve(_ raw: String?, fallbackID: String = "") -> JobBoardStage {
        if let direct = JobBoardStage(rawValue: (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) {
            return direct
        }
        switch JobApplicationStatus.parse(fallbackID) {
        case .planned: return .planned
        case .applied: return .applied
        case .writtenTest: return .inProgress
        case .interview1, .interview2, .interview3, .hr: return .interview
        case .offer: return .offer
        case .rejected: return .closed
        }
    }
}

enum JobBoardFieldKind: String, CaseIterable, Identifiable, Sendable {
    case text = "text"
    case note = "note"
    case select = "select"
    case multiSelect = "multi_select"
    case date = "date"
    case number = "number"
    case url = "url"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "单行文本"
        case .note: "多行备注"
        case .select: "单选标签"
        case .multiSelect: "多选标签"
        case .date: "日期时间"
        case .number: "数字"
        case .url: "跳转链接"
        }
    }

    var icon: String {
        switch self {
        case .text: "textformat"
        case .note: "text.alignleft"
        case .select: "tag"
        case .multiSelect: "list.bullet.rectangle"
        case .date: "calendar"
        case .number: "number"
        case .url: "link"
        }
    }
}

struct JobBoardOption: Codable, Equatable, Identifiable, Hashable, Sendable {
    var id: String
    var label: String
    var color: String
    var stage: String? = nil

    var palette: JobBoardPalette { JobBoardPalette.resolve(color) }
    var resolvedStage: JobBoardStage { JobBoardStage.resolve(stage, fallbackID: id) }
}

struct JobBoardSheet: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var color: String
    var defaultJobType: String? = nil
    var defaults: [String: String]? = nil

    var palette: JobBoardPalette { JobBoardPalette.resolve(color) }

    func defaultValue(for key: String) -> String {
        if let raw = defaults?[key], !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return JobBoardSchema.resolveDefaultToken(raw)
        }
        if key == "jobType", let jt = defaultJobType, !jt.isEmpty {
            return jt
        }
        return ""
    }
}

struct JobBoardField: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var kind: String
    var sheetId: String? = nil
    var defaultValue: String? = nil
    var options: [JobBoardOption]? = nil

    var fieldKind: JobBoardFieldKind { JobBoardFieldKind(rawValue: kind) ?? .text }
    var isOptionKind: Bool { fieldKind == .select || fieldKind == .multiSelect }
    var resolvedOptions: [JobBoardOption] { options ?? [] }

    func option(for value: String?) -> JobBoardOption? {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return resolvedOptions.first { $0.id == key || $0.label == key }
            ?? JobBoardOption(id: key, label: key, color: JobBoardPalette.stable(for: key).rawValue)
    }

    func resolveMultiOptions(for value: String?) -> [JobBoardOption] {
        JobBoardSchema.resolveMultiOptions(values: JobBoardSchema.parseMultiValues(value), in: resolvedOptions)
    }
}

struct JobApplicationTimelineEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var date: String
    var label: String
    var statusId: String? = nil
    var outcome: String? = nil // nil | "pending" | "pass" | "fail" | "declined"
    var note: String? = nil
    var personalInterviewId: String? = nil

    var isPending: Bool { outcome == "pending" }
    var isPass: Bool { outcome == "pass" }
    var isFail: Bool { outcome == "fail" }
    var isDeclined: Bool { outcome == "declined" }
    var outcomeTitle: String? {
        switch outcome {
        case "pending": "待结果"
        case "pass": "通过"
        case "fail": "挂"
        case "declined": "已拒绝"
        default: nil
        }
    }

    static func normalizedOutcome(_ raw: String?) -> String? {
        let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch clean {
        case "pending", "pass", "fail", "declined": return clean
        default: return nil
        }
    }
}

struct JobApplicationRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var sheetId: String
    var company: String
    var department: String? = nil
    var role: String
    var location: String? = nil
    var status: String? = nil
    var appliedDate: String? = nil
    var nextInterviewDate: String? = nil
    var channel: String? = nil
    var url: String? = nil
    var notes: String? = nil
    var jdId: String? = nil
    var customFields: [String: String]? = nil
    var timeline: [JobApplicationTimelineEntry]? = nil
    var createdAt: String
    var updatedAt: String

    var sortedTimeline: [JobApplicationTimelineEntry] {
        JobBoardSchema.sortTimelineEntries(timeline ?? [], board: nil)
    }

    var displayTitle: String {
        let c = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = role.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty { return r.isEmpty ? "未命名投递" : r }
        return r.isEmpty ? c : "\(c) · \(r)"
    }
}

enum JobBoardRowDensity: String, CaseIterable, Identifiable, Sendable {
    case compact = "compact"
    case normal = "normal"
    case tall = "tall"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "紧凑"
        case .normal: "适中"
        case .tall: "宽松"
        }
    }

    var rowHeight: CGFloat {
        switch self {
        case .compact: 34
        case .normal: 42
        case .tall: 56
        }
    }

    var textLineLimit: Int { self == .tall ? 2 : 1 }

    static func resolve(_ raw: String?) -> JobBoardRowDensity {
        JobBoardRowDensity(rawValue: (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? .normal
    }
}

struct JobBoardSchema: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var sheets: [JobBoardSheet]
    var statusOptions: [JobBoardOption]
    var channelOptions: [JobBoardOption]
    var locationOptions: [JobBoardOption]? = nil
    var jobTypeOptions: [JobBoardOption]
    var customFields: [JobBoardField]
    var records: [JobApplicationRecord]? = nil
    var columnLabels: [String: String]? = nil
    var hiddenColumns: [String]? = nil
    var columnWidths: [String: Int]? = nil
    var columnOrder: [String]? = nil
    var rowDensity: String? = nil
    var sortKey: String? = nil
    var sortAscending: Bool? = nil
    var filters: [JobBoardFilter]? = nil
    var updatedAt: String? = nil

    var resolvedRowDensity: JobBoardRowDensity { JobBoardRowDensity.resolve(rowDensity) }

    var resolvedSortKey: String {
        let k = (sortKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return "updated" }
        if k.hasPrefix("cf:") {
            let fid = String(k.dropFirst(3))
            if !customFields.contains(where: { $0.id == fid }) { return "updated" }
        }
        return k
    }

    var resolvedSortAscending: Bool {
        let k = (sortKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if k.hasPrefix("cf:") && resolvedSortKey == "updated" { return false }
        return sortAscending ?? false
    }

    func columnWidth(for key: String, fallback: CGFloat) -> CGFloat {
        guard let saved = columnWidths?[key], saved >= 60, saved <= 560 else { return fallback }
        return CGFloat(saved)
    }

    static let reorderableBuiltInColumns = ["status", "location", "channel", "appliedDate", "url", "notes"]

    func orderedColumnKeys(visibleCustomFields: [JobBoardField]) -> [String] {
        let builtIns = Self.reorderableBuiltInColumns.filter { !isColumnHidden($0) }
        let customs = visibleCustomFields.map { "cf:\($0.id)" }
        let available = builtIns + customs
        let availableSet = Set(available)
        guard let saved = columnOrder, !saved.isEmpty else { return available }
        var out: [String] = []
        var seen: Set<String> = []
        for k in saved where availableSet.contains(k) && seen.insert(k).inserted {
            out.append(k)
        }
        for k in available where seen.insert(k).inserted {
            out.append(k)
        }
        return out
    }

    var allRecords: [JobApplicationRecord] { records ?? [] }
    var resolvedLocationOptions: [JobBoardOption] {
        let list = locationOptions ?? []
        return list.isEmpty ? Self.defaultLocationOptions : list
    }

    static let defaultLocationOptions: [JobBoardOption] = [
        JobBoardOption(id: "北京", label: "北京", color: "orange"),
        JobBoardOption(id: "上海", label: "上海", color: "blue"),
        JobBoardOption(id: "深圳", label: "深圳", color: "teal"),
        JobBoardOption(id: "杭州", label: "杭州", color: "green"),
        JobBoardOption(id: "广州", label: "广州", color: "amber"),
        JobBoardOption(id: "成都", label: "成都", color: "purple"),
        JobBoardOption(id: "南京", label: "南京", color: "pink"),
        JobBoardOption(id: "武汉", label: "武汉", color: "indigo"),
        JobBoardOption(id: "西安", label: "西安", color: "red"),
        JobBoardOption(id: "远程", label: "远程", color: "gray")
    ]

    func columnTitle(for key: String, fallback: String) -> String {
        let custom = (columnLabels?[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? fallback : custom
    }

    func isColumnHidden(_ key: String) -> Bool {
        (hiddenColumns ?? []).contains(key)
    }

    static let fileRelativePath = "data/job_board.json"
    static let todayToken = "@today"

    static var defaultBoard: JobBoardSchema {
        JobBoardSchema(
            schemaVersion: 1,
            sheets: [
                JobBoardSheet(id: "sheet-summer", name: "暑期实习", color: "blue", defaultJobType: "summer_intern",
                              defaults: ["status": "applied", "appliedDate": todayToken]),
                JobBoardSheet(id: "sheet-daily", name: "日常实习", color: "teal", defaultJobType: "daily_intern",
                              defaults: ["status": "applied", "appliedDate": todayToken]),
                JobBoardSheet(id: "sheet-autumn", name: "秋招", color: "purple", defaultJobType: "autumn_campus",
                              defaults: ["status": "applied", "appliedDate": todayToken])
            ],
            statusOptions: [
                JobBoardOption(id: "planned", label: "待投递", color: "gray", stage: "planned"),
                JobBoardOption(id: "applied", label: "已投递", color: "blue", stage: "applied"),
                JobBoardOption(id: "written_test", label: "笔试测评", color: "indigo", stage: "in_progress"),
                JobBoardOption(id: "interview_1", label: "一面", color: "purple", stage: "interview"),
                JobBoardOption(id: "interview_2", label: "二面", color: "pink", stage: "interview"),
                JobBoardOption(id: "interview_3", label: "三面", color: "orange", stage: "interview"),
                JobBoardOption(id: "hr", label: "HR面", color: "amber", stage: "interview"),
                JobBoardOption(id: "offer", label: "Offer", color: "green", stage: "offer"),
                JobBoardOption(id: "rejected", label: "未通过", color: "red", stage: "closed")
            ],
            channelOptions: [
                JobBoardOption(id: "官网", label: "官网", color: "blue"),
                JobBoardOption(id: "内推", label: "内推", color: "green"),
                JobBoardOption(id: "Boss直聘", label: "Boss直聘", color: "teal"),
                JobBoardOption(id: "实习僧", label: "实习僧", color: "orange"),
                JobBoardOption(id: "牛客", label: "牛客", color: "purple"),
                JobBoardOption(id: "猎聘", label: "猎聘", color: "amber")
            ],
            locationOptions: defaultLocationOptions,
            jobTypeOptions: [
                JobBoardOption(id: "summer_intern", label: "暑期实习", color: "blue"),
                JobBoardOption(id: "daily_intern", label: "日常实习", color: "teal"),
                JobBoardOption(id: "autumn_campus", label: "秋招", color: "purple"),
                JobBoardOption(id: "spring_campus", label: "春招", color: "pink"),
                JobBoardOption(id: "social", label: "社招", color: "orange"),
                JobBoardOption(id: "other", label: "其他", color: "gray")
            ],
            customFields: [],
            records: []
        )
    }
}

extension JobBoardSchema {
    static func fileURL(in libraryRoot: URL) -> URL {
        libraryRoot.appendingPathComponent(fileRelativePath)
    }

    static func normalized(_ input: JobBoardSchema) -> JobBoardSchema {
        let def = defaultBoard
        var out = input
        if out.schemaVersion <= 0 { out.schemaVersion = 1 }
        if out.sheets.isEmpty { out.sheets = def.sheets }
        if out.statusOptions.isEmpty { out.statusOptions = def.statusOptions }
        for idx in out.statusOptions.indices {
            if out.statusOptions[idx].id == "rejected", out.statusOptions[idx].label == "已结束" {
                out.statusOptions[idx].label = "未通过"
            }
        }
        if out.channelOptions.isEmpty { out.channelOptions = def.channelOptions }
        if (out.locationOptions ?? []).isEmpty { out.locationOptions = def.locationOptions }
        if out.jobTypeOptions.isEmpty { out.jobTypeOptions = def.jobTypeOptions }
        if out.records == nil { out.records = [] }
        // Reconcile same-day timeline inversions, declined-offer stage, and unbound custom labels.
        if var recs = out.records {
            for idx in recs.indices {
                guard let tl = recs[idx].timeline, !tl.isEmpty else { continue }
                let sorted = out.sortTimeline(tl)
                let orderChanged = sorted.map(\.id) != tl.map(\.id)
                if orderChanged {
                    let healed = out.autoPassPrecedingTimelineNodes(sorted)
                    recs[idx].timeline = healed
                    let nextStatus = out.deriveStatusID(from: healed, fallback: recs[idx].status ?? "applied")
                    recs[idx].status = nextStatus
                    let nextStage = out.resolveStatusOption(for: nextStatus).resolvedStage
                    if nextStage == .closed || nextStage == .offer {
                        recs[idx].nextInterviewDate = nil
                    }
                    continue
                }
                guard let last = sorted.last else { continue }
                let curStage = out.resolveStatusOption(for: recs[idx].status).resolvedStage
                if last.isDeclined,
                   let lastOpt = out.statusOption(for: last),
                   lastOpt.resolvedStage == .offer,
                   curStage == .closed {
                    recs[idx].status = lastOpt.id
                    continue
                }
                guard (last.statusId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                if curStage == .closed || curStage == .offer { continue }
                if out.inferStatusID(forLabel: last.label, outcome: last.outcome) != nil {
                    recs[idx].status = out.deriveStatusID(from: sorted, fallback: recs[idx].status ?? "applied")
                }
            }
            out.records = recs
        }
        return out
    }

    static func load(from libraryRoot: URL) -> JobBoardSchema {
        let url = fileURL(in: libraryRoot)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(JobBoardSchema.self, from: data) else {
            return .defaultBoard
        }
        return normalized(decoded)
    }

    static func save(_ board: JobBoardSchema, to libraryRoot: URL) throws {
        let url = fileURL(in: libraryRoot)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var copy = normalized(board)
        copy.updatedAt = InterviewClock.timestamp()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(copy).write(to: url, options: .atomic)
    }

    static func resolveDefaultToken(_ raw: String?) -> String {
        let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if clean == todayToken { return InterviewClock.day() }
        return clean
    }

    static func normalizedURL(_ raw: String?) -> URL? {
        let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let candidate: String
        if clean.contains("://") {
            candidate = clean
        } else {
            candidate = "https://\(clean)"
        }
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              !(url.host ?? "").isEmpty else {
            return nil
        }
        return url
    }

    static func shortURLTitle(_ raw: String?) -> String {
        guard let url = normalizedURL(raw) else {
            let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? "" : clean
        }
        let host = (url.host ?? "").replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
        return host.isEmpty ? "打开链接" : host
    }

    func resolveSheetID(for item: JobApplicationRecord) -> String {
        if !item.sheetId.isEmpty, sheets.contains(where: { $0.id == item.sheetId }) {
            return item.sheetId
        }
        return sheets.first?.id ?? ""
    }

    func sheet(for id: String?) -> JobBoardSheet? {
        guard let id, !id.isEmpty else { return nil }
        return sheets.first { $0.id == id }
    }

    static let offerDeclinedStatusToken = "__offer_declined__"

    var statusMenuOptions: [JobBoardOption] {
        let hasCustomDeclinedOffer = statusOptions.contains {
            let l = $0.label.lowercased()
            return (l.contains("offer") || l.contains("录用")) && l.contains("拒")
        }
        guard !hasCustomDeclinedOffer else { return statusOptions }
        var out: [JobBoardOption] = []
        var inserted = false
        for opt in statusOptions {
            out.append(opt)
            if !inserted && opt.resolvedStage == .offer {
                out.append(JobBoardOption(
                    id: Self.offerDeclinedStatusToken,
                    label: "\(opt.label)·已拒绝",
                    color: JobBoardPalette.gray.rawValue,
                    stage: JobBoardStage.offer.rawValue
                ))
                inserted = true
            }
        }
        if !inserted {
            out.append(JobBoardOption(
                id: Self.offerDeclinedStatusToken,
                label: "Offer·已拒绝",
                color: JobBoardPalette.gray.rawValue,
                stage: JobBoardStage.offer.rawValue
            ))
        }
        return out
    }

    func sortTimeline(_ timeline: [JobApplicationTimelineEntry]) -> [JobApplicationTimelineEntry] {
        Self.sortTimelineEntries(timeline, board: self)
    }

    static func sortTimelineEntries(
        _ timeline: [JobApplicationTimelineEntry],
        board: JobBoardSchema?
    ) -> [JobApplicationTimelineEntry] {
        guard timeline.count > 1 else { return timeline }
        struct Meta {
            let entry: JobApplicationTimelineEntry
            let dayKey: String
            let timeMinutes: Double?
            let rank: Int?
        }
        func entryRank(_ e: JobApplicationTimelineEntry) -> Int? {
            if let board, let opt = board.statusOption(for: e) {
                switch opt.resolvedStage {
                case .planned: return 0
                case .applied: return 10
                case .inProgress: return board.isWrittenTestEntry(e, option: opt) ? 25 : 20
                case .interview:
                    if opt.id == "interview_1" { return 31 }
                    if opt.id == "interview_2" { return 32 }
                    if opt.id == "interview_3" { return 33 }
                    if opt.id == "hr" { return 34 }
                    return 35
                case .offer: return 50
                case .closed: return 60
                }
            }
            let sid = (e.statusId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let l = e.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if sid == "planned" || l.contains("待投递") { return 0 }
            if sid == "applied" || l.contains("投递") { return 10 }
            if sid == "written_test" || l.contains("笔试") || l.contains("测评") || l.contains("机试") { return 25 }
            if l.contains("初筛") || l.contains("评估") { return 20 }
            if sid == "interview_1" || l.contains("一面") { return 31 }
            if sid == "interview_2" || l.contains("二面") || l.contains("复试") { return 32 }
            if sid == "interview_3" || l.contains("三面") || l.contains("终面") { return 33 }
            if sid == "hr" || l.contains("hr") { return 34 }
            if l.contains("面试") || l.contains("技术面") || l.contains("主管面") || l.contains("加面") { return 35 }
            if sid == "offer" || l.contains("offer") || l.contains("录用") || l.contains("意向") { return 50 }
            if sid == "rejected" || l.contains("已结束") || l.contains("未通过") || l.contains("淘汰") { return 60 }
            return nil
        }
        let metas: [Meta] = timeline.map { e in
            let s = e.date.trimmingCharacters(in: .whitespacesAndNewlines)
            let day = s.count >= 10 ? String(s.prefix(10)) : s
            var mins: Double? = nil
            if s.count > 10, let sp = s.firstIndex(of: " ") {
                let tParts = s[s.index(after: sp)...].trimmingCharacters(in: .whitespaces).split(separator: ":")
                if tParts.count >= 2, let h = Int(tParts[0]), let m = Int(tParts[1]), (0...23).contains(h), (0...59).contains(m) {
                    mins = Double(h * 60 + m)
                }
            }
            return Meta(entry: e, dayKey: day, timeMinutes: mins, rank: entryRank(e))
        }
        let uniqueDays = Array(Set(metas.map(\.dayKey))).sorted()
        var result: [JobApplicationTimelineEntry] = []
        result.reserveCapacity(timeline.count)
        for day in uniqueDays {
            let group = metas.filter { $0.dayKey == day }
            if group.count <= 1 || !group.contains(where: { $0.timeMinutes != nil }) {
                result.append(contentsOf: group.map(\.entry))
                continue
            }
            let virtuals: [Double] = group.enumerated().map { idx, m in
                if let tm = m.timeMinutes { return tm }
                if let r = m.rank, r <= 20 { return -100 + Double(r) }
                if let r = m.rank, r >= 50 { return 1500 + Double(r) }
                let afterTimed = m.rank.flatMap { r in
                    group.compactMap { ($0.rank != nil && $0.rank! < r) ? $0.timeMinutes : nil }.max()
                }
                let beforeTimed = m.rank.flatMap { r in
                    group.compactMap { ($0.rank != nil && $0.rank! > r) ? $0.timeMinutes : nil }.min()
                }
                if let a = afterTimed, let b = beforeTimed, a < b { return (a + b) / 2.0 }
                if let a = afterTimed { return a + 0.5 }
                if let b = beforeTimed { return b - 0.5 }
                if let prev = group[..<idx].last(where: { $0.timeMinutes != nil })?.timeMinutes { return prev + 0.5 }
                if let next = group[(idx + 1)...].first(where: { $0.timeMinutes != nil })?.timeMinutes { return next - 0.5 }
                return 720
            }
            let orderedIdx = group.indices.sorted { i, j in
                virtuals[i] != virtuals[j] ? virtuals[i] < virtuals[j] : i < j
            }
            for i in orderedIdx { result.append(group[i].entry) }
        }
        return result
    }

    func resolveStatusOption(for raw: String?) -> JobBoardOption {
        let key = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty, let match = statusOptions.first(where: { $0.id == key || $0.label == key }) {
            return match
        }
        let parsed = JobApplicationStatus.parse(key)
        if let match = statusOptions.first(where: { $0.id == parsed.rawValue }) {
            return match
        }
        return statusOptions.first ?? JobBoardOption(id: "planned", label: "待投递", color: "gray", stage: "planned")
    }

    struct ResolvedDisplayStatus {
        let option: JobBoardOption
        let dotPalette: JobBoardPalette?
    }

    func isWrittenTestEntry(_ entry: JobApplicationTimelineEntry, option: JobBoardOption? = nil) -> Bool {
        let opt = option ?? statusOption(for: entry)
        if opt?.id == "written_test" { return true }
        return entry.label.contains("笔试") || entry.label.contains("测评") || entry.label.contains("机试")
    }

    private func formatFailedStageLabel(_ rawLabel: String, option: JobBoardOption?) -> String {
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "已投递" || trimmed == "投递" || (option?.resolvedStage == .applied && (trimmed.isEmpty || trimmed == option?.label)) {
            return "投递挂"
        }
        return trimmed.hasSuffix("挂") ? trimmed : "\(trimmed)挂"
    }

    /// Unified Style-B single-capsule presentation for any timeline node (used across table, inspector timeline, and widget).
    func resolvedTimelineEntryBadge(
        _ entry: JobApplicationTimelineEntry,
        now: Date = Date()
    ) -> (label: String, palette: JobBoardPalette, dotPalette: JobBoardPalette?) {
        let opt = statusOption(for: entry)
        let rawLbl = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLbl: String
        if rawLbl == "已结束", (entry.statusId == "rejected" || opt?.id == "rejected") {
            normalizedLbl = opt?.label ?? "未通过"
        } else {
            normalizedLbl = rawLbl
        }
        let base = normalizedLbl.isEmpty ? (opt?.label ?? "进度") : normalizedLbl
        if entry.isDeclined {
            let text = base.contains("拒绝") ? base : "\(base)·已拒绝"
            return (text, .gray, nil)
        }
        if entry.isFail {
            if opt?.resolvedStage == .closed || base == "未通过" || base == "已结束" {
                return (base, .red, nil)
            }
            return (formatFailedStageLabel(base, option: opt), .red, nil)
        }
        let pal = paletteForTimelineEntry(entry)
        if entry.isPass {
            let entryStage = statusOption(for: entry)?.resolvedStage
            if entryStage == .offer {
                let text = base.contains("接受") ? base : "\(base)·已接受"
                return (text, pal, .green)
            }
            let text = base.hasSuffix("通过") ? base : "\(base)通过"
            return (text, pal, .green)
        }
        if isTimelineEntryAwaitingResult(entry, now: now) {
            let text = base.contains("待结果") ? base : "\(base)·待结果"
            return (text, pal, .amber)
        }
        return (base, pal, nil)
    }

    func isTimelineEntryAwaitingResult(
        _ entry: JobApplicationTimelineEntry,
        stage: JobBoardStage? = nil,
        now: Date = Date()
    ) -> Bool {
        if entry.isPending { return true }
        guard entry.outcome == nil else { return false }
        let opt = statusOption(for: entry)
        let resolvedStage = stage ?? opt?.resolvedStage
        guard resolvedStage == .interview || (resolvedStage == .inProgress && isWrittenTestEntry(entry, option: opt)) else {
            return false
        }
        let d = entry.date.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !d.isEmpty else { return false }
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let today = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
        let nowFull = String(format: "%@ %02d:%02d", today, c.hour ?? 0, c.minute ?? 0)
        return d.count > 10 ? d < nowFull : d < today
    }

    struct SummaryStatusPill: Identifiable, Equatable {
        let id: String
        let label: String
        let palette: JobBoardPalette
        let count: Int
        let filterValues: [String]
    }

    func isWrittenTestOption(_ opt: JobBoardOption) -> Bool {
        if opt.id == "written_test" { return true }
        return opt.label.contains("笔试") || opt.label.contains("测评") || opt.label.contains("机试")
    }

    func isScreeningStatusOption(_ opt: JobBoardOption) -> Bool {
        opt.resolvedStage == .inProgress && !isWrittenTestOption(opt)
    }

    /// Aggregates同质 resume-screening options (评估 / 初筛 / 复筛 etc., excluding written tests) into one 1-click summary pill.
    func summaryStatusPills(in rows: [JobApplicationRecord]) -> [SummaryStatusPill] {
        let allScreeningOpts = statusOptions.filter { isScreeningStatusOption($0) }
        let allScreeningIDs = allScreeningOpts.map(\.id)
        var countsByID: [String: Int] = [:]
        for r in rows {
            let sid = resolveStatusOption(for: r.status).id
            countsByID[sid, default: 0] += 1
        }
        let activeScreeningOpts = allScreeningOpts.filter { (countsByID[$0.id] ?? 0) > 0 }
        let screeningTotal = activeScreeningOpts.reduce(0) { $0 + (countsByID[$1.id] ?? 0) }

        var out: [SummaryStatusPill] = []
        var emittedScreening = false
        for opt in statusOptions {
            if isScreeningStatusOption(opt) {
                guard !emittedScreening else { continue }
                emittedScreening = true
                guard screeningTotal > 0, let firstActive = activeScreeningOpts.first else { continue }
                let label: String
                if activeScreeningOpts.count == 1 {
                    label = firstActive.label
                } else if activeScreeningOpts.count == 2,
                          activeScreeningOpts[0].label.count <= 3,
                          activeScreeningOpts[1].label.count <= 3 {
                    label = "\(activeScreeningOpts[0].label)/\(activeScreeningOpts[1].label)"
                } else {
                    let hasEval = activeScreeningOpts.contains { $0.label.contains("评") }
                    let hasScreen = activeScreeningOpts.contains { $0.label.contains("筛") }
                    label = (hasEval && hasScreen) ? "初筛/评估" : (hasScreen ? "简历筛选" : "\(firstActive.label)/筛评")
                }
                out.append(SummaryStatusPill(
                    id: "group:screening",
                    label: label,
                    palette: firstActive.palette,
                    count: screeningTotal,
                    filterValues: allScreeningIDs
                ))
            } else {
                let c = countsByID[opt.id] ?? 0
                if c > 0 {
                    out.append(SummaryStatusPill(
                        id: opt.id,
                        label: opt.label,
                        palette: opt.palette,
                        count: c,
                        filterValues: [opt.id]
                    ))
                }
            }
        }
        return out
    }

    func isDeclinedOffer(_ item: JobApplicationRecord) -> Bool {
        guard resolveStatusOption(for: item.status).resolvedStage == .offer else { return false }
        return sortTimeline(item.timeline ?? []).last?.isDeclined == true
    }

    func resolvedDisplayStatusOption(for item: JobApplicationRecord, now: Date = Date()) -> JobBoardOption {
        resolvedDisplayStatus(for: item, now: now).option
    }

    func resolvedDisplayStatus(for item: JobApplicationRecord, now: Date = Date()) -> ResolvedDisplayStatus {
        let base = resolveStatusOption(for: item.status)
        let tl = sortTimeline(item.timeline ?? [])
        if base.resolvedStage == .closed {
            if let declined = tl.last(where: { $0.isDeclined }) {
                let lbl = declined.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let display = lbl.isEmpty ? "已拒绝" : (lbl.contains("拒绝") ? lbl : "\(lbl)·已拒绝")
                return ResolvedDisplayStatus(
                    option: JobBoardOption(id: base.id, label: display, color: JobBoardPalette.gray.rawValue, stage: base.stage),
                    dotPalette: nil
                )
            }
            if let failed = tl.last(where: { entry in
                guard entry.isFail else { return false }
                let opt = statusOption(for: entry)
                if opt?.resolvedStage == .closed { return false }
                let lbl = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
                return !lbl.isEmpty && lbl != base.label && lbl != "已结束" && lbl != "未通过"
            }) {
                let opt = statusOption(for: failed)
                let lbl = failed.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let display = formatFailedStageLabel(lbl, option: opt)
                return ResolvedDisplayStatus(
                    option: JobBoardOption(id: base.id, label: display, color: base.color, stage: base.stage),
                    dotPalette: nil
                )
            }
            // If ended via a separate dated closed node (e.g. 11号评估 -> 21号已结束), derive "<prevStage>挂"
            if base.id == "rejected" {
                if let prev = tl.last(where: { entry in
                    let opt = statusOption(for: entry)
                    if let st = opt?.resolvedStage {
                        return st == .inProgress || st == .interview
                    }
                    let lbl = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !lbl.isEmpty && lbl != base.label && lbl != "已结束" && lbl != "未通过"
                }) {
                    let opt = statusOption(for: prev)
                    let lbl = prev.label.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !lbl.isEmpty && lbl != base.label {
                        let display = formatFailedStageLabel(lbl, option: opt)
                        return ResolvedDisplayStatus(
                            option: JobBoardOption(id: base.id, label: display, color: base.color, stage: base.stage),
                            dotPalette: nil
                        )
                    }
                }
                let hasAppliedStage = tl.contains(where: { statusOption(for: $0)?.resolvedStage == .applied })
                    || !(item.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if hasAppliedStage {
                    return ResolvedDisplayStatus(
                        option: JobBoardOption(id: base.id, label: "投递挂", color: base.color, stage: base.stage),
                        dotPalette: nil
                    )
                }
            }
        } else if base.resolvedStage == .offer {
            if let last = tl.last {
                let lbl = last.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let offerBase = lbl.isEmpty ? base.label : lbl
                if last.isDeclined {
                    let text = offerBase.contains("拒绝") ? offerBase : "\(offerBase)·已拒绝"
                    return ResolvedDisplayStatus(
                        option: JobBoardOption(id: Self.offerDeclinedStatusToken, label: text, color: JobBoardPalette.gray.rawValue, stage: base.stage),
                        dotPalette: nil
                    )
                }
                if last.isPass {
                    let text = offerBase.contains("接受") ? offerBase : "\(offerBase)·已接受"
                    return ResolvedDisplayStatus(
                        option: JobBoardOption(id: base.id, label: text, color: base.color, stage: base.stage),
                        dotPalette: .green
                    )
                }
                if last.isPending {
                    let text = offerBase.contains("待结果") ? offerBase : "\(offerBase)·待结果"
                    return ResolvedDisplayStatus(
                        option: JobBoardOption(id: base.id, label: text, color: base.color, stage: base.stage),
                        dotPalette: .amber
                    )
                }
            }
        } else {
            if let last = tl.last {
                let lbl = last.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let lastOpt = statusOption(for: last)
                let unbound = (last.statusId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let isAligned = lastOpt?.id == base.id || last.label == base.label
                let isUnmapped = lastOpt == nil
                if !lbl.isEmpty && (isAligned || unbound || isUnmapped) {
                    let target = (unbound ? lastOpt : nil) ?? base
                    let targetStage = target.resolvedStage
                    if targetStage != .closed && targetStage != .offer && (isUnmapped || targetStage != .planned) {
                        if last.isPass {
                            let display = lbl.hasSuffix("通过") ? lbl : "\(lbl)通过"
                            return ResolvedDisplayStatus(
                                option: JobBoardOption(id: target.id, label: display, color: target.color, stage: target.stage),
                                dotPalette: .green
                            )
                        }
                        if isTimelineEntryAwaitingResult(last, stage: targetStage, now: now) {
                            let display = lbl.contains("待结果") ? lbl : "\(lbl)·待结果"
                            return ResolvedDisplayStatus(
                                option: JobBoardOption(id: target.id, label: display, color: target.color, stage: target.stage),
                                dotPalette: .amber
                            )
                        }
                        if lbl != target.label {
                            return ResolvedDisplayStatus(
                                option: JobBoardOption(id: target.id, label: lbl, color: target.color, stage: target.stage),
                                dotPalette: nil
                            )
                        }
                        if target.id != base.id {
                            return ResolvedDisplayStatus(option: target, dotPalette: nil)
                        }
                    }
                }
            } else if base.resolvedStage == .interview,
                      let nextRaw = item.nextInterviewDate?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !nextRaw.isEmpty {
                let synthetic = JobApplicationTimelineEntry(id: "next", date: Self.normalizeTimelineDate(nextRaw), label: base.label, statusId: base.id)
                if isTimelineEntryAwaitingResult(synthetic, stage: .interview, now: now) {
                    return ResolvedDisplayStatus(
                        option: JobBoardOption(id: base.id, label: "\(base.label)·待结果", color: base.color, stage: base.stage),
                        dotPalette: .amber
                    )
                }
            }
        }
        return ResolvedDisplayStatus(option: base, dotPalette: nil)
    }

    func statusOption(for entry: JobApplicationTimelineEntry) -> JobBoardOption? {
        if let sid = entry.statusId, !sid.isEmpty,
           let hit = statusOptions.first(where: { $0.id == sid }) {
            return hit
        }
        let lbl = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = statusOptions.first(where: { $0.label == lbl || $0.id == lbl }) {
            return exact
        }
        if let inferred = inferStatusID(forLabel: lbl, outcome: nil),
           let hit = statusOptions.first(where: { $0.id == inferred }) {
            return hit
        }
        return nil
    }

    func deriveStatusID(from timeline: [JobApplicationTimelineEntry], fallback: String) -> String {
        let sorted = sortTimeline(timeline)
        guard !sorted.isEmpty else { return fallback }
        let closedID = statusOptions.first { $0.resolvedStage == .closed }?.id ?? "rejected"
        for entry in sorted.reversed() {
            let opt = statusOption(for: entry)
            let st = opt?.resolvedStage
            if let opt, st == .closed { return opt.id }
            if entry.isFail { return closedID }
            if entry.isDeclined {
                if let opt, st == .offer { return opt.id }
                return closedID
            }
            if let opt { return opt.id }
        }
        return fallback
    }

    struct TimelineColumnDisplay {
        let primaryText: String
        let upcomingLabel: String?
        let isUpcoming: Bool
        let isClosed: Bool
        let sortDate: String
        let tooltip: String
        let targetTimelineEntryID: String?
    }

    /// Apply an inline date/time edit from the table's "时间" column to the displayed timeline node or fallback appliedDate.
    func applyInlineDateEdit(
        to row: inout JobApplicationRecord,
        targetTimelineEntryID: String?,
        newDate: String
    ) {
        let trimmed = newDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if let entryID = targetTimelineEntryID,
           var tl = row.timeline,
           let idx = tl.firstIndex(where: { $0.id == entryID }) {
            guard !trimmed.isEmpty else { return }
            tl[idx].date = Self.normalizeTimelineDate(trimmed)
            tl = sortTimeline(tl)
            row.timeline = tl
            row.status = deriveStatusID(from: tl, fallback: row.status ?? "applied")
            if let appliedNode = tl.first(where: { $0.statusId == "applied" || $0.label.contains("投递") }) ?? tl.first {
                row.appliedDate = String(appliedNode.date.prefix(10))
            }
            return
        }
        row.appliedDate = trimmed.isEmpty ? nil : Self.normalizeTimelineDate(trimmed)
    }

    /// Automatically mark earlier unsettled nodes as "pass" once a subsequent non-closed, non-planned node exists.
    func autoPassPrecedingTimelineNodes(_ timeline: [JobApplicationTimelineEntry]) -> [JobApplicationTimelineEntry] {
        var tl = sortTimeline(timeline)
        guard tl.count >= 2 else { return tl }
        var hasActiveSuccessor = false
        for idx in stride(from: tl.count - 1, through: 0, by: -1) {
            let stage = statusOption(for: tl[idx])?.resolvedStage
            if hasActiveSuccessor,
               (tl[idx].outcome == nil || tl[idx].isPending),
               stage != .closed && stage != .offer && stage != .planned {
                tl[idx].outcome = "pass"
            }
            if stage == .offer || (stage != .closed && stage != .planned && !tl[idx].isDeclined) {
                hasActiveSuccessor = true
            }
        }
        return tl
    }

    func applyStatusSelection(to row: inout JobApplicationRecord, statusToken: String, today: String) {
        if statusToken == Self.offerDeclinedStatusToken {
            let offerOpt = statusOptions.first(where: { $0.resolvedStage == .offer })
                ?? JobBoardOption(id: "offer", label: "Offer", color: "green", stage: "offer")
            row.status = offerOpt.id
            row.nextInterviewDate = nil
            if (row.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                row.appliedDate = today
            }
            var tl = sortTimeline(row.timeline ?? [])
            if let lastIdx = tl.indices.last, statusOption(for: tl[lastIdx])?.resolvedStage == .offer {
                tl[lastIdx].outcome = "declined"
                row.timeline = autoPassPrecedingTimelineNodes(tl)
            } else {
                let lastDay = tl.last.map { String($0.date.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10)) } ?? ""
                let effDay = lastDay > today ? lastDay : today
                tl.append(JobApplicationTimelineEntry(
                    id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
                    date: effDay,
                    label: offerOpt.label,
                    statusId: offerOpt.id,
                    outcome: "declined"
                ))
                row.timeline = autoPassPrecedingTimelineNodes(tl)
            }
            return
        }
        let opt = resolveStatusOption(for: statusToken)
        let changed = row.status != opt.id
        row.status = opt.id
        if opt.resolvedStage == .offer || opt.resolvedStage == .closed {
            row.nextInterviewDate = nil
        }
        if opt.resolvedStage != .planned && (row.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            row.appliedDate = today
        }
        if opt.resolvedStage == .offer,
           var tl = row.timeline, !tl.isEmpty {
            tl = sortTimeline(tl)
            if let lastIdx = tl.indices.last,
               statusOption(for: tl[lastIdx])?.resolvedStage == .offer,
               tl[lastIdx].isDeclined {
                tl[lastIdx].outcome = nil
                row.timeline = tl
                return
            }
        }
        if changed {
            row.timeline = syncTimelineForStatusChange(row.timeline, to: opt, today: today)
        }
    }

    struct EditableStatusOutcomeContext: Equatable {
        let targetEntryID: String?
        let stageLabel: String
        let isOfferStage: Bool
        let currentOutcome: String?
        let isAutoAwaiting: Bool

        var effectiveOutcome: String? {
            currentOutcome ?? (isAutoAwaiting ? "pending" : nil)
        }
    }

    private func isTimelineEntryPastAwaiting(
        _ entry: JobApplicationTimelineEntry,
        stage: JobBoardStage? = nil,
        now: Date = Date()
    ) -> Bool {
        var probe = entry
        probe.outcome = nil
        return isTimelineEntryAwaitingResult(probe, stage: stage, now: now)
    }

    func editableStatusOutcomeContext(
        for item: JobApplicationRecord,
        now: Date = Date()
    ) -> EditableStatusOutcomeContext? {
        let base = resolveStatusOption(for: item.status)
        if base.resolvedStage == .planned { return nil }
        let tl = sortTimeline(item.timeline ?? [])

        if base.resolvedStage == .closed {
            guard let last = tl.last else { return nil }
            let lastOpt = statusOption(for: last)
            if lastOpt?.resolvedStage == .closed { return nil }
            guard last.isFail || last.isDeclined else { return nil }
            let lbl = last.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let stage = lastOpt?.resolvedStage
            return EditableStatusOutcomeContext(
                targetEntryID: last.id,
                stageLabel: lbl.isEmpty ? (lastOpt?.label ?? base.label) : lbl,
                isOfferStage: stage == .offer,
                currentOutcome: last.outcome,
                isAutoAwaiting: isTimelineEntryPastAwaiting(last, stage: stage, now: now)
            )
        }

        if base.resolvedStage == .offer {
            if let last = tl.last,
               statusOption(for: last)?.resolvedStage == .offer || last.label == base.label {
                let lbl = last.label.trimmingCharacters(in: .whitespacesAndNewlines)
                return EditableStatusOutcomeContext(
                    targetEntryID: last.id,
                    stageLabel: lbl.isEmpty ? base.label : lbl,
                    isOfferStage: true,
                    currentOutcome: last.outcome,
                    isAutoAwaiting: false
                )
            }
            return EditableStatusOutcomeContext(
                targetEntryID: nil,
                stageLabel: base.label,
                isOfferStage: true,
                currentOutcome: nil,
                isAutoAwaiting: false
            )
        }

        if let last = tl.last {
            let lbl = last.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let lastOpt = statusOption(for: last)
            let unbound = (last.statusId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let isAligned = lastOpt?.id == base.id || last.label == base.label
            let isUnmapped = lastOpt == nil
            if !lbl.isEmpty && (isAligned || unbound || isUnmapped) {
                let target = (unbound ? lastOpt : nil) ?? base
                let targetStage = target.resolvedStage
                if targetStage != .closed && targetStage != .offer && (isUnmapped || targetStage != .planned) {
                    return EditableStatusOutcomeContext(
                        targetEntryID: last.id,
                        stageLabel: lbl,
                        isOfferStage: false,
                        currentOutcome: last.outcome,
                        isAutoAwaiting: isTimelineEntryPastAwaiting(last, stage: targetStage, now: now)
                    )
                }
            }
        }

        var autoAwaiting = false
        if base.resolvedStage == .interview,
           let nextRaw = item.nextInterviewDate?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nextRaw.isEmpty {
            let synthetic = JobApplicationTimelineEntry(
                id: "next", date: Self.normalizeTimelineDate(nextRaw), label: base.label, statusId: base.id
            )
            autoAwaiting = isTimelineEntryPastAwaiting(synthetic, stage: .interview, now: now)
        }
        return EditableStatusOutcomeContext(
            targetEntryID: nil,
            stageLabel: base.label,
            isOfferStage: false,
            currentOutcome: nil,
            isAutoAwaiting: autoAwaiting
        )
    }

    func applyStatusOutcome(
        to row: inout JobApplicationRecord,
        outcome: String?,
        today: String,
        now: Date = Date()
    ) {
        guard let ctx = editableStatusOutcomeContext(for: row, now: now) else { return }
        let cleanOutcome = JobApplicationTimelineEntry.normalizedOutcome(outcome)
        let base = resolveStatusOption(for: row.status)
        var tl = sortTimeline(row.timeline ?? [])

        if let targetID = ctx.targetEntryID,
           let idx = tl.firstIndex(where: { $0.id == targetID }) {
            tl[idx].outcome = cleanOutcome
        } else {
            let nextRaw = (row.nextInterviewDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let lastDay = tl.last.map { String($0.date.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10)) } ?? ""
            let effDay = lastDay > today ? lastDay : today
            let entryDate = (!nextRaw.isEmpty && (base.resolvedStage == .interview || base.resolvedStage == .inProgress))
                ? Self.normalizeTimelineDate(nextRaw)
                : effDay
            tl.append(JobApplicationTimelineEntry(
                id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
                date: entryDate,
                label: base.label,
                statusId: base.id,
                outcome: cleanOutcome
            ))
        }

        tl = autoPassPrecedingTimelineNodes(tl)
        row.timeline = tl
        let fallbackStatus: String
        if base.resolvedStage == .closed, cleanOutcome != "fail" && cleanOutcome != "declined" {
            fallbackStatus = statusOptions.first { $0.resolvedStage == .inProgress }?.id ?? "applied"
        } else {
            fallbackStatus = row.status ?? "applied"
        }
        let nextStatus = deriveStatusID(from: tl, fallback: fallbackStatus)
        row.status = nextStatus
        let nextStage = resolveStatusOption(for: nextStatus).resolvedStage
        if nextStage == .offer || nextStage == .closed {
            row.nextInterviewDate = nil
        }
        if nextStage != .planned && (row.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let appliedNode = tl.first(where: { $0.statusId == "applied" || $0.label.contains("投递") }) ?? tl.first {
                row.appliedDate = String(appliedNode.date.prefix(10))
            } else {
                row.appliedDate = today
            }
        }
    }

    /// Keep timeline in sync when status is switched directly from the table or batch bar.
    func syncTimelineForStatusChange(
        _ timeline: [JobApplicationTimelineEntry]?,
        to opt: JobBoardOption,
        today: String
    ) -> [JobApplicationTimelineEntry] {
        var tl = sortTimeline(timeline ?? [])
        let lastDay = tl.last.map { String($0.date.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10)) } ?? ""
        let effDay = lastDay > today ? lastDay : today
        if let lastIdx = tl.indices.last,
           tl[lastIdx].date.hasPrefix(effDay),
           tl[lastIdx].statusId == opt.id || tl[lastIdx].label == opt.label {
            if opt.resolvedStage == .offer && tl[lastIdx].isDeclined {
                tl[lastIdx].outcome = nil
            }
            return autoPassPrecedingTimelineNodes(tl)
        }
        let optIdx = statusOptions.firstIndex(where: { $0.id == opt.id })
        if let last = tl.last,
           last.date == today,
           last.outcome == nil,
           (last.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lastOpt = statusOption(for: last)
            let lastStage = lastOpt?.resolvedStage
            let lastIdx = lastOpt.flatMap { lo in statusOptions.firstIndex(where: { $0.id == lo.id }) }
            let isRollback = lastIdx != nil && optIdx != nil && optIdx! < lastIdx!
            let isSameInProgress = lastStage == .inProgress && opt.resolvedStage == .inProgress
            if lastStage != .applied && lastStage != .planned && (isRollback || isSameInProgress) {
                if tl.count >= 2 {
                    let prev = tl[tl.count - 2]
                    if prev.date.hasPrefix(today) && (prev.statusId == opt.id || prev.label == opt.label) {
                        tl.removeLast()
                        if tl[tl.count - 1].outcome == "pass" {
                            tl[tl.count - 1].outcome = nil
                        }
                        return tl
                    }
                }
                tl[tl.count - 1] = JobApplicationTimelineEntry(
                    id: last.id,
                    date: today,
                    label: opt.label,
                    statusId: opt.id
                )
                return autoPassPrecedingTimelineNodes(tl)
            }
        }
        tl.append(JobApplicationTimelineEntry(
            id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
            date: effDay,
            label: opt.label,
            statusId: opt.id
        ))
        return autoPassPrecedingTimelineNodes(tl)
    }

    func resolveTimelineColumnDisplay(for item: JobApplicationRecord, now: Date = Date()) -> TimelineColumnDisplay {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let today = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
        let nowFull = String(format: "%@ %02d:%02d", today, c.hour ?? 0, c.minute ?? 0)
        let tl = sortTimeline(item.timeline ?? [])
        let tooltip = tl.map { e in
            let suffix = e.outcomeTitle.map { "(\($0))" } ?? ""
            return "\(Self.shortTimelineDate(e.date, referenceDay: today)) \(e.label)\(suffix)"
        }.joined(separator: " → ")
        let statusStage = resolveStatusOption(for: item.status).resolvedStage
        let isClosed = statusStage == .closed

        if !isClosed && statusStage != .offer {
            let upcoming = tl.first(where: { entry in
                guard entry.outcome == nil else { return false }
                let st = statusOption(for: entry)?.resolvedStage
                guard st == .inProgress || st == .interview else { return false }
                let d = entry.date.trimmingCharacters(in: .whitespacesAndNewlines)
                return d.count > 10 ? d >= nowFull : d > today
            }) ?? tl.last.flatMap { last -> JobApplicationTimelineEntry? in
                guard last.outcome == nil else { return nil }
                guard statusOption(for: last)?.resolvedStage == .interview else { return nil }
                let d = last.date.trimmingCharacters(in: .whitespacesAndNewlines)
                return d == today ? last : nil
            }
            if let upcoming {
                return TimelineColumnDisplay(
                    primaryText: Self.shortTimelineDate(upcoming.date, referenceDay: today),
                    upcomingLabel: upcoming.label,
                    isUpcoming: true,
                    isClosed: false,
                    sortDate: upcoming.date,
                    tooltip: tooltip,
                    targetTimelineEntryID: upcoming.id
                )
            }
        }
        if let last = tl.last {
            return TimelineColumnDisplay(
                primaryText: Self.shortTimelineDate(last.date, referenceDay: today),
                upcomingLabel: nil,
                isUpcoming: false,
                isClosed: isClosed,
                sortDate: last.date,
                tooltip: tooltip,
                targetTimelineEntryID: last.id
            )
        }
        let fallback = (item.appliedDate ?? "").isEmpty ? String(item.createdAt.prefix(10)) : item.appliedDate!
        return TimelineColumnDisplay(
            primaryText: Self.shortTimelineDate(fallback, referenceDay: today),
            upcomingLabel: nil,
            isUpcoming: false,
            isClosed: isClosed,
            sortDate: fallback,
            tooltip: tooltip,
            targetTimelineEntryID: nil
        )
    }

    func inferStatusID(forLabel label: String, outcome: String? = nil) -> String? {
        let closedID = statusOptions.first { $0.resolvedStage == .closed }?.id ?? "rejected"
        let offerID = statusOptions.first { $0.resolvedStage == .offer }?.id ?? "offer"
        if outcome == "fail" {
            return closedID
        }
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = clean.lowercased()
        let isOfferWord = lower.contains("offer") || lower.contains("oc") || lower.contains("录用") || lower.contains("意向")
        if outcome == "declined" {
            return isOfferWord ? offerID : closedID
        }
        guard !clean.isEmpty else { return nil }
        if let exact = statusOptions.first(where: { $0.label == clean || $0.id == clean }) {
            return exact.id
        }
        if clean.hasSuffix("挂") || lower.contains("淘汰") || lower.contains("未通过") || lower.contains("不匹配") {
            return closedID
        }
        if lower.contains("拒绝") || lower.hasPrefix("拒") {
            return isOfferWord ? offerID : closedID
        }
        // Match custom/built-in option labels contained in the node label (longest wins; ties favor later stage).
        var bestSub: (id: String, length: Int)? = nil
        for opt in statusOptions {
            let optLower = opt.label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard optLower.count >= 2, lower.contains(optLower) else { continue }
            if bestSub == nil || optLower.count >= bestSub!.length {
                bestSub = (opt.id, optLower.count)
            }
        }
        if let bestSub { return bestSub.id }
        if isOfferWord { return offerID }
        if lower.contains("hr") { return statusOptions.first { $0.id == "hr" }?.id }
        if lower.contains("三面") || lower.contains("终面") { return statusOptions.first { $0.id == "interview_3" }?.id ?? statusOptions.first { $0.resolvedStage == .interview }?.id }
        if lower.contains("二面") || lower.contains("复试") { return statusOptions.first { $0.id == "interview_2" }?.id ?? statusOptions.first { $0.resolvedStage == .interview }?.id }
        if lower.contains("一面") || lower.contains("面试") || lower.contains("技术面") || lower.contains("主管面")
            || lower.contains("总监面") || lower.contains("交叉面") || lower.contains("群面") || lower.contains("加面")
            || lower.contains("专业面") || lower.contains("综合面") || lower.contains("业务面") || lower.contains("四面") {
            return statusOptions.first { $0.id == "interview_1" }?.id ?? statusOptions.first { $0.resolvedStage == .interview }?.id
        }
        if lower.contains("笔试") || lower.contains("测评") || lower.contains("机试") { return statusOptions.first { $0.id == "written_test" }?.id }
        if lower.contains("投递") || lower.contains("初筛") { return statusOptions.first { $0.id == "applied" }?.id }
        return nil
    }

    func resolveChannelOption(for raw: String?) -> JobBoardOption? {
        let key = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return channelOptions.first { $0.id == key || $0.label == key }
            ?? JobBoardOption(id: key, label: key, color: "gray")
    }

    static func parseMultiValues(_ raw: String?) -> [String] {
        let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        let items: [String]
        if clean.hasPrefix("["),
           let data = clean.data(using: .utf8),
           let arr = try? JSONDecoder().decode([String].self, from: data) {
            items = arr
        } else {
            let seps = CharacterSet(charactersIn: "/／,，、|\n")
            items = clean.components(separatedBy: seps)
        }
        var seen: Set<String> = []
        var out: [String] = []
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    static func formatMultiValues(_ values: [String]) -> String {
        var seen: Set<String> = []
        var cleaned: [String] = []
        for item in values {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                cleaned.append(trimmed)
            }
        }
        guard !cleaned.isEmpty else { return "" }
        let delims = CharacterSet(charactersIn: "/／,，、|\n")
        let needsJSON = cleaned.contains { $0.rangeOfCharacter(from: delims) != nil || $0.hasPrefix("[") }
        if needsJSON,
           let data = try? JSONEncoder().encode(cleaned),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return cleaned.joined(separator: " / ")
    }

    static func resolveMultiOptions(values: [String], in options: [JobBoardOption]) -> [JobBoardOption] {
        values.map { key in
            options.first { $0.id == key || $0.label == key }
                ?? JobBoardOption(id: key, label: key, color: JobBoardPalette.stable(for: key).rawValue)
        }
    }

    func resolveLocationOptions(for raw: String?) -> [JobBoardOption] {
        Self.resolveMultiOptions(values: Self.parseMultiValues(raw), in: resolvedLocationOptions)
    }

    static func csvEscape(_ raw: String) -> String {
        if raw.contains(",") || raw.contains("\"") || raw.contains("\n") || raw.contains("\r") {
            return "\"\(raw.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return raw
    }

    func exportCSV(rows: [JobApplicationRecord], orderedKeys: [String], customFieldsByID: [String: JobBoardField]) -> String {
        let builtInTitles: [String: String] = [
            "status": columnTitle(for: "status", fallback: "进度"),
            "location": columnTitle(for: "location", fallback: "地点"),
            "channel": columnTitle(for: "channel", fallback: "来源"),
            "appliedDate": columnTitle(for: "appliedDate", fallback: "投递/面试时间"),
            "url": columnTitle(for: "url", fallback: "投递链接"),
            "notes": columnTitle(for: "notes", fallback: "备注")
        ]
        var headers = ["分表", "公司", "部门", "岗位"]
        for key in orderedKeys {
            if key.hasPrefix("cf:") {
                let fid = String(key.dropFirst(3))
                headers.append(customFieldsByID[fid]?.name ?? fid)
            } else {
                headers.append(builtInTitles[key] ?? key)
            }
        }
        headers.append("进展时间线")
        var lines = [headers.map(Self.csvEscape).joined(separator: ",")]
        for item in rows {
            let sheetName = sheet(for: resolveSheetID(for: item))?.name ?? ""
            var cols = [sheetName, item.company, item.department ?? "", item.role]
            for key in orderedKeys {
                if key.hasPrefix("cf:") {
                    let fid = String(key.dropFirst(3))
                    let raw = item.customFields?[fid] ?? ""
                    if let f = customFieldsByID[fid], f.fieldKind == .multiSelect {
                        cols.append(f.resolveMultiOptions(for: raw).map(\.label).joined(separator: " / "))
                    } else if let f = customFieldsByID[fid], f.fieldKind == .select, let opt = f.option(for: raw) {
                        cols.append(opt.label)
                    } else {
                        cols.append(raw)
                    }
                } else {
                    switch key {
                    case "status": cols.append(resolvedDisplayStatusOption(for: item).label)
                    case "location": cols.append(resolveLocationOptions(for: item.location).map(\.label).joined(separator: " / "))
                    case "channel": cols.append(resolveChannelOption(for: item.channel)?.label ?? "")
                    case "appliedDate":
                        let base = (item.appliedDate ?? "").isEmpty ? String(item.createdAt.prefix(10)) : item.appliedDate!
                        let next = (item.nextInterviewDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        cols.append(next.isEmpty ? base : "\(base)（笔面试：\(next)）")
                    case "url": cols.append(item.url ?? "")
                    case "notes": cols.append(item.notes ?? "")
                    default: cols.append("")
                    }
                }
            }
            let tl = sortTimeline(item.timeline ?? []).map { entry in
                let isOffer = statusOption(for: entry)?.resolvedStage == .offer
                let suffix: String
                if isOffer && entry.isPass {
                    suffix = "(已接受)"
                } else {
                    suffix = entry.outcomeTitle.map { "(\($0))" } ?? ""
                }
                return "\(Self.shortTimelineDate(entry.date)) \(entry.label)\(suffix)"
            }.joined(separator: " → ")
            cols.append(tl)
            lines.append(cols.map(Self.csvEscape).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n")
    }

    func resolveJobTypeOption(for raw: String?) -> JobBoardOption? {
        let key = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if let match = jobTypeOptions.first(where: { $0.id == key || $0.label == key }) {
            return match
        }
        let label = JobApplicationType.displayLabel(key)
        return JobBoardOption(id: key, label: label.isEmpty ? key : label, color: "gray")
    }

    func visibleCustomFields(for activeSheetID: String?) -> [JobBoardField] {
        guard let activeSheetID, !activeSheetID.isEmpty else { return customFields }
        return customFields.filter { ($0.sheetId ?? "").isEmpty || $0.sheetId == activeSheetID }
    }

    static func extractPrefill(from jd: InterviewJobDescription) -> (company: String, department: String, role: String, location: String, url: String) {
        let company = jd.company.trimmingCharacters(in: .whitespacesAndNewlines)
        var role = jd.role.trimmingCharacters(in: .whitespacesAndNewlines)
        var department = (jd.department ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var location = (jd.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let url = (jd.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract department from "岗位 - 部门" or "岗位-部门" suffix when present.
        if department.isEmpty, let range = role.range(of: #"\s+[-—–]\s+"#, options: .regularExpression) {
            let left = String(role[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(role[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !right.isEmpty {
                role = left
                department = right
            }
        }

        // Extract city from trailing parentheses like "Java 开发实习生（武汉）" or "(北京)".
        let knownCities = ["北京", "上海", "深圳", "杭州", "广州", "成都", "武汉", "南京", "西安", "苏州", "厦门", "重庆", "天津", "合肥", "长沙", "青岛", "大连", "珠海", "福州", "郑州", "济南", "远程", "新加坡", "香港"]
        if location.isEmpty,
           let parenRange = role.range(of: #"[（(]([^（）()]{2,12})[）)]\s*$"#, options: .regularExpression) {
            let inside = String(role[parenRange])
                .trimmingCharacters(in: CharacterSet(charactersIn: "（）() \t"))
            if knownCities.contains(where: { inside.contains($0) }) {
                location = inside
                role = String(role[..<parenRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Fallback: scan JD body for explicit location / department lines.
        let content = jd.content
        if location.isEmpty, let match = firstCapture(in: content, pattern: #"(?:工作地点|工作城市|办公地点|地点|所在城市|[Bb]ase)\s*[:：]\s*([^\n\r，,;；|]{1,24})"#) {
            location = match
        }
        if department.isEmpty, let match = firstCapture(in: content, pattern: #"(?:所属部门|部门|所在团队|业务线)\s*[:：]\s*([^\n\r，,;；]{1,32})"#) {
            department = match
        }
        return (company, department, role, location, url)
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1,
              let range = Range(m.range(at: 1), in: text) else { return nil }
        let value = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Normalizes shorthand inputs like "11号", "3-11", "3.11 14:00", "2026-03-11" into sortable YYYY-MM-DD[ HH:mm].
    static func normalizeTimelineDate(_ raw: String, referenceDay: String = InterviewClock.day()) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return referenceDay }
        let refParts = referenceDay.split(separator: "-")
        let curYear = refParts.count >= 1 ? String(refParts[0]) : "2026"
        let curMonth = refParts.count >= 2 ? String(refParts[1]) : "01"

        let tokens = s.split(separator: " ", maxSplits: 1).map(String.init)
        let datePart = tokens[0]
        let timeSuffix = tokens.count > 1 ? " " + tokens[1].trimmingCharacters(in: .whitespaces) : ""

        let dayOnly = datePart.replacingOccurrences(of: "号", with: "").replacingOccurrences(of: "日", with: "")
        if let d = Int(dayOnly), (1...31).contains(d), datePart.allSatisfy({ $0.isNumber || $0 == "号" || $0 == "日" }) {
            return String(format: "%@-%@-%02d%@", curYear, curMonth, d, timeSuffix)
        }
        let unified = datePart
            .replacingOccurrences(of: "年", with: "-")
            .replacingOccurrences(of: "月", with: "-")
            .replacingOccurrences(of: "日", with: "")
            .replacingOccurrences(of: "号", with: "")
            .replacingOccurrences(of: ".", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let nums = unified.split(separator: "-").compactMap { Int($0) }
        if nums.count == 2, (1...12).contains(nums[0]), (1...31).contains(nums[1]) {
            return String(format: "%@-%02d-%02d%@", curYear, nums[0], nums[1], timeSuffix)
        }
        if nums.count == 3, nums[0] >= 2000, (1...12).contains(nums[1]), (1...31).contains(nums[2]) {
            return String(format: "%04d-%02d-%02d%@", nums[0], nums[1], nums[2], timeSuffix)
        }
        return s
    }

    static func shortTimelineDate(_ raw: String, referenceDay: String = InterviewClock.day()) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let curYearPrefix = String(referenceDay.prefix(5))
        if s.hasPrefix(curYearPrefix), s.count >= 10 {
            return String(s.dropFirst(5))
        }
        return s
    }

    static func parseDateTime(_ raw: String?, referenceDay: String = InterviewClock.day()) -> (date: Date, hasTime: Bool)? {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = normalizeTimelineDate(trimmed, referenceDay: referenceDay)
        let cal = Calendar.current
        let parts = normalized.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let dateNums = String(parts[0]).split(separator: "-").compactMap { Int($0) }
        guard dateNums.count == 3 else { return nil }
        var comps = DateComponents()
        comps.year = dateNums[0]
        comps.month = dateNums[1]
        comps.day = dateNums[2]
        var hasTime = false
        if parts.count == 2 {
            let timeNums = String(parts[1]).split(separator: ":").compactMap { Int($0) }
            if timeNums.count >= 2, (0...23).contains(timeNums[0]), (0...59).contains(timeNums[1]) {
                comps.hour = timeNums[0]
                comps.minute = timeNums[1]
                hasTime = true
            }
        }
        if !hasTime {
            comps.hour = 14
            comps.minute = 0
        }
        guard let d = cal.date(from: comps) else { return nil }
        return (d, hasTime)
    }

    static func formatDateTime(_ date: Date, includeTime: Bool) -> String {
        let cal = Calendar.current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let dateStr = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
        if includeTime {
            return String(format: "%@ %02d:%02d", dateStr, c.hour ?? 0, c.minute ?? 0)
        }
        return dateStr
    }

    func paletteForTimelineEntry(_ entry: JobApplicationTimelineEntry) -> JobBoardPalette {
        if entry.isDeclined { return .gray }
        if entry.isFail { return .red }
        if let sid = entry.statusId, !sid.isEmpty,
           let opt = statusOptions.first(where: { $0.id == sid }) {
            return opt.palette
        }
        if let opt = statusOptions.first(where: { $0.label == entry.label || $0.id == entry.label }) {
            return opt.palette
        }
        let l = entry.label.lowercased()
        if l.contains("挂") || l.contains("拒") || l.contains("结束") || l.contains("未通过") || l.contains("淘汰") { return .red }
        if let opt = statusOption(for: entry) {
            return opt.palette
        }
        if l.contains("offer") || l.contains("oc") || l.contains("录用") { return .green }
        if l.contains("hr") { return .amber }
        if l.contains("三面") || l.contains("终面") { return .orange }
        if l.contains("二面") || l.contains("复试") { return .pink }
        if l.contains("一面") || l.contains("面试") || l.contains("约面") { return .purple }
        if l.contains("笔试") || l.contains("测评") { return .indigo }
        return .blue
    }
}
