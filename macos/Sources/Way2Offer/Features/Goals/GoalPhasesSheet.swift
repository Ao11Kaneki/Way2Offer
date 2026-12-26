import SwiftUI

struct GoalPhasesSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var newName = ""
    @State private var newNote = ""
    @State private var activateNew = true
    @State private var addError = false
    @State private var renamingID: UUID?
    @State private var renameText = ""
    @State private var renameNote = ""
    @State private var renameError = false
    @State private var pendingDelete: GoalPhase?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("目标状态管理", "Goal phases"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField(store.text("输入状态名称，如：实习中", "Phase name, e.g. Internship"), text: $newName)
                        .dqInput()
                        .onSubmit { createPhase() }
                    Button(store.text("添加", "Add")) { createPhase() }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                TextField(store.text("备注", "Note"), text: $newNote)
                    .dqInput()
                    .onSubmit { createPhase() }
                Toggle(store.text("创建后立即切换为当前状态", "Switch to new phase immediately"), isOn: $activateNew)
                    .toggleStyle(.checkbox).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                if addError {
                    FieldError(message: store.text("状态名称不能为空、超过 30 字或重复；备注最多 60 字。", "Name must be 1–30 characters and unique; note up to 60 characters."))
                }
            }

            Divider()

            if store.goalPhases.isEmpty {
                Text(store.text("尚未创建状态", "No phases yet"))
                    .font(.system(size: 12.5)).foregroundStyle(DQStyle.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(store.goalPhases) { phase in
                            phaseRow(phase)
                        }
                    }
                    .padding(4)
                }
            }

            HStack {
                Spacer()
                Button(store.text("完成", "Done")) { dismiss() }
                    .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DQStyle.canvas)
        .confirmationDialog(store.text("删除状态「\(pendingDelete?.name ?? "")」？", "Delete phase “\(pendingDelete?.name ?? "")”?"),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            presenting: pendingDelete) { phase in
            Button(store.text("删除状态", "Delete phase"), role: .destructive) {
                store.deleteGoalPhase(phase.id)
            }
        } message: { _ in
            Text(store.text("仅绑定此状态的待办将自动变为“全部状态通用”，学习记录不会丢失。",
                            "Tasks bound only to this phase will become general. Learning history is preserved."))
        }
    }

    private func phaseRow(_ phase: GoalPhase) -> some View {
        let isActive = phase.id == store.activePhase?.id
        let studied = store.cachedStudiedDayCount(for: phase.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if renamingID == phase.id {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField(store.text("状态名称", "Phase name"), text: $renameText)
                                .dqInput()
                                .onSubmit { commitRename(phase.id) }
                            Button(store.text("保存", "Save")) { commitRename(phase.id) }
                                .buttonStyle(DQButtonStyle(prominent: true))
                            Button(store.text("取消", "Cancel")) { renamingID = nil; renameError = false }
                                .buttonStyle(DQButtonStyle())
                        }
                        TextField(store.text("备注", "Note"), text: $renameNote)
                            .dqInput()
                            .onSubmit { commitRename(phase.id) }
                        if renameError {
                            FieldError(message: store.text("名称不能为空、超过 30 字或重复；备注最多 60 字。", "Name must be 1–30 unique chars; note up to 60 chars."))
                        }
                    }
                } else {
                    Text(phase.name).font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(phase.isEnded ? DQStyle.secondary : DQStyle.ink)
                        .lineLimit(1)
                    if let note = phase.trimmedNote {
                        Text(note).font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                    }
                    if isActive {
                        badge(store.text("当前", "Current"), color: DQStyle.accent)
                    } else if phase.isEnded {
                        badge(store.text("已结束", "Ended"), color: DQStyle.secondary)
                    }
                    Spacer(minLength: 4)
                    if !isActive && !phase.isEnded {
                        Button(store.text("切换", "Switch")) { store.activateGoalPhase(phase.id) }
                            .buttonStyle(DQButtonStyle())
                    }
                    if !phase.isEnded {
                        Button(store.text("结束", "End")) { store.endGoalPhase(phase.id) }
                            .buttonStyle(DQButtonStyle())
                    } else {
                        Button(store.text("重启", "Reopen")) { store.reopenGoalPhase(phase.id, activate: true) }
                            .buttonStyle(DQButtonStyle())
                    }
                    Button {
                        renamingID = phase.id
                        renameText = phase.name
                        renameNote = phase.note ?? ""
                        renameError = false
                    } label: { Image(systemName: "pencil").frame(width: 14, height: 14) }
                        .buttonStyle(DQIconButtonStyle())
                        .help(store.text("编辑名称与备注", "Edit name & note"))
                    Button { pendingDelete = phase } label: {
                        Image(systemName: "trash").frame(width: 14, height: 14)
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help(store.text("删除状态", "Delete phase"))
                }
            }
            Text(phaseMeta(phase, studied: studied))
                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
        }
        .padding(12)
        .dqCard(radius: 10, fill: isActive ? DQStyle.soft.opacity(0.6) : DQStyle.surface)
    }

    private func badge(_ title: String, color: Color) -> some View {
        Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func phaseMeta(_ phase: GoalPhase, studied: Int) -> String {
        let studiedText = store.text("已学 \(studied) 天", "\(studied) study days")
        let fmt: (Date) -> String = { $0.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits).locale(store.language.locale)) }
        if let start = phase.startedAt, let end = phase.endedAt {
            return "\(fmt(start)) – \(fmt(end)) · \(studiedText)"
        } else if let start = phase.startedAt {
            return store.text("\(fmt(start)) 起 · \(studiedText)", "Since \(fmt(start)) · \(studiedText)")
        }
        return studiedText
    }

    private func createPhase() {
        if store.addGoalPhase(name: newName, note: newNote, activate: activateNew) != nil {
            newName = ""
            newNote = ""
            addError = false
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
