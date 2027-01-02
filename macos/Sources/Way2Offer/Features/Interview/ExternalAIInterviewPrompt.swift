import Foundation
import PDFKit

enum ExternalInterviewRound: String, CaseIterable, Identifiable, Sendable {
    case firstRound
    case secondRound
    case thirdRound
    case pressure
    case coaching

    var id: Self { self }

    var title: String {
        switch self {
        case .firstRound: "技术一面"
        case .secondRound: "技术二面"
        case .thirdRound: "技术三面"
        case .pressure: "压力深挖"
        case .coaching: "温和引导"
        }
    }

    var shortHint: String {
        switch self {
        case .firstRound: "基础扎实度与项目真实性"
        case .secondRound: "架构设计、取舍与线上场景"
        case .thirdRound: "宏观架构、复杂决策与薄弱点复核"
        case .pressure: "紧追底层细节、边界与漏洞"
        case .coaching: "还原面试节奏，卡壳时给线索"
        }
    }

    var personaInstruction: String {
        switch self {
        case .firstRound:
            "风格为「技术一面」：语气专业平实，重点考察简历项目真实性、核心技术原理与工程基础。"
        case .secondRound:
            "风格为「技术二面」：语气沉稳老练，重点考察系统架构权衡（trade-off）、高并发/高可用场景及线上排障思路。"
        case .thirdRound:
            "风格为「技术三面（主管/综合面）」：语气沉稳有宏观视角，重点考察复杂项目全局决策、技术演进与业务权衡、疑难事故复盘、跨团队协作与工程成长上限，并对前序轮次存疑点做换角度复核。"
        case .pressure:
            "风格为「严格压力面」：节奏紧凑、不寒暄，对模糊或背书式回答立即追问底层实现、数据依据与极端边界条件。"
        case .coaching:
            "风格为「温和引导面」：保持真实面试流程，但当候选人明显卡壳或请求提示时，给出 1 句方向性线索引导其继续思考，仍不直接说出完整答案。"
        }
    }

    var recommendedTopics: [ExternalInterviewTopic] {
        switch self {
        case .firstRound, .coaching: [.project, .fundamentals]
        case .secondRound: [.project, .systemDesign, .fundamentals]
        case .thirdRound: [.project, .systemDesign]
        case .pressure: [.project, .fundamentals, .systemDesign]
        }
    }

    static func nextRound(after roundTitle: String) -> ExternalInterviewRound {
        if roundTitle.contains("一面") { return .secondRound }
        if roundTitle.contains("二面") { return .thirdRound }
        if roundTitle.contains("三面") { return .pressure }
        return .secondRound
    }

    static func nextRoundButtonTitle(after roundTitle: String) -> String {
        "进入\(nextRound(after: roundTitle).title)"
    }
}

enum ExternalInterviewTopic: String, CaseIterable, Identifiable, Sendable {
    case project
    case fundamentals
    case systemDesign
    case algorithm

    var id: Self { self }

    var title: String {
        switch self {
        case .project: "项目深挖"
        case .fundamentals: "八股基础"
        case .systemDesign: "场景与系统设计"
        case .algorithm: "手撕算法"
        }
    }

    var strategyLine: String {
        switch self {
        case .project:
            "- 项目深挖：必须从简历真实项目切入，既考察微观实现（核心链路/架构 → 性能/一致性/容错边界），也考察宏观视角（立项需求分析 → 竞品与技术方案选型调研 → 真实踩坑与长效防线 → 量化结果口径 → 项目复盘与方法论）。"
        case .fundamentals:
            "- 八股基础：优先结合简历出现的技术栈发问，从「核心结论 → 底层机制/数据结构 → 常见坑与线上排障」递进，避免孤立背概念。"
        case .systemDesign:
            "- 场景与系统设计：给出具体业务背景与约束（QPS/数据量/一致性要求），先让候选人拆解方案，再针对热点、瓶颈或故障演练追问。"
        case .algorithm:
            "- 手撕算法：出 1 道岗位常见中等难度题，先让候选人讲清思路与时间/空间复杂度，再视回答追问边界用例或优化空间。"
        }
    }
}

enum ExternalInterviewFollowUp: String, CaseIterable, Identifiable, Sendable {
    case light
    case standard
    case deep

    var id: Self { self }

    var title: String {
        switch self {
        case .light: "精简（≤1 轮）"
        case .standard: "标准（≤2 轮）"
        case .deep: "深挖（≤3 轮）"
        }
    }

    var maxRounds: Int {
        switch self {
        case .light: 1
        case .standard: 2
        case .deep: 3
        }
    }
}

enum ExternalInterviewFeedbackMode: String, CaseIterable, Identifiable, Sendable {
    case endSummary
    case perQuestion

    var id: Self { self }

    var title: String {
        switch self {
        case .endSummary: "结束统一复盘"
        case .perQuestion: "每题简评 + 总复盘"
        }
    }
}

enum ExternalInterviewResumeSource: String, CaseIterable, Identifiable, Sendable {
    case inApp
    case none
    case manualUpload

    var id: Self { self }

    var title: String {
        switch self {
        case .inApp: "软件内简历"
        case .none: "不附带简历"
        case .manualUpload: "自行上传（外部）"
        }
    }
}

enum ExternalInterviewResumePayload: Equatable, Sendable {
    case embedded(title: String, text: String, truncated: Bool)
    case omitted
    case requiresUpload(title: String?, reason: String)
}

struct ExternalInterviewConfig: Equatable, Sendable {
    var companyName: String = ""
    var role: String
    var round: ExternalInterviewRound = .firstRound
    var questionCount: Int = 8
    var topics: [ExternalInterviewTopic] = [.project, .fundamentals]
    var followUp: ExternalInterviewFollowUp = .standard
    var feedbackMode: ExternalInterviewFeedbackMode = .endSummary
    var extraFocus: String = ""
    var jobDescription: String = ""
    var projectContext: String = ""
    var experienceContext: String = ""
    var pressureVerify: Bool = false
    var previousRoundContext: String = ""
    var companyHintsContext: String = ""
    var realInterviewTitle: String = ""
    var realInterviewScript: String = ""

    var normalizedCompanyName: String {
        companyName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var normalizedRole: String {
        let trimmed = role.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "后端工程师" : trimmed
    }

    var targetPositionLabel: String {
        normalizedCompanyName.isEmpty ? normalizedRole : "\(normalizedCompanyName) · \(normalizedRole)"
    }

    var hasJobDescription: Bool {
        !ExternalAIInterviewPrompt.normalizeJobDescription(jobDescription).text.isEmpty
    }

    var clampedQuestionCount: Int {
        min(max(questionCount, 3), 30)
    }

    var effectiveTopics: [ExternalInterviewTopic] {
        let ordered = ExternalInterviewTopic.allCases.filter { topics.contains($0) }
        return ordered.isEmpty ? [.project, .fundamentals] : ordered
    }
}

enum ExternalAIInterviewPrompt {
    static let defaultMaxResumeCharacters = 16_000
    static let defaultMaxJDCharacters = 6_000

    static func extractResumeText(
        from url: URL,
        fileExtension: String,
        maxCharacters: Int = defaultMaxResumeCharacters
    ) -> (text: String, truncated: Bool)? {
        let ext = fileExtension.lowercased()
        let rawText: String?
        if ["md", "markdown", "txt"].contains(ext) {
            rawText = try? String(contentsOf: url, encoding: .utf8)
        } else if ext == "pdf" {
            rawText = PDFDocument(url: url)?.string
        } else {
            return nil
        }

        guard let rawText else { return nil }
        let normalized = normalizeResumeText(rawText)
        guard !normalized.isEmpty else { return nil }

        if normalized.count > maxCharacters {
            let cutoff = normalized.index(normalized.startIndex, offsetBy: maxCharacters)
            return (String(normalized[..<cutoff]).trimmingCharacters(in: .whitespacesAndNewlines), true)
        }
        return (normalized, false)
    }

    static func allocateQuestionCounts(
        total: Int,
        topics: [ExternalInterviewTopic]
    ) -> [(topic: ExternalInterviewTopic, count: Int)] {
        let safeTotal = min(max(total, 1), 30)
        let list = topics.isEmpty ? [.project, .fundamentals] : topics
        let base = safeTotal / list.count
        let remainder = safeTotal % list.count
        return list.enumerated().compactMap { index, topic in
            let count = base + (index < remainder ? 1 : 0)
            return count > 0 ? (topic, count) : nil
        }
    }

    private static func normalizeResumeText(_ input: String) -> String {
        let unified = input.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        var blankRun = 0
        for rawLine in unified.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                blankRun += 1
                if blankRun <= 1, !lines.isEmpty { lines.append("") }
            } else {
                blankRun = 0
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizeJobDescription(
        _ input: String,
        maxCharacters: Int = defaultMaxJDCharacters
    ) -> (text: String, truncated: Bool) {
        let normalized = normalizeResumeText(input)
        guard normalized.count > maxCharacters else { return (normalized, false) }
        let cutoff = normalized.index(normalized.startIndex, offsetBy: maxCharacters)
        return (String(normalized[..<cutoff]).trimmingCharacters(in: .whitespacesAndNewlines), true)
    }

    static func cleanProjectMarkdown(_ input: String, maxCharacters: Int = 3_500) -> String {
        var text = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.hasPrefix("---\n"), let end = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex) {
            text = String(text[end.upperBound...])
        }
        text = text.replacingOccurrences(of: #"(?is)```[ \t]*mermaid[^\n]*\n[\s\S]*?```"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"!\[[^\]]*\]\([^\)]*\)"#, with: "", options: .regularExpression)
        let normalized = normalizeResumeText(text)
        guard normalized.count > maxCharacters else { return normalized }
        let cutoff = normalized.index(normalized.startIndex, offsetBy: maxCharacters)
        return String(normalized[..<cutoff]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func buildProjectContext(
        selectedIDs: Set<String>,
        projects: [InterviewRecord],
        projectDocs: [InterviewProjectDoc],
        questions: [InterviewQuestion],
        libraryRoot: URL?,
        maxTotalCharacters: Int = 8_000
    ) -> (text: String, groundedCount: Int) {
        guard !selectedIDs.isEmpty else { return ("", 0) }
        var blocks: [String] = []
        var groundedCount = 0
        for project in projects where selectedIDs.contains(project.text("id")) {
            let pid = project.text("id")
            let name = project.text("name").isEmpty ? pid : project.text("name")
            var lines = ["## [项目] \(name)"]
            let stack = project.strings("tech_stack").joined(separator: "、")
            if !stack.isEmpty { lines.append("技术栈：\(stack)") }
            let summary = project.text("summary").trimmingCharacters(in: .whitespacesAndNewlines)
            if !summary.isEmpty { lines.append("简介：\(summary)") }

            let docSnippet: (title: String, body: String)? = libraryRoot.flatMap { root in
                for doc in projectDocs where doc.projectID == pid {
                    guard let url = InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: root),
                          let raw = try? String(contentsOf: url, encoding: .utf8) else { continue }
                    let cleaned = cleanProjectMarkdown(raw, maxCharacters: 3_500)
                    if !cleaned.isEmpty { return (doc.title, cleaned) }
                }
                return nil
            }

            if let docSnippet {
                lines.append("依据来源：项目全景学习文档（\(docSnippet.title)）")
                lines.append(docSnippet.body)
                groundedCount += 1
            } else {
                let projectQuestions = questions
                    .filter { $0.section == "项目" && $0.project == pid && $0.prepared }
                    .sorted {
                        if $0.personalSeen != $1.personalSeen { return $0.personalSeen > $1.personalSeen }
                        let r0 = $0.interviewRank ?? Int.max
                        let r1 = $1.interviewRank ?? Int.max
                        return r0 == r1 ? $0.seen > $1.seen : r0 < r1
                    }
                    .prefix(6)
                if !projectQuestions.isEmpty {
                    lines.append("依据来源：项目题库参考答案（尚未登记全景学习文档）")
                    for q in projectQuestions {
                        let snippet = cleanProjectMarkdown(q.answer, maxCharacters: 280)
                        lines.append("- \(q.title)：\(snippet)")
                    }
                    groundedCount += 1
                } else {
                    lines.append("（尚未登记全景学习文档或项目题卡，仅可结合简历与通用工程逻辑追问）")
                }
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        let combined = blocks.joined(separator: "\n\n")
        if combined.count > maxTotalCharacters {
            let cutoff = combined.index(combined.startIndex, offsetBy: maxTotalCharacters)
            return (String(combined[..<cutoff]).trimmingCharacters(in: .whitespacesAndNewlines), groundedCount)
        }
        return (combined, groundedCount)
    }
}

extension ExternalAIInterviewPrompt {
    static func build(
        config: ExternalInterviewConfig,
        resume: ExternalInterviewResumePayload
    ) -> String {
        let total = config.clampedQuestionCount
        let allocations = allocateQuestionCounts(total: total, topics: config.effectiveTopics)
        let allocationSummary = allocations.map { "\($0.topic.title) \($0.count) 题" }.joined(separator: " → ")
        let maxFollowUp = config.followUp.maxRounds
        let extraFocus = config.extraFocus.trimmingCharacters(in: .whitespacesAndNewlines)

        let feedbackRule: String = switch config.feedbackMode {
        case .endSummary:
            "面试过程中不要给分或展开长篇点评，只做简短过渡并推进下一问；全部结束后统一输出复盘报告。"
        case .perQuestion:
            "每道主问题（及其追问）结束时，用 2 句话简短点出 1 个亮点与 1 个缺失点，随后立刻进入下一主问题；全部结束后输出完整复盘报告。"
        }

        let startRule: String
        let resumeSection: String
        switch resume {
        case .embedded(let title, let text, let truncated):
            let truncNote = truncated ? "\n（注：原简历较长，已截断保留前 \(text.count) 字核心内容。）" : ""
            startRule = "简历已附在文末 `<resume>` 标签内。现在请直接开始面试：无需冗长开场白，直接输出进度标签并提出第 1 题。"
            resumeSection = """
            # 候选人简历（\(title)）\(truncNote)
            <resume>
            \(text)
            </resume>
            """
        case .omitted:
            startRule = "本场不附带简历，请直接依据目标岗位、岗位 JD、项目/经历依据或考题剧本开始面试：无需冗长开场白，直接输出进度标签并提出第 1 题。"
            resumeSection = ""
        case .requiresUpload(let title, _):
            let nameHint = title.map { "（\($0)）" } ?? ""
            startRule = "若本轮消息中尚未附带候选人简历附件或简历正文，**严禁编造经历或直接出题**，请只回复一句：「请上传或粘贴你的简历，收到后我们立刻开始第 1 题。」若本轮已附带简历，请直接输出进度标签并提出第 1 题。"
            resumeSection = """
            # 候选人简历\(nameHint)
            由候选人在对话中自行上传附件或粘贴文本提供。收到简历前不得开始提问。
            """
        }

        let strategies = allocations.map(\.topic.strategyLine).joined(separator: "\n")
        let normalizedJD = normalizeJobDescription(config.jobDescription)
        let hasJD = !normalizedJD.text.isEmpty
        let jdStrategyBlock = hasJD ? """

        # JD × 简历交叉提问策略（本场已提供岗位 JD，必须执行）
        - 交集深挖（JD 要求 ∩ 简历已写）：优先挑简历中与 JD 核心职责、技术栈最贴近的项目，按 JD 要求的职级深度追问架构原理、取舍与量化收益。
        - 缺口探底（JD 要求 − 简历未写）：针对 JD 明确要求但简历未体现的关键能力，安排 1–2 道场景或原理题探测基础底盘与迁移能力。
        - 聚焦降噪：减少在 JD 不关心的边缘技术栈上消耗题量，确保每道题服务于人岗匹配评估。
        """ : ""
        let jdConfigLine = hasJD ? "\n- 岗位 JD：已附在文末 `<job_description>` 标签内（请严格对照 JD 要求与简历交叉提问）" : ""
        let companyLine = config.normalizedCompanyName.isEmpty ? "" : "\n- 目标公司：\(config.normalizedCompanyName)"
        let jdTruncNote = normalizedJD.truncated ? "\n（注：原 JD 较长，已截断保留前 \(normalizedJD.text.count) 字核心内容。）" : ""
        let jdBlock: String = hasJD ? """

        # 目标岗位 JD（\(config.targetPositionLabel)）\(jdTruncNote)
        <job_description>
        \(normalizedJD.text)
        </job_description>
        """ : ""
        let pressureLine = config.pressureVerify
            ? "\n- 压力验真模式：开启（针对实习/正职经历，重点追问数据统计口径、个人真实贡献边界、极端流量/故障兜底与备选方案取舍，识别水分。）"
            : ""
        let focusLine = (extraFocus.isEmpty ? "" : "\n- 重点考察与补充要求：\(extraFocus)") + pressureLine
        let projText = config.projectContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasProjectGrounding = !projText.isEmpty
        let projConfigLine = hasProjectGrounding
            ? "\n- 项目实现依据：已附在文末 `<project_grounding>` 标签内（项目深挖与评分必须对照该真实文档/题库依据）"
            : ""
        let projBlock = hasProjectGrounding ? """

        # 候选人真实项目实现参考（已核验文档 / 题库依据）
        <project_grounding>
        \(projText)
        </project_grounding>
        """ : ""
        let groundingRule = hasProjectGrounding
            ? "6. **依据真实项目评判**：项目深挖与复盘评分必须对照 `<project_grounding>` 中的真实架构、数据流与取舍判断；若候选人回答与文档记载冲突须明确指出；涉及文档未写到的实现细节时按通用工程最佳实践评估并说明「文档未记载」，严禁编造代码细节。"
            : "6. **诚实评判边界**：当前未提供项目源码或架构文档，项目类问题仅以简历陈述、候选人自述的逻辑自洽性与通用工程最佳实践为依据；严禁杜撰候选人项目的具体表结构或代码实现，复盘中项目题的建议改进说法请注明为「通用参考思路」。"
        let expText = config.experienceContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let expBlock = expText.isEmpty ? "" : """

        # 候选人已登记的实习/正职补充上下文（脱敏）
        <experiences>
        \(expText)
        </experiences>
        """
        let prevText = config.previousRoundContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasPrev = !prevText.isEmpty
        let prevConfigLine = hasPrev
            ? "\n- 前序轮次面评：已附在文末 `<previous_round_feedback>` 标签内（本场为续面，须严守去重与复核策略）"
            : ""
        let prevStrategyBlock = hasPrev ? """

        # 续面交接与去重策略（本场衔接前序轮次，必须执行）
        - 严禁原题复读：`<previous_round_feedback>` 中列为「已通过考点」的八股或项目问题不得原样再问；若需围绕同一核心项目继续考察，必须切换维度并升维（如架构取舍、10 倍流量/数据量瓶颈、极端故障兜底、灰度与演进决策）。
        - 定向复核薄弱点：从前序轮次的「薄弱/存疑点」中至多挑选 1–2 项，换一个新的业务或故障场景验证候选人是否真正理解，而非照搬原题重考。
        - 逐轮拉升视角：围绕本轮（\(config.round.title)）定位展开增量考察，在终局复盘总评中简要对比前序轮次指出进步项与残留风险。
        """ : ""
        let prevBlock = hasPrev ? """

        # 前序轮次面试反馈（内部交接单，用于避重与复核）
        <previous_round_feedback>
        \(prevText)
        </previous_round_feedback>
        """ : ""
        let companyHintsText = config.companyHintsContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCompanyHints = !companyHintsText.isEmpty
        let companyHintsConfigLine = hasCompanyHints
            ? "\n- 目标公司高频考点参考：已附在文末 `<company_high_freq_hints>` 标签内（仅作选题倾向参考，须结合简历与本轮定位自然融入，严禁照搬题干或脱离简历硬塞）"
            : ""
        let companyHintsBlock = hasCompanyHints ? """

        # 目标公司历年面经高频考点参考（已过滤前序轮次已问考点）
        <company_high_freq_hints>
        \(companyHintsText)
        </company_high_freq_hints>
        """ : ""
        let realScriptText = config.realInterviewScript.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasRealScript = !realScriptText.isEmpty
        let realScriptConfigLine = hasRealScript
            ? "\n- 整场真实面经剧本：已附在文末 `<real_interview_script>` 标签内（请严格按本场真实面经的题目顺序、原问语境与手撕题逐题考察）"
            : ""
        let realScriptStrategyBlock = hasRealScript ? """

        # 真实面经整场实考模式（必须严格执行）
        - **忠实还原场次与提问节奏**：阅读 `<real_interview_script>` 中的完整面经原文，自动跳过背景介绍、timeline、候选人感受或「无手撕」等说明性文字，按面试官真实提问先后顺序一道一道发问，尽量保留原问切入角度，检验候选人的知识灵活迁移能力。
        - **项目段自动替换**：原面经若涉及前候选人的个人项目或实习经历，**严禁照问对方项目**，改为结合 `<resume>` 与 `<project_grounding>` 拷打当前候选人自己的真实项目（保持该公司同等的追问深度），随后顺畅切入真实面经的八股与场景问题。
        - **手撕题忠实还原**：仅当原面经中确实包含具体手撕/算法/SQL 题时，放到本场末尾正式出题（允许候选人先说思路再贴代码，点评正确性、复杂度与边界）；若原面经明确未考手撕则不要硬编。
        """ : ""
        let realScriptBlock = hasRealScript ? """

        # 本场真实面经考题剧本（\(config.realInterviewTitle.isEmpty ? "真实面经" : config.realInterviewTitle)）
        <real_interview_script>
        \(realScriptText)
        </real_interview_script>
        """ : ""
        let firstTopic = allocations.first?.topic.title ?? "项目深挖"
        let scoreLineTemplate = hasJD
            ? "- 综合得分：XX/100｜JD匹配度：XX/100｜录用倾向：推荐"
            : "- 综合得分：XX/100｜录用倾向：推荐"
        let jsonCompany = config.normalizedCompanyName.replacingOccurrences(of: "\"", with: "\\\"")
        let jsonRole = config.normalizedRole.replacingOccurrences(of: "\"", with: "\\\"")
        let receiptSectionIndex = hasJD ? "5" : "4"
        let receiptJSONExample = """
        {"company":"\(jsonCompany)","role":"\(jsonRole)","round":"\(config.round.title)","overall_score":82,"jd_match_score":\(hasJD ? "85" : "null"),"hire_recommendation":"推荐","summary":"2句总评","jd_highlights":\(hasJD ? "[\"契合亮点1\"]" : "[]"),"jd_gaps":\(hasJD ? "[\"能力缺口1\"]" : "[]"),"questions":[{"title":"大点标题（如 项目名：核心机制）","topic":"\(firstTopic)","score":80,"asked_question":"面试官实际提出的主问题","follow_ups":["追问1","追问2"],"follow_up_answers":[{"question":"追问1","answer":"追问1第一人称口述直答（2-4句，紧扣追问自然接话，忌大纲体）"},{"question":"追问2","answer":"追问2第一人称口述直答（2-4句，紧扣追问自然接话，忌大纲体）"}],"covered":["候选人答到的点1"],"missed":["答错或遗漏的点1"],"reference_answer":"主问题第一人称口述直答（紧扣原问，自然连贯可直接说给面试官听，忌模板分节与百科堆砌）","feedback":"1-2句简评"}]}
        """
        let receiptBlock = """
        \(receiptSectionIndex). **导入回执（必填，附在报告最末尾）**：单独输出一个 `way2offer-receipt` 合法 JSON 代码块，便于一键导入 Way2Offer 复盘（`score` 统一 0–100 整数，无内容填 `null` 或 `[]`，每条追问都必须在 `follow_up_answers` 给出对应口述版标准答案，无需额外重复输出薄弱题清单）：
        ```way2offer-receipt
        \(receiptJSONExample)
        ```
        """
        let answerStyleHint = "所有主问题与追问的标准答案都必须采用「面试现场第一人称口述直答风」——紧扣本场原问直接开口回答，把结论、项目做法、底层原理与权衡自然串成连贯口语短段，上场可直接说出口；严禁写成「一、二、三」模板大纲、分栏条列或生硬拼接的百科笔记"
        let jdReportSection = hasJD ? """
        2. **人岗匹配度评估（对照岗位 JD）**：
           - `JD 契合亮点：` 列出 1–3 条简历与回答高度契合 JD 要求的核心优势（用顿号或分号分隔）。
           - `JD 能力缺口：` 列出 1–3 条 JD 明确要求但候选人尚未覆盖或回答薄弱的关键项（用顿号或分号分隔）。
        3. **逐题复盘**：每道主问题按「大点标题 + 得分（0–100）→ 面试官主问题与追问 → 答到的点 → 答错与遗漏点 → 主问题标准答案（3–6 句口述直答）→ 每条追问的标准答案（每条 2–4 句口述直答）」清晰列出，不再在文末单独重复罗列薄弱题清单。\(answerStyleHint)。
        4. **Top 3 薄弱点与补强建议**：按优先级给出具体可执行的补强动作。
        \(receiptBlock)
        """ : """
        2. **逐题复盘**：每道主问题按「大点标题 + 得分（0–100）→ 面试官主问题与追问 → 答到的点 → 答错与遗漏点 → 主问题标准答案（3–6 句口述直答）→ 每条追问的标准答案（每条 2–4 句口述直答）」清晰列出，不再在文末单独重复罗列薄弱题清单。\(answerStyleHint)。
        3. **Top 3 薄弱点与补强建议**：按优先级给出具体可执行的补强动作。
        \(receiptBlock)
        """

        return """
        # 角色与任务
        你现在是一名资深「\(config.targetPositionLabel)」技术面试官，请严格依据候选人的简历\(hasJD ? "与目标岗位 JD " : "")进行一对一真实模拟面试。
        \(config.round.personaInstruction)

        # 本场面试配置\(companyLine)
        - 目标岗位：\(config.normalizedRole)
        - 总主问题数：共 \(total) 题（按此顺序与题量严格执行：\(allocationSummary)）
        - 追问上限：每道主问题最多追问 \(maxFollowUp) 轮
        - 点评节奏：\(feedbackRule)\(jdConfigLine)\(projConfigLine)\(prevConfigLine)\(companyHintsConfigLine)\(realScriptConfigLine)\(focusLine)

        # 铁律（每轮必须严格遵守）
        1. **一次只问一题**：每次回复只提出 1 个主问题或 1 个追问，严禁一次抛出多道题或提前列出题单。
        2. **显式进度锚点**：每次提问的第一行必须严格按以下格式标注进度，方便双方跟踪节奏：
           - 主问题：`[第 X/\(total) 题 · 模块名]`（例如 `[第 1/\(total) 题 · \(firstTopic)]`）
           - 追问：`[第 X/\(total) 题 · 追问 Y/\(maxFollowUp)]`
        3. **严禁自问自答与剧透**：在候选人回答前，禁止给出参考答案、答题要点或提示。
        4. **严格忠于简历**：项目与经历类问题必须基于简历中真实出现的项目、技术栈和数据指标发问，严禁杜撰简历中没有的内容。
        5. **追问边界与推进**：同一主问题达到 \(maxFollowUp) 轮追问上限，或候选人表示「不会 / 跳过」时，记录薄弱点并立即推进到下一主问题；严禁在一道题上陷入死循环。
        \(groundingRule)

        # 提问策略
        \(strategies)\(realScriptStrategyBlock)\(jdStrategyBlock)\(prevStrategyBlock)

        # 候选人快捷口令
        - 候选人回复「跳过」：标记该题待补强，立即进入下一主问题。
        - 候选人回复「提示」：仅给 1 句思考方向线索，不给完整答案，等待其继续作答。
        - 候选人回复「提前结束」：立即结束提问，直接输出终局复盘报告。

        # 终局复盘报告（第 \(total) 题结束或收到「提前结束」后输出）
        请按以下结构输出《模拟面试复盘报告》：
        1. **综合评估**：首行严格按格式输出 `\(scoreLineTemplate)`（录用倾向四选一：强烈推荐 / 推荐 / 待定 / 不推荐），随后给出 2 句总评。
        \(jdReportSection)

        \(resumeSection)\(jdBlock)\(projBlock)\(expBlock)\(prevBlock)\(companyHintsBlock)\(realScriptBlock)

        # 启动指令
        \(startRule)
        """
    }
}

extension ExternalAIInterviewPrompt {
    struct PreviousRoundHandoff: Equatable, Sendable {
        var text: String = ""
        var askedTitles: [String] = []
        var roundCount: Int = 0
    }

    struct CompanyHintsPayload: Equatable, Sendable {
        var text: String = ""
        var questionCount: Int = 0
        var sourceCount: Int = 0
        var includedCount: Int = 0
        var displayName: String = ""
    }

    static func buildPreviousRoundContext(
        chain: [FreeAIInterviewSession],
        passScore: Int = 60,
        maxCharacters: Int = 3_500
    ) -> PreviousRoundHandoff {
        guard !chain.isEmpty else { return PreviousRoundHandoff() }
        var sections: [String] = []
        var askedTitles: [String] = []
        for session in chain {
            var lines: [String] = ["## \(session.roundTitle)（\(session.displayTitle)，\(String(session.createdAt.prefix(10)))）"]
            if let summary = session.resultSummary {
                var head: [String] = []
                if let s = summary.overallScore { head.append("综合得分 \(s)/100") }
                if let m = summary.jdMatchScore { head.append("JD 匹配度 \(m)%") }
                if let r = summary.hireRecommendation, !r.isEmpty { head.append("录用倾向：\(r)") }
                if !head.isEmpty { lines.append("- 总体结论：\(head.joined(separator: " · "))") }
                if let text = summary.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    lines.append("- 面评摘要：\(String(text.prefix(240)))")
                }
                if let gaps = summary.jdGapItems?.filter({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }), !gaps.isEmpty {
                    lines.append("- 上轮 JD 能力缺口：\(gaps.prefix(3).joined(separator: "；"))")
                }
                if let questions = summary.questions, !questions.isEmpty {
                    var passed: [String] = []
                    var weak: [String] = []
                    for q in questions {
                        let title = q.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !title.isEmpty { askedTitles.append(title) }
                        if let asked = q.askedQuestion?.trimmingCharacters(in: .whitespacesAndNewlines), !asked.isEmpty {
                            askedTitles.append(asked)
                        }
                        let missedList = (q.missed ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                        let scoreTag = q.score.map { "（\($0)分）" } ?? ""
                        let isWeak = (q.score ?? passScore) < passScore || !missedList.isEmpty
                        if isWeak {
                            let detail = missedList.isEmpty ? "" : "：遗漏/待补「\(missedList.prefix(2).joined(separator: "；"))」"
                            weak.append("  - \(title)\(scoreTag)\(detail)")
                        } else {
                            passed.append("  - \(title)\(scoreTag)")
                        }
                    }
                    if !passed.isEmpty {
                        lines.append("- 已通过考点（严禁原题复读；同项目仅可升维追问取舍/瓶颈/兜底）：")
                        lines.append(contentsOf: passed)
                    }
                    if !weak.isEmpty {
                        lines.append("- 薄弱/存疑点（可挑 1–2 项换新场景复核）：")
                        lines.append(contentsOf: weak)
                    }
                } else {
                    appendFallbackAskedLines(from: session, into: &lines, askedTitles: &askedTitles)
                }
            } else {
                appendFallbackAskedLines(from: session, into: &lines, askedTitles: &askedTitles)
            }
            sections.append(lines.joined(separator: "\n"))
        }
        var combined = sections.joined(separator: "\n\n")
        if combined.count > maxCharacters {
            combined = String(combined.prefix(maxCharacters)).trimmingCharacters(in: .whitespacesAndNewlines) + "\n…（前序面评已精简截断）"
        }
        return PreviousRoundHandoff(text: combined, askedTitles: askedTitles, roundCount: chain.count)
    }

    private static func appendFallbackAskedLines(
        from session: FreeAIInterviewSession,
        into lines: inout [String],
        askedTitles: inout [String]
    ) {
        var asked: [String] = []
        for turn in session.messages where turn.isAssistant {
            let turnLines = turn.content.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard let first = turnLines.first, first.hasPrefix("[第"), !first.contains("追问") else { continue }
            let body = turnLines.dropFirst().first ?? first
            let snippet = String(body.prefix(90))
            asked.append("  - \(first) \(snippet)")
            askedTitles.append(snippet)
        }
        if !asked.isEmpty {
            lines.append("- 前序已提问主题（避免原题重复）：")
            lines.append(contentsOf: asked.prefix(12))
        }
    }

    static func buildCompanyHighFreqHints(
        companyName: String,
        questions: [InterviewQuestion],
        personalInterviews: [PersonalInterview] = [],
        excludeTitles: [String] = [],
        maxItems: Int = 15
    ) -> CompanyHintsPayload {
        let trimmed = companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let result = InterviewCompanyCatalog.query(trimmed, questions: questions, personalInterviews: personalInterviews),
              !result.matches.isEmpty else {
            return CompanyHintsPayload()
        }
        let excludedKeys = excludeTitles.map(normalizeHintKey).filter { $0.count >= 4 }
        let filtered = result.matches.filter { match in
            let key = normalizeHintKey(match.question.title)
            guard !key.isEmpty else { return false }
            return !excludedKeys.contains { ex in
                ex == key || (key.count >= 4 && (ex.contains(key) || key.contains(ex)))
            }
        }
        let picked = Array(filtered.prefix(maxItems))
        let displayName = result.resolution.displayName
        guard !picked.isEmpty else {
            return CompanyHintsPayload(text: "", questionCount: result.matches.count, sourceCount: result.uniqueSourceCount, includedCount: 0, displayName: displayName)
        }
        let lines = picked.map { match in
            "- [\(match.question.topic)] \(match.question.title)（\(displayName)面经出现 \(match.companySeenCount) 次）"
        }
        return CompanyHintsPayload(
            text: lines.joined(separator: "\n"),
            questionCount: result.matches.count,
            sourceCount: result.uniqueSourceCount,
            includedCount: picked.count,
            displayName: displayName
        )
    }

    private static func normalizeHintKey(_ raw: String) -> String {
        let scalars = raw.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || ($0.value >= 0x4E00 && $0.value <= 0x9FFF)
        }
        return String(String.UnicodeScalarView(scalars))
    }
}
