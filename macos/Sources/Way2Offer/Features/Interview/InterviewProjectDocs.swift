import Foundation

enum InterviewProjectDocMode: String, Codable, CaseIterable, Sendable {
    case linked
    case copied

    var label: String {
        switch self {
        case .linked: "关联源文件"
        case .copied: "本地副本"
        }
    }
}

struct InterviewProjectDoc: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var projectID: String
    var title: String
    var mode: InterviewProjectDocMode
    var sourcePath: String?
    var storedFile: String?
    var addedAt: String
    var updatedAt: String?
    var sourceCommit: String?

    init(
        id: String,
        projectID: String,
        title: String,
        mode: InterviewProjectDocMode,
        sourcePath: String? = nil,
        storedFile: String? = nil,
        addedAt: String = "",
        updatedAt: String? = nil,
        sourceCommit: String? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.title = title
        self.mode = mode
        self.sourcePath = sourcePath
        self.storedFile = storedFile
        self.addedAt = addedAt
        self.updatedAt = updatedAt
        self.sourceCommit = sourceCommit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        projectID = try container.decode(String.self, forKey: .projectID)
        title = try container.decode(String.self, forKey: .title)
        mode = try container.decode(InterviewProjectDocMode.self, forKey: .mode)
        sourcePath = try container.decodeIfPresent(String.self, forKey: .sourcePath)
        storedFile = try container.decodeIfPresent(String.self, forKey: .storedFile)
        addedAt = try container.decodeIfPresent(String.self, forKey: .addedAt) ?? ""
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        sourceCommit = try container.decodeIfPresent(String.self, forKey: .sourceCommit)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case projectID = "project_id"
        case title
        case mode
        case sourcePath = "source_path"
        case storedFile = "stored_file"
        case addedAt = "added_at"
        case updatedAt = "updated_at"
        case sourceCommit = "source_commit"
    }
}

struct InterviewProjectDocsRegistry: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var linkQuestions: Bool
    var documents: [InterviewProjectDoc]

    init(schemaVersion: Int = 1, linkQuestions: Bool = true, documents: [InterviewProjectDoc] = []) {
        self.schemaVersion = schemaVersion
        self.linkQuestions = linkQuestions
        self.documents = documents
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case linkQuestions = "link_questions"
        case documents
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        linkQuestions = try container.decodeIfPresent(Bool.self, forKey: .linkQuestions) ?? true
        documents = try container.decodeIfPresent([InterviewProjectDoc].self, forKey: .documents) ?? []
    }
}

enum InterviewProjectDocs {
    static let manifest = ".way2offer-project-docs.json"
    static let listsEntryFilename = "_项目文档入口.md"
    static let assetsDirectory = "_assets"
    static let allowedImageExtensions: Set<String> = ["svg", "png", "jpg", "jpeg", "webp", "gif"]

    struct SyncOutcome: Equatable, Sendable {
        let writtenCount: Int
        let missingDocIDs: [String]
    }

    static func load(from libraryRoot: URL) throws -> InterviewProjectDocsRegistry {
        let url = libraryRoot.appendingPathComponent(AppStoragePaths.interviewProjectDocsPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return InterviewProjectDocsRegistry()
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(InterviewProjectDocsRegistry.self, from: data)
    }

    static func save(_ registry: InterviewProjectDocsRegistry, to libraryRoot: URL) throws {
        let url = libraryRoot.appendingPathComponent(AppStoragePaths.interviewProjectDocsPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(registry)
        try data.write(to: url, options: .atomic)
    }

    static func resolvedSourceURL(for doc: InterviewProjectDoc, libraryRoot: URL) -> URL? {
        switch doc.mode {
        case .linked:
            guard let path = doc.sourcePath, !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path)
        case .copied:
            guard let rawStored = doc.storedFile, !rawStored.isEmpty else { return nil }
            let prefix = AppStoragePaths.interviewProjectDocsStorageFolder + "/"
            let stored = rawStored.hasPrefix(prefix) ? String(rawStored.dropFirst(prefix.count)) : rawStored
            guard !stored.isEmpty else { return nil }
            let base = libraryRoot.appendingPathComponent(AppStoragePaths.interviewProjectDocsStorageFolder).resolvingSymlinksInPath().standardizedFileURL
            let url = base.appendingPathComponent(stored).resolvingSymlinksInPath().standardizedFileURL
            guard url.path.hasPrefix(base.path + "/") else { return nil }
            return url
        }
    }

    static func isSourceAvailable(for doc: InterviewProjectDoc, libraryRoot: URL) -> Bool {
        guard let url = resolvedSourceURL(for: doc, libraryRoot: libraryRoot) else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    }

    static func exportFilename(for doc: InterviewProjectDoc, all: [InterviewProjectDoc]) -> String {
        let baseNames = Dictionary(grouping: all, by: { InterviewBankCatalog.component($0.title).lowercased() })
        let base = InterviewBankCatalog.component(doc.title)
        let needsSuffix = (baseNames[base.lowercased()]?.count ?? 0) > 1 || base == "_目录"
        return base + (needsSuffix ? "-" + InterviewBankCatalog.suffix(doc.id) : "") + ".md"
    }

    static func exportStem(for doc: InterviewProjectDoc, all: [InterviewProjectDoc]) -> String {
        let filename = exportFilename(for: doc, all: all)
        return filename.hasSuffix(".md") ? String(filename.dropLast(3)) : filename
    }

    static func wikilinkMap(
        questions: [InterviewQuestion],
        projects: [InterviewRecord],
        experiences: [InterviewRecord] = [],
        catalog: [String: [String]] = InterviewBankCatalog.topics,
        groupOrder: [String] = [],
        enabledSections: Set<InterviewSyncSection>? = nil
    ) -> [String: String] {
        let activeQuestions = questions.filter { !$0.isDeprecated }
        let allGroups = InterviewBankCatalog.groups(activeQuestions, projects: projects, experiences: experiences, catalog: catalog, groupOrder: groupOrder)
        let experienceGroups = allGroups.filter { $0.section == "实习/正职" }
        let projectGroups = allGroups.filter { $0.section == "项目" }
        let knowledgeGroups = allGroups.filter { $0.section == "八股" }
        let knowledgeGrouped = Dictionary(grouping: activeQuestions.filter { $0.section == "八股" }, by: {
            InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: catalog)
        })
        var subFolderLookup: [String: String] = [:]
        for g in knowledgeGroups {
            let subs = InterviewBankExport.orderedSubcategories(for: knowledgeGrouped[g] ?? [], family: g.title, catalog: catalog)
            let subNames = subs.map(\.name)
            for (idx, sub) in subs.enumerated() {
                let sf = InterviewBankExport.subcategoryFolderName(sub.name, index: idx, allNames: subNames)
                for q in sub.items { subFolderLookup[q.id] = sf }
            }
        }
        let allowsAll = enabledSections == nil || enabledSections!.contains(.allBank)
        let allowsProj = enabledSections == nil || enabledSections!.contains(.projectBank)
        let allowsExp = enabledSections == nil || enabledSections!.contains(.experienceBank)
        let allowsKB = enabledSections == nil || enabledSections!.contains(.knowledgeBank)
        var map: [String: String] = [:]
        for question in activeQuestions {
            let key = question.displayID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, map[key] == nil else { continue }
            let group = InterviewBankCatalog.group(question, projects: projects, experiences: experiences, catalog: catalog)
            let rootDir: String
            let scopedGroups: [InterviewBankGroup]
            switch question.section {
            case "实习/正职":
                if allowsExp { rootDir = InterviewBankExport.experiencesDirectory; scopedGroups = experienceGroups }
                else if allowsAll { rootDir = "01_总题库"; scopedGroups = allGroups }
                else { continue }
            case "项目":
                if allowsProj { rootDir = InterviewBankExport.projectsDirectory; scopedGroups = projectGroups }
                else if allowsAll { rootDir = "01_总题库"; scopedGroups = allGroups }
                else { continue }
            case "八股":
                if allowsKB { rootDir = InterviewBankExport.knowledgeDirectory; scopedGroups = knowledgeGroups }
                else if allowsAll { rootDir = "01_总题库"; scopedGroups = allGroups }
                else { continue }
            default:
                guard allowsAll else { continue }
                rootDir = "01_总题库"
                scopedGroups = allGroups
            }
            let folder = InterviewBankExport.folderName(for: group, in: scopedGroups)
            let filename = InterviewBankExport.questionFilename(for: question, in: activeQuestions)
            let stem = filename.hasSuffix(".md") ? String(filename.dropLast(3)) : filename
            if question.section == "八股", let subFolder = subFolderLookup[question.id] {
                map[key] = "\(rootDir)/\(folder)/\(subFolder)/\(stem)"
            } else {
                map[key] = "\(rootDir)/\(folder)/\(stem)"
            }
        }
        return map
    }

    static func convertQuestionWikilinks(in markdown: String, map: [String: String]) -> String {
        guard !map.isEmpty, !markdown.isEmpty else { return markdown }
        let lines = markdown.components(separatedBy: "\n")
        var output: [String] = []
        output.reserveCapacity(lines.count)

        var index = 0
        if let first = lines.first, trimmedLine(first) == "---" {
            output.append(first)
            index = 1
            while index < lines.count {
                let line = lines[index]
                output.append(line)
                let trimmed = trimmedLine(line)
                index += 1
                if trimmed == "---" || trimmed == "..." { break }
            }
        }

        var fenceChar: Character?
        var fenceLength = 0

        while index < lines.count {
            let rawLine = lines[index]
            index += 1
            let lineEnding = rawLine.hasSuffix("\r") ? "\r" : ""
            let lineBody = lineEnding.isEmpty ? rawLine : String(rawLine.dropLast())

            if let activeFence = fenceChar {
                output.append(rawLine)
                if isClosingFence(lineBody, char: activeFence, minLength: fenceLength) {
                    fenceChar = nil
                    fenceLength = 0
                }
                continue
            }

            if let opening = parseOpeningFence(lineBody) {
                fenceChar = opening.char
                fenceLength = opening.length
                output.append(rawLine)
                continue
            }

            output.append(replaceTokensInLine(lineBody, map: map) + lineEnding)
        }

        return output.joined(separator: "\n")
    }

    static func mergeFrontmatter(into markdown: String, docID: String, projectID: String, projectName: String) -> String {
        let managedKeys: Set<String> = ["way2offer", "type", "project_doc_id", "project_id", "project"]
        let managedHeader = [
            "way2offer: true",
            "type: project-doc",
            "project_doc_id: \(yamlString(docID))",
            "project_id: \(yamlString(projectID))",
            "project: \(yamlString(projectName))"
        ]

        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" {
            var endIdx: Int?
            for i in 1..<lines.count {
                let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
                if trimmed == "---" || trimmed == "..." {
                    endIdx = i
                    break
                }
            }
            if let endIdx {
                var preserved: [String] = []
                var skippingIndentedBlock = false
                for line in lines[1..<endIdx] {
                    let isTopLevel = !line.hasPrefix(" ") && !line.hasPrefix("\t")
                    if isTopLevel {
                        skippingIndentedBlock = false
                        if let colon = line.firstIndex(of: ":") {
                            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                            if managedKeys.contains(key) {
                                skippingIndentedBlock = true
                                continue
                            }
                        }
                        preserved.append(line)
                    } else if !skippingIndentedBlock {
                        preserved.append(line)
                    }
                }
                let fmLines = ["---"] + managedHeader + preserved + ["---"]
                let body = lines[(endIdx + 1)...].joined(separator: "\n")
                return fmLines.joined(separator: "\n") + (body.isEmpty ? "\n" : "\n" + body)
            }
        }

        let fm = (["---"] + managedHeader + ["---", ""]).joined(separator: "\n")
        return fm + normalized
    }

    static func owned(_ text: String) -> Bool {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return false }
        var hasManagedMarker = false
        var hasAllowedType = false
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." { break }
            if trimmed == "way2offer: true" { hasManagedMarker = true }
            if trimmed.hasPrefix("type:") {
                let value = trimmed.dropFirst("type:".count).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                if ["project-doc", "project-docs-index", "project-docs-entry"].contains(value) {
                    hasAllowedType = true
                }
            }
        }
        return hasManagedMarker && hasAllowedType
    }

    static func relatedDocsBanner(for questions: [InterviewQuestion], registry: InterviewProjectDocsRegistry) -> String {
        guard !registry.documents.isEmpty else { return "" }
        var seenProjects = Set<String>()
        var orderedProjects: [String] = []
        for q in questions where q.section == "项目" && !q.project.isEmpty {
            if seenProjects.insert(q.project).inserted {
                orderedProjects.append(q.project)
            }
        }
        guard !orderedProjects.isEmpty else { return "" }

        var links: [String] = []
        for pid in orderedProjects {
            for doc in registry.documents where doc.projectID == pid {
                let stem = exportStem(for: doc, all: registry.documents)
                let label = escapeAlias(doc.title)
                links.append("[[\(InterviewBankExport.projectDocsDirectory)/\(stem)|\(label)]]")
            }
        }
        guard !links.isEmpty else { return "" }
        return "> 📖 关联项目文档：" + links.joined(separator: " · ")
    }

    static func clearSynced(in destination: URL) throws {
        let fm = FileManager.default
        let oldPaths = try loadManifest(in: destination)
        try pruneOwned(oldPaths, in: destination)
        let docsDir = destination.appendingPathComponent(InterviewBankExport.projectDocsDirectory)
        if let names = try? fm.contentsOfDirectory(atPath: docsDir.path), names.isEmpty {
            try? fm.removeItem(at: docsDir)
        }
        try? fm.removeItem(at: destination.appendingPathComponent(manifest))
    }

    @discardableResult
    static func sync(
        registry: InterviewProjectDocsRegistry,
        libraryRoot: URL,
        destination: URL,
        questions: [InterviewQuestion],
        projects: [InterviewRecord],
        experiences: [InterviewRecord] = [],
        catalog: [String: [String]] = InterviewBankCatalog.topics,
        groupOrder: [String] = [],
        includeListsEntry: Bool = true,
        enabledSections: Set<InterviewSyncSection>? = nil
    ) throws -> SyncOutcome {
        let fm = FileManager.default
        let oldPaths = try loadManifest(in: destination)
        let docs = registry.documents

        if docs.isEmpty {
            try clearSynced(in: destination)
            return SyncOutcome(writtenCount: 0, missingDocIDs: [])
        }

        let projectLookup = Dictionary(uniqueKeysWithValues: projects.map { ($0.text("id"), $0.text("name")) })
        let projectRoots: [String: URL] = Dictionary(uniqueKeysWithValues: projects.compactMap { p in
            let raw = p.text("source_root").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return nil }
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL
            return (p.text("id"), url)
        })
        let linkMap = registry.linkQuestions ? wikilinkMap(questions: questions, projects: projects, experiences: experiences, catalog: catalog, groupOrder: groupOrder, enabledSections: enabledSections) : [:]

        var desiredFiles: [String: String] = [:]
        var desiredAssets: [String: URL] = [:]
        var retainedPaths = Set<String>()
        var missingDocIDs: [String] = []
        var activeDocsForIndex: [InterviewProjectDoc] = []

        for doc in docs {
            let filename = exportFilename(for: doc, all: docs)
            let relative = "\(InterviewBankExport.projectDocsDirectory)/\(filename)"
            let docFolder = assetFolderName(for: doc)
            if let sourceURL = resolvedSourceURL(for: doc, libraryRoot: libraryRoot),
               fm.fileExists(atPath: sourceURL.path),
               let rawText = try? String(contentsOf: sourceURL, encoding: .utf8) {
                let resolvedSource = sourceURL.resolvingSymlinksInPath().standardizedFileURL
                let allowedRoot: URL? = {
                    guard doc.mode == .linked, let repoRoot = projectRoots[doc.projectID],
                          resolvedSource.path.hasPrefix(repoRoot.path + "/") else { return nil }
                    return repoRoot
                }()
                let rewritten = rewriteLocalImages(in: rawText, sourceFileURL: sourceURL, docFolder: docFolder, allowedRoot: allowedRoot)
                for (assetRel, assetURL) in rewritten.assets {
                    desiredAssets[assetRel] = assetURL
                }
                let linkedText = registry.linkQuestions ? convertQuestionWikilinks(in: rewritten.markdown, map: linkMap) : rewritten.markdown
                let projectName = projectLookup[doc.projectID] ?? doc.projectID
                desiredFiles[relative] = mergeFrontmatter(into: linkedText, docID: doc.id, projectID: doc.projectID, projectName: projectName)
                activeDocsForIndex.append(doc)
            } else {
                missingDocIDs.append(doc.id)
                if let existingURL = try? managedFileURL(relative, in: destination),
                   fm.fileExists(atPath: existingURL.path),
                   let existingText = try? String(contentsOf: existingURL, encoding: .utf8),
                   owned(existingText) {
                    retainedPaths.insert(relative)
                    let assetPrefix = "\(InterviewBankExport.projectDocsDirectory)/\(assetsDirectory)/\(docFolder)/"
                    for oldPath in oldPaths where oldPath.hasPrefix(assetPrefix) {
                        if let assetURL = try? managedFileURL(oldPath, in: destination), fm.fileExists(atPath: assetURL.path) {
                            retainedPaths.insert(oldPath)
                        }
                    }
                    activeDocsForIndex.append(doc)
                }
            }
        }

        let indexRelative = "\(InterviewBankExport.projectDocsDirectory)/_目录.md"
        desiredFiles[indexRelative] = buildIndexDocument(docs: activeDocsForIndex, allDocs: docs, projectLookup: projectLookup, missingIDs: Set(missingDocIDs))

        if includeListsEntry {
            let entryRelative = "\(InterviewBankExport.listsDirectory)/\(listsEntryFilename)"
            desiredFiles[entryRelative] = buildListsEntryDocument(docs: activeDocsForIndex, allDocs: docs, projectLookup: projectLookup)
        }

        // Preflight check before any write or removal to avoid partial overwrites.
        for relative in desiredFiles.keys {
            let targetURL = try managedFileURL(relative, in: destination)
            if fm.fileExists(atPath: targetURL.path), !owned(try String(contentsOf: targetURL, encoding: .utf8)) {
                throw InterviewError.message("同步目录存在同名个人文件，未覆盖：\(relative)")
            }
        }
        for relative in desiredAssets.keys {
            _ = try managedFileURL(relative, in: destination)
        }

        let currentManaged = Set(desiredFiles.keys).union(desiredAssets.keys).union(retainedPaths)
        try fm.createDirectory(at: destination.appendingPathComponent(InterviewBankExport.projectDocsDirectory), withIntermediateDirectories: true)
        if includeListsEntry {
            try fm.createDirectory(at: destination.appendingPathComponent(InterviewBankExport.listsDirectory), withIntermediateDirectories: true)
        }
        try saveManifest(oldPaths.union(currentManaged), in: destination)

        var writtenCount = 0
        for (relative, text) in desiredFiles.sorted(by: { $0.key < $1.key }) {
            let targetURL = try managedFileURL(relative, in: destination)
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytes = Data(text.utf8)
            if (try? Data(contentsOf: targetURL)) != bytes {
                try bytes.write(to: targetURL, options: .atomic)
                writtenCount += 1
            }
        }
        for (relative, sourceAssetURL) in desiredAssets.sorted(by: { $0.key < $1.key }) {
            let targetURL = try managedFileURL(relative, in: destination)
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytes = try Data(contentsOf: sourceAssetURL)
            if (try? Data(contentsOf: targetURL)) != bytes {
                try bytes.write(to: targetURL, options: .atomic)
                writtenCount += 1
            }
        }

        try pruneOwned(oldPaths.subtracting(currentManaged), in: destination)
        try saveManifest(currentManaged, in: destination)
        return SyncOutcome(writtenCount: writtenCount, missingDocIDs: missingDocIDs)
    }

    private static func buildIndexDocument(
        docs: [InterviewProjectDoc],
        allDocs: [InterviewProjectDoc],
        projectLookup: [String: String],
        missingIDs: Set<String>
    ) -> String {
        var lines = [
            "---",
            "way2offer: true",
            "type: project-docs-index",
            "---",
            "",
            "# 项目文档",
            "",
            "共 \(docs.count) 份已同步项目文档。在 VS Code 修改源文件并回到 Way2Offer 点击同步后，此处副本与题号双链会自动更新。",
            ""
        ]
        if docs.isEmpty {
            lines.append("当前没有可用源文件；已保留旧同步副本或等待重新定位。")
        } else {
            let grouped = Dictionary(grouping: docs, by: \.projectID)
            for pid in orderedProjectIDs(from: docs) {
                let name = projectLookup[pid] ?? pid
                lines.append("## \(name)")
                lines.append("")
                for doc in grouped[pid] ?? [] {
                    let stem = exportStem(for: doc, all: allDocs)
                    let suffix = missingIDs.contains(doc.id) ? "（源文件待定位，保留上次副本）" : ""
                    lines.append("- [[\(InterviewBankExport.projectDocsDirectory)/\(stem)|\(escapeAlias(doc.title))]]\(suffix)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func buildListsEntryDocument(
        docs: [InterviewProjectDoc],
        allDocs: [InterviewProjectDoc],
        projectLookup: [String: String]
    ) -> String {
        var lines = [
            "---",
            "way2offer: true",
            "type: project-docs-entry",
            "---",
            "",
            "# 项目文档快捷入口",
            "",
            "本文件由 Way2Offer 自动维护（不受清空面试历史影响），方便在背诵与复盘目录中直接跳回各项目全景文档。",
            ""
        ]
        if docs.isEmpty {
            lines.append("暂无已同步项目文档。")
        } else {
            for pid in orderedProjectIDs(from: docs) {
                let name = projectLookup[pid] ?? pid
                lines.append("## \(name)")
                lines.append("")
                for doc in docs where doc.projectID == pid {
                    let stem = exportStem(for: doc, all: allDocs)
                    lines.append("- [[\(InterviewBankExport.projectDocsDirectory)/\(stem)|\(escapeAlias(doc.title))]]")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func orderedProjectIDs(from docs: [InterviewProjectDoc]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for doc in docs where seen.insert(doc.projectID).inserted {
            result.append(doc.projectID)
        }
        return result
    }

    static func assetFolderName(for doc: InterviewProjectDoc) -> String {
        let filtered = String(doc.id.unicodeScalars.filter {
            ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") || $0 == "-" || $0 == "_"
        })
        let trimmed = filtered.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? InterviewBankCatalog.suffix(doc.id) : String(trimmed.prefix(48))
    }

    /// Rewrites local Markdown image links (`![alt](./assets/...)`) to Way2Offer's managed
    /// `_assets/<docFolder>/<filename>` paths and returns the verified source image URLs.
    static func rewriteLocalImages(
        in markdown: String,
        sourceFileURL: URL,
        docFolder: String,
        allowedRoot: URL? = nil,
        exportDirectory: String = InterviewBankExport.projectDocsDirectory
    ) -> (markdown: String, assets: [String: URL]) {
        guard !markdown.isEmpty else { return (markdown, [:]) }
        let sourceDir = sourceFileURL.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let effectiveRoot = (allowedRoot ?? sourceDir).resolvingSymlinksInPath().standardizedFileURL
        let fm = FileManager.default
        var usedFilenames: [String: URL] = [:]
        var assets: [String: URL] = [:]

        let lines = markdown.components(separatedBy: "\n")
        var output: [String] = []
        output.reserveCapacity(lines.count)

        var index = 0
        if let first = lines.first, trimmedLine(first) == "---" {
            output.append(first)
            index = 1
            while index < lines.count {
                let line = lines[index]
                output.append(line)
                let trimmed = trimmedLine(line)
                index += 1
                if trimmed == "---" || trimmed == "..." { break }
            }
        }

        var fenceChar: Character?
        var fenceLength = 0

        while index < lines.count {
            let rawLine = lines[index]
            index += 1
            let lineEnding = rawLine.hasSuffix("\r") ? "\r" : ""
            let lineBody = lineEnding.isEmpty ? rawLine : String(rawLine.dropLast())

            if let activeFence = fenceChar {
                output.append(rawLine)
                if isClosingFence(lineBody, char: activeFence, minLength: fenceLength) {
                    fenceChar = nil
                    fenceLength = 0
                }
                continue
            }

            if let opening = parseOpeningFence(lineBody) {
                fenceChar = opening.char
                fenceLength = opening.length
                output.append(rawLine)
                continue
            }

            let rewritten = rewriteImagesInLine(
                lineBody,
                sourceDir: sourceDir,
                allowedRoot: effectiveRoot,
                docFolder: docFolder,
                exportDirectory: exportDirectory,
                fileManager: fm,
                usedFilenames: &usedFilenames,
                assets: &assets
            )
            output.append(rewritten + lineEnding)
        }

        return (output.joined(separator: "\n"), assets)
    }

    static func isSafePathSegment(_ segment: String) -> Bool {
        !segment.isEmpty && !segment.hasPrefix(".") && !segment.contains("/") && !segment.contains("\\") && segment != ".."
    }

    static func isSafeAssetFilename(_ filename: String) -> Bool {
        guard isSafePathSegment(filename) else { return false }
        let ext = (filename as NSString).pathExtension.lowercased()
        return allowedImageExtensions.contains(ext)
    }

    private static func isManagedRelativePath(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2, parts[1].hasSuffix(".md"), isSafePathSegment(parts[1]) {
            if parts[0] == InterviewBankExport.projectDocsDirectory { return true }
            if [InterviewBankExport.listsDirectory, "06_背诵清单", "05_背诵清单"].contains(parts[0]), parts[1] == listsEntryFilename { return true }
            return false
        }
        if parts.count == 4,
           parts[0] == InterviewBankExport.projectDocsDirectory,
           parts[1] == assetsDirectory,
           isSafePathSegment(parts[2]),
           isSafeAssetFilename(parts[3]) {
            return true
        }
        return false
    }

    static func managedFileURL(_ relative: String, in root: URL) throws -> URL {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let url = base.appendingPathComponent(relative)
        guard isManagedRelativePath(relative), url.resolvingSymlinksInPath().path.hasPrefix(base.path + "/") else {
            throw InterviewError.message("项目文档同步路径异常：\(relative)")
        }
        return url
    }

    static func loadManifest(in root: URL) throws -> Set<String> {
        let url = root.appendingPathComponent(manifest)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: url))
        guard paths.allSatisfy(isManagedRelativePath) else {
            throw InterviewError.message("项目文档同步清单格式异常，未清理文件。")
        }
        return Set(paths)
    }

    static func saveManifest(_ paths: Set<String>, in root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(paths.sorted()).write(to: root.appendingPathComponent(manifest), options: .atomic)
    }

    static func pruneOwned(_ obsolete: Set<String>, in root: URL) throws {
        let fm = FileManager.default
        let standardizedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        for relative in obsolete.sorted() {
            let url = try managedFileURL(relative, in: root)
            if relative.hasSuffix(".md") {
                if fm.fileExists(atPath: url.path), let text = try? String(contentsOf: url, encoding: .utf8), owned(text) {
                    try fm.removeItem(at: url)
                }
            } else if fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
            var parent = url.deletingLastPathComponent().standardizedFileURL
            while parent != standardizedRoot, parent.path.hasPrefix(standardizedRoot.path + "/") {
                guard let names = try? fm.contentsOfDirectory(atPath: parent.path), names.isEmpty else { break }
                try? fm.removeItem(at: parent)
                parent = parent.deletingLastPathComponent().standardizedFileURL
            }
        }
    }

    // MARK: - Markdown / Wikilink Parsing Helpers

    private static func rewriteImagesInLine(
        _ line: String,
        sourceDir: URL,
        allowedRoot: URL,
        docFolder: String,
        exportDirectory: String,
        fileManager: FileManager,
        usedFilenames: inout [String: URL],
        assets: inout [String: URL]
    ) -> String {
        var result = ""
        result.reserveCapacity(line.count + 16)
        var i = line.startIndex

        while i < line.endIndex {
            let ch = line[i]

            if ch == "`" {
                var tickEnd = i
                var tickCount = 0
                while tickEnd < line.endIndex, line[tickEnd] == "`" {
                    tickCount += 1
                    tickEnd = line.index(after: tickEnd)
                }
                if let closingRange = findClosingBackticks(in: line, from: tickEnd, count: tickCount) {
                    result.append(contentsOf: line[i..<closingRange.upperBound])
                    i = closingRange.upperBound
                    continue
                } else {
                    result.append(contentsOf: line[i..<tickEnd])
                    i = tickEnd
                    continue
                }
            }

            if ch == "!",
               let next = line.index(i, offsetBy: 1, limitedBy: line.endIndex),
               next < line.endIndex,
               line[next] == "[",
               let endBracket = findClosingBracket(in: line, from: line.index(after: next)),
               endBracket < line.endIndex,
               line[endBracket...].hasPrefix("]("),
               let endParen = findClosingParen(in: line, from: line.index(endBracket, offsetBy: 2)) {
                let innerStart = line.index(endBracket, offsetBy: 2)
                let inner = String(line[innerStart..<endParen])
                if let resolved = resolveLocalImageTarget(inner, sourceDir: sourceDir, allowedRoot: allowedRoot, fileManager: fileManager) {
                    let assetName = allocateAssetFilename(for: resolved.fileURL, usedFilenames: &usedFilenames)
                    let managedRelative = "\(exportDirectory)/\(assetsDirectory)/\(docFolder)/\(assetName)"
                    assets[managedRelative] = resolved.fileURL
                    let rewrittenInner = "\(assetsDirectory)/\(docFolder)/\(assetName)\(resolved.trailingSuffix)"
                    result.append(contentsOf: line[i..<innerStart])
                    result.append(rewrittenInner)
                    result.append(")")
                    i = line.index(after: endParen)
                    continue
                }
                result.append(contentsOf: line[i...endParen])
                i = line.index(after: endParen)
                continue
            }

            result.append(ch)
            i = line.index(after: i)
        }

        return result
    }

    private static func resolveLocalImageTarget(
        _ rawInner: String,
        sourceDir: URL,
        allowedRoot: URL,
        fileManager: FileManager
    ) -> (fileURL: URL, trailingSuffix: String)? {
        let trimmedLeading = rawInner.drop(while: { $0 == " " || $0 == "\t" })
        guard !trimmedLeading.isEmpty else { return nil }
        let targetToken: String
        let trailingSuffix: String
        if trimmedLeading.hasPrefix("<"), let close = trimmedLeading.dropFirst().firstIndex(of: ">") {
            targetToken = String(trimmedLeading[trimmedLeading.index(after: trimmedLeading.startIndex)..<close])
            trailingSuffix = String(trimmedLeading[trimmedLeading.index(after: close)...])
        } else {
            let endIdx = trimmedLeading.firstIndex(where: { $0 == " " || $0 == "\t" }) ?? trimmedLeading.endIndex
            targetToken = String(trimmedLeading[..<endIdx])
            trailingSuffix = String(trimmedLeading[endIdx...])
        }
        guard !targetToken.isEmpty else { return nil }
        let lower = targetToken.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("data:") || targetToken.hasPrefix("#") || targetToken.hasPrefix("/") {
            return nil
        }
        let cleanRel = targetToken.split(separator: "?", maxSplits: 1).first.map(String.init) ?? targetToken
        let decodedRel = cleanRel.removingPercentEncoding ?? cleanRel
        let ext = (decodedRel as NSString).pathExtension.lowercased()
        guard allowedImageExtensions.contains(ext) else { return nil }
        let candidate = sourceDir.appendingPathComponent(decodedRel).resolvingSymlinksInPath().standardizedFileURL
        guard candidate.path.hasPrefix(allowedRoot.path + "/") else { return nil }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue else { return nil }
        return (candidate, trailingSuffix)
    }

    private static func allocateAssetFilename(for fileURL: URL, usedFilenames: inout [String: URL]) -> String {
        let ext = fileURL.pathExtension.lowercased()
        let rawStem = fileURL.deletingPathExtension().lastPathComponent
        let sanitizedStem = rawStem
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        let baseStem = sanitizedStem.isEmpty || sanitizedStem.hasPrefix(".") ? "image" : sanitizedStem
        var candidate = "\(baseStem).\(ext)"
        if let existing = usedFilenames[candidate], existing != fileURL {
            var counter = 2
            while let other = usedFilenames["\(baseStem)-\(counter).\(ext)"], other != fileURL {
                counter += 1
            }
            candidate = "\(baseStem)-\(counter).\(ext)"
        }
        usedFilenames[candidate] = fileURL
        return candidate
    }

    private static func trimmedLine(_ line: String) -> String {
        line.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
    }

    private static func parseOpeningFence(_ line: String) -> (char: Character, length: Int)? {
        var idx = line.startIndex
        var leadingSpaces = 0
        while idx < line.endIndex, line[idx] == " ", leadingSpaces < 3 {
            leadingSpaces += 1
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex else { return nil }
        let ch = line[idx]
        guard ch == "`" || ch == "~" else { return nil }
        var count = 0
        while idx < line.endIndex, line[idx] == ch {
            count += 1
            idx = line.index(after: idx)
        }
        guard count >= 3 else { return nil }
        if ch == "`", line[idx...].contains("`") { return nil }
        return (ch, count)
    }

    private static func isClosingFence(_ line: String, char: Character, minLength: Int) -> Bool {
        var idx = line.startIndex
        var leadingSpaces = 0
        while idx < line.endIndex, line[idx] == " ", leadingSpaces < 3 {
            leadingSpaces += 1
            idx = line.index(after: idx)
        }
        var count = 0
        while idx < line.endIndex, line[idx] == char {
            count += 1
            idx = line.index(after: idx)
        }
        guard count >= minLength else { return false }
        return line[idx...].allSatisfy { $0 == " " || $0 == "\t" }
    }

    private static func replaceTokensInLine(_ line: String, map: [String: String]) -> String {
        var result = ""
        result.reserveCapacity(line.count + 16)
        var i = line.startIndex

        while i < line.endIndex {
            let ch = line[i]

            // 1. Preserve existing [[wikilink]]
            if ch == "[", line[i...].hasPrefix("[["), let close = line[line.index(i, offsetBy: 2)...].range(of: "]]") {
                result.append(contentsOf: line[i..<close.upperBound])
                i = close.upperBound
                continue
            }

            // 2. Preserve standard Markdown link [label](url)
            if ch == "[", let endBracket = findClosingBracket(in: line, from: line.index(after: i)),
               endBracket < line.endIndex,
               line[endBracket...].hasPrefix("]("),
               let endParen = findClosingParen(in: line, from: line.index(endBracket, offsetBy: 2)) {
                result.append(contentsOf: line[i...endParen])
                i = line.index(after: endParen)
                continue
            }

            // 3. Handle inline code `...` (only unwrap single-backtick exact token matches)
            if ch == "`" {
                var tickEnd = i
                var tickCount = 0
                while tickEnd < line.endIndex, line[tickEnd] == "`" {
                    tickCount += 1
                    tickEnd = line.index(after: tickEnd)
                }
                if let closingRange = findClosingBackticks(in: line, from: tickEnd, count: tickCount) {
                    let inner = String(line[tickEnd..<closingRange.lowerBound])
                    if tickCount == 1, let target = map[inner] {
                        result.append("[[\(target)|\(inner)]]")
                    } else {
                        result.append(contentsOf: line[i..<closingRange.upperBound])
                    }
                    i = closingRange.upperBound
                    continue
                } else {
                    result.append(contentsOf: line[i..<tickEnd])
                    i = tickEnd
                    continue
                }
            }

            // 4. Match standalone question IDs in plain prose
            if isUpperASCII(ch), isValidTokenStartBoundary(in: line, at: i) {
                var end = line.index(after: i)
                while end < line.endIndex, isTokenChar(line[end]) {
                    end = line.index(after: end)
                }
                let candidate = String(line[i..<end])
                if candidate.contains("-"), isValidTokenEndBoundary(in: line, at: end), let target = map[candidate] {
                    result.append("[[\(target)|\(candidate)]]")
                    i = end
                    continue
                }
                result.append(contentsOf: line[i..<end])
                i = end
                continue
            }

            result.append(ch)
            i = line.index(after: i)
        }

        return result
    }

    private static func findClosingBracket(in line: String, from start: String.Index) -> String.Index? {
        var i = start
        while i < line.endIndex {
            if line[i] == "\\", line.index(after: i) < line.endIndex {
                i = line.index(i, offsetBy: 2)
                continue
            }
            if line[i] == "]" { return i }
            if line[i] == "[" { return nil }
            i = line.index(after: i)
        }
        return nil
    }

    private static func findClosingParen(in line: String, from start: String.Index) -> String.Index? {
        var depth = 1
        var i = start
        while i < line.endIndex {
            let c = line[i]
            if c == "\\", line.index(after: i) < line.endIndex {
                i = line.index(i, offsetBy: 2)
                continue
            }
            if c == "(" { depth += 1 }
            else if c == ")" {
                depth -= 1
                if depth == 0 { return i }
            }
            i = line.index(after: i)
        }
        return nil
    }

    private static func findClosingBackticks(in line: String, from start: String.Index, count: Int) -> Range<String.Index>? {
        var i = start
        while i < line.endIndex {
            if line[i] == "`" {
                var end = i
                var len = 0
                while end < line.endIndex, line[end] == "`" {
                    len += 1
                    end = line.index(after: end)
                }
                if len == count {
                    return i..<end
                }
                i = end
                continue
            }
            i = line.index(after: i)
        }
        return nil
    }

    private static func isUpperASCII(_ c: Character) -> Bool {
        c >= "A" && c <= "Z"
    }

    private static func isTokenChar(_ c: Character) -> Bool {
        (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "-" || c == "_"
    }

    private static func isValidTokenStartBoundary(in line: String, at index: String.Index) -> Bool {
        guard index > line.startIndex else { return true }
        let prev = line[line.index(before: index)]
        if isTokenChar(prev) { return false }
        return prev != "/" && prev != "[" && prev != "|"
    }

    private static func isValidTokenEndBoundary(in line: String, at end: String.Index) -> Bool {
        guard end < line.endIndex else { return true }
        let next = line[end]
        if isTokenChar(next) { return false }
        return next != "/" && next != "." && next != "]"
    }

    private static func yamlString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        return "\"\(escaped)\""
    }

    private static func escapeAlias(_ value: String) -> String {
        value.split(whereSeparator: \.isNewline).joined(separator: " ")
            .replacingOccurrences(of: "|", with: "-")
            .replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: "]", with: ")")
    }
}
