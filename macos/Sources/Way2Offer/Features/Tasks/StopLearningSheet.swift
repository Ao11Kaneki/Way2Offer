import SwiftUI

struct StopLearningSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    let task: LearningTask
    @State private var selection: TaskLearningState = .finished

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("结束重复待办", "Stop recurring task"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Text(task.title).font(.system(size: 14, weight: .medium)).lineLimit(2)
            ChoiceButton(title: store.text("已学完", "Finished learning"), icon: "checkmark.seal",
                         selected: selection == .finished) { selection = .finished }
            ChoiceButton(title: store.text("暂停学习", "Pause learning"), icon: "pause.circle",
                         selected: selection == .paused) { selection = .paused }
            HStack {
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(store.text("确认", "Confirm")) {
                    if store.stopLearning(task.id, as: selection) { dismiss() }
                }.buttonStyle(DQButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }.padding(.top, 4)
        }.padding(24).frame(maxWidth: 620, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
        }.background(DQStyle.canvas).scrollBounceBehavior(.basedOnSize)
    }
}
