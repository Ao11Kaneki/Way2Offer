import SwiftUI

struct TaskNoteSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @FocusState private var focused: Bool
    @State private var content = ""
    @State private var day = Date()
    let task: LearningTask
    private var notes: [TaskNote] {
        store.taskNotes.filter { $0.taskID == task.id }.sorted { $0.day > $1.day }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("学习备注", "Learning note"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Text(task.title).font(.system(size: 14, weight: .medium)).lineLimit(2)
            Text(day.formatted(.dateTime.year().month().day().locale(store.language.locale)))
                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            TextEditor(text: $content).font(.system(size: 13))
                .scrollContentBackground(.hidden).focused($focused)
                .padding(8).frame(minHeight: 110, maxHeight: .infinity)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(DQStyle.line).allowsHitTesting(false))
                .accessibilityLabel(store.text("学习备注", "Learning note"))
            if content.count > 10_000 {
                FieldError(message: store.text("备注不能超过 10000 字。", "Notes are limited to 10,000 characters."))
            }
            if !notes.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(notes) { note in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(note.day.formatted(.dateTime.year().month().day().locale(store.language.locale)))
                                    .font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
                                Text(note.content).font(.system(size: 12)).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(maxHeight: 130)
            }
            HStack {
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(store.text("保存", "Save")) {
                    if store.saveNote(for: task.id, content: content, on: day) { dismiss() }
                }.buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut("s", modifiers: .command).disabled(content.count > 10_000)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(DQStyle.canvas)
            .onAppear { content = store.note(for: task.id, on: day)?.content ?? ""; focused = true }
    }
}
