import Foundation

enum AppLanguage: String, Codable, CaseIterable {
    case chinese = "zh", english = "en"
    func text(_ chinese: String, _ english: String) -> String {
        self == .chinese ? chinese : english
    }
    var locale: Locale { Locale(identifier: self == .chinese ? "zh_CN" : "en_US") }
}

