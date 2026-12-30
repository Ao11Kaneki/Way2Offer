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

enum PersonalInterviewExtractor {
    private static let leadingMarkerPattern = #"^\s*(?:[Qq]\s*\d+\s*[\.、:：\)\]]\s*|\d+\s*[\.、:：\)\]]\s*|[（\(]\d+[）\)]\s*|[一二三四五六七八九十]+\s*[、\.]\s*|[-*•·▪︎]\s+|追问\s*\d*\s*[:：]\s*)"#

    static func splitQuestions(from rawText: String) -> [String] {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [String] = []
        var seen = Set<String>()
        for rawLine in normalized.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            // Skip pure section headers like "## 一面" or divider lines
            if trimmed.hasPrefix("#") && trimmed.count <= 20 && !trimmed.contains("？") && !trimmed.contains("?") { continue }
            if trimmed.allSatisfy({ $0 == "-" || $0 == "=" || $0 == "*" || $0 == "_" }) { continue }
            let cleaned = trimmed.replacingOccurrences(of: leadingMarkerPattern, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleaned.count >= 2 else { continue }
            let key = InterviewImportIndex.normalized(cleaned)
            if !key.isEmpty && seen.insert(key).inserted {
                out.append(cleaned)
            }
        }
        return out
    }

    static func tokenize(_ text: String) -> [String] {
        let lowered = text.lowercased()
        var tokens: [String] = []
        var asciiBuf = ""
        var cjkChars: [Character] = []
        func flushAscii() {
            if asciiBuf.count >= 2 { tokens.append(asciiBuf) }
            asciiBuf = ""
        }
        func flushCjk() {
            if cjkChars.count >= 2 {
                for i in 0..<(cjkChars.count - 1) {
                    tokens.append(String(cjkChars[i...i + 1]))
                }
            }
            cjkChars = []
        }
        for ch in lowered {
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == "+" || ch == "#") {
                flushCjk()
                asciiBuf.append(ch)
            } else if ch.unicodeScalars.first.map({ (0x4E00...0x9FFF).contains($0.value) }) == true {
                flushAscii()
                cjkChars.append(ch)
            } else {
                flushAscii()
                flushCjk()
            }
        }
        flushAscii()
        flushCjk()
        return Array(Set(tokens))
    }

    static func matchScore(rawQuestion: String, question: InterviewQuestion, tokens: [String]) -> Int {
        let normRaw = InterviewImportIndex.normalized(rawQuestion)
        let normTitle = InterviewImportIndex.normalized(question.title)
        if !normRaw.isEmpty && normRaw == normTitle { return 100 }
        if !normRaw.isEmpty && question.raw.strings("aliases").contains(where: { InterviewImportIndex.normalized($0) == normRaw }) {
            return 95
        }
        if !normRaw.isEmpty && !normTitle.isEmpty && (normTitle.contains(normRaw) || normRaw.contains(normTitle)) && min(normRaw.count, normTitle.count) >= 4 {
            return 80
        }
        guard !tokens.isEmpty else { return 0 }
        let hay = ([question.title, question.topic] + question.raw.strings("aliases")).joined(separator: " ").lowercased()
        var hits = 0
        for tok in tokens where hay.contains(tok) { hits += 1 }
        return hits * 100 / max(tokens.count, 3)
    }

    static func eligiblePool(
        projectIDs: [String],
        experienceIDs: [String],
        questions: [InterviewQuestion]
    ) -> [InterviewQuestion] {
        let active = questions.filter { !$0.isDeprecated }
        let pSet = Set(projectIDs)
        let eSet = Set(experienceIDs)
        if pSet.isEmpty && eSet.isEmpty {
            return active.filter { !$0.isScopedEntity }
        }
        return active.filter { q in
            if q.section == "项目" { return pSet.contains(q.project) }
            if q.section == "实习/正职" { return eSet.contains(q.experience) }
            return true
        }
    }

    static func bestLocalMatchID(
        for rawQuestion: String,
        projectIDs: [String],
        experienceIDs: [String],
        questions: [InterviewQuestion]
    ) -> String? {
        let pool = eligiblePool(projectIDs: projectIDs, experienceIDs: experienceIDs, questions: questions)
        let tokens = tokenize(rawQuestion)
        let hasEntityScope = !projectIDs.isEmpty || !experienceIDs.isEmpty
        var bestID: String?
        var bestScore = 0
        for q in pool {
            var score = matchScore(rawQuestion: rawQuestion, question: q, tokens: tokens)
            if hasEntityScope && q.isScopedEntity && score >= 25 { score += 15 }
            if score > bestScore {
                bestScore = score
                bestID = q.id
            }
        }
        return bestScore >= 42 ? bestID : nil
    }

    static func extractLocally(rawText: String, questions: [InterviewQuestion]) -> [PersonalInterviewItem] {
        let lines = splitQuestions(from: rawText)
        return lines.enumerated().map { idx, text in
            let matched = bestLocalMatchID(for: text, projectIDs: [], experienceIDs: [], questions: questions)
            return PersonalInterviewItem(
                id: "item-\(idx + 1)",
                rawQuestion: text,
                linkedQuestionIDs: matched.map { [$0] } ?? []
            )
        }
    }

    static func rematchLocally(items: [PersonalInterviewItem], questions: [InterviewQuestion]) -> [PersonalInterviewItem] {
        let validByID = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        return items.map { item in
            var copy = item
            // Keep existing valid links that still match the item's marked scope, or fill best match if empty/out-of-scope
            let pSet = Set(item.projectIDs)
            let eSet = Set(item.experienceIDs)
            let kept = item.linkedQuestionIDs.filter { qid in
                guard let q = validByID[qid] else { return false }
                if q.section == "项目" { return pSet.contains(q.project) }
                if q.section == "实习/正职" { return eSet.contains(q.experience) }
                return true
            }
            let matchQuery = ([item.rawQuestion] + item.followups.map(\.q)).joined(separator: " ")
            if !kept.isEmpty {
                copy.linkedQuestionIDs = kept
                copy.questionID = kept[0]
            } else if let hit = bestLocalMatchID(for: matchQuery, projectIDs: item.projectIDs, experienceIDs: item.experienceIDs, questions: questions) {
                copy.linkedQuestionIDs = [hit]
                copy.questionID = hit
            } else {
                copy.linkedQuestionIDs = []
                copy.questionID = ""
            }
            return copy
        }
    }

    private struct AIExtractResponse: Decodable {
        struct FollowupWire: Decodable {
            let q: String
            let a: String
            init(from decoder: Decoder) throws {
                if let s = try? decoder.singleValueContainer().decode(String.self) {
                    self.q = s
                    self.a = ""
                } else {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    self.q = (try? c.decode(String.self, forKey: .q)) ?? ""
                    self.a = (try? c.decode(String.self, forKey: .a)) ?? ""
                }
            }
            enum CodingKeys: String, CodingKey { case q, a }
        }
        struct Entry: Decodable {
            let raw_question: String?
            let question: String?
            let followups: [FollowupWire]?
            let linked_question_ids: [String]?
            let question_id: String?
            let note: String?
        }
        let items: [Entry]?
    }

    static func extractWithAI(
        rawText: String,
        client: InterviewAIClient,
        questions: [InterviewQuestion]
    ) async throws -> [PersonalInterviewItem] {
        let cleanRaw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanRaw.isEmpty else { throw InterviewError.message("请先粘贴个人面经原文。") }
        let generalPool = questions.filter { !$0.isDeprecated && !$0.isScopedEntity }
        let candidateLines = generalPool.prefix(240).map { "[\($0.id)] \($0.topic) | \($0.title)" }.joined(separator: "\n")
        let system = """
        你是面试题提取与知识库关联助手。任务：从用户的个人真实面经原文中按「问题点」提取面试官问过的所有问题，并将同一问题点下的连环追问统一拆入 followups 数组（每条含 q 与可选 a），仅从给定知识库已有通用题中尝试关联等价考点的题号。
        严格规则：
        1. 每条 item 代表一个核心问题点：raw_question 放精炼的一句主问题；该问题点下的连环追问逐条放入 followups 数组（[{"q":"追问1","a":""}]，无追问可省略或返回 []），绝不遗漏原问题也不把长串追问全塞进 raw_question。
        2. 只做关联知识库已有题，绝不编造新题号！若知识库中无等价题（或该题明显是候选人个人项目/实习题，须待用户下一步标记项目后再匹配），linked_question_ids 必须返回空数组 []。
        3. 只返回严格 JSON：{"items":[{"raw_question":"核心主问题","followups":[{"q":"追问1","a":""}],"linked_question_ids":["BG-001"],"note":"可选备注"}]}
        """
        let payload = """
        【个人面经原文】
        \(String(cleanRaw.prefix(12000)))

        【知识库已有通用题候选（仅可从中挑选已有 ID，未命中留空 []）】
        \(candidateLines)
        """
        let rawReply = try await client.request(system: system, payload: payload)
        let data = InterviewJDMemorizationSelector.extractJSONObject(from: rawReply)
        guard let decoded = try? JSONDecoder().decode(AIExtractResponse.self, from: data),
              let entries = decoded.items, !entries.isEmpty else {
            throw InterviewError.message("AI 提取结果格式无法解析，请重试或改用快速本地提取。")
        }
        let allowedIDs = Set(generalPool.map(\.id))
        var out: [PersonalInterviewItem] = []
        for (idx, e) in entries.enumerated() {
            let text = (e.raw_question ?? e.question ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            var links = (e.linked_question_ids ?? []).filter { allowedIDs.contains($0) }
            if let qid = e.question_id, allowedIDs.contains(qid), !links.contains(qid) {
                links.insert(qid, at: 0)
            }
            out.append(PersonalInterviewItem(
                id: "item-\(idx + 1)",
                rawQuestion: text,
                followups: (e.followups ?? []).map { PersonalInterviewFollowup(q: $0.q, a: $0.a) },
                linkedQuestionIDs: links,
                note: (e.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        guard !out.isEmpty else { throw InterviewError.message("未能从原文中提取到有效问题。") }
        return out
    }
}
