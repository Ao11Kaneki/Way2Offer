import SwiftUI

struct GoalsView: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var showCompleted = false
    @State private var pendingDelete: LearningGoal?
    @State private var pendingComplete: LearningGoal?
    @State private var inspectedGoalID: UUID?
    private var visible: [LearningGoal] { store.goals.filter { $0.isComplete == showCompleted } }
    private var inspectedGoal: LearningGoal? {
        if let id = inspectedGoalID, let found = visible.first(where: { $0.id == id }) { return found }
        if !showCompleted, let active = store.activeGoal, visible.contains(where: { $0.id == active.id }) { return active }
        return visible.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: store.text("学习目标", "Learning goals"),
                       subtitle: store.text("\(store.goals.filter { !$0.isComplete }.count) 个进行中 · \(store.goals.filter(\.isComplete).count) 个已完成",
                                            "\(store.goals.filter { !$0.isComplete }.count) active · \(store.goals.filter(\.isComplete).count) completed")) {
                HStack(spacing: 10) {
                    DQSegmented(selection: $showCompleted, options: [(false, store.text("进行中", "Active")), (true, store.text("已完成", "Completed"))])
                    QuickNoteEntryButton()
                    Button { store.sheet = .newGoal } label: {
                        Label(store.text("新建目标", "New goal"), systemImage: "plus")
                    }.buttonStyle(DQButtonStyle(prominent: true))
                        .help(store.text("新建目标 (⌥⌘N)", "New goal (⌥⌘N)"))
                }
            }
            ScrollView {
                if visible.isEmpty {
                    EmptyState(
                        icon: "scope",
                        title: showCompleted ? store.text("暂无已完成目标", "No completed goals") : store.text("设定下一个学习目标", "Set your next learning goal"),
                        button: showCompleted ? nil : store.text("新建目标", "New goal"),
                        action: showCompleted ? nil : { store.sheet = .newGoal }
                    )
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                            ForEach(visible) { goal in goalCard(goal) }
                        }.padding(1)
                        if let inspected = inspectedGoal {
                            GoalPhaseDashboard(goal: inspected)
                        }
                    }
                }
            }
        }.padding(22).frame(maxWidth: 1080).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .confirmationDialog(store.text("删除目标「\(pendingDelete?.title ?? "")」？", "Delete “\(pendingDelete?.title ?? "")”?"),
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { goal in
                Button(store.text("删除目标及其数据", "Delete goal and its data"), role: .destructive) { store.deleteGoal(goal.id) }
            } message: { _ in
                Text(store.text("此目标内的待办、学习记录和备注会一并删除，无法撤销。", "This deletes the goal's tasks, learning history and notes. This cannot be undone."))
            }
            .confirmationDialog(store.text("完成目标「\(pendingComplete?.title ?? "")」？", "Complete “\(pendingComplete?.title ?? "")”?"),
                                isPresented: Binding(get: { pendingComplete != nil }, set: { if !$0 { pendingComplete = nil } }), presenting: pendingComplete) { goal in
                Button(store.text("完成目标", "Complete goal")) { store.completeGoal(goal.id) }
            } message: { _ in
                Text(store.text("保留全部学习记录，停止此目标后续的每日任务与结转。", "Keep all learning records and stop future daily quotas and carryover for this goal."))
            }
    }

    private func goalCard(_ goal: LearningGoal) -> some View {
        GoalCardView(
            goal: goal,
            workspace: store.data.workspace(for: goal.id),
            selected: goal.id == store.activeGoal?.id,
            inspected: goal.id == inspectedGoal?.id,
            onInspect: { inspectedGoalID = goal.id },
            onComplete: { pendingComplete = goal },
            onDelete: { pendingDelete = goal }
        )
    }
}

private struct GoalCardView: View {
    @EnvironmentObject private var store: QuotaStore
    let goal: LearningGoal
    let workspace: WorkspaceData?
    let selected: Bool
    let inspected: Bool
    let onInspect: () -> Void
    let onComplete: () -> Void
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: goal.isComplete ? "checkmark.seal.fill" : "scope")
                    .font(.system(size: 19, weight: .medium)).foregroundStyle(goal.isComplete ? DQStyle.success : DQStyle.accent)
                    .frame(width: 36, height: 36).background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(goal.title).font(.system(size: 16, weight: .semibold)).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if selected && !goal.isComplete {
                        HStack(spacing: 4) {
                            Circle().fill(DQStyle.accent).frame(width: 5, height: 5)
                            Text(store.text("当前目标", "Active goal"))
                                .font(.system(size: 10, weight: .semibold)).foregroundStyle(DQStyle.accent)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.accent.opacity(0.14), in: Capsule())
                    }
                }.padding(.top, 2)
                Menu {
                    Button { store.sheet = .editGoal(goal.id) } label: { Label(store.text("编辑", "Edit"), systemImage: "pencil") }
                    if !goal.isComplete {
                        Button(action: onComplete) { Label(store.text("完成目标", "Complete goal"), systemImage: "checkmark.seal") }
                    }
                    Divider()
                    Button(role: .destructive, action: onDelete) { Label(store.text("删除", "Delete"), systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").frame(width: 20, height: 24) }
                    .menuStyle(.borderlessButton).fixedSize().help(store.text("目标操作", "Goal actions"))
            }
            HStack(spacing: 14) {
                Label(store.text("\(workspace?.studiedDayCount ?? 0) 天", "\(workspace?.studiedDayCount ?? 0) days"), systemImage: "calendar")
                Label(store.text("\(workspace?.tasks.filter(\.isLearningActive).count ?? 0) 项待办", "\(workspace?.tasks.filter(\.isLearningActive).count ?? 0) tasks"), systemImage: "checklist")
                if let phase = workspace?.activePhase {
                    Text(phase.name)
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.accent.opacity(0.12), in: Capsule())
                        .lineLimit(1)
                }
            }.font(.system(size: 12)).foregroundStyle(DQStyle.secondary).lineLimit(1)
            Divider().overlay(DQStyle.line)
            HStack {
                Button { store.sheet = .goalRecords(goal.id) } label: {
                    Label(store.text("目标日志", "Goal journal"), systemImage: "text.book.closed")
                }.buttonStyle(DQIconButtonStyle())
                Spacer(minLength: 2)
                if !goal.isComplete {
                    if !selected {
                        Button(store.text("切换进入", "Switch & open")) {
                            store.selectGoal(goal.id)
                        }
                        .buttonStyle(DQButtonStyle())
                    }
                } else {
                    Text(store.text("已完成", "Completed")).font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.success)
                }
            }
        }
        .padding(16)
        .dqCard(radius: 14, fill: selected ? DQStyle.soft.opacity(0.5) : (hovering ? DQStyle.hover.opacity(0.45) : DQStyle.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(inspected ? DQStyle.accent.opacity(0.55) : (hovering ? DQStyle.accent.opacity(0.22) : Color.clear), lineWidth: inspected ? 1.4 : 1)
                .allowsHitTesting(false)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onInspect)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
    }
}
