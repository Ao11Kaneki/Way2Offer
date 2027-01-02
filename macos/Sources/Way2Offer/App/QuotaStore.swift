import SwiftUI

enum InterviewWidgetAction: String, Equatable, Sendable {
    case continueOrBank
    case bank
    case free
    case memorize
    case review
    case applications
}

struct InterviewWidgetRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let action: InterviewWidgetAction
    let sheetID: String?
    let recordID: String?
    init(id: UUID = UUID(), action: InterviewWidgetAction, sheetID: String? = nil, recordID: String? = nil) {
        self.id = id
        self.action = action
        self.sheetID = sheetID
        self.recordID = recordID
    }
}

@MainActor
final class PresentedSheetState: ObservableObject {
    @Published var sheet: PresentedSheet?
}

@MainActor
final class QuotaStore: ObservableObject {
    @Published var route: Route = .workspace
    @Published private(set) var interviewWidgetRequest: InterviewWidgetRequest?
    @Published private(set) var interviewEntryRequest: InterviewEntryRequest?
    @Published var showDailyQuizConfigRequest = false
    let sheetState = PresentedSheetState()
    var sheet: PresentedSheet? {
        get { sheetState.sheet }
        set { sheetState.sheet = newValue }
    }
    @Published private(set) var data = WorkspaceData() {
        didSet {
            cachedAccumulatedWork = nil
            _cachedOptionBreakdowns = [:]
            cachedStatusByDay = [:]
            _cachedStatusCounts = nil
            cachedPhaseStudiedDays = [:]
        }
    }
    @Published private(set) var storageURL: URL
    @Published var errorMessage: String?
    @Published var toast: DQToast?
    private var lastUndoAction: (@MainActor () -> Void)?
    private var cachedAccumulatedWork: [UUID: TaskAccumulatedWork]?
    private var _cachedOptionBreakdowns: [UUID: [TaskOptionUnitBreakdown]] = [:]
    private var cachedStatusByDay: [String: DayStatus] = [:]
    private var _cachedStatusCounts: WorkspaceData.StatusCounts?
    private var cachedPhaseStudiedDays: [UUID: Int] = [:]

    func postToast(_ message: String, kind: DQToast.Kind = .success, undo: (@MainActor () -> Void)? = nil) {
        if let undo {
            lastUndoAction = undo
            toast = DQToast(text: message, kind: kind, actionTitle: text("撤销", "Undo")) { [weak self] in
                self?.lastUndoAction = nil
                undo()
            }
        } else {
            toast = DQToast(text: message, kind: kind)
        }
    }

    @discardableResult
    func performUndo() -> Bool {
        guard let undo = lastUndoAction else { return false }
        lastUndoAction = nil
        undo()
        return true
    }

    func accumulatedWork(for taskID: UUID) -> TaskAccumulatedWork {
        if cachedAccumulatedWork == nil {
            cachedAccumulatedWork = data.accumulatedWorkByTask()
        }
        return cachedAccumulatedWork?[taskID] ?? TaskAccumulatedWork(days: [])
    }

    func cachedOptionBreakdowns(for taskID: UUID) -> [TaskOptionUnitBreakdown] {
        if let hit = _cachedOptionBreakdowns[taskID] { return hit }
        let computed = accumulatedWork(for: taskID).optionBreakdowns
        _cachedOptionBreakdowns[taskID] = computed
        return computed
    }

    func cachedStatus(on date: Date) -> DayStatus {
        let key = Self.dayKey(date)
        if let hit = cachedStatusByDay[key] { return hit }
        let computed = data.status(on: date)
        cachedStatusByDay[key] = computed
        return computed
    }

    func cachedStatusCounts() -> WorkspaceData.StatusCounts {
        if let hit = _cachedStatusCounts { return hit }
        let computed = data.statusCounts()
        _cachedStatusCounts = computed
        return computed
    }

    func cachedStudiedDayCount(for phaseID: UUID) -> Int {
        if let hit = cachedPhaseStudiedDays[phaseID] { return hit }
        let computed = data.studiedDayCount(for: phaseID)
        cachedPhaseStudiedDays[phaseID] = computed
        return computed
    }
    private let preferences: UserDefaults?
    private let repository: any WorkspaceRepository
    private let widgetPublisher: any WidgetPublishing
    private var lastSavedData: WorkspaceData?
    private var lastPublishedData: WorkspaceData?
    private var lastDailyBackupDayKey: String?
    private var widgetPublishTask: Task<Void, Never>?
    private var canSave = true
    var onTaskProgressIntent: ((SyncTaskIntent) -> Void)?
    var onWorkspaceSaved: (() -> Void)?
    var suppressSyncCallbacks = false
    private var pendingSyncIntents: [SyncTaskIntent] = []
    private static let locationKey = AppStoragePaths.workspaceLocationDefaultsKey

    init(storageURL: URL? = nil, preferences: UserDefaults? = .standard, now: Date = Date(), repository: any WorkspaceRepository = LocalWorkspaceRepository(), widgetPublisher: any WidgetPublishing = SystemWidgetPublisher()) {
        self.preferences = preferences
        self.repository = repository
        self.widgetPublisher = widgetPublisher
        let savedFolder = preferences?.string(forKey: Self.locationKey)
        let defaultFolder = AppStoragePaths.defaultWorkspaceFolder
        self.storageURL = storageURL ?? (savedFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultFolder)
            .appendingPathComponent(AppStoragePaths.workspaceFileName)
        do {
            let parentExists = FileManager.default.fileExists(atPath: self.storageURL.deletingLastPathComponent().path)
            if let workspace = try repository.load(from: self.storageURL) {
                data = workspace
                lastSavedData = workspace
            } else if storageURL == nil, savedFolder != nil, !parentExists {
                canSave = false
                errorMessage = text(
                    "自选工作区目录当前不可访问（外置盘未挂载或目录已移动），已进入只读保护状态，避免覆盖原数据。请重新连接目录或在设置中重新指定。",
                    "Custom workspace folder is currently unavailable (unmounted drive or moved folder). Entered read-only mode to prevent overwriting your data."
                )
                return
            } else {
                data.currentDay = Calendar.current.startOfDay(for: now)
            }
            let original = data
            let migrated = data.adoptLegacyGoal(now: now)
            let restored = data.restoreStoppedLearningHistory()
            if (migrated || restored), lastSavedData != nil, !save() { data = original }
            if widgetPublisher is SystemWidgetPublisher {
                _ = importPendingWidgetActions(now: now)
            }
            advanceDay(to: now)
            publishWidgets()
        } catch {
            canSave = false
            errorMessage = "\(text("无法读取配置，原文件未被修改。", "Could not read the workspace. The original file has been preserved."))\n\(error.localizedDescription)"
        }
    }

    var language: AppLanguage { data.language }
    var categories: [TaskCategory] { data.categories }
    var tasks: [LearningTask] { data.tasks }
    var taskLifecycleRecords: [TaskLifecycleRecord] { data.taskLifecycleRecords ?? [] }
    var taskNotes: [TaskNote] { data.taskNotes ?? [] }
    func note(for taskID: UUID, on date: Date = Date()) -> TaskNote? {
        taskNotes.first { $0.taskID == taskID && Calendar.current.isDate($0.day, inSameDayAs: date) }
    }

    @discardableResult
    func saveNote(for taskID: UUID, content: String, on date: Date = Date(), now: Date = Date()) -> Bool {
        guard let task = tasks.first(where: { $0.id == taskID }) else { return false }
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard content.count <= 10_000 else { return false }
        let original = data
        data.setNote(taskID: task.id, title: task.title, content: content, on: date, now: now)
        guard save() else { data = original; return false }
        return true
    }
    func text(_ zh: String, _ en: String) -> String { language.text(zh, en) }
    func requestInterviewStartFromWidget() {
        requestInterviewFromWidget(.continueOrBank)
    }
    func requestInterviewFromWidget(_ action: InterviewWidgetAction, sheetID: String? = nil, recordID: String? = nil) {
        route = action == .applications ? .applications : .interview
        sheet = nil
        interviewWidgetRequest = InterviewWidgetRequest(action: action, sheetID: sheetID, recordID: recordID)
    }
    func consumeInterviewWidgetRequest(_ id: UUID) {
        guard interviewWidgetRequest?.id == id else { return }
        interviewWidgetRequest = nil
    }
    func requestInterviewEntry(_ action: TaskOptionAction) {
        guard action != .none else { return }
        interviewEntryRequest = InterviewEntryRequest(action: action)
        route = .interview
    }
    func consumeInterviewEntry(_ id: UUID) {
        if interviewEntryRequest?.id == id { interviewEntryRequest = nil }
    }
    @discardableResult
    func selectTaskOption(_ taskID: UUID, optionID: UUID) -> Bool {
        guard let index = data.tasks.firstIndex(where: { $0.id == taskID && $0.isLearningActive }),
              data.tasks[index].options?.contains(where: { $0.id == optionID }) == true else { return false }
        guard data.tasks[index].selectedOptionID != optionID else { return true }
        let original = data
        data.tasks[index].selectedOptionID = optionID
        guard save() else { data = original; return false }
        return true
    }
    func categoryName(_ id: UUID?) -> String {
        categories.first(where: { $0.id == id })?.name ?? text("未分类", "Uncategorized")
    }
    func unitLabel(_ unit: TaskUnit, countUnit: String? = nil) -> String { unit.label(language: language, countUnit: countUnit) }
    func todayTasks(on date: Date = Date()) -> [LearningTask] { tasks.filter { $0.isActionable(on: date) } }
    func baseline(on date: Date = Date()) -> [LearningTask] { todayTasks(on: date).filter { data.isTaskRequiredInCurrentPhase($0) } }
    func progress(on date: Date = Date()) -> Double {
        let baseline = baseline(on: date)
        return baseline.isEmpty ? 0 : baseline.reduce(0) { $0 + $1.progress } / Double(baseline.count)
    }
    func leave(on date: Date) -> LeaveRecord? { data.leaves.first { $0.contains(Calendar.current.startOfDay(for: date)) } }
    func isRestDay(on date: Date) -> Bool { data.isRestDay(on: date) }
    var shouldOfferRestToday: Bool { (data.goals == nil || activeGoal?.isComplete == false) && data.shouldOfferRestToday }
    var restStreakDays: Int { data.consecutiveQualifyingStudyDaysBeforeToday }
    func status(on date: Date) -> DayStatus { data.status(on: date) }
    static func dayKey(_ date: Date) -> String { WorkspaceData.dayKey(date) }

    @discardableResult
    func addCategory(_ name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !categories.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        let original = data
        let category = TaskCategory(name: name)
        data.categories.append(category)
        guard save() else { data = original; return nil }
        return category.id
    }
    func renameCategory(_ id: UUID, to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !categories.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }),
              let index = data.categories.firstIndex(where: { $0.id == id }) else { return false }
        let original = data
        data.categories[index].name = name
        guard save() else { data = original; return false }
        return true
    }
    func deleteCategory(_ id: UUID) {
        let original = data
        // Removing a category leaves its tasks intact in Uncategorized.
        for index in data.tasks.indices where data.tasks[index].categoryID == id { data.tasks[index].categoryID = nil }
        data.categories.removeAll { $0.id == id }
        if !save() { data = original }
    }
    @discardableResult
    func reorderCategories(_ orderedIDs: [UUID]) -> Bool {
        guard orderedIDs.count == data.categories.count, Set(orderedIDs).count == orderedIDs.count else { return false }
        let lookup = Dictionary(uniqueKeysWithValues: data.categories.map { ($0.id, $0) })
        let reordered = orderedIDs.compactMap { lookup[$0] }
        guard reordered.count == data.categories.count, reordered != data.categories else { return false }
        let original = data
        data.categories = reordered
        guard save() else { data = original; return false }
        return true
    }
    func addTask(_ draft: TaskDraft, now: Date = Date()) {
        guard data.goals == nil || activeGoal != nil else { return }
        guard draft.isValid, let target = draft.validTarget else { return }
        let original = data
        let activeTarget = draft.daily || Calendar.current.isDate(draft.date, inSameDayAs: now) ? target : 0
        data.tasks.append(LearningTask(title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                      categoryID: draft.categoryID, unit: draft.unit, target: target,
                                      goalTarget: draft.validGoalTarget, daily: draft.daily,
                                      scheduledDate: draft.date, createdAt: now, activeTarget: activeTarget,
                                      countUnit: draft.normalizedCountUnit, options: draft.normalizedOptions,
                                      selectedOptionID: draft.normalizedOptions?.first?.id,
                                      completionRequired: draft.completionRequired,
                                      phaseIDs: draft.normalizedPhaseIDs(orderedBy: data.phases)))
        if !save() { data = original }
    }
    func setProgress(_ id: UUID, value: Int, optionID: UUID? = nil) {
        let amount = max(0, min(value, 1_000_000))
        if commitTaskProgress(id, amount: amount, optionID: optionID) {
            emitTaskProgressIntent(kind: "task.progress.set", taskID: id, value: amount, optionID: optionID)
        }
    }

    func adjustProgress(_ id: UUID, delta: Int, optionID: UUID? = nil) {
        guard let index = data.tasks.firstIndex(where: { $0.id == id && $0.isLearningActive }) else { return }
        let resolvedOpt = optionID ?? data.tasks[index].selectedOption?.id
        let amount = max(0, min(data.tasks[index].completed + delta, 1_000_000))
        if commitTaskProgress(id, amount: amount, optionID: resolvedOpt) {
            emitTaskProgressIntent(kind: "task.progress.add", taskID: id, delta: delta, optionID: resolvedOpt)
        }
    }

    private func commitTaskProgress(_ id: UUID, amount: Int, optionID: UUID? = nil) -> Bool {
        guard let index = data.tasks.firstIndex(where: { $0.id == id && $0.isLearningActive }) else { return false }
        guard data.tasks[index].completed != amount else { return false }
        let original = data
        data.tasks[index].applyCompleted(amount, optionID: optionID)
        data.tasks[index].reconcilePendingAdvance(on: data.currentDay)
        let saved: Bool = withSuppressedSyncCallbacks { save() }
        if !saved {
            data = original
            return false
        }
        if widgetPublisher is SystemWidgetPublisher,
           let goalID = activeGoal?.id ?? data.selectedGoalID,
           let folder = WidgetWorkspace.containerURL() {
            let day = Self.dayKey(data.currentDay)
            SystemWidgetPublisher.backgroundQueue.async {
                WidgetActionQueue.clearTask(goalID: goalID, taskID: id, day: day, in: folder)
            }
        }
        return true
    }

    func withSuppressedSyncCallbacks<T>(_ body: () -> T) -> T {
        let prev = suppressSyncCallbacks
        suppressSyncCallbacks = true
        defer { suppressSyncCallbacks = prev }
        return body()
    }

    func drainPendingSyncIntents() -> [SyncTaskIntent] {
        let items = pendingSyncIntents
        pendingSyncIntents.removeAll()
        return items
    }

    func enqueueOrEmitSyncIntent(_ intent: SyncTaskIntent) {
        if let onTaskProgressIntent {
            onTaskProgressIntent(intent)
        } else {
            pendingSyncIntents.append(intent)
        }
    }

    private func emitTaskProgressIntent(
        kind: String, taskID: UUID, delta: Int? = nil, value: Int? = nil, completed: Bool? = nil, optionID: UUID? = nil
    ) {
        let goalID = (activeGoal?.id ?? data.selectedGoalID)?.uuidString.lowercased() ?? ""
        enqueueOrEmitSyncIntent(SyncTaskIntent(
            opID: "mac-\(UUID().uuidString.lowercased())",
            kind: kind,
            goalID: goalID,
            taskID: taskID.uuidString.lowercased(),
            day: Self.dayKey(data.currentDay),
            timeZone: TimeZone.current.identifier,
            delta: delta,
            value: value,
            completed: completed,
            optionID: optionID?.uuidString.lowercased(),
            targetOpID: nil
        ))
    }

    func setOptionProgress(_ id: UUID, optionValues: [UUID: Int]) {
        guard let index = data.tasks.firstIndex(where: { $0.id == id && $0.isLearningActive }),
              let options = data.tasks[index].options, !options.isEmpty else { return }
        var cleaned: [UUID: Int] = [:]
        var sum = 0
        for option in options {
            let val = max(0, min(optionValues[option.id] ?? 0, 1_000_000))
            if val > 0 {
                cleaned[option.id] = val
                sum = min(1_000_000, sum + val)
            }
        }
        let nextOptionMap: [UUID: Int]? = cleaned.isEmpty ? nil : cleaned
        guard data.tasks[index].completed != sum || data.tasks[index].optionCompleted != nextOptionMap else { return }
        let original = data
        data.tasks[index].completed = sum
        data.tasks[index].optionCompleted = nextOptionMap
        data.tasks[index].reconcilePendingAdvance(on: data.currentDay)
        if !save() {
            data = original
        } else if widgetPublisher is SystemWidgetPublisher,
                  let goalID = activeGoal?.id ?? data.selectedGoalID,
                  let folder = WidgetWorkspace.containerURL() {
            let day = Self.dayKey(data.currentDay)
            SystemWidgetPublisher.backgroundQueue.async {
                WidgetActionQueue.clearTask(goalID: goalID, taskID: id, day: day, in: folder)
            }
        }
    }

    @discardableResult
    func setOptionAllocations(
        _ taskID: UUID, unit: TaskUnit, countUnit: String?, allocations: [UUID: Int], now: Date = Date()
    ) -> Bool {
        let original = data
        var workspace = data
        workspace.advanceDay(to: now)
        guard workspace.setOptionAllocations(for: taskID, unit: unit, countUnit: countUnit, values: allocations) else {
            errorMessage = text("分配数量无效或超过未归属累计，请重新检查。",
                                "Allocation amounts are invalid or exceed the unattributed total.")
            return false
        }
        data = workspace
        guard save() else { data = original; return false }
        return true
    }

    @discardableResult
    func convertWorkUnits(_ taskID: UUID, conversions: [TaskWorkConversionInput], now: Date = Date()) -> Bool {
        guard activeGoal?.isComplete != true, !conversions.isEmpty else { return false }
        let original = data
        var workspace = data
        workspace.advanceDay(to: now)
        guard let task = workspace.tasks.first(where: { $0.id == taskID }),
              let throughDay = Calendar.current.date(byAdding: .day, value: -1, to: workspace.currentDay) else { return false }
        let sources = workspace.workConversionSources(for: taskID, unit: task.unit, countUnit: task.countUnit)
        guard conversions.count == sources.count,
              Set(conversions.map(\.source.id)).count == sources.count,
              conversions.allSatisfy({ input in
                  (0...1_000_000).contains(input.convertedTotal) &&
                  sources.contains(where: { $0.id == input.source.id && $0.total == input.source.total })
              }) else {
            errorMessage = text("历史累计已变化，请重新确认合并数量。", "Historical totals changed. Please review the merge amounts again.")
            return false
        }
        let added = conversions.map {
            TaskWorkConversion(taskID: taskID, throughDay: throughDay, source: $0.source,
                               unit: task.unit, countUnit: task.countUnit, convertedTotal: $0.convertedTotal)
        }
        workspace.taskWorkConversions = (workspace.taskWorkConversions ?? []) + added
        workspace.migrateOptionAllocationsOnConversion(for: taskID, conversions: added)
        workspace.reconcileOptionAllocations(for: taskID)
        data = workspace
        guard save() else { data = original; return false }
        return true
    }
    @discardableResult
    func updateTask(_ id: UUID, draft: TaskDraft, workConversions: [TaskWorkConversionInput]? = nil, now: Date = Date()) -> Bool {
        guard draft.isValid, let target = draft.validTarget,
              let index = data.tasks.firstIndex(where: { $0.id == id && $0.isLearningActive }) else { return false }
        let originalWorkspace = data
        var workspace = data
        workspace.advanceDay(to: now)
        let original = workspace.tasks[index]
        // Count labels remain editable, but a prepaid quantity must keep its meaning.
        let hasAdvance = (original.activeAdvance ?? 0) > 0 || (original.advanceCredit ?? 0) > 0
        let sameUnit = original.unit == draft.unit && (!hasAdvance || original.unit != .count || original.countUnit == draft.normalizedCountUnit)
        guard sameUnit || (original.completed == 0 && original.carryOver == 0
                            && (original.activeAdvance ?? 0) == 0 && (original.advanceCredit ?? 0) == 0) else {
            errorMessage = text("已有进度、结转或预付时不能更改计量单位。", "The unit cannot change while progress, carryover or prepaid work exists.")
            return false
        }
        if let workConversions {
            let sources = workspace.workConversionSources(for: id, unit: draft.unit, countUnit: draft.normalizedCountUnit)
            guard workConversions.count == sources.count,
                  Set(workConversions.map { $0.source.id }).count == sources.count,
                  workConversions.allSatisfy({ input in
                      (0...1_000_000).contains(input.convertedTotal) &&
                      sources.contains(where: { $0.id == input.source.id && $0.total == input.source.total })
                  }) else {
                errorMessage = text("历史累计已变化，请重新选择换算数量。", "Historical totals changed. Please review the conversion amounts again.")
                return false
            }
        }
        var updated = original
        updated.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.categoryID = draft.categoryID
        updated.unit = draft.unit
        updated.countUnit = draft.normalizedCountUnit
        updated.options = draft.normalizedOptions
        updated.selectedOptionID = updated.options?.first(where: { $0.id == original.selectedOptionID })?.id ?? updated.options?.first?.id
        if let newOptions = updated.options, !newOptions.isEmpty {
            if let oldMap = original.optionCompleted, !oldMap.isEmpty {
                let validIDs = Set(newOptions.map(\.id))
                var newMap: [UUID: Int] = [:]
                var orphaned = 0
                for (optID, val) in oldMap where val > 0 {
                    if validIDs.contains(optID) {
                        newMap[optID, default: 0] += val
                    } else {
                        orphaned += val
                    }
                }
                if orphaned > 0, let fallbackID = updated.selectedOptionID ?? newOptions.first?.id {
                    newMap[fallbackID, default: 0] += orphaned
                }
                updated.optionCompleted = newMap.isEmpty ? nil : newMap
            } else if updated.completed > 0, let fallbackID = updated.selectedOptionID ?? newOptions.first?.id {
                updated.optionCompleted = [fallbackID: updated.completed]
            }
        } else {
            updated.optionCompleted = nil
        }
        updated.target = target
        updated.goalTarget = draft.validGoalTarget
        updated.daily = draft.daily
        updated.completionRequired = draft.completionRequired
        updated.phaseIDs = draft.normalizedPhaseIDs(orderedBy: workspace.phases)
        updated.scheduledDate = draft.date
        let scheduleChanged = original.daily != draft.daily || (!draft.daily && !Calendar.current.isDate(original.scheduledDate, inSameDayAs: draft.date))
        // A past one-time task must not receive a second quota when renamed.
        if scheduleChanged {
            updated.activeTarget = updated.isScheduled(on: workspace.currentDay) ? target : 0
        } else if (original.activeTarget ?? original.target) > 0 {
            updated.activeTarget = target
        }
        updated.reconcilePendingAdvance(on: workspace.currentDay)
        if original.isActionable(on: workspace.currentDay), !updated.isActionable(on: workspace.currentDay) {
            var retained = original
            retained.advanceSent = updated.advanceSent
            workspace.retainLearningProgress(retained)
        }
        workspace.tasks[index] = updated
        if let workConversions, !workConversions.isEmpty,
           let throughDay = Calendar.current.date(byAdding: .day, value: -1, to: workspace.currentDay) {
            let added = workConversions.map {
                TaskWorkConversion(taskID: id, throughDay: throughDay, source: $0.source,
                                   unit: draft.unit, countUnit: draft.normalizedCountUnit, convertedTotal: $0.convertedTotal)
            }
            workspace.taskWorkConversions = (workspace.taskWorkConversions ?? []) + added
            workspace.migrateOptionAllocationsOnConversion(for: id, conversions: added)
        }
        workspace.reconcileOptionAllocationsForUpdatedOptions(for: id, newOptions: updated.options)
        workspace.reconcileOptionAllocations(for: id)
        data = workspace
        guard save() else { data = originalWorkspace; return false }
        return true
    }

    @discardableResult
    func mergeTasks(
        _ primaryID: UUID, with secondaryID: UUID, draft: TaskDraft,
        historySource: TaskMergeHistorySource, now: Date = Date()
    ) -> UUID? {
        guard draft.isValid, let target = draft.validTarget else { return nil }
        let plan = TaskMergePlan(
            primaryID: primaryID, secondaryID: secondaryID, title: draft.title,
            categoryID: draft.categoryID, unit: draft.unit, countUnit: draft.normalizedCountUnit,
            target: target, goalTarget: draft.validGoalTarget, daily: draft.daily,
            scheduledDate: draft.date, completionRequired: draft.completionRequired,
            options: draft.normalizedOptions, phaseIDs: draft.normalizedPhaseIDs(orderedBy: data.phases),
            historySource: historySource
        )
        var mergedID: UUID?
        let committed = updateWorkspace { workspace in
            mergedID = workspace.mergeTasks(plan, now: now)
            return mergedID != nil
        }
        return committed ? mergedID : nil
    }
    func toggleComplete(_ task: LearningTask) {
        guard let current = tasks.first(where: { $0.id == task.id }) else { return }
        let targetCompleted = !current.isDone
        let prevCompleted = current.completed
        let prevOptions = current.optionCompleted
        let hasOptions = !(current.options ?? []).isEmpty
        let amount = TaskProgressAction.setCompletion(targetCompleted).amount(for: current)
        let resolvedOpt = targetCompleted ? current.selectedOption?.id : nil
        if commitTaskProgress(task.id, amount: amount, optionID: resolvedOpt) {
            emitTaskProgressIntent(kind: "task.complete.set", taskID: task.id, completed: targetCompleted, optionID: resolvedOpt)
            if !targetCompleted && prevCompleted > 0 {
                let tid = task.id
                postToast(text("已清除「\(current.title)」今日进度", "Cleared progress for \"\(current.title)\"")) { [weak self] in
                    guard let self else { return }
                    if hasOptions, let prevOptions, !prevOptions.isEmpty {
                        self.setOptionProgress(tid, optionValues: prevOptions)
                    } else {
                        self.setProgress(tid, value: prevCompleted)
                    }
                    self.postToast(self.text("已恢复今日进度", "Progress restored"))
                }
            }
        }
    }

    func incrementProgress(_ id: UUID) {
        guard let task = tasks.first(where: { $0.id == id }) else { return }
        adjustProgress(id, delta: task.unit.incrementStep)
    }

    func advanceLimit(for task: LearningTask, on date: Date = Date()) -> Int {
        guard task.daily, task.isLearningActive, task.isActionable(on: data.currentDay),
              Calendar.current.isDate(data.currentDay, inSameDayAs: date),
              let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: data.currentDay) else { return 0 }
        let alreadyAdvanced = task.advanceDate.map {
            Calendar.current.isDate($0, inSameDayAs: nextDay)
        } == true ? (task.advanceCredit ?? 0) : 0
        return min(max(0, task.completed - task.totalTarget - alreadyAdvanced), max(0, task.target - alreadyAdvanced))
    }

    @discardableResult
    func advanceToNextDay(_ id: UUID, amount: Int, now: Date = Date()) -> Bool {
        advanceDay(to: now)
        guard let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: data.currentDay) else { return false }
        guard (1...1_000_000).contains(amount),
              let index = data.tasks.firstIndex(where: { $0.id == id }),
              data.currentDay == Calendar.current.startOfDay(for: now),
              data.tasks[index].advanceDate == nil || Calendar.current.isDate(data.tasks[index].advanceDate!, inSameDayAs: nextDay),
              amount <= advanceLimit(for: data.tasks[index], on: now) else { return false }
        let original = data
        data.tasks[index].advanceCredit = (data.tasks[index].advanceCredit ?? 0) + amount
        data.tasks[index].advanceDate = nextDay
        data.tasks[index].advanceSent = (data.tasks[index].advanceSent ?? 0) + amount
        guard save() else { data = original; return false }
        return true
    }

    func deleteTask(_ id: UUID) {
        let original = data
        if let task = tasks.first(where: { $0.id == id }),
           task.isActionable(on: data.currentDay) || task.stateChangedAt.map({ Calendar.current.isDate($0, inSameDayAs: data.currentDay) }) == true {
            data.retainLearningProgress(task)
        }
        data.tasks.removeAll { $0.id == id }
        if !save() { data = original }
    }
    func moveTask(_ id: UUID, to categoryID: UUID?) {
        guard let index = data.tasks.firstIndex(where: { $0.id == id }) else { return }
        guard data.tasks[index].categoryID != categoryID else { return }
        let original = data
        data.tasks[index].categoryID = categoryID
        if !save() { data = original }
    }

    /// Reorder just the displayed IDs, leaving filtered-out task slots intact.
    @discardableResult
    func moveTaskInOrder(_ id: UUID, direction: TaskMoveDirection, visibleIDs: [UUID]) -> Bool {
        guard let index = visibleIDs.firstIndex(of: id), Set(visibleIDs).count == visibleIDs.count else { return false }
        let destination: Int
        switch direction {
        case .up: destination = max(0, index - 1)
        case .down: destination = min(visibleIDs.count - 1, index + 1)
        case .top: destination = 0
        case .bottom: destination = visibleIDs.count - 1
        }
        guard destination != index else { return false }
        var order = visibleIDs
        order.remove(at: index)
        order.insert(id, at: destination)
        return reorderTasks(order)
    }

    @discardableResult
    func reorderTasks(_ orderedIDs: [UUID]) -> Bool {
        guard Set(orderedIDs).count == orderedIDs.count else { return false }
        let selected = Set(orderedIDs)
        let slots = data.tasks.indices.filter { selected.contains(data.tasks[$0].id) }
        guard slots.count == orderedIDs.count,
              slots.allSatisfy({ data.tasks[$0].isLearningActive }) else { return false }
        let lookup = Dictionary(uniqueKeysWithValues: data.tasks.map { ($0.id, $0) })
        let reordered = orderedIDs.compactMap { lookup[$0] }
        let original = data
        for (slot, task) in zip(slots, reordered) { data.tasks[slot] = task }
        guard save() else { data = original; return false }
        return true
    }

    @discardableResult
    func stopLearning(_ id: UUID, as state: TaskLearningState, now: Date = Date()) -> Bool {
        guard let index = data.tasks.firstIndex(where: { $0.id == id && $0.daily && $0.isLearningActive }) else { return false }
        advanceDay(to: now)
        let original = data
        data.retainLearningProgress(data.tasks[index])
        let record = TaskLifecycleRecord(task: data.tasks[index],
                                         action: state == .finished ? .finished : .paused, date: now)
        data.taskLifecycleRecords = taskLifecycleRecords + [record]
        data.tasks[index].learningState = state
        data.tasks[index].stateChangedAt = now
        guard save() else { data = original; return false }
        postToast(state == .finished ? text("已标记为学完并归档", "Marked finished & archived") : text("已暂停学习并归档", "Paused & archived")) { [weak self] in
            guard let self else { return }
            if self.resumeLearning(id) {
                self.postToast(self.text("已恢复至每日任务", "Task resumed"))
            }
        }
        return true
    }

    @discardableResult
    func resumeLearning(_ id: UUID, now: Date = Date()) -> Bool {
        guard let index = data.tasks.firstIndex(where: { $0.id == id && !$0.isLearningActive }) else { return false }
        let original = data
        // Restore and any pending day settlement commit as one transaction.
        // A failed save must leave the archive, history and widgets unchanged.
        data.advanceDay(to: now)
        let task = data.tasks[index]
        data.taskLifecycleRecords = taskLifecycleRecords + [TaskLifecycleRecord(task: task, action: .resumed, date: now)]
        // Same-day resume keeps today's quota and progress. Later resumption
        // carries only the frozen remainder and adds one fresh daily quota.
        if task.stateChangedAt.map({ !Calendar.current.isDate($0, inSameDayAs: now) }) ?? true {
            data.tasks[index].carryOver = task.isDailyQuiz ? 0 : DayTaskRecord(task: task).outgoingCarry(skipFreshQuota: false)
            data.tasks[index].completed = 0
            data.tasks[index].optionCompleted = nil
            data.tasks[index].activeTarget = task.target
            data.tasks[index].activeAdvance = nil
        }
        data.tasks[index].learningState = nil
        data.tasks[index].stateChangedAt = now
        guard save() else { data = original; return false }
        return true
    }
    func setLanguage(_ language: AppLanguage) {
        guard data.language != language else { return }
        data.language = language
        save()
    }
    @discardableResult
    func addLeave(start: Date, days: Int, reason: String, carryForward: Bool) -> Bool {
        guard data.goals == nil || activeGoal?.isComplete == false else { return false }
        return updateWorkspace { data in
            data.addLeave(start: start, days: days, reason: reason, carryForward: carryForward)
        }
    }

    @discardableResult
    func cancelLeave(on date: Date) -> Bool {
        let original = data
        let prevLeave = data.leave(on: date)
        guard data.cancelLeave(on: date) else { return false }
        guard save() else { data = original; return false }
        if let prevLeave {
            postToast(text("已撤销当天请假", "Leave cancelled")) { [weak self] in
                guard let self else { return }
                if self.addLeave(start: date, days: 1, reason: prevLeave.reason, carryForward: prevLeave.carryForward) {
                    self.postToast(self.text("已恢复请假", "Leave restored"))
                }
            }
        }
        return true
    }

    @discardableResult
    func cancelRemainingLeave(_ id: UUID, now: Date = Date()) -> Bool {
        advanceDay(to: now)
        let original = data
        guard data.cancelRemainingLeave(id, on: now) else { return false }
        guard save() else { data = original; return false }
        return true
    }

    @discardableResult
    func takeRestToday() -> Bool {
        guard data.goals == nil || activeGoal?.isComplete == false else { return false }
        return updateWorkspace { $0.takeRest(on: $0.currentDay) }
    }

    @discardableResult
    func addRest(start: Date, days: Int) -> Bool {
        guard data.goals == nil || activeGoal?.isComplete == false else { return false }
        return updateWorkspace { $0.addRest(start: start, days: days) }
    }

    @discardableResult
    func cancelRest(on date: Date) -> Bool {
        let ok = updateWorkspace { $0.cancelRest(on: date) }
        if ok {
            postToast(text("已撤销当天休息", "Rest cancelled")) { [weak self] in
                guard let self else { return }
                if self.addRest(start: date, days: 1) {
                    self.postToast(self.text("已恢复休息日", "Rest restored"))
                }
            }
        }
        return ok
    }

    func dismissRestPromptToday() {
        updateWorkspace {
            $0.dismissRestPromptToday()
            return true
        }
    }

    func advanceDay(to now: Date) {
        guard data.goals == nil || activeGoal != nil else { return }
        guard data.currentDay < Calendar.current.startOfDay(for: now) else { return }
        data.advanceDay(to: now)
        save()
    }

    // Kept here to preserve private write access to the published workspace.
    @discardableResult
    func updateWorkspace(_ change: (inout WorkspaceData) -> Bool) -> Bool {
        let original = data
        guard change(&data) else { data = original; return false }
        guard save() else { data = original; return false }
        return true
    }

    func persistHistoryCorrection(
        _ record: DayLearningRecord, notes: [UUID: String], creditLegacyCarry: Bool, now: Date,
        optionDeductions: [UUID: [String: [UUID: Int]]] = [:]
    ) -> Bool {
        let original = data
        var previousPoolsByTask: [UUID: [String: Int]] = [:]
        for row in record.tasks where optionDeductions[row.id] != nil {
            previousPoolsByTask[row.id] = Dictionary(
                uniqueKeysWithValues: data.accumulatedWork(for: row.id).optionBreakdowns.map { ($0.id, $0.unattributedPool) }
            )
        }
        data.correctLearningRecord(record, creditLegacyCarry: creditLegacyCarry)
        for row in record.tasks {
            data.reconcileOptionAllocations(
                for: row.id,
                preferredDeductions: optionDeductions[row.id] ?? [:],
                previousPools: previousPoolsByTask[row.id]
            )
        }
        for row in record.tasks {
            guard let content = notes[row.id] else { continue }
            data.setNote(taskID: row.id, title: row.title, content: content, on: record.date, now: now)
        }
        guard save() else { data = original; return false }
        return true
    }

    var backupsFolderURL: URL { AppStoragePaths.workspaceBackupsFolder(for: storageURL) }

    func exportWorkspaceBackup(to url: URL) throws {
        try WorkspaceBackupManager.exportJSON(data, to: url)
    }

    func restoreWorkspaceBackup(from url: URL, now: Date = Date()) throws {
        let restored = try WorkspaceBackupManager.loadBackup(from: url)
        try restoreWorkspaceData(restored, now: now)
    }

    func restoreWorkspaceData(_ input: WorkspaceData, now: Date = Date()) throws {
        var restored = input
        _ = restored.adoptLegacyGoal(now: now)
        _ = restored.restoreStoppedLearningHistory()
        try WorkspaceBackupManager.createBackup(for: storageURL, label: "before-restore", now: now)
        try repository.write(restored, to: storageURL)
        canSave = true
        data = restored
        lastSavedData = restored
        lastPublishedData = nil
        advanceDay(to: now)
        publishWidgets()
    }

    func relocate(to folder: URL) throws {
        guard canSave else { throw CocoaError(.fileReadCorruptFile) }
        let destination = folder.appendingPathComponent(storageURL.lastPathComponent)
        guard destination.standardizedFileURL != storageURL.standardizedFileURL else { return }
        guard !FileManager.default.fileExists(atPath: destination.path),
              !FileManager.default.fileExists(atPath: folder.appendingPathComponent(AppStoragePaths.workspaceFileName).path) else {
            throw NSError(domain: "Way2Offer", code: 1, userInfo: [NSLocalizedDescriptionKey:
                text("该目录已有学习数据，请选择其他目录以避免覆盖。", "This folder already contains learning data. Choose another folder to avoid overwriting it.")])
        }
        try repository.write(data, to: destination)
        lastSavedData = data
        lastDailyBackupDayKey = nil
        storageURL = destination
        preferences?.set(folder.path, forKey: Self.locationKey)
        publishWidgets(immediate: true)
    }

    func applyRemoteWorkspace(_ workspace: WorkspaceData) {
        guard canSave else { return }
        let original = data
        data = workspace
        let saved = withSuppressedSyncCallbacks { save() }
        if !saved { data = original }
    }

    @discardableResult
    func save() -> Bool {
        guard canSave else { return false }
        guard data != lastSavedData else { publishWidgets(); return true }
        do {
            let backupKey = WorkspaceData.dayKey(Date())
            if lastDailyBackupDayKey != backupKey,
               lastSavedData != nil || FileManager.default.fileExists(atPath: storageURL.path) {
                WorkspaceBackupManager.createDailyBackupIfNeeded(for: storageURL)
                lastDailyBackupDayKey = backupKey
            }
            try repository.write(data, to: storageURL)
            lastSavedData = data
            publishWidgets()
            if !suppressSyncCallbacks {
                onWorkspaceSaved?()
            }
            return true
        } catch {
            errorMessage = "\(text("保存失败", "Could not save")): \(error.localizedDescription)"
            return false
        }
    }

    func flushPendingWidgets() {
        widgetPublishTask?.cancel()
        widgetPublishTask = nil
        publishWidgets(immediate: true)
    }

    private func publishWidgets(immediate: Bool = false) {
        guard canSave, data != lastPublishedData else { return }
        if let lastSavedData, data != lastSavedData { return }
        if widgetPublisher is SystemWidgetPublisher, !immediate {
            guard SystemWidgetPublisher.isEnabled else {
                lastPublishedData = data
                return
            }
            widgetPublishTask?.cancel()
            widgetPublishTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled, let self else { return }
                guard self.canSave, self.data != self.lastPublishedData else { return }
                if let lastSaved = self.lastSavedData, self.data != lastSaved { return }
                guard let folder = WidgetWorkspace.containerURL() else { return }
                let snapshot = self.data
                guard let encoded = try? JSONEncoder().encode(WidgetGoalCatalog(workspace: snapshot)) else { return }
                self.lastPublishedData = snapshot
                SystemWidgetPublisher.writeAndReloadAsync(catalogData: encoded, folder: folder)
            }
            return
        }
        do {
            try widgetPublisher.publish(data)
            lastPublishedData = data
        }
        catch {
            errorMessage = "\(text("小组件同步失败", "Widget sync failed")): \(error.localizedDescription)"
        }
    }
}
