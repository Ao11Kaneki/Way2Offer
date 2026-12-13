import AppIntents
import WidgetKit

struct CompleteWidgetTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete task / 完成待办"
    static var isDiscoverable: Bool { false }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Goal / 目标") var goalID: String
    @Parameter(title: "Task / 待办") var taskID: String
    @Parameter(title: "Day / 日期") var day: String
    @Parameter(title: "Completed / 已完成", default: true) var completed: Bool

    init() {}
    init(goalID: UUID, taskID: UUID, date: Date, completed: Bool = true) {
        self.goalID = goalID.uuidString
        self.taskID = taskID.uuidString
        self.day = WorkspaceData.dayKey(date)
        self.completed = completed
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        defer {
            WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferTasks")
            WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferCalendar")
        }
        guard let goal = UUID(uuidString: goalID), let task = UUID(uuidString: taskID) else {
            throw WidgetTaskIntentError.unavailable
        }
        #if WAY2OFFER_WIDGET_EXTENSION
        guard let folder = WidgetWorkspace.containerURL(),
              try WidgetActionQueue.enqueue(.setCompletion(completed), goalID: goal,
                                            taskID: task, day: day, in: folder) else {
            throw WidgetTaskIntentError.unavailable
        }
        #else
        guard AppWorkspace.store.applyWidgetTaskAction(.setCompletion(completed), goalID: goal, taskID: task, day: day) else {
            throw WidgetTaskIntentError.unavailable
        }
        #endif
        return .result()
    }
}

struct IncrementWidgetTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add progress / 增加完成量"
    static var isDiscoverable: Bool { false }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Goal / 目标") var goalID: String
    @Parameter(title: "Task / 待办") var taskID: String
    @Parameter(title: "Day / 日期") var day: String

    init() {}
    init(goalID: UUID, taskID: UUID, date: Date) {
        self.goalID = goalID.uuidString
        self.taskID = taskID.uuidString
        self.day = WorkspaceData.dayKey(date)
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        defer {
            WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferTasks")
            WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferCalendar")
        }
        guard let goal = UUID(uuidString: goalID), let task = UUID(uuidString: taskID) else {
            throw WidgetTaskIntentError.unavailable
        }
        #if WAY2OFFER_WIDGET_EXTENSION
        guard let folder = WidgetWorkspace.containerURL(),
              try WidgetActionQueue.enqueue(.increment, goalID: goal,
                                            taskID: task, day: day, in: folder) else {
            throw WidgetTaskIntentError.unavailable
        }
        #else
        guard AppWorkspace.store.applyWidgetTaskAction(.increment, goalID: goal, taskID: task, day: day) else {
            throw WidgetTaskIntentError.unavailable
        }
        #endif
        return .result()
    }
}

private enum WidgetTaskIntentError: LocalizedError {
    case unavailable
    var errorDescription: String? {
        Locale.current.language.languageCode?.identifier == "zh"
            ? "待办已变更或无法保存，请打开 Way2Offer 查看。"
            : "The task has changed or could not be saved. Open Way2Offer to review it."
    }
}
