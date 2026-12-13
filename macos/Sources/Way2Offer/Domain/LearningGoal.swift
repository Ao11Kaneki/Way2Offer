import Foundation

enum GoalRecordKind: String, Codable { case created, note, finished, phaseChanged, phaseEnded }

struct GoalRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var kind: GoalRecordKind
    var content: String
}

struct LearningGoal: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var createdAt: Date
    var completedAt: Date?
    var records: [GoalRecord] = []
    // The selected goal lives in WorkspaceData's existing working fields.
    // Only inactive goals own a payload, so histories are never duplicated.
    var workspace: GoalWorkspace?
    var isComplete: Bool { completedAt != nil }
}

/// Goal-owned learning data. Language and storage preferences remain global.
struct GoalWorkspace: Codable, Equatable {
    var categories: [TaskCategory]
    var tasks: [LearningTask]
    var leaves: [LeaveRecord]
    var history: [String: DayStatus]
    var currentDay: Date
    var taskLifecycleRecords: [TaskLifecycleRecord]?
    var taskNotes: [TaskNote]?
    var dayRecords: [String: DayLearningRecord]?
    var taskWorkConversions: [TaskWorkConversion]?
    var taskOptionAllocations: [TaskOptionAllocation]?
    var restDays: [String]?
    var restPromptDismissedDay: String?
    var goalPhases: [GoalPhase]?
    var activePhaseID: UUID?

    init(_ data: WorkspaceData) {
        categories = data.categories; tasks = data.tasks; leaves = data.leaves
        history = data.history; currentDay = data.currentDay
        taskLifecycleRecords = data.taskLifecycleRecords
        taskNotes = data.taskNotes; dayRecords = data.dayRecords
        taskWorkConversions = data.taskWorkConversions
        taskOptionAllocations = data.taskOptionAllocations
        restDays = data.restDays
        restPromptDismissedDay = data.restPromptDismissedDay
        goalPhases = data.goalPhases
        activePhaseID = data.activePhaseID
    }

    func apply(to data: inout WorkspaceData) {
        data.categories = categories; data.tasks = tasks; data.leaves = leaves
        data.history = history; data.currentDay = currentDay
        data.taskLifecycleRecords = taskLifecycleRecords
        data.taskNotes = taskNotes; data.dayRecords = dayRecords
        data.taskWorkConversions = taskWorkConversions
        data.taskOptionAllocations = taskOptionAllocations
        data.restDays = restDays
        data.restPromptDismissedDay = restPromptDismissedDay
        data.goalPhases = goalPhases
        data.activePhaseID = activePhaseID
        data.studyDaysBeforeCurrentDay = nil
    }

    func workspace(language: AppLanguage) -> WorkspaceData {
        var data = WorkspaceData()
        data.language = language
        apply(to: &data)
        return data
    }
}

extension WorkspaceData {
    var selectedGoal: LearningGoal? { goals?.first { $0.id == selectedGoalID } }

    var learningPeriod: (start: Date, days: Int) {
        learningPeriod(createdAt: selectedGoal?.createdAt)
    }

    func learningPeriod(createdAt: Date?) -> (start: Date, days: Int) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: currentDay)
        var start = min(today, calendar.startOfDay(for: createdAt ?? today))

        // A migrated goal can have learning data from before it was created.
        if let firstTask = tasks.map(\.createdAt).min() {
            start = min(start, calendar.startOfDay(for: firstTask))
        }
        if let firstRecord = dayRecords?.values.map(\.date).min() {
            start = min(start, calendar.startOfDay(for: firstRecord))
        }
        if let firstStatus = history.keys.min(), firstStatus < Self.dayKey(start) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"
            if let date = formatter.date(from: firstStatus), Self.dayKey(date) == firstStatus {
                start = date
            }
        }

        return (start, (calendar.dateComponents([.day], from: start, to: today).day ?? 0) + 1)
    }

    /// Existing tasks, notes and dated snapshots stay in place during migration.
    @discardableResult
    mutating func adoptLegacyGoal(now: Date) -> Bool {
        guard goals == nil else { return false }
        let goal = LearningGoal(title: language.text("我的学习", "My learning"), createdAt: now,
                                records: [GoalRecord(date: now, kind: .created, content: "")])
        goals = [goal]; selectedGoalID = goal.id
        return true
    }

    func workspace(for goalID: UUID) -> WorkspaceData? {
        guard let goal = goals?.first(where: { $0.id == goalID }) else { return nil }
        return goal.id == selectedGoalID ? self : goal.workspace?.workspace(language: language)
    }

    /// Move the active payload instead of copying it into every goal snapshot.
    mutating func selectGoal(_ id: UUID?, now: Date) {
        if let previous = goals?.firstIndex(where: { $0.id == selectedGoalID }) {
            let outgoing = GoalWorkspace(self)
            goals?[previous].workspace = outgoing
        }
        var incoming = WorkspaceData()
        incoming.currentDay = Calendar.current.startOfDay(for: now)
        if let index = goals?.firstIndex(where: { $0.id == id }), let payload = goals?[index].workspace {
            incoming = payload.workspace(language: language)
            incoming.restoreStoppedLearningHistory()
            incoming.advanceDay(to: now)
            goals?[index].workspace = nil
        }
        GoalWorkspace(incoming).apply(to: &self)
        selectedGoalID = id
    }
}
