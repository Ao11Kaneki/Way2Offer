import SwiftUI
import WidgetKit

struct DailyTasksWidgetView: View {
    let entry: WorkspaceEntry
    @Environment(\.widgetFamily) private var family
    private var isMedium: Bool { family == .systemMedium }
    private var limit: Int { family == .systemSmall ? 2 : isMedium ? 5 : 7 }
    private var tasks: [LearningTask] { entry.tasks }
    private var visible: [LearningTask] { Array(tasks.prefix(limit)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if entry.workspace == nil {
                Text(entry.language.text("打开 Way2Offer", "Open Way2Offer"))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else if tasks.isEmpty {
                Text(entry.isCompletedGoal ? entry.language.text("目标已完成", "Goal completed") : entry.language.text("暂无任务", "No tasks"))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else if isMedium {
                // Measure after the header: fixed control heights and padding
                // otherwise make five rows taller than the widget's content area.
                GeometryReader { geometry in
                    let spacing: CGFloat = 2
                    let rowHeight = max(0, (geometry.size.height - spacing * CGFloat(visible.count - 1)) / CGFloat(visible.count))
                    VStack(spacing: spacing) {
                        ForEach(visible) { task in
                            taskRow(task, rowHeight: rowHeight).frame(height: rowHeight)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 8) {
                    ForEach(visible) { task in
                        taskRow(task)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(entry.goalTitle ?? entry.language.text("学习目标", "Learning goal"))
                    .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                if let phase = entry.activePhaseName, !phase.isEmpty, family != .systemSmall {
                    Text(phase)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                Spacer(minLength: 0)
                if tasks.count > limit && !isMedium {
                    Text(entry.language.text("另有 \(tasks.count - limit) 项", "\(tasks.count - limit) more"))
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                if isMedium && tasks.count > limit {
                    Text(entry.language.text("\(tasks.count - limit)+", "\(tasks.count - limit)+"))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
                Text("\(Int(entry.progress * 100))%").font(.system(size: 13, weight: .semibold)).monospacedDigit().widgetAccentable()
            }
            if !tasks.isEmpty {
                Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.7)
                    .padding(.top, 7).padding(.trailing, 2)
            }
        }
        .padding(.bottom, 8)
    }
    private func taskRow(_ task: LearningTask, rowHeight: CGFloat = 24) -> some View {
        let controlHeight = isMedium ? min(20, rowHeight) : 24
        return HStack(spacing: 8) {
            if let goalID = entry.goalID {
                Button(intent: CompleteWidgetTaskIntent(goalID: goalID, taskID: task.id, date: entry.date, completed: !task.isDone)) {
                    completionIcon(task)
                        .frame(width: isMedium ? 20 : 24, height: controlHeight).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(entry.isCompletedGoal)
                .accessibilityLabel(task.isDone ? entry.language.text("取消完成\(task.title)", "Undo completion of \(task.title)")
                                     : entry.language.text("完成\(task.title)", "Complete \(task.title)"))
            } else { completionIcon(task) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Text(task.title)
                        .font(.system(size: isMedium ? 12 : 13, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.9)
                        .foregroundStyle(task.isDone ? Color.secondary : Color.primary)
                    if !task.isRequired {
                        Text(entry.language.text("按需", "Optional"))
                            .font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                    }
                }
                if family == .systemSmall { amount(task) }
            }
            Spacer(minLength: 0)
            if let goalID = entry.goalID {
                Button(intent: IncrementWidgetTaskIntent(goalID: goalID, taskID: task.id, date: entry.date)) {
                    Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.accentColor).widgetAccentable()
                        .frame(width: 24, height: isMedium ? controlHeight : 22)
                        .background(Capsule().fill(Color.accentColor.opacity(0.13)))
                        .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.32), lineWidth: 0.8))
                        .contentShape(Capsule())
                }.buttonStyle(.plain)
                    .disabled(entry.isCompletedGoal || task.completed >= 1_000_000)
                    .accessibilityLabel(entry.language.text("\(task.title)增加\(task.unit.incrementStep)\(task.unit.label(language: entry.language, countUnit: task.countUnit))",
                                                           "Add \(task.unit.incrementStep) \(task.unit.label(language: entry.language, countUnit: task.countUnit)) to \(task.title)"))
            }
            if isMedium {
                compactAmount(task).layoutPriority(1)
            } else if family != .systemSmall { amount(task) }
        }
        .padding(.horizontal, isMedium ? 6 : 0)
        .accessibilityElement(children: .contain)
    }
    private func completionIcon(_ task: LearningTask) -> some View {
        Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
            .font(.system(size: isMedium ? 13 : 15))
            .foregroundStyle(task.isDone ? Color.accentColor : .secondary).widgetAccentable()
    }
    // Progress sits beside the + pill: bold "done/total" with a quiet unit label,
    // so the number carries the row's weight instead of floating as grey text.
    private func compactAmount(_ task: LearningTask) -> some View {
        let unit = task.unit.label(language: entry.language, countUnit: task.countUnit)
        return HStack(spacing: 4) {
            if let value = task.activeAdvance, value > 0 {
                Label("\(value)", systemImage: "arrow.down.forward")
                    .accessibilityLabel(entry.language.text("昨日预付 \(value) \(unit)", "Prepaid yesterday: \(value) \(unit)"))
            }
            if let value = task.advanceSent, value > 0 {
                Label("\(value)", systemImage: "arrow.up.forward")
                    .accessibilityLabel(entry.language.text("明日预付 \(value) \(unit)", "Prepaid for tomorrow: \(value) \(unit)"))
            }
            (Text("\(task.completed)").foregroundStyle(Color.primary)
             + Text("/\(task.totalTarget) ").foregroundStyle(Color.secondary))
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            Text(unit).font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
    private func amount(_ task: LearningTask) -> some View {
        let unit = task.unit.label(language: entry.language, countUnit: task.countUnit)
        var markers: [String] = []
        if let value = task.activeAdvance, value > 0 {
            markers.append(entry.language.text("昨预付 \(value)", "Prepaid \(value)"))
        }
        if let value = task.advanceSent, value > 0 {
            markers.append(entry.language.text("明预付 \(value)", "Tomorrow +\(value)"))
        }
        return VStack(alignment: family == .systemSmall ? .leading : .trailing, spacing: 2) {
            HStack(spacing: 2) {
                (Text("\(task.completed)").foregroundStyle(Color.primary)
                 + Text("/\(task.totalTarget)").foregroundStyle(Color.secondary))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1)
                Text(unit).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            if !markers.isEmpty {
                Text(markers.joined(separator: " · ") + " \(unit)").lineLimit(2).minimumScaleFactor(0.85)
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
}
