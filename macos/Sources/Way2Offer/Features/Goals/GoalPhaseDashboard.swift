import SwiftUI

struct GoalPhaseDashboard: View {
    @EnvironmentObject private var store: QuotaStore
    let goal: LearningGoal
    @State private var adding = false
    @State private var newName = ""
    @State private var newNote = ""
    @State private var activateNew = true
    @State private var addError = false
    @State private var renamingID: UUID?
    @State private var renameText = ""
    @State private var renameNote = ""
    @State private var renameError = false
    @State private var pendingDelete: GoalPhase?

    private var isEditable: Bool { goal.id == store.activeGoal?.id && !goal.isComplete }
    private var workspace: WorkspaceData? { store.data.workspace(for: goal.id) }
    private var phases: [GoalPhase] { workspace?.phases ?? [] }
    private var activePhaseID: UUID? { workspace?.activePhase?.id }
    private var activePhases: [GoalPhase] {
        phases.filter { !$0.isEnded }.sorted { lhs, rhs in
            (lhs.id == activePhaseID ? 0 : 1) < (rhs.id == activePhaseID ? 0 : 1)
        }
    }
    private var endedPhases: [GoalPhase] { phases.filter(\.isEnded) }

    var body: some View {
        if let workspace {
            let period = workspace.learningPeriod(createdAt: goal.createdAt)
            let totals = goal.id == store.activeGoal?.id ? store.cachedStatusCounts() : workspace.statusCounts()
            VStack(alignment: .leading, spacing: 14) {
                header(period: period, totals: totals)
                if adding && isEditable { addBar }
                if phases.isEmpty {
                    emptyPhases
                } else {
                    if !activePhases.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                            ForEach(activePhases) { phase in
                                activePhaseCard(phase, workspace: workspace)
                            }
                        }
                    }
                    if !endedPhases.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.text("已结束状态", "Ended phases"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(DQStyle.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], spacing: 8) {
                                ForEach(endedPhases) { phase in
                                    endedPhaseChip(phase, workspace: workspace)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .padding(18)
            .dqCard(radius: 14, fill: DQStyle.surface.opacity(0.65))
            .confirmationDialog(store.text("删除状态「\(pendingDelete?.name ?? "")」？", "Delete phase “\(pendingDelete?.name ?? "")”?"),
                                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                presenting: pendingDelete) { phase in
                Button(store.text("删除状态", "Delete phase"), role: .destructive) {
                    store.deleteGoalPhase(phase.id)
                }
            } message: { _ in
                Text(store.text("仅绑定此状态的待办将自动变为“全部状态通用”，历史学习记录不会丢失。",
                                "Tasks bound only to this phase become general. Past records are kept."))
            }
        }
    }

    private func header(period: (start: Date, days: Int), totals: WorkspaceData.StatusCounts) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(store.text("\(goal.title) 学习状态", "\(goal.title) Phases"))
                        .font(.system(size: 15, weight: .semibold))
                    if !isEditable && !goal.isComplete {
                        Text(store.text("只读 · 切换为当前目标后可编辑", "Read-only · Open goal to edit"))
                            .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(DQStyle.soft, in: Capsule())
                    }
                }
                DQFlowLayout(spacing: 8, lineSpacing: 4) {
                    let startStr = period.start.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits).locale(store.language.locale))
                    Text(store.text("自 \(startStr) 起 · 共 \(period.days) 天", "Since \(startStr) · \(period.days)d"))
                    Text("·")
                    Text(store.text("累计已学 \(totals.studied) 天", "\(totals.studied) study days")).foregroundStyle(DQStyle.accent)
                    Text("·")
                    Text(store.text("达标 \(totals.met) · 优秀 \(totals.excellent) · 未达标 \(totals.missed)",
                                    "Met \(totals.met) · Exc \(totals.excellent) · Missed \(totals.missed)"))
                }
                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
            }
            Spacer(minLength: 8)
            if isEditable {
                Button {
                    withAnimation(DQStyle.spring) { adding.toggle(); addError = false }
                } label: {
                    Label(adding ? store.text("收起", "Close") : store.text("新建状态", "New phase"),
                          systemImage: adding ? "xmark" : "plus")
                }
                .buttonStyle(DQButtonStyle())
            }
        }
    }

    private var addBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(store.text("输入自定义状态名（如：实习中、秋招冲刺）", "Custom phase name (e.g. Internship)"), text: $newName)
                    .dqInput()
                    .onSubmit { createPhase() }
                TextField(store.text("备注", "Note"), text: $newNote)
                    .dqInput()
                    .frame(maxWidth: 200)
                    .onSubmit { createPhase() }
            }
            HStack(spacing: 8) {
                Toggle(store.text("立即切换为当前状态", "Activate immediately"), isOn: $activateNew)
                    .toggleStyle(.checkbox).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                Spacer(minLength: 8)
                Button(store.text("添加", "Add")) { createPhase() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if addError {
                FieldError(message: store.text("状态名称不能为空、超过 30 字或重复；备注最多 60 字。", "Name must be 1–30 characters and unique; note up to 60 characters."))
            }
        }
        .padding(12)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line, lineWidth: 1))
    }

    private var emptyPhases: some View {
        HStack(spacing: 12) {
            Image(systemName: "flag.2.crossed").font(.system(size: 18)).foregroundStyle(DQStyle.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.text("尚未设置阶段状态", "No phases yet")).font(.system(size: 13, weight: .medium))
                Text(store.text("按阶段划分待办，非当前阶段自动免结转。",
                                "Bind tasks to phases; off-phase tasks skip carryover."))
                    .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(DQStyle.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }

    private func activePhaseCard(_ phase: GoalPhase, workspace: WorkspaceData) -> some View {
        let isActive = phase.id == activePhaseID
        let stats = workspace.phaseStats(for: phase.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if renamingID == phase.id {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField(store.text("状态名称", "Phase name"), text: $renameText).dqInput()
                                .onSubmit { commitRename(phase.id) }
                            Button(store.text("保存", "Save")) { commitRename(phase.id) }.buttonStyle(DQButtonStyle(prominent: true))
                            Button(store.text("取消", "Cancel")) { renamingID = nil; renameError = false }.buttonStyle(DQButtonStyle())
                        }
                        TextField(store.text("备注", "Note"), text: $renameNote).dqInput()
                            .onSubmit { commitRename(phase.id) }
                        if renameError {
                            FieldError(message: store.text("名称不能为空、超过 30 字或重复；备注最多 60 字。", "Name must be 1–30 unique chars; note up to 60 chars."))
                        }
                    }
                } else {
                    Circle().fill(isActive ? DQStyle.accent : DQStyle.secondary.opacity(0.45)).frame(width: 8, height: 8)
                    Text(phase.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(DQStyle.ink).lineLimit(1)
                    if let note = phase.trimmedNote {
                        Text(note).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                    }
                    if isActive {
                        Text(store.text("当前状态", "Current"))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(DQStyle.accent.opacity(0.14), in: Capsule())
                            .fixedSize()
                    }
                    Spacer(minLength: 4)
                    if isEditable {
                        if !isActive {
                            Button(store.text("切换", "Switch")) { store.activateGoalPhase(phase.id) }
                                .buttonStyle(DQButtonStyle())
                        }
                        Menu {
                            Button { renamingID = phase.id; renameText = phase.name; renameNote = phase.note ?? ""; renameError = false } label: {
                                Label(store.text("编辑名称与备注", "Edit name & note"), systemImage: "pencil")
                            }
                            Button { store.endGoalPhase(phase.id) } label: {
                                Label(store.text("标记为已结束", "Mark as ended"), systemImage: "checkmark.circle")
                            }
                            Divider()
                            Button(role: .destructive) { pendingDelete = phase } label: {
                                Label(store.text("删除状态", "Delete phase"), systemImage: "trash")
                            }
                        } label: { Image(systemName: "ellipsis").frame(width: 22, height: 22) }
                            .menuStyle(.borderlessButton).fixedSize()
                    }
                }
            }

            HStack(spacing: 12) {
                Label(dateLabel(phase), systemImage: "calendar")
                Label(taskCountLabel(stats), systemImage: "checklist")
            }
            .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()

            Divider().overlay(DQStyle.line)

            HStack(spacing: 14) {
                metric(store.text("已学天数", "Studied"), stats.studiedDays, color: DQStyle.accent, big: true)
                Spacer(minLength: 4)
                metric(store.text("达标", "Met"), stats.met, color: DayStatus.complete.color)
                metric(store.text("优秀", "Exc"), stats.excellent, color: DayStatus.excellent.color)
                metric(store.text("未达标", "Miss"), stats.missed, color: DayStatus.missed.color)
                if stats.leave > 0 { metric(store.text("请假", "Leave"), stats.leave, color: DayStatus.leave.color) }
                if stats.rest > 0 { metric(store.text("休息", "Rest"), stats.rest, color: DayStatus.rest.color) }
            }
        }
        .padding(14)
        .dqCard(radius: 12, fill: isActive ? DQStyle.soft.opacity(0.65) : DQStyle.surface)
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(isActive ? DQStyle.accent.opacity(0.45) : DQStyle.line, lineWidth: isActive ? 1.2 : 1)
            .allowsHitTesting(false))
    }

    private func endedPhaseChip(_ phase: GoalPhase, workspace: WorkspaceData) -> some View {
        let stats = workspace.phaseStats(for: phase.id)
        return HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(phase.name).font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                    if let note = phase.trimmedNote {
                        Text(note).font(.system(size: 10)).foregroundStyle(DQStyle.secondary.opacity(0.85)).lineLimit(1)
                    }
                    Text(store.text("已结束", "Ended")).font(.system(size: 9.5))
                        .foregroundStyle(DQStyle.secondary.opacity(0.85))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(DQStyle.line.opacity(0.6), in: Capsule())
                }
                Text("\(dateLabel(phase)) · \(store.text("已学 \(stats.studiedDays) 天", "\(stats.studiedDays)d"))")
                    .font(.system(size: 10)).foregroundStyle(DQStyle.secondary.opacity(0.85)).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            if isEditable {
                Button(store.text("重启", "Reopen")) { store.reopenGoalPhase(phase.id, activate: true) }
                    .buttonStyle(DQIconButtonStyle())
                    .font(.system(size: 10.5))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(DQStyle.line.opacity(0.8), lineWidth: 0.8))
    }

    private func metric(_ label: String, _ value: Int, color: Color, big: Bool = false) -> some View {
        VStack(alignment: big ? .leading : .center, spacing: 2) {
            Text(String(value))
                .font(.system(size: big ? 20 : 14, weight: .semibold, design: .rounded))
                .foregroundStyle(color).monospacedDigit()
            Text(label).font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
        }
    }

    private func dateLabel(_ phase: GoalPhase) -> String {
        let fmt: (Date) -> String = { $0.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits).locale(store.language.locale)) }
        if let start = phase.startedAt, let end = phase.endedAt {
            return start == end ? fmt(start) : "\(fmt(start)) – \(fmt(end))"
        } else if let start = phase.startedAt {
            return store.text("\(fmt(start)) 起", "Since \(fmt(start))")
        }
        return store.text("未开始", "Not started")
    }

    private func taskCountLabel(_ stats: WorkspaceData.PhaseStats) -> String {
        if stats.generalTaskCount > 0 {
            return store.text("\(stats.boundTaskCount) 项专属 · \(stats.generalTaskCount) 项通用",
                              "\(stats.boundTaskCount) bound · \(stats.generalTaskCount) general")
        }
        return store.text("\(stats.boundTaskCount) 项待办", "\(stats.boundTaskCount) tasks")
    }

    private func createPhase() {
        if store.addGoalPhase(name: newName, note: newNote, activate: activateNew) != nil {
            newName = ""; newNote = ""; addError = false; adding = false
        } else {
            addError = true
        }
    }

    private func commitRename(_ id: UUID) {
        if store.updateGoalPhase(id, name: renameText, note: renameNote) {
            renamingID = nil
            renameError = false
        } else {
            renameError = true
        }
    }
}
