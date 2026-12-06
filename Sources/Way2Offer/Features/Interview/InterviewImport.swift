import Foundation

extension String {
    var importTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum InterviewImportIndex {
    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
}

enum InterviewImport {
    static func allocateID(for card: inout InterviewRecord, bank: InterviewRecord, cards: [InterviewRecord]) throws -> String {
        let project = card.text("project_id")
        let experience = card.text("experience_id")
        let section = card.text("section")
        let prefix: String
        if section == "项目" {
            prefix = bank.records("projects").first(where: { $0.text("id") == project })?.text("prefix") ?? ""
        } else if section == "实习/正职" {
            prefix = bank.records("experiences").first(where: { $0.text("id") == experience })?.text("prefix") ?? ""
        } else {
            prefix = section == "八股" ? "BG" : "ALG"
        }
        guard prefix.range(of: #"^[A-Z][A-Z0-9]*$"#, options: .regularExpression) != nil else {
            throw InterviewError.message(section == "实习/正职" ? "实习/正职题号前缀无效，请检查经历登记。" : "项目题号前缀无效，请检查项目登记。")
        }
        let marker = prefix + "-"
        let maximum = cards.compactMap { old -> Int? in
            let id = old.text("id")
            return id.hasPrefix(marker) ? Int(id.dropFirst(marker.count)) : nil
        }.max() ?? 0
        guard maximum < Int.max else { throw InterviewError.message("题号超出可分配范围。") }
        if section == "项目" || section == "实习/正职" {
            let entityKey = section == "实习/正职" ? "experience_id" : "project_id"
            let entityID = section == "实习/正职" ? experience : project
            let display = cards.filter { $0.text("section") == section && $0.text(entityKey) == entityID }.map {
                let current = InterviewQuestion(raw: $0)
                return current.displayNumber ?? current.interviewRank ?? Int(current.id.split(separator: "-").last ?? "") ?? 0
            }.max() ?? 0
            guard display < Int32.max else { throw InterviewError.message("展示编号超出可分配范围。") }
            card["display_number"] = .number(Double(display + 1))
        }
        return marker + String(repeating: "0", count: max(0, 3 - String(maximum + 1).count)) + String(maximum + 1)
    }
}
