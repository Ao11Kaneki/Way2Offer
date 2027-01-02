import Foundation

/// The runtime library keeps one editable question bank and compatible session files.
final class InterviewRepository {
    let root: URL
    private var revisions: [String: Data] = [:]
    init(root: URL) { self.root = root.standardizedFileURL }
    func url(_ path: String) -> URL { root.appendingPathComponent(path) }
    func read(_ path: String) throws -> InterviewRecord {
        let data = try Data(contentsOf: url(path))
        let record = try JSONDecoder().decode(InterviewRecord.self, from: data)
        revisions[path] = data
        return record
    }
    func list(_ path: String) throws -> [URL] {
        let folder = url(path)
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    func write(_ record: InterviewRecord, path: String, create: Bool = false,
               beforeReplace: ((Data?, Data) throws -> Void)? = nil) throws {
        let target = url(path)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(record)
        func replace() throws {
            var coordinationError: NSError?; var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { coordinatedURL in
                do {
                    let existing = try? Data(contentsOf: coordinatedURL)
                    if create && existing != nil { throw InterviewError.message("同名记录已存在，请刷新后重试。") }
                    if !create && (revisions[path] == nil || existing != revisions[path]) {
                        throw InterviewError.message("记录已被 Agent 或另一窗口修改。请刷新后继续，当前内容未覆盖原文件。")
                    }
                    try beforeReplace?(existing, bytes)
                    try bytes.write(to: coordinatedURL, options: .atomic)
                    revisions[path] = bytes
                } catch { writeError = error }
            }
            if let error = coordinationError { throw error }; if let error = writeError { throw error }
        }
        if path == InterviewImportStorage.bankPath {
            try InterviewImportStorage.coordinatedBankWrite(root: root, replace)
        } else {
            try replace()
        }
    }
    func writeText(_ text: String, to target: URL) throws {
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: target, atomically: true, encoding: .utf8)
    }
    func exportFolder(config: InterviewRecord) -> URL { url("练习记录") }
    func syncFolder(config: InterviewRecord) -> URL? {
        let path = config.text("memorize_dir")
        return path.isEmpty ? nil : URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

}

enum InterviewDocuments {
    private final class StyledAnswerBox: NSObject {
        let value: AttributedString
        init(_ value: AttributedString) { self.value = value }
    }
    nonisolated(unsafe) private static let styledCache: NSCache<NSString, StyledAnswerBox> = {
        let cache = NSCache<NSString, StyledAnswerBox>()
        cache.countLimit = 2048
        return cache
    }()
    private static let bareURLDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func styledAnswer(_ text: String) -> AttributedString {
        let key = text as NSString
        if let hit = styledCache.object(forKey: key) { return hit.value }
        var parsed = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        for run in parsed.runs where run.inlinePresentationIntent?.contains(.code) == true {
            parsed[run.range].backgroundColor = DQStyle.track
        }
        if let detector = bareURLDetector, text.contains("://") {
            let plain = String(parsed.characters)
            let matches = detector.matches(in: plain, options: [], range: NSRange(plain.startIndex..., in: plain))
            for match in matches {
                guard let url = match.url,
                      let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https",
                      let swiftRange = Range(match.range, in: plain),
                      let attrStart = AttributedString.Index(swiftRange.lowerBound, within: parsed),
                      let attrEnd = AttributedString.Index(swiftRange.upperBound, within: parsed) else { continue }
                let attrRange = attrStart..<attrEnd
                let alreadyLinkedOrCode = parsed[attrRange].runs.contains {
                    $0.link != nil || $0.inlinePresentationIntent?.contains(.code) == true
                }
                if !alreadyLinkedOrCode {
                    parsed[attrRange].link = url
                    parsed[attrRange].foregroundColor = DQStyle.accent
                    parsed[attrRange].underlineStyle = .single
                }
            }
        }
        styledCache.setObject(StyledAnswerBox(parsed), forKey: key)
        return parsed
    }
    static func detectCodeLanguage(_ code: String) -> String {
        let s = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        if s.contains("#include") || s.contains("std::") || s.contains("vector<") || s.contains("unordered_map<") || s.contains("nullptr") {
            return "cpp"
        }
        if s.contains("public class") || s.contains("class Solution") || s.contains("System.out") || s.contains("Deque<") || s.contains("HashMap<") || s.contains("ArrayList<") || s.contains("public int ") || s.contains("public boolean ") || s.contains("public void ") || s.contains("public String ") {
            return "java"
        }
        if s.contains("def ") && (s.contains("self") || s.contains(":\n") || s.contains("->")) {
            return "python"
        }
        if s.contains("func ") && (s.contains(":=") || s.contains("package ")) {
            return "go"
        }
        if s.contains("func ") && s.contains("->") {
            return "swift"
        }
        if s.contains("function ") || s.contains("const ") || s.contains("=>") {
            return s.contains(": number") || s.contains(": string") ? "typescript" : "javascript"
        }
        if s.contains("SELECT ") || s.contains("CREATE TABLE") || s.contains("WHERE ") {
            return "sql"
        }
        if s.contains(";") && s.contains("{") {
            return "java"
        }
        return ""
    }
    static func topicSubcategory(_ topic: String, catalog: [String: [String]] = InterviewBankCatalog.topics) -> String {
        let base = topic.components(separatedBy: "/")[0].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return "其他" }
        let key = InterviewBankCatalog.topicKey(base)
        for (_, topics) in catalog {
            if let canonical = topics.first(where: { InterviewBankCatalog.topicKey($0) == key }) {
                return canonical
            }
        }
        return base
    }
    static func topicFamily(_ topic: String, catalog: [String: [String]] = InterviewBankCatalog.topics) -> String {
        let subject = InterviewBankCatalog.topicKey(topic.components(separatedBy: "/")[0])
        for (family, topics) in catalog where (topics + [family]).contains(where: { InterviewBankCatalog.topicKey($0) == subject }) { return family }
        // Compatibility for old libraries. Match explicit subject prefixes only;
        // generic words such as 工具、并发、任务、存储 are not subject evidence.
        let legacy: [(String, [String])] = [
            ("Java", ["java", "jvm", "spring", "mybatis", "threadlocal"]),
            ("Java与JVM", ["java", "jvm", "spring", "threadlocal"]),
            ("数据库与缓存", ["mysql", "postgresql", "sql", "数据库", "elasticsearch", "redis", "缓存"]),
            ("缓存与Redis", ["redis", "缓存"]),
            ("数据库与事务", ["mysql", "postgresql", "sql", "数据库", "elasticsearch"]),
            ("消息队列", ["kafka", "rabbitmq", "rocketmq", "mq", "消息"]),
            ("消息与分布式", ["kafka", "rabbitmq", "rocketmq", "消息", "分布式"]),
            ("分布式与微服务", ["分布式", "rpc", "微服务", "网关"]),
            ("计算机基础", ["网络", "计算机网络", "操作系统", "tcp", "http", "数据结构", "算法", "网络安全", "docker", "k8s", "python", "go ", "c++"]),
            ("Go", ["go"]),
            ("Python", ["python", "fastapi"]),
            ("C++", ["c++"]),
            ("AI与大模型", ["ai", "agent", "rag", "llm", "大模型", "mcp", "langchain", "prompt", "vllm"]),
            ("AI与Agent", ["ai", "agent", "rag", "llm", "大模型", "mcp", "langchain"]),
            ("场景题", ["业务场景", "高并发", "线上排查", "海量数据", "ai场景", "系统设计"]),
            ("系统设计与架构", ["系统设计", "架构", "云原生", "可观测", "性能", "安全", "稳定性", "部署", "故障"]),
            ("算法与数据结构", ["算法", "数据结构"]),
            ("测试开发", ["测试", "自动化测试", "压测"])
        ]
        return legacy.first { catalog[$0.0] != nil && $0.1.contains(where: { subject.hasPrefix($0) }) }?.0 ?? "其他"
    }
    static let reciteTip = "结论一句话 → 点 1 个关键名词 → 说 1 个边界；细节对不上不算错。"
    static func frontmatter(kind: String, date: String? = nil, answerEdition: String? = nil, sittingID: String? = nil) -> String {
        "---\nway2offer: true\nrecord_version: 1\ntype: \(kind)\n" + (date.map { "date: \($0)\n" } ?? "") + (sittingID.map { "sitting_id: \($0)\n" } ?? "") + (answerEdition.map { "answer_edition: \($0)\n" } ?? "") + "---\n\n"
    }
    /// Unified answer layout used by every study document: 总结 (memorization) → 详细 (full answer) → 边界,
    /// with project follow-ups after the boundaries. No collapsible sections: folded Markdown cannot render paragraphs.
    static func cards(
        _ questions: [InterviewQuestion],
        tag: String,
        reviewIDs: Set<String> = [],
        notes: [String: String] = [:],
        numbered: Bool = false,
        includeProjectLinks: Bool = true,
        includeExperienceLinks: Bool = true,
        projects: [InterviewRecord] = [],
        experiences: [InterviewRecord] = [],
        excludedEntityNames: Set<String> = []
    ) -> String {
        let total = questions.count
        let width = total >= 100 ? 3 : (total >= 10 ? 2 : 1)
        return questions.enumerated().map { offset, q in
            let prefix = numbered ? String(format: "%0*d. ", width, offset + 1) : ""
            let position = numbered ? "第 \(offset + 1)/\(total) 题" : ""
            if q.isAlgorithm {
                let labels = [q.displayID, position, q.codetopLabel, q.hot100Label, q.leetcodeID.isEmpty ? "" : "LC \(q.leetcodeID)", q.difficulty, q.section, q.topic].filter { !$0.isEmpty }
                var body = "### \(prefix)\(q.title)\n\n" + labels.joined(separator: " · ") + "\n\n"
                if !q.solutions.isEmpty {
                    body += "**解题笔记**\n\n"
                    for (idx, sol) in q.solutions.enumerated() {
                        body += "#### 解法 \(idx + 1) · \(sol.name)\n\n"
                        if !sol.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            body += "\(sol.note.trimmingCharacters(in: .whitespacesAndNewlines))\n\n"
                        }
                        if !sol.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let lang = detectCodeLanguage(sol.code)
                            body += "```\(lang)\n\(sol.code)\n```\n\n"
                        }
                        if !sol.acmCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let lang = detectCodeLanguage(sol.acmCode)
                            body += "**ACM 模式**\n\n```\(lang)\n\(sol.acmCode)\n```\n\n"
                        }
                    }
                } else {
                    body += "**解题笔记**\n\n待补充\n\n"
                }
                return body
            }
            let posSuffix = position.isEmpty ? "" : " · \(position)"
            let head = "### \(prefix)\(q.title)\n\n`\(q.displayID)` · \(q.section) · \(q.topic)\(posSuffix)\n\n" + (notes[q.id].flatMap { $0.isEmpty ? nil : "> \($0)\n\n" } ?? "")
            var body = reviewIDs.contains(q.id) ? "> 复述：一句结论、一个关键名词、一个边界。\n\n" : ""

            let allLinks = q.practiceLinks
            let keptLinks = allLinks.filter { link in
                link.isExperience ? includeExperienceLinks : includeProjectLinks
            }
            var memText = q.memorizationAnswer
            var ansText = q.answer
            if allLinks.isEmpty && (q.section == "八股" || q.section == "业务") && (!includeProjectLinks || !includeExperienceLinks) {
                ansText = InterviewPracticeLink.stripLegacyLinkageParagraphs(
                    in: ansText,
                    stripProjects: !includeProjectLinks,
                    stripExperiences: !includeExperienceLinks
                )
                if !memText.isEmpty && !excludedEntityNames.isEmpty {
                    memText = InterviewPracticeLink.stripLegacyOralTrailingMention(in: memText, excludedNames: excludedEntityNames)
                }
            }
            let hooks = keptLinks.map(\.oralHook).filter { !$0.isEmpty }
            if !memText.isEmpty && !hooks.isEmpty {
                memText += "\n\n" + hooks.joined(separator: "\n\n")
            }

            if q.hasLegacyBoundaries {
                body += "**总结**\n\n\(memText.isEmpty ? "总结待补充，可先读详细。" : memText)\n\n"
                body += "**详细**\n\n\(ansText.isEmpty ? "详细待补充。" : ansText)\n\n"
                if !q.boundaries.isEmpty { body += "**边界**\n\n" + q.boundaries.map { "- " + $0 }.joined(separator: "\n") + "\n\n" }
            } else if !memText.isEmpty {
                body += "**口述速答**\n\n\(memText)\n\n"
                body += "**详细解析**\n\n\(ansText.isEmpty ? "详细待补充。" : ansText)\n\n"
            } else {
                body += "\(ansText.isEmpty ? "答案待补充。" : ansText)\n\n"
            }
            for link in keptLinks {
                let name = link.displayName(projects: projects, experiences: experiences)
                let title = link.isExperience ? "实习/正职实战联动" : "项目实战联动"
                let missingQIDs = link.questionIDs.filter { !link.content.contains($0) }.map { "`\($0)`" }
                let qSuffix = missingQIDs.isEmpty ? "" : "（关联题号：\(missingQIDs.joined(separator: "、"))）"
                body += "**\(title)（\(name)）**：\(link.content)\(qSuffix)\n\n"
            }
            for (n, followup) in q.followups.enumerated() {
                let freq = followup.frequencyLabel.isEmpty ? "" : "（\(followup.frequencyLabel)）"
                body += "**追问 \(n + 1) · \(followup.question)**\(freq)\n\n\(followup.answer.isEmpty ? "待补充" : followup.answer)\n\n"
            }
            return head + body
        }.joined(separator: "---\n\n")
    }
    static func referenceQuestions(sessions: [InterviewSession], questions: [InterviewQuestion]) -> [InterviewQuestion] {
        var lookup = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        for session in chronological(sessions) {
            for event in session.events where !event.questionID.isEmpty {
                if case .object(let snapshot) = event.raw["reference_snapshot"], !snapshot.text("id").isEmpty { lookup[event.questionID] = InterviewQuestion(raw: snapshot) }
            }
        }
        return Array(lookup.values)
    }
    private static func chronological(_ sessions: [InterviewSession]) -> [InterviewSession] {
        func date(_ s: InterviewSession) -> Date { InterviewClock.parse(s.raw.text("finished_at")) ?? InterviewClock.parse(s.raw.text("created_at")) ?? .distantPast }
        return sessions.sorted { date($0) == date($1) ? $0.id < $1.id : date($0) < date($1) }
    }
    private static func studyNotes(_ events: [InterviewEvent]) -> [String: String] {
        var notes: [String: String] = [:]
        func brief(_ text: String) -> String { String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(160)) }
        for e in events where !e.questionID.isEmpty {
            var note = ""
            if e.disposition == "unknown" {
                note = "0 分 · 不足：尚不能独立作答。"
            } else if e.disposition == "answered" {
                note = e.score.map { "\($0) 分" } ?? "待评分"
                let missed = e.raw.strings("missed").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if !missed.isEmpty { note += " · 不足：" + brief(missed.prefix(2).joined(separator: "；")) }
                else if let score = e.score, score < 80, !e.raw.text("feedback").isEmpty { note += " · 反馈：" + brief(e.raw.text("feedback")) }
            }
            notes[e.questionID] = note // For repeated questions, show the latest attempt only.
        }
        return notes
    }
    static func memorize(session: InterviewSession, questions: [InterviewQuestion], tag: String) -> String {
        var ids = session.events.map(\.questionID).filter { !$0.isEmpty }
        if session.active { ids += session.plan?.items ?? [] }
        var seen = Set<String>(); ids = ids.filter { seen.insert($0).inserted }
        let lookup = Dictionary(uniqueKeysWithValues: referenceQuestions(sessions: [session], questions: questions).map { ($0.id, $0) })
        return frontmatter(kind: "session-memorize", date: sessionDay(session)) + "场次：`\(session.id)` · \(ids.count) 道题\n\n" + cards(ids.compactMap { lookup[$0] }, tag: tag, notes: studyNotes(session.events))
    }
    static func memorize(plan: InterviewPlan, questions: [InterviewQuestion], tag: String, day: Int? = nil) -> String {
        let lookup = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        let fresh = plan.items.filter { !plan.reviews.contains($0) }.compactMap { lookup[$0] }
        let reviews = plan.items.filter { plan.reviews.contains($0) }.compactMap { lookup[$0] }
        return frontmatter(kind: "practice-plan") + "\(plan.title)\(day.map { " · 第 \($0) 天" } ?? "")\n\n## 新练 · \(fresh.count) 题\n\n" + cards(fresh, tag: tag) + "## 复述 · \(reviews.count) 题\n\n" + cards(reviews, tag: tag, reviewIDs: plan.reviews)
    }
    static func sessionDay(_ session: InterviewSession) -> String {
        let date = InterviewClock.parse(session.raw.text("finished_at")) ?? InterviewClock.parse(session.raw.text("created_at")) ?? Date()
        return InterviewClock.day(date)
    }
    static func dailyQuestions(day: String, sessions: [InterviewSession], questions: [InterviewQuestion], lists: [InterviewMemorization] = []) -> [InterviewQuestion] {
        let completed = chronological(sessions.filter { !$0.active && sessionDay($0) == day })
        let current = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        let sessionLookup = Dictionary(uniqueKeysWithValues: referenceQuestions(sessions: completed, questions: []).map { ($0.id, $0) })
        let records: [(String, String, [InterviewQuestion])] = completed.map { session in
            let rows = session.events.compactMap { event -> InterviewQuestion? in
                guard !event.questionID.isEmpty else { return nil }
                return sessionLookup[event.questionID] ?? current[event.questionID]
            }
            return (session.raw.text("created_at"), session.id, rows)
        } + lists.filter { $0.day == day }.map { ($0.createdAt, $0.id, $0.questions) }
        return records.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }.flatMap(\.2).map { source in
            var q = source
            // Enrich old snapshots only when the detailed reference is unchanged.
            if q.memorizationAnswer.isEmpty, current[q.id]?.answer == q.answer {
                var raw = q.raw; raw["memorization_answer"] = .string(current[q.id]?.memorizationAnswer ?? "")
                q = InterviewQuestion(raw: raw)
            }
            return q
        }
    }
    // One document per sitting — an exam or a direct-memorize run. The file is
    // named for humans ("yyyy-MM-dd HH:mm 面试/背诵"); the sitting ID lives in
    // the frontmatter so the exporter can tell stale files apart.
    static func memorizeDoc(session: InterviewSession, questions: [InterviewQuestion], tag: String, projectDocs: InterviewProjectDocsRegistry = .init()) -> String {
        let ids = session.events.map(\.questionID).filter { !$0.isEmpty }
        var seen = Set<String>(); let ordered = ids.filter { seen.insert($0).inserted }
        let lookup = Dictionary(uniqueKeysWithValues: referenceQuestions(sessions: [session], questions: questions).map { ($0.id, $0) })
        let current = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        let rows = ordered.compactMap { lookup[$0] }.map { source in
            var q = source
            // Old snapshots borrow the current memorization answer only while the
            // detailed reference is unchanged.
            if q.memorizationAnswer.isEmpty, let c = current[q.id], c.answer == q.answer {
                var raw = q.raw; raw["memorization_answer"] = .string(c.memorizationAnswer)
                q = InterviewQuestion(raw: raw)
            }
            return q
        }
        let when = sittingTime(session.raw.text("finished_at").isEmpty ? session.raw.text("created_at") : session.raw.text("finished_at"))
        let banner = InterviewProjectDocs.relatedDocsBanner(for: rows, registry: projectDocs)
        let bannerBlock = banner.isEmpty ? "" : "\(banner)\n\n"
        var meta: [String] = []
        if !session.role.isEmpty { meta.append("- 岗位：\(session.role)") }
        if let avg = session.average { meta.append("- 平均分：\(String(format: "%.1f", avg))") }
        let summaryText = session.raw.text("summary").trimmingCharacters(in: .whitespacesAndNewlines)
        if !summaryText.isEmpty { meta.append("- 总评：\(summaryText)") }
        let metaBlock = meta.isEmpty ? "" : meta.joined(separator: "\n") + "\n\n"
        let head = frontmatter(kind: "daily-memorize", date: sessionDay(session), answerEdition: "summary-detail-boundary", sittingID: session.id)
            + "完整面试 · \(when) · \(rows.count) 题\n\n" + metaBlock + bannerBlock + "## 面试复盘与背诵\n\n"
        return head + cards(rows, tag: tag, notes: studyNotes(session.events))
    }
    static func freeSessionDay(_ session: FreeAIInterviewSession) -> String {
        let iso = (session.finishedAt?.isEmpty == false ? session.finishedAt! : session.createdAt)
        if let date = InterviewClock.parse(iso) { return InterviewClock.day(date) }
        return String(iso.prefix(10))
    }
    static func memorizeDoc(freeSession: FreeAIInterviewSession) -> String {
        frontmatter(kind: "free-interview-review", date: freeSessionDay(freeSession), sittingID: freeSession.id)
            + freeSession.transcriptMarkdown + "\n"
    }
    static func memorizeDoc(list: InterviewMemorization, tag: String, projectDocs: InterviewProjectDocsRegistry = .init()) -> String {
        let when = sittingTime(list.createdAt)
        let banner = InterviewProjectDocs.relatedDocsBanner(for: list.questions, registry: projectDocs)
        let bannerBlock = banner.isEmpty ? "" : "\(banner)\n\n"
        if list.isTargetedPaper {
            let isGen = list.isAIGenerated
            var meta: [String] = []
            if !list.jdSummary.isEmpty { meta.append("- \(isGen ? "出题主线" : "组卷聚焦")：\(list.jdSummary)") }
            if !list.jdRequirements.isEmpty { meta.append("- 考察维度：\(list.jdRequirements.joined(separator: "、"))") }
            if !list.jdGaps.isEmpty { meta.append("- 建议补充：\(list.jdGaps.joined(separator: "、"))") }
            let metaBlock = meta.isEmpty ? "" : meta.joined(separator: "\n") + "\n\n"
            let notes = Dictionary(uniqueKeysWithValues: list.questions.compactMap { q -> (String, String)? in
                var parts: [String] = []
                if let match = list.jdMatches[q.id] {
                    let req = match.requirement.isEmpty ? "" : "命中「\(match.requirement)」 · "
                    parts.append("契合 \(match.score) · \(req)\(match.reason)")
                }
                let rel = q.raw.strings("related_ids")
                if !rel.isEmpty {
                    parts.append("联动原题：\(rel.joined(separator: "、"))")
                }
                return parts.isEmpty ? nil : (q.id, parts.joined(separator: "｜"))
            })
            let prefix = isGen ? "AI 联动试卷" : "AI 精选试卷"
            let sectionHead = isGen ? "## AI 联动背诵" : "## AI 专项背诵"
            let head = frontmatter(kind: "daily-memorize", date: list.day, answerEdition: "summary-detail-boundary", sittingID: list.id)
                + "\(prefix) · \(list.jdTitle) · \(when) · \(list.questions.count) 题\n\n" + metaBlock + bannerBlock + "\(sectionHead)\n\n"
            return head + cards(list.questions, tag: tag, notes: notes)
        }
        let head = frontmatter(kind: "daily-memorize", date: list.day, answerEdition: "summary-detail-boundary", sittingID: list.id)
            + "直接背诵 · \(when) · \(list.questions.count) 题\n\n" + bannerBlock + "## 今日背诵\n\n"
        return head + cards(list.questions, tag: tag)
    }
    private static func sittingTime(_ iso: String) -> String {
        let parts = iso.split(separator: "T", maxSplits: 1)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].count >= 5 else { return iso }
        return "\(parts[0]) \(parts[1].prefix(5))"
    }
    static func report(_ session: InterviewSession, questions: [InterviewQuestion], pass: Int) -> String {
        let scored = session.events.filter { $0.countsTowardScore && $0.score != nil }
        let passed = scored.filter { ($0.score ?? 0) >= pass }.count
        var text = frontmatter(kind: "interview-report", date: sessionDay(session)) + "- 岗位：\(session.role)\n- 场次：`\(session.id)`\n- 时间：\(session.raw.text("created_at"))\n- 平均分：\(session.average.map { String(format: "%.1f", $0) } ?? "未评分")\n- 及格：\(passed)/\(scored.count)（\(pass) 分线）\n\n"
        if !session.raw.text("summary").isEmpty { text += "## 总评\n\n\(session.raw.text("summary"))\n\n" }
        let references = Dictionary(uniqueKeysWithValues: referenceQuestions(sessions: [session], questions: questions).map { ($0.id, $0) })
        for e in session.events {
            if e.disposition == "known" {
                if let q = references[e.questionID] { text += cards([q], tag: "") }
                else { text += "## \(e.title)\n\n" + (e.raw.text("reference_answer").isEmpty ? "" : "**答案**\n\n\(e.raw.text("reference_answer"))\n\n") }
                continue
            }
            text += "## \(e.title)\n\n- 状态：\(e.statusText)；分数：\(e.disposition == "known" ? "不计分" : e.score.map(String.init) ?? "未评分")\n\n**回答原话**\n\n\(e.responseText)\n\n**反馈**\n\n\(e.raw.text("feedback", "（未评分）"))\n\n"
            if !e.raw.strings("missed").isEmpty { text += "**失分点**\n\n" + e.raw.strings("missed").map { "- " + $0 }.joined(separator: "\n") + "\n\n" }
            if !e.raw.text("improved").isEmpty { text += "**改进说法**\n\n\(e.raw.text("improved"))\n\n" }
            if e.isFollowup && !e.raw.text("reference_answer").isEmpty { text += "**追问参考答案**\n\n\(e.raw.text("reference_answer"))\n\n" }
            if let q = references[e.questionID], !q.points.isEmpty { text += "**必要要点**\n\n\(q.points.joined(separator: "；"))\n\n" }
        }
        return text
    }
    static func safeName(_ text: String) -> String {
        let s = text.components(separatedBy: CharacterSet(charactersIn: "/\\:\n\r\0")).joined(separator: "-")
        return String(s.prefix(100)).isEmpty ? "文档" : String(s.prefix(100))
    }
}
