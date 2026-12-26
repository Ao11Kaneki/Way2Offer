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

    @Test func jobDescriptionPromptStorageAndResultSummaryParsing() throws {
        // 1. Prompt embeds JD, company, JD-vs-resume strategy, and match score format.
        let config = ExternalInterviewConfig(
            companyName: "字节跳动",
            role: "后端工程师",
            round: .secondRound,
            questionCount: 8,
            topics: [.project, .systemDesign],
            jobDescription: "负责高并发 IM 消息链路设计与优化，要求熟悉 Go/Redis/Kafka 及分布式一致性。"
        )
        let prompt = ExternalAIInterviewPrompt.build(
            config: config,
            resume: .embedded(title: "主简历", text: "负责订单系统与 Redis 缓存优化", truncated: false)
        )
        #expect(prompt.contains("资深「字节跳动 · 后端工程师」技术面试官"))
        #expect(prompt.contains("JD × 简历交叉提问策略"))
        #expect(prompt.contains("<job_description>"))
        #expect(prompt.contains("JD匹配度：XX/100"))

        // 2. Saved JD upsert creates once, deduplicates identical entries, updates by ID, and persists.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferJD-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var list: [InterviewJobDescription] = []
        let created = try #require(InterviewJobDescriptions.upsert(
            existingID: nil,
            company: "字节跳动",
            role: "后端工程师",
            content: "熟悉 Go、Redis、Kafka",
            in: &list
        ))
        #expect(list.count == 1)
        #expect(created.displayTitle == "字节跳动 · 后端工程师")

        let deduped = try #require(InterviewJobDescriptions.upsert(
            existingID: nil,
            company: "字节跳动",
            role: "后端工程师",
            content: "熟悉 Go、Redis、Kafka",
            in: &list
        ))
        #expect(list.count == 1)
        #expect(deduped.id == created.id)

        _ = InterviewJobDescriptions.upsert(
            existingID: created.id,
            company: "字节跳动 · 飞书",
            role: "后端工程师",
            content: "熟悉 Go、Redis、Kafka 及 IM 推送",
            in: &list
        )
        #expect(list.count == 1)
        #expect(list[0].company == "字节跳动 · 飞书")

        try InterviewJobDescriptions.save(list, to: dir)
        let reloaded = InterviewJobDescriptions.load(from: dir)
        #expect(reloaded == list)

        // 2b. Application tracker allows empty JD, preserves custom fields & metadata on later JD paste, and validates URLs.
        let app = try #require(InterviewJobDescriptions.saveApplication(
            existingID: nil,
            company: "小米",
            role: "后端开发实习生",
            sheetId: "sheet-summer",
            department: "手机部",
            jobType: "summer_intern",
            location: "北京",
            status: "interview_1",
            appliedDate: "2026-03-15",
            nextInterviewDate: "2026-03-20 14:00",
            channel: "Boss直聘",
            url: "jobs.mi.com/campus",
            notes: "一面准备 Go 并发",
            customFields: ["cf-salary": "400/天"],
            content: "",
            in: &list
        ))
        #expect(!app.hasJDContent)
        #expect(app.pickerLabel.contains("未填 JD"))
        let filled = try #require(InterviewJobDescriptions.upsert(
            existingID: app.id,
            company: "小米",
            role: "后端开发实习生",
            content: "熟悉 Go、MySQL、Redis",
            in: &list
        ))
        #expect(filled.sheetId == "sheet-summer")
        #expect(filled.channel == "Boss直聘")
        #expect(filled.customFields?["cf-salary"] == "400/天")
        #expect(filled.hasJDContent)

        var board = JobBoardSchema.defaultBoard
        board.customFields.append(JobBoardField(id: "cf-salary", name: "薪资", kind: "text", defaultValue: "400/天"))
        try JobBoardSchema.save(board, to: dir)
        let loadedBoard = JobBoardSchema.load(from: dir)
        #expect(loadedBoard.customFields.first?.defaultValue == "400/天")
        #expect(JobBoardSchema.resolveDefaultToken(JobBoardSchema.todayToken) == InterviewClock.day())
        #expect(JobBoardSchema.normalizedURL("jobs.mi.com")?.absoluteString == "https://jobs.mi.com")
        #expect(JobBoardSchema.normalizedURL("javascript:alert(1)") == nil)

        let byteJD = InterviewJobDescription(
            id: "jd-byte", company: "字节跳动", role: "多模态大模型后端开发实习生 - Data-抖音",
            content: "工作地点：北京\n负责大模型服务开发", createdAt: "2026-12-18T00:00:00Z", updatedAt: "2026-12-18T00:00:00Z"
        )
        let preByte = JobBoardSchema.extractPrefill(from: byteJD)
        #expect(preByte.company == "字节跳动")
        #expect(preByte.role == "多模态大模型后端开发实习生")
        #expect(preByte.department == "Data-抖音")
        #expect(preByte.location == "北京")

        let nioJD = InterviewJobDescription(
            id: "jd-nio", company: "蔚来", role: "Java 开发实习生（武汉）",
            content: "所属部门：数字座舱部", createdAt: "2026-12-17T00:00:00Z", updatedAt: "2026-12-17T00:00:00Z"
        )
        let preNio = JobBoardSchema.extractPrefill(from: nioJD)
        #expect(preNio.role == "Java 开发实习生")
        #expect(preNio.location == "武汉")
        #expect(preNio.department == "数字座舱部")

        #expect(JobBoardSchema.normalizeTimelineDate("11号", referenceDay: "2026-03-20") == "2026-03-11")
        #expect(JobBoardSchema.normalizeTimelineDate("3-13 14:00", referenceDay: "2026-03-20") == "2026-03-13 14:00")
        #expect(JobBoardSchema.shortTimelineDate("2026-03-13", referenceDay: "2026-03-20") == "03-13")

        #expect(JobBoardSchema.parseMultiValues("北京 / 上海，深圳、北京") == ["北京", "上海", "深圳"])
        #expect(JobBoardSchema.formatMultiValues(["北京", "上海", "北京"]) == "北京 / 上海")
        let specialEncoded = JobBoardSchema.formatMultiValues(["A/B测试", "增长"])
        #expect(JobBoardSchema.parseMultiValues(specialEncoded) == ["A/B测试", "增长"])
        let locOpts = loadedBoard.resolveLocationOptions(for: "北京 / 合肥")
        #expect(locOpts.map(\.label) == ["北京", "合肥"])
        #expect(locOpts.first?.color == "orange")
        let csv = loadedBoard.exportCSV(rows: [], orderedKeys: ["status", "location"], customFieldsByID: [:])
        #expect(csv.hasPrefix("\u{FEFF}分表,公司,部门,岗位,进度,地点,进展时间线"))
        let parsedDT = try #require(JobBoardSchema.parseDateTime("2026-12-23 14:30"))
        #expect(parsedDT.hasTime)
        #expect(JobBoardSchema.formatDateTime(parsedDT.date, includeTime: true) == "2026-12-23 14:30")
        #expect(JobBoardSchema.formatDateTime(parsedDT.date, includeTime: false) == "2026-12-23")
        let parsedShort = try #require(JobBoardSchema.parseDateTime("04-18 10:00", referenceDay: "2026-12-21"))
        #expect(parsedShort.hasTime)
        #expect(JobBoardSchema.formatDateTime(parsedShort.date, includeTime: true) == "2026-04-18 10:00")

        let failRec = JobApplicationRecord(
            id: "r1", sheetId: "sheet-daily", company: "富辰方舟", role: "AI应用开发", status: "rejected",
            timeline: [
                JobApplicationTimelineEntry(id: "t1", date: "2026-12-15", label: "已投递", statusId: "applied"),
                JobApplicationTimelineEntry(id: "t2", date: "2026-12-17", label: "一面", statusId: "interview_1", outcome: "pass"),
                JobApplicationTimelineEntry(id: "t3", date: "2026-12-19", label: "二面", statusId: "interview_2", outcome: "fail")
            ],
            createdAt: "2026-12-21T00:00:00Z", updatedAt: "2026-12-21T00:00:00Z"
        )
        #expect(loadedBoard.resolvedDisplayStatusOption(for: failRec).label == "二面挂")
        var passRec = failRec
        passRec.status = "interview_1"
        passRec.timeline = Array(failRec.timeline!.prefix(2))
        #expect(loadedBoard.resolvedDisplayStatusOption(for: passRec).label == "一面通过")

        // Separate dated closed node: 10号已投递 -> 11号评估 -> 21号已结束 => 评估挂
        var boardWithEval = loadedBoard
        boardWithEval.statusOptions.insert(JobBoardOption(id: "st-eval", label: "评估", color: "indigo", stage: "in_progress"), at: 2)
        let evalTimeline = [
            JobApplicationTimelineEntry(id: "e1", date: "2026-12-10", label: "已投递", statusId: "applied"),
            JobApplicationTimelineEntry(id: "e2", date: "2026-12-11", label: "评估", statusId: "st-eval"),
            JobApplicationTimelineEntry(id: "e3", date: "2026-12-21", label: "已结束", statusId: "rejected")
        ]
        let derivedClosed = boardWithEval.deriveStatusID(from: evalTimeline, fallback: "applied")
        #expect(derivedClosed == "rejected")
        let evalEndedRec = JobApplicationRecord(
            id: "r2", sheetId: "sheet-daily", company: "小米", role: "测开", status: derivedClosed,
            timeline: evalTimeline, createdAt: "2026-12-21T00:00:00Z", updatedAt: "2026-12-21T00:00:00Z"
        )
        #expect(boardWithEval.resolvedDisplayStatusOption(for: evalEndedRec).label == "评估挂")

        // Custom timeline node substring match ("部门评估" -> custom option "评估") + display latest custom label
        boardWithEval.statusOptions.insert(JobBoardOption(id: "st-screen", label: "初筛", color: "blue", stage: "in_progress"), at: 3)
        #expect(boardWithEval.inferStatusID(forLabel: "部门评估") == "st-eval")
        let deptEvalTimeline = [
            JobApplicationTimelineEntry(id: "d1", date: "2026-12-21", label: "已投递", statusId: "applied", outcome: "pass"),
            JobApplicationTimelineEntry(id: "d2", date: "2026-12-21", label: "初筛", statusId: "st-screen", outcome: "pass"),
            JobApplicationTimelineEntry(id: "d3", date: "2026-12-22", label: "部门评估", statusId: nil)
        ]
        #expect(boardWithEval.deriveStatusID(from: deptEvalTimeline, fallback: "st-screen") == "st-eval")
        #expect(boardWithEval.paletteForTimelineEntry(deptEvalTimeline[2]) == .indigo)
        // Legacy record persisted before substring matching still reconciles on normalize and displays "部门评估"
        var legacyBoard = boardWithEval
        legacyBoard.records = [
            JobApplicationRecord(
                id: "r3", sheetId: "sheet-daily", company: "米哈游", role: "测开", status: "st-screen",
                timeline: deptEvalTimeline, createdAt: "2026-12-21T00:00:00Z", updatedAt: "2026-12-22T00:00:00Z"
            )
        ]
        let reconciledBoard = JobBoardSchema.normalized(legacyBoard)
        let reconciledRec = try #require(reconciledBoard.records?.first)
        #expect(reconciledRec.status == "st-eval")
        let deptDisplay = reconciledBoard.resolvedDisplayStatusOption(for: reconciledRec)
        #expect(deptDisplay.id == "st-eval")
        #expect(deptDisplay.label == "部门评估")
        #expect(deptDisplay.color == "indigo")

        var deptPassedRec = reconciledRec
        deptPassedRec.timeline?[2].outcome = "pass"
        #expect(reconciledBoard.resolvedDisplayStatusOption(for: deptPassedRec).label == "部门评估通过")

        // Completely unmapped custom label ("谈薪") falls back in statusId while still displaying "谈薪" in table
        let unmappedTimeline = [
            JobApplicationTimelineEntry(id: "u1", date: "2026-12-21", label: "初筛", statusId: "st-screen", outcome: "pass"),
            JobApplicationTimelineEntry(id: "u2", date: "2026-12-22", label: "谈薪", statusId: nil)
        ]
        #expect(boardWithEval.inferStatusID(forLabel: "谈薪") == nil)
        let unmappedRec = JobApplicationRecord(
            id: "r4", sheetId: "sheet-daily", company: "Test", role: "Dev",
            status: boardWithEval.deriveStatusID(from: unmappedTimeline, fallback: "applied"),
            timeline: unmappedTimeline, createdAt: "2026-12-21T00:00:00Z", updatedAt: "2026-12-22T00:00:00Z"
        )
        #expect(unmappedRec.status == "st-screen")
        #expect(boardWithEval.resolvedDisplayStatusOption(for: unmappedRec).label == "谈薪")

        // Explicit status override is preserved when latest node has a different bound statusId
        let overrideRec = JobApplicationRecord(
            id: "r5", sheetId: "sheet-daily", company: "Test", role: "Dev", status: "st-screen",
            timeline: [
                JobApplicationTimelineEntry(id: "o1", date: "2026-12-22", label: "初筛", statusId: "st-screen"),
                JobApplicationTimelineEntry(id: "o2", date: "2026-12-25", label: "二面", statusId: "interview_2")
            ],
            createdAt: "2026-12-21T00:00:00Z", updatedAt: "2026-12-22T00:00:00Z"
        )
        #expect(boardWithEval.resolvedDisplayStatusOption(for: overrideRec).label == "初筛")

        // 3. Result summary parser extracts scores, recommendation, highlights, and gaps.
        let report = """
        ## 模拟面试复盘报告
        1. **综合评估**
        - 综合得分：82/100｜JD匹配度：76/100｜录用倾向：强烈推荐
        整体基础扎实，高并发缓存设计清晰。
        2. **人岗匹配度评估**
        - `JD 契合亮点：` 高并发 Redis 架构实战、线上故障排查能力
        - `JD 能力缺口：` Kafka 顺序消费细节、IM 离线消息推拉结合
        """
        let summary = try #require(FreeAIInterviewResultSummary.parse(from: report))
        #expect(summary.overallScore == 82)
        #expect(summary.jdMatchScore == 76)
        #expect(summary.hireRecommendation == "强烈推荐")
        #expect(summary.jdMatchedHighlights == ["高并发 Redis 架构实战", "线上故障排查能力"])
        #expect(summary.jdGapItems == ["Kafka 顺序消费细节", "IM 离线消息推拉结合"])
        #expect(summary.compactLabel == "82分 · 匹配76% · 强烈推荐")
        #expect(FreeAIInterviewResultSummary.parse(from: "请介绍一下你的项目架构。") == nil)

        // 4. Legacy session JSON without new optional JD/result fields still decodes cleanly.
        let legacyJSON = """
        {
          "id": "free-legacy-1",
          "createdAt": "2026-12-01T10:00:00+08:00",
          "role": "后端工程师",
          "roundTitle": "技术一面",
          "questionCount": 8,
          "topicsSummary": "项目深挖4·八股基础4",
          "profileID": "default",
          "providerName": "DeepSeek",
          "modelName": "deepseek-chat",
          "systemPrompt": "prompt",
          "messages": [],
          "active": false
        }
        """
        let legacySession = try JSONDecoder().decode(FreeAIInterviewSession.self, from: Data(legacyJSON.utf8))
        #expect(legacySession.companyName == nil)
        #expect(legacySession.jobDescription == nil)
        #expect(legacySession.resultSummary == nil)
        #expect(legacySession.displayTitle == "后端工程师")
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

struct ExternalAIReceiptImportTests {
    @Test func parsesStructuredReceiptBlockAndStripsJSONFromMarkdown() throws {
        let prompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(companyName: "字节跳动", role: "后端工程师", questionCount: 6, topics: [.project, .fundamentals]),
            resume: .embedded(title: "主简历", text: "高并发订单系统", truncated: false)
        )
        #expect(prompt.contains("way2offer-receipt"))
        #expect(prompt.contains("得分（0–100）"))

        let raw = """
        ## 模拟面试复盘报告
        1. **综合评估**
        - 综合得分：84/100｜JD匹配度：88/100｜录用倾向：推荐
        整体基础扎实，能讲清订单链路一致性方案。

        6. **导入回执**
        ```way2offer-receipt
        {"company":"字节跳动","role":"后端工程师","round":"技术二面","overall_score":84,"jd_match_score":88,"hire_recommendation":"推荐","summary":"架构思路清晰，但极端边界分析偏弱。","jd_highlights":["高并发订单链路"],"jd_gaps":["Kafka 事务消息"],"questions":[{"title":"订单幂等如何设计？","topic":"项目深挖","score":86,"answer_summary":"使用唯一索引与状态机防重","feedback":"主路径完整","missed":["重试超时后的补偿状态"],"improved":"补充对账兜底与过期清理策略"},{"title":"Redis 脑裂怎么处理？","topic":"八股基础","score":72,"answer_summary":"提到了 min-replicas 配置","feedback":"方向正确","missed":["客户端写丢数据补偿"],"improved":"结合哨兵选主窗口说明"}],"weak_notes":[{"question":"Redis 脑裂怎么处理？","key_points":"配置 min-replicas-to-write 与 max-lag，并配合幂等消费兜底。"}]}
        ```
        """
        let parsed = FreeAIInterviewReceiptParser.parse(from: raw)
        #expect(parsed.format == .structuredJSON)
        #expect(parsed.company == "字节跳动")
        #expect(parsed.role == "后端工程师")
        #expect(parsed.roundTitle == "技术二面")
        #expect(parsed.questionCount == 2)
        #expect(parsed.topicsSummary == "项目深挖1·八股基础1")
        #expect(!parsed.cleanMarkdown.contains("way2offer-receipt"))
        let summary = try #require(parsed.summary)
        #expect(summary.overallScore == 84)
        #expect(summary.jdMatchScore == 88)
        #expect(summary.summary == "架构思路清晰，但极端边界分析偏弱。")
        #expect(summary.questions?.count == 2)
        #expect(summary.questions?.first?.score == 86)
        #expect(summary.weakNotes?.count == 1)
    }

    @Test func normalizesTenPointScaleAndParsesMarkdownFallback() throws {
        let tenScaleJSON = """
        {"overall_score":80,"hire_recommendation":"推荐","questions":[{"title":"Q1","score":7.5},{"title":"Q2","score":8}]}
        """
        let jsonParsed = FreeAIInterviewReceiptParser.parse(from: tenScaleJSON)
        #expect(jsonParsed.format == .structuredJSON)
        #expect(jsonParsed.summary?.questions?.map(\.score) == [75, 80])
        #expect(jsonParsed.cleanMarkdown.isEmpty)

        let mdOnly = """
        ## 模拟面试复盘报告
        1. **综合评估**
        - 综合得分：78/100｜录用倾向：待定
        基础概念清晰，但缺少线上排障量化指标。
        2. **逐题表现**
        - 第1题：缓存击穿怎么防｜得分 8/10｜亮点：互斥锁和逻辑过期都答到了
        - 第2题：MySQL 死锁排查｜得分 75/100｜缺失：未提 gap lock 范围
        """
        let mdParsed = FreeAIInterviewReceiptParser.parse(from: mdOnly)
        #expect(mdParsed.format == .markdownReport)
        #expect(mdParsed.summary?.summary == "基础概念清晰，但缺少线上排障量化指标。")
        #expect(mdParsed.summary?.questions?.count == 2)
        #expect(mdParsed.summary?.questions?[0].score == 80)
        #expect(mdParsed.summary?.questions?[1].score == 75)
    }

    @MainActor
    @Test func importsExternalReceiptExportsReportAndUpdatesWidgetSnapshot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferExtReceipt-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = InterviewRepository(root: root)
        try repo.write(["projects": .array([]), "questions": .array([])], path: "data/bank.json", create: true)
        let prefs = UserDefaults(suiteName: "Way2OfferExtReceipt-\(UUID())")!
        let store = InterviewStore(preferences: prefs)
        store.connect(root)

        let cfg = ExternalInterviewConfig(companyName: "美团", role: "Java 后端", round: .secondRound, questionCount: 6, jobDescription: "熟悉分布式事务")
        store.rememberExternalInterviewDraft(config: cfg, resumeTitle: "2026主简历", jobDescriptionID: nil)
        #expect(store.lastExternalInterviewDraft?.companyName == "美团")
        #expect(store.lastExternalInterviewDraft?.jobDescription == "熟悉分布式事务")

        let receipt = """
        ```way2offer-receipt
        {"company":"美团","role":"Java 后端","round":"技术二面","overall_score":68,"hire_recommendation":"推荐","summary":"整体扎实。","questions":[{"title":"分布式事务选型","topic":"系统设计","score":86,"asked_question":"大促下单怎么保证跨服务一致性？","follow_ups":["MQ 挂了怎么兜底？"],"covered":["答出本地消息表+幂等消费"],"missed":["未提对账补偿"],"reference_answer":"用本地消息表同事务落库，异步投递配消费幂等与定时对账。"},{"title":"Python GIL 原理","topic":"八股基础","score":40,"asked_question":"GIL 对多线程有什么影响？","follow_ups":["FastAPI async def 阻塞怎么处理？"],"covered":["知道单核限制"],"missed":["未答 I/O 释放 GIL 与 AnyIO 线程池"],"reference_answer":"GIL 限制 CPU 密集多线程但 I/O 会释放，FastAPI 同步阻塞需放线程池或独立进程。"}]}
        ```
        """
        let session = try store.importExternalInterviewReceipt(
            rawText: receipt, companyName: "", role: "", roundTitle: "", questionCount: 6,
            topicsSummary: "", providerName: "Claude", modelName: "Sonnet", resumeTitle: "2026主简历"
        )
        #expect(session.isExternalReceipt)
        #expect(session.displayTitle == "美团 · Java 后端")
        #expect(session.effectiveQuestionCount == 2)
        #expect(session.resultSummary?.questions?.first?.askedQuestion == "大促下单怎么保证跨服务一致性？")
        #expect(session.resultSummary?.questions?.first?.followUps == ["MQ 挂了怎么兜底？"])
        #expect(session.resultSummary?.questions?.first?.coveredPoints == ["答出本地消息表+幂等消费"])
        #expect(session.resultSummary?.questions?.first?.effectiveReferenceAnswer?.contains("本地消息表") == true)
        #expect(store.pendingHistoryItemID == "free:" + session.id)

        // Weak questions (< pass_score) surface into freeWeakQuestions and disappear once marked mastered.
        let weakBefore = store.freeWeakQuestions(passScore: 60)
        #expect(weakBefore.count == 1)
        #expect(weakBefore.first?.question.title == "Python GIL 原理")
        store.setFreeQuestionMastered(sessionID: session.id, questionID: weakBefore[0].question.id, mastered: true)
        #expect(store.freeWeakQuestions(passScore: 60).isEmpty)

        let exportedURL = try store.exportFreeReport(session)
        let exportedMD = try String(contentsOf: exportedURL, encoding: .utf8)
        #expect(exportedMD.contains("外部 AI 模拟面试复盘"))
        #expect(exportedMD.contains("面试官提问"))
        #expect(exportedMD.contains("标准答案"))

        let snapshot = InterviewWidgetSnapshotFactory.make(sessions: [], questions: [], dueReviews: 0, freeSessions: store.freeSessions)
        #expect(snapshot.latestKind == "external")
        #expect(snapshot.latestAverage == 68)
        #expect(snapshot.freeSessionsCount == 1)
    }

    @Test func promptRequestsFollowUpAnswersAndParserPreservesAndExportsThem() {
        let prompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(role: "后端工程师"),
            resume: .embedded(title: "主简历", text: "熟悉 Redis 集群", truncated: false)
        )
        #expect(prompt.contains("follow_up_answers"))

        let receipt = """
        ```way2offer-receipt
        {"overall_score":84,"questions":[{"title":"Redis 集群","topic":"八股","score":84,"asked_question":"Redis Cluster 如何分片？","follow_ups":["迁移 slot 时请求怎么处理？"],"follow_up_answers":[{"question":"迁移 slot 时请求怎么处理？","answer":"源节点对未迁移 key 正常处理，已迁移或不存在则返回 ASK 重定向，客户端先发 ASKING 再请求目标节点。"}],"reference_answer":"16384 个槽位按 CRC16 取模分配。"}]}
        ```
        """
        let parsed = FreeAIInterviewReceiptParser.parse(from: receipt)
        let q = parsed.summary?.questions?.first
        #expect(q?.followUps == ["迁移 slot 时请求怎么处理？"])
        #expect(q?.followUpAnswers?.count == 1)
        #expect(q?.followUpAnswers?.first?.answer.contains("ASKING") == true)

        let session = FreeAIInterviewSession(
            id: "free-test-1", createdAt: "2026-12-15T10:00:00Z",
            role: "后端工程师", roundTitle: "一面", questionCount: 1,
            topicsSummary: "八股", resumeTitle: nil, profileID: "p1",
            providerName: "OpenAI", modelName: "m", systemPrompt: "",
            messages: [], active: false, resultSummary: parsed.summary
        )
        let md = session.transcriptMarkdown
        #expect(md.contains("主问题标准答案"))
        #expect(md.contains("追问 1（迁移 slot 时请求怎么处理？）标准答案"))
    }

    @Test func buildsThreeTierProjectGroundingAndInjectsHonestBoundaryRules() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferProjGround-\(UUID())")
        let docDir = dir.appendingPathComponent("项目文档", isDirectory: true)
        try FileManager.default.createDirectory(at: docDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let docURL = docDir.appendingPathComponent("orderflow.md")
        try Data("""
        ---
        title: OrderFlow
        ---
        ![arch](./arch.png)
        ```mermaid
        flowchart LR
          A --> B
        ```
        核心链路采用本地消息表 + 状态机保证支付回调幂等。
        """.utf8).write(to: docURL)

        let p1: InterviewRecord = ["id": .string("p1"), "name": .string("OrderFlow"), "tech_stack": .strings(["Go", "Redis"])]
        let p2: InterviewRecord = ["id": .string("p2"), "name": .string("MiniRPC"), "summary": .string("轻量 RPC 框架")]
        let p3: InterviewRecord = ["id": .string("p3"), "name": .string("EmptyProj")]
        let docs = [InterviewProjectDoc(id: "d1", projectID: "p1", title: "OrderFlow 全景文档", mode: .copied, storedFile: "项目文档/orderflow.md")]
        let qs = [InterviewQuestion(raw: [
            "id": .string("MR-01"), "title": .string("自定义协议怎么防粘包？"),
            "section": .string("项目"), "project_id": .string("p2"),
            "answer": .string("采用定长 Header + Length 字段拆包。")
        ])]

        let built = ExternalAIInterviewPrompt.buildProjectContext(
            selectedIDs: ["p1", "p2", "p3"],
            projects: [p1, p2, p3],
            projectDocs: docs,
            questions: qs,
            libraryRoot: dir
        )
        #expect(built.groundedCount == 2)
        #expect(built.text.contains("本地消息表 + 状态机"))
        #expect(!built.text.contains("flowchart LR"))
        #expect(!built.text.contains("![arch]"))
        #expect(built.text.contains("项目题库参考答案"))
        #expect(built.text.contains("定长 Header + Length"))
        #expect(built.text.contains("尚未登记全景学习文档或项目题卡"))

        let groundedPrompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(role: "后端工程师", projectContext: built.text),
            resume: .embedded(title: "主简历", text: "负责 OrderFlow", truncated: false)
        )
        #expect(groundedPrompt.contains("<project_grounding>"))
        #expect(groundedPrompt.contains("依据真实项目评判"))

        let ungroundedPrompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(role: "后端工程师"),
            resume: .embedded(title: "主简历", text: "负责 OrderFlow", truncated: false)
        )
        #expect(!ungroundedPrompt.contains("<project_grounding>"))
        #expect(ungroundedPrompt.contains("诚实评判边界"))
        #expect(ungroundedPrompt.contains("通用参考思路"))
    }

    @Test func multiRoundHandoffThirdRoundAndCompanyHints() {
        #expect(ExternalInterviewRound.thirdRound.title == "技术三面")
        #expect(ExternalInterviewRound.nextRound(after: "技术一面") == .secondRound)
        #expect(ExternalInterviewRound.nextRound(after: "技术二面") == .thirdRound)
        #expect(ExternalInterviewRound.nextRound(after: "技术三面") == .pressure)

        let r1 = FreeAIInterviewSession(
            id: "free-1",
            createdAt: "2026-12-16T10:00:00Z",
            finishedAt: "2026-12-16T10:40:00Z",
            role: "后端工程师",
            roundTitle: "技术一面",
            questionCount: 2,
            topicsSummary: "八股基础2",
            resumeTitle: "主简历",
            profileID: "p1",
            providerName: "DeepSeek",
            modelName: "deepseek-chat",
            systemPrompt: "",
            messages: [],
            active: false,
            companyName: "字节跳动",
            resultSummary: FreeAIInterviewResultSummary(
                overallScore: 76,
                hireRecommendation: "推荐",
                summary: "基础扎实，分布式锁边界待补强。",
                questions: [
                    FreeAIInterviewQuestionReview(title: "Redis 持久化 RDB 与 AOF", score: 88, missed: []),
                    FreeAIInterviewQuestionReview(title: "Redis 分布式锁 RedLock", score: 52, missed: ["时钟漂移与脑裂"])
                ]
            )
        )
        let r2NoSummary = FreeAIInterviewSession(
            id: "free-2",
            createdAt: "2026-12-17T10:00:00Z",
            finishedAt: "2026-12-17T10:40:00Z",
            role: "后端工程师",
            roundTitle: "技术二面",
            questionCount: 1,
            topicsSummary: "场景与系统设计1",
            resumeTitle: "主简历",
            profileID: "p1",
            providerName: "DeepSeek",
            modelName: "deepseek-chat",
            systemPrompt: "",
            messages: [
                FreeAIInterviewTurn(role: "assistant", content: "[第 1/5 题 · 场景与系统设计]\n请设计高并发秒杀系统库存扣减方案。"),
                FreeAIInterviewTurn(role: "assistant", content: "[第 1/5 题 · 追问 1/2]\n如何防止超卖？")
            ],
            active: false,
            companyName: "字节跳动",
            previousSessionID: "free-1"
        )
        let handoff = ExternalAIInterviewPrompt.buildPreviousRoundContext(chain: [r1, r2NoSummary], passScore: 60)
        #expect(handoff.roundCount == 2)
        #expect(handoff.text.contains("已通过考点"))
        #expect(handoff.text.contains("Redis 持久化 RDB 与 AOF"))
        #expect(handoff.text.contains("薄弱/存疑点"))
        #expect(handoff.text.contains("时钟漂移与脑裂"))
        #expect(handoff.text.contains("高并发秒杀系统"))
        #expect(!handoff.text.contains("如何防止超卖"))

        let qs = [
            InterviewQuestion(raw: ["id": .string("BG-1"), "section": .string("八股"), "topic": .string("Redis"), "title": .string("Redis 持久化 RDB 与 AOF"), "seen_in": .strings(["字节一面", "抖音二面"])]),
            InterviewQuestion(raw: ["id": .string("BG-2"), "section": .string("八股"), "topic": .string("MySQL"), "title": .string("MySQL MVCC 底层原理"), "seen_in": .strings(["飞书一面", "字节后端"])])
        ]
        let hints = ExternalAIInterviewPrompt.buildCompanyHighFreqHints(
            companyName: "字节跳动",
            questions: qs,
            excludeTitles: handoff.askedTitles
        )
        #expect(hints.displayName == "字节跳动")
        #expect(hints.questionCount == 2)
        #expect(hints.includedCount == 1)
        #expect(hints.text.contains("MySQL MVCC 底层原理"))
        #expect(!hints.text.contains("Redis 持久化"))

        let prompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(
                companyName: "字节跳动",
                role: "后端工程师",
                round: .thirdRound,
                previousRoundContext: handoff.text,
                companyHintsContext: hints.text
            ),
            resume: .embedded(title: "主简历", text: "负责高并发订单系统", truncated: false)
        )
        #expect(prompt.contains("技术三面"))
        #expect(prompt.contains("<previous_round_feedback>"))
        #expect(prompt.contains("续面交接与去重策略"))
        #expect(prompt.contains("<company_high_freq_hints>"))
    }

    @Test func streamingReceiptStrippingAndOmittedResumePrompt() {
        let streaming = "## 模拟面试复盘报告\n\n整体表现良好。\n\n### 导入回执\n```way2offer-receipt\n{\"overall_score\": 82"
        let stripped = FreeAIInterviewReceiptParser.stripStreamingReceipt(from: streaming)
        #expect(stripped.generatingReceipt)
        #expect(stripped.text.contains("整体表现良好"))
        #expect(!stripped.text.contains("way2offer-receipt"))
        #expect(!stripped.text.contains("导入回执"))

        let finished = "## 复盘\n\n```way2offer-receipt\n{\"overall_score\": 82}\n```"
        let strippedDone = FreeAIInterviewReceiptParser.stripStreamingReceipt(from: finished)
        #expect(!strippedDone.generatingReceipt)
        #expect(strippedDone.text == "## 复盘")

        let prompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(role: "后端工程师", round: .firstRound),
            resume: .omitted
        )
        #expect(prompt.contains("本场不附带简历"))
        #expect(!prompt.contains("<resume>"))
    }
}
