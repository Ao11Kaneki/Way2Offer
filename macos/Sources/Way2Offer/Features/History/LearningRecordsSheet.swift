import SwiftUI

/// One records window for app entry points and widget links. Calendar, period
/// statistics, daily detail and backfill share the same goal and navigation.
struct LearningRecordsSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    let goalID: UUID?
    @State private var anchor: Date
    @State private var selectedDay: Date?
    @State private var section: RecordsSection = .calendar
    @State private var backfillDate: Date?
    @State private var leaveDate: Date?
    private enum RecordsSection { case calendar, statistics }
    private var goal: LearningGoal? { store.goals.first { $0.id == goalID } }
    private var workspace: WorkspaceData? { goalID.flatMap { store.data.workspace(for: $0) } }
    private var canEdit: Bool { goal?.isComplete == false && goalID == store.activeGoal?.id }

    init(goalID: UUID?, date: Date = Date(), selectedDay: Date? = nil) {
        self.goalID = goalID
        _anchor = State(initialValue: date)
        _selectedDay = State(initialValue: selectedDay)
    }

    var body: some View {
        Group {
            if let leaveDate, canEdit {
                LeaveSheet(start: leaveDate) { day in
                    anchor = day; selectedDay = day; self.leaveDate = nil
                }
                .environment(\.dismissSubwindow, { self.leaveDate = nil })
            } else if let backfillDate, canEdit {
                SupplementRecordSheet(date: backfillDate) { day in
                    anchor = day; selectedDay = day; self.backfillDate = nil
                }
                .environment(\.dismissSubwindow, { self.backfillDate = nil })
            } else {
                records
            }
        }
    }

    private var records: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                if selectedDay != nil {
                    Button { selectedDay = nil } label: {
                        Image(systemName: "chevron.left").frame(width: 18, height: 24)
                    }.buttonStyle(DQIconButtonStyle())
                        .accessibilityLabel(store.text("返回学习记录", "Back to learning records"))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedDay == nil ? store.text("学习记录", "Learning records") : store.text("每日明细", "Day details"))
                        .font(.system(size: 20, weight: .semibold)).tracking(-0.4)
                    if let goal { Text(goal.title).font(.system(size: 12)).foregroundStyle(DQStyle.secondary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                if selectedDay == nil, canEdit {
                    Button { backfillDate = QuotaStore.yesterday() } label: {
                        Label(store.text("补记", "Backfill"), systemImage: "calendar.badge.clock")
                    }.buttonStyle(DQButtonStyle())
                }
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            if let workspace {
                if let selectedDay {
                    DayLearningRecordsView(date: selectedDay, workspace: canEdit ? nil : workspace,
                                           onBackfill: canEdit ? { backfillDate = $0 } : nil,
                                           onLeave: canEdit ? { leaveDate = $0 } : nil)
                } else {
                    DQSegmented(selection: $section, options: [(RecordsSection.calendar, store.text("日历", "Calendar")),
                                                               (RecordsSection.statistics, store.text("统计", "Statistics"))], fill: true)
                        .accessibilityLabel(store.text("视图", "View"))
                    switch section {
                    case .calendar:
                        ScrollView {
                            CalendarView(month: anchor, selected: anchor, goalID: goalID,
                                         onMonthChange: { anchor = $0 }) { day in
                                anchor = day; selectedDay = day
                            }
                        }
                    case .statistics:
                        LearningStatisticsView(workspace: workspace, anchor: $anchor) { selectedDay = $0 }
                    }
                }
            } else {
                Text(store.text("此目标已不可用", "This goal is no longer available"))
                    .font(.system(size: 13)).foregroundStyle(DQStyle.secondary)
            }
        }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
