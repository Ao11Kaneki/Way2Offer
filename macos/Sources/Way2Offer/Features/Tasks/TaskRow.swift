import SwiftUI

struct TaskRow: View {
    @EnvironmentObject private var store: QuotaStore
    let task: LearningTask
    var isOffPhase: Bool = false
    var visibleIDs: [UUID] = []
    @State private var editingProgress = false
    @State private var progressInput = ""
    @State private var optionInputs: [UUID: String] = [:]
    @State private var confirmDelete = false
    @State private var hovering = false
    @State private var hoveringTitle = false
    @State private var hoveringTotal = false
    @FocusState private var progressFocused: Bool
    @FocusState private var focusedOptionID: UUID?
    private var canRecord: Bool { task.isActionable(on: store.data.currentDay) }
    private var todayNote: TaskNote? { store.note(for: task.id, on: store.data.currentDay) }
    private var hasNote: Bool { todayNote != nil }
    private var unit: String { store.unitLabel(task.unit, countUnit: task.countUnit) }
    private var step: Int { task.unit.incrementStep }
    private var isSubdued: Bool { isOffPhase && !hovering && task.completed == 0 }
    private var barTint: Color { isSubdued ? DQStyle.secondary : (task.goalMet ? DQStyle.success : DQStyle.accent) }
    private var assignedPhaseNames: String {
        guard let ids = task.phaseIDs, !ids.isEmpty else { return "" }
        let names = store.goalPhases.filter { ids.contains($0.id) }.map(\.name)
        return names.joined(separator: " / ")
    }
    private var accumulatedWork: TaskAccumulatedWork { store.accumulatedWork(for: task.id) }
    private var optionBreakdowns: [TaskOptionUnitBreakdown] { store.cachedOptionBreakdowns(for: task.id) }
    private var accumulatedLabel: String {
        let totals = accumulatedWork.totalsByUnit
        guard !totals.isEmpty else { return "0 \(unit)" }
        return totals.map { "\($0.total) \(store.unitLabel($0.unit, countUnit: $0.countUnit))" }.joined(separator: " · ")
    }
    private var hasOptionAccumulatedSection: Bool {
        let hasBreakdownItems = optionBreakdowns.contains { $0.items.contains(where: { $0.total > 0 }) || $0.remainingUnattributed > 0 }
        return (!(task.options ?? []).isEmpty || hasBreakdownItems) && !optionBreakdowns.isEmpty
    }
    private var accumulatedHelpText: String {
        guard hasOptionAccumulatedSection else {
            return store.text("查看累积工作量明细", "View accumulated work details")
        }
        let lines = optionBreakdowns.map { b -> String in
            let u = store.unitLabel(b.unit, countUnit: b.countUnit)
            var parts = b.items.filter { $0.total > 0 }.map { "\($0.title) \($0.total) \(u)" }
            if b.remainingUnattributed > 0 {
                parts.append(store.text("未归属 \(b.remainingUnattributed) \(u)", "Unassigned \(b.remainingUnattributed) \(u)"))
            }
            return parts.joined(separator: " · ")
        }.filter { !$0.isEmpty }
        let suffix = store.text("（点击查看分布或分配历史累计）", " (Click to view or assign)")
        return lines.isEmpty ? store.text("查看累积工作量明细", "View accumulated work details") : lines.joined(separator: "\n") + suffix
    }

    var body: some View {
        HStack(spacing: 10) {
            if visibleIDs.count > 1 {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DQStyle.secondary.opacity(hovering ? 0.65 : 0))
                    .frame(width: 10)
                    .help(store.text("拖动调整顺序", "Drag to reorder"))
                    .accessibilityHidden(true)
            }
            checkbox
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(task.title).font(.system(size: isOffPhase ? 13 : 14, weight: isOffPhase ? .medium : .semibold))
                        .foregroundStyle(hoveringTitle ? DQStyle.accent : (task.isDone || isSubdued ? DQStyle.secondary : DQStyle.ink))
                        .underline(hoveringTitle)
                        .strikethrough(task.isDone, color: DQStyle.secondary.opacity(0.5)).lineLimit(1)
                        .contentShape(Rectangle())
                        .onHover { hoveringTitle = $0 }
                        .onTapGesture { store.sheet = .editTask(task.id) }
                        .help("\(store.text("编辑待办", "Edit task")): \(task.title)")
                    if task.goalMet {
                        Image(systemName: "star.circle.fill").font(.system(size: 12)).foregroundStyle(DayStatus.excellent.color)
                            .help(store.text("已达成目标量", "Goal reached"))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                HStack(spacing: 6) {
                    Label(store.categoryName(task.categoryID), systemImage: "folder").lineLimit(1)
                    Text("·")
                    Label(task.daily ? store.text("每天", "Daily") : task.scheduledDate.formatted(.dateTime.month().day().locale(store.language.locale)),
                          systemImage: task.daily ? "repeat" : "calendar")
                    if !canRecord && !task.daily {
                        Text(store.text("未到计划日期", "Scheduled later"))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(DQStyle.canvas))
                            .overlay(Capsule().stroke(DQStyle.line))
                    }
                    if isOffPhase {
                        let label = assignedPhaseNames.isEmpty
                            ? store.text("其他阶段 · 免结转", "Other phase · No carryover")
                            : store.text("\(assignedPhaseNames) · 免结转", "\(assignedPhaseNames) · No carryover")
                        Text(label)
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(DQStyle.soft.opacity(0.8)))
                    } else if !task.isRequired {
                        Text(store.text("按需完成", "Optional"))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(DQStyle.canvas))
                            .overlay(Capsule().stroke(DQStyle.line))
                    }
                    if task.carryOver > 0 {
                        Text(store.text("结转 +\(task.carryOver) \(unit)", "+\(task.carryOver) \(unit) carried"))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(DQStyle.soft))
                    }
                    if let amount = task.activeAdvance, amount > 0 {
                        Label(store.text("昨日预付 \(amount) \(unit)", "Prepaid \(amount) \(unit)"), systemImage: "arrow.down.forward")
                            .foregroundStyle(DayStatus.excellent.color).fixedSize()
                    }
                    if let amount = task.advanceSent, amount > 0 {
                        Label(store.text("明日预付 \(amount) \(unit)", "Tomorrow +\(amount) \(unit)"), systemImage: "arrow.up.forward")
                            .foregroundStyle(DayStatus.excellent.color).fixedSize()
                    }
                    let optionSummary = task.activeOptionProgress
                    if !optionSummary.isEmpty {
                        Text(optionSummary.map { "\($0.title) \($0.completed)" }.joined(separator: " · "))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(DQStyle.soft))
                            .help(optionSummary.map { "\($0.title) \($0.completed) \(unit)" }.joined(separator: " · "))
                    }
                }.font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1).labelStyle(CompactLabelStyle())
                if let note = todayNote, !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(DQLinkified.attributed(note.content))
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary.opacity(0.9))
                        .lineLimit(2)
                }
            }
            .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
            if task.selectedOption != nil || hasOptionAccumulatedSection {
                VStack(alignment: .trailing, spacing: 4) {
                    if task.selectedOption != nil {
                        TaskOptionsBar(task: task)
                            .frame(maxWidth: 148, alignment: .trailing)
                    }
                    if hasOptionAccumulatedSection {
                        TaskOptionAccumulatedStrip(
                            task: task,
                            work: accumulatedWork,
                            onOpenOverview: { store.sheet = .taskWork(task.id) },
                            onOpenAllocate: { store.sheet = .taskWork(task.id, focus: .allocate) },
                            onOpenMergeUnits: { store.sheet = .taskWork(task.id, focus: .mergeUnits) }
                        )
                        .frame(maxWidth: 210, alignment: .trailing)
                    }
                }
            }
            progressColumn
                .frame(width: 110, alignment: .trailing)
            quickAdd
            HStack(spacing: 0) {
                Button { store.sheet = .taskNote(task.id) } label: {
                    Image(systemName: hasNote ? "note.text" : "square.and.pencil").font(.system(size: 12))
                        .frame(width: 16, height: 22)
                }.buttonStyle(DQIconButtonStyle(active: hasNote))
                    .help(todayNote.map { String($0.content.prefix(120)) } ?? store.text("添加学习备注", "Add a learning note"))
                    .accessibilityLabel(store.text("学习备注", "Learning note"))
                Menu { menuItems } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium)).frame(width: 26, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? DQStyle.hover.opacity(0.6) : .clear))
                        .contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .foregroundStyle(hovering ? DQStyle.ink : DQStyle.secondary)
                    .help(store.text("更多操作", "More actions"))
                    .accessibilityLabel(store.text("更多操作", "More actions"))
            }
        }.padding(.horizontal, 14).padding(.vertical, isOffPhase ? 4 : 6).frame(minHeight: isOffPhase ? 54 : 62)
            .opacity(isSubdued ? 0.82 : 1)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(isOffPhase
                      ? DQStyle.surface.opacity(hovering || task.completed > 0 ? 0.92 : 0.55)
                      : (task.isDone && !hovering ? DQStyle.surface.opacity(0.76) : DQStyle.surface))
                .shadow(color: Color.black.opacity(isOffPhase ? 0 : (hovering ? 0.08 : 0.03)), radius: hovering ? 6 : 2, y: hovering ? 2 : 1))
            .overlay(alignment: .leading) {
                // Accent edge marks finished rows without relying on strikethrough alone.
                if task.isDone {
                    Capsule().fill(barTint).frame(width: 3).padding(.vertical, 14).padding(.leading, 1)
                        .transition(.opacity)
                }
            }
            .overlay {
                if isOffPhase && !hovering {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(DQStyle.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .allowsHitTesting(false)
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(hovering ? DQStyle.accent.opacity(0.45) : DQStyle.line)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onHover { hovering = $0 }
            .contextMenu { menuItems }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .animation(DQStyle.spring, value: task.isDone)
            .animation(DQStyle.spring, value: task.goalMet)
            .confirmationDialog(store.text("删除「\(task.title)」？", "Delete “\(task.title)”?"), isPresented: $confirmDelete) {
                Button(store.text("删除", "Delete"), role: .destructive) {
                    withAnimation(DQStyle.spring) { store.deleteTask(task.id) }
                }
            } message: {
                Text(store.text("该操作无法撤销，历史记录会保留。", "This can't be undone. Past history is kept."))
            }
    }

    private var checkbox: some View {
        Button { withAnimation(DQStyle.spring) { store.toggleComplete(task) } } label: {
            ZStack {
                Circle().stroke(task.isDone ? barTint : DQStyle.secondary.opacity(hovering ? 0.7 : 0.45), lineWidth: 1.5)
                if task.isDone {
                    Circle().fill(barTint)
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                } else if task.progress > 0 {
                    // Partial progress shows as a ring so the checkbox doubles as a gauge.
                    Circle().trim(from: 0, to: task.progress).stroke(DQStyle.accent.opacity(0.7), lineWidth: 2)
                        .rotationEffect(.degrees(-90)).padding(3)
                }
            }.frame(width: 20, height: 20).frame(width: 28, height: 28).contentShape(Circle())
        }.buttonStyle(.plain).disabled(!canRecord)
            .help(task.isDone ? store.text("撤销完成", "Mark incomplete") : store.text("一键完成", "Mark complete"))
            .accessibilityLabel(task.title)
            .accessibilityValue(task.isDone ? store.text("已完成", "Complete") : store.text("未完成", "Incomplete"))
            .accessibilityAddTraits(.isToggle)
    }

    private var progressColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Button {
                progressInput = String(task.completed)
                if let options = task.options, !options.isEmpty {
                    optionInputs = Dictionary(uniqueKeysWithValues: options.map { ($0.id, String(task.completed(for: $0.id))) })
                } else {
                    optionInputs = [:]
                }
                editingProgress = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(task.completed)").font(.system(size: 13, weight: .semibold)).contentTransition(.numericText())
                    Text("/ \(canRecord ? task.totalTarget : task.target) \(unit)").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }.buttonStyle(DQIconButtonStyle()).padding(.trailing, -7)
                .disabled(!canRecord).help(store.text("点击输入完成量", "Click to enter progress"))
                .popover(isPresented: $editingProgress, arrowEdge: .bottom) { progressPopover }
            ProgressBar(value: task.progress, tint: barTint).frame(width: 110)
            Button { store.sheet = .taskWork(task.id) } label: {
                Text("\(store.text("累计", "Total")) \(accumulatedLabel)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(hoveringTotal ? DQStyle.ink : DQStyle.secondary)
                    .underline(hoveringTotal)
                    .lineLimit(1).minimumScaleFactor(0.75).frame(width: 110, alignment: .trailing)
                    .contentShape(Rectangle())
                    .onHover { hoveringTotal = $0 }
            }.buttonStyle(.plain)
                .help(accumulatedHelpText)
                .accessibilityLabel("\(store.text("累积工作量", "Accumulated work")): \(accumulatedLabel)")
            if let recommendation = task.goalTarget {
                Label(store.text("目标 \(canRecord ? (task.totalGoalTarget ?? recommendation) : recommendation) \(unit)", "Goal \(canRecord ? (task.totalGoalTarget ?? recommendation) : recommendation) \(unit)"),
                      systemImage: "scope")
                    .labelStyle(CompactLabelStyle())
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(task.goalMet ? DayStatus.excellent.color : DQStyle.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private var quickAdd: some View {
        let label = task.unit == .count ? "+1" : store.text("+5 分钟", "+5 min")
        let addHelp: String = {
            if let opt = task.selectedOption {
                return store.text("\(label) → \(opt.title)（按住 ⌥ 点击减量）", "\(label) → \(opt.title) (Option-click to undo)")
            }
            return store.text("快速增加完成量（按住 ⌥ 点击减量）", "Quickly add progress (Option-click to undo)")
        }()
        let showMinus = hovering && canRecord && task.completed > 0
        return HStack(spacing: 4) {
            // Slot is always reserved so +1 never shifts when the minus button fades in.
            Button {
                withAnimation(DQStyle.spring) { store.adjustProgress(task.id, delta: -step) }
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
                    guard task.completed > 0 else { return }
                    withAnimation(DQStyle.spring) { store.adjustProgress(task.id, delta: -step) }
                } else {
                    withAnimation(DQStyle.spring) { store.incrementProgress(task.id) }
                }
            }.disabled(!canRecord)
                .help(addHelp)
        }
    }

    @ViewBuilder private var menuItems: some View {
        Button { store.sheet = .editTask(task.id) } label: { Label(store.text("编辑待办", "Edit task"), systemImage: "pencil") }
        Button { store.sheet = .taskWork(task.id) } label: { Label(store.text("累积工作量…", "Accumulated work…"), systemImage: "sum") }
        Button { store.sheet = .taskNote(task.id) } label: { Label(store.text("学习备注…", "Learning note…"), systemImage: "note.text") }
        if canRecord {
            Button { store.adjustProgress(task.id, delta: -step) } label: {
                Label(store.text("撤回 \(step) \(unit)", "Undo \(step) \(unit)"), systemImage: "minus.circle")
            }.disabled(task.completed == 0)
        }
        if task.daily {
            let advLimit = store.advanceLimit(for: task)
            Button { store.sheet = .advanceTask(task.id) } label: {
                Label(
                    advLimit > 0
                        ? store.text("延顺到明天… (可转 \(advLimit))", "Advance to tomorrow… (\(advLimit))")
                        : store.text("延顺到明天…", "Advance to tomorrow…"),
                    systemImage: "arrowshape.turn.up.right"
                )
            }.disabled(advLimit == 0)
        }
        if task.daily {
            Button { store.sheet = .stopTask(task.id) } label: {
                Label(store.text("结束重复待办…", "Stop recurring task…"), systemImage: "stop.circle")
            }
        }
        Divider()
        Menu(store.text("移动到集合", "Move to collection")) {
            Button(store.text("未分类", "Uncategorized")) { store.moveTask(task.id, to: nil) }.disabled(task.categoryID == nil)
            ForEach(store.categories) { category in
                Button(category.name) { store.moveTask(task.id, to: category.id) }.disabled(task.categoryID == category.id)
            }
        }
        let mergeTargets = store.tasks.filter { $0.isLearningActive && $0.id != task.id }
        Menu {
            ForEach(mergeTargets) { other in
                Button(other.title) { store.sheet = .mergeTasks(task.id, other.id) }
            }
        } label: {
            Label(store.text("合并待办", "Merge task"), systemImage: "arrow.triangle.merge")
        }.disabled(mergeTargets.isEmpty)
        if visibleIDs.count > 1, let idx = visibleIDs.firstIndex(of: task.id) {
            Divider()
            Button { _ = store.moveTaskInOrder(task.id, direction: .up, visibleIDs: visibleIDs) } label: {
                Label(store.text("上移", "Move up"), systemImage: "arrow.up")
            }.disabled(idx == 0)
            Button { _ = store.moveTaskInOrder(task.id, direction: .down, visibleIDs: visibleIDs) } label: {
                Label(store.text("下移", "Move down"), systemImage: "arrow.down")
            }.disabled(idx == visibleIDs.count - 1)
            Button { _ = store.moveTaskInOrder(task.id, direction: .top, visibleIDs: visibleIDs) } label: {
                Label(store.text("置顶", "Move to top"), systemImage: "arrow.up.to.line")
            }.disabled(idx == 0)
            Button { _ = store.moveTaskInOrder(task.id, direction: .bottom, visibleIDs: visibleIDs) } label: {
                Label(store.text("置底", "Move to bottom"), systemImage: "arrow.down.to.line")
            }.disabled(idx == visibleIDs.count - 1)
        }
        Divider()
        Button(role: .destructive) { confirmDelete = true } label: {
            Label(store.text("删除待办", "Delete task"), systemImage: "trash")
        }
    }

    private var parsedInput: Int? {
        if let options = task.options, !options.isEmpty {
            var total = 0
            for option in options {
                let raw = (optionInputs[option.id] ?? "0").trimmingCharacters(in: .whitespaces)
                if raw.isEmpty { continue }
                guard let val = Int(raw), (0...1_000_000).contains(val) else { return nil }
                total += val
                if total > 1_000_000 { return nil }
            }
            return total
        }
        return Int(progressInput.trimmingCharacters(in: .whitespaces)).flatMap { (0...1_000_000).contains($0) ? $0 : nil }
    }
    private func commitProgress() {
        guard let amount = parsedInput else { return }
        if let options = task.options, !options.isEmpty {
            var values: [UUID: Int] = [:]
            for option in options {
                let raw = (optionInputs[option.id] ?? "0").trimmingCharacters(in: .whitespaces)
                values[option.id] = Int(raw) ?? 0
            }
            withAnimation(DQStyle.spring) { store.setOptionProgress(task.id, optionValues: values) }
        } else {
            withAnimation(DQStyle.spring) { store.setProgress(task.id, value: amount) }
        }
        editingProgress = false
    }
    private var progressPopover: some View {
        let options = task.options ?? []
        let hasOptions = !options.isEmpty
        let goalVal = task.totalGoalTarget ?? task.goalTarget
        let curVal = parsedInput ?? task.completed
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.text("完成量", "Progress")).font(.headline)
                Spacer()
                Text(store.text("基本 \(task.totalTarget) \(unit)", "Baseline \(task.totalTarget) \(unit)"))
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }
            if hasOptions {
                VStack(spacing: 8) {
                    ForEach(options) { option in
                        let isSelected = option.id == task.selectedOption?.id
                        let currentVal = Int((optionInputs[option.id] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
                        HStack(spacing: 8) {
                            Text(option.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.ink)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                optionInputs[option.id] = String(max(0, currentVal - step))
                            } label: {
                                Image(systemName: "minus").font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 22)
                            }.buttonStyle(DQIconButtonStyle()).disabled(currentVal == 0)
                            TextField("0", text: Binding(
                                get: { optionInputs[option.id] ?? "0" },
                                set: { optionInputs[option.id] = $0 }
                            ))
                            .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                            .font(.system(size: 13, weight: .medium)).monospacedDigit()
                            .padding(.horizontal, 8).padding(.vertical, 5).frame(width: 58)
                            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(DQStyle.line))
                            .focused($focusedOptionID, equals: option.id)
                            .onSubmit(commitProgress)
                            Button {
                                optionInputs[option.id] = String(min(1_000_000, currentVal + step))
                            } label: {
                                Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 22)
                            }.buttonStyle(DQIconButtonStyle())
                        }
                    }
                }
                HStack(spacing: 6) {
                    Text(store.text("合计 \(parsedInput.map(String.init) ?? "—") / \(task.totalTarget) \(unit)",
                                    "Total \(parsedInput.map(String.init) ?? "—") / \(task.totalTarget) \(unit)"))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                    Spacer()
                    if let selected = task.selectedOption, let sum = parsedInput, sum < task.totalTarget {
                        let currentSel = Int((optionInputs[selected.id] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
                        Button(store.text("补齐基本", "Fill base")) {
                            optionInputs[selected.id] = String(min(1_000_000, currentSel + (task.totalTarget - sum)))
                        }
                        .buttonStyle(DQIconButtonStyle(active: true)).font(.system(size: 11, weight: .medium))
                    }
                    if let selected = task.selectedOption, let g = goalVal, g > task.totalTarget, let sum = parsedInput, sum < g {
                        let currentSel = Int((optionInputs[selected.id] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
                        Button(store.text("目标 \(g)", "Goal \(g)")) {
                            optionInputs[selected.id] = String(min(1_000_000, currentSel + (g - sum)))
                        }
                        .buttonStyle(DQIconButtonStyle()).foregroundStyle(DayStatus.excellent.color).font(.system(size: 11, weight: .medium))
                    }
                }
            } else {
                HStack(spacing: 6) {
                    Button { progressInput = String(max(0, curVal - step)) } label: {
                        Image(systemName: "minus").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 22)
                    }.buttonStyle(DQIconButtonStyle()).disabled(curVal <= 0)
                    TextField("0", text: $progressInput).dqInput().focused($progressFocused)
                        .onSubmit(commitProgress).monospacedDigit()
                    Text(unit).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                HStack(spacing: 6) {
                    ForEach(task.unit == .count ? [1, 5, 10] : [5, 15, 30], id: \.self) { amount in
                        Button("+\(amount)") { progressInput = String(min(1_000_000, curVal + amount)) }
                            .buttonStyle(DQIconButtonStyle()).font(.system(size: 11, weight: .medium))
                    }
                    Spacer()
                    if curVal < task.totalTarget {
                        Button(store.text("填满", "Fill")) { progressInput = String(task.totalTarget) }
                            .buttonStyle(DQIconButtonStyle(active: true)).font(.system(size: 11, weight: .medium))
                    }
                    if let g = goalVal, g > task.totalTarget, curVal < g {
                        Button(store.text("目标 \(g)", "Goal \(g)")) { progressInput = String(g) }
                            .buttonStyle(DQIconButtonStyle()).foregroundStyle(DayStatus.excellent.color).font(.system(size: 11, weight: .medium))
                    }
                }
            }
            if parsedInput == nil {
                FieldError(message: store.text("请输入 0 ~ 1000000 的整数", "Enter a whole number from 0 to 1,000,000"))
            }
            HStack {
                Spacer()
                Button(store.text("取消", "Cancel")) { editingProgress = false }.buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(store.text("保存", "Save"), action: commitProgress)
                    .buttonStyle(DQButtonStyle(prominent: true)).disabled(parsedInput == nil)
                    .keyboardShortcut("s", modifiers: .command)
            }
        }.padding(16).frame(width: hasOptions ? 296 : 262)
            .onAppear {
                if hasOptions {
                    focusedOptionID = task.selectedOption?.id ?? options.first?.id
                } else {
                    progressFocused = true
                }
            }
    }
}

struct QuickAddButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    @State private var pulses = 0
    var body: some View {
        Button { pulses += 1; action() } label: {
            Text(title).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering && isEnabled ? Color.white : DQStyle.accent)
                .frame(width: 58, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(hovering && isEnabled ? DQStyle.accent : DQStyle.soft))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(PressScaleStyle())
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .sensoryFeedback(.increase, trigger: pulses)
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Tighter icon/title spacing for dense metadata lines.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}
