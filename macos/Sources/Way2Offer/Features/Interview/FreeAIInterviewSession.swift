import Foundation

struct FreeAIInterviewTurn: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var role: String // "assistant" | "user"
    var content: String
    var createdAt: String

    init(id: String = UUID().uuidString, role: String, content: String, createdAt: String = InterviewClock.timestamp()) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }

    var isAssistant: Bool { role == "assistant" }
}

enum JobApplicationStatus: String, CaseIterable, Identifiable, Sendable {
    case planned = "planned"
    case applied = "applied"
    case writtenTest = "written_test"
    case interview1 = "interview_1"
    case interview2 = "interview_2"
    case interview3 = "interview_3"
    case hr = "hr"
    case offer = "offer"
    case rejected = "rejected"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .planned: "待投递"
        case .applied: "已投递"
        case .writtenTest: "笔试测评"
        case .interview1: "一面"
        case .interview2: "二面"
        case .interview3: "三面"
        case .hr: "HR面"
        case .offer: "Offer"
        case .rejected: "未通过"
        }
    }

    var stageRank: Int {
        switch self {
        case .planned: 0
        case .applied: 1
        case .writtenTest: 2
        case .interview1: 3
        case .interview2: 4
        case .interview3: 5
        case .hr: 6
        case .offer: 7
        case .rejected: 8
        }
    }

    var isSubmitted: Bool { self != .planned }
    var isInProgress: Bool { [.writtenTest, .interview1, .interview2, .interview3, .hr].contains(self) }
    var reachedInterview: Bool { [.interview1, .interview2, .interview3, .hr, .offer].contains(self) }

    static func parse(_ raw: String?) -> JobApplicationStatus {
        let key = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = JobApplicationStatus(rawValue: key) { return direct }
        switch key {
        case "已投递": return .applied
        case "笔试", "笔试测评", "测评": return .writtenTest
        case "一面": return .interview1
        case "二面": return .interview2
        case "三面": return .interview3
        case "HR面", "HR": return .hr
        case "Offer", "offer": return .offer
        case "已结束", "已挂", "未通过", "终止": return .rejected
        default: return .planned
        }
    }
}

enum JobApplicationType: String, CaseIterable, Identifiable, Sendable {
    case summerIntern = "summer_intern"
    case dailyIntern = "daily_intern"
    case autumnCampus = "autumn_campus"
    case springCampus = "spring_campus"
    case social = "social"
    case other = "other"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .summerIntern: "暑期实习"
        case .dailyIntern: "日常实习"
        case .autumnCampus: "秋招"
        case .springCampus: "春招"
        case .social: "社招"
        case .other: "其他"
        }
    }

    static func displayLabel(_ raw: String?) -> String {
        let clean = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }
        if let matched = JobApplicationType(rawValue: clean) { return matched.title }
        return clean
    }
}

struct InterviewJobDescription: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var company: String
    var role: String
    var content: String
    var sheetId: String? = nil
    var department: String? = nil
    var jobType: String? = nil
    var location: String? = nil
    var status: String? = nil
    var appliedDate: String? = nil
    var nextInterviewDate: String? = nil
    var channel: String? = nil
    var url: String? = nil
    var notes: String? = nil
    var customFields: [String: String]? = nil
    var createdAt: String
    var updatedAt: String

    var hasJDContent: Bool {
        !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var effectiveStatus: JobApplicationStatus {
        JobApplicationStatus.parse(status)
    }

    var jobTypeLabel: String {
        JobApplicationType.displayLabel(jobType)
    }

    var displayTitle: String {
        let c = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = role.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeRole = r.isEmpty ? "未命名岗位" : r
        return c.isEmpty ? safeRole : "\(c) · \(safeRole)"
    }

    var pickerLabel: String {
        hasJDContent ? displayTitle : "\(displayTitle)（未填 JD）"
    }
}

enum InterviewJobDescriptions {
    static let fileRelativePath = "data/job_descriptions.json"
    static let channelPresets = ["官网", "内推", "Boss直聘", "实习僧", "牛客", "猎聘"]

    static func fileURL(in libraryRoot: URL) -> URL {
        libraryRoot.appendingPathComponent(fileRelativePath)
    }

    static func load(from libraryRoot: URL) -> [InterviewJobDescription] {
        let url = fileURL(in: libraryRoot)
        guard let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([InterviewJobDescription].self, from: data) else {
            return []
        }
        return items.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func save(_ items: [InterviewJobDescription], to libraryRoot: URL) throws {
        let url = fileURL(in: libraryRoot)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(items).write(to: url, options: .atomic)
    }

    private static func cleanOptional(_ value: String?) -> String? {
        let trimmed = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    static func upsert(
        existingID: String?,
        company: String,
        role: String,
        content: String,
        in items: inout [InterviewJobDescription]
    ) -> InterviewJobDescription? {
        let cleanContent = ExternalAIInterviewPrompt.normalizeJobDescription(content, maxCharacters: 20_000).text
        guard !cleanContent.isEmpty else { return nil }
        let cleanCompany = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRole = role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "后端工程师" : role.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = InterviewClock.timestamp()

        if let existingID, let idx = items.firstIndex(where: { $0.id == existingID }) {
            items[idx].company = cleanCompany
            items[idx].role = cleanRole
            items[idx].content = cleanContent
            items[idx].updatedAt = now
            let updated = items.remove(at: idx)
            items.insert(updated, at: 0)
            return updated
        }
        if let idx = items.firstIndex(where: {
            $0.company == cleanCompany && $0.role == cleanRole && ($0.content == cleanContent || !$0.hasJDContent)
        }) {
            items[idx].content = cleanContent
            items[idx].updatedAt = now
            let existing = items.remove(at: idx)
            items.insert(existing, at: 0)
            return existing
        }
        let created = InterviewJobDescription(
            id: "jd-\(InterviewClock.day().replacingOccurrences(of: "-", with: ""))-\(UUID().uuidString.prefix(8))",
            company: cleanCompany,
            role: cleanRole,
            content: cleanContent,
            createdAt: now,
            updatedAt: now
        )
        items.insert(created, at: 0)
        return created
    }

    private static func cleanCustomFields(_ map: [String: String]?) -> [String: String]? {
        guard let map, !map.isEmpty else { return nil }
        var out: [String: String] = [:]
        for (k, v) in map {
            let ck = k.trimmingCharacters(in: .whitespacesAndNewlines)
            let cv = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ck.isEmpty && !cv.isEmpty { out[ck] = cv }
        }
        return out.isEmpty ? nil : out
    }

    @discardableResult
    static func saveApplication(
        existingID: String?,
        company: String,
        role: String,
        sheetId: String? = nil,
        department: String? = nil,
        jobType: String? = nil,
        location: String? = nil,
        status: String? = nil,
        appliedDate: String? = nil,
        nextInterviewDate: String? = nil,
        channel: String? = nil,
        url: String? = nil,
        notes: String? = nil,
        customFields: [String: String]? = nil,
        content: String = "",
        in items: inout [InterviewJobDescription]
    ) -> InterviewJobDescription? {
        let cleanCompany = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCompany.isEmpty || !cleanRole.isEmpty else { return nil }
        let cleanContent = ExternalAIInterviewPrompt.normalizeJobDescription(content, maxCharacters: 20_000).text
        let now = InterviewClock.timestamp()

        if let existingID, let idx = items.firstIndex(where: { $0.id == existingID }) {
            items[idx].company = cleanCompany
            items[idx].role = cleanRole
            items[idx].content = cleanContent
            items[idx].sheetId = cleanOptional(sheetId)
            items[idx].department = cleanOptional(department)
            items[idx].jobType = cleanOptional(jobType)
            items[idx].location = cleanOptional(location)
            items[idx].status = cleanOptional(status)
            items[idx].appliedDate = cleanOptional(appliedDate)
            items[idx].nextInterviewDate = cleanOptional(nextInterviewDate)
            items[idx].channel = cleanOptional(channel)
            items[idx].url = cleanOptional(url)
            items[idx].notes = cleanOptional(notes)
            items[idx].customFields = cleanCustomFields(customFields)
            items[idx].updatedAt = now
            let updated = items.remove(at: idx)
            items.insert(updated, at: 0)
            return updated
        }
        let created = InterviewJobDescription(
            id: "jd-\(InterviewClock.day().replacingOccurrences(of: "-", with: ""))-\(UUID().uuidString.prefix(8))",
            company: cleanCompany,
            role: cleanRole,
            content: cleanContent,
            sheetId: cleanOptional(sheetId),
            department: cleanOptional(department),
            jobType: cleanOptional(jobType),
            location: cleanOptional(location),
            status: cleanOptional(status),
            appliedDate: cleanOptional(appliedDate),
            nextInterviewDate: cleanOptional(nextInterviewDate),
            channel: cleanOptional(channel),
            url: cleanOptional(url),
            notes: cleanOptional(notes),
            customFields: cleanCustomFields(customFields),
            createdAt: now,
            updatedAt: now
        )
        items.insert(created, at: 0)
        return created
    }
}

enum FreeAIInterviewSource: String, Codable, Equatable, Sendable {
    case inApp
    case externalReceipt

    var shortTag: String {
        switch self {
        case .inApp: "自由 AI"
        case .externalReceipt: "外部 AI"
        }
    }

    var badgeTitle: String {
        switch self {
        case .inApp: "自由 AI 面试"
        case .externalReceipt: "外部 AI 回执"
        }
    }
}

struct FreeAIInterviewFollowUpAnswer: Codable, Equatable, Sendable {
    var question: String
    var answer: String

    init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }
}

struct FreeAIInterviewQuestionReview: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var topic: String?
    var score: Int?
    var askedQuestion: String? = nil
    var followUps: [String]? = nil
    var followUpAnswers: [FreeAIInterviewFollowUpAnswer]? = nil
    var coveredPoints: [String]? = nil
    var answerSummary: String?
    var feedback: String?
    var missed: [String]?
    var referenceAnswer: String? = nil
    var improved: String?
    var mastered: Bool? = nil

    var effectiveReferenceAnswer: String? {
        if let ref = referenceAnswer?.trimmingCharacters(in: .whitespacesAndNewlines), !ref.isEmpty { return ref }
        if let imp = improved?.trimmingCharacters(in: .whitespacesAndNewlines), !imp.isEmpty { return imp }
        return nil
    }

    var effectiveFollowUpItems: [FreeAIInterviewFollowUpAnswer] {
        if let details = followUpAnswers, !details.isEmpty {
            return details
        }
        return (followUps ?? []).map { FreeAIInterviewFollowUpAnswer(question: $0, answer: "") }
    }

    var isMastered: Bool { mastered == true }

    init(
        id: String = UUID().uuidString,
        title: String,
        topic: String? = nil,
        score: Int? = nil,
        askedQuestion: String? = nil,
        followUps: [String]? = nil,
        followUpAnswers: [FreeAIInterviewFollowUpAnswer]? = nil,
        coveredPoints: [String]? = nil,
        answerSummary: String? = nil,
        feedback: String? = nil,
        missed: [String]? = nil,
        referenceAnswer: String? = nil,
        improved: String? = nil,
        mastered: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.topic = topic
        self.score = score
        self.askedQuestion = askedQuestion
        self.followUps = followUps
        self.followUpAnswers = followUpAnswers
        self.coveredPoints = coveredPoints
        self.answerSummary = answerSummary
        self.feedback = feedback
        self.missed = missed
        self.referenceAnswer = referenceAnswer
        self.improved = improved
        self.mastered = mastered
    }
}

struct FreeAIInterviewWeakNote: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var question: String
    var keyPoints: String

    init(id: String = UUID().uuidString, question: String, keyPoints: String) {
        self.id = id
        self.question = question
        self.keyPoints = keyPoints
    }
}

struct ExternalInterviewDraftContext: Codable, Equatable, Sendable {
    var companyName: String
    var role: String
    var round: String
    var questionCount: Int
    var topicsSummary: String
    var resumeTitle: String?
    var jobDescriptionID: String?
    var jobDescription: String?
    var copiedAt: String
    var previousSessionID: String? = nil
}

struct FreeAIInterviewResultSummary: Codable, Equatable, Sendable {
    var overallScore: Int?
    var jdMatchScore: Int?
    var hireRecommendation: String?
    var summary: String? = nil
    var jdMatchedHighlights: [String]?
    var jdGapItems: [String]?
    var questions: [FreeAIInterviewQuestionReview]? = nil
    var weakNotes: [FreeAIInterviewWeakNote]? = nil

    var compactLabel: String {
        var parts: [String] = []
        if let overallScore { parts.append("\(overallScore)分") }
        if let jdMatchScore { parts.append("匹配\(jdMatchScore)%") }
        if let hireRecommendation, !hireRecommendation.isEmpty { parts.append(hireRecommendation) }
        return parts.joined(separator: " · ")
    }

    static func parse(from markdown: String) -> FreeAIInterviewResultSummary? {
        FreeAIInterviewReceiptParser.parse(from: markdown).summary
    }
}

struct FreeAIInterviewSession: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var createdAt: String
    var finishedAt: String?
    var role: String
    var roundTitle: String
    var questionCount: Int
    var topicsSummary: String
    var resumeTitle: String?
    var profileID: String
    var providerName: String
    var modelName: String
    var systemPrompt: String
    var messages: [FreeAIInterviewTurn]
    var active: Bool
    var companyName: String? = nil
    var jobDescriptionID: String? = nil
    var jobDescription: String? = nil
    var resultSummary: FreeAIInterviewResultSummary? = nil
    var source: FreeAIInterviewSource? = nil
    var previousSessionID: String? = nil

    var effectiveSource: FreeAIInterviewSource { source ?? .inApp }
    var isExternalReceipt: Bool { effectiveSource == .externalReceipt }

    var effectiveQuestionCount: Int {
        if let count = resultSummary?.questions?.count, count > 0 { return count }
        return questionCount
    }

    var displayTitle: String {
        let c = companyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return c.isEmpty ? role : "\(c) · \(role)"
    }

    var hasJobDescription: Bool {
        !(jobDescription?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var userTurnCount: Int {
        messages.filter { !$0.isAssistant }.count
    }

    var compactMetricsSubtitle: String {
        if active {
            return "进行中 · \(userTurnCount) 轮对话"
        }
        var parts: [String] = []
        if effectiveQuestionCount > 0 { parts.append("\(effectiveQuestionCount) 题") }
        if let label = resultSummary?.compactLabel, !label.isEmpty {
            parts.append(label)
        } else if isExternalReceipt {
            parts.append(providerName)
        } else {
            parts.append("\(userTurnCount) 轮作答")
        }
        return parts.joined(separator: " · ")
    }

    /// Parses the latest `[第 X/N 题 ...]` progress tag emitted by the interviewer.
    var latestProgressTag: String? {
        for turn in messages.reversed() where turn.isAssistant {
            let firstLine = turn.content.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? ""
            if let start = firstLine.firstIndex(of: "["),
               let end = firstLine[start...].firstIndex(of: "]"),
               firstLine[start...end].contains("第") {
                return String(firstLine[start...end])
            }
        }
        return nil
    }

    var weakNotesMarkdown: String? {
        guard let notes = resultSummary?.weakNotes, !notes.isEmpty else { return nil }
        return notes.enumerated().map { idx, item in
            "### \(idx + 1). \(item.question)\n\(item.keyPoints)"
        }.joined(separator: "\n\n")
    }

    var transcriptMarkdown: String {
        let heading = isExternalReceipt ? "外部 AI 模拟面试复盘" : "自由 AI 模拟面试复盘"
        var parts: [String] = [
            "# \(heading)：\(displayTitle)",
            "- 来源：\(effectiveSource.badgeTitle)（\(providerName)\(modelName.isEmpty ? "" : " / \(modelName)")）",
            "- 时间：\(createdAt.prefix(16).replacingOccurrences(of: "T", with: " "))",
            "- 风格与题量：\(roundTitle) · \(effectiveQuestionCount) 题\(topicsSummary.isEmpty ? "" : "（\(topicsSummary)）")"
        ]
        if let resumeTitle, !resumeTitle.isEmpty {
            parts.append("- 简历：\(resumeTitle)")
        }
        if let resultSummary, !resultSummary.compactLabel.isEmpty {
            parts.append("- 评估结果：\(resultSummary.compactLabel)")
        }
        if let summaryText = resultSummary?.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summaryText.isEmpty {
            parts.append("")
            parts.append("## 综合总评")
            parts.append(summaryText)
        }
        if let highlights = resultSummary?.jdMatchedHighlights, !highlights.isEmpty {
            parts.append("- JD 契合亮点：\(highlights.joined(separator: "、"))")
        }
        if let gaps = resultSummary?.jdGapItems, !gaps.isEmpty {
            parts.append("- JD 能力缺口：\(gaps.joined(separator: "、"))")
        }
        if let questions = resultSummary?.questions, !questions.isEmpty {
            parts.append("")
            parts.append("## 逐题复盘")
            for (idx, q) in questions.enumerated() {
                let scoreText = q.score.map { "（\($0) 分）" } ?? ""
                let topicText = q.topic.flatMap { $0.isEmpty ? nil : "[\($0)] " } ?? ""
                parts.append("### \(idx + 1). \(topicText)\(q.title)\(scoreText)")
                if let asked = q.askedQuestion, !asked.isEmpty { parts.append("- 面试官提问：\(asked)") }
                let fupItems = q.effectiveFollowUpItems
                if !fupItems.isEmpty {
                    parts.append("- 面试官追问：" + fupItems.map(\.question).joined(separator: "；"))
                }
                if let covered = q.coveredPoints, !covered.isEmpty {
                    parts.append("- 答到的点：" + covered.joined(separator: "；"))
                } else if let ans = q.answerSummary, !ans.isEmpty {
                    parts.append("- 回答要点：\(ans)")
                }
                if let missed = q.missed, !missed.isEmpty {
                    parts.append("- 答错与遗漏：" + missed.joined(separator: "；"))
                }
                if let fb = q.feedback, !fb.isEmpty { parts.append("- 点评：\(fb)") }
                if let ref = q.effectiveReferenceAnswer { parts.append("- 主问题标准答案：\(ref)") }
                for (fIdx, fu) in fupItems.enumerated() where !fu.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    parts.append("- 追问 \(fIdx + 1)（\(fu.question)）标准答案：\(fu.answer)")
                }
                parts.append("")
            }
        }
        if let jd = jobDescription?.trimmingCharacters(in: .whitespacesAndNewlines), !jd.isEmpty {
            parts.append("")
            parts.append("## 本场岗位 JD")
            parts.append(jd)
        }
        let cleanedTurns = messages.compactMap { turn -> (Bool, String)? in
            let text = turn.isAssistant
                ? FreeAIInterviewReceiptParser.stripReceiptBlock(from: turn.content)
                : turn.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (turn.isAssistant, text)
        }
        if !cleanedTurns.isEmpty {
            parts.append("")
            parts.append(isExternalReceipt ? "## 原始回执记录" : "## 完整对话记录")
            for (isAssistant, content) in cleanedTurns {
                if !isExternalReceipt || cleanedTurns.count > 1 {
                    parts.append(isAssistant ? "### 面试官" : "### 候选人")
                }
                parts.append(content)
                parts.append("")
            }
        }
        return parts.joined(separator: "\n")
    }
}

enum FreeAIInterviewStorage {
    static let folderRelativePath = "练习记录/free_sessions"

    static func folderURL(in libraryRoot: URL) -> URL {
        libraryRoot.appendingPathComponent(folderRelativePath, isDirectory: true)
    }

    static func fileURL(for id: String, in libraryRoot: URL) -> URL {
        folderURL(in: libraryRoot).appendingPathComponent("\(id).json")
    }

    static func loadAll(from libraryRoot: URL) -> [FreeAIInterviewSession] {
        let dir = folderURL(in: libraryRoot)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        let decoder = JSONDecoder()
        return urls
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(FreeAIInterviewSession.self, from: data)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func save(_ session: FreeAIInterviewSession, to libraryRoot: URL) throws {
        let dir = folderURL(in: libraryRoot)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(session)
        try data.write(to: fileURL(for: session.id, in: libraryRoot), options: .atomic)
    }

    static func delete(id: String, from libraryRoot: URL) throws {
        let url = fileURL(for: id, in: libraryRoot)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

extension InterviewStore {
    var activeFreeSession: FreeAIInterviewSession? {
        guard let id = activeFreeSessionID else { return nil }
        return freeSessions.first { $0.id == id }
    }

    @discardableResult
    func saveJobDescription(
        existingID: String?,
        company: String,
        role: String,
        content: String
    ) -> InterviewJobDescription? {
        guard let saved = InterviewJobDescriptions.upsert(
            existingID: existingID,
            company: company,
            role: role,
            content: content,
            in: &jobDescriptions
        ) else { return nil }
        if let libraryRoot = root {
            do {
                try InterviewJobDescriptions.save(jobDescriptions, to: libraryRoot)
                onLibraryMutated?()
            } catch {
                self.error = "保存岗位 JD 失败：\(error.localizedDescription)"
            }
        }
        return saved
    }

    @discardableResult
    func saveJobApplication(
        existingID: String?,
        company: String,
        role: String,
        sheetId: String? = nil,
        department: String? = nil,
        jobType: String? = nil,
        location: String? = nil,
        status: String? = nil,
        appliedDate: String? = nil,
        nextInterviewDate: String? = nil,
        channel: String? = nil,
        url: String? = nil,
        notes: String? = nil,
        customFields: [String: String]? = nil,
        content: String = ""
    ) -> InterviewJobDescription? {
        guard let saved = InterviewJobDescriptions.saveApplication(
            existingID: existingID,
            company: company,
            role: role,
            sheetId: sheetId,
            department: department,
            jobType: jobType,
            location: location,
            status: status,
            appliedDate: appliedDate,
            nextInterviewDate: nextInterviewDate,
            channel: channel,
            url: url,
            notes: notes,
            customFields: customFields,
            content: content,
            in: &jobDescriptions
        ) else { return nil }
        persistJobDescriptions("保存投递记录失败")
        return saved
    }

    func mutateJobApplication(id: String, _ transform: (inout InterviewJobDescription) -> Void) {
        guard let idx = jobDescriptions.firstIndex(where: { $0.id == id }) else { return }
        transform(&jobDescriptions[idx])
        jobDescriptions[idx].updatedAt = InterviewClock.timestamp()
        persistJobDescriptions("更新投递记录失败")
    }

    func updateJobApplicationStatus(id: String, statusID: String) {
        let opt = jobBoard.resolveStatusOption(for: statusID)
        mutateJobApplication(id: id) { item in
            item.status = opt.id
            if opt.resolvedStage != .planned && (item.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                item.appliedDate = InterviewClock.day()
            }
        }
    }

    func saveJobBoard(_ board: JobBoardSchema) {
        var normalized = JobBoardSchema.normalized(board)
        normalized.updatedAt = InterviewClock.timestamp()
        jobBoard = normalized
        if let libraryRoot = root {
            do {
                try JobBoardSchema.save(normalized, to: libraryRoot)
                publishWidgetSnapshot()
                onLibraryMutated?()
            } catch {
                self.error = "保存表格配置失败：\(error.localizedDescription)"
            }
        }
    }

    @discardableResult
    func saveJobApplicationRecord(
        existingID: String?,
        sheetId: String,
        company: String,
        department: String? = nil,
        role: String,
        location: String? = nil,
        status: String? = nil,
        appliedDate: String? = nil,
        nextInterviewDate: String? = nil,
        channel: String? = nil,
        url: String? = nil,
        notes: String? = nil,
        jdId: String? = nil,
        customFields: [String: String]? = nil,
        timeline: [JobApplicationTimelineEntry]? = nil
    ) -> JobApplicationRecord? {
        let cleanCompany = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCompany.isEmpty || !cleanRole.isEmpty else { return nil }
        func cleanOpt(_ s: String?) -> String? {
            let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        var cleanCF: [String: String] = [:]
        for (k, v) in customFields ?? [:] {
            let ck = k.trimmingCharacters(in: .whitespacesAndNewlines)
            let cv = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ck.isEmpty && !cv.isEmpty { cleanCF[ck] = cv }
        }
        var next = jobBoard
        var list = next.allRecords
        let now = InterviewClock.timestamp()
        let resolvedSheet = sheetId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (next.sheets.first?.id ?? "")
            : sheetId.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved: JobApplicationRecord
        let cleanTimeline: [JobApplicationTimelineEntry]? = timeline.map { entries in
            next.sortTimeline(entries.compactMap { e -> JobApplicationTimelineEntry? in
                let lbl = e.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let dt = e.date.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !lbl.isEmpty || !dt.isEmpty else { return nil }
                let out = JobApplicationTimelineEntry.normalizedOutcome(e.outcome)
                let note = (e.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return JobApplicationTimelineEntry(
                    id: e.id.isEmpty ? "tl-\(UUID().uuidString.prefix(8).lowercased())" : e.id,
                    date: JobBoardSchema.normalizeTimelineDate(dt),
                    label: lbl,
                    statusId: e.statusId ?? next.inferStatusID(forLabel: lbl, outcome: out),
                    outcome: out,
                    note: note.isEmpty ? nil : note,
                    personalInterviewId: cleanOpt(e.personalInterviewId)
                )
            })
        }
        if let existingID, let idx = list.firstIndex(where: { $0.id == existingID }) {
            list[idx].sheetId = resolvedSheet
            list[idx].company = cleanCompany
            list[idx].department = cleanOpt(department)
            list[idx].role = cleanRole
            list[idx].location = cleanOpt(location)
            list[idx].status = cleanOpt(status)
            list[idx].appliedDate = cleanOpt(appliedDate)
            list[idx].nextInterviewDate = cleanOpt(nextInterviewDate)
            list[idx].channel = cleanOpt(channel)
            list[idx].url = cleanOpt(url)
            list[idx].notes = cleanOpt(notes)
            list[idx].jdId = cleanOpt(jdId)
            list[idx].customFields = cleanCF.isEmpty ? nil : cleanCF
            if let cleanTimeline {
                list[idx].timeline = cleanTimeline.isEmpty ? nil : cleanTimeline
            }
            list[idx].updatedAt = now
            saved = list.remove(at: idx)
            list.insert(saved, at: 0)
        } else {
            let statusOpt = next.resolveStatusOption(for: status)
            let seedDate = cleanOpt(appliedDate) ?? InterviewClock.day()
            var finalTimeline: [JobApplicationTimelineEntry] = cleanTimeline ?? []
            if finalTimeline.isEmpty && cleanOpt(status) != nil {
                finalTimeline = [JobApplicationTimelineEntry(
                    id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
                    date: seedDate,
                    label: statusOpt.label,
                    statusId: statusOpt.id
                )]
            }
            let initialTimeline: [JobApplicationTimelineEntry]? = finalTimeline.isEmpty ? nil : finalTimeline
            saved = JobApplicationRecord(
                id: "app-\(InterviewClock.day().replacingOccurrences(of: "-", with: ""))-\(UUID().uuidString.prefix(8))",
                sheetId: resolvedSheet,
                company: cleanCompany,
                department: cleanOpt(department),
                role: cleanRole,
                location: cleanOpt(location),
                status: cleanOpt(status),
                appliedDate: cleanOpt(appliedDate),
                nextInterviewDate: cleanOpt(nextInterviewDate),
                channel: cleanOpt(channel),
                url: cleanOpt(url),
                notes: cleanOpt(notes),
                jdId: cleanOpt(jdId),
                customFields: cleanCF.isEmpty ? nil : cleanCF,
                timeline: initialTimeline,
                createdAt: now,
                updatedAt: now
            )
            list.insert(saved, at: 0)
        }
        next.records = list
        saveJobBoard(next)
        return saved
    }

    func mutateJobApplicationRecord(id: String, _ transform: (inout JobApplicationRecord) -> Void) {
        var next = jobBoard
        var list = next.allRecords
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        transform(&list[idx])
        list[idx].updatedAt = InterviewClock.timestamp()
        next.records = list
        saveJobBoard(next)
    }

    func updateJobApplicationRecordStatus(id: String, statusID: String) {
        let boardCopy = jobBoard
        let today = InterviewClock.day()
        mutateJobApplicationRecord(id: id) { row in
            boardCopy.applyStatusSelection(to: &row, statusToken: statusID, today: today)
        }
    }

    func updateJobApplicationStatusOutcome(id: String, outcome: String?) {
        let boardCopy = jobBoard
        let today = InterviewClock.day()
        mutateJobApplicationRecord(id: id) { row in
            boardCopy.applyStatusOutcome(to: &row, outcome: outcome, today: today)
        }
    }

    func addJobApplicationTimelineEntry(
        recordID: String,
        rawDate: String,
        label: String,
        statusId: String? = nil,
        outcome: String? = nil,
        note: String? = nil,
        personalInterviewId: String? = nil
    ) {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty else { return }
        let normalizedDate = JobBoardSchema.normalizeTimelineDate(rawDate)
        let cleanNote = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOutcome = JobApplicationTimelineEntry.normalizedOutcome(outcome)
        let cleanPersonalID = (personalInterviewId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSID = (statusId ?? "").isEmpty
            ? jobBoard.inferStatusID(forLabel: cleanLabel, outcome: cleanOutcome)
            : statusId
        let boardCopy = jobBoard
        mutateJobApplicationRecord(id: recordID) { row in
            var tl = row.timeline ?? []
            tl.append(JobApplicationTimelineEntry(
                id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
                date: normalizedDate,
                label: cleanLabel,
                statusId: resolvedSID,
                outcome: cleanOutcome,
                note: cleanNote.isEmpty ? nil : cleanNote,
                personalInterviewId: cleanPersonalID.isEmpty ? nil : cleanPersonalID
            ))
            tl = boardCopy.autoPassPrecedingTimelineNodes(tl)
            row.timeline = tl
            let nextStatus = boardCopy.deriveStatusID(from: tl, fallback: row.status ?? "applied")
            row.status = nextStatus
            let nextStage = boardCopy.resolveStatusOption(for: nextStatus).resolvedStage
            if nextStage == .offer || nextStage == .closed { row.nextInterviewDate = nil }
            if let appliedNode = tl.first(where: { $0.statusId == "applied" || $0.label.contains("投递") }) ?? tl.first {
                row.appliedDate = String(appliedNode.date.prefix(10))
            }
        }
    }

    func updateJobApplicationTimelineEntry(recordID: String, entry: JobApplicationTimelineEntry) {
        let cleanLabel = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty else { return }
        var copy = entry
        copy.date = JobBoardSchema.normalizeTimelineDate(entry.date)
        copy.label = cleanLabel
        copy.outcome = JobApplicationTimelineEntry.normalizedOutcome(entry.outcome)
        if (copy.statusId ?? "").isEmpty {
            copy.statusId = jobBoard.inferStatusID(forLabel: cleanLabel, outcome: copy.outcome)
        }
        let cleanNote = (entry.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        copy.note = cleanNote.isEmpty ? nil : cleanNote
        let cleanPersonalID = (entry.personalInterviewId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        copy.personalInterviewId = cleanPersonalID.isEmpty ? nil : cleanPersonalID
        let boardCopy = jobBoard
        mutateJobApplicationRecord(id: recordID) { row in
            var tl = row.timeline ?? []
            if let idx = tl.firstIndex(where: { $0.id == copy.id }) {
                tl[idx] = copy
                tl = boardCopy.autoPassPrecedingTimelineNodes(tl)
                row.timeline = tl
                let nextStatus = boardCopy.deriveStatusID(from: tl, fallback: row.status ?? "applied")
                row.status = nextStatus
                let nextStage = boardCopy.resolveStatusOption(for: nextStatus).resolvedStage
                if nextStage == .offer || nextStage == .closed { row.nextInterviewDate = nil }
                if let appliedNode = tl.first(where: { $0.statusId == "applied" || $0.label.contains("投递") }) ?? tl.first {
                    row.appliedDate = String(appliedNode.date.prefix(10))
                }
            }
        }
    }

    func deleteJobApplicationTimelineEntry(recordID: String, entryID: String) {
        let boardCopy = jobBoard
        mutateJobApplicationRecord(id: recordID) { row in
            var tl = row.timeline ?? []
            tl.removeAll { $0.id == entryID }
            row.timeline = tl.isEmpty ? nil : tl
            if !tl.isEmpty {
                row.status = boardCopy.deriveStatusID(from: tl, fallback: row.status ?? "applied")
            }
        }
    }

    func batchMutateJobApplicationRecords(ids: Set<String>, transform: (inout JobApplicationRecord) -> Void) {
        guard !ids.isEmpty else { return }
        var next = jobBoard
        var list = next.allRecords
        let now = InterviewClock.timestamp()
        var touched = false
        for i in list.indices where ids.contains(list[i].id) {
            transform(&list[i])
            list[i].updatedAt = now
            touched = true
        }
        guard touched else { return }
        next.records = list
        saveJobBoard(next)
    }

    func batchUpdateJobApplicationStatus(ids: Set<String>, statusID: String) {
        let boardCopy = jobBoard
        let today = InterviewClock.day()
        batchMutateJobApplicationRecords(ids: ids) { row in
            boardCopy.applyStatusSelection(to: &row, statusToken: statusID, today: today)
        }
    }

    func batchDeleteJobApplicationRecords(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        var next = jobBoard
        next.records = next.allRecords.filter { !ids.contains($0.id) }
        saveJobBoard(next)
    }

    func duplicateJobApplicationRecords(ids: [String]) -> [JobApplicationRecord] {
        guard !ids.isEmpty else { return [] }
        var next = jobBoard
        var list = next.allRecords
        let now = InterviewClock.timestamp()
        var created: [JobApplicationRecord] = []
        for id in ids {
            guard let src = list.first(where: { $0.id == id }) else { continue }
            var copy = src
            copy.id = "app-\(UUID().uuidString.prefix(8).lowercased())"
            copy.createdAt = now
            copy.updatedAt = now
            copy.timeline = src.timeline?.map {
                JobApplicationTimelineEntry(
                    id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
                    date: $0.date, label: $0.label, statusId: $0.statusId, note: $0.note
                )
            }
            list.insert(copy, at: 0)
            created.append(copy)
        }
        guard !created.isEmpty else { return [] }
        next.records = list
        saveJobBoard(next)
        return created
    }

    func deleteJobApplicationRecord(id: String) {
        var next = jobBoard
        next.records = next.allRecords.filter { $0.id != id }
        saveJobBoard(next)
    }

    private func persistJobDescriptions(_ errorPrefix: String) {
        if let libraryRoot = root {
            do {
                try InterviewJobDescriptions.save(jobDescriptions, to: libraryRoot)
                onLibraryMutated?()
            } catch {
                self.error = "\(errorPrefix)：\(error.localizedDescription)"
            }
        }
    }

    func deleteJobDescription(_ jd: InterviewJobDescription) throws {
        guard let libraryRoot = root else { throw InterviewError.message("资料库暂不可用。") }
        jobDescriptions.removeAll { $0.id == jd.id }
        try InterviewJobDescriptions.save(jobDescriptions, to: libraryRoot)
        onLibraryMutated?()
    }

    func startFreeInterview(
        config: ExternalInterviewConfig,
        resume: ExternalInterviewResumePayload,
        profileID: String?,
        modelOverride: String?,
        jobDescriptionID: String? = nil,
        previousSessionID: String? = nil
    ) throws {
        guard let libraryRoot = root else {
            throw InterviewError.message("资料库暂不可用，请先在设置中检查资料目录。")
        }
        let client = try aiClient(profileID: profileID, modelOverride: modelOverride)
        guard InterviewAIClient.requestURL(for: client.settings) != nil,
              !client.settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw InterviewError.message("请先在「设置 → 模拟面试」配置有效的模型接口地址和模型名称。")
        }
        let profile = profileID.flatMap { id in aiProfiles.first { $0.id == id } } ?? activeAIProfile
        let allocations = ExternalAIInterviewPrompt.allocateQuestionCounts(
            total: config.clampedQuestionCount,
            topics: config.effectiveTopics
        )
        let realTitle = config.realInterviewTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let topicsSummary = realTitle.isEmpty
            ? allocations.map { "\($0.topic.title)\($0.count)" }.joined(separator: "·")
            : "真题整场 · \(realTitle)"
        let resumeTitle: String? = switch resume {
        case .embedded(let title, _, _): title
        case .omitted: nil
        case .requiresUpload(let title, _): title
        }
        let normalizedJD = ExternalAIInterviewPrompt.normalizeJobDescription(config.jobDescription, maxCharacters: 20_000).text
        let savedJD = normalizedJD.isEmpty
            ? nil
            : saveJobDescription(
                existingID: jobDescriptionID,
                company: config.normalizedCompanyName,
                role: config.normalizedRole,
                content: normalizedJD
            )
        let company = config.normalizedCompanyName
        let prevID = previousSessionID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let session = FreeAIInterviewSession(
            id: "free-\(InterviewClock.day().replacingOccurrences(of: "-", with: ""))-\(UUID().uuidString.prefix(8))",
            createdAt: InterviewClock.timestamp(),
            finishedAt: nil,
            role: config.normalizedRole,
            roundTitle: config.round.title,
            questionCount: config.clampedQuestionCount,
            topicsSummary: topicsSummary,
            resumeTitle: resumeTitle,
            profileID: profile.id,
            providerName: profile.name,
            modelName: client.settings.model,
            systemPrompt: ExternalAIInterviewPrompt.build(config: config, resume: resume),
            messages: [],
            active: true,
            companyName: company.isEmpty ? nil : company,
            jobDescriptionID: savedJD?.id ?? jobDescriptionID,
            jobDescription: normalizedJD.isEmpty ? nil : normalizedJD,
            resultSummary: nil,
            previousSessionID: prevID?.isEmpty == false ? prevID : nil
        )
        try FreeAIInterviewStorage.save(session, to: libraryRoot)
        freeSessions.insert(session, at: 0)
        activeFreeSessionID = session.id
        showPractice = true
        publishWidgetSnapshot()
        onLibraryMutated?()
        streamFreeInterviewReply(sessionID: session.id, client: client)
    }

    func sendFreeInterviewMessage(_ rawText: String, markFinishedAfterReply: Bool = false) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !freeStreaming, var session = activeFreeSession, session.active else { return }
        // If previous reply was cancelled mid-stream, coalesce trailing user turns so Anthropic/strict APIs never fail.
        if let last = session.messages.last, last.role == "user" {
            session.messages[session.messages.count - 1].content += "\n\n" + text
        } else {
            session.messages.append(FreeAIInterviewTurn(role: "user", content: text))
        }
        persistFreeSession(session)
        freeStreamMarkFinishedAfterReply = markFinishedAfterReply
        do {
            let client = try aiClient(profileID: session.profileID, modelOverride: session.modelName)
            streamFreeInterviewReply(sessionID: session.id, client: client, markFinishedAfterReply: markFinishedAfterReply)
        } catch {
            freeStreamError = error.localizedDescription
        }
    }

    func retryFreeInterviewReply() {
        guard !freeStreaming, let session = activeFreeSession, session.active else { return }
        do {
            let client = try aiClient(profileID: session.profileID, modelOverride: session.modelName)
            streamFreeInterviewReply(
                sessionID: session.id,
                client: client,
                markFinishedAfterReply: freeStreamMarkFinishedAfterReply
            )
        } catch {
            freeStreamError = error.localizedDescription
        }
    }

    func cancelFreeInterviewStream() {
        freeStreamTask?.cancel()
        freeStreamTask = nil
        freeStreaming = false
    }

    func finishFreeInterview(_ sessionID: String) {
        cancelFreeInterviewStream()
        guard var session = freeSessions.first(where: { $0.id == sessionID }) else { return }
        session.active = false
        if session.finishedAt == nil { session.finishedAt = InterviewClock.timestamp() }
        if session.resultSummary == nil,
           let lastAssistant = session.messages.last(where: \.isAssistant) {
            session.resultSummary = FreeAIInterviewResultSummary.parse(from: lastAssistant.content)
        }
        persistFreeSession(session)
        clearDraft(session: sessionID, event: "free")
        if activeFreeSessionID == sessionID {
            activeFreeSessionID = nil
        }
        pendingHistoryItemID = "free:" + sessionID
        if outputFolder == nil {
            try? exportMemorizeDoc(for: session)
        }
        try? reload()
        scheduleSync(message: "自由 AI 模拟面试已保存到历史复盘。")
    }

    func deleteFreeSession(_ session: FreeAIInterviewSession) throws {
        guard let libraryRoot = root else { throw InterviewError.message("资料库暂不可用。") }
        if activeFreeSessionID == session.id {
            cancelFreeInterviewStream()
            activeFreeSessionID = nil
        }
        clearDraft(session: session.id, event: "free")
        try FreeAIInterviewStorage.delete(id: session.id, from: libraryRoot)
        freeSessions.removeAll { $0.id == session.id }
        if outputFolder == nil {
            try? pruneMemorizeDocs()
        }
        try? reload()
        onLibraryMutated?()
        scheduleSync(message: "已删除模拟面试记录。")
    }

    var pausedFreeSession: FreeAIInterviewSession? {
        freeSessions.first { $0.active && $0.id != activeFreeSessionID }
    }

    private static let externalDraftDefaultsKey = "interview.external_ai_last_draft"

    var lastExternalInterviewDraft: ExternalInterviewDraftContext? {
        guard let data = preferences.data(forKey: Self.externalDraftDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(ExternalInterviewDraftContext.self, from: data)
    }

    func previousFreeSessionChain(from sessionID: String, maxDepth: Int = 2) -> [FreeAIInterviewSession] {
        var chain: [FreeAIInterviewSession] = []
        var visited = Set<String>()
        var currentID: String? = sessionID
        while let id = currentID, !id.isEmpty, chain.count < maxDepth, visited.insert(id).inserted {
            guard let session = freeSessions.first(where: { $0.id == id }) else { break }
            chain.append(session)
            currentID = session.previousSessionID
        }
        return chain.reversed()
    }

    func rememberExternalInterviewDraft(
        config: ExternalInterviewConfig,
        resumeTitle: String?,
        jobDescriptionID: String?,
        previousSessionID: String? = nil
    ) {
        let allocations = ExternalAIInterviewPrompt.allocateQuestionCounts(
            total: config.clampedQuestionCount,
            topics: config.effectiveTopics
        )
        let topicsSummary = allocations.map { "\($0.topic.title)\($0.count)" }.joined(separator: "·")
        let normalizedJD = ExternalAIInterviewPrompt.normalizeJobDescription(config.jobDescription, maxCharacters: 20_000).text
        let prevID = previousSessionID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = ExternalInterviewDraftContext(
            companyName: config.normalizedCompanyName,
            role: config.normalizedRole,
            round: config.round.title,
            questionCount: config.clampedQuestionCount,
            topicsSummary: topicsSummary,
            resumeTitle: resumeTitle,
            jobDescriptionID: jobDescriptionID,
            jobDescription: normalizedJD.isEmpty ? nil : normalizedJD,
            copiedAt: InterviewClock.timestamp(),
            previousSessionID: prevID?.isEmpty == false ? prevID : nil
        )
        if let data = try? JSONEncoder().encode(draft) {
            preferences.set(data, forKey: Self.externalDraftDefaultsKey)
        }
    }

    @discardableResult
    func importExternalInterviewReceipt(
        rawText: String,
        companyName: String,
        role: String,
        roundTitle: String,
        questionCount: Int,
        topicsSummary: String,
        providerName: String,
        modelName: String = "",
        resumeTitle: String? = nil,
        jobDescriptionID: String? = nil,
        jobDescription: String = "",
        interviewDate: Date = Date(),
        previousSessionID: String? = nil
    ) throws -> FreeAIInterviewSession {
        guard let libraryRoot = root else {
            throw InterviewError.message("资料库暂不可用，请先在设置中检查资料目录。")
        }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw InterviewError.message("请先粘贴外部 AI 的回执或复盘报告内容。")
        }
        let parsed = FreeAIInterviewReceiptParser.parse(from: trimmed)
        let cleanCompany = (companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (parsed.company ?? "")
            : companyName.trimmingCharacters(in: .whitespacesAndNewlines))
        let cleanRole: String = {
            let input = role.trimmingCharacters(in: .whitespacesAndNewlines)
            if !input.isEmpty { return input }
            if let r = parsed.role, !r.isEmpty { return r }
            return self.role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "后端工程师" : self.role
        }()
        let cleanRound = roundTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (parsed.roundTitle ?? ExternalInterviewRound.firstRound.title)
            : roundTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanProvider = providerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "外部 AI"
            : providerName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTopics = topicsSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (parsed.topicsSummary ?? "")
            : topicsSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveCount = parsed.questionCount ?? max(questionCount, 0)
        let normalizedJD = ExternalAIInterviewPrompt.normalizeJobDescription(jobDescription, maxCharacters: 20_000).text
        let savedJD = normalizedJD.isEmpty
            ? nil
            : saveJobDescription(
                existingID: jobDescriptionID,
                company: cleanCompany,
                role: cleanRole,
                content: normalizedJD
            )
        let timestamp = InterviewClock.timestamp(interviewDate)
        let dayStamp = InterviewClock.day(interviewDate).replacingOccurrences(of: "-", with: "")
        let displayContent = parsed.cleanMarkdown.isEmpty ? trimmed : parsed.cleanMarkdown
        let session = FreeAIInterviewSession(
            id: "ext-\(dayStamp)-\(UUID().uuidString.prefix(8))",
            createdAt: timestamp,
            finishedAt: timestamp,
            role: cleanRole,
            roundTitle: cleanRound,
            questionCount: effectiveCount,
            topicsSummary: cleanTopics,
            resumeTitle: resumeTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? resumeTitle : nil,
            profileID: "external",
            providerName: cleanProvider,
            modelName: cleanModel,
            systemPrompt: "",
            messages: [FreeAIInterviewTurn(role: "assistant", content: displayContent, createdAt: timestamp)],
            active: false,
            companyName: cleanCompany.isEmpty ? nil : cleanCompany,
            jobDescriptionID: savedJD?.id ?? jobDescriptionID,
            jobDescription: normalizedJD.isEmpty ? nil : normalizedJD,
            resultSummary: parsed.summary,
            source: .externalReceipt,
            previousSessionID: previousSessionID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? previousSessionID : nil
        )
        try FreeAIInterviewStorage.save(session, to: libraryRoot)
        freeSessions.insert(session, at: 0)
        freeSessions.sort { $0.createdAt > $1.createdAt }
        pendingHistoryItemID = "free:" + session.id
        if outputFolder == nil {
            try? exportMemorizeDoc(for: session)
        }
        try? reload()
        onLibraryMutated?()
        scheduleSync(message: "外部 AI 面试回执已导入到历史复盘。")
        return session
    }

    @discardableResult
    func exportFreeReport(_ session: FreeAIInterviewSession) throws -> URL {
        let repo = try requireRepository()
        let target = repo.url("练习记录/\(session.id)-面试复盘.md")
        try repo.writeText(session.transcriptMarkdown, to: target)
        notice = "本场复盘已保存在本地。"
        return target
    }

    func freeWeakQuestions(passScore: Int) -> [(session: FreeAIInterviewSession, question: FreeAIInterviewQuestionReview)] {
        var result: [(session: FreeAIInterviewSession, question: FreeAIInterviewQuestionReview)] = []
        for session in freeSessions where !session.active {
            for question in session.resultSummary?.questions ?? [] where !question.isMastered {
                if let score = question.score, score < passScore {
                    result.append((session, question))
                }
            }
        }
        return result.sorted {
            let s0 = $0.question.score ?? 100
            let s1 = $1.question.score ?? 100
            if s0 != s1 { return s0 < s1 }
            return $0.session.createdAt > $1.session.createdAt
        }
    }

    func setFreeQuestionMastered(sessionID: String, questionID: String, mastered: Bool) {
        guard var session = freeSessions.first(where: { $0.id == sessionID }),
              var summary = session.resultSummary,
              var questions = summary.questions,
              let idx = questions.firstIndex(where: { $0.id == questionID }) else { return }
        questions[idx].mastered = mastered
        summary.questions = questions
        session.resultSummary = summary
        persistFreeSession(session)
        notice = mastered ? "已标记该薄弱题为掌握。" : "已重新加入薄弱题巩固列表。"
    }

    func resumeFreeSession(_ sessionID: String) {
        guard freeSessions.contains(where: { $0.id == sessionID && $0.active }) else { return }
        activeFreeSessionID = sessionID
        viewingWelcome = false
    }

    private func persistFreeSession(_ session: FreeAIInterviewSession) {
        if let idx = freeSessions.firstIndex(where: { $0.id == session.id }) {
            freeSessions[idx] = session
        } else {
            freeSessions.insert(session, at: 0)
        }
        if let libraryRoot = root {
            do {
                try FreeAIInterviewStorage.save(session, to: libraryRoot)
                onLibraryMutated?()
            } catch {
                self.error = "保存自由 AI 面试记录失败：\(error.localizedDescription)"
            }
        }
    }

    private func streamFreeInterviewReply(
        sessionID: String,
        client: InterviewAIClient,
        markFinishedAfterReply: Bool = false
    ) {
        cancelFreeInterviewStream()
        guard let session = freeSessions.first(where: { $0.id == sessionID }) else { return }
        var chatMessages: [InterviewChatMessage] = [
            InterviewChatMessage(role: "system", content: session.systemPrompt)
        ]
        if session.messages.isEmpty {
            chatMessages.append(InterviewChatMessage(role: "user", content: "请开始面试，直接提出第 1 题。"))
        } else {
            chatMessages.append(contentsOf: session.messages.map { InterviewChatMessage(role: $0.role, content: $0.content) })
        }

        freeStreaming = true
        freeStreamingText = ""
        freeStreamError = nil

        freeStreamTask = Task { [weak self] in
            guard let self else { return }
            do {
                let full = try await client.streamChat(messages: chatMessages) { delta in
                    await MainActor.run {
                        self.freeStreamingText += delta
                    }
                }
                guard !Task.isCancelled else { return }
                if var latest = self.freeSessions.first(where: { $0.id == sessionID }) {
                    latest.messages.append(FreeAIInterviewTurn(role: "assistant", content: full))
                    let userTurnCount = latest.messages.filter { $0.role == "user" }.count
                    let hasReportHeading = full.range(of: #"(?m)^#{1,3}\s*模拟面试复盘报告"#, options: .regularExpression) != nil
                        || full.range(of: #"```\s*way2offer-receipt"#, options: [.regularExpression, .caseInsensitive]) != nil
                    if markFinishedAfterReply || (userTurnCount >= 2 && hasReportHeading) {
                        latest.active = false
                        latest.finishedAt = InterviewClock.timestamp()
                        if let parsed = FreeAIInterviewResultSummary.parse(from: full) {
                            latest.resultSummary = parsed
                        }
                    }
                    self.persistFreeSession(latest)
                    if !latest.active {
                        if self.outputFolder == nil {
                            try? self.exportMemorizeDoc(for: latest)
                        }
                        try? self.reload()
                        self.scheduleSync(message: "自由 AI 模拟面试已结束并保存复盘。")
                    }
                }
                self.freeStreaming = false
                self.freeStreamingText = ""
                self.freeStreamMarkFinishedAfterReply = false
                self.freeStreamTask = nil
            } catch is CancellationError {
                self.freeStreaming = false
                self.freeStreamingText = ""
                self.freeStreamMarkFinishedAfterReply = false
                self.freeStreamTask = nil
            } catch {
                self.freeStreaming = false
                self.freeStreamingText = ""
                self.freeStreamError = error.localizedDescription
                self.freeStreamTask = nil
            }
        }
    }
}
