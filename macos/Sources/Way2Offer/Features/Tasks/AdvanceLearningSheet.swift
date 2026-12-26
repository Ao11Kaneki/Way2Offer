import SwiftUI

struct AdvanceLearningSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @FocusState private var focused: Bool
    @State private var amount = ""
    @State private var failed = false
    let task: LearningTask

    private var currentTask: LearningTask? { store.tasks.first { $0.id == task.id } }
    private var available: Int { currentTask.map { store.advanceLimit(for: $0) } ?? 0 }
    private var parsedAmount: Int? {
        guard available > 0, let value = Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)),
              value > 0, value <= available else { return nil }
        return value
    }
    private var unit: String { store.unitLabel((currentTask ?? task).unit, countUnit: (currentTask ?? task).countUnit) }
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: store.data.currentDay)! }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("延顺到明天", "Advance to tomorrow"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            Text((currentTask ?? task).title).font(.system(size: 14, weight: .medium)).lineLimit(2)
            HStack {
                Text(store.text("可延顺 \(available) \(unit)", "Available: \(available) \(unit)"))
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Text(tomorrow.formatted(.dateTime.month().day().locale(store.language.locale)))
                    .foregroundStyle(DQStyle.accent)
            }.font(.system(size: 12))
            HStack(spacing: 8) {
                TextField("0", text: $amount).dqInput().focused($focused).onSubmit(save).monospacedDigit()
                Text(unit).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                Button(store.text("全部", "Max")) { amount = String(available) }
                    .buttonStyle(DQIconButtonStyle(active: true)).disabled(available == 0)
            }
            if !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedAmount == nil {
                FieldError(message: available > 0
                           ? store.text("请输入 1 ~ \(available) 的整数。", "Enter a whole number from 1 to \(available).")
                           : store.text("当前无可延顺量。", "No amount available to advance."))
            }
            if failed {
                Text(store.text("任务已更新，请检查可延顺数量。", "Task updated. Check the available amount."))
                    .font(.system(size: 12)).foregroundStyle(.red)
            }
            Spacer(minLength: 0)
            HStack {
                Button(store.text("取消", "Cancel")) { dismiss() }.buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(store.text("确认延顺", "Advance"), action: save)
                    .buttonStyle(DQButtonStyle(prominent: true)).disabled(parsedAmount == nil)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DQStyle.canvas)
        .onAppear { store.advanceDay(to: Date()); amount = String(available); focused = true }
    }

    private func save() {
        guard let parsedAmount else { return }
        guard store.advanceToNextDay(task.id, amount: parsedAmount) else { failed = true; return }
        store.postToast(store.text("已延顺 \(parsedAmount) \(unit) 到明天", "Advanced \(parsedAmount) \(unit) to tomorrow"))
        dismiss()
    }
}
