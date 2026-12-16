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

struct InterviewJobDescription: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var company: String
    var role: String
    var content: String
    var createdAt: String
    var updatedAt: String

    var displayTitle: String {
        let c = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = role.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeRole = r.isEmpty ? "未命名岗位" : r
        return c.isEmpty ? safeRole : "\(c) · \(safeRole)"
    }
}

enum InterviewJobDescriptions {
    static let fileRelativePath = "data/job_descriptions.json"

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
            $0.company == cleanCompany && $0.role == cleanRole && $0.content == cleanContent
        }) {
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
        jobDescriptionID: String? = nil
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
        let topicsSummary = allocations.map { "\($0.topic.title)\($0.count)" }.joined(separator: "·")
        let resumeTitle: String? = switch resume {
        case .embedded(let title, _, _): title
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
            resultSummary: nil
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
            streamFreeInterviewReply(sessionID: session.id, client: client)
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
        if activeFreeSessionID == sessionID {
            activeFreeSessionID = nil
        }
        publishWidgetSnapshot()
        notice = "自由 AI 模拟面试已保存到历史复盘。"
    }

    func deleteFreeSession(_ session: FreeAIInterviewSession) throws {
        guard let libraryRoot = root else { throw InterviewError.message("资料库暂不可用。") }
        if activeFreeSessionID == session.id {
            cancelFreeInterviewStream()
            activeFreeSessionID = nil
        }
        try FreeAIInterviewStorage.delete(id: session.id, from: libraryRoot)
        freeSessions.removeAll { $0.id == session.id }
        publishWidgetSnapshot()
        onLibraryMutated?()
    }

    var pausedFreeSession: FreeAIInterviewSession? {
        freeSessions.first { $0.active && $0.id != activeFreeSessionID }
    }

    private static let externalDraftDefaultsKey = "interview.external_ai_last_draft"

    var lastExternalInterviewDraft: ExternalInterviewDraftContext? {
        guard let data = preferences.data(forKey: Self.externalDraftDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(ExternalInterviewDraftContext.self, from: data)
    }

    func rememberExternalInterviewDraft(
        config: ExternalInterviewConfig,
        resumeTitle: String?,
        jobDescriptionID: String?
    ) {
        let allocations = ExternalAIInterviewPrompt.allocateQuestionCounts(
            total: config.clampedQuestionCount,
            topics: config.effectiveTopics
        )
        let topicsSummary = allocations.map { "\($0.topic.title)\($0.count)" }.joined(separator: "·")
        let normalizedJD = ExternalAIInterviewPrompt.normalizeJobDescription(config.jobDescription, maxCharacters: 20_000).text
        let draft = ExternalInterviewDraftContext(
            companyName: config.normalizedCompanyName,
            role: config.normalizedRole,
            round: config.round.title,
            questionCount: config.clampedQuestionCount,
            topicsSummary: topicsSummary,
            resumeTitle: resumeTitle,
            jobDescriptionID: jobDescriptionID,
            jobDescription: normalizedJD.isEmpty ? nil : normalizedJD,
            copiedAt: InterviewClock.timestamp()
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
        interviewDate: Date = Date()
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
            source: .externalReceipt
        )
        try FreeAIInterviewStorage.save(session, to: libraryRoot)
        freeSessions.insert(session, at: 0)
        freeSessions.sort { $0.createdAt > $1.createdAt }
        pendingHistoryItemID = "free:" + session.id
        publishWidgetSnapshot()
        onLibraryMutated?()
        notice = "外部 AI 面试回执已导入到历史复盘。"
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
                        self.publishWidgetSnapshot()
                    }
                }
                self.freeStreaming = false
                self.freeStreamingText = ""
                self.freeStreamTask = nil
            } catch is CancellationError {
                self.freeStreaming = false
                self.freeStreamingText = ""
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
