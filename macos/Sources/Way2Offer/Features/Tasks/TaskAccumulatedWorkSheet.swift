import SwiftUI

struct TaskAccumulatedWorkSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    let task: LearningTask
    var initialFocus: TaskWorkFocus = .overview
    @State private var editingUnitID: String?
    @State private var mergingUnits = false
    @State private var isDeleting = false
    @State private var pendingDeleteDay: TaskWorkDay?

    private var liveTask: LearningTask { store.tasks.first(where: { $0.id == task.id }) ?? task }
    private var work: TaskAccumulatedWork { store.accumulatedWork(for: task.id) }
    private var hasCurrentOptions: Bool { !(liveTask.options ?? []).isEmpty }
    private var canEditRecords: Bool { store.activeGoal?.isComplete != true }
    private var conversionSources: [TaskWorkUnitTotal] {
        store.data.workConversionSources(for: task.id, unit: liveTask.unit, countUnit: liveTask.countUnit)
    }
    private var currentUnitTotal: Int {
        let dest = TaskWorkUnitTotal(unit: liveTask.unit, countUnit: liveTask.countUnit, total: 0).id
        return work.totalsByUnit.first(where: { $0.id == dest })?.total ?? 0
    }
    private var hasDeletableDays: Bool {
        canEditRecords && work.days.contains { day in
            !isToday(day.date) || liveTask.isLearningActive
        }
    }
    private func isToday(_ date: Date) -> Bool {
        Calendar.current.isDate(date, inSameDayAs: store.data.currentDay)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("累积工作量", "Accumulated work"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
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
                VStack(alignment: .trailing, spacing: 6) {
                    Text(store.text("\(work.activeDays) 天", "\(work.activeDays) days"))
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    if canEditRecords && !conversionSources.isEmpty {
                        Button(mergingUnits ? store.text("收起", "Close") : store.text("合并单位", "Merge units")) {
                            withAnimation(DQStyle.spring) {
                                mergingUnits.toggle()
                                if mergingUnits { editingUnitID = nil }
                            }
                        }
                        .buttonStyle(DQIconButtonStyle(active: true))
                        .font(.system(size: 11, weight: .medium))
                    }
                }
            }
            if mergingUnits && canEditRecords && !conversionSources.isEmpty {
                TaskUnitMergePanel(
                    task: liveTask,
                    sources: conversionSources,
                    currentTotal: currentUnitTotal,
                    onCancel: { withAnimation(DQStyle.spring) { mergingUnits = false } },
                    onMerged: { withAnimation(DQStyle.spring) { mergingUnits = false } }
                )
                .padding(12)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
            }
            if hasCurrentOptions || !work.optionTotals.isEmpty {
                optionBreakdownSection
            }
            Divider()
            if !work.days.isEmpty {
                HStack {
                    Text(store.text("每日记录", "Daily records"))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    if hasDeletableDays {
                        Button {
                            withAnimation(DQStyle.spring) { isDeleting.toggle() }
                        } label: {
                            Label(isDeleting ? store.text("完成", "Done") : store.text("删除记录", "Delete"),
                                  systemImage: isDeleting ? "checkmark" : "trash")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(DQIconButtonStyle(active: isDeleting))
                        .accessibilityLabel(isDeleting ? store.text("结束删除记录", "Finish deleting records")
                                                       : store.text("删除每日记录", "Delete daily records"))
                    }
                }
            }
            if work.days.isEmpty {
                Text(store.text("暂无完成记录", "No completed work yet"))
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(work.days) { day in
                            let unit = store.unitLabel(day.unit, countUnit: day.countUnit)
                            let todayRow = isToday(day.date)
                            let deletable = canEditRecords && (!todayRow || liveTask.isLearningActive)
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(day.date.formatted(.dateTime.year().month().day().locale(store.language.locale)))
                                            .font(.system(size: 12, weight: .medium))
                                        if todayRow {
                                            Text(store.text("今日", "Today"))
                                                .font(.system(size: 9.5, weight: .medium))
                                                .foregroundStyle(DQStyle.accent)
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(DQStyle.soft, in: Capsule())
                                        }
                                    }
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
                                if isDeleting && deletable {
                                    Button(role: .destructive) {
                                        pendingDeleteDay = day
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                            .foregroundStyle(DQStyle.danger)
                                            .frame(width: 22, height: 22)
                                    }
                                    .buttonStyle(DQIconButtonStyle())
                                    .help(todayRow
                                          ? store.text("清空今日完成进度", "Clear today's progress")
                                          : store.text("删除这条学习记录", "Delete this learning record"))
                                    .accessibilityLabel(store.text("删除 \(day.id) 的记录", "Delete record on \(day.id)"))
                                }
                            }
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                            .contextMenu {
                                if deletable {
                                    Button(role: .destructive) { pendingDeleteDay = day } label: {
                                        Label(todayRow
                                              ? store.text("清空今日进度", "Clear today's progress")
                                              : store.text("删除这条记录", "Delete this record"),
                                              systemImage: "trash")
                                    }
                                }
                            }
                            if day.id != work.days.last?.id { Divider() }
                        }
                    }
                }
            }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DQStyle.canvas)
        .onAppear {
            switch initialFocus {
            case .mergeUnits:
                if canEditRecords && !conversionSources.isEmpty { mergingUnits = true }
            case .allocate:
                if hasCurrentOptions {
                    editingUnitID = work.optionBreakdowns.first(where: { $0.remainingUnattributed > 0 })?.id
                        ?? work.optionBreakdowns.first(where: { $0.allocatedTotal > 0 })?.id
                }
            case .overview:
                break
            }
        }
        .confirmationDialog(
            pendingDeleteDay.map { day in
                isToday(day.date)
                    ? store.text("清空「\(liveTask.title)」今日的完成记录？", "Clear today's progress for “\(liveTask.title)”?")
                    : store.text("删除「\(liveTask.title)」在 \(day.date.formatted(.dateTime.year().month().day().locale(store.language.locale))) 的学习记录？",
                                 "Delete learning record on \(day.date.formatted(.dateTime.year().month().day().locale(store.language.locale))) for “\(liveTask.title)”?")
            } ?? "",
            isPresented: Binding(get: { pendingDeleteDay != nil }, set: { if !$0 { pendingDeleteDay = nil } }),
            titleVisibility: .visible,
            presenting: pendingDeleteDay
        ) { day in
            Button(isToday(day.date) ? store.text("清空今日", "Clear today") : store.text("删除", "Delete"),
                   role: .destructive) {
                deleteDayRecord(day)
            }
            Button(store.text("取消", "Cancel"), role: .cancel) { }
        } message: { day in
            if isToday(day.date) {
                Text(store.text("将把今日完成量重置为 0，并同步更新累计与选项统计。",
                                "This resets today's completed amount to 0 and updates totals and option breakdowns."))
            } else {
                Text(store.text("将删除 \(day.date.formatted(.dateTime.year().month().day().locale(store.language.locale))) 的这条记录及备注，并更新累计、选项归属、月历、统计和相关结转。此操作无法撤销。",
                                "This removes the record and notes for \(day.date.formatted(.dateTime.year().month().day().locale(store.language.locale))) and updates totals, option attribution, calendar, statistics and carryover. This cannot be undone."))
            }
        }
    }

    private func deleteDayRecord(_ day: TaskWorkDay) {
        if isToday(day.date) {
            store.setProgress(task.id, value: 0)
        } else {
            _ = store.deleteLearningRecord(for: task.id, on: day.date)
        }
        editingUnitID = nil
        if !hasDeletableDays { isDeleting = false }
    }

    @ViewBuilder
    private var optionBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(work.optionBreakdowns) { breakdown in
                let unit = store.unitLabel(breakdown.unit, countUnit: breakdown.countUnit)
                let canAllocate = hasCurrentOptions && (breakdown.unattributedPool > 0 || breakdown.allocatedTotal > 0)
                let isEditing = editingUnitID == breakdown.id
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 6) {
                        if work.optionBreakdowns.count > 1 {
                            Text(store.text("选项累计（\(unit)）", "Options (\(unit))"))
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                        } else {
                            Text(store.text("选项累计", "Option totals"))
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                        }
                        Spacer()
                        if canAllocate {
                            Button(isEditing
                                   ? store.text("收起分配", "Close")
                                   : (breakdown.remainingUnattributed > 0
                                      ? store.text("分配未归属", "Assign")
                                      : store.text("调整归属", "Adjust"))) {
                                withAnimation(DQStyle.spring) {
                                    editingUnitID = isEditing ? nil : breakdown.id
                                }
                            }
                            .buttonStyle(DQIconButtonStyle(active: breakdown.remainingUnattributed > 0 || isEditing))
                            .font(.system(size: 11, weight: .medium))
                        }
                    }
                    TaskOptionProportionalBar(breakdown: breakdown)
                    DQFlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(breakdown.items.enumerated()), id: \.element.id) { index, item in
                            if item.total > 0 || item.isCurrentOption {
                                HStack(spacing: 4) {
                                    Circle().fill(DQOptionPalette.color(at: index)).frame(width: 5.5, height: 5.5)
                                    Text(item.title).foregroundStyle(item.total > 0 ? DQStyle.ink : DQStyle.secondary)
                                    Text("\(item.total) \(unit)")
                                        .fontWeight(.semibold).monospacedDigit()
                                        .foregroundStyle(item.total > 0 ? DQStyle.accent : DQStyle.secondary)
                                }
                                .font(.system(size: 11))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(item.total > 0 ? DQStyle.soft : DQStyle.surface, in: Capsule())
                                .overlay(Capsule().stroke(item.total > 0 ? .clear : DQStyle.line, lineWidth: 0.75))
                            }
                        }
                        if breakdown.remainingUnattributed > 0 {
                            HStack(spacing: 4) {
                                Text(store.text("未归属", "Unassigned"))
                                Text("\(breakdown.remainingUnattributed) \(unit)").fontWeight(.semibold).monospacedDigit()
                            }
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.warning)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.warning.opacity(0.08), in: Capsule())
                            .overlay(Capsule().stroke(DQStyle.warning.opacity(0.6), style: StrokeStyle(lineWidth: 0.85, dash: [3, 2])))
                        }
                    }
                    if isEditing {
                        TaskOptionAllocationEditor(
                            task: liveTask,
                            breakdown: breakdown,
                            onCancel: { withAnimation(DQStyle.spring) { editingUnitID = nil } },
                            onSaved: { withAnimation(DQStyle.spring) { editingUnitID = nil } }
                        )
                        .id(breakdown.id)
                        .padding(10)
                        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
                    }
                }
            }
        }
    }
}
