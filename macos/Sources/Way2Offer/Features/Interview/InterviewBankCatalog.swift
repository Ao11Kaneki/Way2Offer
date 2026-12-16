import Foundation
import CryptoKit

struct InterviewBankGroup: Hashable, Identifiable {
    let id: String
    let section: String
    let title: String
    var folder: String {
        switch section {
        case "实习/正职": "实习正职题库-" + InterviewBankCatalog.component(title)
        case "项目": "项目题库-" + InterviewBankCatalog.component(title)
        case "八股": "八股题库-" + InterviewBankCatalog.component(title)
        default: section + "题库"
        }
    }
}

enum InterviewBankCatalog {
    static let sections = ["实习/正职", "项目", "八股", "算法"]
    static let topics: [String: [String]] = {
        guard let url = InterviewLibrary.templatesURL?.appendingPathComponent("topics.json"),
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return value
    }()
    static func catalog(in bank: InterviewRecord) -> [String: [String]] {
        guard let value = bank["topic_catalog"] else { return topics }
        return value.object.mapValues { $0.list.map(\.text) }
    }
    static func groupOrder(in bank: InterviewRecord) -> [String] {
        bank.strings("group_order")
    }
    static func questionOrder(in bank: InterviewRecord) -> [String: [String]] {
        guard let value = bank["question_order"] else { return [:] }
        return value.object.mapValues { $0.list.map(\.text) }
    }
    static func topicKey(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    static func validTopicName(_ value: String) -> Bool {
        !value.isEmpty && value == value.trimmingCharacters(in: .whitespacesAndNewlines) &&
        value.rangeOfCharacter(from: .controlCharacters.union(CharacterSet(charactersIn: "/\\"))) == nil
    }
    static func validateCatalog(_ catalog: [String: [String]]) throws {
        let familyKeys = catalog.keys.map(topicKey)
        guard catalog.keys.allSatisfy({ validTopicName($0) && $0 != "其他" }), Set(familyKeys).count == familyKeys.count else {
            throw InterviewError.message("八股大类名称不能为空或重复，不能包含斜杠、换行或使用保留名称“其他”。")
        }
        var subjects = Set<String>()
        for (family, values) in catalog {
            for value in values {
                let key = topicKey(value)
                guard validTopicName(value), subjects.insert(key).inserted,
                      !familyKeys.contains(key) || key == topicKey(family) else {
                    throw InterviewError.message("技术主题不能为空、重复或与其他大类重名，不能包含斜杠或换行。")
                }
            }
        }
    }
    static func validateCatalog(in bank: InterviewRecord) throws {
        guard let value = bank["topic_catalog"] else { return }
        guard case .object(let families) = value, families.values.allSatisfy({ value in
            if case .array(let items) = value { return items.allSatisfy { if case .string = $0 { true } else { false } } }; return false
        }) else { throw InterviewError.message("topic_catalog 必须是八股大类到技术主题数组的目录。") }
        try validateCatalog(catalog(in: bank))
    }
    static func group(
        _ q: InterviewQuestion,
        projects: [InterviewRecord],
        experiences: [InterviewRecord] = [],
        catalog: [String: [String]] = topics
    ) -> InterviewBankGroup {
        if q.section == "实习/正职" {
            let name = experiences.first { $0.text("id") == q.experience }?.text("name") ?? q.experience
            return InterviewBankGroup(id: "experience:" + q.experience, section: q.section, title: name)
        }
        if q.section == "项目" {
            let name = projects.first { $0.text("id") == q.project }?.text("name") ?? q.project
            return InterviewBankGroup(id: "project:" + q.project, section: q.section, title: name)
        }
        let title = q.section == "八股" ? InterviewDocuments.topicFamily(q.topic, catalog: catalog) : q.section
        return InterviewBankGroup(id: q.section + ":" + title, section: q.section, title: title)
    }
    static func groups(
        _ questions: [InterviewQuestion],
        projects: [InterviewRecord],
        experiences: [InterviewRecord] = [],
        catalog: [String: [String]] = topics,
        groupOrder: [String] = []
    ) -> [InterviewBankGroup] {
        let rankMap = Dictionary(groupOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(questions.map { group($0, projects: projects, experiences: experiences, catalog: catalog) }).sorted {
            let order = sections
            let left = order.firstIndex(of: $0.section) ?? 5, right = order.firstIndex(of: $1.section) ?? 5
            if left != right { return left < right }
            let lRank = rankMap[$0.id] ?? Int.max
            let rRank = rankMap[$1.id] ?? Int.max
            if lRank != rRank { return lRank < rRank }
            return $0.title == $1.title ? $0.id < $1.id : $0.title < $1.title
        }
    }
    static func ranked(_ questions: [InterviewQuestion], customOrder: [String] = []) -> [InterviewQuestion] {
        let frequencyOrder = questions.sorted { a, b in
            if a.isAlgorithm && b.isAlgorithm {
                let left = a.codetopRank ?? Int.max, right = b.codetopRank ?? Int.max
                if left != right { return left < right }
                let leftHot = a.hot100Rank ?? Int.max, rightHot = b.hot100Rank ?? Int.max
                return leftHot == rightHot ? a.id.localizedStandardCompare(b.id) == .orderedAscending : leftHot < rightHot
            }
            if a.personalSeen != b.personalSeen { return a.personalSeen > b.personalSeen }
            return a.seen == b.seen ? a.id.localizedStandardCompare(b.id) == .orderedAscending : a.seen > b.seen
        }
        let scopedEntities = Dictionary(grouping: frequencyOrder.filter(\.isScopedEntity), by: { $0.section + ":" + $0.entityID })
            .mapValues { rows in
                rows.sorted { a, b in
                    if a.personalSeen != b.personalSeen { return a.personalSeen > b.personalSeen }
                    if a.seen != b.seen { return a.seen > b.seen }
                    let left = a.displayNumber ?? a.interviewRank ?? Int.max, right = b.displayNumber ?? b.interviewRank ?? Int.max
                    return left == right ? a.id.localizedStandardCompare(b.id) == .orderedAscending : left < right
                }
            }
        let algorithms = frequencyOrder.filter(\.isAlgorithm).sorted { a, b in
            let left = a.codetopRank ?? Int.max, right = b.codetopRank ?? Int.max
            if left != right { return left < right }
            let leftHot = a.hot100Rank ?? Int.max, rightHot = b.hot100Rank ?? Int.max
            return leftHot == rightHot ? a.id.localizedStandardCompare(b.id) == .orderedAscending : leftHot < rightHot
        }
        // Keep each entity's and algorithm's slots in a mixed pool; compare ranks within each section.
        var offsets: [String: Int] = [:]
        var algorithmOffset = 0
        let defaultRanked = frequencyOrder.map { question in
            if question.isAlgorithm {
                let row = algorithms[algorithmOffset]
                algorithmOffset += 1
                return row
            }
            let key = question.section + ":" + question.entityID
            guard question.isScopedEntity, let rows = scopedEntities[key] else { return question }
            let offset = offsets[key, default: 0]
            offsets[key] = offset + 1
            return rows[offset]
        }
        guard !customOrder.isEmpty else { return defaultRanked }
        let byID = Dictionary(uniqueKeysWithValues: defaultRanked.map { ($0.id, $0) })
        var placed = Set<String>()
        var result: [InterviewQuestion] = []
        result.reserveCapacity(defaultRanked.count)
        for id in customOrder where placed.insert(id).inserted {
            if let q = byID[id] { result.append(q) }
        }
        for q in defaultRanked where !placed.contains(q.id) {
            result.append(q)
        }
        return result
    }
    static func orderingDescription(_ questions: [InterviewQuestion]) -> String {
        if !questions.isEmpty && questions.allSatisfy(\.isAlgorithm) {
            return "按 CodeTop 企业常考排名升序排列，自定义算法题按编号接续。"
        }
        if questions.contains(where: \.isAlgorithm) {
            return "有个人面经次数的题优先置顶，其次按面经次数降序、同次数按编号排列；算法题按 CodeTop 排名排列。"
        }
        return "有个人面经次数的题优先置顶，其次按面经次数降序、同次数按编号排列；暂无面经的题按编号等待累计。"
    }
    static func component(_ value: String) -> String {
        let value = InterviewDocuments.safeName(value).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return value.isEmpty ? "未命名" : value
    }
    static func suffix(_ value: String) -> String { String(SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined().prefix(10)) }
}

/// A manifest owns only generated bank documents. User notes and practice snapshots are separate.
enum InterviewBankExport {
    static let rootName = "Way2Offer知识库"
    static let legacyRootNames: Set<String> = ["模拟面试复盘", "AI面试题库"]
    static let projectDocsDirectory = "02_项目文档"
    static let projectsDirectory = "03_项目题库"
    static let knowledgeDirectory = "04_八股题库"
    static let memorizationDirectory = "05_背诵题库"
    static let listsDirectory = "06_背诵清单"
    static let personalInterviewsDirectory = "07_个人面经"
    static let experiencesDirectory = "08_实习正职题库"
    static let experienceDocsDirectory = "09_实习正职文档"
    static let directories = ["01_总题库", projectsDirectory, knowledgeDirectory, memorizationDirectory, experiencesDirectory]
    static let studyDirectories = directories + [listsDirectory]
    static let legacyDirectories = ["总题库", "项目题库", "八股题库", "背诵题库", "02_项目题库", "03_八股题库", "03_背诵题库", "04_背诵题库", "04_题库完整版", "05_背诵清单"]
    static let manifest = ".way2offer-banks.json"
    static let archiveDirectory = ".way2offer-archive"

    static func matchesRootName(_ name: String) -> Bool {
        name.compare(rootName, options: [.caseInsensitive]) == .orderedSame
    }

    static func matchesLegacyRootName(_ name: String) -> Bool {
        legacyRootNames.contains { name.compare($0, options: [.caseInsensitive]) == .orderedSame }
    }

    static func looksLikeSyncRoot(_ folder: URL, fileManager: FileManager = .default) -> Bool {
        let markerFiles = [manifest, InterviewProjectDocs.manifest, InterviewExperienceDocs.manifest]
        if markerFiles.contains(where: { fileManager.fileExists(atPath: folder.appendingPathComponent($0).path) }) {
            return true
        }
        let managedDirs = Set(studyDirectories + [projectDocsDirectory, personalInterviewsDirectory, experienceDocsDirectory])
        let matchedCount = managedDirs.reduce(0) { count, dir in
            var isDir: ObjCBool = false
            let exists = fileManager.fileExists(atPath: folder.appendingPathComponent(dir).path, isDirectory: &isDir)
            return count + (exists && isDir.boolValue ? 1 : 0)
        }
        return matchedCount >= 2
    }

    static func resolveSyncDestination(for chosen: URL, fileManager: FileManager = .default) -> URL {
        var current = chosen.standardizedFileURL
        while matchesRootName(current.lastPathComponent),
              matchesRootName(current.deletingLastPathComponent().lastPathComponent) {
            current = current.deletingLastPathComponent()
        }
        let name = current.lastPathComponent
        if matchesRootName(name) || matchesLegacyRootName(name) || looksLikeSyncRoot(current, fileManager: fileManager) {
            return current
        }
        if let children = try? fileManager.contentsOfDirectory(
            at: current,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ),
           let existing = children.first(where: {
               (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                   && matchesRootName($0.lastPathComponent)
           }) {
            return existing.standardizedFileURL
        }
        return current.appendingPathComponent(rootName, isDirectory: true)
    }
    static func syncSection(forBankDirectory directory: String) -> InterviewSyncSection? {
        switch directory {
        case "01_总题库": .allBank
        case projectsDirectory: .projectBank
        case knowledgeDirectory: .knowledgeBank
        case memorizationDirectory: .memorizationBank
        case experiencesDirectory: .experienceBank
        default: nil
        }
    }
    static func activeDirectories(for enabledSections: Set<InterviewSyncSection>?) -> [String] {
        guard let enabledSections else {
            return ["01_总题库", projectsDirectory, knowledgeDirectory, memorizationDirectory]
        }
        return directories.filter { dir in
            guard let section = syncSection(forBankDirectory: dir) else { return false }
            return enabledSections.contains(section)
        }
    }
    static func activeStudyDirectories(for enabledSections: Set<InterviewSyncSection>?) -> [String] {
        guard let enabledSections else {
            return ["01_总题库", projectsDirectory, knowledgeDirectory, memorizationDirectory, listsDirectory]
        }
        var dirs = activeDirectories(for: enabledSections)
        if enabledSections.contains(.dailyLists) { dirs.append(listsDirectory) }
        return dirs
    }
    static func folderName(for group: InterviewBankGroup, in scopedGroups: [InterviewBankGroup]) -> String {
        let collisions = Dictionary(grouping: scopedGroups, by: { $0.folder.lowercased() })
        let base = group.folder + ((collisions[group.folder.lowercased()]?.count ?? 0) > 1 ? "-" + InterviewBankCatalog.suffix(group.id) : "")
        if let idx = scopedGroups.firstIndex(of: group) {
            return String(format: "%02d_", idx + 1) + base
        }
        return base
    }
    static func questionFilename(for question: InterviewQuestion, in questions: [InterviewQuestion]) -> String {
        let questionNames = Dictionary(grouping: questions, by: { InterviewBankCatalog.component($0.displayID).lowercased() })
        let base = InterviewBankCatalog.component(question.displayID)
        return base + ((questionNames[base.lowercased()]?.count ?? 0) > 1 || base == "_目录" ? "-" + InterviewBankCatalog.suffix(question.id) : "") + ".md"
    }
    static func documents(
        questions: [InterviewQuestion],
        projects: [InterviewRecord],
        experiences: [InterviewRecord] = [],
        selected: Set<String>,
        tag: String,
        catalog: [String: [String]] = InterviewBankCatalog.topics,
        personalInterviews: [PersonalInterview] = [],
        groupOrder: [String] = [],
        questionOrder: [String: [String]] = [:],
        enabledSections: Set<InterviewSyncSection>? = nil
    ) -> [String: String] {
        let allGroups = InterviewBankCatalog.groups(questions, projects: projects, experiences: experiences, catalog: catalog, groupOrder: groupOrder)
        func link(_ path: String) -> String { path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "#?()[]"))) ?? path }
        func label(_ value: String) -> String { value.split(whereSeparator: \.isNewline).joined(separator: " ").replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]") }
        let questionNames = Dictionary(grouping: questions, by: { InterviewBankCatalog.component($0.displayID).lowercased() })
        func name(_ q: InterviewQuestion) -> String {
            let base = InterviewBankCatalog.component(q.displayID)
            return base + ((questionNames[base.lowercased()]?.count ?? 0) > 1 || base == "_目录" ? "-" + InterviewBankCatalog.suffix(q.id) : "") + ".md"
        }
        var targetDirectories = activeDirectories(for: enabledSections)
        if enabledSections == nil, questions.contains(where: \.isExperience) {
            targetDirectories.append(experiencesDirectory)
        }
        var files: [String: String] = [:]
        for directory in targetDirectories {
            let pool = questions.filter {
                switch directory {
                case memorizationDirectory: selected.contains($0.id)
                case projectsDirectory: $0.section == "项目"
                case experiencesDirectory: $0.section == "实习/正职"
                case knowledgeDirectory: $0.section == "八股"
                default: true
                }
            }
            let grouped = Dictionary(grouping: pool, by: { InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: catalog) })
            let visibleGroups = allGroups.filter { grouped[$0] != nil }
            var index = InterviewDocuments.frontmatter(kind: "bank-index") + "# \(directory.dropFirst(3))\n\n共 \(pool.count) 题。\(InterviewBankCatalog.orderingDescription(pool))\n\n"
            if pool.isEmpty { index += directory == memorizationDirectory ? "请在 Way2Offer 资料库中选择单题或整个大类加入背诵题库。\n" : "此题库暂无题目。\n" }
            for group in visibleGroups {
                let rows = InterviewBankCatalog.ranked(grouped[group]!, customOrder: questionOrder[group.id] ?? [])
                let groupFolder = folderName(for: group, in: visibleGroups)
                if directory == memorizationDirectory {
                    let notes = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.isAlgorithm ? $0.algorithmMetaLabel : $0.frequencyLabel) })
                    files[directory + "/" + groupFolder + ".md"] = InterviewDocuments.frontmatter(kind: "bank-collection") + "共 \(rows.count) 题。\(InterviewBankCatalog.orderingDescription(rows))\n\n" + InterviewDocuments.cards(rows, tag: tag, notes: notes, numbered: true)
                    continue
                }
                index += "- [\(label(group.folder))](\(link(groupFolder + "/_目录.md")))（\(rows.count) 题）\n"
                var groupIndex = InterviewDocuments.frontmatter(kind: "bank-index") + "# \(group.folder)\n\n共 \(rows.count) 题。\(InterviewBankCatalog.orderingDescription(rows))\n\n"
                for (offset, q) in rows.enumerated() {
                    let filename = name(q)
                    let meta = q.isAlgorithm ? q.algorithmMetaLabel : q.frequencyLabel
                    let metaSuffix = meta.isEmpty ? "" : " · \(meta)"
                    groupIndex += "\(offset + 1). [\(label(q.displayID + " · " + q.title))](\(link(filename)))\(metaSuffix)\n"
                    files[directory + "/" + groupFolder + "/" + filename] = InterviewDocuments.frontmatter(kind: "bank-card") + "分类：\(group.folder) · 第 \(offset + 1)/\(rows.count) 题\(metaSuffix)\n\n" + InterviewDocuments.cards([q], tag: tag) + "\n[返回分类目录](_目录.md)\n"
                }
                files[directory + "/" + groupFolder + "/_目录.md"] = groupIndex + "\n[返回题库目录](../_目录.md)\n"
            }
            if directory != memorizationDirectory { files[directory + "/_目录.md"] = index }
        }
        let includePersonal = enabledSections?.contains(.personalInterviews) ?? true
        if includePersonal && !personalInterviews.isEmpty {
            let lookup = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
            let sortedInterviews = personalInterviews.sorted { $0.sortKey > $1.sortKey }
            var usedNames = Set<String>()
            for interview in sortedInterviews {
                let rawBase = [interview.date.isEmpty ? "未知日期" : interview.date, interview.company, interview.role, interview.round]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
                var base = InterviewBankCatalog.component(rawBase.isEmpty ? interview.displayTitle : rawBase)
                if !usedNames.insert(base.lowercased()).inserted {
                    base += "-" + InterviewBankCatalog.suffix(interview.id)
                }
                var md = InterviewDocuments.frontmatter(kind: "bank-collection")
                md += "# \(interview.displayTitle)\n\n"
                var meta: [String] = []
                if !interview.company.isEmpty { meta.append("企业：\(interview.company)") }
                if !interview.role.isEmpty { meta.append("岗位：\(interview.role)") }
                if !interview.round.isEmpty { meta.append("轮次：\(interview.round)") }
                if !interview.date.isEmpty { meta.append("时间：\(interview.date)") }
                if !interview.result.isEmpty { meta.append("结果：\(interview.result)") }
                meta.append("共 \(interview.items.count) 题")
                md += meta.joined(separator: " · ") + "\n\n"
                if !interview.notes.isEmpty {
                    md += "## 整体复盘笔记\n\n\(interview.notes)\n\n"
                }
                if !interview.items.isEmpty {
                    let projNameMap = Dictionary(uniqueKeysWithValues: projects.map { ($0.text("id"), $0.text("name")) })
                    let expNameMap = Dictionary(uniqueKeysWithValues: experiences.map { ($0.text("id"), $0.text("name")) })
                    md += "## 本场题目复盘\n\n"
                    for (idx, item) in interview.items.enumerated() {
                        let linked = item.linkedQuestionIDs.compactMap { lookup[$0] }
                        let heading = item.rawQuestion.isEmpty ? (linked.first?.title ?? "题目 \(idx + 1)") : item.rawQuestion
                        md += "### \(String(format: "%02d", idx + 1)). \(heading)\n\n"
                        if !item.rawQuestion.isEmpty {
                            md += "- 面试官原问：\(item.rawQuestion)\n"
                        }
                        let tagLabels = item.projectIDs.compactMap { projNameMap[$0] } + item.experienceIDs.compactMap { expNameMap[$0] }
                        if !tagLabels.isEmpty {
                            md += "- 关联项目/经历：\(tagLabels.joined(separator: "、"))\n"
                        }
                        if !item.note.isEmpty {
                            if item.note.contains("\n") || item.note.count > 80 {
                                md += "\n**个人回答 / 复盘笔记**\n\n\(item.note)\n\n"
                            } else {
                                md += "- 个人回答 / 备注：\(item.note)\n"
                            }
                        }
                        if linked.isEmpty {
                            md += "- 知识库关联：仅个人面经保留（未关联题库题）\n\n"
                        } else {
                            md += "- 关联题库题：\(linked.map { "\($0.displayID) \($0.title)" }.joined(separator: "；"))\n\n"
                            md += InterviewDocuments.cards(linked, tag: tag)
                        }
                    }
                }
                files[personalInterviewsDirectory + "/" + base + ".md"] = md
            }
        }
        return files
    }
    static func isBankPath(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return (parts.count == 2 || parts.count == 3) && (directories + [personalInterviewsDirectory] + legacyDirectories).contains(parts[0]) &&
            parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\\") } && parts.last!.hasSuffix(".md")
    }
    static func file(_ relative: String, in root: URL) throws -> URL {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let url = base.appendingPathComponent(relative)
        guard isBankPath(relative), url.resolvingSymlinksInPath().path.hasPrefix(base.path + "/") else { throw InterviewError.message("题库文件路径异常，未写入或清理。") }
        return url
    }
    static func owned(_ text: String) -> Bool {
        let prefixes = ["---\nway2offer: true\n", "---\ncommitday: true\n", "---\ndailyquota: true\n"]
        return prefixes.contains(where: text.hasPrefix)
            && ["bank-card", "bank-index", "bank-collection"].contains { text.contains("\ntype: \($0)\n") }
    }
    static func paths(in root: URL) throws -> Set<String> {
        let url = root.appendingPathComponent(manifest)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: url))
        guard paths.allSatisfy(isBankPath) else { throw InterviewError.message("题库同步清单格式异常，未清理文件。") }
        return Set(paths)
    }
    static func saveManifest(_ paths: Set<String>, in root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(paths.sorted()).write(to: root.appendingPathComponent(manifest), options: .atomic)
    }
    static func write(_ documents: [String: String], to root: URL, enabledSections: Set<InterviewSyncSection>? = nil) throws {
        let fm = FileManager.default, old = try paths(in: root)
        // Preflight the whole output so a user-created file cannot be partially overwritten.
        for relative in documents.keys {
            let url = try file(relative, in: root)
            if fm.fileExists(atPath: url.path), !owned(try String(contentsOf: url, encoding: .utf8)) {
                throw InterviewError.message("题库目录存在同名个人文件，未覆盖：" + relative)
            }
        }
        let current = Set(documents.keys)
        try ensureDirectories(in: root, enabledSections: enabledSections)
        // Track prospective files too, so an interrupted write cannot leave untracked cards.
        try saveManifest(old.union(current), in: root)
        for (relative, text) in documents {
            let url = try file(relative, in: root)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? String(contentsOf: url, encoding: .utf8)) != text { try text.write(to: url, atomically: true, encoding: .utf8) }
        }
        try prune(old.subtracting(current), in: root)
        pruneOrphanedGeneratedFiles(keeping: current, in: root, enabledSections: enabledSections)
        try updateMemorizationFolders(current: current, previous: old, in: root)
        if let enabledSections {
            for dir in directories + [personalInterviewsDirectory] {
                let keep: Bool = {
                    if dir == personalInterviewsDirectory { return enabledSections.contains(.personalInterviews) }
                    return syncSection(forBankDirectory: dir).map { enabledSections.contains($0) } ?? false
                }()
                if !keep {
                    let folder = root.appendingPathComponent(dir)
                    if let names = try? fm.contentsOfDirectory(atPath: folder.path), names.isEmpty {
                        try? fm.removeItem(at: folder)
                    }
                }
            }
        }
        try retireLegacy(in: root)
        try saveManifest(current, in: root)
    }
    static func ensureDirectories(in root: URL, enabledSections: Set<InterviewSyncSection>? = nil) throws {
        for directory in activeStudyDirectories(for: enabledSections) {
            let target = root.appendingPathComponent(directory)
            guard target.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else { throw InterviewError.message("题库目录不能指向同步位置之外。") }
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        }
    }
    static func updateMemorizationFolders(current: Set<String>, previous: Set<String>, in root: URL) throws {
        func folders(_ paths: Set<String>, selectedOnly: Bool) -> Set<String> {
            Set(paths.compactMap { path in
                let parts = path.split(separator: "/")
                let roots = selectedOnly ? [memorizationDirectory] : [memorizationDirectory, "04_背诵题库", "背诵题库", "03_背诵题库"]
                guard parts.count == 3, roots.contains(String(parts[0])) else { return nil }
                return memorizationDirectory + "/" + parts[1]
            })
        }
        let desired = folders(current, selectedOnly: true), old = folders(previous, selectedOnly: false), fm = FileManager.default
        for relative in desired {
            let folder = try file(relative + "/_目录.md", in: root).deletingLastPathComponent()
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        for relative in old.subtracting(desired) {
            let folder = try file(relative + "/_目录.md", in: root).deletingLastPathComponent()
            if (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try fm.removeItem(at: folder) }
        }
    }
    static func prune(_ obsolete: Set<String>, in root: URL) throws {
        let fm = FileManager.default
        for relative in obsolete.sorted() {
            let url = try file(relative, in: root)
            if fm.fileExists(atPath: url.path), owned(try String(contentsOf: url, encoding: .utf8)) { try fm.removeItem(at: url) }
            let parent = url.deletingLastPathComponent()
            if parent != root, parent.deletingLastPathComponent() != root, let names = try? fm.contentsOfDirectory(atPath: parent.path), names.isEmpty { try fm.removeItem(at: parent) }
        }
    }
    /// Removes untracked software-generated cards (such as iCloud "* 2.md" conflict copies
    /// or legacy CommitDay/DailyQuota cards) inside managed bank directories, never touching user notes.
    static func pruneOrphanedGeneratedFiles(keeping current: Set<String>, in root: URL, enabledSections: Set<InterviewSyncSection>?) {
        let fm = FileManager.default
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let basePrefix = base.path + "/"
        for directory in activeDirectories(for: enabledSections) {
            let dirURL = base.appendingPathComponent(directory, isDirectory: true)
            guard fm.fileExists(atPath: dirURL.path),
                  let items = fm.enumerator(at: dirURL, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }
            var touchedParents: Set<URL> = []
            for case let fileURL as URL in items {
                guard let info = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { continue }
                if info.isSymbolicLink == true { items.skipDescendants(); continue }
                guard info.isRegularFile == true, fileURL.pathExtension == "md" else { continue }
                let resolved = fileURL.resolvingSymlinksInPath().standardizedFileURL
                guard resolved.path.hasPrefix(basePrefix) else { continue }
                let relative = String(resolved.path.dropFirst(basePrefix.count))
                guard !current.contains(relative) else { continue }
                if let text = try? String(contentsOf: resolved, encoding: .utf8), owned(text) {
                    try? fm.removeItem(at: resolved)
                    touchedParents.insert(resolved.deletingLastPathComponent())
                }
            }
            for parent in touchedParents where parent != dirURL && parent != base {
                guard let names = try? fm.contentsOfDirectory(atPath: parent.path) else { continue }
                if names.allSatisfy({ $0 == ".DS_Store" }) {
                    try? fm.removeItem(at: parent)
                }
            }
        }
    }
    /// Removes previously generated bank files from a local mirror folder once
    /// direct Obsidian output is active, preserving any user-authored notes.
    static func removeManagedMirror(in root: URL) {
        let fm = FileManager.default
        guard let managed = try? paths(in: root), !managed.isEmpty else { return }
        try? prune(managed, in: root)
        for directory in directories {
            let folder = root.appendingPathComponent(directory)
            if let names = try? fm.contentsOfDirectory(atPath: folder.path), names.isEmpty {
                try? fm.removeItem(at: folder)
            }
        }
        try? fm.removeItem(at: root.appendingPathComponent(manifest))
    }
    static func retireLegacy(in root: URL, banks: Bool = true) throws {
        let fm = FileManager.default
        let mappings: [(String, String)] = [
            ("05_背诵清单", listsDirectory),
            ("04_背诵题库", memorizationDirectory),
            ("03_八股题库", knowledgeDirectory),
            ("02_项目题库", projectsDirectory),
            ("总题库", "01_总题库"),
            ("项目题库", projectsDirectory),
            ("八股题库", knowledgeDirectory),
            ("背诵题库", memorizationDirectory),
            ("背诵清单", listsDirectory),
            ("01_每日背诵", listsDirectory),
            ("每日背诵", listsDirectory),
            ("03_背诵题库", memorizationDirectory),
            ("04_题库完整版", "01_总题库")
        ]
        for (old, new) in mappings {
            if !banks && new != listsDirectory { continue }
            let folder = root.appendingPathComponent(old)
            guard fm.fileExists(atPath: folder.path) else { continue }
            let base = root.resolvingSymlinksInPath().path + "/"
            guard folder.resolvingSymlinksInPath().path.hasPrefix(base), try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw InterviewError.message("旧题库目录路径异常，未迁移。") }
            // Preserve personal notes under the new name; retain every old version in the archive.
            if let files = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
                for case let source as URL in files {
                    let info = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    if info.isSymbolicLink == true { files.skipDescendants(); continue }
                    guard info.isRegularFile == true, source.resolvingSymlinksInPath().path.hasPrefix(base) else { continue }
                    let relative = String(source.resolvingSymlinksInPath().path.dropFirst(folder.resolvingSymlinksInPath().path.count + 1))
                    let text = source.pathExtension == "md" ? (try? String(contentsOf: source, encoding: .utf8)) ?? "" : ""
                    let legacyCard = !relative.contains("/") && (relative == "项目题库.md" || relative.hasPrefix("项目题库-") || relative == old + ".md" || relative.hasPrefix(old + "-"))
                    if new != listsDirectory, owned(text) || legacyCard { continue }
                    let destination = root.appendingPathComponent(new + "/" + relative)
                    guard destination.resolvingSymlinksInPath().path.hasPrefix(base) else { throw InterviewError.message("题库迁移路径异常。") }
                    if !fm.fileExists(atPath: destination.path) {
                        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.copyItem(at: source, to: destination)
                    }
                }
            }
            let archive = root.appendingPathComponent("\(archiveDirectory)/" + InterviewClock.identifier() + "/" + old)
            guard archive.resolvingSymlinksInPath().path.hasPrefix(base) else { throw InterviewError.message("旧题库归档路径异常。") }
            try fm.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: folder, to: archive)
        }
        guard banks else { return }
        // The original flat project export shares the new numbered folder name.
        // Retire its aggregate Markdown files, keeping current per-question folders intact.
        for directory in [projectsDirectory, "02_项目题库", "03_高频八股题库", "高频八股题库"] {
            let folder = root.appendingPathComponent(directory)
            guard let files = try? fm.contentsOfDirectory(atPath: folder.path) else { continue }
            let prefix = (directory == projectsDirectory || directory == "02_项目题库") ? "项目题库" : directory
            for name in files where name.hasSuffix(".md") && (name == prefix + ".md" || name.hasPrefix(prefix + "-")) {
                let file = folder.appendingPathComponent(name)
                guard file.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"), try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { continue }
                let archive = root.appendingPathComponent("\(archiveDirectory)/" + InterviewClock.identifier() + "/" + directory + "/" + name)
                guard archive.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else { throw InterviewError.message("旧题库归档路径异常。") }
                try fm.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: archive)
            }
            if directory != projectsDirectory, (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try fm.removeItem(at: folder) }
        }
    }
}
