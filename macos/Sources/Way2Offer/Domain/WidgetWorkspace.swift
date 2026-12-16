import Foundation
#if os(macOS)
import Darwin
#endif

/// Read-only snapshot shared with WidgetKit. The user's chosen workspace path
/// stays private to the app; the extension never needs access to that folder.
struct WidgetWorkspace {
    static func displaySnapshot(_ workspace: WorkspaceData) -> WorkspaceData {
        var snapshot = workspace
        snapshot.goals = nil
        snapshot.selectedGoalID = nil
        snapshot.studyDaysBeforeCurrentDay = workspace.pastStudyDayCount
        snapshot.dayRecords = nil
        // Only today's retired rows are needed for the calendar status. They
        // never enter the task list or generate future quotas in the provider.
        let activeIDs = Set(workspace.tasks.filter { $0.isActionable(on: workspace.currentDay) }.map(\.id))
        var today = workspace.currentLearningRecord()
        today.tasks.removeAll { activeIDs.contains($0.id) }
        if !today.tasks.isEmpty { snapshot.dayRecords = [WorkspaceData.dayKey(workspace.currentDay): today] }
        snapshot.taskNotes = nil
        snapshot.taskLifecycleRecords = nil
        snapshot.taskWorkConversions = nil
        snapshot.taskOptionAllocations = nil
        snapshot.categories = []
        snapshot.tasks.removeAll { !$0.isLearningActive }
        let month = Calendar.current.dateInterval(of: .month, for: workspace.currentDay)!.start
        let firstKey = WorkspaceData.dayKey(month)
        snapshot.history = workspace.history.filter { $0.key >= firstKey }
        snapshot.leaves.removeAll {
            let end = Calendar.current.date(byAdding: .day, value: $0.days, to: $0.start)!
            return end <= month
        }
        let monthRest = workspace.restDays?.filter { $0 >= firstKey }
        snapshot.restDays = monthRest?.isEmpty == false ? monthRest : nil
        snapshot.restPromptDismissedDay = nil
        return snapshot
    }
    static let legacyFileName = "WidgetWorkspace.json"
    static let actionsFileName = "WidgetActions.json"
    static var configuredGroup: String? {
        let raw = Bundle.main.object(forInfoDictionaryKey: "Way2OfferAppGroup") as? String
        guard let group = raw, !group.hasPrefix("."), !group.contains("$("), !group.isEmpty else { return nil }
        return group
    }
    static func containerURL() -> URL? {
        if let group = configuredGroup,
           let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return groupURL
        }
        let storageMode = Bundle.main.object(forInfoDictionaryKey: "Way2OfferWidgetStorage") as? String
        guard storageMode == "local" || configuredGroup != nil else { return nil }
        #if os(macOS)
        // NSHomeDirectory points inside the extension's sandbox. The account
        // directory and a narrow entitlement locate the snapshot and action queue.
        guard let account = getpwuid(getuid()), let home = account.pointee.pw_dir else { return nil }
        return URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent(AppStoragePaths.widgetFallbackSubpath, isDirectory: true)
        #else
        return nil
        #endif
    }
    static func removeLegacySnapshot(in folder: URL) {
        let legacy = folder.appendingPathComponent(legacyFileName)
        if FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.removeItem(at: legacy)
        }
    }
}

struct WidgetPendingTaskAction: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var goalID: UUID
    var taskID: UUID
    var day: String
    var completed: Int
    var opID: String?
    var kind: String?
    var delta: Int?
    var targetCompleted: Bool?
}

enum WidgetActionQueue {
    private static let lockFileName = "WidgetActions.lock"

    static func pending(in folder: URL) throws -> [WidgetPendingTaskAction] {
        try withLock(in: folder) { try readUnlocked(in: folder) }
    }

    static func enqueue(_ action: TaskProgressAction, goalID: UUID, taskID: UUID, day: String,
                       in folder: URL) throws -> Bool {
        try withLock(in: folder) {
            let calendar = Calendar.current
            let parser = DateFormatter()
            parser.calendar = calendar
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = calendar.timeZone
            parser.dateFormat = "yyyy-MM-dd"
            guard let date = parser.date(from: day), WorkspaceData.dayKey(date) == day,
                  let catalog = try? WidgetGoalCatalog.load(from: folder),
                  let goal = catalog.goal(id: goalID), goal.completedAt == nil else { return false }
            var workspace = goal.projected(at: date)
            guard let taskIndex = workspace.tasks.firstIndex(where: { $0.id == taskID && $0.isActionable(on: date) }) else { return false }

            for pending in try readUnlocked(in: folder) where pending.goalID == goalID && pending.taskID == taskID && pending.day == day {
                workspace.tasks[taskIndex].completed = pending.completed
            }
            let task = workspace.tasks[taskIndex]
            let completed = action.amount(for: task)
            guard completed != task.completed else { return true }
            let opID = "widget-\(UUID().uuidString.lowercased())"
            let kind: String
            var delta: Int?
            var targetCompleted: Bool?
            switch action {
            case .increment:
                kind = "task.progress.add"
                delta = task.unit.incrementStep
            case .setCompletion(let done):
                kind = "task.complete.set"
                targetCompleted = done
            }
            var actions = try readUnlocked(in: folder)
            actions.append(WidgetPendingTaskAction(
                goalID: goalID, taskID: taskID, day: day, completed: completed,
                opID: opID, kind: kind, delta: delta, targetCompleted: targetCompleted
            ))
            try writeUnlocked(actions, to: folder)
            return true
        }
    }

    static func project(_ actions: [WidgetPendingTaskAction], onto workspace: inout WorkspaceData,
                        goalID: UUID, day: String) {
        guard day == WorkspaceData.dayKey(workspace.currentDay) else { return }
        for action in actions where action.goalID == goalID && action.day == day {
            guard let index = workspace.tasks.firstIndex(where: { $0.id == action.taskID && $0.isActionable(on: workspace.currentDay) }) else { continue }
            workspace.tasks[index].applyCompleted(action.completed)
            workspace.tasks[index].reconcilePendingAdvance(on: workspace.currentDay)
        }
    }

    static func projectWithRollover(_ actions: [WidgetPendingTaskAction], onto goal: WidgetGoalSnapshot, at date: Date) -> WorkspaceData {
        var workspace = goal.workspace
        let goalActions = actions.filter { $0.goalID == goal.id }
        let targetKey = WorkspaceData.dayKey(date)
        let pendingDays = Set(goalActions.map(\.day)).sorted()
        let parser = DateFormatter()
        parser.calendar = WorkspaceData.gregorianCalendar
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = Calendar.current.timeZone
        parser.dateFormat = "yyyy-MM-dd"
        for day in pendingDays where day <= targetKey {
            guard let actionDate = parser.date(from: day) else { continue }
            if goal.completedAt == nil {
                workspace.advanceDay(to: actionDate, recordDetails: false)
            }
            project(goalActions, onto: &workspace, goalID: goal.id, day: day)
        }
        if goal.completedAt == nil {
            workspace.advanceDay(to: date, recordDetails: false)
        }
        return workspace
    }

    static func clearTask(goalID: UUID, taskID: UUID, day: String, in folder: URL) {
        _ = try? withLock(in: folder) {
            let actions = try readUnlocked(in: folder)
            let remaining = actions.filter { !($0.goalID == goalID && $0.taskID == taskID && $0.day == day) }
            if remaining.count != actions.count {
                try writeUnlocked(remaining, to: folder)
            }
        }
    }

    @discardableResult
    static func consume(in folder: URL, apply: ([WidgetPendingTaskAction]) -> Bool) throws -> Bool {
        try withLock(in: folder) {
            let actions = try readUnlocked(in: folder)
            guard !actions.isEmpty else { return true }
            guard apply(actions) else { return false }
            try writeUnlocked([], to: folder)
            return true
        }
    }

    private static func readUnlocked(in folder: URL) throws -> [WidgetPendingTaskAction] {
        let url = folder.appendingPathComponent(WidgetWorkspace.actionsFileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([WidgetPendingTaskAction].self, from: Data(contentsOf: url))
    }

    private static func writeUnlocked(_ actions: [WidgetPendingTaskAction], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(actions).write(to: folder.appendingPathComponent(WidgetWorkspace.actionsFileName), options: .atomic)
    }

    private static func withLock<T>(in folder: URL, _ body: () throws -> T) throws -> T {
        #if os(macOS)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.appendingPathComponent(lockFileName).path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
        #else
        return try body()
        #endif
    }
}
