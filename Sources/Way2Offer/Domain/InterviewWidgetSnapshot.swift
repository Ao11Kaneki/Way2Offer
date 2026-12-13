import Foundation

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

