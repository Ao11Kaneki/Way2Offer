import SwiftUI

struct GoalPhasesBar: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var editingNotePhase: GoalPhase?
    @State private var editingNoteText = ""

    private var orderedPhases: [GoalPhase] {
        let activeID = store.activePhase?.id
        return store.goalPhases.sorted { lhs, rhs in
            let lRank = lhs.id == activeID ? 0 : (lhs.isEnded ? 2 : 1)
            let rRank = rhs.id == activeID ? 0 : (rhs.isEnded ? 2 : 1)
            return lRank < rRank
        }
    }

    var body: some View {
        if !store.goalPhases.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(orderedPhases) { phase in
                        phaseItem(phase)
                    }
                }
                .padding(.vertical, 1)
                .dqHorizontalMouseScroll()
            }
        }
    }

    @ViewBuilder
    private func phaseItem(_ phase: GoalPhase) -> some View {
        let isActive = phase.id == store.activePhase?.id
        let studied = store.cachedStudiedDayCount(for: phase.id)
        if phase.isEnded {
            endedChip(phase, studied: studied)
        } else if isActive {
            activeCard(phase, studied: studied)
        } else {
            pausedCard(phase, studied: studied)
        }
    }

    private func activeCard(_ phase: GoalPhase, studied: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(DQStyle.accent).frame(width: 6, height: 6)
                Text(phase.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DQStyle.ink)
                if let note = phase.trimmedNote {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                }
            }
            Text(activeSubtitle(phase, studied: studied))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DQStyle.accent)
                .monospacedDigit()
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(DQStyle.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.accent.opacity(0.45), lineWidth: 1))
        .contextMenu { phaseMenu(phase, isActive: true) }
        .popover(isPresented: notePopoverBinding(for: phase), arrowEdge: .bottom) {
            noteEditorPopover(for: phase)
        }
        .help(store.text("当前状态 · \(activeSubtitle(phase, studied: studied))",
                         "Current phase · \(activeSubtitle(phase, studied: studied))"))
    }

    private func pausedCard(_ phase: GoalPhase, studied: Int) -> some View {
        PausedPhaseCard(
            name: phase.name,
            note: phase.trimmedNote,
            subtitle: activeSubtitle(phase, studied: studied),
            action: { store.activateGoalPhase(phase.id) }
        )
        .contextMenu { phaseMenu(phase, isActive: false) }
        .popover(isPresented: notePopoverBinding(for: phase), arrowEdge: .bottom) {
            noteEditorPopover(for: phase)
        }
        .help(store.text("点击切换到「\(phase.name)」", "Switch to “\(phase.name)”"))
    }

    private func endedChip(_ phase: GoalPhase, studied: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(DQStyle.secondary.opacity(0.75))
            Text(phase.name)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
            if let note = phase.trimmedNote {
                Text(note)
                    .font(.system(size: 9.5))
                    .foregroundStyle(DQStyle.secondary.opacity(0.85))
                    .lineLimit(1)
            }
            Text(endedDateRange(phase))
                .font(.system(size: 9.5))
                .foregroundStyle(DQStyle.secondary.opacity(0.8))
                .monospacedDigit()
            Text(store.text("已结束", "Ended"))
                .font(.system(size: 9))
                .foregroundStyle(DQStyle.secondary.opacity(0.75))
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(DQStyle.line.opacity(0.55), in: Capsule())
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(DQStyle.soft.opacity(0.55), in: Capsule())
        .overlay(Capsule().stroke(DQStyle.line.opacity(0.7), lineWidth: 0.8))
        .contextMenu { phaseMenu(phase, isActive: false) }
        .popover(isPresented: notePopoverBinding(for: phase), arrowEdge: .bottom) {
            noteEditorPopover(for: phase)
        }
        .help(store.text("\(phase.name)（已结束 · \(endedDateRange(phase)) · 已学 \(studied) 天）",
                         "\(phase.name) (Ended · \(endedDateRange(phase)) · \(studied) study days)"))
    }

    @ViewBuilder
    private func phaseMenu(_ phase: GoalPhase, isActive: Bool) -> some View {
        if !isActive && !phase.isEnded {
            Button { store.activateGoalPhase(phase.id) } label: {
                Label(store.text("切换为此状态", "Switch to this phase"), systemImage: "arrow.triangle.2.circlepath")
            }
        }
        Button {
            editingNoteText = phase.note ?? ""
            editingNotePhase = phase
        } label: {
            Label(store.text("设置备注…", "Set note…"), systemImage: "note.text")
        }
        if !phase.isEnded {
            Button { store.endGoalPhase(phase.id) } label: {
                Label(store.text("标记为已结束", "Mark as ended"), systemImage: "checkmark.circle")
            }
        } else {
            Button { store.reopenGoalPhase(phase.id, activate: true) } label: {
                Label(store.text("重新开启并切换", "Reopen and activate"), systemImage: "arrow.uturn.backward")
            }
        }
        Divider()
        Button { store.route = .goals } label: {
            Label(store.text("在学习目标中管理…", "Manage in Learning goals…"), systemImage: "scope")
        }
    }

    private func notePopoverBinding(for phase: GoalPhase) -> Binding<Bool> {
        Binding(
            get: { editingNotePhase?.id == phase.id },
            set: { if !$0 && editingNotePhase?.id == phase.id { editingNotePhase = nil } }
        )
    }

    private func noteEditorPopover(for phase: GoalPhase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.text("状态备注 · \(phase.name)", "Phase note · \(phase.name)"))
                .font(.system(size: 12.5, weight: .semibold))
            TextField(store.text("简短备注", "Short note"), text: $editingNoteText)
                .dqInput()
                .onSubmit { saveInlineNote(phase.id) }
            HStack {
                if phase.trimmedNote != nil {
                    Button(store.text("清空", "Clear")) {
                        editingNoteText = ""
                        saveInlineNote(phase.id)
                    }
                    .buttonStyle(DQButtonStyle())
                }
                Spacer()
                Button(store.text("取消", "Cancel")) { editingNotePhase = nil }
                    .buttonStyle(DQButtonStyle())
                Button(store.text("保存", "Save")) { saveInlineNote(phase.id) }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(editingNoteText.trimmingCharacters(in: .whitespacesAndNewlines).count > 60)
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(DQStyle.canvas)
    }

    private func saveInlineNote(_ id: UUID) {
        if store.updateGoalPhaseNote(id, note: editingNoteText) {
            editingNotePhase = nil
        }
    }

    private func activeSubtitle(_ phase: GoalPhase, studied: Int) -> String {
        let studiedText = store.text("已学 \(studied) 天", "\(studied)d studied")
        guard let start = phase.startedAt else { return studiedText }
        let dateText = shortDate(start)
        return store.text("\(dateText) 起 · \(studiedText)", "Since \(dateText) · \(studiedText)")
    }

    private func endedDateRange(_ phase: GoalPhase) -> String {
        let start = phase.startedAt.map(shortDate)
        let end = phase.endedAt.map(shortDate)
        if let start, let end { return start == end ? start : "\(start)–\(end)" }
        return end ?? start ?? ""
    }

    private func shortDate(_ date: Date) -> String {
        let currentYear = Calendar.current.component(.year, from: store.data.currentDay)
        let year = Calendar.current.component(.year, from: date)
        if year == currentYear {
            return date.formatted(.dateTime.month(.defaultDigits).day(.defaultDigits).locale(store.language.locale))
        }
        return date.formatted(.dateTime.year().month(.defaultDigits).day(.defaultDigits).locale(store.language.locale))
    }
}

private struct PausedPhaseCard: View {
    let name: String
    let note: String?
    let subtitle: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DQStyle.ink)
                    if let note {
                        Text(note)
                            .font(.system(size: 10))
                            .foregroundStyle(DQStyle.secondary)
                            .lineLimit(1)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(hovering ? DQStyle.hover : DQStyle.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(hovering ? DQStyle.accent.opacity(0.3) : DQStyle.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
