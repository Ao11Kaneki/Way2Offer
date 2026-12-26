import Foundation

struct ParsedExternalInterviewReceipt: Equatable, Sendable {
    enum Format: String, Equatable, Sendable {
        case structuredJSON
        case markdownReport
        case rawTranscript
    }

    var format: Format
    var company: String?
    var role: String?
    var roundTitle: String?
    var questionCount: Int?
    var topicsSummary: String?
    var summary: FreeAIInterviewResultSummary?
    var cleanMarkdown: String
}

enum FreeAIInterviewReceiptParser {
    private static let receiptFencePattern = #"(?is)```[ \t]*way2offer-receipt[ \t]*\r?\n([\s\S]*?)```"#
    private static let jsonFencePattern = #"(?is)```[ \t]*json[ \t]*\r?\n([\s\S]*?)```"#

    static func stripReceiptBlock(from markdown: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: receiptFencePattern) else { return markdown }
        let range = NSRange(markdown.startIndex..., in: markdown)
        let stripped = regex.stringByReplacingMatches(in: markdown, range: range, withTemplate: "")
        // Also strip trailing orphaned "导入回执" heading if nothing follows it.
        let cleaned = stripped.replacingOccurrences(
            of: #"(?m)^\s*(?:\d+\.\s*)?(?:\*\*)?导入回执[^\n]*\n*\s*$"#,
            with: "",
            options: .regularExpression
        )
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripStreamingReceipt(from markdown: String) -> (text: String, generatingReceipt: Bool) {
        let closed = stripReceiptBlock(from: markdown)
        let pattern = #"(?is)(?:\n[^\n]*导入回执[^\n]*\s*)?```[ \t]*way2offer-receipt[\s\S]*$"#
        if let range = closed.range(of: pattern, options: .regularExpression) {
            return (String(closed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines), true)
        }
        return (closed, false)
    }

    static func parse(from rawText: String) -> ParsedExternalInterviewReceipt {
        let trimmed = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ParsedExternalInterviewReceipt(format: .rawTranscript, summary: nil, cleanMarkdown: "")
        }

        if let payload = extractJSONPayload(from: trimmed) {
            let cleanMD = stripReceiptBlock(from: trimmed)
            let isPureJSON = cleanMD.hasPrefix("{") && cleanMD.hasSuffix("}")
            let fallbackMD = isPureJSON ? nil : parseMarkdownSummary(from: cleanMD)
            let questions = normalizedQuestions(from: payload.questions, overallScore: payload.overallScoreValue)
            let weakNotes = normalizedWeakNotes(from: payload.weakNotes)
            let mergedSummary = FreeAIInterviewResultSummary(
                overallScore: payload.overallScoreValue ?? fallbackMD?.overallScore,
                jdMatchScore: payload.jdMatchScoreValue ?? fallbackMD?.jdMatchScore,
                hireRecommendation: cleanString(payload.hireRecommendation) ?? fallbackMD?.hireRecommendation,
                summary: cleanString(payload.summary) ?? fallbackMD?.summary,
                jdMatchedHighlights: cleanList(payload.jdHighlights) ?? fallbackMD?.jdMatchedHighlights,
                jdGapItems: cleanList(payload.jdGaps) ?? fallbackMD?.jdGapItems,
                questions: questions ?? fallbackMD?.questions,
                weakNotes: weakNotes ?? fallbackMD?.weakNotes
            )
            let finalSummary = hasAnySummaryContent(mergedSummary) ? mergedSummary : nil
            let topicSummary = buildTopicsSummary(from: finalSummary?.questions)
            let qCount = payload.questionCount ?? finalSummary?.questions?.count
            return ParsedExternalInterviewReceipt(
                format: .structuredJSON,
                company: cleanString(payload.company),
                role: cleanString(payload.role),
                roundTitle: cleanString(payload.round),
                questionCount: qCount,
                topicsSummary: topicSummary,
                summary: finalSummary,
                cleanMarkdown: isPureJSON ? "" : cleanMD
            )
        }

        let mdSummary = parseMarkdownSummary(from: trimmed)
        let format: ParsedExternalInterviewReceipt.Format = mdSummary != nil ? .markdownReport : .rawTranscript
        let topicSummary = buildTopicsSummary(from: mdSummary?.questions)
        return ParsedExternalInterviewReceipt(
            format: format,
            company: nil,
            role: nil,
            roundTitle: nil,
            questionCount: mdSummary?.questions?.count,
            topicsSummary: topicSummary,
            summary: mdSummary,
            cleanMarkdown: trimmed
        )
    }
}

private extension FreeAIInterviewReceiptParser {
    struct ReceiptPayload: Decodable {
        var company: String?
        var role: String?
        var round: String?
        var questionCount: Int?
        var overallScore: Double?
        var jdMatchScore: Double?
        var hireRecommendation: String?
        var summary: String?
        var jdHighlights: [String]?
        var jdGaps: [String]?
        var questions: [ReceiptQuestion]?
        var weakNotes: [ReceiptWeakNote]?

        enum CodingKeys: String, CodingKey {
            case company, role, round, summary, questions
            case questionCount = "question_count"
            case overallScore = "overall_score"
            case jdMatchScore = "jd_match_score"
            case hireRecommendation = "hire_recommendation"
            case jdHighlights = "jd_highlights"
            case jdGaps = "jd_gaps"
            case weakNotes = "weak_notes"
        }

        var overallScoreValue: Int? { clampScore(overallScore) }
        var jdMatchScoreValue: Int? { clampScore(jdMatchScore) }

        private func clampScore(_ raw: Double?) -> Int? {
            guard let raw else { return nil }
            let val = Int(raw.rounded())
            return (0...100).contains(val) ? val : nil
        }

        var hasMeaningfulField: Bool {
            overallScore != nil || jdMatchScore != nil || hireRecommendation != nil ||
                summary != nil || !(questions?.isEmpty ?? true) || !(weakNotes?.isEmpty ?? true)
        }
    }

    struct ReceiptFollowUpItem: Decodable {
        var question: String?
        var answer: String?

        private enum CodingKeys: String, CodingKey {
            case question, q, answer, a
            case referenceAnswer = "reference_answer"
        }

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer(),
               let text = try? single.decode(String.self) {
                self.question = text
                self.answer = nil
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.question = (try? c.decodeIfPresent(String.self, forKey: .question))
                ?? (try? c.decodeIfPresent(String.self, forKey: .q))
            self.answer = (try? c.decodeIfPresent(String.self, forKey: .answer))
                ?? (try? c.decodeIfPresent(String.self, forKey: .referenceAnswer))
                ?? (try? c.decodeIfPresent(String.self, forKey: .a))
        }
    }

    struct ReceiptQuestion: Decodable {
        var title: String?
        var topic: String?
        var score: Double?
        var askedQuestion: String?
        var followUps: [ReceiptFollowUpItem]?
        var followUpAnswers: [ReceiptFollowUpItem]?
        var covered: [String]?
        var answerSummary: String?
        var feedback: String?
        var missed: [String]?
        var referenceAnswer: String?
        var improved: String?

        enum CodingKeys: String, CodingKey {
            case title, topic, score, covered, feedback, missed, improved
            case askedQuestion = "asked_question"
            case followUps = "follow_ups"
            case followUpAnswers = "follow_up_answers"
            case answerSummary = "answer_summary"
            case referenceAnswer = "reference_answer"
        }
    }

    struct ReceiptWeakNote: Decodable {
        var question: String?
        var keyPoints: String?

        enum CodingKeys: String, CodingKey {
            case question
            case keyPoints = "key_points"
        }
    }

    static func extractJSONPayload(from text: String) -> ReceiptPayload? {
        for pattern in [receiptFencePattern, jsonFencePattern] {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
                for match in matches.reversed() where match.numberOfRanges > 1 {
                    if let range = Range(match.range(at: 1), in: text),
                       let decoded = decodePayload(String(text[range])) {
                        return decoded
                    }
                }
            }
        }
        if text.hasPrefix("{"), text.hasSuffix("}"), let decoded = decodePayload(text) {
            return decoded
        }
        return nil
    }

    static func decodePayload(_ jsonString: String) -> ReceiptPayload? {
        let cleaned = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = cleaned.data(using: .utf8),
              let payload = try? JSONDecoder().decode(ReceiptPayload.self, from: data),
              payload.hasMeaningfulField else { return nil }
        return payload
    }
}

private extension FreeAIInterviewReceiptParser {
    static func cleanString(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func cleanList(_ values: [String]?) -> [String]? {
        guard let values else { return nil }
        let items = values.compactMap(cleanString)
        return items.isEmpty ? nil : Array(items.prefix(8))
    }

    static func normalizedQuestions(
        from raw: [ReceiptQuestion]?,
        overallScore: Int?
    ) -> [FreeAIInterviewQuestionReview]? {
        guard let raw, !raw.isEmpty else { return nil }
        let positiveScores = raw.compactMap(\.score).filter { $0 > 0 }
        let looksLikeTenScale = !positiveScores.isEmpty
            && positiveScores.allSatisfy { $0 <= 10 }
            && ((overallScore ?? 0) > 20 || positiveScores.contains { $0.truncatingRemainder(dividingBy: 1) != 0 })
        let items: [FreeAIInterviewQuestionReview] = raw.enumerated().compactMap { idx, item in
            guard let title = cleanString(item.title) else { return nil }
            let score: Int? = item.score.flatMap { val in
                let scaled = looksLikeTenScale ? Int((val * 10).rounded()) : Int(val.rounded())
                return (0...100).contains(scaled) ? scaled : nil
            }
            let (fups, fupAnswers) = normalizeFollowUps(rawFollowUps: item.followUps, rawAnswers: item.followUpAnswers)
            return FreeAIInterviewQuestionReview(
                id: "q-\(idx + 1)",
                title: title,
                topic: cleanString(item.topic),
                score: score,
                askedQuestion: cleanString(item.askedQuestion),
                followUps: fups,
                followUpAnswers: fupAnswers,
                coveredPoints: cleanList(item.covered),
                answerSummary: cleanString(item.answerSummary),
                feedback: cleanString(item.feedback),
                missed: cleanList(item.missed),
                referenceAnswer: cleanString(item.referenceAnswer),
                improved: cleanString(item.improved)
            )
        }
        return items.isEmpty ? nil : items
    }

    static func normalizeFollowUps(
        rawFollowUps: [ReceiptFollowUpItem]?,
        rawAnswers: [ReceiptFollowUpItem]?
    ) -> ([String]?, [FreeAIInterviewFollowUpAnswer]?) {
        var paired: [FreeAIInterviewFollowUpAnswer] = []
        if let rawFollowUps {
            for item in rawFollowUps {
                guard let q = cleanString(item.question) else { continue }
                paired.append(FreeAIInterviewFollowUpAnswer(question: q, answer: cleanString(item.answer) ?? ""))
            }
        }
        if let rawAnswers {
            for (idx, item) in rawAnswers.enumerated() {
                if let ans = cleanString(item.answer) {
                    let q = cleanString(item.question)
                    if let q, let hit = paired.firstIndex(where: { $0.question == q }) {
                        if paired[hit].answer.isEmpty { paired[hit].answer = ans }
                    } else if let q {
                        paired.append(FreeAIInterviewFollowUpAnswer(question: q, answer: ans))
                    } else if idx < paired.count {
                        if paired[idx].answer.isEmpty { paired[idx].answer = ans }
                    }
                } else if let plainAns = cleanString(item.question), idx < paired.count {
                    // Legacy/compact array of plain answer strings zipped by index with follow_ups.
                    if paired[idx].answer.isEmpty { paired[idx].answer = plainAns }
                }
            }
        }
        let limited = Array(paired.prefix(8))
        guard !limited.isEmpty else { return (nil, nil) }
        let questions = limited.map(\.question)
        let hasAnyAnswer = limited.contains { !$0.answer.isEmpty }
        return (questions, hasAnyAnswer ? limited : nil)
    }

    static func normalizedWeakNotes(from raw: [ReceiptWeakNote]?) -> [FreeAIInterviewWeakNote]? {
        guard let raw, !raw.isEmpty else { return nil }
        let items: [FreeAIInterviewWeakNote] = raw.enumerated().compactMap { idx, item in
            guard let q = cleanString(item.question), let pts = cleanString(item.keyPoints) else { return nil }
            return FreeAIInterviewWeakNote(id: "w-\(idx + 1)", question: q, keyPoints: pts)
        }
        return items.isEmpty ? nil : items
    }

    static func buildTopicsSummary(from questions: [FreeAIInterviewQuestionReview]?) -> String? {
        guard let questions, !questions.isEmpty else { return nil }
        var order: [String] = []
        var counts: [String: Int] = [:]
        for q in questions {
            guard let topic = q.topic, !topic.isEmpty else { continue }
            if counts[topic] == nil { order.append(topic) }
            counts[topic, default: 0] += 1
        }
        guard !order.isEmpty else { return nil }
        return order.map { "\($0)\(counts[$0] ?? 0)" }.joined(separator: "·")
    }

    static func hasAnySummaryContent(_ s: FreeAIInterviewResultSummary) -> Bool {
        s.overallScore != nil || s.jdMatchScore != nil || s.hireRecommendation != nil ||
            s.summary != nil || s.jdMatchedHighlights != nil || s.jdGapItems != nil ||
            !(s.questions?.isEmpty ?? true) || !(s.weakNotes?.isEmpty ?? true)
    }
}

private extension FreeAIInterviewReceiptParser {
    static func parseMarkdownSummary(from markdown: String) -> FreeAIInterviewResultSummary? {
        func firstInt(pattern: String) -> Int? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: markdown, range: NSRange(markdown.startIndex..., in: markdown)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: markdown),
                  let val = Int(markdown[range]),
                  (0...100).contains(val) else { return nil }
            return val
        }
        func firstString(pattern: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: markdown, range: NSRange(markdown.startIndex..., in: markdown)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: markdown) else { return nil }
            return cleanString(String(markdown[range]))
        }
        func extractList(labelPattern: String) -> [String]? {
            guard let raw = firstString(pattern: #"(?m)(?:^|\s)[\-\*]?\s*(?:\*\*|`)?"# + labelPattern + #"(?:\*\*|`)?\s*[:：]\s*([^\n]+)"#) else {
                return nil
            }
            let cleaned = raw.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            let items = cleaned
                .components(separatedBy: CharacterSet(charactersIn: "、；;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "。."))) }
                .filter { !$0.isEmpty }
            return items.isEmpty ? nil : Array(items.prefix(5))
        }

        let overall = firstInt(pattern: #"(?:综合得分|总分)\s*[:：]\s*(\d{1,3})\s*(?:/\s*100|分)?"#)
        let jdMatch = firstInt(pattern: #"(?:JD\s*匹配度|人岗匹配度|岗位匹配度)\s*[:：]\s*(\d{1,3})\s*(?:/\s*100|%|分)?"#)
        let rec = firstString(pattern: #"(?:录用倾向|倾向)\s*[:：]\s*(?:\*\*)?(强烈推荐|不推荐|推荐|待定)"#)
        let highlights = extractList(labelPattern: #"JD\s*契合亮点"#)
        let gaps = extractList(labelPattern: #"JD\s*(?:能力)?缺口"#)
        let summaryText = extractOverviewText(from: markdown)
        let questions = parseMarkdownQuestions(from: markdown)

        let result = FreeAIInterviewResultSummary(
            overallScore: overall,
            jdMatchScore: jdMatch,
            hireRecommendation: rec,
            summary: summaryText,
            jdMatchedHighlights: highlights,
            jdGapItems: gaps,
            questions: questions,
            weakNotes: nil
        )
        return hasAnySummaryContent(result) ? result : nil
    }

    static func extractOverviewText(from markdown: String) -> String? {
        let lines = markdown.components(separatedBy: .newlines)
        guard let scoreIdx = lines.firstIndex(where: { $0.contains("综合得分") || $0.contains("录用倾向") }) else {
            return nil
        }
        var collected: [String] = []
        for line in lines.dropFirst(scoreIdx + 1) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !collected.isEmpty { break }
                continue
            }
            if trimmed.hasPrefix("#") || trimmed.range(of: #"^\d+\.\s+\*\*"#, options: .regularExpression) != nil ||
                trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                break
            }
            collected.append(trimmed.replacingOccurrences(of: "**", with: ""))
            if collected.count >= 2 { break }
        }
        return cleanString(collected.joined(separator: " "))
    }

    static func parseMarkdownQuestions(from markdown: String) -> [FreeAIInterviewQuestionReview]? {
        let lines = markdown.components(separatedBy: .newlines)
        guard let startIdx = lines.firstIndex(where: { $0.contains("逐题表现") }) else { return nil }
        var items: [FreeAIInterviewQuestionReview] = []
        let scoreRegex = try? NSRegularExpression(pattern: #"(?:得分\s*[:：]?\s*)?(\d{1,3}(?:\.\d)?)\s*(/\s*(?:100|10)|分)"#)
        for line in lines.dropFirst(startIdx + 1) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("#") || trimmed.range(of: #"^\d+\.\s+\*\*(?:Top|薄弱|人岗|综合|导入回执)"#, options: .regularExpression) != nil {
                break
            }
            guard trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") else { continue }
            let body = String(trimmed.dropFirst(2)).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { continue }
            var score: Int?
            if let scoreRegex,
               let match = scoreRegex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
               let numRange = Range(match.range(at: 1), in: body),
               let unitRange = Range(match.range(at: 2), in: body),
               let rawVal = Double(body[numRange]) {
                let unit = String(body[unitRange]).replacingOccurrences(of: " ", with: "")
                let scaled = unit == "/10" ? Int((rawVal * 10).rounded()) : Int(rawVal.rounded())
                if (0...100).contains(scaled) { score = scaled }
            }
            let segments = body.components(separatedBy: CharacterSet(charactersIn: "｜|"))
            let rawTitle = (segments.first ?? body)
                .replacingOccurrences(of: #"^(?:第\s*\d+\s*题|Q\d+)\s*[:：\.、]?\s*"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            let detail = segments.dropFirst().joined(separator: "；").trimmingCharacters(in: .whitespaces)
            items.append(FreeAIInterviewQuestionReview(
                id: "q-\(items.count + 1)",
                title: rawTitle.isEmpty ? body : rawTitle,
                score: score,
                feedback: detail.isEmpty ? nil : detail
            ))
        }
        return items.isEmpty ? nil : items
    }
}
