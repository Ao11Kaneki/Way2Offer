import Foundation

/// Stable links keep each widget attached to its own goal.
enum WidgetDestination: Equatable {
    case workspace(UUID?)
    case calendar(UUID?, Date)

    var url: URL {
        var components = URLComponents()
        components.scheme = "way2offer"
        var items: [URLQueryItem] = []
        let goalID: UUID?
        switch self {
        case .workspace(let id): components.host = "workspace"; goalID = id
        case .calendar(let id, let date):
            components.host = "calendar"; goalID = id
            items.append(URLQueryItem(name: "day", value: WorkspaceData.dayKey(date)))
        }
        if let goalID { items.append(URLQueryItem(name: "goal", value: goalID.uuidString)) }
        components.queryItems = items.isEmpty ? nil : items
        return components.url!
    }

    init?(url: URL, now: Date = Date()) {
        guard url.scheme == "way2offer",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.path.isEmpty || components.path == "/" else { return nil }
        let items = components.queryItems ?? []
        guard Set(items.map(\.name)).count == items.count else { return nil }
        let goalValue = items.first { $0.name == "goal" }?.value
        let goalID = goalValue.flatMap(UUID.init(uuidString:))
        guard goalValue == nil || goalID != nil else { return nil }
        switch components.host {
        case "workspace": self = .workspace(goalID)
        case "calendar":
            let day = items.first { $0.name == "day" }?.value
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            formatter.isLenient = false
            let date = day.flatMap { formatter.date(from: $0) } ?? now
            guard day == nil || formatter.string(from: date) == day else { return nil }
            self = .calendar(goalID, date)
        default: return nil
        }
    }
}
