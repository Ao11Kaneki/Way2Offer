import WidgetKit
import SwiftUI
import OSLog

struct WorkspaceEntry: TimelineEntry {
    let date: Date
    let workspace: WorkspaceData?
    var goalID: UUID? = nil
    var goalTitle: String? = nil
    var activePhaseName: String? = nil
    var phaseSummaries: [WidgetGoalPhaseSummary] = []
    var isCompletedGoal = false
    var elapsedDays: Int? = nil
    var destinationURL: URL? {
        WidgetDestination.workspace(goalID).url
    }
    var calendarURL: URL { WidgetDestination.calendar(goalID, date).url }
    var language: AppLanguage { workspace?.language ?? (Locale.current.language.languageCode?.identifier == "zh" ? .chinese : .english) }
    var tasks: [LearningTask] { isCompletedGoal ? [] : (workspace?.orderedWidgetTasks(on: date) ?? []) }
    var progress: Double {
        let required = tasks.filter { workspace?.isTaskRequiredInCurrentPhase($0) ?? $0.isRequired }
        return required.isEmpty ? 0 : required.reduce(0) { $0 + $1.progress } / Double(required.count)
    }
    static func preview(at date: Date, taskCount: Int = 2) -> WorkspaceEntry {
        var workspace = WorkspaceData()
        workspace.language = Locale.current.language.languageCode?.identifier == "zh" ? .chinese : .english
        workspace.currentDay = Calendar.current.startOfDay(for: date)
        let samples = [
            LearningTask(title: workspace.language.text("算法练习", "Algorithms"), unit: .count, target: 3, goalTarget: 5, completed: 1),
            LearningTask(title: workspace.language.text("学习 SwiftUI", "Learn SwiftUI"), unit: .minutes, target: 30, goalTarget: 40, completed: 15),
            LearningTask(title: workspace.language.text("项目、八股学习与背诵", "Project and interview review"), unit: .count, target: 2),
            LearningTask(title: workspace.language.text("项目十天学习文档", "Ten-day project study guide"), unit: .count, target: 3),
            LearningTask(title: workspace.language.text("项目七天学习文档", "Seven-day project study guide"), unit: .count, target: 3),
            LearningTask(title: workspace.language.text("阅读笔记", "Reading notes"), unit: .count, target: 1)
        ]
        workspace.tasks = Array(samples.prefix(taskCount))
        let previewPhases = [
            WidgetGoalPhaseSummary(id: UUID(), name: workspace.language.text("学习中", "Studying"),
                                   note: workspace.language.text("备战日常实习", "Internship prep"),
                                   studiedDaysBeforeCurrentDay: 28, studiedOnSnapshotDay: true,
                                   snapshotDayKey: WorkspaceData.dayKey(date), isActive: true, isEnded: false),
            WidgetGoalPhaseSummary(id: UUID(), name: workspace.language.text("实习中", "Internship"),
                                   note: nil, studiedDaysBeforeCurrentDay: 14, studiedOnSnapshotDay: false,
                                   snapshotDayKey: WorkspaceData.dayKey(date), isActive: false, isEnded: false)
        ]
        return WorkspaceEntry(date: date, workspace: workspace, goalID: UUID(),
                              goalTitle: workspace.language.text("后端 / Agent 开发", "Backend / Agent"),
                              activePhaseName: previewPhases.first?.name,
                              phaseSummaries: previewPhases,
                              elapsedDays: 42)
    }
}

struct WorkspaceProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WorkspaceEntry { .preview(at: Date()) }
    func snapshot(for configuration: GoalWidgetConfiguration, in context: Context) async -> WorkspaceEntry {
        if context.isPreview { return .preview(at: Date()) }
        return entry(at: Date(), goal: load(configuration), fallbackTitle: configuration.goal?.title)
    }
    func timeline(for configuration: GoalWidgetConfiguration, in context: Context) async -> Timeline<WorkspaceEntry> {
        let now = Date()
        let goal = load(configuration)
        var entries = [entry(at: now, goal: goal, fallbackTitle: configuration.goal?.title)]
        let today = Calendar.current.startOfDay(for: now)
        for offset in 1...3 {
            if let next = Calendar.current.date(byAdding: .day, value: offset, to: today) {
                entries.append(entry(at: next.addingTimeInterval(1), goal: goal, fallbackTitle: configuration.goal?.title))
            }
        }
        return Timeline(entries: goal == nil ? [entries[0]] : entries,
                        policy: goal == nil ? .after(now.addingTimeInterval(900)) : .atEnd)
    }
    private func load(_ configuration: GoalWidgetConfiguration) -> WidgetGoalSnapshot? {
        guard let folder = WidgetWorkspace.containerURL() else { return nil }
        do {
            let catalog = try WidgetGoalCatalog.load(from: folder)
            if let selection = configuration.goal {
                guard let id = UUID(uuidString: selection.id) else { return nil }
                return catalog.goal(id: id)
            }
            return catalog.goal(id: nil)
        } catch {
            Logger(subsystem: "app.way2offer.mac.widgets", category: "Snapshot")
                .error("Goal snapshot read failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
    private func entry(at date: Date, goal: WidgetGoalSnapshot?, fallbackTitle: String?) -> WorkspaceEntry {
        var workspace: WorkspaceData?
        if let goal {
            if let folder = WidgetWorkspace.containerURL(),
               let actions = try? WidgetActionQueue.pending(in: folder),
               !actions.isEmpty {
                workspace = WidgetActionQueue.projectWithRollover(actions, onto: goal, at: date)
            } else {
                workspace = goal.projected(at: date)
            }
        }
        return WorkspaceEntry(date: date, workspace: workspace, goalID: goal?.id,
                       goalTitle: goal?.title ?? fallbackTitle,
                       activePhaseName: goal?.activePhaseName,
                       phaseSummaries: goal?.phaseSummaries ?? [],
                       isCompletedGoal: goal?.completedAt != nil,
                       elapsedDays: goal?.elapsedDays(at: date))
    }
}
