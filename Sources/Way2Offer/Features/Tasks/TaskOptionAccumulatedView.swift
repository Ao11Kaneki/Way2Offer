import SwiftUI

enum DQOptionPalette {
    static let colors: [Color] = [
        DQStyle.accent,
        DQStyle.success,
        DQStyle.warning,
        DQStyle.adaptive(light: 0x6A5ACD, dark: 0x9B8AFB),
        DQStyle.adaptive(light: 0xC25E7A, dark: 0xE68AA5),
        DQStyle.adaptive(light: 0x2F8592, dark: 0x5CC2D0),
        DQStyle.adaptive(light: 0x9C6B30, dark: 0xD9A462),
        DQStyle.adaptive(light: 0x5C7A47, dark: 0x8CB86E),
    ]

    static func color(at index: Int) -> Color {
        colors[abs(index) % colors.count]
    }
}

/// Simple wrapping flow layout for option capsules.
struct DQFlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                maxRowWidth = max(maxRowWidth, x - spacing)
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        maxRowWidth = max(maxRowWidth, max(0, x - spacing))
        return CGSize(width: min(maxWidth, maxRowWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct TaskOptionAccumulatedStrip: View {
    @EnvironmentObject private var store: QuotaStore
    let task: LearningTask
    let work: TaskAccumulatedWork
    let onOpenOverview: () -> Void
    let onOpenAllocate: () -> Void
    let onOpenMergeUnits: () -> Void

    private var primaryBreakdown: TaskOptionUnitBreakdown? {
        let currentKey = TaskWorkUnitTotal(unit: task.unit, countUnit: task.countUnit, total: 0).id
        return work.optionBreakdowns.first { $0.id == currentKey } ?? work.optionBreakdowns.first
    }

    var body: some View {
        if let breakdown = primaryBreakdown {
            let hasOptions = !(task.options ?? []).isEmpty
            let showUnassigned = breakdown.remainingUnattributed > 0 && hasOptions
            let nonZero = breakdown.items.enumerated().filter { $0.element.total > 0 }
            let extraUnits = max(0, work.optionBreakdowns.count - 1)
            let multiUnit = extraUnits > 0
            let unit = store.unitLabel(breakdown.unit, countUnit: breakdown.countUnit)

            ViewThatFits(in: .horizontal) {
                stripRow(nonZero: nonZero, limit: showUnassigned ? 2 : 3, breakdown: breakdown,
                         showUnassigned: showUnassigned, extraUnits: extraUnits, multiUnit: multiUnit, unit: unit)
                stripRow(nonZero: nonZero, limit: showUnassigned ? 1 : 2, breakdown: breakdown,
                         showUnassigned: showUnassigned, extraUnits: extraUnits, multiUnit: multiUnit, unit: unit)
                stripRow(nonZero: nonZero, limit: showUnassigned ? 0 : 1, breakdown: breakdown,
                         showUnassigned: showUnassigned, extraUnits: extraUnits, multiUnit: multiUnit, unit: unit)
                compactFallback(nonZeroCount: nonZero.count, breakdown: breakdown,
                                showUnassigned: showUnassigned, extraUnits: extraUnits, unit: unit)
            }
        }
    }

    @ViewBuilder
    private func stripRow(
        nonZero: [(offset: Int, element: TaskOptionBreakdownItem)],
        limit: Int,
        breakdown: TaskOptionUnitBreakdown,
        showUnassigned: Bool,
        extraUnits: Int,
        multiUnit: Bool,
        unit: String
    ) -> some View {
        let visible = Array(nonZero.prefix(limit))
        let overflow = max(0, nonZero.count - visible.count)
        HStack(spacing: 5) {
            ForEach(visible, id: \.element.id) { index, item in
                Button(action: onOpenOverview) {
                    HStack(spacing: 3.5) {
                        Circle().fill(DQOptionPalette.color(at: index)).frame(width: 4.5, height: 4.5)
                        Text(item.title).foregroundStyle(DQStyle.secondary).lineLimit(1)
                        Text(multiUnit ? "\(item.total)\(unit)" : "\(item.total)")
                            .fontWeight(.semibold).monospacedDigit().foregroundStyle(DQStyle.ink.opacity(0.9))
                    }
                    .font(.system(size: 10))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(DQStyle.canvas.opacity(0.75), in: Capsule())
                    .overlay(Capsule().stroke(DQStyle.line.opacity(0.85), lineWidth: 0.75))
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .help("\(item.title) \(item.total) \(unit)")
            }
            if showUnassigned {
                Button(action: onOpenAllocate) {
                    HStack(spacing: 3.5) {
                        Circle().strokeBorder(DQStyle.warning, lineWidth: 1).frame(width: 4.5, height: 4.5)
                        Text(store.text("未归属", "Unassigned")).foregroundStyle(DQStyle.warning)
                        Text(multiUnit ? "\(breakdown.remainingUnattributed)\(unit)" : "\(breakdown.remainingUnattributed)")
                            .fontWeight(.semibold).monospacedDigit().foregroundStyle(DQStyle.warning)
                    }
                    .font(.system(size: 10))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(DQStyle.warning.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(DQStyle.warning.opacity(0.55), style: StrokeStyle(lineWidth: 0.85, dash: [3, 2])))
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .help(store.text("点击将 \(breakdown.remainingUnattributed) \(unit)历史累计分配到各选项",
                                 "Click to assign \(breakdown.remainingUnattributed) \(unit) to options"))
            }
            if overflow > 0 || extraUnits > 0 {
                Button(action: overflow > 0 ? onOpenOverview : onOpenMergeUnits) {
                    let badge = overflow > 0
                        ? "+\(overflow)"
                        : store.text("+\(extraUnits)单位", "+\(extraUnits)u")
                    Text(badge)
                        .font(.system(size: 9.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(DQStyle.canvas.opacity(0.75), in: Capsule())
                        .overlay(Capsule().stroke(DQStyle.line.opacity(0.85), lineWidth: 0.75))
                        .fixedSize()
                }
                .buttonStyle(.plain)
                .help(overflow > 0
                      ? store.text("查看全部选项累计", "View all option totals")
                      : store.text("点击合并多单位累计", "Click to merge multiple units"))
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func compactFallback(
        nonZeroCount: Int,
        breakdown: TaskOptionUnitBreakdown,
        showUnassigned: Bool,
        extraUnits: Int,
        unit: String
    ) -> some View {
        Button(action: showUnassigned && nonZeroCount == 0 ? onOpenAllocate : onOpenOverview) {
            let label = showUnassigned && nonZeroCount == 0
                ? store.text("未归属 \(breakdown.remainingUnattributed)", "Unassigned \(breakdown.remainingUnattributed)")
                : store.text("\(nonZeroCount) 项\(extraUnits > 0 ? " · \(extraUnits + 1)单位" : "")",
                             "\(nonZeroCount) opts")
            Text(label)
                .font(.system(size: 10, weight: .medium)).monospacedDigit()
                .foregroundStyle(showUnassigned && nonZeroCount == 0 ? DQStyle.warning : DQStyle.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background((showUnassigned && nonZeroCount == 0 ? DQStyle.warning.opacity(0.08) : DQStyle.canvas.opacity(0.75)), in: Capsule())
                .overlay(Capsule().stroke(showUnassigned && nonZeroCount == 0 ? DQStyle.warning.opacity(0.55) : DQStyle.line.opacity(0.85), lineWidth: 0.75))
                .fixedSize()
        }
        .buttonStyle(.plain)
        .help(store.text("查看选项累计（\(unit)）", "View option totals (\(unit))"))
    }
}

struct TaskOptionProportionalBar: View {
    let breakdown: TaskOptionUnitBreakdown

    var body: some View {
        GeometryReader { geo in
            let total = max(1, breakdown.total)
            let segments: [(id: String, amount: Int, color: Color)] = {
                var list: [(String, Int, Color)] = []
                for (idx, item) in breakdown.items.enumerated() where item.total > 0 {
                    list.append((item.id, item.total, DQOptionPalette.color(at: idx)))
                }
                if breakdown.remainingUnattributed > 0 {
                    list.append(("__unattributed", breakdown.remainingUnattributed, DQStyle.line))
                }
                return list
            }()
            HStack(spacing: segments.count > 1 ? 1.5 : 0) {
                ForEach(segments, id: \.id) { seg in
                    let fraction = CGFloat(seg.amount) / CGFloat(total)
                    Rectangle()
                        .fill(seg.color)
                        .frame(width: max(3, geo.size.width * fraction))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DQStyle.track)
            .clipShape(Capsule())
        }
        .frame(height: 6)
    }
}

struct TaskOptionAllocationEditor: View {
    @EnvironmentObject private var store: QuotaStore
    let task: LearningTask
    let breakdown: TaskOptionUnitBreakdown
    let onCancel: () -> Void
    let onSaved: () -> Void

    @State private var inputs: [UUID: String]

    init(task: LearningTask, breakdown: TaskOptionUnitBreakdown, onCancel: @escaping () -> Void, onSaved: @escaping () -> Void) {
        self.task = task
        self.breakdown = breakdown
        self.onCancel = onCancel
        self.onSaved = onSaved
        let options = task.options ?? []
        var initial: [UUID: String] = [:]
        for opt in options {
            let total = breakdown.items.first(where: { $0.optionID == opt.id })?.total ?? 0
            initial[opt.id] = String(total)
        }
        _inputs = State(initialValue: initial)
    }

    private var options: [TaskOption] { task.options ?? [] }
    private var unit: String { store.unitLabel(breakdown.unit, countUnit: breakdown.countUnit) }
    private var step: Int { breakdown.unit.incrementStep }

    private func recordedFloor(for optionID: UUID) -> Int {
        breakdown.items.first(where: { $0.optionID == optionID })?.recorded ?? 0
    }

    private var parsedTotals: [UUID: Int]? {
        var result: [UUID: Int] = [:]
        for opt in options {
            let raw = (inputs[opt.id] ?? "0").trimmingCharacters(in: .whitespaces)
            if raw.isEmpty { result[opt.id] = 0; continue }
            guard let val = Int(raw), (0...1_000_000).contains(val) else { return nil }
            result[opt.id] = val
        }
        return result
    }

    private var belowFloorOption: (title: String, floor: Int)? {
        guard let totals = parsedTotals else { return nil }
        for opt in options {
            let floor = recordedFloor(for: opt.id)
            if (totals[opt.id] ?? 0) < floor { return (opt.title, floor) }
        }
        return nil
    }

    private var parsedAllocations: [UUID: Int]? {
        guard let totals = parsedTotals, belowFloorOption == nil else { return nil }
        var result: [UUID: Int] = [:]
        for opt in options {
            result[opt.id] = max(0, (totals[opt.id] ?? 0) - recordedFloor(for: opt.id))
        }
        return result
    }

    private var allocatedSum: Int { parsedAllocations?.values.reduce(0, +) ?? 0 }
    private var remaining: Int { breakdown.unattributedPool - allocatedSum }
    private var isValid: Bool { parsedAllocations != nil && remaining >= 0 }
    private var hasChanges: Bool {
        guard let allocs = parsedAllocations else { return false }
        return options.contains { opt in
            let current = breakdown.items.first(where: { $0.optionID == opt.id })?.allocated ?? 0
            return (allocs[opt.id] ?? 0) != current
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.text("待分配", "Unassigned"))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Text("\(remaining) \(unit)")
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(remaining < 0 ? DQStyle.danger : (remaining == 0 ? DQStyle.success : DQStyle.accent))
            }
            ProgressBar(
                value: breakdown.unattributedPool > 0 ? min(1, Double(max(0, allocatedSum)) / Double(breakdown.unattributedPool)) : 0,
                tint: remaining < 0 ? DQStyle.danger : (remaining == 0 ? DQStyle.success : DQStyle.accent)
            )
            VStack(spacing: 7) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    let floor = recordedFloor(for: option.id)
                    let currentVal = Int((inputs[option.id] ?? "0").trimmingCharacters(in: .whitespaces)) ?? 0
                    HStack(spacing: 6) {
                        Circle().fill(DQOptionPalette.color(at: index)).frame(width: 6, height: 6)
                        Text(option.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if remaining > 0 {
                            Button(store.text("全归", "All")) {
                                inputs[option.id] = String(max(floor, currentVal) + remaining)
                            }
                            .buttonStyle(DQIconButtonStyle(active: true))
                            .font(.system(size: 10, weight: .medium))
                        }
                        Button {
                            inputs[option.id] = String(max(floor, currentVal - step))
                        } label: {
                            Image(systemName: "minus").font(.system(size: 9.5, weight: .semibold)).frame(width: 16, height: 22)
                        }.buttonStyle(DQIconButtonStyle()).disabled(currentVal <= floor)
                        TextField("0", text: Binding(
                            get: { inputs[option.id] ?? "0" },
                            set: { inputs[option.id] = $0 }
                        ))
                        .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                        .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 4).frame(width: 54)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
                        .onSubmit(commit)
                        Button {
                            let add = min(step, max(0, remaining))
                            if add > 0 { inputs[option.id] = String(max(floor, currentVal) + add) }
                        } label: {
                            Image(systemName: "plus").font(.system(size: 9.5, weight: .semibold)).frame(width: 16, height: 22)
                        }.buttonStyle(DQIconButtonStyle()).disabled(remaining <= 0)
                    }
                }
            }
            if parsedTotals == nil {
                FieldError(message: store.text("请输入有效整数", "Enter a whole number"))
            } else if let issue = belowFloorOption {
                FieldError(message: store.text("「\(issue.title)」不能低于已记录的 \(issue.floor) \(unit)",
                                               "“\(issue.title)” cannot be below recorded \(issue.floor) \(unit)"))
            } else if remaining < 0 {
                FieldError(message: store.text("总和超出累计上限", "Total exceeds accumulated work"))
            }
            HStack(spacing: 8) {
                Button(store.text("重置", "Reset")) {
                    for opt in options { inputs[opt.id] = String(recordedFloor(for: opt.id)) }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(allocatedSum == 0)
                Spacer(minLength: 4)
                Button(store.text("取消", "Cancel"), action: onCancel).buttonStyle(DQButtonStyle())
                Button(store.text("保存", "Save"), action: commit)
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(!isValid || !hasChanges)
            }
        }
    }

    private func commit() {
        guard isValid, hasChanges, let allocs = parsedAllocations else { return }
        if store.setOptionAllocations(task.id, unit: breakdown.unit, countUnit: breakdown.countUnit, allocations: allocs) {
            onSaved()
        }
    }
}

struct TaskUnitMergePanel: View {
    @EnvironmentObject private var store: QuotaStore
    let task: LearningTask
    let sources: [TaskWorkUnitTotal]
    let currentTotal: Int
    let onCancel: () -> Void
    let onMerged: () -> Void

    @State private var amounts: [String: String]
    @State private var discarded: Set<String> = []

    init(task: LearningTask, sources: [TaskWorkUnitTotal], currentTotal: Int,
         onCancel: @escaping () -> Void, onMerged: @escaping () -> Void) {
        self.task = task
        self.sources = sources
        self.currentTotal = currentTotal
        self.onCancel = onCancel
        self.onMerged = onMerged
        // Default 1:1 pre-fill so common unit-rename merges take one click.
        _amounts = State(initialValue: Dictionary(uniqueKeysWithValues: sources.map { ($0.id, String($0.total)) }))
    }

    private var targetUnitLabel: String { store.unitLabel(task.unit, countUnit: task.countUnit) }

    private var inputs: [TaskWorkConversionInput]? {
        var result: [TaskWorkConversionInput] = []
        for source in sources {
            if discarded.contains(source.id) {
                result.append(TaskWorkConversionInput(source: source, convertedTotal: 0))
            } else {
                let raw = (amounts[source.id] ?? "").trimmingCharacters(in: .whitespaces)
                guard let val = Int(raw), (0...1_000_000).contains(val) else { return nil }
                result.append(TaskWorkConversionInput(source: source, convertedTotal: val))
            }
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.text("合并历史单位到「\(targetUnitLabel)」", "Merge previous units into “\(targetUnitLabel)”"))
                .font(.system(size: 12, weight: .semibold))
            VStack(spacing: 8) {
                ForEach(sources) { source in
                    let isDiscarded = discarded.contains(source.id)
                    let sourceLabel = store.unitLabel(source.unit, countUnit: source.countUnit)
                    HStack(spacing: 8) {
                        Text("\(source.total) \(sourceLabel)")
                            .font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
                        TextField("0", text: Binding(
                            get: { amounts[source.id] ?? "" },
                            set: { amounts[source.id] = $0 }
                        ))
                        .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                        .font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 4).frame(width: 58)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
                        .disabled(isDiscarded).opacity(isDiscarded ? 0.4 : 1)
                        Text(targetUnitLabel).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                        Toggle(store.text("舍弃", "Discard"), isOn: Binding(
                            get: { isDiscarded },
                            set: { on in if on { discarded.insert(source.id) } else { discarded.remove(source.id) } }
                        ))
                        .toggleStyle(.checkbox).font(.system(size: 11)).fixedSize()
                    }
                }
            }
            if inputs == nil {
                FieldError(message: store.text("请输入有效整数", "Enter a whole number"))
            }
            HStack {
                Text(store.text("合并后累计", "Merged total")).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                Spacer()
                if let inputs {
                    let next = currentTotal + inputs.reduce(0) { $0 + $1.convertedTotal }
                    Text("\(next) \(targetUnitLabel)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                } else {
                    Text("—").foregroundStyle(DQStyle.secondary)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(store.text("取消", "Cancel"), action: onCancel).buttonStyle(DQButtonStyle())
                Button(store.text("合并", "Merge")) {
                    guard let inputs else { return }
                    if store.convertWorkUnits(task.id, conversions: inputs) { onMerged() }
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(inputs == nil)
            }
        }
    }
}
