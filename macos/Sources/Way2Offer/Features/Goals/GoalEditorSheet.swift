import SwiftUI

struct GoalEditorSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var title: String
    @FocusState private var focused: Bool
    let goal: LearningGoal?

    init(goal: LearningGoal? = nil) {
        self.goal = goal
        _title = State(initialValue: goal?.title ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 10) {
                    FormHeading(title: goal == nil ? store.text("新建目标", "New goal") : store.text("编辑目标", "Edit goal"))
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .buttonStyle(DQIconButtonStyle())
                        .accessibilityLabel(store.text("关闭", "Close"))
                }
                TextField(store.text("例如：后端 / Agent 开发、考研", "e.g. Backend / Agent development"), text: $title)
                    .dqInput().focused($focused).accessibilityLabel(store.text("目标名称", "Goal name"))
                HStack {
                    Spacer()
                    Button(store.text("取消", "Cancel")) { dismiss() }
                        .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                    Button(goal == nil ? store.text("创建", "Create") : store.text("保存", "Save")) {
                        if let goal {
                            if store.renameGoal(goal.id, title: title) { dismiss() }
                        } else { _ = store.addGoal(title: title) }
                    }.buttonStyle(DQButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.count > 120)
                }
            }.padding(24).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }.scrollBounceBehavior(.basedOnSize).onAppear { focused = true }
    }
}
