import SwiftUI
import AppKit
import WidgetKit

struct PendingJobApplicationTarget: Equatable, Sendable {
    let id: UUID
    let sheetID: String?
    let recordID: String?

    init(id: UUID = UUID(), sheetID: String?, recordID: String?) {
        self.id = id
        self.sheetID = sheetID
        self.recordID = recordID
    }
}

@MainActor
final class InterviewStore: ObservableObject {
    @Published private(set) var root: URL?
    @Published private(set) var questions: [InterviewQuestion] = []
    private(set) var allQuestions: [InterviewQuestion] = []
    @Published private(set) var memorizationBankIDs = Set<String>()
    @Published private(set) var pinnedQuestionIDs: [String] = []
    private(set) var pinnedQuestionIDSet = Set<String>()
    @Published private(set) var starredQuestionIDs = Set<String>()
    @Published private(set) var topicCatalog = InterviewBankCatalog.topics
    @Published private(set) var groupOrder: [String] = []
    @Published private(set) var questionOrder: [String: [String]] = [:]
    @Published private(set) var projects: [InterviewRecord] = []
    @Published private(set) var experiences: [InterviewRecord] = []
    @Published private(set) var personalInterviews: [PersonalInterview] = []
    @Published private(set) var personalInterviewCategories: [String] = PersonalInterview.defaultCategories
    @Published private(set) var externalInterviews: [ExternalInterview] = []
    private var externalInterviewsLoadTask: Task<Void, Never>?
    @Published private(set) var cachedSourceCount: Int = 0
    private(set) var cachedQuestionsByID: [String: InterviewQuestion] = [:]
    private(set) var cachedBankGroups: [InterviewBankGroup] = []
    private(set) var cachedGroupCounts: [String: Int] = [:]
    private(set) var cachedRankedByGroup: [String: [InterviewQuestion]] = [:]
    private(set) var cachedGroupPositions: [String: (index: Int, total: Int)] = [:]
    private(set) var cachedMemorizationBank: [InterviewQuestion] = []
    private(set) var cachedMemorizationGroups: [InterviewBankGroup] = []
    private(set) var cachedMemorizationGroupCounts: [String: Int] = [:]
    private(set) var cachedMemorizationRankedByGroup: [String: [InterviewQuestion]] = [:]
    private(set) var cachedAvailableCompanies: [InterviewCompanyOption] = []
    private var lastBankFingerprint: (Date, UInt64)?
    @Published private(set) var reloadRevision: Int = 0
    @Published private(set) var projectDocs = InterviewProjectDocsRegistry()
    @Published private(set) var experienceDocs = InterviewExperienceDocsRegistry()
    @Published var resumes: [InterviewResume] = []
    @Published private(set) var sessions: [InterviewSession] = []
    @Published private(set) var plans: [InterviewPlan] = []
    @Published private(set) var memorizationLists: [InterviewMemorization] = []
    @Published private(set) var codetopTopN: Int = 0
    @Published var codetopUpdatedAt: String = ""
    private(set) var cachedCodeTopCatalogCount: Int = 0
    @Published var updatingCodeTop = false
    @Published var codetopCompanies: [InterviewLibrary.CodeTopCompany] = InterviewLibrary.defaultCodeTopCompanies
    @Published var selectedCodeTopCompany: InterviewLibrary.CodeTopCompany? = nil
    @Published var codetopCompanyCatalog: InterviewLibrary.CodeTopCatalog? = nil
    @Published var codetopCompanyRankByID: [String: InterviewLibrary.CodeTopCompanyRank] = [:]
    @Published var codetopCompanyTopN: Int = 0
    @Published private(set) var hot100Enabled: Bool = false
    @Published var hot100UpdatedAt: String = ""
    @Published var updatingHot100 = false
    @Published var algorithmDescriptions: [String: String] = [:]
    @Published var loadingAlgorithmSlugs = Set<String>()
    @Published var algorithmDescriptionErrors: [String: String] = [:]
    var algorithmDescriptionsLoadedRoot: URL? = nil
    @Published private(set) var config: InterviewRecord = [:]
    @Published var selectedSessionID: String?
    @Published var error: String?
    @Published var notice: String?
    @Published var showPractice = false
    @Published var viewingWelcome = false
    @Published var scrollToAIModelSettings = false
    @Published var showDailyMemorization = false
    @Published var selectedMemorizationDay: String?
    @Published var pendingHistoryItemID: String?
    @Published var pendingPersonalInterviewID: String?
    @Published var pendingJobApplicationTarget: PendingJobApplicationTarget?
    @Published var pendingFreeInterviewJDID: String?
    @Published var pendingExternalInterviewExam: ExternalInterview?
    @Published var pendingJDMemorizationID: String?
    @Published var busy = false
    @Published private(set) var syncing = false
    @Published private(set) var syncError: String?
    private var syncRequested = false
    @Published var aiSettings = InterviewAISettings()
    @Published var apiKey = ""
    @Published private(set) var keyStored = false
    @Published var aiProfiles: [InterviewAIProfile] = []
    @Published var activeAIProfileID: String = InterviewAIProfile.legacyDefaultID
    @Published var fetchingModels = false
    @Published var freeSessions: [FreeAIInterviewSession] = []
    @Published var jobDescriptions: [InterviewJobDescription] = []
    @Published var jobBoard: JobBoardSchema = .defaultBoard
    @Published var activeFreeSessionID: String?
    @Published var freeStreaming = false
    @Published var freeStreamingText = ""
    @Published var freeStreamError: String?
    var freeStreamTask: Task<Void, Never>?
    var freeStreamMarkFinishedAfterReply = false
    var lastTargetedMemorizationDraft: InterviewTargetedDraft?
    var onLibraryMutated: (() -> Void)?
    private var repository: InterviewRepository?
    let preferences: UserDefaults
    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let profileState = InterviewAIProfilesState.load(from: preferences)
        aiProfiles = profileState.profiles
        activeAIProfileID = profileState.activeID
        aiSettings = profileState.activeProfile.asSettings
        // Load Keychain only when AI settings or a request is opened, avoiding a launch prompt.
        let env = ProcessInfo.processInfo.environment
        if let path = env["WAY2OFFER_INTERVIEW_ROOT"] {
            connect(URL(fileURLWithPath: path), remember: false)
        } else if preferences === UserDefaults.standard {
            perform {
                let previous = preferences.string(forKey: "interview.root").map { URL(fileURLWithPath: $0) }
                try InterviewLibrary.prepare(importing: previous)
                if let previous, previous.standardizedFileURL != InterviewLibrary.defaultURL.standardizedFileURL {
                    let oldPrefix = "interview.draft.\(previous.path)."
                    for (key, value) in preferences.dictionaryRepresentation() where key.hasPrefix(oldPrefix) {
                        let newKey = "interview.draft.\(InterviewLibrary.defaultURL.path)." + key.dropFirst(oldPrefix.count)
                        if preferences.object(forKey: newKey) == nil { preferences.set(value, forKey: newKey) }
                        preferences.removeObject(forKey: key)
                    }
                    preferences.removeObject(forKey: "interview.root")
                }
                connect(InterviewLibrary.defaultURL, remember: false)
            }
        } else if let path = preferences.string(forKey: "interview.root") {
            connect(URL(fileURLWithPath: path), remember: false)
        }
    }
    private(set) var engine = InterviewEngine(questions: [], sessions: [], config: [:])
    var current: InterviewSession? { sessions.first { $0.id == selectedSessionID } }
    var tag: String { config.text("priority_tag", "重点高频") }
    var role: String { config.text("default_role", "后端工程师") }
    var countProjectSeenIn: Bool { config["count_project_seen_in"] == .bool(true) }
    var defaultLibraryMemorization: Bool { config["default_memorization_view"] == .bool(true) }
    var syncSections: Set<InterviewSyncSection> {
        InterviewSyncSection.resolve(
            from: config,
            hasExperienceQuestions: questions.contains(where: \.isExperience),
            hasExperienceDocs: !experienceDocs.documents.isEmpty
        )
    }
    func setSyncSections(_ sections: Set<InterviewSyncSection>) throws {
        let repo = try requireRepository()
        let ordered = InterviewSyncSection.allCases.filter { sections.contains($0) }.map(\.rawValue)
        var updated = config
        updated["sync_sections"] = .strings(ordered)
        try repo.write(updated, path: AppStoragePaths.interviewConfigPath)
        config = updated
        if outputFolder != nil {
            scheduleSync(message: "已更新同步模块选择，正在同步至 Obsidian…")
        } else {
            notice = "已保存同步模块选择。"
        }
    }
    func setCountProjectSeenIn(_ enabled: Bool) throws {
        let repo = try requireRepository()
        var updated = config
        updated["count_project_seen_in"] = .bool(enabled)
        try repo.write(updated, path: AppStoragePaths.interviewConfigPath)
        config = updated
        notice = enabled ? "已开启项目题面经次数累计。" : "已关闭项目题面经次数累计。"
    }
    func setDefaultLibraryMemorization(_ enabled: Bool) throws {
        let repo = try requireRepository()
        var updated = config
        updated["default_memorization_view"] = .bool(enabled)
        try repo.write(updated, path: AppStoragePaths.interviewConfigPath)
        config = updated
        notice = enabled ? "已设为默认进入背诵题库。" : "已恢复默认进入全部题目。"
    }
    func perform(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
    func connect(_ folder: URL, remember: Bool = true) {
        perform {
            let candidate = InterviewRepository(root: folder)
            let bank = try candidate.read("data/bank.json")
            try InterviewLibrary.validate(bank)
            let old = repository; let oldRoot = root
            repository = candidate; root = folder
            do { try reload() } catch { repository = old; root = oldRoot; throw error }
            if remember { preferences.set(folder.path, forKey: "interview.root") }
        }
    }
    func hasPendingExternalExport(in repo: InterviewRepository) -> Bool {
        FileManager.default.fileExists(atPath: repo.url(AppStoragePaths.interviewPendingExportPath).path)
    }

    func reload() throws {
        guard let existing = repository else { return }
        // Publish the new file revisions only if the entire reload succeeds.
        let repo = InterviewRepository(root: existing.root)
        var bank = try repo.read(AppStoragePaths.interviewBankPath); try InterviewLibrary.validate(bank)
        if !hasPendingExternalExport(in: repo) {
            var migrated = try InterviewLibrary.removingBusinessSection(from: bank)
            migrated = try InterviewLibrary.migratingAlgorithmBank(from: migrated)
            if migrated != bank {
                try repo.write(migrated, path: AppStoragePaths.interviewBankPath, beforeReplace: { existingBytes, _ in
                    guard let existingBytes else { return }
                    _ = try InterviewBackupManager.backupBytes(existingBytes, root: repo.root, reason: .migration)
                })
                bank = migrated
            }
        }
        var skippedCorruptFiles: [String] = []
        let cfg: InterviewRecord
        if FileManager.default.fileExists(atPath: repo.url(AppStoragePaths.interviewConfigPath).path) {
            if let parsed = try? repo.read(AppStoragePaths.interviewConfigPath) {
                cfg = parsed
            } else {
                cfg = [:]
                skippedCorruptFiles.append(AppStoragePaths.interviewConfigPath)
            }
        } else {
            cfg = [:]
        }
        let loadedProjectDocs: InterviewProjectDocsRegistry
        if let docs = try? InterviewProjectDocs.load(from: repo.root) {
            loadedProjectDocs = docs
        } else {
            loadedProjectDocs = InterviewProjectDocsRegistry()
            skippedCorruptFiles.append(AppStoragePaths.interviewProjectDocsPath)
        }
        let loadedExperienceDocs: InterviewExperienceDocsRegistry
        if let docs = try? InterviewExperienceDocs.load(from: repo.root) {
            loadedExperienceDocs = docs
        } else {
            loadedExperienceDocs = InterviewExperienceDocsRegistry()
            skippedCorruptFiles.append(AppStoragePaths.interviewExperienceDocsPath)
        }
        let loadedResumes: InterviewResumesRegistry
        if let res = try? InterviewResumes.load(from: repo.root) {
            loadedResumes = res
        } else {
            loadedResumes = InterviewResumesRegistry()
            skippedCorruptFiles.append(AppStoragePaths.interviewResumesPath)
        }
        let loadedSessions = try repo.list("练习记录/sessions").map { file -> InterviewSession in
            let record = try repo.read("练习记录/sessions/" + file.lastPathComponent)
            guard record.text("session_id") == file.deletingPathExtension().lastPathComponent, ["active", "finished"].contains(record.text("status")) else { throw InterviewError.message("场次文件格式异常：\(file.lastPathComponent)") }
            let events = record.records("events"); let ids = events.map { $0.text("event_id") }
            guard Set(ids).count == ids.count, !ids.contains("") else { throw InterviewError.message("场次包含重复或空记录号：\(file.lastPathComponent)") }
            return InterviewSession(raw: record)
        }
        let loadedPlans = try repo.list("data/plans").map { file in InterviewPlan(id: file.lastPathComponent, raw: try repo.read("data/plans/" + file.lastPathComponent)) }
        let loadedMemorization = try repo.list("练习记录/memorization").map { file -> InterviewMemorization in
            let raw = try repo.read("练习记录/memorization/" + file.lastPathComponent)
            let list = InterviewMemorization(raw: raw)
            guard list.id == file.deletingPathExtension().lastPathComponent,
                  list.day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
                  !list.questions.isEmpty, list.questions.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty }),
                  Set(list.questions.map(\.id)).count == list.questions.count else {
                throw InterviewError.message("背诵清单格式异常：\(file.lastPathComponent)")
            }
            return list
        }
        if !skippedCorruptFiles.isEmpty {
            notice = "已跳过 \(skippedCorruptFiles.count) 个格式损坏的辅助文件：\(skippedCorruptFiles.prefix(3).joined(separator: "、"))"
        }
        repository = repo
        memorizationLists = loadedMemorization.sorted { $0.createdAt > $1.createdAt }
        memorizationBankIDs = Set(bank.strings("memorization_bank_ids"))
        pinnedQuestionIDs = InterviewBankCatalog.pinnedQuestionIDs(in: bank)
        pinnedQuestionIDSet = Set(pinnedQuestionIDs)
        starredQuestionIDs = InterviewBankCatalog.starredQuestionIDs(in: bank)
        codetopTopN = bank.integer("codetop_top_n", 0)
        codetopUpdatedAt = InterviewLibrary.loadCodeTopCatalogInfo(libraryRoot: repo.root).updatedAt
        hot100UpdatedAt = InterviewLibrary.loadHot100CatalogInfo(libraryRoot: repo.root).updatedAt
        topicCatalog = InterviewBankCatalog.catalog(in: bank)
        groupOrder = InterviewBankCatalog.groupOrder(in: bank)
        questionOrder = InterviewBankCatalog.questionOrder(in: bank)
        let loadedQuestions = bank.records("questions").map { InterviewQuestion(raw: $0) }
        allQuestions = loadedQuestions
        questions = loadedQuestions.filter { !$0.isDeprecated }
        cachedQuestionsByID = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        refreshCodeTopCompanyState(root: repo.root)
        hot100Enabled = (bank["hot100_enabled"] == .bool(true)) || questions.contains(where: \.isInHot100)
        projects = bank.records("projects")
        experiences = bank.records("experiences")
        cachedSourceCount = Set(questions.filter { !$0.isAlgorithm }.flatMap { $0.raw.strings("seen_in") }).count
        let grouped = Dictionary(grouping: questions, by: { InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: topicCatalog) })
        cachedBankGroups = InterviewBankCatalog.groups(questions, projects: projects, experiences: experiences, catalog: topicCatalog, groupOrder: groupOrder)
        var counts: [String: Int] = [:], rankedMap: [String: [InterviewQuestion]] = [:], positions: [String: (index: Int, total: Int)] = [:]
        for (g, items) in grouped {
            let ranked = InterviewBankCatalog.ranked(items, customOrder: questionOrder[g.id] ?? [], pinnedIDs: pinnedQuestionIDs)
            counts[g.id] = ranked.count
            rankedMap[g.id] = ranked
            for (offset, q) in ranked.enumerated() {
                positions[q.id] = (offset + 1, ranked.count)
            }
        }
        cachedGroupCounts = counts
        cachedRankedByGroup = rankedMap
        cachedGroupPositions = positions
        let memQuestions = questions.filter { memorizationBankIDs.contains($0.id) }
        cachedMemorizationBank = InterviewBankCatalog.ranked(memQuestions, pinnedIDs: pinnedQuestionIDs)
        let memGrouped = Dictionary(grouping: memQuestions, by: { InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: topicCatalog) })
        cachedMemorizationGroups = InterviewBankCatalog.groups(memQuestions, projects: projects, experiences: experiences, catalog: topicCatalog, groupOrder: groupOrder)
        var memCounts: [String: Int] = [:], memRankedMap: [String: [InterviewQuestion]] = [:]
        for (g, items) in memGrouped {
            let ranked = InterviewBankCatalog.ranked(items, customOrder: questionOrder[g.id] ?? [], pinnedIDs: pinnedQuestionIDs)
            memCounts[g.id] = ranked.count
            memRankedMap[g.id] = ranked
        }
        cachedMemorizationGroupCounts = memCounts
        cachedMemorizationRankedByGroup = memRankedMap
        personalInterviews = bank.records("personal_interviews").map { PersonalInterview(raw: $0) }.sorted { $0.sortKey > $1.sortKey }
        personalInterviewCategories = PersonalInterview.resolvedCategories(in: bank, interviews: personalInterviews)
        cachedAvailableCompanies = InterviewCompanyCatalog.availableCompanies(questions: questions, personalInterviews: personalInterviews)
        lastBankFingerprint = bankFileFingerprint(in: repo)
        projectDocs = loadedProjectDocs; experienceDocs = loadedExperienceDocs; resumes = loadedResumes.resumes; config = cfg
        freeSessions = FreeAIInterviewStorage.loadAll(from: repo.root)
        jobDescriptions = InterviewJobDescriptions.load(from: repo.root)
        jobBoard = JobBoardSchema.load(from: repo.root)
        if let activeID = activeFreeSessionID, !freeSessions.contains(where: { $0.id == activeID }) {
            activeFreeSessionID = nil
        }
        sessions = loadedSessions.sorted { $0.raw.text("created_at") > $1.raw.text("created_at") }; plans = loadedPlans.reversed()
        engine = InterviewEngine(
            questions: questions,
            sessions: sessions,
            config: config,
            allowedQuestionIDs: memorizationBankIDs.isEmpty ? nil : memorizationBankIDs
        )
        if selectedSessionID == nil || !sessions.contains(where: { $0.id == selectedSessionID && !$0.isDailyQuiz }) {
            selectedSessionID = sessions.first(where: { $0.active && !$0.isDailyQuiz })?.id ?? sessions.first(where: { !$0.isDailyQuiz })?.id
        }
        reloadRevision &+= 1
        cachedCodeTopCatalogCount = InterviewLibrary.loadCodeTopCatalog(libraryRoot: repo.root).count
        scheduleExternalInterviewsLoad(root: repo.root)
        publishWidgetSnapshot()
    }

    /// Lightweight in-memory update for pin / star / memorization flag mutations
    /// without re-reading sessions/plans/freeSessions/JDs/jobBoard or rescanning 38+ companies.
    func applyLightweightBankMutation(
        bank: InterviewRecord,
        repo: InterviewRepository,
        message: String,
        recomputeOrder: Bool = false,
        recomputeMemorization: Bool = false
    ) {
        memorizationBankIDs = Set(bank.strings("memorization_bank_ids"))
        pinnedQuestionIDs = InterviewBankCatalog.pinnedQuestionIDs(in: bank)
        pinnedQuestionIDSet = Set(pinnedQuestionIDs)
        starredQuestionIDs = InterviewBankCatalog.starredQuestionIDs(in: bank)
        if recomputeOrder {
            let grouped = Dictionary(grouping: questions, by: {
                InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: topicCatalog)
            })
            var rankedMap: [String: [InterviewQuestion]] = [:]
            var positions: [String: (index: Int, total: Int)] = [:]
            for (g, items) in grouped {
                let ranked = InterviewBankCatalog.ranked(items, customOrder: questionOrder[g.id] ?? [], pinnedIDs: pinnedQuestionIDs)
                rankedMap[g.id] = ranked
                for (offset, q) in ranked.enumerated() {
                    positions[q.id] = (offset + 1, ranked.count)
                }
            }
            cachedRankedByGroup = rankedMap
            cachedGroupPositions = positions
        }
        if recomputeMemorization || recomputeOrder {
            let memQuestions = questions.filter { memorizationBankIDs.contains($0.id) }
            cachedMemorizationBank = InterviewBankCatalog.ranked(memQuestions, pinnedIDs: pinnedQuestionIDs)
            let memGrouped = Dictionary(grouping: memQuestions, by: {
                InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: topicCatalog)
            })
            cachedMemorizationGroups = InterviewBankCatalog.groups(memQuestions, projects: projects, experiences: experiences, catalog: topicCatalog, groupOrder: groupOrder)
            var memCounts: [String: Int] = [:], memRankedMap: [String: [InterviewQuestion]] = [:]
            for (g, items) in memGrouped {
                let ranked = InterviewBankCatalog.ranked(items, customOrder: questionOrder[g.id] ?? [], pinnedIDs: pinnedQuestionIDs)
                memCounts[g.id] = ranked.count
                memRankedMap[g.id] = ranked
            }
            cachedMemorizationGroupCounts = memCounts
            cachedMemorizationRankedByGroup = memRankedMap
        }
        if recomputeMemorization {
            engine = InterviewEngine(
                questions: questions,
                sessions: sessions,
                config: config,
                allowedQuestionIDs: memorizationBankIDs.isEmpty ? nil : memorizationBankIDs
            )
            publishWidgetSnapshot()
        }
        lastBankFingerprint = bankFileFingerprint(in: repo)
        reloadRevision &+= 1
        do {
            if outputFolder == nil {
                try prepareBankDocuments()
            }
            syncError = nil
            scheduleSync(message: message)
        } catch {
            syncError = error.localizedDescription
            notice = "修改已保存在题库，学习文档更新未完成，请在设置中重试同步。"
        }
    }

    private func scheduleExternalInterviewsLoad(root: URL) {
        externalInterviewsLoadTask?.cancel()
        let revision = reloadRevision
        let redirects = ExternalInterviewLoader.deprecatedRedirectMap(from: allQuestions)
        externalInterviewsLoadTask = Task.detached(priority: .userInitiated) {
            let loaded = ExternalInterviewLoader.loadAll(from: root, idRedirects: redirects)
            if Task.isCancelled { return }
            await MainActor.run { [weak self] in
                guard let self, self.reloadRevision == revision else { return }
                self.externalInterviews = loaded
            }
        }
    }

    @discardableResult
    func adjustExternalInterviewPracticeCount(id: String, delta: Int) throws -> Int {
        guard let libraryRoot = root else { throw InterviewError.message("资料库暂不可用。") }
        let next = try ExternalInterviewLoader.updatePracticeCount(id: id, delta: delta, libraryRoot: libraryRoot)
        if let idx = externalInterviews.firstIndex(where: { $0.id == id }) {
            externalInterviews[idx].practiceCount = next
        }
        onLibraryMutated?()
        return next
    }
    private func bankFileFingerprint(in repo: InterviewRepository) -> (Date, UInt64)? {
        let watched = [
            AppStoragePaths.interviewBankPath,
            AppStoragePaths.interviewProjectDocsPath,
            AppStoragePaths.interviewExperienceDocsPath,
            AppStoragePaths.interviewResumesPath
        ]
        var latestDate = Date.distantPast
        var totalSize: UInt64 = 0
        var foundBank = false
        for rel in watched {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: repo.url(rel).path),
                  let modified = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? NSNumber else { continue }
            if rel == AppStoragePaths.interviewBankPath { foundBank = true }
            if modified > latestDate { latestDate = modified }
            totalSize &+= size.uint64Value
        }
        return foundBank ? (latestDate, totalSize) : nil
    }
    func reloadIfBankChanged() throws {
        guard let existing = repository else { return }
        if !questions.isEmpty,
           let current = bankFileFingerprint(in: existing),
           let previous = lastBankFingerprint,
           current == previous {
            return
        }
        try reload()
    }
    func reloadFromRemoteSync() throws {
        guard !freeStreaming, !busy else { return }
        try reload()
    }
    func refresh() {
        perform {
            if repository == nil {
                let previous = preferences.string(forKey: "interview.root").map { URL(fileURLWithPath: $0) }
                try InterviewLibrary.prepare(importing: previous)
                connect(InterviewLibrary.defaultURL, remember: false)
                guard repository != nil else { throw InterviewError.message(error ?? "无法读取资料库。") }
            }
            try reload()
            let repo = try requireRepository()
            if !hasPendingExternalExport(in: repo) {
                if outputFolder == nil {
                    try prepareBankDocuments()
                }
                scheduleSync(message: "题库、背诵题库和记录已刷新。")
            } else { notice = "资料已刷新，待核验内容完成后再同步题库。" }
        }
    }
    func requireRepository() throws -> InterviewRepository {
        guard let repository else { throw InterviewError.message("请先连接面试资料文件夹。") }; return repository
    }
    func saveMemorization(_ list: InterviewMemorization) throws {
        let index = memorizationLists.firstIndex { $0.id == list.id }
        try requireRepository().write(list.raw, path: "练习记录/memorization/\(list.id).json", create: index == nil)
        if let index { memorizationLists[index] = list }
        else { memorizationLists.insert(list, at: 0) }
        publishWidgetSnapshot()
        onLibraryMutated?()
    }
    func saveSessionRecord(_ session: InterviewSession, create: Bool = false, selectForMock: Bool = true) throws {
        let repo = try requireRepository()
        try repo.write(session.raw, path: "练习记录/sessions/\(session.id).json", create: create)
        if let i = sessions.firstIndex(where: { $0.id == session.id }) { sessions[i] = session } else { sessions.insert(session, at: 0) }
        engine = InterviewEngine(questions: questions, sessions: sessions, config: config,
                                 allowedQuestionIDs: memorizationBankIDs.isEmpty ? nil : memorizationBankIDs)
        if selectForMock && !session.isDailyQuiz {
            selectedSessionID = session.id
        }
        publishWidgetSnapshot()
        onLibraryMutated?()
    }
    private func save(_ session: InterviewSession, create: Bool = false) throws {
        try saveSessionRecord(session, create: create, selectForMock: true)
    }

    func publishWidgetSnapshot() {
        guard preferences === UserDefaults.standard, let folder = WidgetWorkspace.containerURL() else { return }
        InterviewWidgetSnapshotFactory.make(
            sessions: sessions,
            questions: questions,
            dueReviews: engine.due().count,
            freeSessions: freeSessions,
            memorizationLists: memorizationLists,
            memorizationBankCount: memorizationBankIDs.count,
            projectDocCount: projectDocs.documents.count + experienceDocs.documents.count,
            jobBoard: jobBoard
        ).write(to: folder)
        WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferInterview")
    }

    @discardableResult
    func continueFromWidgetIfPossible() -> Bool {
        do {
            try reload()
            if let activeFree = freeSessions.first(where: \.active) {
                activeFreeSessionID = activeFree.id
                viewingWelcome = false
                showPractice = true
                return true
            }
            guard let active = sessions.first(where: { $0.active && !$0.isDailyQuiz }) else { return false }
            selectedSessionID = active.id
            viewingWelcome = false
            showPractice = true
            return true
        } catch {
            self.error = error.localizedDescription
            return true
        }
    }

    @discardableResult
    func continueFreeInterviewFromWidgetIfPossible() -> Bool {
        do {
            try reload()
            guard let activeFree = freeSessions.first(where: \.active) else { return false }
            activeFreeSessionID = activeFree.id
            viewingWelcome = false
            showPractice = true
            return true
        } catch {
            self.error = error.localizedDescription
            return true
        }
    }
    func generatePlan(role: String, projects: [String], experiences: [String]? = nil, sections: [String], total: Int, reviews: Int, fresh: Int?, ratio: Double?) throws -> InterviewPlan {
        try reload()
        let plan = engine.makePlan(role: role, projects: projects, experiences: experiences, sections: sections, total: total, reviews: fresh == nil ? min(total, reviews) : reviews, newCount: fresh, ratio: ratio)
        try engine.validate(plan, projects: projects, experiences: experiences, sections: sections)
        let repo = try requireRepository(); let filename = plan.id + ".json"
        try repo.write(plan.raw, path: "data/plans/" + filename, create: true)
        var stored = plan; stored.id = filename; plans.insert(stored, at: 0)
        onLibraryMutated?()
        notice = "已生成 \(plan.items.count) 题：\(plan.title)"; return stored
    }
    func start(role: String, projects: [String], experiences: [String]? = nil, sections: [String], mode: String = "daily", plan: InterviewPlan?) throws {
        try reload()
        guard !sections.isEmpty else { throw InterviewError.message("请至少选择一个分区。") }
        let livePlan = plan.flatMap { chosen in plans.first { $0.id == chosen.id } ?? chosen }
        if let livePlan {
            try engine.validate(livePlan, projects: projects, experiences: experiences, sections: sections)
        } else {
            guard !sections.contains("项目") || !projects.isEmpty else { throw InterviewError.message("包含项目题时请至少选择一个项目。") }
            guard !sections.contains("实习/正职") || (experiences ?? self.experiences.map { $0.text("id") }).isEmpty == false else { throw InterviewError.message("包含实习/正职题时请至少选择一段经历。") }
        }
        let id = InterviewClock.identifier()
        var raw: InterviewRecord = ["record_version": .number(1), "session_id": .string(id), "status": .string("active"), "created_at": .string(InterviewClock.timestamp()), "role": .string(role.isEmpty ? self.role : role), "projects": .strings(projects), "project_ids": .strings(projects), "sections": .strings(sections), "mode": .string(mode), "events": .array([])]
        if let experiences { raw["experience_ids"] = .strings(experiences) }
        if let livePlan { raw["plan"] = .object(livePlan.raw) }
        var s = InterviewSession(raw: raw)
        let q = try engine.next(s); append(question: q, to: &s)
        cancelFreeInterviewStream()
        activeFreeSessionID = nil
        viewingWelcome = false
        try save(s, create: true); notice = nil
    }
    private func append(question q: InterviewQuestion, to session: inout InterviewSession) {
        session.events.append(InterviewEvent(raw: ["event_id": .string(String(format: "Q%03d", session.events.count + 1)), "question_id": .string(q.id), "title": .string(q.title), "section": .string(q.section), "topic": .string(q.topic), "project_id": .string(q.project), "asked_at": .string(InterviewClock.timestamp()), "reference_snapshot": .object(q.raw)]))
    }
    func next(extra: Bool = false) throws {
        guard var s = current else { return }
        let q = try engine.next(s, extra: extra); append(question: q, to: &s); try save(s); notice = nil
    }
    func answer(_ text: String) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw InterviewError.message("回答不能为空；也可标记「熟练」或「不会」。") }
        try recordAnswer(["answer_text": .string(text), "disposition": .string("answered")])
    }
    func assess(_ assessment: InterviewSelfAssessment) throws {
        var fields: InterviewRecord = ["answer_text": .string(""), "disposition": .string(assessment.rawValue), "assessed_at": .string(InterviewClock.timestamp()), "grading_source": .string("self_assessment"), "feedback": .string(assessment == .known ? "自评熟练，不计入均分；按熟练状态安排下次复习。" : "自评不会，按 0 分计入均分；次日复习，请结合参考答案背诵。")]
        if assessment == .unknown { fields["score"] = .number(0) }
        try recordAnswer(fields)
    }
    private func recordAnswer(_ fields: InterviewRecord) throws {
        guard var s = current, s.active, let pending = s.pending, let index = s.events.firstIndex(where: { $0.id == pending.id }) else { throw InterviewError.message("没有待回答的题目。") }
        var events = s.events
        events[index].raw.merge(fields) { _, new in new }
        s.events = events; try save(s); clearDraft(session: s.id, event: pending.id); notice = nil
    }
    func addFollowup(_ question: String, reference: String = "", parentID: String = "") throws {
        guard var s = current, s.active, s.pending == nil else { throw InterviewError.message("请先保存当前回答。") }
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw InterviewError.message("追问不能为空。") }
        s.events.append(InterviewEvent(raw: ["event_id": .string(String(format: "Q%03d", s.events.count + 1)), "title": .string(text), "section": .string("追问"), "topic": .string("追问"), "asked_at": .string(InterviewClock.timestamp()), "reference_answer": .string(reference), "parent_question_id": .string(parentID), "reference_snapshot": .object(questions.first(where: { $0.id == parentID })?.raw ?? [:])]))
        try save(s)
    }
    func leaveActiveSession() {
        viewingWelcome = true
    }
    func resumeActiveSession(_ id: String? = nil) {
        if let id { selectedSessionID = id }
        viewingWelcome = false
        activeFreeSessionID = nil
    }
    func finish(allowUngraded: Bool = false, dropPending: Bool = false) throws {
        guard var s = current, s.active else { return }
        if let pending = s.pending {
            guard dropPending else { throw InterviewError.message("请先提交回答，或标记「熟练」「不会」。") }
            s.events.removeAll { $0.id == pending.id }
            clearDraft(session: s.id, event: pending.id)
            if s.events.isEmpty {
                try deleteSession(s)
                viewingWelcome = true
                notice = "已退出并移除未作答的空场次。"
                return
            }
        }
        let unanswered = s.events.filter { $0.disposition == "answered" && $0.score == nil }
        guard allowUngraded || unanswered.isEmpty else { throw InterviewError.message("还有回答未评分，请点击「结束并评分」，或保留场次稍后继续。") }
        let repo = try requireRepository()
        let path = "练习记录/\(s.id)-面试复盘.md"
        s.raw["status"] = .string("finished"); s.raw["finished_at"] = .string(InterviewClock.timestamp()); s.raw["report"] = .string(path)
        // Commit the authoritative session before producing regenerable documents.
        try save(s)
        try repo.writeText(InterviewDocuments.report(s, questions: questions, pass: config.integer("pass_score", 60)), to: repo.url(path))
        if outputFolder == nil {
            try exportDailyMemorize(for: s)
        }
        try? reload()
        scheduleSync(message: "本场复盘已保存在本地。")
    }
    var activeAIProfile: InterviewAIProfile {
        aiProfiles.first { $0.id == activeAIProfileID } ?? aiProfiles.first ?? InterviewAIProfile(
            id: InterviewAIProfile.legacyDefaultID,
            name: "默认配置",
            endpoint: aiSettings.endpoint,
            model: aiSettings.model
        )
    }

    func hasStoredKey(for profile: InterviewAIProfile) -> Bool {
        InterviewSecret.hasStoredKey(account: profile.keychainAccount)
    }

    func aiClient(profileID: String? = nil, modelOverride: String? = nil) throws -> InterviewAIClient {
        let profile = profileID.flatMap { id in aiProfiles.first { $0.id == id } } ?? activeAIProfile
        let account = profile.keychainAccount
        let key = InterviewSecret.load(account: account)
        guard !key.isEmpty || !InterviewSecret.hasStoredKey(account: account) else {
            throw InterviewError.message("保存的密钥暂时无法读取（应用刚更新过）。请在设置中重新输入并保存一次密钥。")
        }
        var settings = profile.asSettings
        if let override = modelOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            settings.model = override
        }
        return InterviewAIClient(settings: settings, key: key)
    }

    private func client() throws -> InterviewAIClient {
        try aiClient()
    }
    func gradeAndFinish() async {
        guard !busy, let s = current else { return }
        guard s.pending == nil else { error = "请先提交回答，或标记「熟练」「不会」，再结束评分。"; return }
        busy = true; defer { busy = false }
        do {
            if s.events.contains(where: { $0.disposition == "answered" && $0.score == nil }) {
                let gradingClient = try client()
                let packet = try await gradingClient.grade(session: s, questions: questions)
                guard current?.raw == s.raw else { throw InterviewError.message("场次在评分期间发生变化，评分未写入，请刷新后重试。") }
                var updated = s; var events = s.events
                for g in packet.grades {
                    guard let i = events.firstIndex(where: { $0.id == g.event_id }) else { continue }
                    events[i].raw.merge(["score": .number(Double(g.score)), "feedback": .string(g.feedback), "missed": .strings(g.missed), "improved": .string(g.improved), "graded_at": .string(InterviewClock.timestamp()), "grading_rubric": .string(InterviewAIClient.rubricVersion), "grading_model": .string(gradingClient.settings.model)]) { _, new in new }
                }
                updated.events = events; if let summary = packet.summary { updated.raw["summary"] = .string(summary) }
                try save(updated)
            }
            try finish()
            if sessions.contains(where: { $0.id == s.id && !$0.active }) {
                pendingHistoryItemID = s.id
            }
        } catch { self.error = error.localizedDescription }
    }
    func saveAI() throws {
        var profile = activeAIProfile
        profile.endpoint = aiSettings.endpoint
        profile.model = aiSettings.model
        try saveAIProfile(profile, newKey: apiKey, makeActive: true)
        apiKey = ""
    }
    func saveAIProfile(_ profile: InterviewAIProfile, newKey: String = "", makeActive: Bool = false) throws {
        var updated = profile
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.name.isEmpty { updated.name = "未命名配置" }
        updated.endpoint = updated.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.model = updated.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = aiProfiles.firstIndex(where: { $0.id == updated.id }) {
            aiProfiles[idx] = updated
        } else {
            aiProfiles.append(updated)
        }
        if makeActive || activeAIProfileID == updated.id || aiProfiles.count == 1 {
            activeAIProfileID = updated.id
            aiSettings = updated.asSettings
        }
        if !newKey.isEmpty {
            try InterviewSecret.save(newKey, account: updated.keychainAccount)
        }
        keyStored = hasStoredKey(for: activeAIProfile)
        try InterviewAIProfilesState(profiles: aiProfiles, activeID: activeAIProfileID).save(to: preferences)
        notice = "模型配置「\(updated.name)」已保存，密钥保存在系统钥匙串。"
    }
    @discardableResult
    func addAIProfile(preset: InterviewAIProviderPreset) throws -> InterviewAIProfile {
        let profile = preset.makeProfile()
        aiProfiles.append(profile)
        try InterviewAIProfilesState(profiles: aiProfiles, activeID: activeAIProfileID).save(to: preferences)
        return profile
    }
    func selectActiveAIProfile(_ id: String) throws {
        guard let profile = aiProfiles.first(where: { $0.id == id }) else { return }
        activeAIProfileID = profile.id
        aiSettings = profile.asSettings
        keyStored = hasStoredKey(for: profile)
        try InterviewAIProfilesState(profiles: aiProfiles, activeID: activeAIProfileID).save(to: preferences)
        notice = "已切换默认模型配置为「\(profile.name)」。"
    }
    func deleteAIProfile(_ id: String) throws {
        guard aiProfiles.count > 1, let idx = aiProfiles.firstIndex(where: { $0.id == id }) else {
            throw InterviewError.message("至少保留一个模型配置。")
        }
        let removed = aiProfiles.remove(at: idx)
        try? InterviewSecret.save("", account: removed.keychainAccount)
        if activeAIProfileID == id {
            activeAIProfileID = aiProfiles[0].id
        }
        aiSettings = activeAIProfile.asSettings
        keyStored = hasStoredKey(for: activeAIProfile)
        try InterviewAIProfilesState(profiles: aiProfiles, activeID: activeAIProfileID).save(to: preferences)
        notice = "已删除模型配置「\(removed.name)」。"
    }
    func clearKey(for profileID: String? = nil) throws {
        let target = profileID.flatMap { id in aiProfiles.first { $0.id == id } } ?? activeAIProfile
        try InterviewSecret.save("", account: target.keychainAccount)
        apiKey = ""
        keyStored = hasStoredKey(for: activeAIProfile)
        notice = "已清除「\(target.name)」保存的密钥。"
    }
    func loadKey() {
        apiKey = ""
        let state = InterviewAIProfilesState.load(from: preferences)
        aiProfiles = state.profiles
        activeAIProfileID = state.activeID
        aiSettings = state.activeProfile.asSettings
        keyStored = hasStoredKey(for: state.activeProfile)
    }
    func exportBackupPreferences() -> UnifiedBackupPreferences {
        UnifiedBackupPreferences(
            appearance: UserDefaults.standard.string(forKey: DQAppearance.storageKey),
            aiProfiles: aiProfiles,
            activeAIProfileID: activeAIProfileID
        )
    }
    func applyBackupPreferences(_ prefs: UnifiedBackupPreferences) throws {
        if let appearance = prefs.appearance, let mode = DQAppearance(rawValue: appearance) {
            DQAppearance.apply(mode)
        }
        if let profiles = prefs.aiProfiles, !profiles.isEmpty {
            let activeID = prefs.activeAIProfileID.flatMap { id in profiles.contains { $0.id == id } ? id : nil } ?? profiles[0].id
            try InterviewAIProfilesState(profiles: profiles, activeID: activeID).save(to: preferences)
            loadKey()
        }
    }
    func fetchModels(
        for profileID: String,
        endpoint: String,
        apiProtocol: InterviewAIProtocol = .responses,
        keyOverride: String = ""
    ) async -> [String]? {
        guard !fetchingModels else { return nil }
        fetchingModels = true
        defer { fetchingModels = false }
        do {
            let profile = aiProfiles.first { $0.id == profileID } ?? activeAIProfile
            let cleanOverride = InterviewSecret.sanitize(keyOverride)
            let key: String
            if !cleanOverride.isEmpty {
                key = cleanOverride
            } else {
                let loaded = InterviewSecret.load(account: profile.keychainAccount)
                guard !loaded.isEmpty || !InterviewSecret.hasStoredKey(account: profile.keychainAccount) else {
                    throw InterviewError.message("保存的密钥暂时无法读取（应用刚更新过）。请重新粘贴一次 API 密钥后再拉取模型或保存。")
                }
                key = loaded
            }
            let client = InterviewAIClient(
                settings: InterviewAISettings(endpoint: endpoint, model: profile.model, apiProtocol: apiProtocol),
                key: key
            )
            let models = try await client.fetchModels()
            if let idx = aiProfiles.firstIndex(where: { $0.id == profileID }) {
                aiProfiles[idx].cachedModels = models
                try? InterviewAIProfilesState(profiles: aiProfiles, activeID: activeAIProfileID).save(to: preferences)
            }
            notice = "已拉取 \(models.count) 个可用模型。"
            return models
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
    func testAIConnection(
        profileID: String? = nil,
        modelOverride: String? = nil,
        endpointOverride: String? = nil,
        apiProtocolOverride: InterviewAIProtocol? = nil,
        useFullURLOverride: Bool? = nil,
        keyOverride: String = ""
    ) async -> Result<Int, Error> {
        let start = ContinuousClock.now
        do {
            let profile = profileID.flatMap { id in aiProfiles.first { $0.id == id } } ?? activeAIProfile
            var settings = profile.asSettings
            if let ep = endpointOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty { settings.endpoint = ep }
            if let m = modelOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty { settings.model = m }
            if let proto = apiProtocolOverride { settings.apiProtocol = proto }
            if let full = useFullURLOverride { settings.useFullURL = full }
            let account = profile.keychainAccount
            let key: String
            if !keyOverride.isEmpty {
                key = keyOverride
            } else {
                let loaded = InterviewSecret.load(account: account)
                guard !loaded.isEmpty || !InterviewSecret.hasStoredKey(account: account) else {
                    throw InterviewError.message("保存的密钥暂时无法读取（应用刚更新过）。请在设置中重新输入并保存一次密钥。")
                }
                key = loaded
            }
            let testClient = InterviewAIClient(settings: settings, key: key, maxRetries: 0)
            _ = try await testClient.request(system: "请只回复：OK", payload: "ping")
            let elapsed = ContinuousClock.now - start
            let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            return .success(max(1, ms))
        } catch {
            return .failure(error)
        }
    }
    func testAI(profileID: String? = nil) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        switch await testAIConnection(profileID: profileID) {
        case .success(let ms): notice = "模型连接成功（\(ms) ms）。"
        case .failure(let err): self.error = err.localizedDescription
        }
    }
    func exportMemorize(session: InterviewSession) throws {
        let repo = try requireRepository()
        let file = "\(session.id)-\(InterviewDocuments.safeName(session.role))-背诵清单.md"
        let target = repo.exportFolder(config: config).appendingPathComponent(file)
        try repo.writeText(InterviewDocuments.memorize(session: session, questions: allQuestions, tag: tag), to: target)
        notice = "本场背诵清单已保存在本地。"
    }
    func exportPlan(_ plan: InterviewPlan, day: Int? = nil) throws {
        let repo = try requireRepository()
        let name = "\(InterviewDocuments.safeName(plan.id.replacingOccurrences(of: ".json", with: "")))\(day.map { "-D\($0)" } ?? "")-背诵清单.md"
        let target = repo.exportFolder(config: config).appendingPathComponent(name)
        try repo.writeText(InterviewDocuments.memorize(plan: plan, questions: allQuestions, tag: tag, day: day), to: target)
        notice = "试卷背诵清单已保存在本地。"
    }
    func exportReport(_ s: InterviewSession) throws {
        guard !s.active else { throw InterviewError.message("面试结束后才能导出含评分的复盘。") }
        let repo = try requireRepository()
        let target = repo.url("练习记录/\(s.id)-面试复盘.md")
        try repo.writeText(InterviewDocuments.report(s, questions: allQuestions, pass: config.integer("pass_score", 60)), to: target)
        if outputFolder == nil {
            try exportDailyMemorize(for: s)
        }
        scheduleSync(message: "复盘已保存在本地。")
    }
    func exportBank() throws {
        try reload()
        let repo = try requireRepository()
        if hasPendingExternalExport(in: repo) {
            throw InterviewError.message("Agent 尚有待核验的题库变更。请完成 finalize 后再编辑或同步题库。")
        }
        if outputFolder != nil {
            scheduleSync(message: "正在同步题库与背诵文档至 Obsidian…")
        } else {
            try prepareBankDocuments()
            notice = "题库与背诵文档已更新到本地。"
        }
    }
    func prepareBankDocuments(to destination: URL? = nil) throws {
        let repo = try requireRepository()
        if hasPendingExternalExport(in: repo) { throw InterviewError.message("Agent 尚有待核验的题库变更。请完成 finalize 后再编辑或同步题库。") }
        let enabled = syncSections
        // Classification and titles always follow the same current bank as the app.
        // Missing answers are rendered explicitly as pending content, never stale cards.
        let documents = InterviewBankExport.documents(
            questions: questions, projects: projects, experiences: experiences, selected: memorizationBankIDs,
            tag: tag, catalog: topicCatalog, personalInterviews: personalInterviews, groupOrder: groupOrder,
            questionOrder: questionOrder, pinnedQuestionIDs: pinnedQuestionIDs, enabledSections: enabled
        )
        let target = destination ?? repo.exportFolder(config: config)
        try InterviewBankExport.write(documents, to: target, enabledSections: enabled)
        if enabled.contains(.projectDocs) {
            _ = try InterviewProjectDocs.sync(
                registry: projectDocs, libraryRoot: repo.root, destination: target, questions: questions,
                projects: projects, experiences: experiences, catalog: topicCatalog, groupOrder: groupOrder,
                includeListsEntry: enabled.contains(.dailyLists), enabledSections: enabled
            )
        } else {
            try InterviewProjectDocs.clearSynced(in: target)
        }
        if enabled.contains(.experienceDocs) {
            _ = try InterviewExperienceDocs.sync(
                registry: experienceDocs, libraryRoot: repo.root, destination: target, questions: questions,
                projects: projects, experiences: experiences, catalog: topicCatalog, groupOrder: groupOrder,
                enabledSections: enabled
            )
        } else {
            try InterviewExperienceDocs.clearSynced(in: target)
        }
        try InterviewQuestionAssets.syncToExport(from: repo.root, to: target)
    }
    func bankDidChange(message: String) {
        do {
            try reload()
            if outputFolder == nil {
                try prepareBankDocuments()
            }
            syncError = nil
            scheduleSync(message: message)
        } catch {
            syncError = error.localizedDescription
            notice = "修改已保存在题库，学习文档更新未完成，请在设置中重试同步。"
        }
    }
    func exportDailyMemorize(for session: InterviewSession) throws {
        try exportMemorizeDoc(for: session)
    }
    /// Re-writes every sitting of the day as its own document (UI “export today”).
    func exportDailyMemorize(day: String) throws {
        for s in sessions where !s.active && InterviewDocuments.sessionDay(s) == day { try exportMemorizeDoc(for: s) }
        for l in memorizationLists where l.day == day { try exportMemorizeDoc(for: l) }
        for f in freeSessions where !f.active && InterviewDocuments.freeSessionDay(f) == day { try exportMemorizeDoc(for: f) }
        try pruneMemorizeDocs()
    }
    /// One document per sitting, named "yyyy-MM-dd HH.mm 面试/AI面试/外部AI面试/背诵.md"
    /// (seconds disambiguate same-minute sittings); unchanged content is skipped so sync copies stay cheap.
    func memorizeDocName(for session: InterviewSession) -> String { sittingDocName(id: session.id, iso: session.raw.text("finished_at").isEmpty ? session.raw.text("created_at") : session.raw.text("finished_at"), kind: "面试") }
    func memorizeDocName(for list: InterviewMemorization) -> String { sittingDocName(id: list.id, iso: list.createdAt, kind: "背诵") }
    func memorizeDocName(for freeSession: FreeAIInterviewSession) -> String {
        let iso = (freeSession.finishedAt?.isEmpty == false ? freeSession.finishedAt! : freeSession.createdAt)
        return sittingDocName(id: freeSession.id, iso: iso, kind: freeSession.isExternalReceipt ? "外部AI面试" : "AI面试")
    }
    private func sittingDocName(id: String, iso: String, kind: String) -> String {
        let parts = iso.split(separator: "T", maxSplits: 1)
        guard parts.count == 2, parts[1].count >= 5 else { return "\(id)-每日背诵.md" }
        // Same kind within the same minute → keep seconds to stay unique.
        // Colons are path separators on APFS, so time digits are dot-separated.
        let minute = String(parts[1].prefix(5)).replacingOccurrences(of: ":", with: ".")
        let clashes = (sessions.filter { !$0.active }.map { ($0.id, $0.raw.text("finished_at").isEmpty ? $0.raw.text("created_at") : $0.raw.text("finished_at")) }
                       + memorizationLists.map { ($0.id, $0.createdAt) }
                       + freeSessions.filter { !$0.active }.map { ($0.id, $0.finishedAt?.isEmpty == false ? $0.finishedAt! : $0.createdAt) })
            .filter { item in
                let p = item.1.split(separator: "T", maxSplits: 1)
                guard p.count == 2, p[0] == parts[0], p[1].count >= 5 else { return false }
                return String(p[1].prefix(5)).replacingOccurrences(of: ":", with: ".") == minute
            }
        let stamp = clashes.count > 1 ? String(parts[1].prefix(8)).replacingOccurrences(of: ":", with: ".") : minute
        return "\(parts[0]) \(stamp) \(kind).md"
    }
    func exportMemorizeDoc(for session: InterviewSession) throws {
        _ = try writeMemorizeDocIfNeeded(InterviewDocuments.memorizeDoc(session: session, questions: allQuestions, tag: tag, projectDocs: projectDocs), name: memorizeDocName(for: session), id: session.id)
    }
    func exportMemorizeDoc(for list: InterviewMemorization) throws {
        _ = try writeMemorizeDocIfNeeded(InterviewDocuments.memorizeDoc(list: list, tag: tag, projectDocs: projectDocs), name: memorizeDocName(for: list), id: list.id)
    }
    func exportMemorizeDoc(for freeSession: FreeAIInterviewSession) throws {
        _ = try writeMemorizeDocIfNeeded(InterviewDocuments.memorizeDoc(freeSession: freeSession), name: memorizeDocName(for: freeSession), id: freeSession.id)
    }
    private func activeExportRoot(using repo: InterviewRepository) -> URL {
        outputFolder ?? repo.exportFolder(config: config)
    }
    @discardableResult
    private func writeMemorizeDocIfNeeded(_ text: String, name: String, id: String, in root: URL? = nil) throws -> Bool {
        let repo = try requireRepository()
        let base = root ?? activeExportRoot(using: repo)
        return try Self.writeMemorizeDoc(text, name: name, id: id, in: base)
    }
    @discardableResult
    private nonisolated static func writeMemorizeDoc(_ text: String, name: String, id: String, in root: URL) throws -> Bool {
        let folder = root.appendingPathComponent(InterviewBankExport.listsDirectory)
        let target = folder.appendingPathComponent(name)
        if (try? String(contentsOf: target, encoding: .utf8)) == text { return false }
        // The sitting's own stale file may carry an old name (rename or clock
        // shift); remove any file whose frontmatter names this sitting first.
        for other in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where other.hasSuffix(".md") && other != name {
            if let content = try? String(contentsOf: folder.appendingPathComponent(other), encoding: .utf8),
               content.hasPrefix("---"), content.contains("sitting_id: \(id)\n") {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(other))
            }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: target, atomically: true, encoding: .utf8)
        return true
    }
    /// Drops sitting documents whose record no longer exists. Files without a
    /// sitting_id (legacy day-named history) are left untouched.
    func pruneMemorizeDocs(in root: URL? = nil) throws {
        let repo = try requireRepository()
        let base = root ?? activeExportRoot(using: repo)
        let valid = Set(sessions.filter { !$0.active }.map(\.id))
            .union(memorizationLists.map(\.id))
            .union(freeSessions.filter { !$0.active }.map(\.id))
        Self.pruneMemorizeDocs(validIDs: valid, in: base)
    }
    private nonisolated static func pruneMemorizeDocs(validIDs valid: Set<String>, in root: URL) {
        let folder = root.appendingPathComponent(InterviewBankExport.listsDirectory)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name.hasSuffix(".md") {
            guard let content = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8),
                  content.hasPrefix("---\n"),
                  let endFM = content.range(of: "\n---\n", range: content.index(content.startIndex, offsetBy: 4)..<content.endIndex) else { continue }
            let frontmatter = content[content.startIndex..<endFM.lowerBound]
            guard frontmatter.contains("way2offer: true") || frontmatter.contains("sitting_id: "),
                  let range = frontmatter.range(of: "sitting_id: ") else { continue }
            let id = String(frontmatter[range.upperBound...].prefix(while: { $0 != "\n" && $0 != "\r" }))
            if !valid.contains(id) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        }
    }
    func scheduleSync(message: String) {
        notice = message
        if outputFolder != nil { Task { await synchronize() } }
    }
    func synchronize() async {
        syncRequested = true
        guard !syncing else { return }
        guard let local = localOutputFolder, outputFolder != nil else {
            syncRequested = false; syncError = "请先选择 Obsidian 同步目录。"; return
        }
        syncing = true; defer { syncing = false }
        repeat {
            syncRequested = false
            do {
                try migrateSyncRoot()
                guard let target = outputFolder else { throw InterviewError.message("同步位置不可用。") }
                let repo = try requireRepository()
                let pendingExport = hasPendingExternalExport(in: repo)
                let enabled = syncSections
                let bankDocs: [String: String]? = pendingExport ? nil : InterviewBankExport.documents(
                    questions: questions, projects: projects, experiences: experiences, selected: memorizationBankIDs,
                    tag: tag, catalog: topicCatalog, personalInterviews: personalInterviews, groupOrder: groupOrder,
                    questionOrder: questionOrder, pinnedQuestionIDs: pinnedQuestionIDs, enabledSections: enabled
                )
                let dailyDocs: [(name: String, id: String, text: String)] = enabled.contains(.dailyLists)
                    ? (sessions.filter { !$0.active }.map {
                        (memorizeDocName(for: $0), $0.id, InterviewDocuments.memorizeDoc(session: $0, questions: questions, tag: tag, projectDocs: projectDocs))
                    } + memorizationLists.map {
                        (memorizeDocName(for: $0), $0.id, InterviewDocuments.memorizeDoc(list: $0, tag: tag, projectDocs: projectDocs))
                    } + freeSessions.filter { !$0.active }.map {
                        (memorizeDocName(for: $0), $0.id, InterviewDocuments.memorizeDoc(freeSession: $0))
                    })
                    : []
                let validIDs = Set(dailyDocs.map(\.id))
                let docsSnapshot = projectDocs
                let expDocsSnapshot = experienceDocs
                let questionsSnapshot = questions
                let projectsSnapshot = projects
                let experiencesSnapshot = experiences
                let catalogSnapshot = topicCatalog
                let groupOrderSnapshot = groupOrder
                let libraryRoot = repo.root
                let missingCount = try await Task.detached(priority: .utility) {
                    let sourcePath = local.resolvingSymlinksInPath().standardizedFileURL.path
                    let targetPath = target.resolvingSymlinksInPath().standardizedFileURL.path
                    guard sourcePath != targetPath,
                          !targetPath.hasPrefix(sourcePath + "/"),
                          !sourcePath.hasPrefix(targetPath + "/") else {
                        throw InterviewError.message("同步目录不能与本地练习记录重叠。")
                    }
                    try InterviewBankExport.ensureDirectories(in: target, enabledSections: enabled)
                    if enabled.contains(.dailyLists) {
                        for doc in dailyDocs {
                            _ = try Self.writeMemorizeDoc(doc.text, name: doc.name, id: doc.id, in: target)
                        }
                        Self.pruneMemorizeDocs(validIDs: validIDs, in: target)
                    }
                    if let bankDocs {
                        try InterviewBankExport.write(bankDocs, to: target, enabledSections: enabled)
                        InterviewBankExport.removeManagedMirror(in: local)
                    } else {
                        try InterviewBankExport.retireLegacy(in: target, banks: false)
                    }
                    var missing = 0
                    if enabled.contains(.projectDocs) {
                        let outcome = try InterviewProjectDocs.sync(
                            registry: docsSnapshot, libraryRoot: libraryRoot, destination: target,
                            questions: questionsSnapshot, projects: projectsSnapshot, experiences: experiencesSnapshot,
                            catalog: catalogSnapshot, groupOrder: groupOrderSnapshot,
                            includeListsEntry: enabled.contains(.dailyLists), enabledSections: enabled
                        )
                        missing += outcome.missingDocIDs.count
                    } else {
                        try InterviewProjectDocs.clearSynced(in: target)
                    }
                    if enabled.contains(.experienceDocs) {
                        let expOutcome = try InterviewExperienceDocs.sync(
                            registry: expDocsSnapshot, libraryRoot: libraryRoot, destination: target,
                            questions: questionsSnapshot, projects: projectsSnapshot, experiences: experiencesSnapshot,
                            catalog: catalogSnapshot, groupOrder: groupOrderSnapshot, enabledSections: enabled
                        )
                        missing += expOutcome.missingDocIDs.count
                    } else {
                        try InterviewExperienceDocs.clearSynced(in: target)
                    }
                    return missing
                }.value
                syncError = nil
                if missingCount == 0 {
                    notice = "已同步至 Obsidian。"
                } else {
                    notice = "已同步至 Obsidian（\(missingCount) 份关联文档的源文件暂未找到，已保留原副本）。"
                }
            } catch {
                syncError = error.localizedDescription; notice = "已保存在本地，Obsidian 同步未完成。"
                syncRequested = false
            }
        } while syncRequested
    }
    private func migrateSyncRoot() throws {
        guard let old = outputFolder else { return }
        if InterviewBankExport.matchesRootName(old.lastPathComponent),
           InterviewBankExport.matchesRootName(old.deletingLastPathComponent().lastPathComponent) {
            var unwrapped = old.standardizedFileURL
            while InterviewBankExport.matchesRootName(unwrapped.lastPathComponent),
                  InterviewBankExport.matchesRootName(unwrapped.deletingLastPathComponent().lastPathComponent) {
                unwrapped = unwrapped.deletingLastPathComponent()
            }
            let repo = try requireRepository()
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            _ = try InterviewBackupManager.backupBytes(try encoder.encode(config), root: repo.root, reason: .configMigration)
            try saveOutputFolder(unwrapped)
            return
        }
        guard InterviewBankExport.matchesLegacyRootName(old.lastPathComponent) else { return }
        let fm = FileManager.default, destination = old.deletingLastPathComponent().appendingPathComponent(InterviewBankExport.rootName)
        guard !(fm.fileExists(atPath: old.path) && fm.fileExists(atPath: destination.path)) else {
            throw InterviewError.message("Way2Offer知识库与旧目录同时存在，请在设置中选择要使用的 Way2Offer知识库。")
        }
        let repo = try requireRepository()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        _ = try InterviewBackupManager.backupBytes(try encoder.encode(config), root: repo.root, reason: .configMigration)
        let moved = fm.fileExists(atPath: old.path)
        if moved { try fm.moveItem(at: old, to: destination) }
        do { try saveOutputFolder(destination) }
        catch {
            if moved { try? fm.moveItem(at: destination, to: old) }
            throw error
        }
    }
    func saveOutputFolder(_ folder: URL?) throws {
        let repo = try requireRepository()
        var updated = config; updated["memorize_dir"] = .string(folder?.path ?? "")
        try repo.write(updated, path: "data/coach-config.json")
        config = updated; notice = "同步位置已更新。"
    }
    func chooseOutputFolder() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.message = "选择 Obsidian 的父目录，将在其中维护 Way2Offer知识库（总题库、项目文档、项目题库、八股题库、背诵题库、背诵清单、个人面经）。也可直接选择已有 Way2Offer知识库。"
        if panel.runModal() == .OK, let folder = panel.url {
            let destination = InterviewBankExport.resolveSyncDestination(for: folder)
            perform { try saveOutputFolder(destination) }
        }
    }
    var outputFolder: URL? { repository?.syncFolder(config: config) }
    var localOutputFolder: URL? { repository?.exportFolder(config: config) }
    func copyLibraryPath() {
        guard let root else { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setString(root.path, forType: .string); notice = "资料库路径已复制。"
    }
    func openAgentGuide() { if let root { NSWorkspace.shared.open(root.appendingPathComponent("AGENT.md")) } }
    func revealExports() { if let outputFolder { NSWorkspace.shared.open(outputFolder) } }
    func revealLocalExports() { if let localOutputFolder { NSWorkspace.shared.open(localOutputFolder) } }
    func revealRoot() { if let root { NSWorkspace.shared.open(root) } }
    private func draftKey(session: String, event: String) -> String { "interview.draft.\(root?.path ?? "").\(session).\(event)" }
    func draft(session: String, event: String) -> String { preferences.string(forKey: draftKey(session: session, event: event)) ?? "" }
    func saveDraft(_ text: String, session: String, event: String) { preferences.set(text, forKey: draftKey(session: session, event: event)) }
    func clearDraft(session: String, event: String) { preferences.removeObject(forKey: draftKey(session: session, event: event)) }
}
