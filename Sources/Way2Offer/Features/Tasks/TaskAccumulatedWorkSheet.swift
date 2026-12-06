import SwiftUI

struct TaskAccumulatedWorkSheet: View {
    @EnvironmentObject private var store: QuotaStore
    let task: LearningTask

    private var work: TaskAccumulatedWork { store.accumulatedWork(for: task.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FormHeading(title: store.text("累积工作量", "Accumulated work"))
            Text(task.title).font(.system(size: 14, weight: .medium)).lineLimit(2)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(work.totalsByUnit) { total in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(total.total)").font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                            Text(store.unitLabel(total.unit, countUnit: total.countUnit))
                                .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        }
                    }
                    if work.totalsByUnit.isEmpty {
                        Text("0").font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                }
                Spacer()
                Text(store.text("\(work.activeDays) 天", "\(work.activeDays) days"))
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }
            if !work.conversions.isEmpty {
                Text(store.text("累计已换算，下方保留原始每日记录。", "Totals include conversions. Original daily records are shown below."))
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }
            if !work.optionTotals.isEmpty {
                HStack(spacing: 6) {
                    ForEach(work.optionTotals) { item in
                        Text("\(item.title) \(item.total) \(store.unitLabel(item.unit, countUnit: item.countUnit))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.soft, in: Capsule())
                    }
                }
            }
            Divider()
            if work.days.isEmpty {
                Text(store.text("暂无完成记录", "No completed work yet"))
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(work.days) { day in
                            let unit = store.unitLabel(day.unit, countUnit: day.countUnit)
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(day.date.formatted(.dateTime.year().month().day().locale(store.language.locale)))
                                        .font(.system(size: 12, weight: .medium))
                                    if day.title != task.title {
                                        Text(day.title).font(.system(size: 10)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                                    }
                                    if let options = day.optionProgress, !options.isEmpty {
                                        Text(options.map { "\($0.title) \($0.completed) \(unit)" }.joined(separator: " · "))
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(DQStyle.accent)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text("\(day.completed) \(unit)")
                                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                            }.padding(.vertical, 9)
                            if day.id != work.days.last?.id { Divider() }
                        }
                    }
                }
            }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DQStyle.canvas)
    }
}
