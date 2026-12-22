import CryptoKit
import Foundation

struct UnifiedBackupOptions: Sendable, Equatable {
    var includeWorkspace: Bool = true
    var includeQuickNotes: Bool = true
    var includeInterviewLibrary: Bool = true
    var includePreferences: Bool = true
    /// When true, omits personal resumes and redacts strict-confidentiality experiences.
    var excludeSensitive: Bool = false

    static let full = UnifiedBackupOptions()
}

struct UnifiedBackupManifest: Codable, Sendable, Equatable {
    var schemaVersion: Int = 1
    var appVersion: String
    var exportedAt: String
    var includedScopes: [String]
    var sanitizedExport: Bool
    var checksums: [String: String]
}

struct UnifiedBackupPreferences: Codable, Sendable, Equatable {
    var appearance: String?
    var aiProfiles: [InterviewAIProfile]?
    var activeAIProfileID: String?
}

struct UnifiedBackupInspection: Sendable, Equatable {
    var manifest: UnifiedBackupManifest
    var containsWorkspace: Bool
    var containsQuickNotes: Bool
    var containsInterviewLibrary: Bool
    var containsPreferences: Bool
}

struct UnifiedBackupImportResult: Sendable, Equatable {
    var restoredScopes: [String]
    var missingLocalPaths: [String]
    var requiresAPIKeyReentry: Bool
    var rollbackBackupURL: URL?
}

enum UnifiedBackupError: LocalizedError {
    case invalidArchive(String)
    case unsafeArchiveEntry(String)
    case checksumMismatch(String)
    case archiveTooLarge
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let msg): msg
        case .unsafeArchiveEntry(let path): "备份包包含不安全路径，已拒绝导入：\(path)"
        case .checksumMismatch(let path): "备份文件校验失败（已损坏或被篡改）：\(path)"
        case .archiveTooLarge: "备份包解压体积超过安全上限（512 MB），已中止导入。"
        case .commandFailed(let msg): msg
        }
    }
}

enum UnifiedBackupArchive {
    static let fileExtension = "w2obackup"
    static let maxEntryCount = 5_000
    static let maxUncompressedBytes: UInt64 = 512 * 1024 * 1024

    static let interviewUserFiles: [String] = [
        "data/bank.json",
        "data/project-docs.json",
        "data/experience-docs.json",
        "data/resumes.json",
        "data/job_descriptions.json",
        "data/job_board.json",
        "data/coach-config.json"
    ]

    static let interviewUserDirectories: [String] = [
        "data/plans",
        "练习记录/sessions",
        "练习记录/memorization",
        "练习记录/free_sessions",
        "项目文档",
        "实习正职文档",
        "个人简历",
        "面经/原文",
        "面经/导入记录",
        "题目图片"
    ]

    static func exportBundle(
        to destinationURL: URL,
        workspace: WorkspaceData?,
        quickNotesData: Data?,
        interviewRoot: URL?,
        preferences: UnifiedBackupPreferences?,
        options: UnifiedBackupOptions = .full,
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2"
    ) throws -> UnifiedBackupManifest {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("Way2Offer-Export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var scopes: [String] = []
        if options.includeWorkspace, let workspace {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try writeFile(try encoder.encode(workspace), relativePath: "workspace/workspace.json", under: staging)
            scopes.append("workspace")
        }
        if options.includeQuickNotes, let quickNotesData, !quickNotesData.isEmpty {
            try writeFile(quickNotesData, relativePath: "workspace/quick-notes.json", under: staging)
            scopes.append("quick_notes")
        }
        if options.includeInterviewLibrary, let interviewRoot, fm.fileExists(atPath: interviewRoot.path) {
            try stageInterviewLibrary(from: interviewRoot, into: staging.appendingPathComponent("interview", isDirectory: true), excludeSensitive: options.excludeSensitive)
            scopes.append("interview")
        }
        if options.includePreferences, let preferences {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try writeFile(try encoder.encode(preferences), relativePath: "preferences.json", under: staging)
            scopes.append("preferences")
        }
        let checksums = try computeChecksums(under: staging)
        let manifest = UnifiedBackupManifest(
            schemaVersion: 1,
            appVersion: appVersion,
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            includedScopes: scopes,
            sanitizedExport: options.excludeSensitive,
            checksums: checksums
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try writeFile(try encoder.encode(manifest), relativePath: "manifest.json", under: staging)

        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tempZip = destinationURL.deletingLastPathComponent().appendingPathComponent(".\(destinationURL.lastPathComponent).tmp-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tempZip) }
        try runProcess("/usr/bin/ditto", arguments: ["-c", "-k", "--norsrc", staging.path, tempZip.path])
        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempZip)
        } else {
            try fm.moveItem(at: tempZip, to: destinationURL)
        }
        return manifest
    }

    static func inspectBundle(at archiveURL: URL) throws -> UnifiedBackupInspection {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("Way2Offer-Inspect-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        try safeExtract(archiveURL: archiveURL, into: staging)
        let manifest = try validateStaging(staging)
        return UnifiedBackupInspection(
            manifest: manifest,
            containsWorkspace: fm.fileExists(atPath: staging.appendingPathComponent("workspace/workspace.json").path),
            containsQuickNotes: fm.fileExists(atPath: staging.appendingPathComponent("workspace/quick-notes.json").path),
            containsInterviewLibrary: fm.fileExists(atPath: staging.appendingPathComponent("interview/data/bank.json").path),
            containsPreferences: fm.fileExists(atPath: staging.appendingPathComponent("preferences.json").path)
        )
    }

    static func importBundle(
        from archiveURL: URL,
        options: UnifiedBackupOptions = .full,
        workspaceHandler: ((WorkspaceData) throws -> Void)?,
        quickNotesHandler: ((Data) throws -> Void)?,
        interviewRoot: URL?,
        preferencesHandler: ((UnifiedBackupPreferences) throws -> Void)?,
        rollbackBackupURL: URL? = nil
    ) throws -> UnifiedBackupImportResult {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("Way2Offer-Import-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        try safeExtract(archiveURL: archiveURL, into: staging)
        let manifest = try validateStaging(staging)

        // Pre-validate all selected payloads before mutating any live user data.
        var decodedWorkspace: WorkspaceData?
        let wsURL = staging.appendingPathComponent("workspace/workspace.json")
        if options.includeWorkspace, fm.fileExists(atPath: wsURL.path) {
            let wsData = try Data(contentsOf: wsURL)
            decodedWorkspace = try JSONDecoder().decode(WorkspaceData.self, from: wsData)
        }
        var quickNotesBytes: Data?
        let notesURL = staging.appendingPathComponent("workspace/quick-notes.json")
        if options.includeQuickNotes, fm.fileExists(atPath: notesURL.path) {
            let raw = try Data(contentsOf: notesURL)
            // Validate JSON structure before accepting.
            _ = try JSONSerialization.jsonObject(with: raw)
            quickNotesBytes = raw
        }
        let stagedInterview = staging.appendingPathComponent("interview", isDirectory: true)
        var missingPaths: [String] = []
        let willImportInterview = options.includeInterviewLibrary && fm.fileExists(atPath: stagedInterview.appendingPathComponent("data/bank.json").path)
        if willImportInterview {
            let repo = InterviewRepository(root: stagedInterview)
            let bank = try repo.read("data/bank.json")
            try InterviewLibrary.validate(bank)
            for proj in bank.records("projects") {
                let path = proj.text("source_root").trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty && !fm.fileExists(atPath: path) {
                    missingPaths.append("\(proj.text("name")): \(path)")
                }
            }
            for exp in bank.records("experiences") {
                let path = exp.text("workspace_root").trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty && !fm.fileExists(atPath: path) {
                    missingPaths.append("\(exp.text("name")): \(path)")
                }
            }
        }
        var decodedPrefs: UnifiedBackupPreferences?
        let prefsURL = staging.appendingPathComponent("preferences.json")
        if options.includePreferences, fm.fileExists(atPath: prefsURL.path) {
            decodedPrefs = try JSONDecoder().decode(UnifiedBackupPreferences.self, from: Data(contentsOf: prefsURL))
        }

        var restoredScopes: [String] = []
        if let decodedWorkspace, let workspaceHandler {
            try workspaceHandler(decodedWorkspace)
            restoredScopes.append("workspace")
        }
        if let quickNotesBytes, let quickNotesHandler {
            try quickNotesHandler(quickNotesBytes)
            restoredScopes.append("quick_notes")
        }
        if willImportInterview, let interviewRoot {
            try applyStagedInterview(from: stagedInterview, to: interviewRoot)
            restoredScopes.append("interview")
        }
        var requiresAPIKeyReentry = false
        if let decodedPrefs, let preferencesHandler {
            try preferencesHandler(decodedPrefs)
            restoredScopes.append("preferences")
            requiresAPIKeyReentry = !(decodedPrefs.aiProfiles ?? []).isEmpty
        }
        _ = manifest
        return UnifiedBackupImportResult(
            restoredScopes: restoredScopes,
            missingLocalPaths: missingPaths,
            requiresAPIKeyReentry: requiresAPIKeyReentry,
            rollbackBackupURL: rollbackBackupURL
        )
    }

    private static func stageInterviewLibrary(from root: URL, into destination: URL, excludeSensitive: Bool) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        var strictExperienceIDs = Set<String>()
        let bankSource = root.appendingPathComponent("data/bank.json")
        if fm.fileExists(atPath: bankSource.path) {
            if excludeSensitive {
                let repo = InterviewRepository(root: root)
                var bank = try repo.read("data/bank.json")
                var exps = bank.records("experiences")
                for i in exps.indices {
                    if exps[i].text("confidentiality") == InterviewExperienceConfidentiality.strict.rawValue {
                        strictExperienceIDs.insert(exps[i].text("id"))
                        exps[i]["company"] = .string("")
                        exps[i]["team"] = .string("")
                    }
                }
                if !strictExperienceIDs.isEmpty {
                    bank["experiences"] = .array(exps.map(InterviewValue.object))
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                try writeFile(try encoder.encode(bank), relativePath: "data/bank.json", under: destination)
            } else {
                try copyRegularFile(from: bankSource, to: destination.appendingPathComponent("data/bank.json"))
            }
        }

        var excludedExperienceDocFiles = Set<String>()
        var excludedExperienceDocIDs = Set<String>()
        let expDocsSource = root.appendingPathComponent("data/experience-docs.json")
        if fm.fileExists(atPath: expDocsSource.path) {
            if excludeSensitive && !strictExperienceIDs.isEmpty {
                var registry = (try? InterviewExperienceDocs.load(from: root)) ?? InterviewExperienceDocsRegistry()
                let dropped = registry.documents.filter { strictExperienceIDs.contains($0.experienceID) }
                for doc in dropped {
                    excludedExperienceDocIDs.insert(doc.id)
                    if let sf = doc.storedFile, !sf.isEmpty { excludedExperienceDocFiles.insert(sf) }
                }
                registry.documents.removeAll { strictExperienceIDs.contains($0.experienceID) }
                try InterviewExperienceDocs.save(registry, to: destination)
            } else {
                try copyRegularFile(from: expDocsSource, to: destination.appendingPathComponent("data/experience-docs.json"))
            }
        }

        for rel in interviewUserFiles where rel != "data/bank.json" && rel != "data/experience-docs.json" {
            if excludeSensitive && rel == "data/resumes.json" { continue }
            let src = root.appendingPathComponent(rel)
            guard fm.fileExists(atPath: src.path) else { continue }
            try copyRegularFile(from: src, to: destination.appendingPathComponent(rel))
        }

        for dirRel in interviewUserDirectories {
            if excludeSensitive && dirRel == "个人简历" { continue }
            let srcDir = root.appendingPathComponent(dirRel, isDirectory: true)
            guard fm.fileExists(atPath: srcDir.path) else { continue }
            let canonicalSrc = srcDir.resolvingSymlinksInPath().standardizedFileURL
            let prefix = canonicalSrc.path.hasSuffix("/") ? canonicalSrc.path : canonicalSrc.path + "/"
            guard let enumerator = fm.enumerator(at: canonicalSrc, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []) else { continue }
            for case let file as URL in enumerator {
                let name = file.lastPathComponent
                if name == ".DS_Store" || name == "__pycache__" || file.pathExtension.lowercased() == "pyc" {
                    if (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { enumerator.skipDescendants() }
                    continue
                }
                let vals = try? file.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if vals?.isSymbolicLink == true || vals?.isDirectory == true { continue }
                let resolved = file.resolvingSymlinksInPath().standardizedFileURL
                guard resolved.path.hasPrefix(prefix) else { continue }
                let subRel = String(resolved.path.dropFirst(prefix.count))
                if excludeSensitive && dirRel == "实习正职文档" {
                    if excludedExperienceDocFiles.contains(subRel) { continue }
                    if excludedExperienceDocIDs.contains(where: { subRel.hasPrefix("_assets/\($0)/") }) { continue }
                }
                try copyRegularFile(from: resolved, to: destination.appendingPathComponent(dirRel).appendingPathComponent(subRel))
            }
        }
    }

    private static func applyStagedInterview(from stagedInterview: URL, to destinationRoot: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: destinationRoot.appendingPathComponent("data/bank.json").path) {
            try InterviewLibrary.prepare(at: destinationRoot)
        }
        for rel in interviewUserFiles {
            let dst = destinationRoot.appendingPathComponent(rel)
            let src = stagedInterview.appendingPathComponent(rel)
            if fm.fileExists(atPath: src.path) {
                try copyRegularFile(from: src, to: dst)
            } else if rel != "data/bank.json" && rel != "data/coach-config.json" && fm.fileExists(atPath: dst.path) {
                try fm.removeItem(at: dst)
            }
        }
        for dirRel in interviewUserDirectories {
            let dstDir = destinationRoot.appendingPathComponent(dirRel, isDirectory: true)
            let srcDir = stagedInterview.appendingPathComponent(dirRel, isDirectory: true)
            if fm.fileExists(atPath: dstDir.path) {
                try fm.removeItem(at: dstDir)
            }
            if fm.fileExists(atPath: srcDir.path) {
                try fm.createDirectory(at: dstDir.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: srcDir, to: dstDir)
            }
        }
        try? fm.removeItem(at: destinationRoot.appendingPathComponent("data/.export-pending.json"))
        try? InterviewLibrary.syncMissingAgentTemplates(in: destinationRoot)
    }

    private static func safeExtract(archiveURL: URL, into staging: URL) throws {
        let fm = FileManager.default
        let listing = try runProcessOutput("/usr/bin/unzip", arguments: ["-Z1", archiveURL.path])
        let entries = listing.split(whereSeparator: \.isNewline).map(String.init)
        guard !entries.isEmpty else {
            throw UnifiedBackupError.invalidArchive("备份包为空或不是有效的压缩归档。")
        }
        guard entries.count <= maxEntryCount else {
            throw UnifiedBackupError.archiveTooLarge
        }
        for entry in entries {
            if entry.hasPrefix("/") || entry.contains("\0") {
                throw UnifiedBackupError.unsafeArchiveEntry(entry)
            }
            let components = entry.split(separator: "/")
            if components.contains("..") {
                throw UnifiedBackupError.unsafeArchiveEntry(entry)
            }
        }
        let totals = try runProcessOutput("/usr/bin/unzip", arguments: ["-Zt", archiveURL.path])
        if let bytes = parseUncompressedBytes(from: totals), bytes > maxUncompressedBytes {
            throw UnifiedBackupError.archiveTooLarge
        }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        try runProcess("/usr/bin/ditto", arguments: ["-x", "-k", "--norsrc", archiveURL.path, staging.path])

        // Verify no symlinks were extracted and total on-disk bytes stay within cap.
        var totalSize: UInt64 = 0
        guard let enumerator = fm.enumerator(at: staging, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey], options: []) else {
            throw UnifiedBackupError.invalidArchive("无法读取解压后的备份内容。")
        }
        for case let item as URL in enumerator {
            let values = try item.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            if values.isSymbolicLink == true {
                throw UnifiedBackupError.unsafeArchiveEntry(item.lastPathComponent)
            }
            if values.isRegularFile == true, let size = values.fileSize, size > 0 {
                totalSize += UInt64(size)
                if totalSize > maxUncompressedBytes {
                    throw UnifiedBackupError.archiveTooLarge
                }
            }
        }
    }

    private static func validateStaging(_ staging: URL) throws -> UnifiedBackupManifest {
        let manifestURL = staging.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw UnifiedBackupError.invalidArchive("备份包缺少 manifest.json，不是有效的 Way2Offer 统一备份。")
        }
        let manifest = try JSONDecoder().decode(UnifiedBackupManifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.schemaVersion == 1 else {
            throw UnifiedBackupError.invalidArchive("不支持的备份格式版本（v\(manifest.schemaVersion)），请升级 Way2Offer 后再试。")
        }
        let actualChecksums = try computeChecksums(under: staging)
        for (path, expected) in manifest.checksums {
            guard actualChecksums[path] == expected else {
                throw UnifiedBackupError.checksumMismatch(path)
            }
        }
        return manifest
    }

    private static func computeChecksums(under root: URL) throws -> [String: String] {
        let fm = FileManager.default
        let canonical = root.resolvingSymlinksInPath().standardizedFileURL
        let prefix = canonical.path.hasSuffix("/") ? canonical.path : canonical.path + "/"
        guard let enumerator = fm.enumerator(at: canonical, includingPropertiesForKeys: [.isRegularFileKey], options: []) else {
            return [:]
        }
        var result: [String: String] = [:]
        for case let file as URL in enumerator {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let resolved = file.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.path.hasPrefix(prefix) else { continue }
            let rel = String(resolved.path.dropFirst(prefix.count))
            if rel == "manifest.json" { continue }
            let digest = SHA256.hash(data: try Data(contentsOf: resolved))
            result[rel] = digest.map { String(format: "%02x", $0) }.joined()
        }
        return result
    }

    private static func parseUncompressedBytes(from summary: String) -> UInt64? {
        // `unzip -Zt` outputs e.g. "12 files, 45678 bytes uncompressed, 12345 bytes compressed:  73.0%"
        guard let range = summary.range(of: #"(\d+)\s+bytes uncompressed"#, options: .regularExpression) else { return nil }
        let digits = summary[range].prefix { $0.isNumber }
        return UInt64(digits)
    }

    private static func writeFile(_ data: Data, relativePath: String, under root: URL) throws {
        let target = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
    }

    private static func copyRegularFile(from src: URL, to dst: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dst.path) {
            try fm.removeItem(at: dst)
        }
        try fm.copyItem(at: src, to: dst)
    }

    private static func runProcess(_ path: String, arguments: [String]) throws {
        _ = try runProcessOutput(path, arguments: arguments)
    }

    private static func runProcessOutput(_ path: String, arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw UnifiedBackupError.commandFailed(errText.isEmpty ? "归档工具退出码 \(process.terminationStatus)" : errText)
        }
        return String(data: outData, encoding: .utf8) ?? ""
    }
}
