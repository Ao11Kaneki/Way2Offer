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
    var updatedAt = Date()

    static let fileName = "InterviewWidget.json"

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

