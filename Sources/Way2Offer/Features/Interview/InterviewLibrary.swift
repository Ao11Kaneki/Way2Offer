import Foundation

struct InterviewBundledSkill: Identifiable, Equatable {
    let id: String
    let name: String
    let description: String
    let sourceDirectory: URL
    let skillFileURL: URL
    let isSyncedToLibrary: Bool

    var displayTitle: String {
        switch id {
        case "way2offer-project-bootstrap": "项目源码建库 Skill"
        case "way2offer-experience-bootstrap": "实习/正职复盘 Skill"
        case "way2offer-import": "面经拆题导入 Skill"
        default: name
        }
    }
}

/// Editable user data lives outside the signed application and build inputs.
enum InterviewLibrary {
    static var defaultURL: URL { AppStoragePaths.defaultInterviewLibraryURL }
    static var templatesURL: URL? {
        #if SWIFT_PACKAGE
        Bundle.module.url(forResource: "InterviewAgent", withExtension: nil)
        #else
        Bundle.main.url(forResource: "InterviewAgent", withExtension: nil)
        #endif
    }
    static let defaultCodeTopLimit = 100
    static let codetopCachePath = "data/codetop-cache.json"
    static let codetopWebsiteURL = URL(string: "https://codetop.cc")!
    static let codetopRepoURL = URL(string: "https://github.com/dogxii/algoTop")!
    static let codetopOfficialAPIBase = "https://codetop.cc/api/questions/"
    static let codetopRemoteURL = URL(string: "https://raw.githubusercontent.com/dogxii/algoTop/main/public/data/codetop.json")!

    struct CodeTopCatalog: Sendable {
        let updatedAt: String
        let source: String
        let questions: [InterviewRecord]
    }

    static func demoBankURL(templates: URL? = templatesURL) -> URL? {
        templates?.appendingPathComponent("templates/demo-bank.json")
    }
    static func codetopCatalogURL(templates: URL? = templatesURL) -> URL? {
        templates?.appendingPathComponent("codetop.json")
    }
    static func loadCodeTopCatalogInfo(libraryRoot: URL? = nil, templates: URL? = templatesURL) -> CodeTopCatalog {
        let candidates = [
            libraryRoot?.appendingPathComponent(codetopCachePath),
            codetopCatalogURL(templates: templates)
        ].compactMap { $0 }
        var best: CodeTopCatalog?
        for url in candidates {
            if let data = try? Data(contentsOf: url),
               let root = try? JSONDecoder().decode(InterviewRecord.self, from: data) {
                let questions = root.records("questions")
                guard !questions.isEmpty else { continue }
                let catalog = CodeTopCatalog(
                    updatedAt: root.text("updated_at", "未知"),
                    source: root.text("source", "CodeTop"),
                    questions: questions
                )
                if let current = best {
                    if catalog.updatedAt > current.updatedAt {
                        best = catalog
                    }
                } else {
                    best = catalog
                }
            }
        }
        return best ?? CodeTopCatalog(updatedAt: "未加载", source: "CodeTop", questions: [])
    }
    static func loadCodeTopCatalog(libraryRoot: URL? = nil, templates: URL? = templatesURL) -> [InterviewRecord] {
        loadCodeTopCatalogInfo(libraryRoot: libraryRoot, templates: templates).questions
    }

    /// Parses raw `dogxii/algoTop` `codetop.json` into Way2Offer's compact catalog record.
    static func parseRemoteCodeTopJSON(_ data: Data) throws -> InterviewRecord {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let questionsMap = raw["questions"] as? [String: [String: Any]],
              let indexes = raw["indexes"] as? [String: Any],
              let overall = indexes["overall"] as? [[String: Any]], !overall.isEmpty else {
            throw InterviewError.message("远端 CodeTop 数据格式无法识别，未更新本地排名。")
        }
        let tagAlias: [String: String] = [
            "Sliding Window": "滑动窗口", "Two Pointers": "双指针", "Binary Search": "二分查找",
            "Dynamic Programming": "动态规划", "Backtracking": "回溯算法",
            "Depth-First Search": "深度优先搜索", "Breadth-First Search": "广度优先搜索",
            "Union Find": "并查集", "Trie": "字典树", "Segment Tree": "线段树",
            "Binary Indexed Tree": "树状数组", "Topological Sort": "拓扑排序",
            "Ordered Map": "有序集合", "Line Sweep": "扫描线", "Random": "随机",
            "Memoization": "记忆化搜索", "Geometry": "几何", "Brainteaser": "脑筋急转弯"
        ]
        var tagsByID: [String: String] = [:]
        if let taxonomies = raw["taxonomies"] as? [String: Any],
           let tags = taxonomies["tags"] as? [[String: Any]] {
            for tag in tags {
                if let id = tag["id"], let name = tag["name"] as? String {
                    tagsByID["\(id)"] = tagAlias[name] ?? name
                }
            }
        }
        var questionTags: [String: [String]] = [:]
        if let tagIndex = indexes["tags"] as? [String: [[String: Any]]] {
            for (tid, entries) in tagIndex {
                let tagName = tagsByID[tid] ?? tid
                for entry in entries {
                    if let qid = entry["questionId"] {
                        let key = "\(qid)"
                        if !(questionTags[key]?.contains(tagName) ?? false) {
                            questionTags[key, default: []].append(tagName)
                        }
                    }
                }
            }
        }
        let levelMap = [1: "简单", 2: "中等", 3: "困难"]
        var items: [InterviewValue] = []
        items.reserveCapacity(overall.count)
        for (offset, entry) in overall.enumerated() {
            guard let qid = entry["questionId"], let q = questionsMap["\(qid)"] else { continue }
            let title = (q["title"] as? String ?? "").importTrimmed
            guard !title.isEmpty else { continue }
            let displayID = (q["displayId"] as? String ?? "").importTrimmed
            let level = levelMap[q["level"] as? Int ?? 2] ?? "中等"
            let slug = (q["slug"] as? String ?? "").importTrimmed
            let topic = questionTags["\(qid)"]?.first ?? "算法基础"
            var rec: InterviewRecord = [
                "codetop_rank": .number(Double(offset + 1)),
                "leetcode_id": .string(displayID),
                "title": .string(title),
                "difficulty": .string(level),
                "topic": .string(topic)
            ]
            if !slug.isEmpty && !displayID.hasPrefix("补充题") {
                rec["slug"] = .string(slug)
            }
            items.append(.object(rec))
        }
        guard !items.isEmpty else {
            throw InterviewError.message("远端 CodeTop 数据为空，未更新本地排名。")
        }
        let updatedAt = String((raw["generatedAt"] as? String ?? "").prefix(10))
        return [
            "version": .number(1),
            "source": .string("CodeTop (codetop.cc / dogxii/algoTop)"),
            "updated_at": .string(updatedAt.isEmpty ? InterviewClock.day() : updatedAt),
            "questions": .array(items)
        ]
    }

    /// Parses paginated JSON payloads fetched directly from `https://codetop.cc/api/questions/`.
    static func parseOfficialCodeTopPages(_ pages: [[String: Any]], existingTopics: [String: String] = [:]) throws -> InterviewRecord {
        let levelMap = [1: "简单", 2: "中等", 3: "困难"]
        var items: [InterviewValue] = []
        var rank = 0
        for page in pages {
            guard let list = page["list"] as? [[String: Any]] else { continue }
            for entry in list {
                guard let lc = entry["leetcode"] as? [String: Any] else { continue }
                let title = (lc["title"] as? String ?? "").importTrimmed
                guard !title.isEmpty else { continue }
                rank += 1
                let displayID = (lc["frontend_question_id"] as? String ?? "").importTrimmed
                let level = levelMap[lc["level"] as? Int ?? 2] ?? "中等"
                let slug = (lc["slug_title"] as? String ?? "").importTrimmed
                let expand = (lc["expand"] as? Bool) ?? false
                let topic = existingTopics[displayID] ?? existingTopics[title] ?? "算法基础"
                var rec: InterviewRecord = [
                    "codetop_rank": .number(Double(rank)),
                    "leetcode_id": .string(displayID),
                    "title": .string(title),
                    "difficulty": .string(level),
                    "topic": .string(topic)
                ]
                if !slug.isEmpty {
                    if expand && slug.hasPrefix("http") {
                        rec["external_url"] = .string(slug)
                    } else if !expand {
                        rec["slug"] = .string(slug)
                    }
                }
                items.append(.object(rec))
            }
        }
        guard !items.isEmpty else {
            throw InterviewError.message("CodeTop 官网返回数据为空，未更新本地排名。")
        }
        return [
            "version": .number(1),
            "source": .string("CodeTop 官网 (codetop.cc)"),
            "updated_at": .string(InterviewClock.day()),
            "questions": .array(items)
        ]
    }

    /// Lists all Agent Skills bundled inside the application package so any user can
    /// inspect, copy, or install them into external Agents without cloning the repo.
    static func bundledSkills(libraryRoot: URL? = nil, templates: URL? = templatesURL) -> [InterviewBundledSkill] {
        guard let skillsDir = templates?.appendingPathComponent(".agents/skills") else { return [] }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: skillsDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return entries.compactMap { folder -> InterviewBundledSkill? in
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
            let skillFile = folder.appendingPathComponent("SKILL.md")
            guard fm.fileExists(atPath: skillFile.path),
                  let data = try? Data(contentsOf: skillFile),
                  let text = String(data: data, encoding: .utf8) else { return nil }
            let id = folder.lastPathComponent
            let meta = parseSkillFrontmatter(text)
            let synced: Bool
            if let libraryRoot {
                let targetDir = libraryRoot.appendingPathComponent(".agents/skills/\(id)")
                synced = isSkillDirectorySynced(source: folder, target: targetDir)
            } else {
                synced = false
            }
            return InterviewBundledSkill(
                id: id,
                name: meta.name.isEmpty ? id : meta.name,
                description: meta.description,
                sourceDirectory: folder,
                skillFileURL: skillFile,
                isSyncedToLibrary: synced
            )
        }.sorted { lhs, rhs in
            if lhs.id == "way2offer-project-bootstrap" { return true }
            if rhs.id == "way2offer-project-bootstrap" { return false }
            return lhs.id < rhs.id
        }
    }

    /// Installs a bundled Skill folder into an external Agent's skills directory
    /// (e.g. `~/.agents/skills`, `~/.claude/skills`, `~/.codex/skills`, or `<project>/.agents/skills`).
    @discardableResult
    static func installBundledSkill(_ skill: InterviewBundledSkill, intoSkillsDirectory directory: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(skill.id)
        let staging = directory.appendingPathComponent(".\(skill.id)-" + UUID().uuidString)
        defer { try? fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)

        let canonicalSrc = skill.sourceDirectory.resolvingSymlinksInPath().standardizedFileURL
        let srcPrefix = canonicalSrc.path.hasSuffix("/") ? canonicalSrc.path : canonicalSrc.path + "/"
        guard let enumerator = fm.enumerator(at: canonicalSrc, includingPropertiesForKeys: [.isDirectoryKey], options: []) else {
            throw InterviewError.message("无法读取内置 Skill 目录。")
        }
        for case let file as URL in enumerator {
            if (try file.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true { continue }
            let resolved = file.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(srcPrefix) else { continue }
            let relative = String(resolved.path.dropFirst(srcPrefix.count))
            if relative.contains("__pycache__") || relative.hasSuffix(".pyc") || file.lastPathComponent == ".DS_Store" { continue }
            let target = staging.appendingPathComponent(relative)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: resolved).write(to: target, options: .atomic)
        }
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: destination)
        }
        return destination
    }

    private static func parseSkillFrontmatter(_ markdown: String) -> (name: String, description: String) {
        let lines = markdown.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return ("", "") }
        var name = ""
        var description = ""
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" { break }
            if trimmed.hasPrefix("name:") {
                name = trimmed.dropFirst("name:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            } else if trimmed.hasPrefix("description:") {
                description = trimmed.dropFirst("description:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            }
        }
        return (name, description)
    }
    private static func isSkillDirectorySynced(source: URL, target: URL) -> Bool {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: source, includingPropertiesForKeys: [.isDirectoryKey], options: []) else {
            return false
        }
        var checkedAny = false
        for case let file as URL in enumerator {
            guard (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else { continue }
            let relative = String(file.path.dropFirst(source.path.count + 1))
            if relative.contains("__pycache__") || relative.hasSuffix(".pyc") || file.lastPathComponent == ".DS_Store" { continue }
            checkedAny = true
            let dest = target.appendingPathComponent(relative)
            guard let srcData = try? Data(contentsOf: file),
                  let dstData = try? Data(contentsOf: dest),
                  srcData == dstData else {
                return false
            }
        }
        return checkedAny
    }

    /// Materializes any missing bundled Agent template files (e.g. newly added Skills, profiles,
    /// or schemas after an app upgrade) without overwriting existing files or touching user data.
    @discardableResult
    static func syncMissingAgentTemplates(in destination: URL, templates: URL? = templatesURL) -> Int {
        guard let templates else { return 0 }
        let fm = FileManager.default
        guard fm.fileExists(atPath: destination.appendingPathComponent(AppStoragePaths.interviewBankPath).path),
              let enumerator = fm.enumerator(at: templates, includingPropertiesForKeys: [.isDirectoryKey], options: []) else {
            return 0
        }
        var added = 0
        for case let file as URL in enumerator {
            guard (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else { continue }
            let relative = String(file.path.dropFirst(templates.path.count + 1))
            if relative.contains("__pycache__") || relative.hasSuffix(".pyc") || file.lastPathComponent == ".DS_Store" { continue }
            if relative.hasPrefix("data/") || relative.hasPrefix("练习记录/") || relative.hasPrefix("面经/") { continue }
            let target = destination.appendingPathComponent(relative)
            guard !fm.fileExists(atPath: target.path), let incoming = try? Data(contentsOf: file) else { continue }
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try incoming.write(to: target, options: .atomic)
                added += 1
            } catch {
                continue
            }
        }
        return added
    }

    /// Safely refreshes bundled Agent rules, Skills, Schemas and CLI tools inside
    /// an existing user library without touching `data/`, `练习记录/` or `面经/`.
    @discardableResult
    static func refreshAgentTemplates(in destination: URL, templates: URL? = templatesURL) throws -> Int {
        guard let templates else { throw InterviewError.message("应用缺少资料库说明资源，请重新安装完整应用。") }
        let fm = FileManager.default
        guard fm.fileExists(atPath: destination.appendingPathComponent(AppStoragePaths.interviewBankPath).path) else {
            throw InterviewError.message("资料库尚未初始化，无法更新规则模板。")
        }
        let archive = destination.appendingPathComponent("legacy/模板更新前-" + InterviewClock.identifier())
        let enumerator = fm.enumerator(at: templates, includingPropertiesForKeys: [.isDirectoryKey], options: [])!
        var updatedCount = 0
        for case let file as URL in enumerator {
            if (try file.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true { continue }
            let relative = String(file.path.dropFirst(templates.path.count + 1))
            if relative.contains("__pycache__") || relative.hasSuffix(".pyc") || file.lastPathComponent == ".DS_Store" { continue }
            // Never touch user data folders.
            if relative.hasPrefix("data/") || relative.hasPrefix("练习记录/") || relative.hasPrefix("面经/") { continue }
            let target = destination.appendingPathComponent(relative)
            let incoming = try Data(contentsOf: file)
            if fm.fileExists(atPath: target.path) {
                if (try? Data(contentsOf: target)) == incoming { continue }
                let archived = archive.appendingPathComponent(relative)
                try fm.createDirectory(at: archived.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: target, to: archived)
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try incoming.write(to: target, options: .atomic)
            updatedCount += 1
        }
        return updatedCount
    }
    static func validate(_ bank: InterviewRecord) throws {
        guard case .array(let projectValues) = bank["projects"], case .array(let values) = bank["questions"] else {
            throw InterviewError.message("题库需要 projects 和 questions 数组。请让 Agent 按 AGENT.md 修复后刷新。")
        }
        let projects = projectValues.map(\.object); let projectIDs = projects.map { $0.text("id") }
        guard projects.allSatisfy({ !$0.text("id").isEmpty && !$0.text("name").isEmpty }), Set(projectIDs).count == projectIDs.count else {
            throw InterviewError.message("项目编号或名称为空，或项目编号重复。")
        }
        var experienceIDs = Set<String>()
        if let expValue = bank["experiences"] {
            guard case .array(let expValues) = expValue else {
                throw InterviewError.message("experiences 必须是实习/正职对象数组。")
            }
            let experiences = expValues.map(\.object)
            let idsList = experiences.map { $0.text("id") }
            guard experiences.allSatisfy({ exp in
                let kind = exp.text("kind")
                let validKind = kind.isEmpty || kind == "internship" || kind == "full_time"
                return !exp.text("id").isEmpty && !exp.text("name").isEmpty && validKind
            }), Set(idsList).count == idsList.count else {
                throw InterviewError.message("实习/正职编号或名称为空、编号重复，或类型无效（仅支持 internship/full_time）。")
            }
            experienceIDs = Set(idsList)
        }
        var ids = Set<String>(), entityRanks: [String: Set<Int>] = [:], entityNumbers: [String: Set<Int>] = [:]
        for value in values {
            let q = value.object; let id = q.text("id")
            guard !id.isEmpty, !q.text("title").isEmpty, ids.insert(id).inserted,
                  ["实习/正职", "项目", "八股", "业务", "算法"].contains(q.text("section")) else {
                throw InterviewError.message("题目格式不正确：\(id.isEmpty ? "无题号" : id)。请检查题号、题干、分区和 answer 文本。")
            }
            if q.text("section") == "算法" {
                if let set = q["algorithm_set"] {
                    guard case .string(let text) = set, text.importTrimmed.count <= 80 else {
                        throw InterviewError.message("\(id) 的算法题单名称无效。")
                    }
                }
                if q["codetop_rank"] != nil, InterviewQuestion(raw: q).codetopRank == nil {
                    throw InterviewError.message("\(id) 的 codetop_rank 必须是正整数。")
                }
                if let solutions = q["solutions"] {
                    guard case .array(let entries) = solutions, entries.allSatisfy({ entry in
                        guard case .object(let obj) = entry else { return false }
                        guard case .string(let name) = obj["name"], !name.importTrimmed.isEmpty else { return false }
                        if let code = obj["code"] { guard case .string = code else { return false } }
                        if let note = obj["note"] { guard case .string = note else { return false } }
                        return true
                    }) else {
                        throw InterviewError.message("\(id) 的 solutions 格式无效，每条解法必须包含非空方法名 name。")
                    }
                }
            } else if q["answer"] != .string(q.text("answer")) {
                throw InterviewError.message("\(id) 缺少答案文本。")
            }
            if q.text("section") == "项目" && !projectIDs.contains(q.text("project_id")) {
                throw InterviewError.message("\(id) 的 project_id 没有在 projects 中注册。")
            }
            if q.text("section") == "实习/正职" && !experienceIDs.contains(q.text("experience_id")) {
                throw InterviewError.message("\(id) 的 experience_id 没有在 experiences 中注册。")
            }
            let entityKey = q.text("section") + ":" + (q.text("section") == "实习/正职" ? q.text("experience_id") : q.text("project_id"))
            if q["interview_rank"] != nil {
                guard let rank = InterviewQuestion(raw: q).interviewRank,
                      entityRanks[entityKey, default: []].insert(rank).inserted else {
                    throw InterviewError.message("\(id) 的 interview_rank 必须是所属项目/经历内唯一的正整数（不超过2147483647）。")
                }
            }
            if q["display_number"] != nil {
                guard let number = InterviewQuestion(raw: q).displayNumber, id.lastIndex(of: "-") != nil,
                      entityNumbers[entityKey, default: []].insert(number).inserted else {
                    throw InterviewError.message("\(id) 的 display_number 必须是所属项目/经历内唯一的正整数（不超过2147483647），题号须包含前缀。")
                }
            }
            if let reset = q["frequency_reset_at"], case .string = reset {} else if q["frequency_reset_at"] != nil {
                throw InterviewError.message("\(id) 的 frequency_reset_at 必须是文本。")
            }
            if let answer = q["memorization_answer"], case .string = answer {} else if q["memorization_answer"] != nil {
                throw InterviewError.message("\(id) 的 memorization_answer 必须是文本。")
            }
            for key in ["key_points", "boundaries", "aliases", "related_ids", "seen_in", "archived_seen_in", "personal_seen_in"] where q[key] != nil {
                guard case .array(let entries) = q[key], entries.allSatisfy({ if case .string = $0 { true } else { false } }) else {
                    throw InterviewError.message("\(id) 的 \(key) 必须是文本数组。")
                }
            }
            if let followups = q["followups"] {
                guard case .array(let entries) = followups, entries.allSatisfy({ v in
                    if case .string = v { return true }
                    return !v.object.text("q").isEmpty && !v.object.text("a").isEmpty
                }) else { throw InterviewError.message("\(id) 的 followups 应为问题与答案对象数组。") }
            }
        }
        try validateMemorizationBank(bank)
        try InterviewBankCatalog.validateCatalog(in: bank)
    }
    static func validateMemorizationBank(_ bank: InterviewRecord) throws {
        guard let value = bank["memorization_bank_ids"] else { return }
        let known = Set(bank.records("questions").map { $0.text("id") })
        guard case .array(let items) = value, items.allSatisfy({ if case .string(let id) = $0 { return known.contains(id) }; return false }), Set(items.map(\.text)).count == items.count else {
            throw InterviewError.message("背诵题库包含重复、无效或已不存在的题号，请刷新检查。")
        }
    }
    static func removingBusinessSection(from original: InterviewRecord) throws -> InterviewRecord {
        var questions = original.records("questions")
        guard questions.contains(where: { $0.text("section") == "业务" }) else { return original }
        var catalog = InterviewBankCatalog.catalog(in: original)
        for index in questions.indices where questions[index].text("section") == "业务" {
            let topic = questions[index].text("topic")
            let subject = topic.components(separatedBy: "/")[0]
            let valid = InterviewBankCatalog.validTopicName(subject)
            let theme = valid ? subject : "业务场景设计"
            if !catalog.values.flatMap({ $0 }).contains(theme) {
                let family = catalog[theme] != nil ? theme : "场景设计"
                catalog[family, default: []].append(theme)
            }
            questions[index]["section"] = .string("八股")
            questions[index]["project_id"] = .null
            if !valid { questions[index]["topic"] = .string(theme + (topic.isEmpty ? "" : "/" + topic)) }
        }
        var bank = original
        bank["questions"] = .array(questions.map(InterviewValue.object))
        bank["topic_catalog"] = .object(catalog.mapValues(InterviewValue.strings))
        try validate(bank)
        return bank
    }
    /// Strips any cumulative interview frequency fields from algorithm questions.
    /// CodeTop seeding is explicitly controlled by the user via `applyCodeTopSelection`
    /// so empty libraries and onboarding/demo flows remain untouched until the user chooses Top N.
    static func migratingAlgorithmBank(from original: InterviewRecord, templates: URL? = templatesURL) throws -> InterviewRecord {
        var bank = original
        var questions = bank.records("questions")
        var changed = false
        for index in questions.indices where questions[index].text("section") == "算法" {
            for field in ["seen_in", "archived_seen_in", "frequency_reset_at", "method_summary"] where questions[index][field] != nil {
                questions[index].removeValue(forKey: field)
                changed = true
            }
        }
        guard changed else { return original }
        bank["questions"] = .array(questions.map(InterviewValue.object))
        try validate(bank)
        return bank
    }

    /// Applies user-selected CodeTop Top-N range: adds missing Top-N problems (merging with matching
    /// existing algorithm cards), strips algorithm frequency fields, and safely trims unannotated
    /// auto-seeded `CT-*` cards beyond Top N while preserving any card with notes or bookmarks.
    static func applyCodeTopSelection(
        to original: InterviewRecord,
        topN: Int,
        activeSessionQuestionIDs: Set<String> = [],
        libraryRoot: URL? = nil,
        templates: URL? = templatesURL
    ) throws -> (bank: InterviewRecord, added: Int, removed: Int, keptWithNotes: Int) {
        let catalog = loadCodeTopCatalog(libraryRoot: libraryRoot, templates: templates)
        guard !catalog.isEmpty else {
            throw InterviewError.message("应用缺少 CodeTop 内置题库资源，请重新安装完整应用。")
        }
        guard topN >= 0, topN <= catalog.count else {
            throw InterviewError.message("请输入 0 到 \(catalog.count) 之间的名次。")
        }

        var bank = original
        var questions = bank.records("questions")
        let memorizationIDs = Set(bank.strings("memorization_bank_ids"))
        var changed = false
        var added = 0
        var removed = 0
        var keptWithNotes = 0

        for index in questions.indices where questions[index].text("section") == "算法" {
            for field in ["seen_in", "archived_seen_in", "frequency_reset_at", "method_summary"] where questions[index][field] != nil {
                questions[index].removeValue(forKey: field)
                changed = true
            }
        }

        var existingIDs = Set(questions.map { $0.text("id") })
        var matchedIndices = Set<Int>()

        func normalizeTitle(_ raw: String) -> String {
            let trimmed = raw.components(separatedBy: CharacterSet(charactersIn: "（("))[0]
            return InterviewImportIndex.normalized(trimmed)
                .replacingOccurrences(of: "缓存机制", with: "缓存")
                .replacingOccurrences(of: "翻转", with: "反转")
        }

        for item in catalog.prefix(topN) {
            let rank = item.integer("codetop_rank", 0)
            guard rank > 0 else { continue }
            let title = item.text("title").importTrimmed
            let leetcodeID = item.text("leetcode_id").importTrimmed
            let difficulty = item.text("difficulty").importTrimmed
            let topic = item.text("topic", "算法基础").importTrimmed
            let slug = item.text("slug").importTrimmed
            let externalURL = item.text("external_url").importTrimmed
            let normTarget = normalizeTitle(title)

            if let matchIndex = questions.indices.first(where: { idx in
                guard !matchedIndices.contains(idx), questions[idx].text("section") == "算法" else { return false }
                let q = questions[idx]
                if !leetcodeID.isEmpty && q.text("leetcode_id").importTrimmed == leetcodeID { return true }
                let candidates = [q.text("title")] + q.strings("aliases")
                return candidates.contains { normalizeTitle($0) == normTarget }
            }) {
                var q = questions[matchIndex]
                q["title"] = .string(title)
                q["codetop_rank"] = .number(Double(rank))
                if !leetcodeID.isEmpty { q["leetcode_id"] = .string(leetcodeID) }
                if !difficulty.isEmpty { q["difficulty"] = .string(difficulty) }
                if !slug.isEmpty { q["slug"] = .string(slug) }
                if !externalURL.isEmpty { q["external_url"] = .string(externalURL) }
                q["algorithm_set"] = .string("CodeTop")
                if q["solutions"] == nil { q["solutions"] = .array([]) }
                if q != questions[matchIndex] {
                    questions[matchIndex] = q
                    changed = true
                }
                matchedIndices.insert(matchIndex)
            } else {
                var candidateID = String(format: "CT-%03d", rank)
                var suffix = 1
                while existingIDs.contains(candidateID) {
                    candidateID = String(format: "CT-%03d-%d", rank, suffix)
                    suffix += 1
                }
                var card: InterviewRecord = [
                    "id": .string(candidateID),
                    "title": .string(title),
                    "section": .string("算法"),
                    "project_id": .null,
                    "topic": .string(topic),
                    "algorithm_set": .string("CodeTop"),
                    "codetop_rank": .number(Double(rank)),
                    "leetcode_id": .string(leetcodeID),
                    "difficulty": .string(difficulty),
                    "solutions": .array([])
                ]
                if !slug.isEmpty { card["slug"] = .string(slug) }
                if !externalURL.isEmpty { card["external_url"] = .string(externalURL) }
                questions.append(card)
                existingIDs.insert(candidateID)
                matchedIndices.insert(questions.count - 1)
                added += 1
                changed = true
            }
        }

        // Safely prune auto-seeded CT-* cards above topN only if untouched by the user.
        var pruned: [InterviewRecord] = []
        pruned.reserveCapacity(questions.count)
        for q in questions {
            let model = InterviewQuestion(raw: q)
            if model.isAlgorithm, model.id.hasPrefix("CT-"), let rank = model.codetopRank, rank > topN {
                let hasUserData = !model.solutions.isEmpty
                    || memorizationIDs.contains(model.id) || activeSessionQuestionIDs.contains(model.id)
                if hasUserData {
                    keptWithNotes += 1
                    pruned.append(q)
                } else {
                    removed += 1
                    changed = true
                }
            } else {
                pruned.append(q)
            }
        }
        questions = pruned

        if bank.integer("codetop_top_n", -1) != topN {
            bank["codetop_top_n"] = .number(Double(topN))
            changed = true
        }
        if bank.integer("codetop_seeded_version", 0) < 1 {
            bank["codetop_seeded_version"] = .number(1)
            changed = true
        }

        if changed {
            bank["questions"] = .array(questions.map(InterviewValue.object))
            try validate(bank)
        }
        return (bank, added, removed, keptWithNotes)
    }
    static func prepare(at destination: URL = defaultURL, importing source: URL? = nil, templates: URL? = templatesURL) throws {
        let fm = FileManager.default
        let bankPath = destination.appendingPathComponent("data/bank.json")
        // Never reseed, merge, or overwrite an existing library during upgrades.
        if fm.fileExists(atPath: bankPath.path) { return }
        if fm.fileExists(atPath: destination.path) {
            let entries = (try fm.contentsOfDirectory(atPath: destination.path)).filter { $0 != ".DS_Store" }
            if !entries.isEmpty {
                throw InterviewError.message("资料库目录已有文件但缺少题库，未覆盖。请检查资料目录。")
            }
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".InterviewLibrary-" + UUID().uuidString)
        defer { try? fm.removeItem(at: staging) }
        if let source {
            guard fm.fileExists(atPath: source.appendingPathComponent("data/bank.json").path) else {
                throw InterviewError.message("原面试资料目录不可用，未创建空库。请恢复原目录后重新打开应用。")
            }
            try fm.copyItem(at: source, to: staging)
        } else {
            try fm.createDirectory(at: staging.appendingPathComponent("data"), withIntermediateDirectories: true)
            try Data("{\"schema_version\":1,\"projects\":[],\"questions\":[],\"interviews\":[]}".utf8).write(to: staging.appendingPathComponent("data/bank.json"))
            try Data("{\"default_role\":\"后端工程师\",\"questions_per_session\":24,\"pass_score\":60,\"memorize_dir\":\"\"}".utf8).write(to: staging.appendingPathComponent("data/coach-config.json"))
        }
        let repo = InterviewRepository(root: staging)
        var bank = try repo.read("data/bank.json"); try validate(bank)
        if let source {
            var projects = bank.records("projects")
            for i in projects.indices {
                let sourceRoot = projects[i].text("source_root")
                if !sourceRoot.isEmpty && !sourceRoot.hasPrefix("/") {
                    projects[i]["source_root"] = .string(source.appendingPathComponent(sourceRoot).standardizedFileURL.path)
                }
                let docsRoot = projects[i].text("docs_root")
                if !docsRoot.isEmpty {
                    let docsURL = (docsRoot.hasPrefix("/") ? URL(fileURLWithPath: docsRoot) : source.appendingPathComponent(docsRoot)).standardizedFileURL
                    if !docsURL.path.hasPrefix(source.standardizedFileURL.path + "/"), fm.fileExists(atPath: docsURL.path) {
                        let local = "项目/\(InterviewDocuments.safeName(projects[i].text("name")))/学习文档"
                        let target = staging.appendingPathComponent(local)
                        if !fm.fileExists(atPath: target.path) {
                            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                            try fm.copyItem(at: docsURL, to: target)
                        }
                        projects[i]["docs_root"] = .string(local)
                    }
                }
            }
            bank["projects"] = .array(projects.map { .object($0) }); bank["schema_version"] = .number(1)
            try repo.write(bank, path: "data/bank.json")
        }
        guard let templates else { throw InterviewError.message("应用缺少资料库说明资源，请重新安装完整应用。") }
        let archive = staging.appendingPathComponent("legacy/迁移前提示词")
        let canonicalTemplates = templates.resolvingSymlinksInPath().standardizedFileURL
        let templatesPrefix = canonicalTemplates.path.hasSuffix("/") ? canonicalTemplates.path : canonicalTemplates.path + "/"
        guard let enumerator = fm.enumerator(at: canonicalTemplates, includingPropertiesForKeys: [.isDirectoryKey], options: []) else {
            throw InterviewError.message("无法读取资料库内置模板目录。")
        }
        for case let file as URL in enumerator {
            let name = file.lastPathComponent
            if name == ".DS_Store" || name == "__pycache__" || file.pathExtension.lowercased() == "pyc" {
                if (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if (try file.resourceValues(forKeys: [.isDirectoryKey])).isDirectory == true { continue }
            let resolvedFile = file.resolvingSymlinksInPath().standardizedFileURL
            guard resolvedFile.path.hasPrefix(templatesPrefix) else { continue }
            let relative = String(resolvedFile.path.dropFirst(templatesPrefix.count))
            let target = staging.appendingPathComponent(relative)
            if fm.fileExists(atPath: target.path) {
                let archived = archive.appendingPathComponent(relative)
                try fm.createDirectory(at: archived.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: archived.path) {
                    try fm.removeItem(at: archived)
                }
                try fm.moveItem(at: target, to: archived)
            }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: resolvedFile, to: target)
        }
        let manifest: InterviewRecord = ["library_version": .number(1), "migrated_at": .string(InterviewClock.timestamp()), "previous_location": .string(source?.path ?? ""), "note": .string("题库为运行时资料；更新后在软件内刷新，无需构建。项目源码位置以 bank.json projects.source_root 为准。")]
        try? fm.removeItem(at: repo.url("资料库信息.json"))
        try repo.write(manifest, path: "资料库信息.json", create: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) } // Empty directory only.
        try fm.moveItem(at: staging, to: destination)
    }
}

struct InterviewLibraryDocument: Identifiable {
    let url: URL
    let path: String
    let category: String
    var id: String { path }
    var title: String { url.deletingPathExtension().lastPathComponent }
    static func list(in root: URL) -> [Self] {
        guard let files = FileManager.default.enumerator(atPath: root.path) else { return [] }
        return files.compactMap { value -> Self? in
            guard let path = value as? String else { return nil }
            let url = root.appendingPathComponent(path)
            guard ["md", "txt", "pdf", "png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) else { return nil }
            let category: String
            if path.hasPrefix("项目/") || path.hasPrefix("候选人/") { category = "项目资料" }
            else if path.hasPrefix("面经/原文/") { category = "面经原文" }
            else if ["AGENT.md", "AGENTS.md", "CLAUDE.md", "GEMINI.md", "资料格式.md", "README.md"].contains(path) { category = "Agent 指南" }
            else { return nil }
            return Self(url: url, path: path, category: category)
        }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }
}
