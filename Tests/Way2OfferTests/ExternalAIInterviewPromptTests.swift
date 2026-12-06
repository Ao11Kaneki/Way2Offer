import Foundation
import Testing
@testable import Way2Offer

struct ExternalAIInterviewPromptTests {
    @Test func allocatesQuestionCountsEvenlyAndPreservesSum() {
        let twoTopics = ExternalAIInterviewPrompt.allocateQuestionCounts(
            total: 8,
            topics: [.project, .fundamentals]
        )
        #expect(twoTopics.map(\.topic) == [.project, .fundamentals])
        #expect(twoTopics.map(\.count) == [4, 4])

        let threeTopics = ExternalAIInterviewPrompt.allocateQuestionCounts(
            total: 8,
            topics: [.project, .fundamentals, .systemDesign]
        )
        #expect(threeTopics.map(\.count) == [3, 3, 2])
        #expect(threeTopics.map(\.count).reduce(0, +) == 8)

        let fewerThanTopics = ExternalAIInterviewPrompt.allocateQuestionCounts(
            total: 2,
            topics: [.project, .fundamentals, .systemDesign, .algorithm]
        )
        #expect(fewerThanTopics.map(\.topic) == [.project, .fundamentals])
        #expect(fewerThanTopics.map(\.count) == [1, 1])

        let fallback = ExternalAIInterviewPrompt.allocateQuestionCounts(total: 6, topics: [])
        #expect(fallback.map(\.topic) == [.project, .fundamentals])
        #expect(fallback.map(\.count) == [3, 3])
    }

    @Test func buildsPromptWithEmbeddedResumeAndScopedStrategies() {
        let config = ExternalInterviewConfig(
            role: "Go 后端开发",
            round: .pressure,
            questionCount: 10,
            topics: [.project, .fundamentals],
            followUp: .deep,
            feedbackMode: .perQuestion,
            extraFocus: "重点考察 Redis 与 MySQL 锁机制"
        )
        let prompt = ExternalAIInterviewPrompt.build(
            config: config,
            resume: .embedded(title: "2026主简历", text: "负责高并发订单系统，QPS 1.2w", truncated: false)
        )

        #expect(prompt.contains("资深「Go 后端开发」技术面试官"))
        #expect(prompt.contains("项目深挖 5 题 → 八股基础 5 题"))
        #expect(prompt.contains("[第 X/10 题 · 模块名]"))
        #expect(prompt.contains("追问 Y/3"))
        #expect(prompt.contains("重点考察 Redis 与 MySQL 锁机制"))
        #expect(prompt.contains("<resume>\n负责高并发订单系统，QPS 1.2w\n</resume>"))
        #expect(!prompt.contains("收到简历前不得开始提问"))
        #expect(!prompt.contains("- 手撕算法："))
    }

    @Test func buildsPromptWithUploadGateWhenManualOrImageResume() {
        let config = ExternalInterviewConfig(
            role: "",
            round: .coaching,
            questionCount: 5,
            topics: [.algorithm, .project],
            followUp: .light,
            feedbackMode: .endSummary
        )
        let prompt = ExternalAIInterviewPrompt.build(
            config: config,
            resume: .requiresUpload(title: nil, reason: "手动上传")
        )

        #expect(prompt.contains("资深「后端工程师」技术面试官"))
        #expect(prompt.contains("项目深挖 3 题 → 手撕算法 2 题"))
        #expect(prompt.contains("严禁编造经历或直接出题"))
        #expect(prompt.contains("收到简历前不得开始提问"))
        #expect(!prompt.contains("<resume>"))
    }

    @Test func extractsMarkdownAndTruncatesAndRejectsImage() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferExtAI-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let mdURL = dir.appendingPathComponent("resume.md")
        try Data("第一行\r\n\r\n\r\n第二行   \n".utf8).write(to: mdURL)
        let extracted = try #require(ExternalAIInterviewPrompt.extractResumeText(from: mdURL, fileExtension: "md"))
        #expect(extracted.text == "第一行\n\n第二行")
        #expect(!extracted.truncated)

        let truncated = try #require(ExternalAIInterviewPrompt.extractResumeText(from: mdURL, fileExtension: "md", maxCharacters: 4))
        #expect(truncated.text == "第一行")
        #expect(truncated.truncated)

        let imgURL = dir.appendingPathComponent("resume.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: imgURL)
        #expect(ExternalAIInterviewPrompt.extractResumeText(from: imgURL, fileExtension: "png") == nil)
    }
}


struct FreeAIInterviewAndProfilesTests {
    @Test func derivesModelsEndpointAcrossProviders() {
        #expect(InterviewAIClient.modelsURL(from: "https://api.openai.com/v1/chat/completions")?.absoluteString == "https://api.openai.com/v1/models")
        #expect(InterviewAIClient.modelsURL(from: "https://api.deepseek.com/chat/completions")?.absoluteString == "https://api.deepseek.com/models")
        #expect(InterviewAIClient.modelsURL(from: "https://openrouter.ai/api/v1/chat/completions")?.absoluteString == "https://openrouter.ai/api/v1/models")
        #expect(InterviewAIClient.modelsURL(from: "http://localhost:11434/v1/chat/completions")?.absoluteString == "http://localhost:11434/v1/models")
        #expect(InterviewAIClient.modelsURL(from: "http://remote.example/v1/chat/completions") == nil)
    }

    @Test func migratesLegacySettingsAndPersistsMultipleProfiles() throws {
        let suite = "Way2OfferProfiles-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let legacy = InterviewAISettings(endpoint: "https://api.deepseek.com/chat/completions", model: "deepseek-chat")
        defaults.set(try JSONEncoder().encode(legacy), forKey: InterviewAIProfilesState.legacySettingsKey)

        var state = InterviewAIProfilesState.load(from: defaults)
        #expect(state.profiles.count == 1)
        #expect(state.activeProfile.name == "DeepSeek")
        #expect(state.activeProfile.keychainAccount == InterviewSecret.defaultAccount)

        let second = InterviewAIProviderPreset.openrouter.makeProfile()
        state.profiles.append(second)
        state.activeID = second.id
        try state.save(to: defaults)

        let reloaded = InterviewAIProfilesState.load(from: defaults)
        #expect(reloaded.profiles.count == 2)
        #expect(reloaded.activeID == second.id)
        #expect(reloaded.activeProfile.keychainAccount == "api-key.\(second.id)")
    }

    @Test func persistsFreeInterviewSessionsAndParsesProgressTag() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferFreeSessions-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let session = FreeAIInterviewSession(
            id: "free-20261203-01",
            createdAt: "2026-12-03T02:45:00+08:00",
            finishedAt: nil,
            role: "后端工程师",
            roundTitle: "技术一面",
            questionCount: 8,
            topicsSummary: "项目深挖4·八股基础4",
            resumeTitle: "2026主简历",
            profileID: "default",
            providerName: "DeepSeek",
            modelName: "deepseek-chat",
            systemPrompt: "prompt",
            messages: [
                FreeAIInterviewTurn(role: "assistant", content: "[第 1/8 题 · 项目深挖]\n请介绍一下你的订单系统架构。"),
                FreeAIInterviewTurn(role: "user", content: "我们用了分库分表和消息队列削峰。"),
                FreeAIInterviewTurn(role: "assistant", content: "[第 1/8 题 · 追问 1/2]\n分库分表键怎么选的？")
            ],
            active: true
        )

        #expect(session.latestProgressTag == "[第 1/8 题 · 追问 1/2]")
        #expect(session.userTurnCount == 1)

        try FreeAIInterviewStorage.save(session, to: dir)
        let loaded = FreeAIInterviewStorage.loadAll(from: dir)
        #expect(loaded == [session])

        try FreeAIInterviewStorage.delete(id: session.id, from: dir)
        #expect(FreeAIInterviewStorage.loadAll(from: dir).isEmpty)
    }
}


struct ResponsesAPIAndRealisticEngineTests {
    @Test func resolvesBaseURLAndFullURLForBothProtocols() {
        let baseResp = InterviewAISettings(endpoint: "https://sub.naimiao.cc/v1", model: "gpt-6.2-sol", apiProtocol: .responses, useFullURL: false)
        #expect(InterviewAIClient.requestURL(for: baseResp)?.absoluteString == "https://sub.naimiao.cc/v1/responses")
        #expect(InterviewAIClient.modelsURL(from: baseResp.endpoint)?.absoluteString == "https://sub.naimiao.cc/v1/models")

        let baseChat = InterviewAISettings(endpoint: "https://sub.naimiao.cc/v1", model: "gpt-4o", apiProtocol: .chatCompletions, useFullURL: false)
        #expect(InterviewAIClient.requestURL(for: baseChat)?.absoluteString == "https://sub.naimiao.cc/v1/chat/completions")

        let customFull = InterviewAISettings(endpoint: "https://sub.naimiao.cc/custom/infer", model: "m", apiProtocol: .responses, useFullURL: true)
        #expect(InterviewAIClient.requestURL(for: customFull)?.absoluteString == "https://sub.naimiao.cc/custom/infer")
    }

    @Test func extractsTextFromOpenAIResponsesPayload() {
        let direct = Data(#"{"output_text":"你好，第一题"}"#.utf8)
        #expect(InterviewAIClient.extractResponsesText(from: direct) == "你好，第一题")

        let nested = Data(#"{"output":[{"type":"message","content":[{"type":"output_text","text":"片段A"},{"type":"output_text","text":"片段B"}]}]}"#.utf8)
        #expect(InterviewAIClient.extractResponsesText(from: nested) == "片段A片段B")
    }

    @Test func engineRespectsMemorizationBankFilterAndRealisticStageOrder() {
        func q(_ id: String, section: String, project: String = "", topic: String = "Redis") -> InterviewQuestion {
            InterviewQuestion(raw: [
                "id": .string(id), "title": .string(id), "section": .string(section),
                "project_id": .string(project), "topic": .string(topic),
                "answer": .string("答案"), "priority": .bool(true)
            ])
        }
        let all = [
            q("P1", section: "项目", project: "p1", topic: "架构"),
            q("P2", section: "项目", project: "p1", topic: "架构"),
            q("P_OUT", section: "项目", project: "p1", topic: "架构"),
            q("R1", section: "八股", topic: "Redis"),
            q("R2", section: "八股", topic: "Redis"),
            q("M1", section: "八股", topic: "MySQL"),
            q("M2", section: "八股", topic: "MySQL"),
            q("B1", section: "业务", topic: "高并发")
        ]
        let memBank: Set<String> = ["P1", "P2", "R1", "R2", "M1", "M2", "B1"]
        let engine = InterviewEngine(questions: all, sessions: [], config: [:], allowedQuestionIDs: memBank)
        let plan = engine.makePlan(role: "后端", projects: ["p1"], sections: ["项目", "八股", "业务"], total: 7, reviews: 0, ratio: 0.3)

        #expect(!plan.items.contains("P_OUT"))
        // Projects come first, then fundamentals (clustered in pairs), then business last.
        #expect(plan.items.prefix(2) == ["P1", "P2"])
        #expect(plan.items.last == "B1")
    }
}
