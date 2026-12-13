import Foundation

struct WidgetGoalPhaseSummary: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var note: String? = nil
    var studiedDaysBeforeCurrentDay: Int
    var studiedOnSnapshotDay: Bool = false
    var snapshotDayKey: String = ""
    var isActive: Bool
    var isEnded: Bool

    var trimmedNote: String? {
        guard let raw = note?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    func studiedDays(in workspace: WorkspaceData?) -> Int {
        guard let workspace else {
            return studiedDaysBeforeCurrentDay + (studiedOnSnapshotDay ? 1 : 0)
        }
        let currentKey = WorkspaceData.dayKey(workspace.currentDay)
        let todayBonus = workspace.hasStudiedToday(for: id) ? 1 : 0
        if !snapshotDayKey.isEmpty && currentKey > snapshotDayKey {
            return studiedDaysBeforeCurrentDay + (studiedOnSnapshotDay ? 1 : 0) + todayBonus
        }
        return studiedDaysBeforeCurrentDay + todayBonus
    }
}

/// One atomic index gives every widget instance its own goal without copying
/// full learning journals or depending on the app's current selection.
struct WidgetGoalSnapshot: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var completedAt: Date?
    var learningStartDay: Date? = nil
    var activePhaseName: String? = nil
    var phaseSummaries: [WidgetGoalPhaseSummary]? = nil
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
            guard var data = workspace.workspace(for: goal.id) else { return nil }
            let startDay = data.learningPeriod(createdAt: goal.createdAt).start
            if goal.completedAt == nil { data.advanceDay(to: now, recordDetails: true) }
            let dayKey = WorkspaceData.dayKey(data.currentDay)
            let activeID = data.activePhase?.id
            let orderedPhases = data.phases.sorted { lhs, rhs in
                let lRank = lhs.id == activeID ? 0 : (lhs.isEnded ? 2 : 1)
                let rRank = rhs.id == activeID ? 0 : (rhs.isEnded ? 2 : 1)
                return lRank < rRank
            }
            let summaries = orderedPhases.map { phase in
                WidgetGoalPhaseSummary(
                    id: phase.id,
                    name: phase.name,
                    note: phase.trimmedNote,
                    studiedDaysBeforeCurrentDay: data.studiedDayCountBeforeCurrentDay(for: phase.id),
                    studiedOnSnapshotDay: data.hasStudiedToday(for: phase.id),
                    snapshotDayKey: dayKey,
                    isActive: phase.id == activeID,
                    isEnded: phase.isEnded
                )
            }
            let snapshot = WidgetWorkspace.displaySnapshot(data)
            return WidgetGoalSnapshot(id: goal.id, title: goal.title, completedAt: goal.completedAt,
                                      learningStartDay: startDay,
                                      activePhaseName: data.activePhase?.name,
                                      phaseSummaries: summaries.isEmpty ? nil : summaries,
                                      workspace: snapshot)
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
