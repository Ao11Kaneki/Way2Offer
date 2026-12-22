import Foundation

struct InterviewGeneratedAnswer: Decodable, Sendable {
    var answer: String
    var aliases: [String]?
    var followup1: String?
    var followupAnswer1: String?
    var followup2: String?
    var followupAnswer2: String?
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
        projects: [InterviewRecord]
    ) -> String {
        let rootPath = libraryRoot?.path ?? "~/Library/Application Support/Way2Offer/InterviewLibrary"
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let projectName = projects.first(where: { $0.text("id") == draft.project })?.text("name") ?? draft.project
        let targetDesc = draft.section == "项目"
            ? "项目题（所属项目：\(projectName)，主题：\(draft.topic)）"
            : "\(draft.section)题（主题：\(draft.topic)）"
        let projectLinkageLine = (draft.section != "项目" && !projects.isEmpty)
            ? "\n- 项目联动：若该八股考点命中已登记项目（\(projects.map { $0.text("name") }.joined(separator: "、"))）的真实源码或文档落点，请在答案末尾按 AGENT.md 追加 2–4 句「**项目实战联动（<项目名>）**」，未命中则不强行添加。"
            : ""
        return """
        在 Way2Offer 资料库目录「\(rootPath)」内，自动使用内置 way2offer-import Skill 为以下新建题目编写高质量单答案并入库（或输出 Markdown 答案供我粘贴）：

        先读取 .agents/skills/way2offer-import/SKILL.md 与 AGENT.md 的单答案写作规范（开篇一句话说人话直给痛点与核心思路，按题量弹性控篇幅——单点小题 250–450 字、综合大题 600–950 字，拒绝压缩电报体也防啰嗦铺垫；分点限 1–2 句，抽象概念配极简小例子并讲清高频“为什么”，代码符号用反引号，末尾加 1 句「**避坑**」或「**注意**」；项目题附至少两条有源码依据的追问与回答，八股题按需支持无上限追问）。

        - 题干：\(title.isEmpty ? "（请补充题干）" : title)
        - 分类：\(targetDesc)\(projectLinkageLine)
        """
    }

    static func generatePersonalAnswer(
        rawQuestion: String,
        existingDraft: String,
        company: String,
        role: String,
        round: String,
        projectIDs: [String],
        experienceIDs: [String],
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
        let context = loadPersonalBackgroundContext(
            rawQuestion: question,
            projectIDs: projectIDs,
            experienceIDs: experienceIDs,
            libraryRoot: libraryRoot,
            projects: projects,
            projectDocs: projectDocs,
            experiences: experiences,
            experienceDocs: experienceDocs,
            resumes: resumes
        )
        let system = """
        你是面试复盘教练，帮助候选人为「个人真实面经」中尚未入库的问题（如自我介绍、项目动机、行为面、或未收录的技术/业务题）撰写一份可直接对面试官开口回答的第一人称口述版参考回答。
        严格规则：
        1. 严格采用「面试现场第一人称口述直答风」：紧扣面试官原问直接开口作答，先 1-2 句亮明核心观点，再用 2-3 个自然连贯的口语短段讲清经过、原因与权衡（一般 200-450 字），上场就能顺畅说出来；严禁写成「一、二、三」模板大纲或生硬的 `- **关键词**：` 文档清单体；
        2. 涉及个人经历、项目动机、技术栈或指标时，**必须严格忠于提供的 background_context（个人简历、已登记项目与经历）**，绝不编造不存在的公司、数字或架构；若上下文缺失某项事实，用 `[补充：...]` 留出占位方便用户手改；
        3. 若用户提供了 existing_draft，优先在其基础上润色成更自然的口述表达，保留用户原意；
        4. 直接输出干净 Markdown 正文（不要输出 JSON、不要包裹外层代码块）。
        """
        var payloadObj: [String: String] = ["question": question]
        let meta = [company, role, round].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
        if !meta.isEmpty { payloadObj["interview_context"] = meta }
        if !existingDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payloadObj["existing_draft"] = existingDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !context.isEmpty { payloadObj["background_context"] = context }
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
        company: String,
        role: String,
        round: String,
        libraryRoot: URL?
    ) -> String {
        let rootPath = libraryRoot?.path ?? "~/Library/Application Support/Way2Offer/InterviewLibrary"
        let meta = [company, role, round].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
        return """
        请结合我在 Way2Offer 资料库「\(rootPath)」里已登记的个人简历（`个人简历/`）、项目文档（`项目文档/`）与 `data/bank.json` 中的项目/经历信息，帮我为下面这道真实面试问题写一份第一人称口述直答版参考回答（200-450 字，用 2-3 个自然连贯的口语短段直接回答面试官问题，忌「一、二、三」模板大纲和生硬清单体；严禁编造经历，缺事实处用 `[补充：...]` 标出）：

        - 面试场次：\(meta.isEmpty ? "个人面经" : meta)
        - 面试官原问：\(rawQuestion)
        """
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
              这是八股/场景题：聚焦高频面试必答主线、核心机制与工程取舍，追问字段可选（无上限，通常留空，仅在有密切相关但主答案未直接覆盖的延伸追问时补充）。如果提供的 project_context 中某个已登记项目确实真实落地了该考点，请在末尾追加 2–4 句「**项目实战联动（<项目名>）**：...」（写清场景、真实配置/选型与兜底）；若 project_context 中没有该技术点的真实依据，严禁硬凑或编造，直接输出干净通用答案即可。
              """
        } else {
            projectExtra = "这是八股/场景题：聚焦高频面试必答主线、核心机制与工程取舍，追问字段可选（无上限，通常留空，仅在有密切相关但主答案未直接覆盖的延伸追问时补充）。"
        }

        return """
        你是 Way2Offer 题库内置编写专家，必须严格遵循下方 Way2Offer 内置 Skill（way2offer-import）与 AGENT.md 的「单答案规范」生成通俗好懂、篇幅克制、上场能顺畅讲清的答案：
        1. 第一段（1-2 句）直接用大白话说清“解决什么痛点 + 核心思路是什么”，去掉套话，适合面试开场定调；
        2. 主体按题量弹性展开（单点小题 250-450 字；综合大题或底层机制题 600-950 字，命中项目联动可放宽至约 1100 字）：综合大题用 `**一、...**` / `**二、...**` 拆成 2-3 个紧凑小块，并列用 `- **关键词**：说明`，流程用 `1. **阶段名**：说明`，每条分点限 1-2 句；既禁止压成电报体，也防过渡废话；抽象机制配一句大白话或一行极简小例子，主动讲清高频“为什么”，涉及语言、运行时或框架版本特性严格核准边界；关键术语加粗 `**...**`，代码/类/命令用反引号 `` `...` ``（中文引号与括号放 `**` 外，行内代码一般不套 `**`，防 CommonMark 渲染露出裸星号）；
        3. 结尾用 1 句「**避坑**：...」或「**注意**：...」收口，直指高频误区或生产取舍；
        4. \(projectExtra)

        只返回严格 JSON（不要附加解释文字）：
        {"answer":"Markdown单答案","aliases":["常见等价问法1","常见等价问法2"],"followup1":"","followupAnswer1":"","followup2":"","followupAnswer2":""}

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
        let markers = ["## 单答案规范", "## 初次建库"]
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
            let stack = project.strings("tech_stack").joined(separator: "、")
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
            let stack = exp.strings("tech_stack").joined(separator: "、")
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
            let stack = project.strings("tech_stack").joined(separator: "、")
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

    private static func loadPersonalBackgroundContext(
        rawQuestion: String,
        projectIDs: [String],
        experienceIDs: [String],
        libraryRoot: URL?,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc],
        experiences: [InterviewRecord],
        experienceDocs: [InterviewExperienceDoc],
        resumes: [InterviewResume]
    ) -> String {
        var sections: [String] = []
        if let root = libraryRoot {
            for resume in resumes {
                guard let url = InterviewResumes.resolvedFileURL(for: resume, libraryRoot: root),
                      let extracted = ExternalAIInterviewPrompt.extractResumeText(from: url, fileExtension: resume.fileExtension, maxCharacters: 4500) else {
                    continue
                }
                sections.append("【个人简历（\(resume.title)）】\n\(extracted.text)")
                break
            }
        }
        if !projectIDs.isEmpty {
            for pid in projectIDs.prefix(3) {
                let ctx = loadProjectContext(projectID: pid, title: rawQuestion, libraryRoot: libraryRoot, projects: projects, projectDocs: projectDocs)
                if !ctx.isEmpty { sections.append(ctx) }
            }
        } else {
            let overview = loadRegisteredProjectsLinkageContext(title: rawQuestion, topic: "", libraryRoot: libraryRoot, projects: projects, projectDocs: projectDocs)
            if !overview.isEmpty { sections.append(overview) }
        }
        if !experienceIDs.isEmpty {
            for eid in experienceIDs.prefix(3) {
                let ctx = loadExperienceContext(experienceID: eid, title: rawQuestion, libraryRoot: libraryRoot, experiences: experiences, experienceDocs: experienceDocs)
                if !ctx.isEmpty { sections.append(ctx) }
            }
        } else if !experiences.isEmpty {
            let expSummary = experiences.prefix(3).map { exp -> String in
                let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                let role = [exp.text("company"), exp.text("role"), exp.text("period")].filter { !$0.isEmpty }.joined(separator: " · ")
                let stack = exp.strings("tech_stack").joined(separator: "、")
                return "[\(kind)] \(exp.text("name"))" + (role.isEmpty ? "" : "（\(role)）") + (stack.isEmpty ? "" : "｜技术栈：\(stack)")
            }.joined(separator: "\n")
            sections.append("【已登记经历】\n\(expSummary)")
        }
        return String(sections.joined(separator: "\n\n").prefix(9000))
    }
}
