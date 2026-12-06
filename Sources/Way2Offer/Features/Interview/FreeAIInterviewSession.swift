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

    var userTurnCount: Int {
        messages.filter { !$0.isAssistant }.count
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

    var transcriptMarkdown: String {
        var parts: [String] = [
            "# 自由 AI 模拟面试：\(role)",
            "- 时间：\(createdAt.prefix(16).replacingOccurrences(of: "T", with: " "))",
            "- 风格与题量：\(roundTitle) · \(questionCount) 题（\(topicsSummary)）",
            "- 模型：\(providerName) / \(modelName)"
        ]
        if let resumeTitle, !resumeTitle.isEmpty {
            parts.append("- 简历：\(resumeTitle)")
        }
        parts.append("")
        for turn in messages {
            parts.append(turn.isAssistant ? "## 面试官" : "## 候选人")
            parts.append(turn.content)
            parts.append("")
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

    func startFreeInterview(
        config: ExternalInterviewConfig,
        resume: ExternalInterviewResumePayload,
        profileID: String?,
        modelOverride: String?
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
            active: true
        )
        try FreeAIInterviewStorage.save(session, to: libraryRoot)
        freeSessions.insert(session, at: 0)
        activeFreeSessionID = session.id
        showPractice = true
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
        persistFreeSession(session)
        if activeFreeSessionID == sessionID {
            activeFreeSessionID = nil
        }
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
    }

    private func persistFreeSession(_ session: FreeAIInterviewSession) {
        if let idx = freeSessions.firstIndex(where: { $0.id == session.id }) {
            freeSessions[idx] = session
        } else {
            freeSessions.insert(session, at: 0)
        }
        if let libraryRoot = root {
            try? FreeAIInterviewStorage.save(session, to: libraryRoot)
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
                    if markFinishedAfterReply || (userTurnCount >= 2 && hasReportHeading) {
                        latest.active = false
                        latest.finishedAt = InterviewClock.timestamp()
                    }
                    self.persistFreeSession(latest)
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
