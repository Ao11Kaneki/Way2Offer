import Foundation

/// One atomic index gives every widget instance its own goal without copying
/// full learning journals or depending on the app's current selection.
struct WidgetGoalSnapshot: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var completedAt: Date?
    var learningStartDay: Date? = nil
    var activePhaseName: String? = nil
    var workspace: WorkspaceData

    func tasks(on date: Date) -> [LearningTask] {
        completedAt == nil ? projected(at: date).orderedWidgetTasks(on: date) : []
    }

    func projected(at date: Date) -> WorkspaceData {
        var result = workspace
        if completedAt == nil { result.advanceDay(to: date, recordDetails: false) }
        return result
    }

    func elapsedDays(at date: Date) -> Int? {
        guard let learningStartDay else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: learningStartDay)
        let reference = calendar.startOfDay(for: completedAt ?? date)
        return max(1, (calendar.dateComponents([.day], from: start, to: reference).day ?? 0) + 1)
    }
}

struct WidgetGoalCatalog: Codable, Equatable {
    var version = 1
    var defaultGoalID: UUID?
    var goals: [WidgetGoalSnapshot]
    static let fileName = "WidgetGoals.json"

    init(workspace: WorkspaceData, now: Date = Date()) {
        defaultGoalID = workspace.selectedGoalID
        goals = (workspace.goals ?? []).compactMap { goal in
            guard let data = workspace.workspace(for: goal.id) else { return nil }
            let startDay = data.learningPeriod(createdAt: goal.createdAt).start
            var snapshot = WidgetWorkspace.displaySnapshot(data)
            if goal.completedAt == nil { snapshot.advanceDay(to: now, recordDetails: false) }
            return WidgetGoalSnapshot(id: goal.id, title: goal.title, completedAt: goal.completedAt,
                                      learningStartDay: startDay,
                                      activePhaseName: data.activePhase?.name,
                                      workspace: WidgetWorkspace.displaySnapshot(snapshot))
        }
    }

    func goal(id: UUID?) -> WidgetGoalSnapshot? {
        // An explicitly selected but deleted goal must never show another goal.
        if let id { return goals.first { $0.id == id } }
        return goals.first { $0.id == defaultGoalID } ?? goals.first
    }

    static func load(from folder: URL) throws -> WidgetGoalCatalog {
        let data = try Data(contentsOf: folder.appendingPathComponent(fileName))
        let result = try JSONDecoder().decode(Self.self, from: data)
        guard result.version == 1 else { throw CocoaError(.fileReadUnknown) }
        return result
    }

    func write(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

extension WorkspaceData {
    /// Filtering preserves the task array's manual order, regardless of progress.
    func orderedWidgetTasks(on date: Date) -> [LearningTask] {
        tasks.filter { $0.isActionable(on: date) && isTaskActiveInCurrentPhase($0) }
    }
}
