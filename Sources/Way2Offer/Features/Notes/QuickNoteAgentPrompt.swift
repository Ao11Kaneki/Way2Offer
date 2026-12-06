import Foundation

enum QuickNotePromptScope: Equatable, Hashable, Sendable {
    case single(UUID)
    case selected
    case day(String)
    case all

    var kindTag: String {
        switch self {
        case .single: "single"
        case .selected: "selected"
        case .day: "day"
        case .all: "all"
        }
    }
}

enum QuickNoteAnswerStyle: String, CaseIterable, Identifiable, Sendable {
    case interviewDeepDive
    case intuitiveExplain
    case sourceCodeVerify
    case conciseMemory

    var id: Self { self }

    var title: String {
        switch self {
        case .interviewDeepDive: "面试实战深挖"
        case .intuitiveExplain: "通俗原理拆解"
        case .sourceCodeVerify: "源码与工程核验"
        case .conciseMemory: "背诵速记版"
        }
    }

    var hint: String {
        switch self {
        case .interviewDeepDive: "结论先行 → 底层机制 → 场景取舍"
        case .intuitiveExplain: "直白类比 + 概念纠偏，先听懂再记牢"
        case .sourceCodeVerify: "优先读关联项目源码/文档，拒绝臆测"
        case .conciseMemory: "30-60 秒口述骨架 + 关键术语"
        }
    }

    var instruction: String {
        switch self {
        case .interviewDeepDive:
            "采用「面试实战深挖」风格：每条先给 1-2 句高密度核心结论，再拆解底层原理、关键数据结构/流程与工程取舍（trade-off），并落到真实线上场景。"
        case .intuitiveExplain:
            "采用「通俗原理拆解」风格：先直白点破问题本质与常见困惑，再用简洁对比/类比或小例子讲透因果链条，最后给出清晰总结。"
        case .sourceCodeVerify:
            "采用「源码与工程核验」风格：如果你具备本地文件读取能力，请优先查阅下方给出的关联项目源码与文档路径，基于真实实现定位关键类/函数与链路后再作答；若未关联源码或无法读取，请明确标注通用原理推断，不编造实现细节。"
        case .conciseMemory:
            "采用「背诵速记版」风格：每条压缩为面试 30-60 秒可直接口述的骨架（核心结论 + 3-4 个关键词要点），少铺垫、强逻辑、便于直接复习背诵。"
        }
    }
}

struct QuickNoteProjectContext: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let techStack: [String]
    let sourceRoot: String
    let docRefs: [(title: String, path: String)]

    static func == (lhs: QuickNoteProjectContext, rhs: QuickNoteProjectContext) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.techStack == rhs.techStack
            && lhs.sourceRoot == rhs.sourceRoot
            && lhs.docRefs.map(\.title) == rhs.docRefs.map(\.title)
            && lhs.docRefs.map(\.path) == rhs.docRefs.map(\.path)
    }
}

struct QuickNoteExperienceContext: Equatable, Identifiable, Sendable {
    let id: String
    let kindTitle: String
    let name: String
    let meta: String
    let techStack: [String]
    let workspaceRoot: String
    let docRefs: [(title: String, path: String)]

    static func == (lhs: QuickNoteExperienceContext, rhs: QuickNoteExperienceContext) -> Bool {
        lhs.id == rhs.id && lhs.kindTitle == rhs.kindTitle && lhs.name == rhs.name
            && lhs.meta == rhs.meta && lhs.techStack == rhs.techStack
            && lhs.workspaceRoot == rhs.workspaceRoot
            && lhs.docRefs.map(\.title) == rhs.docRefs.map(\.title)
            && lhs.docRefs.map(\.path) == rhs.docRefs.map(\.path)
    }
}

struct QuickNoteAgentPromptConfig: Equatable, Sendable {
    var scopeLabel: String
    var targetRole: String = "后端工程师"
    var style: QuickNoteAnswerStyle = .interviewDeepDive
    var projects: [QuickNoteProjectContext] = []
    var experiences: [QuickNoteExperienceContext] = []
    var knowledgeTopics: [String] = []
    var includeAlgorithm: Bool = false
    var libraryRootPath: String? = nil
    var numberByNote: Bool = true
    var includeFollowUps: Bool = true
    var includePitfalls: Bool = true
    var suggestBankAdditions: Bool = false
    var extraInstruction: String = ""
}

enum QuickNoteAgentPrompt {
    static let defaultKnowledgeTopics = ["Java 基础", "Java 并发", "JVM", "MySQL", "Redis", "计算机网络", "操作系统", "分布式与微服务", "消息队列", "系统设计"]

    static func build(notes: [QuickNote], config: QuickNoteAgentPromptConfig) -> String {
        let role = config.targetRole.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveRole = role.isEmpty ? "软件研发工程师" : role
        var sections: [String] = []

        sections.append("""
        你是一位资深技术导师兼一线技术面试官，正在辅导目标岗位为「\(effectiveRole)」的候选人。
        以下是我在学习与刷题过程中随手记录的便签（包含遇到的疑问、卡点、零散想法或待验证结论）。请你系统分析这些便签并逐一给出高质量、可直接用于学习与面试的解答。
        """)

        var contextLines: [String] = []
        if !config.projects.isEmpty {
            contextLines.append("### 关联项目")
            for p in config.projects {
                var desc = "- **\(p.name)**"
                if !p.techStack.isEmpty { desc += "（技术栈：\(p.techStack.joined(separator: "、"))）" }
                contextLines.append(desc)
                if !p.sourceRoot.isEmpty { contextLines.append("  - 项目源码目录：`\(p.sourceRoot)`") }
                for doc in p.docRefs {
                    contextLines.append("  - 项目学习文档（\(doc.title)）：`\(doc.path)`")
                }
            }
        }
        if !config.experiences.isEmpty {
            contextLines.append("### 关联实习 / 正职经历")
            for e in config.experiences {
                var desc = "- **[\(e.kindTitle)] \(e.name)**"
                if !e.meta.isEmpty { desc += "（\(e.meta)）" }
                if !e.techStack.isEmpty { desc += " · 技术栈：\(e.techStack.joined(separator: "、"))" }
                contextLines.append(desc)
                if !e.workspaceRoot.isEmpty { contextLines.append("  - 工作区路径：`\(e.workspaceRoot)`") }
                for doc in e.docRefs {
                    contextLines.append("  - 经历复盘文档（\(doc.title)）：`\(doc.path)`")
                }
            }
        }
        if !config.knowledgeTopics.isEmpty {
            contextLines.append("### 关联八股专题\n- \(config.knowledgeTopics.joined(separator: "、"))")
        }
        if config.includeAlgorithm {
            contextLines.append("### 关联算法视角\n- 若便签涉及算法题、数据结构或复杂度权衡，请补充最优解思路、时间/空间复杂度及高频变体。")
        }
        if let root = config.libraryRootPath, !root.isEmpty {
            contextLines.append("### 本地 Way2Offer 资料库参考\n- 资料库根目录：`\(root)`（如果你具备本地文件访问能力，可结合其中已有项目文档、八股题库与个人复盘交叉核验，避免与现有资料口径冲突）。")
        }
        if !contextLines.isEmpty {
            sections.append("## 一、关联背景与核验依据\n" + contextLines.joined(separator: "\n"))
        }

        var rules: [String] = ["- \(config.style.instruction)"]
        if config.numberByNote {
            rules.append("- 请严格按下方 `[便签 1]`、`[便签 2]`… 顺序逐条编号作答；若单条便签内含多个子问题，请拆分子条目逐一回答，不要遗漏。")
        } else {
            rules.append("- 请先识别便签间的内在联系，合并同类疑问后按主题结构化作答，确保每条便签的核心疑问都被覆盖。")
        }
        if config.includePitfalls {
            rules.append("- 针对每个问题，单独点出 1-2 个「常见误区 / 边界条件」（如果我便签里的原有理解有偏差，请直接纠偏）。")
        }
        if config.includeFollowUps {
            rules.append("- 每个问题末尾补充 1-2 个「面试高频追问 + 一句话切入答法」，帮我建立追问防线。")
        }
        if config.suggestBankAdditions {
            rules.append("- 全部回答结束后，新增一节「题库沉淀建议」：挑出最值得加入 Way2Offer 题库的问题，给出建议归类（项目/实习/八股/算法）与标准面试题干。")
        }
        let extra = config.extraInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            rules.append("- 额外要求：\(extra)")
        }
        sections.append("## 二、回答要求\n" + rules.joined(separator: "\n"))

        var noteBlocks: [String] = []
        for (idx, note) in notes.enumerated() {
            let title = note.trimmedTitle.isEmpty ? note.displayTitle : note.trimmedTitle
            let body = note.trimmedContent.isEmpty ? "（仅记录了标题，请围绕标题本身展开分析与解答）" : note.trimmedContent
            noteBlocks.append("""
            ### [便签 \(idx + 1)] \(title)（日期：\(note.dayKey)）
            \(body)
            """)
        }
        let notesHeader = "## 三、待解答便签（范围：\(config.scopeLabel)，共 \(notes.count) 条）"
        let notesBody = noteBlocks.isEmpty ? "（当前范围暂无便签，请先选择或创建便签）" : noteBlocks.joined(separator: "\n\n")
        sections.append(notesHeader + "\n\n" + notesBody)

        return sections.joined(separator: "\n\n")
    }
}
