import SwiftUI

struct TaskHeaderActions: View {
    @EnvironmentObject private var store: QuotaStore
    var body: some View {
        HStack(spacing: 10) {
            if let leave = store.leave(on: Date()) {
                Button { store.cancelLeave(on: Date()) } label: {
                    Label(store.text("撤销今日请假", "Cancel today's leave"), systemImage: "arrow.uturn.backward")
                }.buttonStyle(DQButtonStyle())
                    .help(leave.reason)
            }
            Button { store.sheet = .leave } label: {
                Label(store.text("请假/休息", "Leave / Rest"), systemImage: "cup.and.saucer")
            }.buttonStyle(DQButtonStyle())
            Button { store.sheet = .newTask } label: {
                Label(store.text("新建待办", "New task"), systemImage: "plus")
            }.buttonStyle(DQButtonStyle(prominent: true))
                .help(store.text("新建待办 (⌘N)", "New task (⌘N)"))
        }
        .fixedSize()
    }
}

/// The goal doubles as the page heading and the goal switcher.
struct GoalContextPicker: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var menuAnchor = DQMenuAnchor.Reference()
    @State private var hovering = false
    private var title: String { store.activeGoal?.title ?? store.text("选择目标", "Choose a goal") }
    private let titleTint = DQStyle.adaptive(light: 0x165A9E, dark: 0x8CD3FF)

    var body: some View {
        Button(action: showMenu) {
            HStack(spacing: 8) {
                Image(systemName: "scope")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(
                        LinearGradient(colors: [DQStyle.accentFill, DQStyle.accentFill.opacity(0.75)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Circle()
                    )
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(titleTint)
                    .lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 6).padding(.trailing, 11).padding(.vertical, 3)
            .background(
                LinearGradient(colors: [DQStyle.soft, DQStyle.accent.opacity(hovering ? 0.10 : 0.04)],
                               startPoint: .leading, endPoint: .trailing),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(DQStyle.accent.opacity(hovering ? 0.28 : 0.13)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background {
            DQMenuAnchor(reference: menuAnchor)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .help(store.text("\(title) · 切换学习目标", "\(title) · Switch learning goal"))
    }

    private func showMenu() {
        let activeGoalID = store.activeGoal?.id
        var items = store.goals.filter { !$0.isComplete }.map { goal in
            DQMenuAnchor.Item.action(goal.title, selected: goal.id == activeGoalID) {
                store.selectGoal(goal.id)
            }
        }
        if !items.isEmpty { items.append(.separator) }
        items.append(.action(store.text("新建目标", "New goal")) { store.sheet = .newGoal })
        items.append(.action(store.text("管理目标", "Manage goals")) { store.route = .goals })
        menuAnchor.popUp(items)
    }
}
