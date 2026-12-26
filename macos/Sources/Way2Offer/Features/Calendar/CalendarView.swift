import SwiftUI

/// An embedded month card; its selection is independent of today's task list.
struct CalendarView: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var month = Date()
    @State private var selected = Date()
    @State private var leaveRecordsExpanded = true
    private let onSelect: ((Date) -> Void)?
    private let goalID: UUID?
    private let onMonthChange: ((Date) -> Void)?
    private var workspace: WorkspaceData { goalID.flatMap { store.data.workspace(for: $0) } ?? store.data }
    private var calendar: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }
    private var firstDay: Date { calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month }
    private var days: [Date] {
        (calendar.range(of: .day, in: .month, for: month) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: firstDay)
        }
    }
    private var offset: Int { (calendar.component(.weekday, from: firstDay) + 5) % 7 }

    init(month: Date = Date(), selected: Date = Date(), goalID: UUID? = nil, onMonthChange: ((Date) -> Void)? = nil, onSelect: ((Date) -> Void)? = nil) {
        self.onSelect = onSelect
        self.goalID = goalID
        self.onMonthChange = onMonthChange
        _month = State(initialValue: month)
        _selected = State(initialValue: selected)
    }

    var body: some View {
        let today = store.data.currentDay
        VStack(alignment: .leading, spacing: 10) {
            DQPager(title: month.formatted(.dateTime.year().month(.wide).locale(store.language.locale)),
                    currentTitle: store.text("本月", "This month"),
                    isCurrent: calendar.isDate(month, equalTo: today, toGranularity: .month),
                    previousHelp: store.text("上月", "Previous month"), nextHelp: store.text("下月", "Next month"),
                    onPrevious: { shift(-1) }, onNext: { shift(1) }, onCurrent: { month = today; selected = today })
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    Text(store.language == .chinese ? ["一", "二", "三", "四", "五", "六", "日"][index] : ["M", "T", "W", "T", "F", "S", "S"][index])
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(DQStyle.secondary).frame(height: 16)
                }
                ForEach(0..<offset, id: \.self) { _ in Color.clear.frame(height: 30) }
                ForEach(days, id: \.self) { date in
                    let status = (goalID == nil || goalID == store.activeGoal?.id) ? store.cachedStatus(on: date) : workspace.status(on: date)
                    let weekday = calendar.component(.weekday, from: date)
                    let isWeekend = weekday == 1 || weekday == 7
                    let label = CalendarCell.label(status, on: date, today: today, language: store.language)
                    CalendarCell(date: date, status: status, selected: calendar.isDate(date, inSameDayAs: selected), today: today, isWeekend: isWeekend) {
                        selected = date
                        if let onSelect { onSelect(date) } else { store.showLearningRecords(goalID: goalID, date: date, selectedDay: date) }
                    }
                    .accessibilityLabel("\(date.formatted(.dateTime.year().month().day().locale(store.language.locale))), \(label)")
                    .help(label)
                }
            }
            StatusLegend(items: [(.complete, store.text("达标", "Met")), (.excellent, store.text("优秀", "Excellent")),
                                 (.missed, store.text("未达标", "Missed")), (.leave, store.text("请假", "Leave")),
                                 (.rest, store.text("休息", "Rest"))])
            if !workspace.leaves.isEmpty {
                DisclosureGroup(store.text("请假记录", "Leave records"), isExpanded: $leaveRecordsExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(workspace.leaves.sorted(by: { $0.start > $1.start })) { leave in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(leave.start.formatted(.dateTime.month().day().locale(store.language.locale)))
                                    Text(store.text("\(leave.days) 天", "\(leave.days) days"))
                                    Spacer(minLength: 0)
                                    Text(leave.carryForward ? store.text("结转", "Carry") : store.text("跳过", "Skip"))
                                    if let end = calendar.date(byAdding: .day, value: leave.days, to: leave.start),
                                       end > calendar.startOfDay(for: today), goalID == nil || goalID == store.activeGoal?.id {
                                        Button(store.text("撤销", "Cancel")) { store.cancelRemainingLeave(leave.id) }
                                            .buttonStyle(DQIconButtonStyle())
                                            .help(store.text("撤销今天及之后的请假", "Cancel leave from today onward"))
                                    }
                                }
                                if !leave.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(leave.reason).foregroundStyle(DQStyle.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }.padding(.top, 6)
                        }
                    }
                }.font(.system(size: 11)).tint(DQStyle.secondary)
            }
        }.padding(14).dqCard(radius: 12)
            .onChange(of: month) { _, value in onMonthChange?(value) }
    }

    private func shift(_ amount: Int) {
        month = calendar.date(byAdding: .month, value: amount, to: month) ?? month
        selected = firstDay
    }
}
