import SwiftUI
import WidgetKit

@main
struct Way2OfferWidgets: WidgetBundle {
    var body: some Widget {
        DailyTasksWidget()
        LearningCalendarWidget()
        InterviewWidget()
    }
}

struct DailyTasksWidget: Widget {
    let kind = "Way2OfferTasks"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: GoalWidgetConfiguration.self, provider: WorkspaceProvider()) { entry in
            DailyTasksWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.destinationURL)
        }
        .configurationDisplayName("Daily tasks / 每日任务")
        .description("Your daily tasks and progress. / 每日待办与完成进度。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct LearningCalendarWidget: Widget {
    let kind = "Way2OfferCalendar"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: GoalWidgetConfiguration.self, provider: WorkspaceProvider()) { entry in
            LearningCalendarWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.calendarURL)
        }
        .configurationDisplayName("Learning calendar / 学习月历")
        .description("Your learning month, one day per cell. / 一天一格的学习记录。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

#if DEBUG
#Preview("Tasks · Small", as: .systemSmall) { DailyTasksWidget() } timeline: {
    WorkspaceEntry.preview(at: Date())
}
#Preview("Tasks · Medium", as: .systemMedium) { DailyTasksWidget() } timeline: {
    WorkspaceEntry.preview(at: Date())
    WorkspaceEntry.preview(at: Date(), taskCount: 3)
    WorkspaceEntry.preview(at: Date(), taskCount: 4)
    WorkspaceEntry.preview(at: Date(), taskCount: 5)
    WorkspaceEntry.preview(at: Date(), taskCount: 6)
}
#Preview("Tasks · Large", as: .systemLarge) { DailyTasksWidget() } timeline: {
    WorkspaceEntry.preview(at: Date())
}
#Preview("Calendar · Small", as: .systemSmall) { LearningCalendarWidget() } timeline: {
    WorkspaceEntry.preview(at: Date())
}
#Preview("Calendar · Medium", as: .systemMedium) { LearningCalendarWidget() } timeline: {
    WorkspaceEntry.preview(at: Date())
}
#Preview("Calendar · Large", as: .systemLarge) { LearningCalendarWidget() } timeline: {
    WorkspaceEntry.preview(at: Date())
}
#Preview("Interview · Small", as: .systemSmall) { InterviewWidget() } timeline: {
    InterviewWidgetEntryPreview.make()
}
#Preview("Interview · Medium", as: .systemMedium) { InterviewWidget() } timeline: {
    InterviewWidgetEntryPreview.make()
}
#Preview("Interview · Large", as: .systemLarge) { InterviewWidget() } timeline: {
    InterviewWidgetEntryPreview.make()
}
#endif
