import Foundation

enum TaskWorkFocus: String, Hashable { case overview, allocate, mergeUnits }
enum Route: Hashable { case goals, workspace, category(UUID), interview, library, notes, settings }
enum PresentedSheet: Identifiable {
    case learningRecords(UUID?, Date, Date? = nil)
    case newGoal, editGoal(UUID), goalRecords(UUID), managePhases
    case newTask, editTask(UUID), mergeTasks(UUID, UUID), stopTask(UUID), taskNote(UUID), taskWork(UUID, focus: TaskWorkFocus = .overview), advanceTask(UUID), taskArchive, newCategory, renameCategory(UUID), leave, leaveOn(Date), supplementRecord(Date)
    var id: String {
        switch self {
        case .learningRecords(let id, let date, let day): "learning-records-\(id?.uuidString ?? "current")-\(WorkspaceData.dayKey(date))-\(day.map(WorkspaceData.dayKey) ?? "overview")"
        case .newGoal: "new-goal"
        case .editGoal(let id): "edit-goal-\(id)"
        case .goalRecords(let id): "goal-records-\(id)"
        case .managePhases: "manage-phases"
        case .newTask: "task"
        case .editTask(let id): "edit-task-\(id)"
        case .mergeTasks(let first, let second): "merge-tasks-\(first)-\(second)"
        case .stopTask(let id): "stop-task-\(id)"
        case .taskNote(let id): "task-note-\(id)"
        case .taskWork(let id, let focus): "task-work-\(id)-\(focus.rawValue)"
        case .advanceTask(let id): "advance-task-\(id)"
        case .taskArchive: "task-archive"
        case .newCategory: "category"
        case .renameCategory(let id): "rename-\(id)"
        case .leave: "leave"
        case .leaveOn(let date): "leave-\(WorkspaceData.dayKey(date))"
        case .supplementRecord(let date): "supplement-\(WorkspaceData.dayKey(date))"
        }
    }
}

extension PresentedSheet {
    func windowTitle(language: AppLanguage) -> String {
        switch self {
        case .learningRecords: language.text("学习记录", "Learning records")
        case .newGoal: language.text("新建目标", "New goal")
        case .editGoal: language.text("编辑目标", "Edit goal")
        case .goalRecords: language.text("目标日志", "Goal journal")
        case .managePhases: language.text("目标状态", "Goal phases")
        case .newTask: language.text("新建待办", "New task")
        case .editTask: language.text("编辑待办", "Edit task")
        case .mergeTasks: language.text("合并待办", "Merge tasks")
        case .stopTask: language.text("结束重复待办", "Stop recurring task")
        case .taskNote: language.text("学习备注", "Learning note")
        case .taskWork: language.text("累积工作量", "Accumulated work")
        case .advanceTask: language.text("延顺到明天", "Advance to tomorrow")
        case .taskArchive: language.text("任务归档", "Task archive")
        case .newCategory: language.text("新建集合", "New collection")
        case .renameCategory: language.text("重命名集合", "Rename collection")
        case .leave, .leaveOn: language.text("请假 / 休息", "Leave / Rest")
        case .supplementRecord: language.text("补记", "Backfill")
        }
    }
    var windowConfiguration: SubwindowConfiguration {
        switch self {
        case .learningRecords, .supplementRecord:
            SubwindowConfiguration(minWidth: 430, minHeight: 440, idealWidth: 480, idealHeight: 540)
        case .newGoal, .editGoal:
            SubwindowConfiguration(minWidth: 320, minHeight: 190, idealWidth: 380, idealHeight: 220)
        case .goalRecords:
            SubwindowConfiguration(minWidth: 420, minHeight: 380, idealWidth: 480, idealHeight: 520)
        case .managePhases:
            SubwindowConfiguration(minWidth: 420, minHeight: 360, idealWidth: 460, idealHeight: 460)
        case .newTask, .editTask:
            SubwindowConfiguration(minWidth: 520, minHeight: 500, idealWidth: 600, idealHeight: 560)
        case .mergeTasks:
            SubwindowConfiguration(minWidth: 560, minHeight: 560, idealWidth: 640, idealHeight: 650)
        case .stopTask:
            SubwindowConfiguration(minWidth: 320, minHeight: 220, idealWidth: 350, idealHeight: 270)
        case .advanceTask:
            SubwindowConfiguration(minWidth: 340, minHeight: 290, idealWidth: 370, idealHeight: 310)
        case .taskNote:
            SubwindowConfiguration(minWidth: 360, minHeight: 420, idealWidth: 390, idealHeight: 460)
        case .taskWork:
            SubwindowConfiguration(minWidth: 370, minHeight: 340, idealWidth: 420, idealHeight: 460)
        case .taskArchive:
            SubwindowConfiguration(minWidth: 400, minHeight: 320, idealWidth: 430, idealHeight: 420)
        case .newCategory, .renameCategory:
            SubwindowConfiguration(minWidth: 300, minHeight: 180, idealWidth: 340, idealHeight: 220)
        case .leave, .leaveOn:
            SubwindowConfiguration(minWidth: 370, minHeight: 340, idealWidth: 400, idealHeight: 480)
        }
    }
}

