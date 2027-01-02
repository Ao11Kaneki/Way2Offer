import Foundation

struct InterviewExperienceDoc: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var experienceID: String
    var title: String
    var mode: InterviewProjectDocMode
    var sourcePath: String?
    var storedFile: String?
    var addedAt: String
    var updatedAt: String?

    init(
        id: String,
        experienceID: String,
        title: String,
        mode: InterviewProjectDocMode,
        sourcePath: String? = nil,
        storedFile: String? = nil,
        addedAt: String = "",
        updatedAt: String? = nil
    ) {
        self.id = id
        self.experienceID = experienceID
        self.title = title
        self.mode = mode
        self.sourcePath = sourcePath
        self.storedFile = storedFile
        self.addedAt = addedAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        experienceID = try container.decode(String.self, forKey: .experienceID)
        title = try container.decode(String.self, forKey: .title)
        mode = try container.decode(InterviewProjectDocMode.self, forKey: .mode)
        sourcePath = try container.decodeIfPresent(String.self, forKey: .sourcePath)
        storedFile = try container.decodeIfPresent(String.self, forKey: .storedFile)
        addedAt = try container.decodeIfPresent(String.self, forKey: .addedAt) ?? ""
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case experienceID = "experience_id"
        case title
        case mode
        case sourcePath = "source_path"
        case storedFile = "stored_file"
        case addedAt = "added_at"
        case updatedAt = "updated_at"
    }
}

struct InterviewExperienceDocsRegistry: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var linkQuestions: Bool
    var documents: [InterviewExperienceDoc]

    init(schemaVersion: Int = 1, linkQuestions: Bool = true, documents: [InterviewExperienceDoc] = []) {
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
        documents = try container.decodeIfPresent([InterviewExperienceDoc].self, forKey: .documents) ?? []
    }
}

enum InterviewExperienceDocs {
    static let manifest = ".way2offer-experience-docs.json"
    static let assetsDirectory = InterviewProjectDocs.assetsDirectory

    static func load(from libraryRoot: URL) throws -> InterviewExperienceDocsRegistry {
        let url = libraryRoot.appendingPathComponent(AppStoragePaths.interviewExperienceDocsPath)
        guard FileManager.default.fileExists(atPath: url.path) else { return InterviewExperienceDocsRegistry() }
        return try JSONDecoder().decode(InterviewExperienceDocsRegistry.self, from: Data(contentsOf: url))
    }

    static func save(_ registry: InterviewExperienceDocsRegistry, to libraryRoot: URL) throws {
        let url = libraryRoot.appendingPathComponent(AppStoragePaths.interviewExperienceDocsPath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(registry).write(to: url, options: .atomic)
    }

    static func resolvedSourceURL(for doc: InterviewExperienceDoc, libraryRoot: URL) -> URL? {
        switch doc.mode {
        case .linked:
            guard let path = doc.sourcePath, !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path)
        case .copied:
            guard let rawStored = doc.storedFile, !rawStored.isEmpty else { return nil }
            let prefix = AppStoragePaths.interviewExperienceDocsStorageFolder + "/"
            let stored = rawStored.hasPrefix(prefix) ? String(rawStored.dropFirst(prefix.count)) : rawStored
            guard !stored.isEmpty else { return nil }
            let base = libraryRoot.appendingPathComponent(AppStoragePaths.interviewExperienceDocsStorageFolder).resolvingSymlinksInPath().standardizedFileURL
            let url = base.appendingPathComponent(stored).resolvingSymlinksInPath().standardizedFileURL
            guard url.path.hasPrefix(base.path + "/") else { return nil }
            return url
        }
    }

    static func isSourceAvailable(for doc: InterviewExperienceDoc, libraryRoot: URL) -> Bool {
        guard let url = resolvedSourceURL(for: doc, libraryRoot: libraryRoot) else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    }

    static func exportFilename(for doc: InterviewExperienceDoc, all: [InterviewExperienceDoc]) -> String {
        let baseNames = Dictionary(grouping: all, by: { InterviewBankCatalog.component($0.title).lowercased() })
        let base = InterviewBankCatalog.component(doc.title)
        let needsSuffix = (baseNames[base.lowercased()]?.count ?? 0) > 1 || base == "_目录"
        return base + (needsSuffix ? "-" + InterviewBankCatalog.suffix(doc.id) : "") + ".md"
    }

    static func clearSynced(in destination: URL) throws {
        let fm = FileManager.default
        let oldPaths = try loadManifest(in: destination)
        try pruneOwned(oldPaths, in: destination)
        let docsDir = destination.appendingPathComponent(InterviewBankExport.experienceDocsDirectory)
        if let names = try? fm.contentsOfDirectory(atPath: docsDir.path), names.isEmpty {
            try? fm.removeItem(at: docsDir)
        }
        try? fm.removeItem(at: destination.appendingPathComponent(manifest))
    }

    @discardableResult
    static func sync(
        registry: InterviewExperienceDocsRegistry,
        libraryRoot: URL,
        destination: URL,
        questions: [InterviewQuestion],
        projects: [InterviewRecord],
        experiences: [InterviewRecord],
        catalog: [String: [String]] = InterviewBankCatalog.topics,
        groupOrder: [String] = [],
        enabledSections: Set<InterviewSyncSection>? = nil
    ) throws -> InterviewProjectDocs.SyncOutcome {
        let fm = FileManager.default
        let oldPaths = try loadManifest(in: destination)
        let docs = registry.documents
        if docs.isEmpty {
            try clearSynced(in: destination)
            return InterviewProjectDocs.SyncOutcome(writtenCount: 0, missingDocIDs: [])
        }
        let expLookup = Dictionary(uniqueKeysWithValues: experiences.map { ($0.text("id"), $0.text("name")) })
        let expRoots: [String: URL] = Dictionary(uniqueKeysWithValues: experiences.compactMap { e in
            let raw = e.text("workspace_root").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return nil }
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL
            return (e.text("id"), url)
        })
        let linkMap = registry.linkQuestions ? InterviewProjectDocs.wikilinkMap(questions: questions, projects: projects, experiences: experiences, catalog: catalog, groupOrder: groupOrder, enabledSections: enabledSections) : [:]
        var desiredFiles: [String: String] = [:]
        var desiredAssets: [String: URL] = [:]
        var retainedPaths = Set<String>()
        var missingDocIDs: [String] = []
        var activeDocs: [InterviewExperienceDoc] = []

        for doc in docs {
            let filename = exportFilename(for: doc, all: docs)
            let relative = "\(InterviewBankExport.experienceDocsDirectory)/\(filename)"
            let docFolder = assetFolderName(for: doc)
            if let sourceURL = resolvedSourceURL(for: doc, libraryRoot: libraryRoot),
               fm.fileExists(atPath: sourceURL.path),
               let rawText = try? String(contentsOf: sourceURL, encoding: .utf8) {
                let resolvedSource = sourceURL.resolvingSymlinksInPath().standardizedFileURL
                let allowedRoot: URL? = {
                    guard doc.mode == .linked, let repoRoot = expRoots[doc.experienceID],
                          resolvedSource.path.hasPrefix(repoRoot.path + "/") else { return nil }
                    return repoRoot
                }()
                let rewritten = InterviewProjectDocs.rewriteLocalImages(
                    in: rawText, sourceFileURL: sourceURL, docFolder: docFolder, allowedRoot: allowedRoot,
                    exportDirectory: InterviewBankExport.experienceDocsDirectory
                )
                for (assetRel, assetURL) in rewritten.assets { desiredAssets[assetRel] = assetURL }
                let linkedText = registry.linkQuestions ? InterviewProjectDocs.convertQuestionWikilinks(in: rewritten.markdown, map: linkMap) : rewritten.markdown
                let expName = expLookup[doc.experienceID] ?? doc.experienceID
                desiredFiles[relative] = InterviewProjectDocs.mergeFrontmatter(into: linkedText, docID: doc.id, projectID: doc.experienceID, projectName: expName)
                activeDocs.append(doc)
            } else {
                missingDocIDs.append(doc.id)
                if let existingURL = try? managedFileURL(relative, in: destination),
                   fm.fileExists(atPath: existingURL.path),
                   let existingText = try? String(contentsOf: existingURL, encoding: .utf8),
                   InterviewProjectDocs.owned(existingText) {
                    retainedPaths.insert(relative)
                    let assetPrefix = "\(InterviewBankExport.experienceDocsDirectory)/\(assetsDirectory)/\(docFolder)/"
                    for oldPath in oldPaths where oldPath.hasPrefix(assetPrefix) {
                        if let assetURL = try? managedFileURL(oldPath, in: destination), fm.fileExists(atPath: assetURL.path) {
                            retainedPaths.insert(oldPath)
                        }
                    }
                    activeDocs.append(doc)
                }
            }
        }

        let indexRelative = "\(InterviewBankExport.experienceDocsDirectory)/_目录.md"
        desiredFiles[indexRelative] = buildIndexDocument(docs: activeDocs, allDocs: docs, expLookup: expLookup, missingIDs: Set(missingDocIDs))

        for relative in desiredFiles.keys {
            let targetURL = try managedFileURL(relative, in: destination)
            if fm.fileExists(atPath: targetURL.path), !InterviewProjectDocs.owned(try String(contentsOf: targetURL, encoding: .utf8)) {
                throw InterviewError.message("同步目录存在同名个人文件，未覆盖：\(relative)")
            }
        }
        for relative in desiredAssets.keys { _ = try managedFileURL(relative, in: destination) }

        let currentManaged = Set(desiredFiles.keys).union(desiredAssets.keys).union(retainedPaths)
        try fm.createDirectory(at: destination.appendingPathComponent(InterviewBankExport.experienceDocsDirectory), withIntermediateDirectories: true)
        try saveManifest(oldPaths.union(currentManaged), in: destination)

        var writtenCount = 0
        for (relative, text) in desiredFiles.sorted(by: { $0.key < $1.key }) {
            let targetURL = try managedFileURL(relative, in: destination)
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytes = Data(text.utf8)
            if (try? Data(contentsOf: targetURL)) != bytes { try bytes.write(to: targetURL, options: .atomic); writtenCount += 1 }
        }
        for (relative, sourceAssetURL) in desiredAssets.sorted(by: { $0.key < $1.key }) {
            let targetURL = try managedFileURL(relative, in: destination)
            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytes = try Data(contentsOf: sourceAssetURL)
            if (try? Data(contentsOf: targetURL)) != bytes { try bytes.write(to: targetURL, options: .atomic); writtenCount += 1 }
        }
        try pruneOwned(oldPaths.subtracting(currentManaged), in: destination)
        try saveManifest(currentManaged, in: destination)
        return InterviewProjectDocs.SyncOutcome(writtenCount: writtenCount, missingDocIDs: missingDocIDs)
    }

    private static func assetFolderName(for doc: InterviewExperienceDoc) -> String {
        let filtered = String(doc.id.unicodeScalars.filter {
            ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") || $0 == "-" || $0 == "_"
        })
        let trimmed = filtered.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        return trimmed.isEmpty ? InterviewBankCatalog.suffix(doc.id) : String(trimmed.prefix(48))
    }

    private static func buildIndexDocument(
        docs: [InterviewExperienceDoc],
        allDocs: [InterviewExperienceDoc],
        expLookup: [String: String],
        missingIDs: Set<String>
    ) -> String {
        var lines = ["---", "way2offer: true", "type: project-docs-index", "---", "", "# 实习/正职文档", "", "共 \(docs.count) 份实习/正职复盘文档。", ""]
        var orderedIDs: [String] = []
        for doc in docs where !orderedIDs.contains(doc.experienceID) { orderedIDs.append(doc.experienceID) }
        for eid in orderedIDs {
            let name = expLookup[eid] ?? eid
            lines.append("## \(name)")
            lines.append("")
            for doc in docs where doc.experienceID == eid {
                let filename = exportFilename(for: doc, all: allDocs)
                let stem = filename.hasSuffix(".md") ? String(filename.dropLast(3)) : filename
                let note = missingIDs.contains(doc.id) ? "（源文件暂未找到，保留上次副本）" : ""
                lines.append("- [[\(stem)|\(doc.title)]]\(note)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func isManagedRelativePath(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2, parts[0] == InterviewBankExport.experienceDocsDirectory, parts[1].hasSuffix(".md"), InterviewProjectDocs.isSafePathSegment(parts[1]) {
            return true
        }
        if parts.count == 4, parts[0] == InterviewBankExport.experienceDocsDirectory, parts[1] == assetsDirectory,
           InterviewProjectDocs.isSafePathSegment(parts[2]), InterviewProjectDocs.isSafeAssetFilename(parts[3]) {
            return true
        }
        return false
    }

    static func managedFileURL(_ relative: String, in root: URL) throws -> URL {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let url = base.appendingPathComponent(relative)
        guard isManagedRelativePath(relative), url.resolvingSymlinksInPath().path.hasPrefix(base.path + "/") else {
            throw InterviewError.message("实习/正职文档同步路径异常：\(relative)")
        }
        return url
    }

    static func loadManifest(in root: URL) throws -> Set<String> {
        let url = root.appendingPathComponent(manifest)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: url))
        guard paths.allSatisfy(isManagedRelativePath) else { throw InterviewError.message("实习/正职文档同步清单格式异常。") }
        return Set(paths)
    }

    static func saveManifest(_ paths: Set<String>, in root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(paths.sorted()).write(to: root.appendingPathComponent(manifest), options: .atomic)
    }

    static func pruneOwned(_ obsolete: Set<String>, in root: URL) throws {
        let fm = FileManager.default
        for relative in obsolete.sorted() {
            let url = try managedFileURL(relative, in: root)
            if fm.fileExists(atPath: url.path) {
                if relative.hasSuffix(".md") {
                    if let text = try? String(contentsOf: url, encoding: .utf8), InterviewProjectDocs.owned(text) {
                        try fm.removeItem(at: url)
                    }
                } else {
                    try fm.removeItem(at: url)
                }
            }
            var parent = url.deletingLastPathComponent()
            while parent != root, parent.path.hasPrefix(root.path + "/") {
                if let names = try? fm.contentsOfDirectory(atPath: parent.path), names.isEmpty {
                    try? fm.removeItem(at: parent)
                    parent = parent.deletingLastPathComponent()
                } else { break }
            }
        }
    }
}
