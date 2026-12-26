import SwiftUI

struct HistoryTaskRow: View {
    @EnvironmentObject private var store: QuotaStore
    let row: DayTaskRecord
    let record: DayLearningRecord
    let date: Date
    let notes: [TaskNote]
    var onBackfill: (() -> Void)? = nil
    @State private var hovering = false
    @State private var showNote = false
    @State private var confirmDelete = false

    private var hasProgress: Bool { record.hasProgress(for: row) }
    private var isDone: Bool { hasProgress && row.completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0) }
    private var goalMet: Bool {
        guard hasProgress, let goal = row.totalGoal else { return false }
        return row.completed >= goal
    }
    private var progress: Double {
        guard hasProgress else { return 0 }
        if row.totalTarget == 0 { return row.completed > 0 ? 1 : 0 }
        return min(1, Double(row.completed) / Double(row.totalTarget))
    }
    private var barTint: Color { goalMet ? DQStyle.success : DQStyle.accent }
    private var unit: String { store.unitLabel(row.unit, countUnit: row.countUnit) }
    private var liveTask: LearningTask? { store.tasks.first { $0.id == row.id } }

    var body: some View {
        HStack(spacing: 12) {
            statusBadge
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(row.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DQStyle.ink)
                        .lineLimit(1)
                    if goalMet {
                        Image(systemName: "star.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(DayStatus.excellent.color)
                            .help(store.text("已达成目标量", "Goal reached"))
                    }
                }
                metadataLine
                if let firstNote = notes.first {
                    Text(DQLinkified.attributed(firstNote.content))
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(2)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            progressColumn.frame(width: 110, alignment: .trailing)
            actionsColumn
        }
        .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 62)
        .background(RoundedRectangle(cornerRadius: 12).fill(DQStyle.surface)
            .shadow(color: Color.black.opacity(hovering ? 0.06 : 0.03), radius: hovering ? 5 : 2, y: hovering ? 2 : 1))
        .overlay(alignment: .leading) {
            if isDone {
                Capsule().fill(barTint).frame(width: 3).padding(.vertical, 14).padding(.leading, 1)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(hovering ? DQStyle.accent.opacity(0.45) : DQStyle.line).allowsHitTesting(false))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .contextMenu { menuItems }
        .confirmationDialog(store.text("删除「\(row.title)」当天的学习记录？", "Delete this day's learning record for “\(row.title)”?") ,
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(store.text("删除", "Delete"), role: .destructive) {
                withAnimation(DQStyle.spring) { _ = store.deleteLearningRecord(for: row.id, on: date) }
            }
            Button(store.text("取消", "Cancel"), role: .cancel) { }
        } message: {
            Text(store.text("将删除 \(date.formatted(.dateTime.year().month().day().locale(store.language.locale))) 的这条记录及备注，并更新月历、统计和相关结转。此操作无法撤销。",
                            "This removes the record and notes for \(date.formatted(.dateTime.year().month().day().locale(store.language.locale))) and updates the calendar, statistics and related carryover. This cannot be undone."))
        }
    }

    private var statusBadge: some View {
        ZStack {
            Circle().stroke(isDone ? barTint : DQStyle.secondary.opacity(0.45), lineWidth: 1.5)
            if isDone {
                Circle().fill(barTint)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            } else if progress > 0 {
                Circle().trim(from: 0, to: progress).stroke(DQStyle.accent.opacity(0.7), lineWidth: 2)
                    .rotationEffect(.degrees(-90)).padding(3)
            }
        }
        .frame(width: 20, height: 20)
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }

    private var metadataLine: some View {
        HStack(spacing: 6) {
            if let liveTask {
                Label(store.categoryName(liveTask.categoryID), systemImage: "folder").lineLimit(1)
            }
            if !row.isRequired {
                Text(store.text("按需完成", "Optional"))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(DQStyle.canvas))
                    .overlay(Capsule().stroke(DQStyle.line))
            }
            if row.carryOver > 0 {
                Text(store.text("结转 +\(row.carryOver) \(unit)", "+\(row.carryOver) \(unit) carried"))
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(DQStyle.soft))
            }
            if let received = row.advanceReceived, received > 0 {
                Label(store.text("昨日预付 \(received) \(unit)", "Prepaid \(received) \(unit)"), systemImage: "arrow.down.forward")
                    .foregroundStyle(DayStatus.excellent.color).fixedSize().layoutPriority(1)
            }
            if let sent = row.advanceSent, sent > 0 {
                Label(store.text("已延顺 \(sent) \(unit)", "Advanced \(sent) \(unit)"), systemImage: "arrow.up.forward")
                    .foregroundStyle(DayStatus.excellent.color).fixedSize().layoutPriority(1)
            }
            if let options = row.optionProgress, !options.isEmpty {
                Text(options.map { "\($0.title) \($0.completed)" }.joined(separator: " · "))
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(DQStyle.soft))
                    .help(options.map { "\($0.title) \($0.completed) \(unit)" }.joined(separator: " · "))
            }
        }
        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1).labelStyle(CompactLabelStyle())
    }

    private var progressColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(hasProgress ? "\(row.completed)" : "—").font(.system(size: 13, weight: .semibold))
                Text("/ \(row.totalTarget) \(unit)").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            ProgressBar(value: progress, tint: barTint).frame(width: 110)
            if let goal = row.totalGoal {
                Label(store.text("目标 \(goal) \(unit)", "Goal \(goal) \(unit)"), systemImage: "scope")
                    .labelStyle(CompactLabelStyle())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(goalMet ? DayStatus.excellent.color : DQStyle.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private var actionsColumn: some View {
        HStack(spacing: 0) {
            if !notes.isEmpty {
                Button { showNote = true } label: {
                    Image(systemName: "note.text").font(.system(size: 12)).frame(width: 16, height: 22)
                }.buttonStyle(DQIconButtonStyle(active: true))
                    .help(store.text("查看当天备注", "View note"))
                    .popover(isPresented: $showNote, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.text("学习备注", "Learning note")).font(.headline)
                            ForEach(notes) { note in
                                Text(DQLinkified.attributed(note.content)).font(.system(size: 12)).lineSpacing(3)
                                    .foregroundStyle(DQStyle.secondary).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }.padding(14).frame(width: 280, alignment: .leading)
                    }
            }
            Menu { menuItems } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium)).frame(width: 26, height: 30)
                    .contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(hovering ? DQStyle.ink : DQStyle.secondary)
                .help(store.text("更多操作", "More actions"))
        }
    }

    @ViewBuilder private var menuItems: some View {
        if store.activeGoal?.isComplete == false {
            Button {
                if let onBackfill { onBackfill() }
                else { store.sheet = .supplementRecord(date) }
            } label: {
                Label(store.text("补记这一天…", "Backfill this day…"), systemImage: "calendar.badge.clock")
            }
            Divider()
            Button(role: .destructive) { confirmDelete = true } label: {
                Label(store.text("删除当天记录", "Delete day record"), systemImage: "trash")
            }
        }
    }
}
