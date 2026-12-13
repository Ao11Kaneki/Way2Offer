import SwiftUI

/// A small month overview outside the task scroll area. Day cells scale with
/// the window width; the full calendar and leave history remain available.
struct CalendarStrip: View {
    @EnvironmentObject private var store: QuotaStore
    @Binding var selectedDate: Date
    @State private var month = Date()
    private var calendar: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }
    private var firstDay: Date { calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month }
    private var days: [Date] {
        (calendar.range(of: .day, in: .month, for: month) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: firstDay)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                DQPager(title: month.formatted(.dateTime.year().month(.wide).locale(store.language.locale)),
                        currentTitle: store.text("本月", "This month"),
                        isCurrent: calendar.isDate(month, equalTo: Date(), toGranularity: .month),
                        titleWidth: store.language == .chinese ? 78 : 110,
                        previousHelp: store.text("上月", "Previous month"), nextHelp: store.text("下月", "Next month"),
                        onPrevious: { shift(-1) }, onNext: { shift(1) },
                        onCurrent: { month = Date(); selectedDate = store.data.currentDay })
                Spacer()
                Button { store.showLearningRecords(date: month) } label: {
                    Label(store.text("学习记录", "Learning records"), systemImage: "chart.bar.xaxis")
                }.buttonStyle(DQIconButtonStyle()).font(.system(size: 12, weight: .medium))
                    .help(store.text("日历与统计", "Calendar and statistics"))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: days.count), spacing: 0) {
                ForEach(days, id: \.self) { date in
                    CalendarCell(date: date, status: store.status(on: date), selected: calendar.isDate(date, inSameDayAs: selectedDate), compact: true) {
                        let day = calendar.startOfDay(for: date)
                        if day <= store.data.currentDay {
                            selectedDate = day
                        } else {
                            store.showLearningRecords(date: date, selectedDay: date)
                        }
                    }
                        .accessibilityLabel("\(date.formatted(.dateTime.year().month().day().locale(store.language.locale))), \(label(on: date))")
                        .help("\(date.formatted(.dateTime.month().day().weekday(.wide).locale(store.language.locale))) · \(store.leave(on: date)?.reason ?? label(on: date))")
                }
            }
            StatusLegend(items: [(.complete, store.text("达标", "Met")), (.excellent, store.text("优秀", "Excellent")),
                                 (.missed, store.text("未达标", "Missed")), (.leave, store.text("请假", "Leave")),
                                 (.rest, store.text("休息", "Rest"))])
                .frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 12).padding(.vertical, 10).dqCard(radius: 12)
            .onChange(of: selectedDate) { _, newValue in
                if !calendar.isDate(newValue, equalTo: month, toGranularity: .month) {
                    month = newValue
                }
            }
    }

    private func shift(_ amount: Int) {
        month = calendar.date(byAdding: .month, value: amount, to: month) ?? month
    }
    private func label(on date: Date) -> String {
        CalendarCell.label(store.status(on: date), on: date, language: store.language)
    }
}
