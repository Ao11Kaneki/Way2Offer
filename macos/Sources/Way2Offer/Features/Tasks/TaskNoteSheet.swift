import SwiftUI

struct TaskNoteSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var content = ""
    @State private var originalContent = ""
    @State private var day = Date()
    @State private var confirmDiscard = false
    @State private var isEditingBody = true
    @State private var focusBridge = QuickNoteFocusBridge()
    let task: LearningTask
    private var notes: [TaskNote] {
        store.taskNotes.filter { $0.taskID == task.id }.sorted { $0.day > $1.day }
    }
    private func attemptClose() {
        if content != originalContent { confirmDiscard = true } else { dismiss() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("学习备注", "Learning note"))
                Spacer()
                Button { attemptClose() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Text(task.title).font(.system(size: 14, weight: .medium)).lineLimit(2)
            Text(day.formatted(.dateTime.year().month().day().locale(store.language.locale)))
                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                }
            QuickNoteMarkdownEditor(
                text: content,
                placeholder: store.text("记录今天的学习重点、卡点或参考链接…", "Write takeaways, blockers, or links…"),
                fontSize: 13,
                lineSpacing: 4,
                contentInset: NSSize(width: 8, height: 8),
                previewHorizontalPadding: 10,
                previewVerticalPadding: 10,
                focusBridge: focusBridge,
                isEditing: $isEditingBody,
                autoFocusWhenEditing: true,
                finishOnEscape: false,
                finishOnWindowResignKey: false,
                accessibilityLabelText: store.text("学习备注", "Learning note"),
                onTextChange: { content = $0 }
            )
            .frame(minHeight: 110, maxHeight: .infinity)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(DQStyle.line).allowsHitTesting(false))
            if content.count > 10_000 {
                FieldError(message: store.text("备注不能超过 10000 字。", "Notes are limited to 10,000 characters."))
            }
            if !notes.isEmpty {
                Divider()
                Text(store.text("历史备注", "Previous notes"))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(notes) { note in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(note.day.formatted(.dateTime.year().month().day().locale(store.language.locale)))
                                    .font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
                                InterviewMarkdownView(text: note.content, fontSize: 12)
                                    .textSelection(.enabled)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(maxHeight: 140)
            }
            HStack {
                Button(store.text("取消", "Cancel")) { attemptClose() }
                    .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(store.text("保存", "Save")) {
                    if store.saveNote(for: task.id, content: content, on: day) { dismiss() }
                }.buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut("s", modifiers: .command).disabled(content.count > 10_000)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(DQStyle.canvas)
            .onAppear {
                day = store.data.currentDay
                let loaded = store.note(for: task.id, on: day)?.content ?? ""
                content = loaded
                originalContent = loaded
                isEditingBody = loaded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .confirmationDialog(store.text("放弃未保存的备注？", "Discard unsaved note changes?"),
                                isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(store.text("放弃修改", "Discard"), role: .destructive) { dismiss() }
                Button(store.text("继续编辑", "Keep editing"), role: .cancel) { }
            }
    }
}
