import Foundation

struct ExternalInterview: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let company: String
    let role: String
    let round: String
    let interviewDate: String
    let rawFile: String
    let linkedQuestionIDs: [String]
    let searchText: String
    var practiceCount: Int = 0

    var normalizedDate: String {
        let trimmed = interviewDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("未知") { return "" }
        if trimmed.count == 8, trimmed.allSatisfy(\.isNumber) {
            let y = trimmed.prefix(4)
            let m = trimmed.dropFirst(4).prefix(2)
            let d = trimmed.dropFirst(6).prefix(2)
            return "\(y)-\(m)-\(d)"
        }
        return trimmed
    }

    var displayTitle: String {
        let comp = (company.isEmpty || company == "未知") ? "" : company
        let cleanedRole = Self.stripCompanyPrefix(from: role, company: comp)
        let roleIsGeneric = cleanedRole.isEmpty || cleanedRole == "面经" || cleanedRole == "凉经"
        let roleContainsCompany = !comp.isEmpty && Self.textMentionsCompany(role, company: comp)
        let roleAlreadyHasRound = !round.isEmpty && role.localizedCaseInsensitiveContains(round)

        if !comp.isEmpty {
            if !roleIsGeneric {
                if roleContainsCompany && cleanedRole == role.trimmingCharacters(in: .whitespacesAndNewlines) {
                    return roleAlreadyHasRound || round.isEmpty ? cleanedRole : "\(cleanedRole) · \(round)"
                }
                let tail = (round.isEmpty || roleAlreadyHasRound) ? cleanedRole : "\(cleanedRole) \(round)"
                return "\(comp) · \(tail)"
            }
            if !round.isEmpty { return "\(comp) · \(round)" }
            return comp
        }
        if !roleIsGeneric {
            return (round.isEmpty || roleAlreadyHasRound) ? cleanedRole : "\(cleanedRole) · \(round)"
        }
        return Self.cleanFallbackName(name)
    }

    var subtitle: String {
        var parts: [String] = []
        if !normalizedDate.isEmpty { parts.append(normalizedDate) }
        let title = displayTitle
        if !round.isEmpty && !title.localizedCaseInsensitiveContains(round) {
            parts.append(round)
        }
        return parts.isEmpty ? Self.cleanFallbackName(name) : parts.joined(separator: " · ")
    }

    var sortKey: String {
        let d = normalizedDate
        let paddedDate: String
        if d.isEmpty {
            paddedDate = "0000-00-00"
        } else if d.count == 7 {
            paddedDate = d + "-00"
        } else {
            paddedDate = d
        }
        return "\(paddedDate)|\(name)"
    }

    func buildExamScript(rawText: String) -> (script: String, suggestedCount: Int) {
        var lines: [String] = []
        lines.append("来源场次：\(displayTitle)")
        if !company.isEmpty && company != "未知" { lines.append("目标公司：\(company)") }
        if !role.isEmpty { lines.append("面试岗位：\(role)") }
        if !round.isEmpty { lines.append("面试轮次：\(round)") }
        lines.append("")
        lines.append("以下为完整脱敏面经原文，请自行忽略其中的背景说明、时间线（timeline）与候选人吐槽，按原文中面试官的实际技术提问与追问节奏逐题发问：")
        lines.append("")
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 6000 {
            lines.append(String(trimmed.prefix(6000)) + "\n…（原文较长，已截断保留前 6000 字）")
        } else {
            lines.append(trimmed)
        }
        let suggested = min(max(linkedQuestionIDs.count + 2, 6), 15)
        return (lines.joined(separator: "\n"), suggested)
    }

    private static let companyAliases: [String: [String]] = [
        "字节跳动": ["字节跳动", "字节", "bytedance", "tiktok", "抖音"],
        "腾讯": ["腾讯", "tx", "wxg", "cdg", "ieg", "pcg", "teg", "csig"],
        "阿里巴巴": ["阿里巴巴", "阿里", "淘宝", "淘天", "aliyun", "阿里云"],
        "Shopee（虾皮）": ["shopee（虾皮）", "虾皮（shopee）", "shopee虾皮", "虾皮shopee", "shopee", "虾皮"],
        "蚂蚁集团": ["蚂蚁集团", "蚂蚁"],
        "拼多多": ["拼多多", "pdd"],
    ]

    private static func aliases(for company: String) -> [String] {
        if let list = companyAliases[company] { return list }
        return company.isEmpty ? [] : [company]
    }

    private static func textMentionsCompany(_ text: String, company: String) -> Bool {
        let lower = text.lowercased()
        return aliases(for: company).contains { lower.contains($0.lowercased()) }
    }

    private static func stripCompanyPrefix(from rawRole: String, company: String) -> String {
        var s = rawRole.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !company.isEmpty else { return s }
        for alias in aliases(for: company) {
            if s.lowercased().hasPrefix(alias.lowercased()) {
                s = String(s.dropFirst(alias.count)).trimmingCharacters(in: CharacterSet(charactersIn: " -·—–_/|:："))
                break
            }
        }
        return s
    }

    private static func cleanFallbackName(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = s.range(of: #"^(?:20\d{2}[-.\s]?\d{2}(?:[-.\s]?\d{2})?|未知日期)\s*"#, options: .regularExpression) {
            s.removeSubrange(range)
        }
        s = s.replacingOccurrences(of: "🆕", with: "")
            .replacingOccurrences(of: "新增场次", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -·—–"))
        return s.isEmpty ? raw : s
    }
}

enum ExternalInterviewLoader {
    private struct RawImportRecord: Decodable {
        let source: RawSource?
        let question_ids: [String]?
        let coverage: [RawCoverage]?
        let reviews: [RawReview]?
        let practice_count: Int?
    }

    private struct RawSource: Decodable {
        let name: String?
        let company: String?
        let role: String?
        let round: String?
        let interview_date: String?
        let date: String?
        let kind: String?
        let is_personal: Bool?
        let raw_file: String?
    }

    private struct RawCoverage: Decodable {
        let text: String?
        let question_indexes: [Int]?
    }

    private struct RawReview: Decodable {
        let question_id: String?
    }

    private static let nonInterviewNameMarkers = ["项目事实维护", "工程资料", "面经汇总", "场景合集"]
    private static let mergedTargetRegex = try? NSRegularExpression(pattern: #"(?:并入|合并(?:到|至|入))\s*([A-Z][A-Z0-9]*-\d+)"#)

    static func deprecatedRedirectMap(from questions: [InterviewQuestion]) -> [String: String] {
        var activeIDs = Set<String>()
        var rawTarget: [String: String] = [:]
        for q in questions {
            if !q.isDeprecated {
                activeIDs.insert(q.id)
                continue
            }
            let reason = q.raw.text("deprecated_reason")
            guard !reason.isEmpty, let regex = mergedTargetRegex else { continue }
            let range = NSRange(reason.startIndex..<reason.endIndex, in: reason)
            if let match = regex.firstMatch(in: reason, range: range),
               match.numberOfRanges > 1,
               let targetRange = Range(match.range(at: 1), in: reason) {
                rawTarget[q.id] = String(reason[targetRange])
            }
        }
        var resolved: [String: String] = [:]
        for (source, initial) in rawTarget {
            var cur = initial
            var visited = Set<String>([source])
            while !activeIDs.contains(cur), let next = rawTarget[cur], visited.insert(next).inserted {
                cur = next
            }
            if activeIDs.contains(cur) {
                resolved[source] = cur
            }
        }
        return resolved
    }

    static func loadAll(from libraryRoot: URL, idRedirects: [String: String] = [:]) -> [ExternalInterview] {
        let recDir = libraryRoot.appendingPathComponent("面经/导入记录", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: recDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let decoder = JSONDecoder()
        var byName: [String: ExternalInterview] = [:]

        for file in files where file.pathExtension.lowercased() == "json" {
            let fname = file.lastPathComponent
            if fname.hasPrefix("export-pending-cleared-") { continue }
            guard let data = try? Data(contentsOf: file),
                  let rec = try? decoder.decode(RawImportRecord.self, from: data),
                  let src = rec.source,
                  src.is_personal != true,
                  let rawName = src.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawName.isEmpty else { continue }

            let kind = (src.kind ?? "interview").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !kind.isEmpty && kind != "interview" { continue }
            if nonInterviewNameMarkers.contains(where: { rawName.contains($0) }) { continue }

            let rawFile = (src.raw_file ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if rawFile.isEmpty { continue }

            let reviewQIDs = (rec.reviews ?? []).compactMap { $0.question_id?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let recordQIDs = (rec.question_ids ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let indexTarget = reviewQIDs.isEmpty ? recordQIDs : reviewQIDs

            var orderedQIDs: [String] = []
            var seenQID = Set<String>()
            var snippetParts: [String] = []
            for cov in rec.coverage ?? [] {
                if let t = cov.text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, snippetParts.count < 24 {
                    snippetParts.append(t)
                }
                for qi in cov.question_indexes ?? [] where qi >= 0 && qi < indexTarget.count {
                    let rawID = indexTarget[qi]
                    let qid = idRedirects[rawID] ?? rawID
                    if seenQID.insert(qid).inserted { orderedQIDs.append(qid) }
                }
            }
            for rawID in recordQIDs {
                let qid = idRedirects[rawID] ?? rawID
                if seenQID.insert(qid).inserted { orderedQIDs.append(qid) }
            }

            let company = (src.company ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let practiceCount = max(0, rec.practice_count ?? 0)
            var interview = ExternalInterview(
                id: file.deletingPathExtension().lastPathComponent,
                name: rawName,
                company: company.isEmpty ? "未知" : company,
                role: (src.role ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                round: (src.round ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                interviewDate: (src.interview_date ?? src.date ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                rawFile: rawFile,
                linkedQuestionIDs: orderedQIDs,
                searchText: snippetParts.joined(separator: " "),
                practiceCount: practiceCount
            )
            if var existing = byName[rawName] {
                if existing.linkedQuestionIDs.count >= interview.linkedQuestionIDs.count {
                    if practiceCount > existing.practiceCount {
                        existing.practiceCount = practiceCount
                        byName[rawName] = existing
                    }
                    continue
                }
                interview.practiceCount = max(interview.practiceCount, existing.practiceCount)
            }
            byName[rawName] = interview
        }
        return byName.values.sorted { $0.sortKey > $1.sortKey }
    }

    @discardableResult
    static func updatePracticeCount(id: String, delta: Int, libraryRoot: URL) throws -> Int {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"), !trimmed.contains("\\"), !trimmed.contains("..") else {
            throw InterviewError.message("无效的外部面经 ID。")
        }
        let recDir = libraryRoot.appendingPathComponent("面经/导入记录", isDirectory: true).standardizedFileURL
        let target = recDir.appendingPathComponent("\(trimmed).json").standardizedFileURL
        guard target.path.hasPrefix(recDir.path + "/"),
              FileManager.default.fileExists(atPath: target.path) else {
            throw InterviewError.message("未找到对应的外部面经记录文件。")
        }
        let raw = try Data(contentsOf: target)
        guard var obj = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw InterviewError.message("外部面经记录格式异常。")
        }
        let current = max(0, (obj["practice_count"] as? NSNumber)?.intValue ?? 0)
        let next = max(0, current + delta)
        if next > 0 {
            obj["practice_count"] = next
        } else {
            obj.removeValue(forKey: "practice_count")
        }
        let encoded = try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes])
        try encoded.write(to: target, options: .atomic)
        return next
    }

    static func loadRawText(for interview: ExternalInterview, libraryRoot: URL) -> String {
        guard !interview.rawFile.isEmpty else { return "" }
        let rawRoot = libraryRoot.appendingPathComponent("面经/原文", isDirectory: true).standardizedFileURL
        let target = libraryRoot.appendingPathComponent(interview.rawFile).standardizedFileURL
        guard target.path.hasPrefix(rawRoot.path + "/"),
              let text = try? String(contentsOf: target, encoding: .utf8) else { return "" }
        return text
    }

    static func companySummary(from list: [ExternalInterview]) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in list {
            let key = item.company.isEmpty ? "未知" : item.company
            counts[key, default: 0] += 1
        }
        return counts
            .map { (name: $0.key, count: $0.value) }
            .sorted { a, b in
                if a.name == "未知" && b.name != "未知" { return false }
                if b.name == "未知" && a.name != "未知" { return true }
                return a.count != b.count ? a.count > b.count : a.name < b.name
            }
    }
}
