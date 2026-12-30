import SwiftUI

/// Holds editable backfill state for a past day directly inside the main TaskListView.
struct InlineBackfillDraft {
    struct OptionInputs {
        let options: [TaskOption]
        var amounts: [UUID: String]
        var unassigned: String?
        var edited = false

        var values: [UUID: Int] { amounts.compactMapValues(InlineBackfillDraft.amount(from:)) }

        var total: Int? {
            let values = values
            guard values.count == amounts.count,
                  let remainder = InlineBackfillDraft.amount(from: unassigned ?? "") else { return nil }
            return values.values.reduce(remainder, +)
        }
    }

    let date: Date
    let record: DayLearningRecord
    var inputs: [UUID: String] = [:]
    var optionInputs: [UUID: OptionInputs] = [:]
    var selectedOptions: [UUID: UUID] = [:]
    var notes: [UUID: String] = [:]
    var creditLegacyCarry = false
    var dirty = false

    static func amount(from text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return 0 }
        guard let amount = Int(trimmed), (0...1_000_000).contains(amount) else { return nil }
        return amount
    }

    var valid: Bool {
        !record.tasks.isEmpty &&
        notes.values.allSatisfy { $0.count <= 10_000 } &&
        inputs.values.allSatisfy { Self.amount(from: $0) != nil } &&
        optionInputs.values.allSatisfy {
            guard $0.edited else { return true }
            return $0.total.map { $0 <= 1_000_000 } ?? false
        }
    }

    @MainActor
    static func load(on date: Date, from store: QuotaStore) -> InlineBackfillDraft {
        store.advanceDay(to: Date())
        let record = store.learningRecord(on: date)
        var draft = InlineBackfillDraft(date: date, record: record)
        for row in record.tasks {
            let options = store.data.backfillOptions(for: row)
            if options.isEmpty {
                draft.inputs[row.id] = record.hasProgress(for: row) ? String(row.completed) : ""
            } else {
                let progress = row.optionProgress(upTo: row.completed)
                let amounts = Dictionary(uniqueKeysWithValues: progress.map { ($0.id, String($0.completed)) })
                let unassigned = row.completed - progress.reduce(0) { $0 + $1.completed }
                draft.optionInputs[row.id] = OptionInputs(
                    options: options,
                    amounts: amounts,
                    unassigned: unassigned > 0 ? String(unassigned) : nil
                )
                draft.selectedOptions[row.id] = options.first?.id
            }
            draft.notes[row.id] = store.note(for: row.id, on: date)?.content ?? ""
        }
        return draft
    }

    func currentCompleted(for row: DayTaskRecord) -> Int {
        if let opt = optionInputs[row.id] {
            return opt.total ?? row.completed
        }
        return Self.amount(from: inputs[row.id] ?? "") ?? 0
    }

    func activeOptionID(for row: DayTaskRecord) -> UUID? {
        guard let opt = optionInputs[row.id] else { return nil }
        if let chosen = selectedOptions[row.id], opt.options.contains(where: { $0.id == chosen }) {
            return chosen
        }
        return opt.options.first?.id
    }

    mutating func stepTask(_ row: DayTaskRecord, delta: Int) {
        if let opt = optionInputs[row.id], let optID = activeOptionID(for: row) {
            if delta < 0 {
                let activeVal = Self.amount(from: opt.amounts[optID] ?? "") ?? 0
                if activeVal > 0 {
                    stepOption(taskID: row.id, optionID: optID, delta: delta)
                    return
                }
                if let rawRem = opt.unassigned, (Self.amount(from: rawRem) ?? 0) > 0 {
                    stepUnassigned(taskID: row.id, delta: delta)
                    return
                }
                if let fallback = opt.options.last(where: { (Self.amount(from: opt.amounts[$0.id] ?? "") ?? 0) > 0 }) {
                    stepOption(taskID: row.id, optionID: fallback.id, delta: delta)
                    return
                }
                return
            }
            stepOption(taskID: row.id, optionID: optID, delta: delta)
            return
        }
        let current = Self.amount(from: inputs[row.id] ?? "") ?? 0
        let next = min(1_000_000, max(0, current + delta))
        inputs[row.id] = String(next)
        dirty = true
    }

    mutating func toggleComplete(_ row: DayTaskRecord) {
        let completed = currentCompleted(for: row)
        let isDone = completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0)
        if let opt = optionInputs[row.id], let optID = activeOptionID(for: row) {
            if isDone {
                for option in opt.options {
                    optionInputs[row.id]?.amounts[option.id] = "0"
                }
                if optionInputs[row.id]?.unassigned != nil {
                    optionInputs[row.id]?.unassigned = "0"
                }
            } else {
                let needed = max(0, row.totalTarget - completed)
                let cur = Self.amount(from: opt.amounts[optID] ?? "") ?? 0
                optionInputs[row.id]?.amounts[optID] = String(min(1_000_000, cur + needed))
            }
            optionInputs[row.id]?.edited = true
            dirty = true
            return
        }
        inputs[row.id] = isDone ? "0" : String(row.totalTarget)
        dirty = true
    }

    mutating func setTask(_ row: DayTaskRecord, value: String) {
        inputs[row.id] = value
        dirty = true
    }

    mutating func stepOption(taskID: UUID, optionID: UUID, delta: Int) {
        let current = Self.amount(from: optionInputs[taskID]?.amounts[optionID] ?? "") ?? 0
        let next = min(1_000_000, max(0, current + delta))
        optionInputs[taskID]?.amounts[optionID] = String(next)
        optionInputs[taskID]?.edited = true
        dirty = true
    }

    mutating func setOption(taskID: UUID, optionID: UUID, value: String) {
        optionInputs[taskID]?.amounts[optionID] = value
        optionInputs[taskID]?.edited = true
        dirty = true
    }

    mutating func stepUnassigned(taskID: UUID, delta: Int) {
        let current = Self.amount(from: optionInputs[taskID]?.unassigned ?? "") ?? 0
        let next = min(1_000_000, max(0, current + delta))
        optionInputs[taskID]?.unassigned = String(next)
        optionInputs[taskID]?.edited = true
        dirty = true
    }

    mutating func setUnassigned(taskID: UUID, value: String) {
        optionInputs[taskID]?.unassigned = value
        optionInputs[taskID]?.edited = true
        dirty = true
    }

    @MainActor
    func save(to store: QuotaStore) -> Bool {
        var amounts: [UUID: Int] = [:]
        for (id, rawText) in inputs {
            let trimmed = rawText.trimmingCharacters(in: .whitespaces)
            if let val = Int(trimmed) {
                amounts[id] = val
            } else if trimmed.isEmpty,
                      let row = record.tasks.first(where: { $0.id == id }),
                      record.hasProgress(for: row) {
                amounts[id] = 0
            }
        }
        var optionAmounts: [UUID: [UUID: Int]] = [:]
        for (id, options) in optionInputs where options.edited {
            amounts[id] = options.total
            optionAmounts[id] = options.values
        }
        return store.supplementProgress(
            on: date,
            amounts: amounts,
            optionAmounts: optionAmounts,
            notes: notes,
            creditLegacyCarry: creditLegacyCarry
        )
    }
}

/// Interactive task row for inline backfill, matching normal TaskRow controls 1-to-1.
struct InlineBackfillTaskRow: View {
    @EnvironmentObject private var store: QuotaStore
    let row: DayTaskRecord
    @Binding var draft: InlineBackfillDraft
    @State private var hovering = false
    @State private var editingProgress = false
    @State private var editingNote = false
    @State private var editingNoteBody = true
    @State private var noteFocusBridge = QuickNoteFocusBridge()

    private var completed: Int { draft.currentCompleted(for: row) }
    private var isDone: Bool { completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0) }
    private var goalMet: Bool { row.totalGoal.map { completed >= $0 } ?? false }
    private var progress: Double {
        if row.totalTarget == 0 { return completed > 0 ? 1 : 0 }
        return min(1, Double(completed) / Double(row.totalTarget))
    }
    private var barTint: Color { goalMet ? DQStyle.success : DQStyle.accent }
    private var unit: String { store.unitLabel(row.unit, countUnit: row.countUnit) }
    private var step: Int { row.unit.incrementStep }
    private var liveTask: LearningTask? { store.tasks.first { $0.id == row.id } }
    private var trimmedNote: String { (draft.notes[row.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasNote: Bool { !trimmedNote.isEmpty }
    private var activeOptionTitle: String? {
        guard let optDraft = draft.optionInputs[row.id],
              let activeID = draft.activeOptionID(for: row) else { return nil }
        return optDraft.options.first(where: { $0.id == activeID })?.title
    }
    private var rowValid: Bool {
        if let optDraft = draft.optionInputs[row.id] {
            return optDraft.total.map { $0 <= 1_000_000 } ?? false
        }
        return InlineBackfillDraft.amount(from: draft.inputs[row.id] ?? "") != nil
    }

    var body: some View {
        HStack(spacing: 12) {
            checkbox
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(row.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isDone ? DQStyle.secondary : DQStyle.ink)
                        .strikethrough(isDone, color: DQStyle.secondary.opacity(0.5))
                        .lineLimit(1)
                    if goalMet {
                        Image(systemName: "star.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(DayStatus.excellent.color)
                            .help(store.text("已达成目标量", "Goal reached"))
                    }
                }
                metadataLine
                if hasNote {
                    Text(DQLinkified.attributed(trimmedNote))
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary.opacity(0.9))
                        .lineLimit(2)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            if let optDraft = draft.optionInputs[row.id], !optDraft.options.isEmpty {
                optionPickerBar(optDraft)
                    .frame(maxWidth: 300, alignment: .trailing)
            }

            progressColumn
                .frame(width: 110, alignment: .trailing)

            quickAdd

            HStack(spacing: 0) {
                Button { editingNote = true } label: {
                    Image(systemName: hasNote ? "note.text" : "square.and.pencil")
                        .font(.system(size: 12))
                        .frame(width: 16, height: 22)
                }
                .buttonStyle(DQIconButtonStyle(active: hasNote))
                .help(hasNote ? String(trimmedNote.prefix(120)) : store.text("添加当天备注", "Add day note"))
                .popover(isPresented: $editingNote, arrowEdge: .bottom) { notePopover }

                Menu { menuItems } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 26, height: 30)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(hovering ? DQStyle.ink : DQStyle.secondary)
                .help(store.text("更多操作", "More actions"))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 62)
        .background(
            RoundedRectangle(cornerRadius: 12).fill(DQStyle.surface)
                .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
        )
        .overlay(alignment: .leading) {
            if isDone {
                Capsule().fill(barTint).frame(width: 3).padding(.vertical, 14).padding(.leading, 1)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(hovering ? DQStyle.accent.opacity(0.32) : DQStyle.accent.opacity(0.18))
                .allowsHitTesting(false)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovering = $0 }
        .contextMenu { menuItems }
    }

    private var quickAdd: some View {
        let label = row.unit == .count ? "+1" : store.text("+5 分钟", "+5 min")
        let addHelp: String = {
            if let optTitle = activeOptionTitle {
                return store.text("\(label) → \(optTitle)（按住 ⌥ 点击减量）", "\(label) → \(optTitle) (Option-click to undo)")
            }
            return store.text("快速增加完成量（按住 ⌥ 点击减量）", "Quickly add progress (Option-click to undo)")
        }()
        let showMinus = hovering && completed > 0
        return HStack(spacing: 4) {
            Button {
                draft.stepTask(row, delta: -step)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                    .frame(width: 22, height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(DQStyle.surface))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DQStyle.line))
            }
            .buttonStyle(.plain)
            .help(store.text("撤回 \(step) \(unit)", "Undo \(step) \(unit)"))
            .opacity(showMinus ? 1 : 0)
            .allowsHitTesting(showMinus)
            .accessibilityHidden(!showMinus)
            QuickAddButton(title: label) {
                if NSEvent.modifierFlags.contains(.option) {
                    guard completed > 0 else { return }
                    draft.stepTask(row, delta: -step)
                } else {
                    draft.stepTask(row, delta: step)
                }
            }
            .help(addHelp)
        }
    }

    @ViewBuilder private var menuItems: some View {
        Button {
            draft.stepTask(row, delta: -step)
        } label: {
            Label(store.text("撤回 \(step) \(unit)", "Undo \(step) \(unit)"), systemImage: "minus.circle")
        }
        .disabled(completed == 0)
        Button { editingProgress = true } label: {
            Label(store.text("输入具体完成量…", "Enter exact amount…"), systemImage: "number")
        }
        Button { editingNote = true } label: {
            Label(store.text("学习备注…", "Learning note…"), systemImage: "note.text")
        }
    }

    private var checkbox: some View {
        Button {
            draft.toggleComplete(row)
        } label: {
            ZStack {
                Circle().stroke(isDone ? barTint : DQStyle.secondary.opacity(0.45), lineWidth: 1.5)
                if isDone {
                    Circle().fill(barTint)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                } else if progress > 0 {
                    Circle().trim(from: 0, to: progress).stroke(DQStyle.accent.opacity(0.7), lineWidth: 2)
                        .rotationEffect(.degrees(-90)).padding(3)
                }
            }
            .frame(width: 20, height: 20)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isDone ? store.text("取消完成", "Mark incomplete") : store.text("一键完成基本量", "Complete baseline"))
    }

    private var metadataLine: some View {
        HStack(spacing: 6) {
            if let liveTask {
                Label(store.categoryName(liveTask.categoryID), systemImage: "folder").lineLimit(1)
            }
            if !row.isRequired {
                Text(store.text("按需完成", "Optional"))
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(DQStyle.canvas))
                    .overlay(Capsule().stroke(DQStyle.line))
            }
            if row.carryOver > 0 {
                Text(store.text("结转 +\(row.carryOver) \(unit)", "+\(row.carryOver) \(unit) carried"))
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(DQStyle.soft))
            }
            if let optDraft = draft.optionInputs[row.id] {
                let parts: [String] = {
                    var list = optDraft.options.compactMap { opt -> String? in
                        let v = optDraft.values[opt.id, default: 0]
                        return v > 0 ? "\(opt.title) \(v)" : nil
                    }
                    if let rawUnassigned = optDraft.unassigned,
                       let rem = InlineBackfillDraft.amount(from: rawUnassigned), rem > 0 {
                        list.append(store.text("未归属 \(rem)", "Unassigned \(rem)"))
                    }
                    return list
                }()
                if !parts.isEmpty {
                    Text(parts.joined(separator: " · "))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(DQStyle.soft))
                }
            }
        }
        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1).labelStyle(CompactLabelStyle())
    }

    private func optionPickerBar(_ optDraft: InlineBackfillDraft.OptionInputs) -> some View {
        let activeID = draft.activeOptionID(for: row)
        return BackfillOptionFlowLayout(spacing: 4) {
            ForEach(optDraft.options) { option in
                let isSelected = option.id == activeID
                Button {
                    draft.selectedOptions[row.id] = option.id
                } label: {
                    Text(option.title)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.secondary)
                        .background(Capsule().fill(isSelected ? DQStyle.soft : DQStyle.canvas))
                        .overlay(Capsule().strokeBorder(isSelected ? DQStyle.accent.opacity(0.35) : DQStyle.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var progressColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Button { editingProgress = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(completed)").font(.system(size: 13, weight: .semibold)).contentTransition(.numericText())
                    Text("/ \(row.totalTarget) \(unit)").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
            .buttonStyle(DQIconButtonStyle()).padding(.trailing, -7)
            .help(store.text("点击输入完成量", "Click to enter progress"))
            .popover(isPresented: $editingProgress, arrowEdge: .bottom) { progressPopover }

            ProgressBar(value: progress, tint: barTint).frame(width: 110)

            if let goal = row.totalGoal {
                Label(store.text("目标 \(goal) \(unit)", "Goal \(goal) \(unit)"), systemImage: "scope")
                    .labelStyle(CompactLabelStyle())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(goalMet ? DayStatus.excellent.color : DQStyle.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private var progressPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.text("完成量", "Progress")).font(.headline)
                Spacer()
                Text(store.text("基本 \(row.totalTarget) \(unit)", "Baseline \(row.totalTarget) \(unit)"))
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }
            if let optDraft = draft.optionInputs[row.id] {
                VStack(spacing: 8) {
                    ForEach(optDraft.options) { option in
                        let optVal = optDraft.values[option.id, default: 0]
                        HStack(spacing: 8) {
                            Text(option.title)
                                .font(.system(size: 12, weight: option.id == draft.activeOptionID(for: row) ? .semibold : .regular))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button { draft.stepOption(taskID: row.id, optionID: option.id, delta: -step) } label: {
                                Image(systemName: "minus").frame(width: 22, height: 22)
                            }.buttonStyle(DQIconButtonStyle()).disabled(optVal == 0)
                            TextField("0", text: Binding(
                                get: { draft.optionInputs[row.id]?.amounts[option.id] ?? "" },
                                set: { draft.setOption(taskID: row.id, optionID: option.id, value: $0) }
                            ))
                            .dqInput().multilineTextAlignment(.center)
                            .frame(width: 64).monospacedDigit()
                            .onSubmit { if rowValid { editingProgress = false } }
                            Button { draft.stepOption(taskID: row.id, optionID: option.id, delta: step) } label: {
                                Image(systemName: "plus").frame(width: 22, height: 22)
                            }.buttonStyle(DQIconButtonStyle())
                        }
                    }
                    if optDraft.unassigned != nil {
                        let remVal = InlineBackfillDraft.amount(from: optDraft.unassigned ?? "") ?? 0
                        Divider()
                        HStack(spacing: 8) {
                            Text(store.text("未归属", "Unassigned"))
                                .font(.system(size: 12)).foregroundStyle(DQStyle.warning)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button { draft.stepUnassigned(taskID: row.id, delta: -step) } label: {
                                Image(systemName: "minus").frame(width: 22, height: 22)
                            }.buttonStyle(DQIconButtonStyle()).disabled(remVal == 0)
                            TextField("0", text: Binding(
                                get: { draft.optionInputs[row.id]?.unassigned ?? "" },
                                set: { draft.setUnassigned(taskID: row.id, value: $0) }
                            ))
                            .dqInput().multilineTextAlignment(.center)
                            .frame(width: 64).monospacedDigit()
                            .onSubmit { if rowValid { editingProgress = false } }
                            Button { draft.stepUnassigned(taskID: row.id, delta: step) } label: {
                                Image(systemName: "plus").frame(width: 22, height: 22)
                            }.buttonStyle(DQIconButtonStyle())
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Button { draft.stepTask(row, delta: -step) } label: {
                        Image(systemName: "minus").frame(width: 24, height: 24)
                    }.buttonStyle(DQIconButtonStyle()).disabled(completed == 0)
                    TextField("0", text: Binding(
                        get: { draft.inputs[row.id] ?? "" },
                        set: { draft.setTask(row, value: $0) }
                    ))
                    .dqInput().multilineTextAlignment(.center)
                    .frame(width: 76).monospacedDigit()
                    .onSubmit { if rowValid { editingProgress = false } }
                    Button { draft.stepTask(row, delta: step) } label: {
                        Image(systemName: "plus").frame(width: 24, height: 24)
                    }.buttonStyle(DQIconButtonStyle())
                    Spacer()
                    if completed < row.totalTarget {
                        Button(store.text("补齐", "Fill")) { draft.setTask(row, value: String(row.totalTarget)) }
                            .buttonStyle(DQButtonStyle())
                    }
                    if let goal = row.totalGoal, completed < goal {
                        Button(store.text("目标 \(goal)", "Goal \(goal)")) { draft.setTask(row, value: String(goal)) }
                            .buttonStyle(DQButtonStyle())
                    }
                }
            }
            if !rowValid {
                FieldError(message: store.text("请输入 0 ~ 1000000 的整数", "Enter a whole number from 0 to 1,000,000"))
            }
            HStack {
                Spacer()
                Button(store.text("完成", "Done")) { editingProgress = false }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(!rowValid)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var notePopover: some View {
        let noteText = draft.notes[row.id] ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            Text(store.text("当天备注", "Day note")).font(.headline)
            QuickNoteMarkdownEditor(
                text: noteText,
                placeholder: store.text("记录当天的学习重点、卡点或参考链接…", "Write takeaways, blockers, or links…"),
                fontSize: 12.5,
                lineSpacing: 3,
                contentInset: NSSize(width: 6, height: 6),
                previewHorizontalPadding: 8,
                previewVerticalPadding: 8,
                focusBridge: noteFocusBridge,
                isEditing: $editingNoteBody,
                autoFocusWhenEditing: true,
                finishOnEscape: false,
                finishOnWindowResignKey: false,
                accessibilityLabelText: store.text("当天备注", "Day note"),
                onTextChange: {
                    draft.notes[row.id] = $0
                    draft.dirty = true
                }
            )
            .frame(height: 110)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line).allowsHitTesting(false))
            if noteText.count > 10_000 {
                FieldError(message: store.text("备注不能超过 10000 字。", "Notes are limited to 10,000 characters."))
            }
            HStack {
                Spacer()
                Button(store.text("完成", "Done")) { editingNote = false }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(noteText.count > 10_000)
            }
        }
        .padding(14)
        .frame(width: 310)
        .onAppear { editingNoteBody = true }
    }
}

private struct BackfillOptionFlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var rows: [(width: CGFloat, height: CGFloat)] = []
        var curW: CGFloat = 0
        var curH: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if curW > 0 && curW + spacing + sz.width > maxW {
                rows.append((curW, curH))
                curW = sz.width
                curH = sz.height
            } else {
                curW = curW > 0 ? curW + spacing + sz.width : sz.width
                curH = max(curH, sz.height)
            }
        }
        if curW > 0 { rows.append((curW, curH)) }
        let totalW = rows.map(\.width).max() ?? 0
        let totalH = rows.reduce(0) { $0 + $1.height } + max(0, CGFloat(rows.count - 1)) * spacing
        return CGSize(width: min(totalW, maxW), height: totalH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(LayoutSubview, CGSize)]] = []
        var curRow: [(LayoutSubview, CGSize)] = []
        var curW: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if curW > 0 && curW + spacing + sz.width > bounds.width {
                rows.append(curRow)
                curRow = [(sub, sz)]
                curW = sz.width
            } else {
                curRow.append((sub, sz))
                curW = curW > 0 ? curW + spacing + sz.width : sz.width
            }
        }
        if !curRow.isEmpty { rows.append(curRow) }
        var y = bounds.minY
        for row in rows {
            let rowW = row.reduce(0) { $0 + $1.1.width } + max(0, CGFloat(row.count - 1)) * spacing
            let rowH = row.map(\.1.height).max() ?? 0
            var x = bounds.maxX - rowW
            for (sub, sz) in row {
                sub.place(at: CGPoint(x: x, y: y + (rowH - sz.height) / 2), proposal: ProposedViewSize(sz))
                x += sz.width + spacing
            }
            y += rowH + spacing
        }
    }
}
