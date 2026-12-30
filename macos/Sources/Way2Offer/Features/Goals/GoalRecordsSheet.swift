import SwiftUI

struct GoalRecordsSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    let goalID: UUID
    @State private var note = ""
    @State private var pendingDelete: GoalRecord?
    @State private var confirmDiscard = false
    @State private var isEditingBody = true
    @State private var focusBridge = QuickNoteFocusBridge()
    private var goal: LearningGoal? { store.goals.first { $0.id == goalID } }
    private var workspace: WorkspaceData? { store.data.workspace(for: goalID) }
    private var hasUnsavedDraft: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func attemptClose() {
        if hasUnsavedDraft { confirmDiscard = true } else { dismiss() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: goal?.title ?? store.text("目标日志", "Goal journal"))
                Spacer(minLength: 12)
                Text(store.text("已学习 \(workspace?.studiedDayCount ?? 0) 天", "\(workspace?.studiedDayCount ?? 0) study days"))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(DQStyle.soft, in: Capsule())
                Button { attemptClose() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Button { store.showLearningRecords(goalID: goalID, date: goal?.completedAt ?? store.data.currentDay) } label: {
                Label(store.text("学习记录", "Learning records"), systemImage: "calendar")
            }.buttonStyle(DQButtonStyle())
            journal
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(DQStyle.canvas)
            .confirmationDialog(store.text("删除这条记录？", "Delete this entry?"),
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { entry in
                Button(store.text("删除", "Delete"), role: .destructive) { store.deleteGoalNote(entry.id, goalID: goalID) }
            }
            .confirmationDialog(store.text("放弃未提交的进展记录？", "Discard unsaved progress note?"),
                                isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(store.text("放弃", "Discard"), role: .destructive) { dismiss() }
                Button(store.text("继续编辑", "Keep editing"), role: .cancel) { }
            }
    }

    private var journal: some View {
        VStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 8) {
                QuickNoteMarkdownEditor(
                    text: note,
                    placeholder: store.text("记录阶段性进展或复盘…", "Log progress or reflections…"),
                    fontSize: 13,
                    lineSpacing: 4,
                    contentInset: NSSize(width: 6, height: 6),
                    previewHorizontalPadding: 8,
                    previewVerticalPadding: 8,
                    focusBridge: focusBridge,
                    isEditing: $isEditingBody,
                    autoFocusWhenEditing: false,
                    finishOnEscape: false,
                    finishOnWindowResignKey: false,
                    accessibilityLabelText: store.text("目标进展", "Goal progress"),
                    onTextChange: { note = $0 }
                )
                .frame(height: 84)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(DQStyle.line).allowsHitTesting(false))
                Button(store.text("添加记录", "Add entry")) {
                    if store.addGoalNote(goalID, content: note) {
                        note = ""
                        isEditingBody = true
                    }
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
                            if !entry.content.isEmpty {
                                InterviewMarkdownView(text: entry.content, fontSize: 13)
                                    .textSelection(.enabled)
                            }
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
