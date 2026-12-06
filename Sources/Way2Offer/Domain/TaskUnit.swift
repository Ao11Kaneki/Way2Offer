import Foundation

enum TaskUnit: String, Codable, CaseIterable, Identifiable {
    case count, minutes
    var id: String { rawValue }
    var defaultTarget: Int { self == .count ? 3 : 30 }
    var incrementStep: Int { self == .count ? 1 : 5 }

    func label(language: AppLanguage, countUnit: String? = nil) -> String {
        if self == .minutes { return language.text("分钟", "min") }
        let custom = countUnit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? language.text("个", "items") : custom
    }
}

