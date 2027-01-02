import Foundation

// Retain unknown JSON fields so Agent-created records survive an app round trip.
indirect enum InterviewValue: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), array([InterviewValue]), object([String: InterviewValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode([InterviewValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: InterviewValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
    var text: String { if case .string(let s) = self { return s }; return "" }
    var number: Double? { if case .number(let n) = self { return n }; return nil }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var list: [InterviewValue] { if case .array(let a) = self { return a }; return [] }
    var object: InterviewRecord { if case .object(let o) = self { return o }; return [:] }
    static func strings(_ values: [String]) -> Self { .array(values.map(Self.string)) }
}
typealias InterviewRecord = [String: InterviewValue]
extension Dictionary where Key == String, Value == InterviewValue {
    func text(_ key: String, _ fallback: String = "") -> String { self[key]?.text.isEmpty == false ? self[key]!.text : fallback }
    func strings(_ key: String) -> [String] { self[key]?.list.map(\.text) ?? [] }
    func records(_ key: String) -> [InterviewRecord] { self[key]?.list.map(\.object) ?? [] }
    func integer(_ key: String, _ fallback: Int = 0) -> Int {
        guard let n = self[key]?.number, n.isFinite,
              n >= Double(Int.min), n < Double(Int.max) else { return fallback }
        return Int(n)
    }
}
struct InterviewAlgorithmSolution: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var note: String
    var code: String
    var acmCode: String

    init(id: String = UUID().uuidString, name: String, note: String = "", code: String = "", acmCode: String = "") {
        self.id = id
        self.name = name
        self.note = note
        self.code = code
        self.acmCode = acmCode
    }

    init?(raw: InterviewRecord) {
        let name = raw.text("name").importTrimmed
        guard !name.isEmpty else { return nil }
        self.id = raw.text("id").isEmpty ? UUID().uuidString : raw.text("id")
        self.name = name
        self.note = raw.text("note")
        self.code = raw.text("code")
        self.acmCode = raw.text("acm_code")
    }

    var record: InterviewRecord {
        var out: InterviewRecord = [
            "id": .string(id),
            "name": .string(name.importTrimmed),
            "code": .string(code)
        ]
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty { out["note"] = .string(trimmedNote) }
        let trimmedACM = acmCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedACM.isEmpty { out["acm_code"] = .string(acmCode) }
        return out
    }
}

struct InterviewQuestion: Identifiable, Sendable {
    let raw: InterviewRecord
    var id: String { raw.text("id") }
    var title: String { raw.text("title") }
    var section: String { raw.text("section") }
    var project: String { raw.text("project_id") }
    var experience: String { raw.text("experience_id") }
    var isExperience: Bool { section == "实习/正职" }
    var isScopedEntity: Bool { section == "项目" || section == "实习/正职" }
    var entityID: String { isExperience ? experience : project }
    var topic: String { raw.text("topic", "未分类") }
    var isAlgorithm: Bool { section == "算法" }
    var algorithmSet: String { raw.text("algorithm_set").importTrimmed }
    var codetopRank: Int? {
        guard isAlgorithm, let value = raw["codetop_rank"]?.number,
              value.isFinite, value > 0, value <= Double(Int32.max), value.rounded(.towardZero) == value else { return nil }
        return Int(value)
    }
    var codetopLabel: String { codetopRank.map { "CodeTop #\($0)" } ?? "" }
    var hot100Rank: Int? {
        guard isAlgorithm, let value = raw["hot100_rank"]?.number,
              value.isFinite, value > 0, value <= Double(Int32.max), value.rounded(.towardZero) == value else { return nil }
        return Int(value)
    }
    var hot100Group: String { raw.text("hot100_group").importTrimmed }
    var hot100Label: String { hot100Rank.map { "Hot 100 #\($0)" } ?? "" }
    var isInCodeTop: Bool { isAlgorithm && codetopRank != nil }
    var isInHot100: Bool { isAlgorithm && hot100Rank != nil }
    var leetcodeID: String { raw.text("leetcode_id").importTrimmed }
    var difficulty: String { raw.text("difficulty").importTrimmed }
    var leetcodeSlug: String {
        let direct = raw.text("slug").importTrimmed
        if !direct.isEmpty { return direct }
        let external = raw.text("external_url").importTrimmed
        guard let url = URL(string: external),
              let host = url.host?.lowercased(),
              host.contains("leetcode.cn") || host.contains("leetcode.com") else { return "" }
        let parts = url.pathComponents.filter { $0 != "/" }
        if let idx = parts.firstIndex(of: "problems"), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        return ""
    }
    var leetcodeURL: String {
        let external = raw.text("external_url").importTrimmed
        if !external.isEmpty { return external }
        let slug = raw.text("slug").importTrimmed
        return slug.isEmpty ? "" : "https://leetcode.cn/problems/\(slug)/"
    }
    var algorithmMetaLabel: String {
        [codetopLabel, leetcodeID.isEmpty ? "" : "LC \(leetcodeID)", difficulty]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
    var solutions: [InterviewAlgorithmSolution] {
        guard isAlgorithm else { return [] }
        return raw.records("solutions").compactMap(InterviewAlgorithmSolution.init(raw:))
    }
    var answer: String { isAlgorithm ? "" : raw.text("answer") }
    var answerOptimizedAt: String { raw.text("answer_optimized_at").trimmingCharacters(in: .whitespacesAndNewlines) }
    var isAnswerOptimized: Bool { !isAlgorithm && (raw["answer_optimized"]?.boolValue == true || !answerOptimizedAt.isEmpty) }
    var memorizationAnswer: String { raw.text("memorization_answer").trimmingCharacters(in: .whitespacesAndNewlines) }
    var points: [String] { raw.strings("key_points") }
    var boundaries: [String] { raw.strings("boundaries") }
    var hasOralAnswer: Bool { !memorizationAnswer.isEmpty }
    var hasLegacyBoundaries: Bool { !boundaries.isEmpty }
    var hasLegacySections: Bool { hasOralAnswer || hasLegacyBoundaries }
    var seen: Int { isAlgorithm ? 0 : Set(raw.strings("seen_in")).count }
    var personalSeenSources: [String] { isAlgorithm ? [] : raw.strings("personal_seen_in") }
    var personalSeen: Int { isAlgorithm ? 0 : Set(personalSeenSources).count }
    var frequencyLabel: String {
        if isAlgorithm { return "" }
        if seen == 0 { return personalSeen > 0 ? "个人面经 \(personalSeen) 次" : "待累计面经" }
        if personalSeen > 0 { return "面经 \(seen) 次（含个人 \(personalSeen) 次）" }
        return "面经 \(seen) 次"
    }
    // Display numbering may change without changing plan, bookmark or history identities.
    var displayNumber: Int? { projectNumber("display_number") }
    var displayID: String {
        guard let number = displayNumber, let separator = id.lastIndex(of: "-") else { return id }
        return String(id[...separator]) + String(format: "%03d", number)
    }
    var priority: Bool { !raw.text("priority").isEmpty }
    var interviewRank: Int? { projectNumber("interview_rank") }
    private func projectNumber(_ key: String) -> Int? {
        guard isScopedEntity, let value = raw[key]?.number,
              value.isFinite, value > 0, value <= Double(Int32.max), value.rounded(.towardZero) == value else { return nil }
        return Int(value)
    }
    var isDeprecated: Bool { raw.text("status").lowercased() == "deprecated" }
    var linkedProjectIDs: [String] { raw.strings("linked_project_ids") }
    var linkedExperienceIDs: [String] { raw.strings("linked_experience_ids") }
    var practiceLinks: [InterviewPracticeLink] {
        guard !isAlgorithm else { return [] }
        return raw.records("practice_links").compactMap(InterviewPracticeLink.init(raw:))
    }
    var prepared: Bool {
        !isDeprecated && (isAlgorithm ? !solutions.isEmpty : !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    var rawFollowups: [InterviewFollowup] {
        guard !isAlgorithm else { return [] }
        return (raw["followups"]?.list ?? []).compactMap { value in
            let q = value.text.isEmpty ? value.object.text("q") : value.text
            guard !q.isEmpty else { return nil }
            let obj = value.object
            return InterviewFollowup(
                question: q,
                answer: obj.text("a"),
                seenIn: obj.strings("seen_in"),
                personalSeenIn: obj.strings("personal_seen_in")
            )
        }
    }
    var followups: [InterviewFollowup] {
        rawFollowups.enumerated().sorted { a, b in
            if a.element.personalSeen != b.element.personalSeen { return a.element.personalSeen > b.element.personalSeen }
            if a.element.seen != b.element.seen { return a.element.seen > b.element.seen }
            return a.offset < b.offset
        }.map(\.element)
    }
}

struct InterviewFollowup: Equatable, Hashable, Sendable {
    var question: String
    var answer: String
    var seenIn: [String] = []
    var personalSeenIn: [String] = []

    var seen: Int { Set(seenIn).count }
    var personalSeen: Int { Set(personalSeenIn).count }
    var frequencyLabel: String {
        if personalSeen > 0 && seen > 0 { return "面经 \(seen) 次（含个人 \(personalSeen) 次）" }
        if personalSeen > 0 { return "个人面经 \(personalSeen) 次" }
        if seen > 0 { return "面经 \(seen) 次" }
        return ""
    }
    var rawValue: InterviewValue {
        var obj: InterviewRecord = ["q": .string(question), "a": .string(answer)]
        if !seenIn.isEmpty { obj["seen_in"] = .strings(seenIn) }
        if !personalSeenIn.isEmpty { obj["personal_seen_in"] = .strings(personalSeenIn) }
        return .object(obj)
    }
}

struct InterviewPracticeLink: Equatable, Hashable, Sendable {
    var kind: String // "project" | "experience"
    var entityID: String = ""
    var entityName: String = ""
    var content: String
    var oralHook: String = ""
    var questionIDs: [String] = []

    var isExperience: Bool { kind == "experience" }
    var kindLabel: String { isExperience ? "实习/正职" : "项目" }

    func displayName(projects: [InterviewRecord] = [], experiences: [InterviewRecord] = []) -> String {
        if !entityName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return entityName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !entityID.isEmpty {
            let list = isExperience ? experiences : projects
            if let hit = list.first(where: { $0.text("id") == entityID })?.text("name"), !hit.isEmpty {
                return hit
            }
            return entityID
        }
        return kindLabel
    }

    init(kind: String = "project", entityID: String = "", entityName: String = "", content: String, oralHook: String = "", questionIDs: [String] = []) {
        self.kind = kind == "experience" ? "experience" : "project"
        self.entityID = entityID
        self.entityName = entityName
        self.content = content
        self.oralHook = oralHook
        self.questionIDs = questionIDs
    }

    init?(raw: InterviewRecord) {
        let content = raw.text("content").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return nil }
        let rawKind = raw.text("kind").trimmingCharacters(in: .whitespacesAndNewlines)
        self.kind = rawKind == "experience" ? "experience" : "project"
        self.entityID = raw.text("entity_id").trimmingCharacters(in: .whitespacesAndNewlines)
        self.entityName = raw.text("entity_name").trimmingCharacters(in: .whitespacesAndNewlines)
        self.content = content
        self.oralHook = raw.text("oral_hook").trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        self.questionIDs = raw.strings("question_ids")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var rawValue: InterviewValue {
        var obj: InterviewRecord = ["kind": .string(kind), "content": .string(content.trimmingCharacters(in: .whitespacesAndNewlines))]
        let eid = entityID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !eid.isEmpty { obj["entity_id"] = .string(eid) }
        let ename = entityName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ename.isEmpty { obj["entity_name"] = .string(ename) }
        let hook = oralHook.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hook.isEmpty { obj["oral_hook"] = .string(hook) }
        var seen = Set<String>()
        let qids = questionIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
        if !qids.isEmpty { obj["question_ids"] = .strings(qids) }
        return .object(obj)
    }

    static let legacyProjectPattern = #"(?m)^(?:\*\*|###?\s*)?(?:项目实战联动|项目联动)(?:[（(][^）)\n]+[）)])?(?:\*\*)?[：:]"#
    static let legacyExperiencePattern = #"(?m)^(?:\*\*|###?\s*)?(?:实习/正职实战联动|实习实战联动|正职实战联动|经历实战联动|实习/正职联动|经历联动)(?:[（(][^）)\n]+[）)])?(?:\*\*)?[：:]"#

    static func hasLegacyLinkage(in answer: String, kind: String) -> Bool {
        let pat = kind == "experience" ? legacyExperiencePattern : legacyProjectPattern
        return answer.range(of: pat, options: .regularExpression) != nil
    }

    static func stripLegacyLinkageParagraphs(in answer: String, stripProjects: Bool, stripExperiences: Bool, onlyMatchingNames: Set<String> = []) -> String {
        guard !answer.isEmpty, stripProjects || stripExperiences else { return answer }
        let paras = answer.components(separatedBy: "\n\n")
        let kept = paras.filter { p in
            let t = p.trimmingCharacters(in: .whitespacesAndNewlines)
            let isProj = stripProjects && t.range(of: legacyProjectPattern, options: .regularExpression) != nil
            let isExp = stripExperiences && t.range(of: legacyExperiencePattern, options: .regularExpression) != nil
            guard isProj || isExp else { return true }
            if !onlyMatchingNames.isEmpty && !onlyMatchingNames.contains(where: { $0.count >= 2 && t.contains($0) }) {
                return true
            }
            return false
        }
        return kept.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripLegacyOralTrailingMention(in mem: String, excludedNames: Set<String>) -> String {
        let trimmed = mem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, excludedNames.contains(where: { $0.count >= 2 && trimmed.contains($0) }) else { return mem }
        var paras = trimmed.components(separatedBy: "\n\n")
        guard let lastRaw = paras.last else { return mem }
        let last = lastRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard excludedNames.contains(where: { $0.count >= 2 && last.contains($0) }) else { return mem }
        var sents: [String] = []
        var cur = ""
        for ch in last {
            cur.append(ch)
            if ch == "。" || ch == "！" || ch == "？" || ch == "!" || ch == "?" {
                sents.append(cur.trimmingCharacters(in: .whitespacesAndNewlines))
                cur = ""
            }
        }
        let rest = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { sents.append(rest) }
        guard let lastSent = sents.last, excludedNames.contains(where: { $0.count >= 2 && lastSent.contains($0) }) else { return mem }
        sents.removeLast()
        let nextLast = sents.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        if nextLast.isEmpty {
            if paras.count > 1 {
                paras.removeLast()
                return paras.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return mem
        }
        paras[paras.count - 1] = nextLast
        return paras.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum InterviewExperienceKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case internship
    case fullTime = "full_time"

    var id: Self { self }
    var title: String {
        switch self {
        case .internship: "实习"
        case .fullTime: "正职"
        }
    }
}

enum InterviewExperienceConfidentiality: String, CaseIterable, Identifiable, Codable, Sendable {
    case strict
    case sanitized
    case open

    var id: Self { self }
    var title: String {
        switch self {
        case .strict: "严格脱敏"
        case .sanitized: "常规脱敏"
        case .open: "公开可展示"
        }
    }
    var guidance: String {
        switch self {
        case .strict: "严禁出现真实公司/业务名、表名、内部域名、敏感代码与绝对营收，统一抽象代称并仅保留百分比/数量级。"
        case .sanitized: "隐藏内网地址、真实表名与敏感业务代码，保留技术本质、数量级与百分比提升。"
        case .open: "素材已公开或完成脱敏，可直接引用代码符号与指标。"
        }
    }
}

enum InterviewExperienceFocusMix: String, CaseIterable, Identifiable, Sendable {
    case balanced
    case technical
    case business

    var id: Self { self }
    var title: String {
        switch self {
        case .balanced: "实战均衡"
        case .technical: "技术深挖"
        case .business: "业务与推进"
        }
    }
    var guidance: String {
        switch self {
        case .balanced: "全局与边界 1–2 题 + 核心产出与技术取舍 50% + 性能/排障复盘 25% + 复盘迁移 1–2 题。"
        case .technical: "聚焦系统架构、高并发/稳定性、底层实现与方案权衡，覆盖脱敏核心代码与性能瓶颈。"
        case .business: "聚焦业务痛点归因、指标口径、跨团队推进、优先级取舍与 STAR 行为深挖。"
        }
    }
}

enum InterviewSyncSection: String, CaseIterable, Identifiable, Codable, Sendable {
    case allBank = "all_bank"
    case projectDocs = "project_docs"
    case projectBank = "project_bank"
    case knowledgeBank = "knowledge_bank"
    case memorizationBank = "memorization_bank"
    case dailyLists = "daily_lists"
    case personalInterviews = "personal_interviews"
    case experienceBank = "experience_bank"
    case experienceDocs = "experience_docs"

    var id: Self { self }
    var title: String {
        switch self {
        case .allBank: "总题库"
        case .projectDocs: "项目文档"
        case .projectBank: "项目题库"
        case .knowledgeBank: "八股题库"
        case .memorizationBank: "背诵题库"
        case .dailyLists: "背诵与复盘"
        case .personalInterviews: "个人面经"
        case .experienceBank: "实习/正职题库"
        case .experienceDocs: "实习/正职文档"
        }
    }
    static let coreDefaults: Set<InterviewSyncSection> = [
        .allBank, .projectDocs, .projectBank, .knowledgeBank, .memorizationBank, .dailyLists, .personalInterviews
    ]
    static func defaultSelection(hasExperienceQuestions: Bool, hasExperienceDocs: Bool) -> Set<InterviewSyncSection> {
        var result = coreDefaults
        if hasExperienceQuestions { result.insert(.experienceBank) }
        if hasExperienceDocs { result.insert(.experienceDocs) }
        return result
    }
    static func resolve(from config: InterviewRecord, hasExperienceQuestions: Bool, hasExperienceDocs: Bool) -> Set<InterviewSyncSection> {
        guard case .array(let items) = config["sync_sections"] else {
            return defaultSelection(hasExperienceQuestions: hasExperienceQuestions, hasExperienceDocs: hasExperienceDocs)
        }
        return Set(items.compactMap { InterviewSyncSection(rawValue: $0.text) })
    }
}
struct InterviewPlan: Identifiable, Sendable {
    var id: String
    var raw: InterviewRecord
    var title: String { raw.text("title", id) }
    var items: [String] { (raw["items"]?.list ?? []).map { $0.text.isEmpty ? $0.object.text("id") : $0.text } }
    var reviews: Set<String> { Set(raw.strings("reviews")) }
}
struct InterviewEvent: Identifiable, Sendable {
    var raw: InterviewRecord
    var id: String { raw.text("event_id") }
    var questionID: String { raw.text("question_id") }
    var title: String { raw.text("title") }
    var disposition: String { raw.text("disposition") }
    var answer: String { raw.text("answer_text") }
    var score: Int? {
        guard let n = raw["score"]?.number, n.isFinite,
              n >= Double(Int.min), n < Double(Int.max) else { return nil }
        return Int(n)
    }
    var countsTowardScore: Bool { disposition == "answered" || disposition == "unknown" }
    // Self-reported familiarity affects scheduling without inventing an exam score.
    var reviewScore: Int? { disposition == "known" ? 80 : (disposition == "vague" ? 60 : score) }
    var statusText: String {
        switch disposition {
        case "answered": "已回答"
        case "known": "熟练（自评）"
        case "vague": "模糊（自评）"
        case "unknown": "不会（自评）"
        case "skipped": "已跳过"
        default: "待回答"
        }
    }
    var responseText: String { answer.isEmpty ? statusText : answer }
    var isFollowup: Bool { raw.text("section") == "追问" }
}
enum InterviewSelfAssessment: String {
    case known, vague, unknown
}
struct InterviewSession: Identifiable, Sendable {
    var raw: InterviewRecord
    var id: String { raw.text("session_id") }
    var mode: String { raw.text("mode") }
    var isDailyQuiz: Bool { mode == "daily_quiz" || mode == "daily_quiz_extra" }
    var isDailyQuizCompleted: Bool {
        guard isDailyQuiz else { return !active }
        let main = events.filter { !$0.isFollowup }
        return !active && !main.isEmpty && main.allSatisfy { !$0.disposition.isEmpty }
    }
    var displayTitle: String {
        guard isDailyQuiz else { return role }
        if mode == "daily_quiz_extra" {
            if let t = plan?.title, t.contains("薄弱专项") { return "每日小测 · 薄弱专项" }
            return "每日小测 · 加练"
        }
        return "每日小测"
    }
    var dailyQuizMasteryCounts: (total: Int, known: Int, vague: Int, unknown: Int) {
        let main = events.filter { !$0.isFollowup }
        var known = 0, vague = 0, unknown = 0
        for ev in main {
            switch ev.disposition {
            case "known": known += 1
            case "vague": vague += 1
            case "unknown": unknown += 1
            case "answered":
                if let sc = ev.score {
                    if sc >= 80 { known += 1 } else if sc >= 60 { vague += 1 } else { unknown += 1 }
                } else { known += 1 }
            default: break
            }
        }
        return (main.count, known, vague, unknown)
    }
    var dailyQuizMasterySummary: String {
        let c = dailyQuizMasteryCounts
        return "\(c.total) 题 · 熟练 \(c.known) / 模糊 \(c.vague) / 不会 \(c.unknown)"
    }
    var quizDay: String {
        let qd = raw.text("quiz_day")
        if qd.count == 10 { return qd }
        return String(raw.text("created_at").prefix(10))
    }
    var role: String { raw.text("role", "后端工程师") }
    var active: Bool { raw.text("status") == "active" }
    var events: [InterviewEvent] {
        get { raw.records("events").map { InterviewEvent(raw: $0) } }
        set { raw["events"] = .array(newValue.map { .object($0.raw) }) }
    }
    var pending: InterviewEvent? { events.first { $0.disposition.isEmpty } }
    var plan: InterviewPlan? {
        guard case .object(let p) = raw["plan"] else { return nil }
        return InterviewPlan(id: id, raw: p)
    }
    var average: Double? {
        let scores = events.filter(\.countsTowardScore).compactMap(\.score)
        return scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count)
    }
}
struct InterviewPractice: Sendable {
    var asked = 0
    var records: [(date: Date, score: Int?, reviewScore: Int?)] = []
    var scores: [Int] { records.compactMap(\.score) }
    var average: Double? { scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count) }
}
enum InterviewError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let s) = self { return s }; return nil }
}
enum InterviewClock {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        return c
    }
    static func timestamp(_ date: Date = Date()) -> String {
        let f = ISO8601DateFormatter(); f.timeZone = calendar.timeZone; f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.string(from: date)
    }
    static func parse(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
    static func day(_ date: Date = Date()) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
    }
    static func identifier() -> String {
        let f = DateFormatter(); f.timeZone = calendar.timeZone; f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: Date()) + "-" + UUID().uuidString.prefix(6).lowercased()
    }
}

struct PersonalInterviewFollowupRef: Equatable, Hashable, Sendable {
    var questionID: String
    var q: String
    var record: InterviewRecord { ["question_id": .string(questionID), "q": .string(q)] }
}

struct PersonalInterviewFollowup: Equatable, Hashable, Sendable {
    var q: String
    var a: String

    init(q: String, a: String = "") {
        self.q = q
        self.a = a
    }

    var record: InterviewRecord {
        var out: InterviewRecord = ["q": .string(q)]
        if !a.isEmpty { out["a"] = .string(a) }
        return out
    }
}

struct PersonalInterviewItem: Equatable, Hashable, Identifiable, Sendable {
    var id: String
    var rawQuestion: String
    var followups: [PersonalInterviewFollowup]
    var questionID: String
    var linkedQuestionIDs: [String]
    var linkedFollowups: [PersonalInterviewFollowupRef]
    var projectIDs: [String]
    var experienceIDs: [String]
    var coveredPoints: [String]
    var missed: [String]
    var note: String

    init(
        id: String = UUID().uuidString,
        rawQuestion: String,
        followups: [PersonalInterviewFollowup] = [],
        questionID: String = "",
        linkedQuestionIDs: [String]? = nil,
        linkedFollowups: [PersonalInterviewFollowupRef] = [],
        projectIDs: [String] = [],
        experienceIDs: [String] = [],
        coveredPoints: [String] = [],
        missed: [String] = [],
        note: String = ""
    ) {
        self.id = id
        self.rawQuestion = rawQuestion
        var dedupRawFups: [PersonalInterviewFollowup] = []
        var seenQ: [String: Int] = [:]
        for f in followups {
            let cq = f.q.trimmingCharacters(in: .whitespacesAndNewlines)
            let ca = f.a.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cq.isEmpty else { continue }
            if let existingIdx = seenQ[cq] {
                if !ca.isEmpty && dedupRawFups[existingIdx].a.isEmpty {
                    dedupRawFups[existingIdx].a = ca
                }
            } else {
                seenQ[cq] = dedupRawFups.count
                dedupRawFups.append(PersonalInterviewFollowup(q: cq, a: ca))
            }
        }
        self.followups = dedupRawFups
        var links = (linkedQuestionIDs ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let single = questionID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !single.isEmpty && !links.contains(single) { links.insert(single, at: 0) }
        var dedupLinks: [String] = []
        for qid in links where !dedupLinks.contains(qid) { dedupLinks.append(qid) }
        var dedupFollowups: [PersonalInterviewFollowupRef] = []
        for ref in linkedFollowups {
            let rqid = ref.questionID.trimmingCharacters(in: .whitespacesAndNewlines)
            let rq = ref.q.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rqid.isEmpty, !rq.isEmpty else { continue }
            let clean = PersonalInterviewFollowupRef(questionID: rqid, q: rq)
            if !dedupFollowups.contains(clean) { dedupFollowups.append(clean) }
            if !dedupLinks.contains(rqid) { dedupLinks.append(rqid) }
        }
        self.linkedQuestionIDs = dedupLinks
        self.linkedFollowups = dedupFollowups
        self.questionID = dedupLinks.first ?? ""
        self.projectIDs = Array(NSOrderedSet(array: projectIDs.filter { !$0.isEmpty })) as? [String] ?? projectIDs
        self.experienceIDs = Array(NSOrderedSet(array: experienceIDs.filter { !$0.isEmpty })) as? [String] ?? experienceIDs
        let cleanCovered = coveredPoints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let cleanMissed = missed.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        self.coveredPoints = Array(NSOrderedSet(array: cleanCovered)) as? [String] ?? cleanCovered
        self.missed = Array(NSOrderedSet(array: cleanMissed)) as? [String] ?? cleanMissed
        self.note = note
    }

    init(raw: InterviewRecord) {
        let rawID = raw.text("id")
        let rq = raw.text("raw_question")
        var rawFups: [PersonalInterviewFollowup] = []
        if case .array(let arr) = raw["followups"] {
            for entry in arr {
                switch entry {
                case .string(let s):
                    let cq = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cq.isEmpty { rawFups.append(PersonalInterviewFollowup(q: cq)) }
                case .object(let rec):
                    let cq = rec.text("q").trimmingCharacters(in: .whitespacesAndNewlines)
                    let ca = rec.text("a").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cq.isEmpty { rawFups.append(PersonalInterviewFollowup(q: cq, a: ca)) }
                default:
                    break
                }
            }
        }
        let qid = raw.text("question_id")
        let links = raw.strings("linked_question_ids")
        let fups = raw.records("linked_followups").compactMap { r -> PersonalInterviewFollowupRef? in
            let rqid = r.text("question_id").trimmingCharacters(in: .whitespacesAndNewlines)
            let rqText = r.text("q").trimmingCharacters(in: .whitespacesAndNewlines)
            return (!rqid.isEmpty && !rqText.isEmpty) ? PersonalInterviewFollowupRef(questionID: rqid, q: rqText) : nil
        }
        let pids = raw.strings("project_ids")
        let eids = raw.strings("experience_ids")
        let covered = raw.strings("covered_points")
        let missedPts = raw.strings("missed")
        let noteText = raw.text("note")
        self.init(
            id: rawID.isEmpty ? UUID().uuidString : rawID,
            rawQuestion: rq,
            followups: rawFups,
            questionID: qid,
            linkedQuestionIDs: links.isEmpty ? nil : links,
            linkedFollowups: fups,
            projectIDs: pids,
            experienceIDs: eids,
            coveredPoints: covered,
            missed: missedPts,
            note: noteText
        )
    }

    var isNonTechnicalQuestion: Bool {
        let text = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        let markers = [
            "自我介绍", "自我的介绍", "基本情况", "实习安排", "实习时长", "实习时间",
            "到岗时间", "到岗情况", "开始实习", "过往实习", "实习经历", "毕业时间",
            "专业课", "基础课程", "职业规划", "求职意向", "期望薪资", "反问",
            "优缺点", "有什么优点", "有什么缺点", "需求来源", "真实客户需求",
            "出于什么目的", "自己做的吗", "别的项目", "兴趣驱动", "实验室项目还是自己开发",
            "往计算机", "更加擅长",
        ]
        return markers.contains { text.contains($0) }
    }

    var record: InterviewRecord {
        var out: InterviewRecord = [
            "id": .string(id),
            "raw_question": .string(rawQuestion),
            "question_id": .string(linkedQuestionIDs.first ?? "")
        ]
        if !followups.isEmpty { out["followups"] = .array(followups.map { .object($0.record) }) }
        if !linkedQuestionIDs.isEmpty { out["linked_question_ids"] = .strings(linkedQuestionIDs) }
        if !linkedFollowups.isEmpty { out["linked_followups"] = .array(linkedFollowups.map { .object($0.record) }) }
        if !projectIDs.isEmpty { out["project_ids"] = .strings(projectIDs) }
        if !experienceIDs.isEmpty { out["experience_ids"] = .strings(experienceIDs) }
        if !coveredPoints.isEmpty { out["covered_points"] = .strings(coveredPoints) }
        if !missed.isEmpty { out["missed"] = .strings(missed) }
        if !note.isEmpty { out["note"] = .string(note) }
        return out
    }
}

struct PersonalInterview: Identifiable, Equatable, Sendable {
    var raw: InterviewRecord
    var id: String { raw.text("id").isEmpty ? sourceName : raw.text("id") }
    var sourceName: String { raw.text("source_name").isEmpty ? raw.text("name") : raw.text("source_name") }
    var company: String { raw.text("company") }
    var role: String { raw.text("role") }
    var round: String { raw.text("round") }
    var date: String { raw.text("date").isEmpty ? raw.text("interview_date") : raw.text("date") }
    var category: String { raw.text("category") }
    var result: String { raw.text("result") }
    var jdID: String { raw.text("jd_id") }
    var previousInterviewID: String { raw.text("previous_interview_id") }
    var projectIDs: [String] { raw.strings("project_ids") }
    var experienceIDs: [String] { raw.strings("experience_ids") }
    var projectReviewStatus: String { raw.text("project_review_status").isEmpty ? "confirmed" : raw.text("project_review_status") }
    var needsProjectReview: Bool { projectReviewStatus == "pending" }
    var notes: String { raw.text("notes") }
    var rawText: String { raw.text("raw_text") }
    var createdAt: String { raw.text("created_at") }
    var items: [PersonalInterviewItem] { raw.records("items").map(PersonalInterviewItem.init(raw:)) }

    var displayTitle: String {
        let parts = [company, round].filter { !$0.isEmpty }
        return parts.isEmpty ? (sourceName.isEmpty ? "个人面经" : sourceName) : parts.joined(separator: " · ")
    }

    var subtitle: String {
        [role, date.isEmpty ? "日期未知" : date].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var sortKey: String {
        let d = date.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil ? date : "0000-00-00"
        return d + "|" + createdAt + "|" + id
    }

    static let resultOptions = ["待结果", "通过", "未通过"]
    static let defaultCategories = ["日常实习", "暑期实习", "秋招", "春招", "社招"]

    static func resolvedCategories(in bank: InterviewRecord, interviews: [PersonalInterview]) -> [String] {
        var result: [String] = []
        let base = bank["personal_interview_categories"] != nil ? bank.strings("personal_interview_categories") : defaultCategories
        for raw in base {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !result.contains(trimmed) { result.append(trimmed) }
        }
        for iv in interviews {
            let trimmed = iv.category.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !result.contains(trimmed) { result.append(trimmed) }
        }
        return result
    }

    static func nextRoundLabel(after round: String) -> String {
        let r = round.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.contains("一面") { return r.replacingOccurrences(of: "一面", with: "二面") }
        if r.contains("二面") { return r.replacingOccurrences(of: "二面", with: "三面") }
        if r.contains("三面") { return "HR面" }
        if r.contains("四面") { return "HR面" }
        if r.contains("初面") { return "复试" }
        if r.contains("笔试") { return "一面" }
        return "二面"
    }

    static func wouldCreateCycle(selfID: String, previousID: String, in interviews: [PersonalInterview]) -> Bool {
        let target = previousID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return false }
        if target == selfID { return true }
        let byID = Dictionary(uniqueKeysWithValues: interviews.map { ($0.id, $0) })
        var cursor = target
        var visited: Set<String> = [selfID]
        while !cursor.isEmpty {
            if !visited.insert(cursor).inserted { return true }
            guard let node = byID[cursor] else { break }
            cursor = node.previousInterviewID
        }
        return false
    }

    static func chain(containing targetID: String, in interviews: [PersonalInterview]) -> [PersonalInterview] {
        let byID = Dictionary(uniqueKeysWithValues: interviews.map { ($0.id, $0) })
        guard let start = byID[targetID] else { return [] }
        var root = start
        var visitedUp: Set<String> = [root.id]
        while !root.previousInterviewID.isEmpty,
              let parent = byID[root.previousInterviewID],
              visitedUp.insert(parent.id).inserted {
            root = parent
        }
        var childrenByParent: [String: [PersonalInterview]] = [:]
        for item in interviews where !item.previousInterviewID.isEmpty {
            childrenByParent[item.previousInterviewID, default: []].append(item)
        }
        for key in childrenByParent.keys {
            childrenByParent[key]?.sort { $0.sortKey < $1.sortKey }
        }
        var ordered: [PersonalInterview] = []
        var visitedDown: Set<String> = []
        func visit(_ node: PersonalInterview) {
            guard visitedDown.insert(node.id).inserted else { return }
            ordered.append(node)
            for child in childrenByParent[node.id] ?? [] {
                visit(child)
            }
        }
        visit(root)
        return ordered
    }

    static func eligiblePreviousCandidates(for current: PersonalInterview?, in interviews: [PersonalInterview]) -> [PersonalInterview] {
        let filtered = interviews.filter { candidate in
            guard let current else { return true }
            return !wouldCreateCycle(selfID: current.id, previousID: candidate.id, in: interviews)
        }
        guard let current else { return filtered }
        return filtered.sorted { a, b in
            let aSameJD = !current.jdID.isEmpty && a.jdID == current.jdID
            let bSameJD = !current.jdID.isEmpty && b.jdID == current.jdID
            if aSameJD != bSameJD { return aSameJD }
            let aSameCo = !current.company.isEmpty && a.company == current.company
            let bSameCo = !current.company.isEmpty && b.company == current.company
            if aSameCo != bSameCo { return aSameCo }
            return a.sortKey > b.sortKey
        }
    }
}
