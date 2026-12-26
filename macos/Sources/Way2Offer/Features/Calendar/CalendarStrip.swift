import SwiftUI

/// A small month overview outside the task scroll area. Day cells scale with
/// the window width; the full calendar and leave history remain available.
struct CalendarStrip: View {
    @EnvironmentObject private var store: QuotaStore
    @Binding var selectedDate: Date
    var onSelectDate: ((Date) -> Void)? = nil
    @State private var month = Date()
    @AppStorage("way2offer.calendarStripCollapsed") private var collapsed = false
    private var calendar: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }
    private var today: Date { store.data.currentDay }
    private var firstDay: Date { calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month }
    private var days: [Date] {
        (calendar.range(of: .day, in: .month, for: month) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: firstDay)
        }
    }
    private var isCurrentMonth: Bool { calendar.isDate(month, equalTo: today, toGranularity: .month) }
    private var isViewingToday: Bool { calendar.isDate(selectedDate, inSameDayAs: today) }

    var body: some View {
        VStack(spacing: collapsed ? 0 : 7) {
            HStack(spacing: 8) {
                DQPager(title: month.formatted(.dateTime.year().month(.wide).locale(store.language.locale)),
                        currentTitle: isCurrentMonth && !isViewingToday ? store.text("今天", "Today") : store.text("本月", "This month"),
                        isCurrent: isCurrentMonth && isViewingToday,
                        titleWidth: store.language == .chinese ? 78 : 110,
                        previousHelp: store.text("上月", "Previous month"), nextHelp: store.text("下月", "Next month"),
                        onPrevious: { shift(-1) }, onNext: { shift(1) },
                        onCurrent: {
                            month = today
                            if let onSelectDate { onSelectDate(today) } else { selectedDate = today }
                        })
                if !collapsed {
                    ViewThatFits(in: .horizontal) {
                        StatusLegend(items: [(.complete, store.text("达标", "Met")), (.excellent, store.text("优秀", "Excellent")),
                                             (.missed, store.text("未达标", "Missed")), (.leave, store.text("请假", "Leave")),
                                             (.rest, store.text("休息", "Rest"))])
                            .fixedSize()
                        Color.clear.frame(width: 0, height: 1)
                    }
                }
                Spacer(minLength: 4)
                Button { store.showLearningRecords(date: month) } label: {
                    Label(store.text("学习记录", "Learning records"), systemImage: "chart.bar.xaxis")
                }.buttonStyle(DQIconButtonStyle()).font(.system(size: 12, weight: .medium))
                    .help(store.text("日历与统计", "Calendar and statistics"))
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { collapsed.toggle() }
                } label: {
                    Image(systemName: collapsed ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 18, height: 18)
                }.buttonStyle(DQIconButtonStyle())
                    .help(collapsed ? store.text("展开月历", "Expand calendar") : store.text("收起月历", "Collapse calendar"))
            }
            if !collapsed {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 14), spacing: 2), count: days.count), spacing: 0) {
                    ForEach(days, id: \.self) { date in
                        let status = store.cachedStatus(on: date)
                        let weekday = calendar.component(.weekday, from: date)
                        let isWeekend = weekday == 1 || weekday == 7
                        let lbl = CalendarCell.label(status, on: date, today: today, language: store.language)
                        CalendarCell(date: date, status: status, selected: calendar.isDate(date, inSameDayAs: selectedDate),
                                     compact: true, today: today, isWeekend: isWeekend) {
                            let day = calendar.startOfDay(for: date)
                            if day <= today {
                                if let onSelectDate { onSelectDate(day) } else { selectedDate = day }
                            } else {
                                store.showLearningRecords(date: date, selectedDay: date)
                            }
                        }
                            .accessibilityLabel("\(date.formatted(.dateTime.year().month().day().locale(store.language.locale))), \(lbl)")
                            .help("\(date.formatted(.dateTime.month().day().weekday(.wide).locale(store.language.locale))) · \(store.leave(on: date)?.reason ?? lbl)")
                    }
                }
            }
        }.padding(.horizontal, 12).padding(.vertical, collapsed ? 6 : 8).dqCard(radius: 12)
            .onAppear { month = selectedDate }
            .onChange(of: selectedDate) { _, newValue in
                if !calendar.isDate(newValue, equalTo: month, toGranularity: .month) {
                    month = newValue
                }
            }
    }

    private func shift(_ amount: Int) {
        month = calendar.date(byAdding: .month, value: amount, to: month) ?? month
    }
}
