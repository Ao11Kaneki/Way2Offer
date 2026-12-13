import Foundation

enum DayStatus: String, Codable {
    case complete, missed, leave, rest, neutral
    case excellent = "extra" // Preserve the saved history format.
    func label(language: AppLanguage) -> String {
        switch self {
        case .complete: language.text("达标", "Complete")
        case .missed: language.text("未达标", "Missed")
        case .excellent: language.text("优秀", "Excellent")
        case .leave: language.text("请假", "On leave")
        case .rest: language.text("休息", "Rest")
        case .neutral: language.text("暂无记录", "No record")
        }
    }
}

struct WorkspaceData: Codable, Equatable {
    var version = 2
    var language: AppLanguage = .chinese
    var categories: [TaskCategory] = []
    var tasks: [LearningTask] = []
    var leaves: [LeaveRecord] = []
    var history: [String: DayStatus] = [:]
    var currentDay = Calendar.current.startOfDay(for: Date())
    var taskLifecycleRecords: [TaskLifecycleRecord]?
    var taskNotes: [TaskNote]?
    var dayRecords: [String: DayLearningRecord]?
    var taskWorkConversions: [TaskWorkConversion]?
    var taskOptionAllocations: [TaskOptionAllocation]?
    // Only lightweight widget snapshots use this aggregate; the app derives
    // its count from the original daily records, including backfilled changes.
    var studyDaysBeforeCurrentDay: Int?
    var goals: [LearningGoal]?
    var selectedGoalID: UUID?
    var restDays: [String]?
    var restPromptDismissedDay: String?
    var goalPhases: [GoalPhase]?
    var activePhaseID: UUID?
}

