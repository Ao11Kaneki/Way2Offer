import SwiftUI

struct GoalRecordsSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    let goalID: UUID
    @State private var note = ""
    @State private var pendingDelete: GoalRecord?
    private var goal: LearningGoal? { store.goals.first { $0.id == goalID } }
    private var workspace: WorkspaceData? { store.data.workspace(for: goalID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: goal?.title ?? store.text("目标日志", "Goal journal"))
                Spacer(minLength: 12)
                Text(store.text("已学习 \(workspace?.studiedDayCount ?? 0) 天", "\(workspace?.studiedDayCount ?? 0) study days"))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(DQStyle.soft, in: Capsule())
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Button { store.showLearningRecords(goalID: goalID, date: goal?.completedAt ?? Date()) } label: {
                Label(store.text("学习记录", "Learning records"), systemImage: "calendar")
            }.buttonStyle(DQButtonStyle())
            journal
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .confirmationDialog(store.text("删除这条记录？", "Delete this entry?"),
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { entry in
                Button(store.text("删除", "Delete"), role: .destructive) { store.deleteGoalNote(entry.id, goalID: goalID) }
            }
    }

    private var journal: some View {
        VStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 8) {
                TextEditor(text: $note).font(.system(size: 13)).scrollContentBackground(.hidden)
                    .padding(6).frame(height: 72).dqCard(radius: 9)
                    .accessibilityLabel(store.text("目标进展", "Goal progress"))
                Button(store.text("添加记录", "Add entry")) {
                    if store.addGoalNote(goalID, content: note) { note = "" }
                }.buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || note.count > 10_000)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach((goal?.records ?? []).reversed()) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(label(entry.kind), systemImage: icon(entry.kind)).font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(entry.kind == .finished ? DQStyle.success : DQStyle.accent)
                                Spacer()
                                if entry.kind == .note {
                                    Button { pendingDelete = entry } label: { Image(systemName: "trash") }
                                        .buttonStyle(DQIconButtonStyle()).accessibilityLabel(store.text("删除记录", "Delete entry"))
                                }
                            }
                            if !entry.content.isEmpty { Text(entry.content).font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                            Text(entry.date.formatted(.dateTime.year().month().day().hour().minute().locale(store.language.locale)))
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 10)
                    }
                }.padding(1)
            }
        }
    }

    private func label(_ kind: GoalRecordKind) -> String {
        switch kind {
        case .created: store.text("创建目标", "Goal created")
        case .note: store.text("进展记录", "Progress note")
        case .finished: store.text("完成目标", "Goal completed")
        case .phaseChanged: store.text("切换状态", "Phase changed")
        case .phaseEnded: store.text("结束状态", "Phase ended")
        }
    }
    private func icon(_ kind: GoalRecordKind) -> String {
        switch kind {
        case .created: "scope"
        case .note: "text.alignleft"
        case .finished: "checkmark.seal"
        case .phaseChanged: "arrow.triangle.2.circlepath"
        case .phaseEnded: "checkmark.circle"
        }
    }
}
