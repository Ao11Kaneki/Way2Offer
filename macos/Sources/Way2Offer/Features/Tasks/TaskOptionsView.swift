import SwiftUI

struct TaskOptionsEditor: View {
    @EnvironmentObject private var store: QuotaStore
    @Binding var draft: TaskDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($draft.options) { $option in
                            let prompt = optionPrompt(for: option.id)
                            HStack(spacing: 6) {
                                TextField(prompt, text: $option.title).dqInput()
                                    .frame(minWidth: 0, maxWidth: .infinity)
                                    .accessibilityLabel(prompt)
                                Button { draft.options.removeAll { $0.id == option.id } } label: {
                                    Image(systemName: "minus.circle")
                                }.buttonStyle(DQIconButtonStyle()).disabled(draft.options.count <= 2)
                                    .help(store.text("移除选项", "Remove option"))
                                    .accessibilityLabel(store.text("移除选项", "Remove option"))
                            }.id(option.id)
                        }
                    }.padding(1)
                }.scrollBounceBehavior(.basedOnSize)
                    .onChange(of: draft.options.count) { oldCount, newCount in
                        if newCount > oldCount, let id = draft.options.last?.id {
                            withAnimation(DQStyle.spring) { proxy.scrollTo(id, anchor: .bottom) }
                        }
                    }
            }
            HStack {
                Button { draft.options.append(TaskOption(title: "")) } label: {
                    Label(store.text("添加选项", "Add option"), systemImage: "plus")
                }.buttonStyle(DQButtonStyle()).disabled(draft.options.count >= 8)
                Spacer(minLength: 4)
                Text("\(draft.options.count) / 8")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(DQStyle.secondary)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func optionPrompt(for id: UUID) -> String {
        switch draft.options.firstIndex(where: { $0.id == id }) {
        case 0: store.text("选项 1", "Option 1")
        case 1: store.text("选项 2", "Option 2")
        default: store.text("选项名称", "Option name")
        }
    }
}

struct TaskOptionsBar: View {
    @EnvironmentObject private var store: QuotaStore
    let task: LearningTask
    @State private var hovering = false
    @State private var menuAnchor = DQMenuAnchor.Reference()

    var body: some View {
        if let options = task.options, let selected = task.selectedOption {
            let selectedCount = task.completed(for: selected.id)
            Button {
                menuAnchor.popUp(options.map { option in
                    let count = task.completed(for: option.id)
                    let label = count > 0 ? "\(option.title) (\(count))" : option.title
                    return .action(label, selected: option.id == selected.id) {
                        _ = store.selectTaskOption(task.id, optionID: option.id)
                    }
                })
            } label: {
                HStack(spacing: 4) {
                    Text(selected.title).lineLimit(1)
                    if selectedCount > 0 {
                        Text("\(selectedCount)")
                            .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 4).padding(.vertical, 0.5)
                            .background(DQStyle.soft, in: Capsule())
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
                .padding(.horizontal, 5)
                .frame(height: 23)
                .background(hovering ? DQStyle.hover : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .background { DQMenuAnchor(reference: menuAnchor).allowsHitTesting(false).accessibilityHidden(true) }
            .help(optionHelpText)
            .disabled(!task.isLearningActive)
            .onHover { hovering = $0 }
        }
    }

    private var optionHelpText: String {
        let breakdown = task.activeOptionProgress
        guard !breakdown.isEmpty else { return store.text("待办选项", "Task option") }
        let unit = store.unitLabel(task.unit, countUnit: task.countUnit)
        let details = breakdown.map { "\($0.title) \($0.completed) \(unit)" }.joined(separator: " · ")
        return "\(store.text("今日进度", "Today")): \(details)"
    }
}
