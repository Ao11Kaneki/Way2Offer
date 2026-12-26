import SwiftUI

struct DayLearningRecordsView: View {
    @EnvironmentObject private var store: QuotaStore
    let date: Date
    var workspace: WorkspaceData? = nil
    var onBackfill: ((Date) -> Void)? = nil
    var onLeave: ((Date) -> Void)? = nil
    @State private var isDeleting = false
    @State private var pendingDelete: DailyRecordDeletion?
    private var day: LearningHistoryDay { (workspace ?? store.data).recordedLearningDay(on: date) }
    private var canEdit: Bool { workspace == nil && onBackfill != nil && date < Calendar.current.startOfDay(for: store.data.currentDay) }

    var body: some View {
        let day = day
        let taskIDs = Set(day.record?.tasks.map(\.id) ?? [])
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(date.formatted(.dateTime.year().month().day().weekday(.wide).locale(store.language.locale)))
                        .font(.system(size: 15, weight: .semibold))
                    Text(CalendarCell.label(day.status, on: date, language: store.language))
                        .font(.system(size: 12)).foregroundStyle(day.isInProgress ? DQStyle.secondary : day.status.color)
                }
                Spacer()
                if workspace == nil, let onLeave, store.leave(on: date) == nil, !store.isRestDay(on: date) {
                    Button(store.text("请假/休息", "Leave / Rest")) { onLeave(date) }
                        .buttonStyle(DQButtonStyle())
                }
                if canEdit, let onBackfill {
                    Button(store.text("补记", "Backfill")) { onBackfill(date) }
                        .buttonStyle(DQButtonStyle())
                    if !(day.record?.tasks.isEmpty ?? true) || !day.notes.isEmpty {
                        Button { isDeleting.toggle() } label: {
                            Label(isDeleting ? store.text("完成", "Done") : store.text("删除", "Delete"),
                                  systemImage: isDeleting ? "checkmark" : "trash")
                        }.buttonStyle(DQButtonStyle())
                            .accessibilityLabel(isDeleting ? store.text("结束删除记录", "Finish deleting records") : store.text("删除当天记录", "Delete daily records"))
                    }
                }
            }
            if let leave = (workspace ?? store.data).leave(on: date) {
                HStack {
                    Label(leave.reason, systemImage: "cup.and.saucer").font(.system(size: 12)).foregroundStyle(DayStatus.leave.color)
                    Spacer(minLength: 8)
                    if workspace == nil {
                        Button(store.text("撤销当天请假", "Cancel this day's leave")) { store.cancelLeave(on: date) }
                        .buttonStyle(DQButtonStyle())
                    }
                }
            } else if (workspace ?? store.data).isRestDay(on: date) {
                HStack {
                    Label(store.text("休息日", "Rest day"), systemImage: "moon.stars").font(.system(size: 12)).foregroundStyle(DayStatus.rest.color)
                    Spacer(minLength: 8)
                    if workspace == nil {
                        Button(store.text("撤销当天休息", "Cancel this day's rest")) { store.cancelRest(on: date) }
                            .buttonStyle(DQButtonStyle())
                    }
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if let record = day.record {
                        ForEach(record.tasks) { row in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top) {
                                    Image(systemName: record.hasProgress(for: row) && row.completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(record.hasProgress(for: row) && row.completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0) ? DQStyle.accent : DQStyle.secondary)
                                    Text(row.title).font(.system(size: 13, weight: .medium))
                                    if !row.isRequired {
                                        Text(store.text("按需完成", "Optional"))
                                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    Text("\(record.hasProgress(for: row) ? String(row.completed) : "—")/\(row.totalTarget) \(store.unitLabel(row.unit, countUnit: row.countUnit))")
                                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(DQStyle.accent)
                                    if isDeleting && canEdit { deleteButton(taskID: row.id, title: row.title) }
                                }
                                if let sent = row.advanceSent, sent > 0 {
                                    Label(store.text("已延顺 \(sent) \(store.unitLabel(row.unit, countUnit: row.countUnit)) 至次日", "Advanced \(sent) \(store.unitLabel(row.unit, countUnit: row.countUnit)) to next day"), systemImage: "arrow.up.forward")
                                        .font(.system(size: 11, weight: .medium)).foregroundStyle(DayStatus.excellent.color)
                                }
                                if let received = row.advanceReceived, received > 0 {
                                    Label(store.text("昨日预付 \(received) \(store.unitLabel(row.unit, countUnit: row.countUnit))", "Prepaid yesterday: \(received) \(store.unitLabel(row.unit, countUnit: row.countUnit))"), systemImage: "arrow.down.forward")
                                        .font(.system(size: 11, weight: .medium)).foregroundStyle(DayStatus.excellent.color)
                                }
                                if let goal = row.totalGoal {
                                    Text(store.text("目标 \(goal) \(store.unitLabel(row.unit, countUnit: row.countUnit))", "Goal \(goal) \(store.unitLabel(row.unit, countUnit: row.countUnit))"))
                                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                }
                                if let options = row.optionProgress, !options.isEmpty {
                                    let unit = store.unitLabel(row.unit, countUnit: row.countUnit)
                                    Text(options.map { "\($0.title) \($0.completed) \(unit)" }.joined(separator: " · "))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(DQStyle.accent)
                                }
                                ForEach(day.notes.filter { $0.taskID == row.id }) { note in noteContent(note) }
                            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                                .dqCard(radius: 10)
                        }
                    }
                    // Notes outlive deleted tasks and are visible even without a quota snapshot.
                    ForEach(day.notes.filter { !taskIDs.contains($0.taskID) }) { note in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top) {
                                Text(note.title).font(.system(size: 13, weight: .medium))
                                Spacer(minLength: 8)
                                if isDeleting && canEdit { deleteButton(taskID: note.taskID, title: note.title) }
                            }
                            noteContent(note)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .dqCard(radius: 10)
                    }
                    if (day.record?.tasks.isEmpty ?? true) && day.notes.isEmpty {
                        Text(store.text("暂无记录", "No records"))
                            .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 28)
                    }
                }
            }
        }
        .onChange(of: date) { _, _ in isDeleting = false; pendingDelete = nil }
        .onChange(of: canEdit) { _, editable in
            if !editable { isDeleting = false; pendingDelete = nil }
        }
        .confirmationDialog(store.text("删除「\(pendingDelete?.title ?? "")」当天的学习记录？", "Delete this day's learning record for “\(pendingDelete?.title ?? "")”?"),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { item in
            Button(store.text("删除", "Delete"), role: .destructive) {
                guard canEdit, store.activeGoal?.id == item.goalID else { return }
                if store.deleteLearningRecord(for: item.taskID, on: item.date),
                   (self.day.record?.tasks.isEmpty ?? true) && self.day.notes.isEmpty { isDeleting = false }
            }
            Button(store.text("取消", "Cancel"), role: .cancel) { }
        } message: { item in
            Text(store.text("将删除 \(item.date.formatted(.dateTime.year().month().day().locale(store.language.locale))) 的这条记录及备注，并更新月历、统计和相关结转。此操作无法撤销。",
                            "This removes the record and notes for \(item.date.formatted(.dateTime.year().month().day().locale(store.language.locale))) and updates the calendar, statistics and related carryover. This cannot be undone."))
        }
    }
    private func deleteButton(taskID: UUID, title: String) -> some View {
        Button(role: .destructive) {
            pendingDelete = DailyRecordDeletion(taskID: taskID, title: title, date: date, goalID: store.activeGoal?.id)
        } label: {
            Image(systemName: "trash").foregroundStyle(DQStyle.danger).frame(width: 22, height: 24)
        }.buttonStyle(DQIconButtonStyle())
            .help(store.text("删除这条学习记录", "Delete this learning record"))
            .accessibilityLabel(store.text("删除「\(title)」当天的记录", "Delete this day's record for “\(title)”"))
    }

    private func noteContent(_ note: TaskNote) -> some View {
        Text(DQLinkified.attributed(note.content)).font(.system(size: 12)).lineSpacing(3).foregroundStyle(DQStyle.secondary)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}

private struct DailyRecordDeletion {
    let taskID: UUID
    let title: String
    let date: Date
    let goalID: UUID?
}
