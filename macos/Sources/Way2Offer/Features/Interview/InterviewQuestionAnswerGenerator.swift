import Foundation

struct InterviewGeneratedPracticeLink: Decodable, Sendable {
    var kind: String?
    var entityID: String?
    var entityName: String?
    var content: String
    var oralHook: String?
    var questionIDs: [String]?

    enum CodingKeys: String, CodingKey {
        case kind
        case entityID = "entity_id"
        case entityName = "entity_name"
        case content
        case oralHook = "oral_hook"
        case questionIDs = "question_ids"
    }
}

struct InterviewGeneratedAnswer: Decodable, Sendable {
    var answer: String
    var memorizationAnswer: String?
    var aliases: [String]?
    var practiceLinks: [InterviewGeneratedPracticeLink]?
    var followup1: String?
    var followupAnswer1: String?
    var followup2: String?
    var followupAnswer2: String?

    enum CodingKeys: String, CodingKey {
        case answer
        case memorizationAnswer = "memorization_answer"
        case aliases
        case practiceLinks = "practice_links"
        case followup1, followupAnswer1, followup2, followupAnswer2
    }
}

enum InterviewQuestionAnswerGenerator {
    static func generate(
        draft: InterviewQuestionDraft,
        settings: InterviewAISettings,
        apiKey: String,
        libraryRoot: URL?,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc],
        experiences: [InterviewRecord] = [],
        experienceDocs: [InterviewExperienceDoc] = []
    ) async throws -> InterviewGeneratedAnswer {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw InterviewError.message("请先填写题目标题，再让 AI 生成答案。")
        }
        guard draft.section != "算法" else {
            throw InterviewError.message("算法题请在详情页「解题笔记」中记录代码解法。")
        }

        let skillText = loadBuiltInSkill(libraryRoot: libraryRoot)
        let projectContext: String
        if draft.section == "项目" {
            projectContext = loadProjectContext(projectID: draft.project, title: title, libraryRoot: libraryRoot, projects: projects, projectDocs: projectDocs)
        } else if draft.section == "实习/正职" {
            projectContext = loadExperienceContext(experienceID: draft.experience, title: title, libraryRoot: libraryRoot, experiences: experiences, experienceDocs: experienceDocs)
        } else {
            projectContext = loadRegisteredProjectsLinkageContext(title: title, topic: draft.topic, libraryRoot: libraryRoot, projects: projects, projectDocs: projectDocs)
        }

        let system = buildSystemPrompt(section: draft.section, hasProjectContext: !projectContext.isEmpty, skillExcerpt: skillText)
        var payloadObj: [String: String] = [
            "title": title,
            "section": draft.section,
            "topic": draft.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if !draft.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payloadObj["existing_draft"] = draft.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !projectContext.isEmpty {
            payloadObj["project_context"] = projectContext
        }
        let payloadData = try JSONSerialization.data(withJSONObject: payloadObj, options: [.sortedKeys])
        let payload = String(decoding: payloadData, as: UTF8.self)

        let client = InterviewAIClient(settings: settings, key: apiKey)
        let raw = try await client.request(system: system, payload: payload)
        return decodeResponse(raw)
    }

    static func decodeResponse(_ content: String) -> InterviewGeneratedAnswer {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            var lines = text.components(separatedBy: "\n")
            lines.removeFirst()
            if lines.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "```" {
                lines.removeLast()
            }
            text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") {
            let slice = String(text[start...end])
            if let decoded = try? JSONDecoder().decode(InterviewGeneratedAnswer.self, from: Data(slice.utf8)),
               !decoded.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return decoded
            }
        }
        return InterviewGeneratedAnswer(answer: text)
    }

    static func externalSkillPrompt(
        draft: InterviewQuestionDraft,
        libraryRoot: URL?,
        projects: [InterviewRecord],
        experiences: [InterviewRecord] = []
    ) -> String {
        let rootPath = libraryRoot?.path ?? "~/Library/Application Support/Way2Offer/InterviewLibrary"
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectName = projects.first(where: { $0.text("id") == draft.project })?.text("name") ?? draft.project
        let experienceName = experiences.first(where: { $0.text("id") == draft.experience })?.text("name") ?? draft.experience
        let targetDesc: String
        if draft.section == "项目" {
            targetDesc = "项目题（所属项目：\(projectName)，主题：\(draft.topic)）"
        } else if draft.section == "实习/正职" {
            targetDesc = "实习/正职题（所属经历：\(experienceName)，主题：\(draft.topic)）"
        } else {
            targetDesc = "\(draft.section)题（主题：\(draft.topic)）"
        }
        let projectLinkageLine = (draft.section == "八股" && !projects.isEmpty)
            ? "\n- 项目联动：若该八股考点命中已登记项目（\(projects.map { $0.text("name") }.joined(separator: "、"))）的真实源码或文档落点，请保持通用 `answer` 与 `memorization_answer` 纯净，并将 2–4 句实战落点写入结构化 `practice_links`（含 `kind`/`entity_id`/`entity_name`/`content`/`oral_hook`/`question_ids`），未命中则留空不硬凑。"
            : ""
        return """
        在 Way2Offer 资料库目录「\(rootPath)」内，自动使用内置 way2offer-import Skill 为以下新建题目编写高质量双层答案（`memorization_answer` 口述速答 + `answer` 详细解析）并入库（或输出 Markdown 供我粘贴）：

        先读取 .agents/skills/way2offer-import/SKILL.md 与 AGENT.md 的双层答案规范：`memorization_answer` 为 220–320 字口语当量的第一人称自然口语短段（约 1 分钟说完、带关键机制细节、忌大纲体）；`answer` 为通俗讲透的详细解析（单点小题 250–450 字、综合大题 600–950 字，末尾加 1 句「**避坑**」或「**注意**」；项目题/经历题附至少两条有依据的追问与回答，八股题按需支持无上限追问）。

        - 题干：\(title.isEmpty ? "（请补充题干）" : title)
        - 分类：\(targetDesc)\(projectLinkageLine)
        """
    }

    struct PersonalAnswerContext: Sendable {
        var explicitProjects: [String]
        var explicitExperiences: [String]
        var knowledgeContext: String
        var projectContext: String
        var resumeContext: String
    }

    static func generatePersonalAnswer(
        rawQuestion: String,
        followups: [String] = [],
        existingDraft: String,
        company: String,
        role: String,
        round: String,
        projectIDs: [String],
        experienceIDs: [String],
        linkedQuestionIDs: [String] = [],
        questions: [InterviewQuestion] = [],
        settings: InterviewAISettings,
        apiKey: String,
        libraryRoot: URL?,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc],
        experiences: [InterviewRecord],
        experienceDocs: [InterviewExperienceDoc],
        resumes: [InterviewResume]
    ) async throws -> String {
        let question = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else {
            throw InterviewError.message("问题内容为空，无法生成参考回答。")
        }
        let cleanFollowups = followups.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let searchQuery = ([question] + cleanFollowups).joined(separator: " ")
        let ctx = buildPersonalAnswerContext(
            rawQuestion: searchQuery,
            projectIDs: projectIDs,
            experienceIDs: experienceIDs,
            linkedQuestionIDs: linkedQuestionIDs,
            questions: questions,
            libraryRoot: libraryRoot,
            projects: projects,
            projectDocs: projectDocs,
            experiences: experiences,
            experienceDocs: experienceDocs,
            resumes: resumes
        )
        let system = """
        你是面试复盘教练，帮助候选人为「个人真实面经」中的面试官原问撰写一份上场可直接开口说的第一人称口述版参考回答。
        严格规则：
        1. **直击原问、逐问落点**：紧扣 `question` 中面试官的每一层问题与追问（包括概念、为什么、对比选型、架构设计、并发边界与坑点），确保每个子问都有正面回应，绝不答非所问或泛泛背书；
        2. **融合八股原理与涉及项目实战**：
           - 涉及底层原理、机制对比或易错边界时，充分吸收 `knowledge_context` 中的八股要点，把因果与权衡讲透；
           - 若 `explicit_projects` / `explicit_experiences` 非空，必须结合 `project_context` 中的真实业务场景、组件/配置/类名、实现链路与量化结果展开实战佐证；若未显式标记项目但 `project_context` 中确有该考点的真实项目落点，可自然顺带 1–2 句“拿我做的 XX 项目来说……”增强工程说服力；
           - 严禁硬凑未用到的项目，严禁编造上下文中不存在的数字、配置、架构或经历；确缺事实时用 `[补充：...]` 占位；
        3. **第一人称口述直答风 + 视觉重点锚点 + 弹性篇幅**：开篇 1–2 句直给核心结论，随后用 2–4 个自然连贯的口语短段推进（核心机制/权衡 → 项目落地与兜底），单点题约 250–450 字，多连环追问或「八股 + 项目深挖」综合题可展开至 450–800 字；严禁「一、二、三」模板大纲与生硬的 `- **关键词**：` 文档清单体；**必须像八股答案一样加粗重点词**——每段用 `**加粗**` 精准标出核心结论、关键机制、区分点与量化指标（每题约 4–9 处短词组方便扫读，忌通篇无加粗或整句大段加粗），类名/命令/配置/复杂度用反引号 `` `...` ``（忌 `$...$` LaTeX，中文引号与括号放 `**` 外面，反引号不套 `**`，防 CommonMark 渲染露出裸星号）；
        4. **智能处理 `existing_draft`**：若已有草稿是本人初稿则保留原意润色补强；若已有草稿是复盘诊断笔记（如含“诊断/亮点/失分点/满分点”），请吸收其中纠偏与满分技术点并彻底改写为可直接对面试官开口说的第一人称完整口述回答，去掉第三人称复盘标签；
        5. 直接输出干净 Markdown 正文（不要输出 JSON，不要包裹外层代码块）。
        """
        var payloadObj: [String: String] = ["question": question]
        if !cleanFollowups.isEmpty {
            payloadObj["followups"] = cleanFollowups.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        }
        let meta = [company, role, round].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
        if !meta.isEmpty { payloadObj["interview_context"] = meta }
        if !ctx.explicitProjects.isEmpty { payloadObj["explicit_projects"] = ctx.explicitProjects.joined(separator: "、") }
        if !ctx.explicitExperiences.isEmpty { payloadObj["explicit_experiences"] = ctx.explicitExperiences.joined(separator: "、") }
        if !existingDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payloadObj["existing_draft"] = existingDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !ctx.knowledgeContext.isEmpty { payloadObj["knowledge_context"] = ctx.knowledgeContext }
        if !ctx.projectContext.isEmpty { payloadObj["project_context"] = ctx.projectContext }
        if !ctx.resumeContext.isEmpty { payloadObj["resume_context"] = ctx.resumeContext }
        let payloadData = try JSONSerialization.data(withJSONObject: payloadObj, options: [.sortedKeys])
        let client = InterviewAIClient(settings: settings, key: apiKey)
        var text = try await client.request(system: system, payload: String(decoding: payloadData, as: UTF8.self))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            var lines = text.components(separatedBy: "\n")
            lines.removeFirst()
            if lines.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "```" { lines.removeLast() }
            text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    static func externalPersonalAnswerPrompt(
        rawQuestion: String,
        followups: [String] = [],
        company: String,
        role: String,
        round: String,
        libraryRoot: URL?,
        projectNames: [String] = [],
        experienceNames: [String] = [],
        linkedQuestionSummaries: [String] = [],
        existingDraft: String = ""
    ) -> String {
        let rootPath = libraryRoot?.path ?? "~/Library/Application Support/Way2Offer/InterviewLibrary"
        let meta = [company, role, round].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
        var lines = [
            "请结合我在 Way2Offer 资料库「\(rootPath)」里已登记的个人简历（`个人简历/`）、项目/经历文档（`项目文档/`）以及 `data/bank.json` 中对应的项目题与八股题，帮我为下面这道真实面试问题写一份上场可直接开口说的第一人称口述直答版参考回答（单点题 250-450 字、多追问或八股+项目综合题 450-800 字；先直给结论，再用 2-4 个自然连贯的口语短段融合底层八股原理与真实项目落地，忌「一、二、三」模板大纲与生硬清单体；**必须像八股答案一样用 `**加粗**` 精准标出每段的核心结论、关键机制与量化指标**，每题约 4-9 处短词组方便扫读，类名/命令/复杂度用反引号且中文引号括号放 `**` 外防裸星号；严禁编造或硬凑未涉及的项目，缺事实处用 `[补充：...]` 标出）：",
            "",
            "- 面试场次：\(meta.isEmpty ? "个人面经" : meta)",
            "- 面试官主问：\(rawQuestion)"
        ]
        let cleanFollowups = followups.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !cleanFollowups.isEmpty {
            lines.append("- 现场追问（需在口述回答中逐一自然回应）：")
            for (i, fq) in cleanFollowups.enumerated() {
                lines.append("  \(i + 1). \(fq)")
            }
        }
        if !projectNames.isEmpty { lines.append("- 涉及项目：\(projectNames.joined(separator: "、"))（须结合真实实现、配置与指标佐证）") }
        if !experienceNames.isEmpty { lines.append("- 涉及经历：\(experienceNames.joined(separator: "、"))") }
        if !linkedQuestionSummaries.isEmpty { lines.append("- 关联题库卡（可直接在 data/bank.json 核对原理与项目事实）：\(linkedQuestionSummaries.joined(separator: "；"))") }
        let draft = existingDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !draft.isEmpty { lines.append("- 已有草稿/复盘要点（请吸收纠偏要点并改写为第一人称完整口述回答）：\(draft)") }
        return lines.joined(separator: "\n")
    }
}

extension InterviewQuestionAnswerGenerator {
    private static func buildSystemPrompt(section: String, hasProjectContext: Bool, skillExcerpt: String) -> String {
        let projectExtra: String
        if section == "项目" || section == "实习/正职" {
            projectExtra = """
              这是\(section)题：必须严格基于提供的 project_context（项目/经历信息与复盘文档）作答，严禁编造没有出现的指标、组件或实现；同时生成两条高质量面试深挖追问与回答（followup1/followupAnswer1、followup2/followupAnswer2）。
              """
        } else if hasProjectContext {
            projectExtra = """
              这是八股/场景题：聚焦高频面试必答主线、核心机制与工程取舍，追问字段可选（无上限，通常留空，仅在有密切相关但主答案未直接覆盖的延伸追问时补充）。`answer` 与 `memorization_answer` 保持纯通用、不混入具体项目名；如果提供的 project_context 中某个已登记项目确实真实落地了该考点，请放入返回 JSON 的 `practice_links` 数组（`{"kind":"project","entity_name":"<项目名>","content":"2-4句场景/配置/兜底","oral_hook":"1句自然口语衔接"}`），无真实依据时留空数组 `[]`，严禁硬凑或编造。
              """
        } else {
            projectExtra = "这是八股/场景题：聚焦高频面试必答主线、核心机制与工程取舍，追问字段可选（无上限，通常留空，仅在有密切相关但主答案未直接覆盖的延伸追问时补充）。"
        }

        return """
        你是 Way2Offer 题库内置编写专家，必须严格遵循下方 Way2Offer 内置 Skill（way2offer-import）与 AGENT.md 的「双层答案规范」生成内容：
        1. `answer`（详细解析）：第一段（1-2 句）用大白话说清“解决什么痛点 + 核心思路是什么”；主体按题量弹性展开（单点小题 250-450 字；综合大题 600-950 字），综合大题用 `**一、...**` / `**二、...**` 拆成 2-3 个紧凑小块，并列用 `- **关键词**：说明`，流程用 `1. **阶段名**：说明`，每条分点限 1-2 句，抽象机制配极简小例子并讲清高频“为什么”，关键术语加粗 `**...**`，代码/类/命令用反引号 `` `...` ``（中文引号与括号放 `**` 外，行内代码一般不套 `**`，防裸星号）；结尾用 1 句「**避坑**：...」或「**注意**：...」收口；
        2. `memorization_answer`（口述速答，八股题必填、项目/经历题可选）：基于 `answer` 提炼 220–320 字口语当量（约 55–75 秒说完）的第一人称自然口语短段（2–3 段），固定「1 句总括结论 + 自然串联关键机制/核心参数与因果细节 + 1 句收口或留追问钩子」，严禁“一、二、三”大纲或干瘪电报体；
        3. \(projectExtra)

        只返回严格 JSON（不要附加解释文字）：
        {"memorization_answer":"220-320字口语当量第一人称口述速答","answer":"Markdown详细解析","aliases":["常见等价问法1","常见等价问法2"],"practice_links":[],"followup1":"","followupAnswer1":"","followup2":"","followupAnswer2":""}

        --- 以下为 Way2Offer 内置 way2offer-import Skill 规范参考 ---
        \(skillExcerpt)
        """
    }

    static func loadBuiltInSkill(libraryRoot: URL?) -> String {
        let candidates: [URL] = [
            libraryRoot?.appendingPathComponent(".agents/skills/way2offer-import/SKILL.md"),
            InterviewLibrary.templatesURL?.appendingPathComponent(".agents/skills/way2offer-import/SKILL.md")
        ].compactMap { $0 }

        var parts: [String] = []
        if let skillURL = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
           let content = try? String(contentsOf: skillURL, encoding: .utf8) {
            parts.append(String(content.prefix(3500)))
        }
        let agentCandidates: [URL] = [
            libraryRoot?.appendingPathComponent("AGENT.md"),
            InterviewLibrary.templatesURL?.appendingPathComponent("AGENT.md")
        ].compactMap { $0 }
        if let agentURL = agentCandidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
           let content = try? String(contentsOf: agentURL, encoding: .utf8) {
            let excerpt = extractAgentAnswerRules(from: content)
            if !excerpt.isEmpty { parts.append(excerpt) }
        }
        return parts.joined(separator: "\n\n")
    }

    static func extractAgentAnswerRules(from content: String) -> String {
        let markers = ["## 双层答案规范", "## 单答案规范", "## 初次建库"]
        var sections: [String] = []
        for marker in markers {
            guard let start = content.range(of: marker) else { continue }
            let tail = content[start.lowerBound...]
            let nextHeader = tail.dropFirst(marker.count).range(of: "\n## ")
            let slice = nextHeader.map { String(tail[..<$0.lowerBound]) } ?? String(tail)
            sections.append(slice.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if sections.isEmpty {
            return String(content.prefix(2500))
        }
        return String(sections.joined(separator: "\n\n").prefix(3200))
    }

    static func extractKeywords(from text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard token.count >= 2 else { return }
            let key = token.lowercased()
            if seen.insert(key).inserted { result.append(token) }
        }

        // 1. Extract ASCII technical identifiers (e.g. Redis, Kafka, MVCC, ThreadLocal, Outbox).
        if let asciiRegex = try? NSRegularExpression(pattern: #"[A-Za-z][A-Za-z0-9_+#.-]{1,30}"#) {
            let ns = text as NSString
            for match in asciiRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                add(ns.substring(with: match.range))
            }
        }

        // 2. Split Chinese runs on stop-words/punctuation and emit 2-4 char chunks for matching.
        let stopSet = CharacterSet(charactersIn: "的是在了和与及或如何怎么为什么哪些有什么的区别对比原理实现机制场景下中？?！!，,。.:：、（）()[]【】/\\ \t\n\r")
        let runs = text.components(separatedBy: stopSet).filter { !$0.isEmpty }
        for run in runs {
            let scalars = Array(run)
            let isCJK = scalars.contains { $0 >= "\u{4E00}" && $0 <= "\u{9FFF}" }
            guard isCJK else { continue }
            if scalars.count <= 6 {
                add(run)
            }
            if scalars.count > 2 {
                let limit = min(scalars.count - 1, 16)
                for i in 0..<limit {
                    add(String(scalars[i..<(i + 2)]))
                }
            }
        }
        return Array(result.prefix(24))
    }

    private static func entityStacks(_ record: InterviewRecord) -> String {
        let stacks = record.strings("stacks")
        let fallback = stacks.isEmpty ? record.strings("tech_stack") : stacks
        return fallback.joined(separator: "、")
    }

    private static func loadProjectContext(
        projectID: String,
        title: String,
        libraryRoot: URL?,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc]
    ) -> String {
        var chunks: [String] = []
        if let project = projects.first(where: { $0.text("id") == projectID }) {
            let name = project.text("name")
            let summary = project.text("summary")
            let stack = entityStacks(project)
            var meta = ["项目名称：\(name)"]
            if !stack.isEmpty { meta.append("技术栈：\(stack)") }
            if !summary.isEmpty { meta.append("简介：\(summary)") }
            chunks.append(meta.joined(separator: "\n"))
        }
        guard let root = libraryRoot else { return chunks.joined(separator: "\n\n") }
        let keywords = extractKeywords(from: title)
        let docs = projectDocs.filter { $0.projectID == projectID }
        for doc in docs.prefix(2) {
            guard let url = InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: root),
                  let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let paragraphs = content.components(separatedBy: "\n\n")
            let scored: [(score: Int, text: String)] = paragraphs.compactMap { p in
                let hits = keywords.reduce(0) { $0 + (p.localizedCaseInsensitiveContains($1) ? 1 : 0) }
                return hits > 0 ? (hits, p) : nil
            }.sorted { $0.score > $1.score }
            let snippet = scored.isEmpty
                ? String(content.prefix(4500))
                : String(scored.prefix(8).map(\.text).joined(separator: "\n\n").prefix(5000))
            chunks.append("【项目文档：\(doc.title)】\n\(snippet)")
        }
        return chunks.joined(separator: "\n\n")
    }

    private static func loadExperienceContext(
        experienceID: String,
        title: String,
        libraryRoot: URL?,
        experiences: [InterviewRecord],
        experienceDocs: [InterviewExperienceDoc]
    ) -> String {
        var chunks: [String] = []
        if let exp = experiences.first(where: { $0.text("id") == experienceID }) {
            let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
            var meta = ["[\(kind)] \(exp.text("name"))"]
            let role = [exp.text("company"), exp.text("team"), exp.text("role"), exp.text("period")].filter { !$0.isEmpty }.joined(separator: " · ")
            if !role.isEmpty { meta.append("背景：\(role)") }
            let stack = entityStacks(exp)
            if !stack.isEmpty { meta.append("技术栈：\(stack)") }
            if !exp.text("ownership").isEmpty { meta.append("职责边界：\(exp.text("ownership"))") }
            chunks.append(meta.joined(separator: "\n"))
        }
        guard let root = libraryRoot else { return chunks.joined(separator: "\n\n") }
        let keywords = extractKeywords(from: title)
        for doc in experienceDocs.filter({ $0.experienceID == experienceID }).prefix(2) {
            guard let url = InterviewExperienceDocs.resolvedSourceURL(for: doc, libraryRoot: root),
                  let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let paragraphs = content.components(separatedBy: "\n\n")
            let scored: [(score: Int, text: String)] = paragraphs.compactMap { p in
                let hits = keywords.reduce(0) { $0 + (p.localizedCaseInsensitiveContains($1) ? 1 : 0) }
                return hits > 0 ? (hits, p) : nil
            }.sorted { $0.score > $1.score }
            let snippet = scored.isEmpty ? String(content.prefix(4500)) : String(scored.prefix(8).map(\.text).joined(separator: "\n\n").prefix(5000))
            chunks.append("【实习/正职文档：\(doc.title)】\n\(snippet)")
        }
        return chunks.joined(separator: "\n\n")
    }

    static func loadRegisteredProjectsLinkageContext(
        title: String,
        topic: String,
        libraryRoot: URL?,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc]
    ) -> String {
        guard !projects.isEmpty else { return "" }
        let keywords = extractKeywords(from: "\(title) \(topic)")
        var chunks: [String] = []
        for project in projects.prefix(4) {
            let pid = project.text("id")
            let name = project.text("name")
            let stack = entityStacks(project)
            let summary = project.text("summary")
            var lines = ["项目：\(name)"]
            if !stack.isEmpty { lines.append("技术栈：\(stack)") }
            if !summary.isEmpty { lines.append("简介：\(summary)") }
            if let root = libraryRoot, !keywords.isEmpty {
                for doc in projectDocs.filter({ $0.projectID == pid }).prefix(2) {
                    guard let url = InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: root),
                          let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
                    let scored: [(score: Int, text: String)] = content
                        .components(separatedBy: "\n\n")
                        .compactMap { p in
                            let hits = keywords.reduce(0) { $0 + (p.localizedCaseInsensitiveContains($1) ? 1 : 0) }
                            return hits > 0 ? (hits, p) : nil
                        }
                        .sorted { $0.score > $1.score }
                    if !scored.isEmpty {
                        lines.append("【命中文档片段（\(doc.title)）】\n" + String(scored.prefix(3).map(\.text).joined(separator: "\n\n").prefix(1800)))
                    }
                }
            }
            chunks.append(lines.joined(separator: "\n"))
        }
        return String(chunks.joined(separator: "\n\n").prefix(4500))
    }

    private static func scoreQuestion(_ q: InterviewQuestion, keywords: [String]) -> Int {
        guard q.raw.text("status") != "deprecated", !keywords.isEmpty else { return 0 }
        let titleHay = ([q.title] + q.raw.strings("aliases")).joined(separator: " ")
        let fuHay = q.followups.map(\.question).joined(separator: " ")
        var score = 0
        for kw in keywords {
            let isAscii = kw.unicodeScalars.allSatisfy { $0.value < 128 }
            if titleHay.localizedCaseInsensitiveContains(kw) {
                score += isAscii ? 5 : 3
            } else if q.topic.localizedCaseInsensitiveContains(kw) {
                score += isAscii ? 3 : 2
            } else if fuHay.localizedCaseInsensitiveContains(kw) {
                score += isAscii ? 3 : 1
            }
        }
        return score
    }

    private static func formatQuestionSnippet(
        _ q: InterviewQuestion,
        keywords: [String],
        answerLimit: Int = 1100,
        maxFollowups: Int = 2
    ) -> String {
        var lines = ["[\(q.displayID) · \(q.section) · \(q.topic)] \(q.title)"]
        if q.isAlgorithm {
            if !q.algorithmMetaLabel.isEmpty { lines.append("算法元信息：\(q.algorithmMetaLabel)") }
            let notes = q.solutions.prefix(2).compactMap { s -> String? in
                let note = s.note.trimmingCharacters(in: .whitespacesAndNewlines)
                return note.isEmpty ? s.name : "\(s.name)：\(String(note.prefix(260)))"
            }
            if !notes.isEmpty { lines.append("已有解法思路：\(notes.joined(separator: "；"))") }
        } else {
            let ans = q.answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ans.isEmpty { lines.append(String(ans.prefix(answerLimit))) }
            if !q.followups.isEmpty && maxFollowups > 0 {
                var rankedFUs: [(score: Int, idx: Int, question: String, answer: String)] = []
                for (idx, f) in q.followups.enumerated() {
                    var hits = 0
                    for kw in keywords {
                        if f.question.localizedCaseInsensitiveContains(kw) || f.answer.localizedCaseInsensitiveContains(kw) {
                            hits += 1
                        }
                    }
                    rankedFUs.append((hits, idx, f.question, f.answer))
                }
                rankedFUs.sort { a, b in a.score == b.score ? a.idx < b.idx : a.score > b.score }
                for item in rankedFUs.prefix(maxFollowups) {
                    let fa = String(item.answer.trimmingCharacters(in: .whitespacesAndNewlines).prefix(260))
                    lines.append("追问：\(item.question) → \(fa)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    static func buildPersonalAnswerContext(
        rawQuestion: String,
        projectIDs: [String],
        experienceIDs: [String],
        linkedQuestionIDs: [String],
        questions: [InterviewQuestion],
        libraryRoot: URL?,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc],
        experiences: [InterviewRecord],
        experienceDocs: [InterviewExperienceDoc],
        resumes: [InterviewResume]
    ) -> PersonalAnswerContext {
        let keywords = extractKeywords(from: rawQuestion)
        let activeQuestions = questions.filter { $0.raw.text("status") != "deprecated" }
        let byID = Dictionary(activeQuestions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let linkedCards = linkedQuestionIDs.compactMap { byID[$0] }
        let linkedIDSet = Set(linkedCards.map(\.id))

        let projNameByID = Dictionary(projects.map { ($0.text("id"), $0.text("name")) }, uniquingKeysWith: { first, _ in first })
        let expNameByID = Dictionary(experiences.map { ($0.text("id"), $0.text("name")) }, uniquingKeysWith: { first, _ in first })
        let explicitProjects = projectIDs.compactMap { projNameByID[$0] }.filter { !$0.isEmpty }
        let explicitExperiences = experienceIDs.compactMap { expNameByID[$0] }.filter { !$0.isEmpty }

        // 1. Knowledge base (八股 / 算法) context: explicitly linked + top keyword-matched active 八股 cards.
        var knowledgeParts: [String] = []
        let linkedKnowledge = linkedCards.filter { !$0.isScopedEntity }
        for q in linkedKnowledge.prefix(4) {
            knowledgeParts.append("【已关联题卡】\n" + formatQuestionSnippet(q, keywords: keywords, answerLimit: 1100, maxFollowups: 2))
        }
        let extraKnowledgeLimit = max(0, 5 - linkedKnowledge.count)
        if extraKnowledgeLimit > 0 && !keywords.isEmpty {
            let extra = activeQuestions
                .filter { $0.section == "八股" && !linkedIDSet.contains($0.id) }
                .map { ($0, scoreQuestion($0, keywords: keywords)) }
                .filter { $0.1 >= 5 }
                .sorted { $0.1 > $1.1 }
                .prefix(min(2, extraKnowledgeLimit))
            for (q, _) in extra {
                knowledgeParts.append("【相关八股补充】\n" + formatQuestionSnippet(q, keywords: keywords, answerLimit: 800, maxFollowups: 1))
            }
        }

        // 2. Project / experience context: tagged entities + source-verified project cards + panoramic doc snippets.
        var projectParts: [String] = []
        if !projectIDs.isEmpty || !experienceIDs.isEmpty {
            let pidSet = Set(projectIDs)
            let eidSet = Set(experienceIDs)
            let linkedScoped = linkedCards.filter { ($0.section == "项目" && pidSet.contains($0.project)) || ($0.section == "实习/正职" && eidSet.contains($0.experience)) }
            for q in linkedScoped.prefix(4) {
                projectParts.append("【已关联项目/经历题卡（已核验实现）】\n" + formatQuestionSnippet(q, keywords: keywords, answerLimit: 1100, maxFollowups: 2))
            }
            let extraScoped = activeQuestions
                .filter { !linkedIDSet.contains($0.id) && (($0.section == "项目" && pidSet.contains($0.project)) || ($0.section == "实习/正职" && eidSet.contains($0.experience))) }
                .map { ($0, scoreQuestion($0, keywords: keywords)) }
                .filter { $0.1 >= 3 }
                .sorted { $0.1 > $1.1 }
                .prefix(2)
            for (q, _) in extraScoped {
                projectParts.append("【同项目高相关题卡】\n" + formatQuestionSnippet(q, keywords: keywords, answerLimit: 800, maxFollowups: 1))
            }
            for pid in projectIDs.prefix(3) {
                let ctx = loadProjectContext(projectID: pid, title: rawQuestion, libraryRoot: libraryRoot, projects: projects, projectDocs: projectDocs)
                if !ctx.isEmpty { projectParts.append(String(ctx.prefix(1800))) }
            }
            for eid in experienceIDs.prefix(3) {
                let ctx = loadExperienceContext(experienceID: eid, title: rawQuestion, libraryRoot: libraryRoot, experiences: experiences, experienceDocs: experienceDocs)
                if !ctx.isEmpty { projectParts.append(String(ctx.prefix(1800))) }
            }
        } else {
            let overview = loadRegisteredProjectsLinkageContext(title: rawQuestion, topic: "", libraryRoot: libraryRoot, projects: projects, projectDocs: projectDocs)
            if !overview.isEmpty { projectParts.append("【已登记项目概况与命中片段（仅真实相关时自然结合，无关绝不硬凑）】\n" + String(overview.prefix(2600))) }
            if !keywords.isEmpty {
                let matchedScoped = activeQuestions
                    .filter { $0.isScopedEntity && !linkedIDSet.contains($0.id) }
                    .map { ($0, scoreQuestion($0, keywords: keywords)) }
                    .filter { $0.1 >= 6 }
                    .sorted { $0.1 > $1.1 }
                    .prefix(2)
                for (q, _) in matchedScoped {
                    projectParts.append("【可能相关的已登记项目实战落点（仅确有直接关联时顺带佐证）】\n" + formatQuestionSnippet(q, keywords: keywords, answerLimit: 750, maxFollowups: 1))
                }
            }
            if !experiences.isEmpty {
                let expSummary = experiences.prefix(3).map { exp -> String in
                    let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                    let role = [exp.text("company"), exp.text("role"), exp.text("period")].filter { !$0.isEmpty }.joined(separator: " · ")
                    let stack = entityStacks(exp)
                    return "[\(kind)] \(exp.text("name"))" + (role.isEmpty ? "" : "（\(role)）") + (stack.isEmpty ? "" : "｜技术栈：\(stack)")
                }.joined(separator: "\n")
                projectParts.append("【已登记经历】\n\(expSummary)")
            }
        }

        // 3. Resume context (kept compact so it never crowds out knowledge/project facts).
        var resumeContext = ""
        if let root = libraryRoot {
            for resume in resumes {
                guard let url = InterviewResumes.resolvedFileURL(for: resume, libraryRoot: root),
                      let extracted = ExternalAIInterviewPrompt.extractResumeText(from: url, fileExtension: resume.fileExtension, maxCharacters: 2200) else {
                    continue
                }
                resumeContext = "【个人简历（\(resume.title)）】\n\(extracted.text)"
                break
            }
        }

        return PersonalAnswerContext(
            explicitProjects: explicitProjects,
            explicitExperiences: explicitExperiences,
            knowledgeContext: String(knowledgeParts.joined(separator: "\n\n").prefix(4800)),
            projectContext: String(projectParts.joined(separator: "\n\n").prefix(4800)),
            resumeContext: resumeContext
        )
    }
}
