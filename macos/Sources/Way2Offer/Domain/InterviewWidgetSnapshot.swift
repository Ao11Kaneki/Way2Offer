import Foundation

struct WidgetJobSheetSummary: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var color: String
}

struct WidgetScheduleItem: Codable, Equatable, Identifiable, Sendable {
    enum Status: String, Codable, Equatable, Sendable {
        case upcoming
        case awaitingResult
        case inProgress
    }

    var id: String
    var recordID: String
    var sheetID: String
    var sheetName: String
    var company: String
    var role: String
    var stageLabel: String
    var stageColor: String
    var dateText: String // "YYYY-MM-DD" or "YYYY-MM-DD HH:mm" or ""
    var hasTime: Bool
    var isInterviewStage: Bool
    var isWrittenTest: Bool
    var isFallbackProgress: Bool
    var isExplicitPending: Bool
    var stageDotColor: String?
    var note: String?

    init(
        id: String,
        recordID: String,
        sheetID: String,
        sheetName: String,
        company: String,
        role: String,
        stageLabel: String,
        stageColor: String,
        dateText: String,
        hasTime: Bool,
        isInterviewStage: Bool,
        isWrittenTest: Bool = false,
        isFallbackProgress: Bool = false,
        isExplicitPending: Bool = false,
        stageDotColor: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.recordID = recordID
        self.sheetID = sheetID
        self.sheetName = sheetName
        self.company = company
        self.role = role
        self.stageLabel = stageLabel
        self.stageColor = stageColor
        self.dateText = dateText
        self.hasTime = hasTime
        self.isInterviewStage = isInterviewStage
        self.isWrittenTest = isWrittenTest
        self.isFallbackProgress = isFallbackProgress
        self.isExplicitPending = isExplicitPending
        self.stageDotColor = stageDotColor
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        recordID = try c.decode(String.self, forKey: .recordID)
        sheetID = try c.decode(String.self, forKey: .sheetID)
        sheetName = try c.decodeIfPresent(String.self, forKey: .sheetName) ?? ""
        company = try c.decode(String.self, forKey: .company)
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
        stageLabel = try c.decode(String.self, forKey: .stageLabel)
        stageColor = try c.decodeIfPresent(String.self, forKey: .stageColor) ?? "blue"
        dateText = try c.decodeIfPresent(String.self, forKey: .dateText) ?? ""
        hasTime = try c.decodeIfPresent(Bool.self, forKey: .hasTime) ?? false
        isInterviewStage = try c.decodeIfPresent(Bool.self, forKey: .isInterviewStage) ?? false
        isWrittenTest = try c.decodeIfPresent(Bool.self, forKey: .isWrittenTest) ?? false
        isFallbackProgress = try c.decodeIfPresent(Bool.self, forKey: .isFallbackProgress) ?? false
        isExplicitPending = try c.decodeIfPresent(Bool.self, forKey: .isExplicitPending) ?? false
        stageDotColor = try c.decodeIfPresent(String.self, forKey: .stageDotColor)
        note = try c.decodeIfPresent(String.self, forKey: .note)
    }

    func resolvedStatus(at now: Date, calendar: Calendar = .current) -> Status {
        if isFallbackProgress { return .inProgress }
        if isExplicitPending { return .awaitingResult }
        let trimmed = dateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .awaitingResult }
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let today = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
        let nowFull = String(format: "%@ %02d:%02d", today, comps.hour ?? 0, comps.minute ?? 0)
        if hasTime || trimmed.count > 10 {
            return trimmed >= nowFull ? .upcoming : .awaitingResult
        }
        if isInterviewStage || isWrittenTest {
            return trimmed >= today ? .upcoming : .awaitingResult
        }
        return trimmed > today ? .upcoming : .awaitingResult
    }

    func parsedStartDate(calendar: Calendar = .current) -> Date? {
        let trimmed = dateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let dNums = String(parts[0]).split(separator: "-").compactMap { Int($0) }
        guard dNums.count == 3 else { return nil }
        var comps = DateComponents()
        comps.year = dNums[0]
        comps.month = dNums[1]
        comps.day = dNums[2]
        if parts.count == 2 {
            let tNums = String(parts[1]).split(separator: ":").compactMap { Int($0) }
            if tNums.count >= 2 {
                comps.hour = tNums[0]
                comps.minute = tNums[1]
            }
        }
        return calendar.date(from: comps)
    }

    var dateDayPrefix: String {
        let trimmed = dateText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 10 ? String(trimmed.prefix(10)) : trimmed
    }

    var timeSuffix: String? {
        let trimmed = dateText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 10 else { return nil }
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        return parts.count == 2 ? String(parts[1]) : nil
    }
}

struct WidgetSheetFunnelStats: Codable, Equatable, Sendable {
    var sheetID: String // "" means all sheets
    var totalCount: Int
    var inProgressCount: Int
    var interviewCount: Int
    var offerCount: Int

    static let empty = WidgetSheetFunnelStats(sheetID: "", totalCount: 0, inProgressCount: 0, interviewCount: 0, offerCount: 0)
}

struct ResolvedWidgetSchedule: Equatable, Sendable {
    let sheet: WidgetJobSheetSummary?
    let stats: WidgetSheetFunnelStats
    let upcoming: [WidgetScheduleItem]
    let awaitingResult: [WidgetScheduleItem]
    let inProgressFallback: [WidgetScheduleItem]
    let todayUpcomingCount: Int

    var orderedItems: [WidgetScheduleItem] { upcoming + awaitingResult }

    /// Fill up to `limit` slots in priority order: upcoming -> awaitingResult -> inProgressFallback.
    /// Once interview items fill `limit`, fallback progress rows yield completely.
    func displayRows(limit: Int) -> [(item: WidgetScheduleItem, status: WidgetScheduleItem.Status)] {
        var rows: [(WidgetScheduleItem, WidgetScheduleItem.Status)] = []
        for item in upcoming.prefix(limit) {
            rows.append((item, .upcoming))
        }
        if rows.count < limit {
            for item in awaitingResult.prefix(limit - rows.count) {
                rows.append((item, .awaitingResult))
            }
        }
        if rows.count < limit {
            for item in inProgressFallback.prefix(limit - rows.count) {
                rows.append((item, .inProgress))
            }
        }
        return rows
    }
}

struct InterviewWidgetSnapshot: Codable, Equatable, Sendable {
    var finishedSessions = 0
    var monthSessions = 0
    var scoredAnswers = 0
    var averageScore: Double?
    var activeRole: String?
    var latestRole: String?
    var latestAverage: Double?
    var latestDate: Date?
    var dueReviews = 0
    var questionCount = 0
    var freeSessionsCount = 0
    var monthFreeSessions = 0
    var activeFreeRole: String?
    var activeFreeSessionID: String?
    var memorizationDays = 0
    var latestKind: String?
    var memorizationBankCount = 0
    var projectDocCount = 0
    var sheets: [WidgetJobSheetSummary] = []
    var sheetStats: [WidgetSheetFunnelStats] = []
    var scheduleItems: [WidgetScheduleItem] = []
    var updatedAt = Date()

    static let fileName = "InterviewWidget.json"

    init(
        finishedSessions: Int = 0,
        monthSessions: Int = 0,
        scoredAnswers: Int = 0,
        averageScore: Double? = nil,
        activeRole: String? = nil,
        latestRole: String? = nil,
        latestAverage: Double? = nil,
        latestDate: Date? = nil,
        dueReviews: Int = 0,
        questionCount: Int = 0,
        freeSessionsCount: Int = 0,
        monthFreeSessions: Int = 0,
        activeFreeRole: String? = nil,
        activeFreeSessionID: String? = nil,
        memorizationDays: Int = 0,
        latestKind: String? = nil,
        memorizationBankCount: Int = 0,
        projectDocCount: Int = 0,
        sheets: [WidgetJobSheetSummary] = [],
        sheetStats: [WidgetSheetFunnelStats] = [],
        scheduleItems: [WidgetScheduleItem] = [],
        updatedAt: Date = Date()
    ) {
        self.finishedSessions = finishedSessions
        self.monthSessions = monthSessions
        self.scoredAnswers = scoredAnswers
        self.averageScore = averageScore
        self.activeRole = activeRole
        self.latestRole = latestRole
        self.latestAverage = latestAverage
        self.latestDate = latestDate
        self.dueReviews = dueReviews
        self.questionCount = questionCount
        self.freeSessionsCount = freeSessionsCount
        self.monthFreeSessions = monthFreeSessions
        self.activeFreeRole = activeFreeRole
        self.activeFreeSessionID = activeFreeSessionID
        self.memorizationDays = memorizationDays
        self.latestKind = latestKind
        self.memorizationBankCount = memorizationBankCount
        self.projectDocCount = projectDocCount
        self.sheets = sheets
        self.sheetStats = sheetStats
        self.scheduleItems = scheduleItems
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        finishedSessions = try c.decodeIfPresent(Int.self, forKey: .finishedSessions) ?? 0
        monthSessions = try c.decodeIfPresent(Int.self, forKey: .monthSessions) ?? 0
        scoredAnswers = try c.decodeIfPresent(Int.self, forKey: .scoredAnswers) ?? 0
        averageScore = try c.decodeIfPresent(Double.self, forKey: .averageScore)
        activeRole = try c.decodeIfPresent(String.self, forKey: .activeRole)
        latestRole = try c.decodeIfPresent(String.self, forKey: .latestRole)
        latestAverage = try c.decodeIfPresent(Double.self, forKey: .latestAverage)
        latestDate = try c.decodeIfPresent(Date.self, forKey: .latestDate)
        dueReviews = try c.decodeIfPresent(Int.self, forKey: .dueReviews) ?? 0
        questionCount = try c.decodeIfPresent(Int.self, forKey: .questionCount) ?? 0
        freeSessionsCount = try c.decodeIfPresent(Int.self, forKey: .freeSessionsCount) ?? 0
        monthFreeSessions = try c.decodeIfPresent(Int.self, forKey: .monthFreeSessions) ?? 0
        activeFreeRole = try c.decodeIfPresent(String.self, forKey: .activeFreeRole)
        activeFreeSessionID = try c.decodeIfPresent(String.self, forKey: .activeFreeSessionID)
        memorizationDays = try c.decodeIfPresent(Int.self, forKey: .memorizationDays) ?? 0
        latestKind = try c.decodeIfPresent(String.self, forKey: .latestKind)
        memorizationBankCount = try c.decodeIfPresent(Int.self, forKey: .memorizationBankCount) ?? 0
        projectDocCount = try c.decodeIfPresent(Int.self, forKey: .projectDocCount) ?? 0
        sheets = try c.decodeIfPresent([WidgetJobSheetSummary].self, forKey: .sheets) ?? []
        sheetStats = try c.decodeIfPresent([WidgetSheetFunnelStats].self, forKey: .sheetStats) ?? []
        scheduleItems = try c.decodeIfPresent([WidgetScheduleItem].self, forKey: .scheduleItems) ?? []
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    var totalFinishedPracticeSessions: Int {
        finishedSessions + freeSessionsCount
    }

    var totalMonthPracticeSessions: Int {
        monthSessions + monthFreeSessions
    }

    var hasActiveSession: Bool {
        activeFreeRole != nil || activeRole != nil
    }

    /// Resolve sheet-filtered schedule items ordered by priority:
    /// 1) Upcoming interviews/tests (soonest first)
    /// 2) Completed interviews/tests awaiting result (most recent first)
    func resolvedSchedule(sheetID: String?, at now: Date = Date(), calendar: Calendar = .current) -> ResolvedWidgetSchedule {
        let cleanSheetID = (sheetID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let targetSheet: WidgetJobSheetSummary? = {
            guard !cleanSheetID.isEmpty, cleanSheetID != "__all__" else { return nil }
            return sheets.first { $0.id == cleanSheetID }
        }()
        let filterID = targetSheet?.id
        let statsKey = filterID ?? ""
        let stats = sheetStats.first { $0.sheetID == statsKey }
            ?? (filterID != nil ? WidgetSheetFunnelStats(sheetID: filterID!, totalCount: 0, inProgressCount: 0, interviewCount: 0, offerCount: 0) : .empty)

        let scoped = filterID == nil ? scheduleItems : scheduleItems.filter { $0.sheetID == filterID }
        let comps = calendar.dateComponents([.year, .month, .day], from: now)
        let todayKey = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)

        var upcoming: [WidgetScheduleItem] = []
        var awaitingRaw: [WidgetScheduleItem] = []
        var fallbackRaw: [WidgetScheduleItem] = []
        for item in scoped {
            switch item.resolvedStatus(at: now, calendar: calendar) {
            case .upcoming: upcoming.append(item)
            case .awaitingResult: awaitingRaw.append(item)
            case .inProgress: fallbackRaw.append(item)
            }
        }
        upcoming.sort { a, b in
            if a.dateText != b.dateText { return a.dateText < b.dateText }
            return a.id < b.id
        }
        let upcomingRecordIDs = Set(upcoming.map(\.recordID))
        var seenAwaitingRecords: Set<String> = []
        let awaiting = awaitingRaw
            .filter { !upcomingRecordIDs.contains($0.recordID) }
            .sorted { a, b in
                if a.dateText != b.dateText { return a.dateText > b.dateText }
                return a.id < b.id
            }
            .filter { seenAwaitingRecords.insert($0.recordID).inserted }

        let primaryRecordIDs = upcomingRecordIDs.union(seenAwaitingRecords)
        var seenFallbackRecords: Set<String> = []
        let fallback = fallbackRaw
            .filter { !primaryRecordIDs.contains($0.recordID) }
            .sorted { a, b in
                if a.dateText != b.dateText { return a.dateText > b.dateText }
                return a.id < b.id
            }
            .filter { seenFallbackRecords.insert($0.recordID).inserted }

        let todayCount = upcoming.filter { $0.dateDayPrefix == todayKey }.count
        return ResolvedWidgetSchedule(
            sheet: targetSheet,
            stats: stats,
            upcoming: upcoming,
            awaitingResult: awaiting,
            inProgressFallback: fallback,
            todayUpcomingCount: todayCount
        )
    }

    static func load(from folder: URL) -> Self? {
        guard let bytes = try? Data(contentsOf: folder.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: bytes)
    }

    func write(to folder: URL) {
        guard let bytes = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? bytes.write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

