import CryptoKit
import Foundation

enum UnifiedBackupGroup: String, CaseIterable, Identifiable, Sendable {
    case workspace
    case knowledge
    case practice
    case career
    case settings

    var id: Self { self }

    func title(zh: Bool) -> String {
        switch self {
        case .workspace: zh ? "学习与便签" : "Workspace & Notes"
        case .knowledge: zh ? "知识库" : "Knowledge Base"
        case .practice: zh ? "模拟面试与复盘" : "Mock & Reviews"
        case .career: zh ? "求职与投递" : "Resume & Jobs"
        case .settings: zh ? "应用配置" : "Preferences"
        }
    }

    var parts: [UnifiedBackupPart] {
        UnifiedBackupPart.allCases.filter { $0.group == self }
    }
}

enum UnifiedBackupPart: String, CaseIterable, Identifiable, Codable, Sendable {
    case workspace = "workspace"
    case quickNotes = "quick_notes"
    case knowledgeBank = "knowledge_bank"
    case algorithmBank = "algorithm_bank"
    case projectBank = "project_bank"
    case projectDocs = "project_docs"
    case experienceBank = "experience_bank"
    case experienceDocs = "experience_docs"
    case personalInterviews = "personal_interviews"
    case externalInterviews = "external_interviews"
    case interviewSessions = "interview_sessions"
    case freeSessions = "free_sessions"
    case memorizationLists = "memorization_lists"
    case interviewPlans = "interview_plans"
    case resumes = "resumes"
    case jobDescriptions = "job_descriptions"
    case jobBoard = "job_board"
    case preferences = "preferences"
    case coachConfig = "coach_config"

    var id: Self { self }

    var group: UnifiedBackupGroup {
        switch self {
        case .workspace, .quickNotes: .workspace
        case .knowledgeBank, .algorithmBank, .projectBank, .projectDocs,
             .experienceBank, .experienceDocs, .personalInterviews, .externalInterviews: .knowledge
        case .interviewSessions, .freeSessions, .memorizationLists, .interviewPlans: .practice
        case .resumes, .jobDescriptions, .jobBoard: .career
        case .preferences, .coachConfig: .settings
        }
    }

    func title(zh: Bool) -> String {
        switch self {
        case .workspace: zh ? "学习工作区" : "Workspace"
        case .quickNotes: zh ? "随手便签" : "Quick Notes"
        case .knowledgeBank: zh ? "八股题库" : "Fundamentals"
        case .algorithmBank: zh ? "算法题库" : "Algorithms"
        case .projectBank: zh ? "项目题库" : "Project Q&A"
        case .projectDocs: zh ? "项目文档" : "Project Docs"
        case .experienceBank: zh ? "实习/正职题库" : "Experience Q&A"
        case .experienceDocs: zh ? "实习/正职文档" : "Experience Docs"
        case .personalInterviews: zh ? "个人面经" : "Personal Interviews"
        case .externalInterviews: zh ? "外部面经与原文" : "External Interviews"
        case .interviewSessions: zh ? "题库模拟复盘" : "Mock Reviews"
        case .freeSessions: zh ? "自由模拟复盘" : "Free AI Reviews"
        case .memorizationLists: zh ? "每日背诵清单" : "Study Lists"
        case .interviewPlans: zh ? "专项组卷/试卷" : "Exam Plans"
        case .resumes: zh ? "个人简历" : "Resumes"
        case .jobDescriptions: zh ? "岗位 JD 库" : "Job Descriptions"
        case .jobBoard: zh ? "投递进度看板" : "Job Tracker"
        case .preferences: zh ? "外观与 AI 配置" : "Appearance & AI"
        case .coachConfig: zh ? "题库与同步偏好" : "Library Prefs"
        }
    }

    var isConfigPart: Bool {
        self == .preferences || self == .coachConfig
    }

    static let interviewParts: Set<UnifiedBackupPart> = [
        .knowledgeBank, .algorithmBank, .projectBank, .projectDocs,
        .experienceBank, .experienceDocs, .personalInterviews, .externalInterviews,
        .interviewSessions, .freeSessions, .memorizationLists, .interviewPlans,
        .resumes, .jobDescriptions, .jobBoard, .coachConfig
    ]

    static let questionBankParts: Set<UnifiedBackupPart> = [
        .knowledgeBank, .algorithmBank, .projectBank, .experienceBank
    ]

    static let bankJSONParts: Set<UnifiedBackupPart> = [
        .knowledgeBank, .algorithmBank, .projectBank, .experienceBank,
        .personalInterviews, .externalInterviews
    ]

    static func part(forQuestionSection section: String) -> UnifiedBackupPart? {
        switch section {
        case "八股", "业务": .knowledgeBank
        case "算法": .algorithmBank
        case "项目": .projectBank
        case "实习/正职": .experienceBank
        default: nil
        }
    }

    static func part(forGroupID groupID: String) -> UnifiedBackupPart? {
        if groupID.hasPrefix("八股:") || groupID.hasPrefix("业务:") { return .knowledgeBank }
        if groupID.hasPrefix("算法:") { return .algorithmBank }
        if groupID.hasPrefix("project:") { return .projectBank }
        if groupID.hasPrefix("experience:") { return .experienceBank }
        return nil
    }
}

struct UnifiedBackupOptions: Sendable, Equatable {
    var parts: Set<UnifiedBackupPart> = Set(UnifiedBackupPart.allCases)
    /// When true, omits personal resumes and redacts strict-confidentiality experiences.
    var excludeSensitive: Bool = false

    static let full = UnifiedBackupOptions()

    init(parts: Set<UnifiedBackupPart> = Set(UnifiedBackupPart.allCases), excludeSensitive: Bool = false) {
        self.parts = parts
        self.excludeSensitive = excludeSensitive
    }

    var includeWorkspace: Bool {
        get { parts.contains(.workspace) }
        set { setPart(.workspace, enabled: newValue) }
    }
    var includeQuickNotes: Bool {
        get { parts.contains(.quickNotes) }
        set { setPart(.quickNotes, enabled: newValue) }
    }
    var includeInterviewLibrary: Bool {
        get { !selectedInterviewParts.isEmpty }
        set {
            if newValue { parts.formUnion(UnifiedBackupPart.interviewParts) }
            else { parts.subtract(UnifiedBackupPart.interviewParts) }
        }
    }
    var includePreferences: Bool {
        get { parts.contains(.preferences) }
        set { setPart(.preferences, enabled: newValue) }
    }

    var selectedInterviewParts: Set<UnifiedBackupPart> {
        parts.intersection(UnifiedBackupPart.interviewParts)
    }

    var effectiveParts: Set<UnifiedBackupPart> {
        var result = parts
        if excludeSensitive { result.remove(.resumes) }
        return result
    }

    var isFullInterviewSelection: Bool {
        selectedInterviewParts == UnifiedBackupPart.interviewParts
    }

    var isPartialExport: Bool {
        parts != Set(UnifiedBackupPart.allCases)
    }

    var isSensitiveOptionApplicable: Bool {
        parts.contains(.resumes) || parts.contains(.experienceBank) || parts.contains(.experienceDocs)
    }

    mutating func setPart(_ part: UnifiedBackupPart, enabled: Bool) {
        if enabled { parts.insert(part) } else { parts.remove(part) }
    }
}

struct UnifiedBackupManifest: Codable, Sendable, Equatable {
    var schemaVersion: Int = 1
    var appVersion: String
    var exportedAt: String
    var includedScopes: [String]
    var includedParts: [String]? = nil
    var partCounts: [String: Int]? = nil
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
    var availableParts: [UnifiedBackupPart] = []
    var partCounts: [UnifiedBackupPart: Int] = [:]
    var isLegacyFullInterviewArchive: Bool = false
}

struct UnifiedBackupImportResult: Sendable, Equatable {
    var restoredScopes: [String]
    var restoredParts: [UnifiedBackupPart] = []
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
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.5.0"
    ) throws -> UnifiedBackupManifest {
        let effectiveParts = options.effectiveParts
        guard !effectiveParts.isEmpty else {
            throw UnifiedBackupError.invalidArchive("请至少选择一个可导出的模块。")
        }

        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("Way2Offer-Export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var scopes: [String] = []
        var exportedPartsSet = Set<UnifiedBackupPart>()
        var partCounts: [String: Int] = [:]

        if effectiveParts.contains(.workspace), let workspace {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try writeFile(try encoder.encode(workspace), relativePath: "workspace/workspace.json", under: staging)
            scopes.append("workspace")
            exportedPartsSet.insert(.workspace)
            partCounts[UnifiedBackupPart.workspace.rawValue] = workspaceItemCount(workspace)
        }
        if effectiveParts.contains(.quickNotes), let quickNotesData, !quickNotesData.isEmpty {
            try writeFile(quickNotesData, relativePath: "workspace/quick-notes.json", under: staging)
            scopes.append("quick_notes")
            exportedPartsSet.insert(.quickNotes)
            partCounts[UnifiedBackupPart.quickNotes.rawValue] = quickNotesItemCount(quickNotesData)
        }
        let effectiveInterviewParts = effectiveParts.intersection(UnifiedBackupPart.interviewParts)
        if !effectiveInterviewParts.isEmpty, let interviewRoot, fm.fileExists(atPath: interviewRoot.path) {
            let interviewCounts = try stageInterviewLibrary(
                from: interviewRoot,
                into: staging.appendingPathComponent("interview", isDirectory: true),
                parts: effectiveInterviewParts,
                excludeSensitive: options.excludeSensitive
            )
            scopes.append("interview")
            for part in effectiveInterviewParts {
                exportedPartsSet.insert(part)
                partCounts[part.rawValue] = interviewCounts[part] ?? 0
            }
        }
        if effectiveParts.contains(.preferences), let preferences {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try writeFile(try encoder.encode(preferences), relativePath: "preferences.json", under: staging)
            scopes.append("preferences")
            exportedPartsSet.insert(.preferences)
            partCounts[UnifiedBackupPart.preferences.rawValue] = 1
        }
        guard !exportedPartsSet.isEmpty else {
            throw UnifiedBackupError.invalidArchive("所选模块暂无可导出的数据。")
        }

        let orderedParts = UnifiedBackupPart.allCases.filter { exportedPartsSet.contains($0) }.map(\.rawValue)
        let isPartialInterviewExport = !effectiveInterviewParts.isEmpty && !options.isFullInterviewSelection
        let checksums = try computeChecksums(under: staging)
        let manifest = UnifiedBackupManifest(
            schemaVersion: isPartialInterviewExport ? 2 : 1,
            appVersion: appVersion,
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            includedScopes: scopes,
            includedParts: orderedParts,
            partCounts: partCounts,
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
        return resolveInspection(staging: staging, manifest: manifest)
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
        let inspection = resolveInspection(staging: staging, manifest: manifest)
        let targetParts = options.parts.intersection(Set(inspection.availableParts))

        // Pre-validate all selected payloads before mutating any live user data.
        var decodedWorkspace: WorkspaceData?
        let wsURL = staging.appendingPathComponent("workspace/workspace.json")
        if targetParts.contains(.workspace), fm.fileExists(atPath: wsURL.path) {
            decodedWorkspace = try JSONDecoder().decode(WorkspaceData.self, from: try Data(contentsOf: wsURL))
        }
        var quickNotesBytes: Data?
        let notesURL = staging.appendingPathComponent("workspace/quick-notes.json")
        if targetParts.contains(.quickNotes), fm.fileExists(atPath: notesURL.path) {
            let raw = try Data(contentsOf: notesURL)
            _ = try JSONSerialization.jsonObject(with: raw)
            quickNotesBytes = raw
        }
        let stagedInterview = staging.appendingPathComponent("interview", isDirectory: true)
        let targetInterviewParts = targetParts.intersection(UnifiedBackupPart.interviewParts)
        var missingPaths: [String] = []
        var preparedBank: InterviewRecord?
        let isFullInterviewReplace = !targetInterviewParts.isEmpty && (
            targetInterviewParts == UnifiedBackupPart.interviewParts ||
            (inspection.isLegacyFullInterviewArchive && targetInterviewParts == Set(inspection.availableParts).intersection(UnifiedBackupPart.interviewParts))
        )
        if !targetInterviewParts.isEmpty {
            try prevalidateStagedInterviewFiles(in: stagedInterview, parts: targetInterviewParts)
            let stagedBankURL = stagedInterview.appendingPathComponent("data/bank.json")
            let needsBank = !targetInterviewParts.intersection(UnifiedBackupPart.bankJSONParts).isEmpty
                || targetInterviewParts.contains(.projectDocs) || targetInterviewParts.contains(.experienceDocs)
            if needsBank, fm.fileExists(atPath: stagedBankURL.path) {
                let stagedBank = try InterviewRepository(root: stagedInterview).read("data/bank.json")
                try InterviewLibrary.validate(stagedBank)
                if targetInterviewParts.contains(.projectBank) || targetInterviewParts.contains(.projectDocs) {
                    for proj in stagedBank.records("projects") {
                        let path = proj.text("source_root").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !path.isEmpty && !fm.fileExists(atPath: path) {
                            missingPaths.append("\(proj.text("name")): \(path)")
                        }
                    }
                }
                if targetInterviewParts.contains(.experienceBank) || targetInterviewParts.contains(.experienceDocs) {
                    for exp in stagedBank.records("experiences") {
                        let path = exp.text("workspace_root").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !path.isEmpty && !fm.fileExists(atPath: path) {
                            missingPaths.append("\(exp.text("name")): \(path)")
                        }
                    }
                }
                if isFullInterviewReplace || targetInterviewParts.isSuperset(of: UnifiedBackupPart.bankJSONParts) {
                    preparedBank = stagedBank
                } else {
                    let existingBank = loadExistingBank(at: interviewRoot)
                    let merged = mergeBank(target: existingBank, incoming: stagedBank, parts: targetInterviewParts)
                    try InterviewLibrary.validate(merged)
                    preparedBank = merged
                }
            }
        }
        var decodedPrefs: UnifiedBackupPreferences?
        let prefsURL = staging.appendingPathComponent("preferences.json")
        if targetParts.contains(.preferences), fm.fileExists(atPath: prefsURL.path) {
            decodedPrefs = try JSONDecoder().decode(UnifiedBackupPreferences.self, from: Data(contentsOf: prefsURL))
        }
        guard decodedWorkspace != nil || quickNotesBytes != nil || !targetInterviewParts.isEmpty || decodedPrefs != nil else {
            throw UnifiedBackupError.invalidArchive("未选择或备份包中不包含可恢复的内容。")
        }

        var restoredScopes: [String] = []
        var restoredPartsSet = Set<UnifiedBackupPart>()
        if let decodedWorkspace, let workspaceHandler {
            try workspaceHandler(decodedWorkspace)
            restoredScopes.append("workspace")
            restoredPartsSet.insert(.workspace)
        }
        if let quickNotesBytes, let quickNotesHandler {
            try quickNotesHandler(quickNotesBytes)
            restoredScopes.append("quick_notes")
            restoredPartsSet.insert(.quickNotes)
        }
        if !targetInterviewParts.isEmpty, let interviewRoot {
            try applyStagedInterview(
                from: stagedInterview,
                to: interviewRoot,
                parts: targetInterviewParts,
                mergedBank: preparedBank,
                isFullReplace: isFullInterviewReplace
            )
            restoredScopes.append("interview")
            restoredPartsSet.formUnion(targetInterviewParts)
        }
        var requiresAPIKeyReentry = false
        if let decodedPrefs, let preferencesHandler {
            try preferencesHandler(decodedPrefs)
            restoredScopes.append("preferences")
            restoredPartsSet.insert(.preferences)
            requiresAPIKeyReentry = !(decodedPrefs.aiProfiles ?? []).isEmpty
        }
        return UnifiedBackupImportResult(
            restoredScopes: restoredScopes,
            restoredParts: UnifiedBackupPart.allCases.filter { restoredPartsSet.contains($0) },
            missingLocalPaths: missingPaths,
            requiresAPIKeyReentry: requiresAPIKeyReentry,
            rollbackBackupURL: rollbackBackupURL
        )
    }

    private static func stageInterviewLibrary(
        from root: URL,
        into destination: URL,
        parts: Set<UnifiedBackupPart>,
        excludeSensitive: Bool
    ) throws -> [UnifiedBackupPart: Int] {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        var strictExperienceIDs = Set<String>()
        let bankSource = root.appendingPathComponent("data/bank.json")
        var sourceBank: InterviewRecord?
        if fm.fileExists(atPath: bankSource.path) {
            let repo = InterviewRepository(root: root)
            var loaded = try repo.read("data/bank.json")
            if excludeSensitive {
                var exps = loaded.records("experiences")
                for i in exps.indices where exps[i].text("confidentiality") == InterviewExperienceConfidentiality.strict.rawValue {
                    strictExperienceIDs.insert(exps[i].text("id"))
                    exps[i]["company"] = .string("")
                    exps[i]["team"] = .string("")
                }
                if !strictExperienceIDs.isEmpty {
                    loaded["experiences"] = .array(exps.map(InterviewValue.object))
                }
            }
            sourceBank = loaded
        }

        // Handle project docs & experience docs first so we know referenced entity IDs when exporting docs without banks.
        var referencedProjectIDs = Set<String>()
        if parts.contains(.projectDocs) {
            let projDocsSrc = root.appendingPathComponent("data/project-docs.json")
            if fm.fileExists(atPath: projDocsSrc.path) {
                if let reg = try? InterviewProjectDocs.load(from: root) {
                    referencedProjectIDs = Set(reg.documents.map(\.projectID))
                }
                try copyRegularFile(from: projDocsSrc, to: destination.appendingPathComponent("data/project-docs.json"))
            }
            try copySafeDirectory(from: root.appendingPathComponent("项目文档", isDirectory: true), to: destination.appendingPathComponent("项目文档", isDirectory: true))
        }

        var referencedExperienceIDs = Set<String>()
        var excludedExperienceDocFiles = Set<String>()
        var excludedExperienceDocIDs = Set<String>()
        if parts.contains(.experienceDocs) {
            let expDocsSource = root.appendingPathComponent("data/experience-docs.json")
            if fm.fileExists(atPath: expDocsSource.path) {
                var registry = (try? InterviewExperienceDocs.load(from: root)) ?? InterviewExperienceDocsRegistry()
                if excludeSensitive && !strictExperienceIDs.isEmpty {
                    for doc in registry.documents where strictExperienceIDs.contains(doc.experienceID) {
                        excludedExperienceDocIDs.insert(doc.id)
                        if let sf = doc.storedFile, !sf.isEmpty { excludedExperienceDocFiles.insert(sf) }
                    }
                    registry.documents.removeAll { strictExperienceIDs.contains($0.experienceID) }
                    try InterviewExperienceDocs.save(registry, to: destination)
                } else {
                    try copyRegularFile(from: expDocsSource, to: destination.appendingPathComponent("data/experience-docs.json"))
                }
                referencedExperienceIDs = Set(registry.documents.map(\.experienceID))
            }
            try copySafeDirectory(
                from: root.appendingPathComponent("实习正职文档", isDirectory: true),
                to: destination.appendingPathComponent("实习正职文档", isDirectory: true),
                skipSubpath: { subRel in
                    guard excludeSensitive else { return false }
                    if excludedExperienceDocFiles.contains(subRel) { return true }
                    return excludedExperienceDocIDs.contains(where: { subRel.hasPrefix("_assets/\($0)/") })
                }
            )
        }

        var exportedBankData: Data?
        let needsBankJSON = !parts.intersection(UnifiedBackupPart.bankJSONParts).isEmpty
            || !referencedProjectIDs.isEmpty || !referencedExperienceIDs.isEmpty
        if needsBankJSON, let sourceBank {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let stagedBank: InterviewRecord
            if parts.isSuperset(of: UnifiedBackupPart.bankJSONParts) {
                stagedBank = sourceBank
            } else {
                stagedBank = filterBankForExport(
                    sourceBank,
                    parts: parts,
                    referencedProjectIDs: referencedProjectIDs,
                    referencedExperienceIDs: referencedExperienceIDs
                )
            }
            let bytes = try encoder.encode(stagedBank)
            exportedBankData = bytes
            try writeFile(bytes, relativePath: "data/bank.json", under: destination)
        }

        try stageSecondaryInterviewParts(from: root, into: destination, parts: parts, excludeSensitive: excludeSensitive, exportedBankData: exportedBankData)
        return computeInterviewCounts(in: destination)
    }

    private static func stageSecondaryInterviewParts(
        from root: URL,
        into destination: URL,
        parts: Set<UnifiedBackupPart>,
        excludeSensitive: Bool,
        exportedBankData: Data?
    ) throws {
        let fm = FileManager.default
        let filePairs: [(UnifiedBackupPart, String)] = [
            (.resumes, "data/resumes.json"),
            (.jobDescriptions, "data/job_descriptions.json"),
            (.jobBoard, "data/job_board.json"),
            (.coachConfig, "data/coach-config.json")
        ]
        for (part, rel) in filePairs {
            guard parts.contains(part) else { continue }
            if excludeSensitive && part == .resumes { continue }
            let src = root.appendingPathComponent(rel)
            if fm.fileExists(atPath: src.path) {
                try copyRegularFile(from: src, to: destination.appendingPathComponent(rel))
            }
        }
        let dirPairs: [(UnifiedBackupPart, [String])] = [
            (.externalInterviews, ["面经/原文", "面经/导入记录"]),
            (.interviewSessions, ["练习记录/sessions"]),
            (.freeSessions, ["练习记录/free_sessions"]),
            (.memorizationLists, ["练习记录/memorization"]),
            (.interviewPlans, ["data/plans"]),
            (.resumes, ["个人简历"])
        ]
        for (part, dirs) in dirPairs {
            guard parts.contains(part) else { continue }
            if excludeSensitive && part == .resumes { continue }
            for dirRel in dirs {
                try copySafeDirectory(
                    from: root.appendingPathComponent(dirRel, isDirectory: true),
                    to: destination.appendingPathComponent(dirRel, isDirectory: true)
                )
            }
        }
        // Question images: copy all if all 4 question banks are selected; otherwise copy referenced ones.
        let imagesSrc = root.appendingPathComponent("题目图片", isDirectory: true)
        if fm.fileExists(atPath: imagesSrc.path) {
            if parts.isSuperset(of: UnifiedBackupPart.questionBankParts) {
                try copySafeDirectory(from: imagesSrc, to: destination.appendingPathComponent("题目图片", isDirectory: true))
            } else if let bankData = exportedBankData,
                      !parts.intersection(UnifiedBackupPart.questionBankParts).isEmpty || parts.contains(.personalInterviews) {
                let referenced = referencedQuestionImageFiles(in: bankData)
                if !referenced.isEmpty {
                    try copySafeDirectory(
                        from: imagesSrc,
                        to: destination.appendingPathComponent("题目图片", isDirectory: true),
                        skipSubpath: { !referenced.contains($0) }
                    )
                }
            }
        }
    }

    private static func filterBankForExport(
        _ bank: InterviewRecord,
        parts: Set<UnifiedBackupPart>,
        referencedProjectIDs: Set<String>,
        referencedExperienceIDs: Set<String>
    ) -> InterviewRecord {
        var out: InterviewRecord = [
            "schema_version": bank["schema_version"] ?? .number(1)
        ]
        let filteredQuestions = bank.records("questions").filter { q in
            guard let part = UnifiedBackupPart.part(forQuestionSection: q.text("section")) else { return false }
            return parts.contains(part)
        }
        let exportedQIDs = Set(filteredQuestions.map { $0.text("id") })
        out["questions"] = .array(filteredQuestions.map(InterviewValue.object))

        let allProjects = bank.records("projects")
        let keptProjects: [InterviewRecord] = if parts.contains(.projectBank) {
            allProjects
        } else if parts.contains(.projectDocs) {
            allProjects.filter { referencedProjectIDs.contains($0.text("id")) }
        } else {
            []
        }
        out["projects"] = .array(keptProjects.map(InterviewValue.object))

        let allExperiences = bank.records("experiences")
        let keptExperiences: [InterviewRecord] = if parts.contains(.experienceBank) {
            allExperiences
        } else if parts.contains(.experienceDocs) {
            allExperiences.filter { referencedExperienceIDs.contains($0.text("id")) }
        } else {
            []
        }
        if !keptExperiences.isEmpty || parts.contains(.experienceBank) {
            out["experiences"] = .array(keptExperiences.map(InterviewValue.object))
        }

        if parts.contains(.personalInterviews), let personal = bank["personal_interviews"] {
            out["personal_interviews"] = personal
        }
        out["interviews"] = parts.contains(.externalInterviews) ? (bank["interviews"] ?? .array([])) : .array([])

        if parts.contains(.knowledgeBank), let catalog = bank["topic_catalog"] {
            out["topic_catalog"] = catalog
        }
        if parts.contains(.algorithmBank) {
            if let topN = bank["codetop_top_n"] { out["codetop_top_n"] = topN }
            if let hot100 = bank["hot100_enabled"] { out["hot100_enabled"] = hot100 }
        }
        if case .array(let order) = bank["group_order"] {
            let kept = order.filter { val in
                guard let part = UnifiedBackupPart.part(forGroupID: val.text) else { return false }
                return parts.contains(part)
            }
            if !kept.isEmpty { out["group_order"] = .array(kept) }
        }
        if case .object(let qOrder) = bank["question_order"] {
            var keptOrder: InterviewRecord = [:]
            for (groupID, val) in qOrder {
                guard let part = UnifiedBackupPart.part(forGroupID: groupID), parts.contains(part),
                      case .array(let ids) = val else { continue }
                let filtered = ids.filter { exportedQIDs.contains($0.text) }
                if !filtered.isEmpty { keptOrder[groupID] = .array(filtered) }
            }
            if !keptOrder.isEmpty { out["question_order"] = .object(keptOrder) }
        }
        for key in ["memorization_bank_ids", "pinned_question_ids", "starred_question_ids"] {
            if case .array(let ids) = bank[key] {
                let filtered = ids.filter { exportedQIDs.contains($0.text) }
                if !filtered.isEmpty { out[key] = .array(filtered) }
            }
        }
        return out
    }

    private static func applyStagedInterview(
        from stagedInterview: URL,
        to destinationRoot: URL,
        parts: Set<UnifiedBackupPart>,
        mergedBank: InterviewRecord?,
        isFullReplace: Bool
    ) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: destinationRoot.appendingPathComponent("data/bank.json").path) {
            try InterviewLibrary.prepare(at: destinationRoot)
        }
        if let mergedBank {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try writeFile(try encoder.encode(mergedBank), relativePath: "data/bank.json", under: destinationRoot)
        }

        let filePairs: [(UnifiedBackupPart, String, Bool)] = [
            (.projectDocs, "data/project-docs.json", true),
            (.experienceDocs, "data/experience-docs.json", true),
            (.resumes, "data/resumes.json", true),
            (.jobDescriptions, "data/job_descriptions.json", true),
            (.jobBoard, "data/job_board.json", true),
            (.coachConfig, "data/coach-config.json", false)
        ]
        for (part, rel, removeIfAbsent) in filePairs where parts.contains(part) {
            let src = stagedInterview.appendingPathComponent(rel)
            let dst = destinationRoot.appendingPathComponent(rel)
            if fm.fileExists(atPath: src.path) {
                try copyRegularFile(from: src, to: dst)
            } else if removeIfAbsent && fm.fileExists(atPath: dst.path) {
                try fm.removeItem(at: dst)
            }
        }

        let dirPairs: [(UnifiedBackupPart, [String])] = [
            (.projectDocs, ["项目文档"]),
            (.experienceDocs, ["实习正职文档"]),
            (.externalInterviews, ["面经/原文", "面经/导入记录"]),
            (.interviewSessions, ["练习记录/sessions"]),
            (.freeSessions, ["练习记录/free_sessions"]),
            (.memorizationLists, ["练习记录/memorization"]),
            (.interviewPlans, ["data/plans"]),
            (.resumes, ["个人简历"])
        ]
        for (part, dirs) in dirPairs where parts.contains(part) {
            for dirRel in dirs {
                let dstDir = destinationRoot.appendingPathComponent(dirRel, isDirectory: true)
                let srcDir = stagedInterview.appendingPathComponent(dirRel, isDirectory: true)
                if fm.fileExists(atPath: dstDir.path) { try fm.removeItem(at: dstDir) }
                if fm.fileExists(atPath: srcDir.path) {
                    try fm.createDirectory(at: dstDir.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.copyItem(at: srcDir, to: dstDir)
                }
            }
        }

        // Question images: replace on full question-bank replace, additive merge on partial import.
        let srcImages = stagedInterview.appendingPathComponent("题目图片", isDirectory: true)
        let dstImages = destinationRoot.appendingPathComponent("题目图片", isDirectory: true)
        if isFullReplace || parts.isSuperset(of: UnifiedBackupPart.questionBankParts) {
            if fm.fileExists(atPath: dstImages.path) { try fm.removeItem(at: dstImages) }
            if fm.fileExists(atPath: srcImages.path) {
                try fm.copyItem(at: srcImages, to: dstImages)
            }
        } else if !parts.intersection(UnifiedBackupPart.questionBankParts).isEmpty || parts.contains(.personalInterviews) {
            if fm.fileExists(atPath: srcImages.path) {
                try copySafeDirectory(from: srcImages, to: dstImages)
            }
        }

        try? fm.removeItem(at: destinationRoot.appendingPathComponent("data/.export-pending.json"))
        InterviewLibrary.syncMissingAgentTemplates(in: destinationRoot)
    }

    private static func loadExistingBank(at interviewRoot: URL?) -> InterviewRecord {
        if let root = interviewRoot,
           FileManager.default.fileExists(atPath: root.appendingPathComponent("data/bank.json").path),
           let existing = try? InterviewRepository(root: root).read("data/bank.json") {
            return existing
        }
        return [
            "schema_version": .number(1),
            "projects": .array([]),
            "questions": .array([]),
            "interviews": .array([])
        ]
    }

    private static func mergeBank(target: InterviewRecord, incoming: InterviewRecord, parts: Set<UnifiedBackupPart>) -> InterviewRecord {
        var out = target
        if out["schema_version"] == nil { out["schema_version"] = incoming["schema_version"] ?? .number(1) }

        if parts.contains(.projectBank) {
            out["projects"] = .array(incoming.records("projects").map(InterviewValue.object))
        } else if parts.contains(.projectDocs) {
            var merged = target.records("projects")
            let existingIDs = Set(merged.map { $0.text("id") })
            for proj in incoming.records("projects") where !existingIDs.contains(proj.text("id")) {
                merged.append(proj)
            }
            out["projects"] = .array(merged.map(InterviewValue.object))
        }

        if parts.contains(.experienceBank) {
            out["experiences"] = .array(incoming.records("experiences").map(InterviewValue.object))
        } else if parts.contains(.experienceDocs) {
            var merged = target.records("experiences")
            let existingIDs = Set(merged.map { $0.text("id") })
            for exp in incoming.records("experiences") where !existingIDs.contains(exp.text("id")) {
                merged.append(exp)
            }
            if !merged.isEmpty { out["experiences"] = .array(merged.map(InterviewValue.object)) }
        }

        let importedQParts = parts.intersection(UnifiedBackupPart.questionBankParts)
        if !importedQParts.isEmpty {
            let incomingQuestions = incoming.records("questions").filter { q in
                UnifiedBackupPart.part(forQuestionSection: q.text("section")).map(importedQParts.contains) == true
            }
            let incomingIDs = Set(incomingQuestions.map { $0.text("id") })
            let targetQuestions = target.records("questions")
            let replacedIDs = Set(targetQuestions.filter { q in
                UnifiedBackupPart.part(forQuestionSection: q.text("section")).map(importedQParts.contains) == true
            }.map { $0.text("id") })
            let keptQuestions = targetQuestions.filter { q in
                let id = q.text("id")
                return !replacedIDs.contains(id) && !incomingIDs.contains(id)
            }
            let allQuestions = keptQuestions + incomingQuestions
            let validIDs = Set(allQuestions.map { $0.text("id") })
            out["questions"] = .array(allQuestions.map(InterviewValue.object))

            for key in ["memorization_bank_ids", "pinned_question_ids", "starred_question_ids"] {
                var seen = Set<String>()
                var mergedIDs: [String] = []
                for id in target.strings(key) where !replacedIDs.contains(id) && !incomingIDs.contains(id) && validIDs.contains(id) {
                    if seen.insert(id).inserted { mergedIDs.append(id) }
                }
                for id in incoming.strings(key) where incomingIDs.contains(id) {
                    if seen.insert(id).inserted { mergedIDs.append(id) }
                }
                if !mergedIDs.isEmpty || target[key] != nil {
                    out[key] = .array(mergedIDs.map(InterviewValue.string))
                }
            }

            var seenGroups = Set<String>()
            var mergedGroupOrder: [String] = []
            for gid in target.strings("group_order") where UnifiedBackupPart.part(forGroupID: gid).map(importedQParts.contains) != true {
                if seenGroups.insert(gid).inserted { mergedGroupOrder.append(gid) }
            }
            for gid in incoming.strings("group_order") where UnifiedBackupPart.part(forGroupID: gid).map(importedQParts.contains) == true {
                if seenGroups.insert(gid).inserted { mergedGroupOrder.append(gid) }
            }
            if !mergedGroupOrder.isEmpty { out["group_order"] = .array(mergedGroupOrder.map(InterviewValue.string)) }

            var mergedQOrder: InterviewRecord = [:]
            if case .object(let oldMap) = target["question_order"] {
                for (k, v) in oldMap where UnifiedBackupPart.part(forGroupID: k).map(importedQParts.contains) != true {
                    mergedQOrder[k] = v
                }
            }
            if case .object(let newMap) = incoming["question_order"] {
                for (k, v) in newMap where UnifiedBackupPart.part(forGroupID: k).map(importedQParts.contains) == true {
                    mergedQOrder[k] = v
                }
            }
            if !mergedQOrder.isEmpty { out["question_order"] = .object(mergedQOrder) }
        }

        if parts.contains(.knowledgeBank), let catalog = incoming["topic_catalog"] {
            out["topic_catalog"] = catalog
        }
        if parts.contains(.algorithmBank) {
            if let topN = incoming["codetop_top_n"] { out["codetop_top_n"] = topN }
            if let hot100 = incoming["hot100_enabled"] { out["hot100_enabled"] = hot100 }
        }
        if parts.contains(.personalInterviews) {
            out["personal_interviews"] = incoming["personal_interviews"] ?? .array([])
        }
        if parts.contains(.externalInterviews) {
            out["interviews"] = incoming["interviews"] ?? .array([])
        }
        return out
    }

    private static func prevalidateStagedInterviewFiles(in stagedInterview: URL, parts: Set<UnifiedBackupPart>) throws {
        let fm = FileManager.default
        let checks: [(UnifiedBackupPart, String)] = [
            (.projectDocs, "data/project-docs.json"),
            (.experienceDocs, "data/experience-docs.json"),
            (.resumes, "data/resumes.json"),
            (.jobDescriptions, "data/job_descriptions.json"),
            (.jobBoard, "data/job_board.json"),
            (.coachConfig, "data/coach-config.json")
        ]
        for (part, rel) in checks where parts.contains(part) {
            let url = stagedInterview.appendingPathComponent(rel)
            if fm.fileExists(atPath: url.path) {
                _ = try JSONSerialization.jsonObject(with: try Data(contentsOf: url))
            }
        }
    }

    private static func resolveInspection(staging: URL, manifest: UnifiedBackupManifest) -> UnifiedBackupInspection {
        let fm = FileManager.default
        let wsURL = staging.appendingPathComponent("workspace/workspace.json")
        let notesURL = staging.appendingPathComponent("workspace/quick-notes.json")
        let prefsURL = staging.appendingPathComponent("preferences.json")
        let interviewDir = staging.appendingPathComponent("interview", isDirectory: true)

        let hasWS = fm.fileExists(atPath: wsURL.path)
        let hasNotes = fm.fileExists(atPath: notesURL.path)
        let hasPrefs = fm.fileExists(atPath: prefsURL.path)
        let hasBank = fm.fileExists(atPath: interviewDir.appendingPathComponent("data/bank.json").path)

        var computedCounts: [UnifiedBackupPart: Int] = computeInterviewCounts(in: interviewDir)
        if hasWS, let raw = try? Data(contentsOf: wsURL), let ws = try? JSONDecoder().decode(WorkspaceData.self, from: raw) {
            computedCounts[.workspace] = workspaceItemCount(ws)
        }
        if hasNotes, let raw = try? Data(contentsOf: notesURL) {
            computedCounts[.quickNotes] = quickNotesItemCount(raw)
        }
        if hasPrefs { computedCounts[.preferences] = 1 }

        var availableSet = Set<UnifiedBackupPart>()
        var isLegacyFull = false
        if let rawParts = manifest.includedParts {
            for raw in rawParts {
                guard let part = UnifiedBackupPart(rawValue: raw) else { continue }
                if part == .workspace && !hasWS { continue }
                if part == .quickNotes && !hasNotes { continue }
                if part == .preferences && !hasPrefs { continue }
                availableSet.insert(part)
            }
        } else {
            if hasWS { availableSet.insert(.workspace) }
            if hasNotes { availableSet.insert(.quickNotes) }
            if hasPrefs { availableSet.insert(.preferences) }
            if hasBank {
                isLegacyFull = true
                availableSet.formUnion(UnifiedBackupPart.interviewParts)
                if manifest.sanitizedExport && !fm.fileExists(atPath: interviewDir.appendingPathComponent("data/resumes.json").path) {
                    availableSet.remove(.resumes)
                }
            }
        }

        let available = UnifiedBackupPart.allCases.filter { availableSet.contains($0) }
        var counts: [UnifiedBackupPart: Int] = [:]
        for part in available {
            counts[part] = manifest.partCounts?[part.rawValue] ?? computedCounts[part] ?? 0
        }
        return UnifiedBackupInspection(
            manifest: manifest,
            containsWorkspace: availableSet.contains(.workspace),
            containsQuickNotes: availableSet.contains(.quickNotes),
            containsInterviewLibrary: !availableSet.intersection(UnifiedBackupPart.interviewParts).isEmpty,
            containsPreferences: availableSet.contains(.preferences),
            availableParts: available,
            partCounts: counts,
            isLegacyFullInterviewArchive: isLegacyFull
        )
    }

    private static func safeExtract(archiveURL: URL, into staging: URL) throws {
        let fm = FileManager.default
        // Use bsdtar (`tar -tf`) rather than Apple Info-ZIP `unzip -Z1`, which mangles UTF-8 CJK paths on macOS.
        let listing = try runProcessOutput("/usr/bin/tar", arguments: ["-tf", archiveURL.path])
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
        guard manifest.schemaVersion == 1 || manifest.schemaVersion == 2 else {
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

    private static func copySafeDirectory(from srcDir: URL, to dstDir: URL, skipSubpath: ((String) -> Bool)? = nil) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: srcDir.path) else { return }
        let canonicalSrc = srcDir.resolvingSymlinksInPath().standardizedFileURL
        let prefix = canonicalSrc.path.hasSuffix("/") ? canonicalSrc.path : canonicalSrc.path + "/"
        guard let enumerator = fm.enumerator(at: canonicalSrc, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []) else { return }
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
            if skipSubpath?(subRel) == true { continue }
            try copyRegularFile(from: resolved, to: dstDir.appendingPathComponent(subRel))
        }
    }

    private static func referencedQuestionImageFiles(in bankData: Data) -> Set<String> {
        guard let text = String(data: bankData, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: #"(?:题目图片|%E9%A2%98%E7%9B%AE%E5%9B%BE%E7%89%87)/([^"'\s)\\?#]+)"#) else {
            return []
        }
        var files = Set<String>()
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches where match.numberOfRanges > 1 {
            let raw = nsText.substring(with: match.range(at: 1))
            let decoded = raw.removingPercentEncoding ?? raw
            if !decoded.isEmpty && !decoded.contains("..") && !decoded.contains("/") {
                files.insert(decoded)
            }
        }
        return files
    }

    private static func workspaceItemCount(_ workspace: WorkspaceData) -> Int {
        if let goals = workspace.goals, !goals.isEmpty { return goals.count }
        if !workspace.tasks.isEmpty { return workspace.tasks.count }
        return workspace.history.count
    }

    private static func quickNotesItemCount(_ data: Data) -> Int {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let notes = obj["notes"] as? [Any] else { return 0 }
        return notes.count
    }

    static func computeInterviewCounts(in root: URL) -> [UnifiedBackupPart: Int] {
        let fm = FileManager.default
        var counts: [UnifiedBackupPart: Int] = [:]
        if fm.fileExists(atPath: root.appendingPathComponent("data/bank.json").path),
           let bank = try? InterviewRepository(root: root).read("data/bank.json") {
            for q in bank.records("questions") where q.text("status").lowercased() != "deprecated" {
                if let part = UnifiedBackupPart.part(forQuestionSection: q.text("section")) {
                    counts[part, default: 0] += 1
                }
            }
            counts[.personalInterviews] = bank.records("personal_interviews").count
            counts[.externalInterviews] = bank.records("interviews").count
        }
        counts[.projectDocs] = (try? InterviewProjectDocs.load(from: root).documents.count) ?? 0
        counts[.experienceDocs] = (try? InterviewExperienceDocs.load(from: root).documents.count) ?? 0
        let importRecordsCount = countFiles(in: root.appendingPathComponent("面经/导入记录"), extension: "json")
        let rawInterviewsCount = countFiles(in: root.appendingPathComponent("面经/原文"), extension: nil)
        counts[.externalInterviews] = max(counts[.externalInterviews] ?? 0, max(importRecordsCount, rawInterviewsCount))
        counts[.interviewSessions] = countFiles(in: root.appendingPathComponent("练习记录/sessions"), extension: "json")
        counts[.freeSessions] = countFiles(in: root.appendingPathComponent("练习记录/free_sessions"), extension: "json")
        counts[.memorizationLists] = countFiles(in: root.appendingPathComponent("练习记录/memorization"), extension: "json")
        counts[.interviewPlans] = countFiles(in: root.appendingPathComponent("data/plans"), extension: "json")
        counts[.resumes] = (try? InterviewResumes.load(from: root).resumes.count) ?? 0
        counts[.jobDescriptions] = InterviewJobDescriptions.load(from: root).count
        if let raw = try? Data(contentsOf: root.appendingPathComponent("data/job_board.json")),
           let board = try? JSONDecoder().decode(JobBoardSchema.self, from: raw) {
            counts[.jobBoard] = (board.records ?? []).count
        }
        counts[.coachConfig] = fm.fileExists(atPath: root.appendingPathComponent("data/coach-config.json").path) ? 1 : 0
        return counts
    }

    private static func countFiles(in dir: URL, extension ext: String?) -> Int {
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            return 0
        }
        return items.filter { url in
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return false }
            if let ext { return url.pathExtension.lowercased() == ext }
            return true
        }.count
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
        return String(decoding: outData, as: UTF8.self)
    }
}
