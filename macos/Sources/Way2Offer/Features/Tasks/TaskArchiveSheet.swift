import SwiftUI

struct TaskArchiveSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var pendingDelete: ArchiveDeletion?
    @State private var pendingRecordDelete: ArchiveDeletion?
    @State private var inspectingWorkTask: LearningTask?
    private var archived: [LearningTask] { store.tasks.filter { !$0.isLearningActive } }
    private var records: [TaskLifecycleRecord] { store.taskLifecycleRecords.reversed() }

    var body: some View {
        Group {
            if let workTask = inspectingWorkTask {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Button { inspectingWorkTask = nil } label: {
                            Label(store.text("返回任务归档", "Back to archive"), systemImage: "chevron.left")
                                .font(.system(size: 12, weight: .medium))
                        }.buttonStyle(DQButtonStyle())
                        Spacer()
                    }
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 6)
                    .background(DQStyle.canvas)
                    TaskAccumulatedWorkSheet(task: workTask)
                        .environment(\.dismissSubwindow, { inspectingWorkTask = nil })
                }
            } else {
                archiveList
            }
        }
    }

    private var archiveList: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("任务归档", "Task archive"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(archived) { task in
                        HStack(spacing: 10) {
                            Image(systemName: task.learningState == .paused ? "pause.circle" : "checkmark.seal")
                                .foregroundStyle(DQStyle.accent)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(task.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                Text(label(task.learningState == .paused ? .paused : .finished))
                                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            }
                            Spacer(minLength: 8)
                            Button { inspectingWorkTask = task } label: {
                                Image(systemName: "sum").frame(width: 26, height: 26)
                            }.buttonStyle(DQIconButtonStyle())
                                .help(store.text("查看累积工作量", "View accumulated work"))
                                .accessibilityLabel(store.text("累积工作量", "Accumulated work"))
                            Button(store.text("恢复", "Resume")) { store.resumeLearning(task.id) }
                                .buttonStyle(DQButtonStyle())
                                .accessibilityLabel(store.text("恢复\(task.title)", "Resume \(task.title)"))
                            Button(role: .destructive) { pendingDelete = ArchiveDeletion(id: task.id, title: task.title) } label: {
                                Image(systemName: "trash").frame(width: 22, height: 26)
                            }.buttonStyle(DQIconButtonStyle())
                                .help(store.text("删除归档待办", "Delete archived task"))
                                .accessibilityLabel(store.text("删除归档待办", "Delete archived task"))
                        }.padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    }
                    if !records.isEmpty {
                        if !archived.isEmpty { Divider() }
                        Text(store.text("状态变更", "Status changes"))
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                    }
                    ForEach(records) { record in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(record.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                Spacer(minLength: 8)
                                Text(label(record.action)).foregroundStyle(DQStyle.accent)
                                Button(role: .destructive) { pendingRecordDelete = ArchiveDeletion(id: record.id, title: record.title) } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(DQIconButtonStyle())
                                    .accessibilityLabel(store.text("删除归档记录", "Delete archive entry"))
                            }
                            HStack {
                                Text(record.date.formatted(.dateTime.year().month().day().hour().minute().locale(store.language.locale)))
                                Spacer()
                                Text("\(record.completed)/\(record.totalTarget) \(store.unitLabel(record.unit, countUnit: record.countUnit))")
                                    .lineLimit(1)
                            }.foregroundStyle(DQStyle.secondary)
                        }.font(.system(size: 11)).padding(.vertical, 5)
                    }
                    if records.isEmpty && archived.isEmpty {
                        Text(store.text("暂无记录", "No records"))
                            .foregroundStyle(DQStyle.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(DQStyle.canvas)
            .confirmationDialog(store.text("删除「\(pendingDelete?.title ?? "")」的归档？", "Delete the archive for “\(pendingDelete?.title ?? "")”?"),
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { item in
                Button(store.text("删除", "Delete"), role: .destructive) { store.deleteArchivedTask(item.id) }
            } message: { _ in
                Text(store.text("移除归档待办及状态变更记录，保留每日学习记录和备注。", "Remove the archived task and its status changes. Daily learning records and notes are kept."))
            }
            .confirmationDialog(store.text("删除「\(pendingRecordDelete?.title ?? "")」的这条状态变更？", "Delete this status change for “\(pendingRecordDelete?.title ?? "")”?"),
                                isPresented: Binding(get: { pendingRecordDelete != nil }, set: { if !$0 { pendingRecordDelete = nil } }), presenting: pendingRecordDelete) { item in
                Button(store.text("删除", "Delete"), role: .destructive) { store.deleteTaskLifecycleRecord(item.id) }
            } message: { _ in
                Text(store.text("仅删除这一条状态变更记录；归档待办、其他记录和每日学习记录保留。", "Only this status change is removed. The archived task, other records and daily learning records are kept."))
            }
    }
    private func label(_ action: TaskLifecycleAction) -> String {
        switch action {
        case .paused: store.text("暂停学习", "Paused")
        case .finished: store.text("已学完", "Finished")
        case .resumed: store.text("恢复学习", "Resumed")
        }
    }
}

private struct ArchiveDeletion: Identifiable {
    let id: UUID
    let title: String
}
