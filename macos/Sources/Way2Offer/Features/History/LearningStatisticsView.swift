import SwiftUI

struct LearningStatisticsView: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var period: HistoryPeriod = .week
    @State private var detail: StatisticsDetail = .days
    let workspace: WorkspaceData
    @Binding var anchor: Date
    let onSelect: (Date) -> Void

    private enum StatisticsDetail: CaseIterable {
        case days, amounts
        func title(_ language: AppLanguage) -> String {
            switch self {
            case .days: language.text("每日记录", "Daily records")
            case .amounts: language.text("学习量", "Learning amount")
            }
        }
    }

    var body: some View {
        let today = store.data.currentDay
        let summary = workspace.learningSummary(period: period, containing: anchor)
        let amounts = detail == .amounts ? summary.learningAmounts : []
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                DQSegmented(selection: $period, options: HistoryPeriod.allCases.map { ($0, $0.label(store.language)) })
                    .accessibilityLabel(store.text("范围", "Period"))
                DQPager(title: periodTitle, currentTitle: currentTitle,
                        isCurrent: period.interval(containing: anchor).contains(today),
                        canGoForward: period.interval(containing: anchor).end <= today,
                        previousHelp: store.text("上一时段", "Previous period"), nextHelp: store.text("下一时段", "Next period"),
                        onPrevious: { shift(-1) }, onNext: { shift(1) }, onCurrent: { anchor = today })
            }
            HStack(spacing: 8) {
                metric(summary.met, store.text("达标", "Met"), .complete)
                metric(summary.excellent, store.text("优秀", "Excellent"), .excellent)
                metric(summary.missed, store.text("未达标", "Missed"), .missed)
                metric(summary.leave, store.text("请假", "Leave"), .leave)
                metric(summary.rest, store.text("休息", "Rest"), .rest)
            }
            HStack(spacing: 4) {
                DQSegmented(selection: $detail, options: StatisticsDetail.allCases.map { ($0, $0.title(store.language)) })
                Spacer(minLength: 4)
                Text(store.text("任务达标 \(summary.completedTasks)/\(summary.requiredTasks)", "Tasks met \(summary.completedTasks)/\(summary.requiredTasks)"))
                Label("\(summary.noteCount)", systemImage: "note.text").padding(.leading, 8)
                    .accessibilityLabel(store.text("\(summary.noteCount) 条备注", "\(summary.noteCount) notes"))
            }.font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    switch detail {
                    case .amounts:
                        if amounts.isEmpty {
                            emptyState(store.text("暂无学习量", "No completed work yet"))
                        } else {
                            ForEach(amounts) { amount in
                                let unit = amount.id.unit.label(language: store.language, countUnit: amount.id.countUnit)
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(amount.title).font(.system(size: 13, weight: .medium))
                                            .lineLimit(2)
                                        if !amount.optionProgress.isEmpty {
                                            Text(amount.optionProgress.map { "\($0.title) \($0.completed) \(unit)" }.joined(separator: " · "))
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(DQStyle.secondary)
                                                .lineLimit(1)
                                        }
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    Text("\(amount.completed) \(unit)")
                                        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(DQStyle.accent).fixedSize()
                                }.padding(12).dqCard(radius: 10)
                            }
                        }
                    case .days:
                        ForEach(summary.days.reversed()) { day in
                            StatisticsDayRow(
                                day: day,
                                today: today,
                                language: store.language,
                                action: { onSelect(day.date) }
                            )
                        }
                        if summary.days.isEmpty {
                            emptyState(store.text("暂无学习记录", "No learning records"))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.id(detail)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var periodTitle: String {
        let locale = store.language.locale
        switch period {
        case .year: return anchor.formatted(.dateTime.year().locale(locale))
        case .month: return anchor.formatted(.dateTime.year().month(.wide).locale(locale))
        case .week:
            let interval = period.interval(containing: anchor)
            let end = Calendar.current.date(byAdding: .day, value: -1, to: interval.end)!
            return interval.start.formatted(.dateTime.year().month().day().locale(locale)) + " – " + end.formatted(.dateTime.month().day().locale(locale))
        }
    }
    private var currentTitle: String {
        switch period {
        case .week: store.text("本周", "This week")
        case .month: store.text("本月", "This month")
        case .year: store.text("今年", "This year")
        }
    }
    private func shift(_ amount: Int) {
        anchor = Calendar.current.date(byAdding: period.component, value: amount, to: anchor) ?? anchor
    }
    private func metric(_ value: Int, _ title: String, _ status: DayStatus) -> some View {
        VStack(spacing: 2) {
            Text(String(value))
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(status.color)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .dqCard(radius: 10)
    }

    private func emptyState(_ title: String) -> some View {
        Text(title).font(.system(size: 13)).foregroundStyle(DQStyle.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 40)
    }
}

private struct StatisticsDayRow: View {
    let day: LearningHistoryDay
    let today: Date
    let language: AppLanguage
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(day.isInProgress ? DQStyle.secondary : day.status.color).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 4) {
                    Text(day.date.formatted(.dateTime.month().day().weekday(.abbreviated).locale(language.locale)))
                        .font(.system(size: 13, weight: .medium))
                    Text(CalendarCell.label(day.status, on: day.date, today: today, language: language))
                        .font(.system(size: 11)).foregroundStyle(day.isInProgress ? DQStyle.secondary : day.status.color)
                }
                Spacer()
                if day.requiredTasks > 0 {
                    Text("\(day.completedTasks)/\(day.requiredTasks)").font(.system(size: 13, weight: .medium)).monospacedDigit()
                }
                if !day.notes.isEmpty { Image(systemName: "note.text").font(.system(size: 11)).foregroundStyle(DQStyle.secondary) }
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
            }
            .padding(12)
            .dqCard(radius: 10, fill: hovering ? DQStyle.hover : DQStyle.surface)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
