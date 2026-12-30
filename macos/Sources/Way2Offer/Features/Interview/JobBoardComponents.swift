import AppKit
import SwiftUI

struct FeishuOptionPill: View {
    let label: String
    let palette: JobBoardPalette
    var showDot: Bool = false
    var dotColor: Color? = nil
    var showChevron: Bool = false
    var compact: Bool = false
    var onRemove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: compact ? 4 : 5) {
            if showDot || dotColor != nil {
                Circle()
                    .fill(dotColor ?? palette.dot)
                    .frame(width: compact ? 5.5 : 6, height: compact ? 5.5 : 6)
            }
            Text(label)
                .font(.system(size: compact ? 11.5 : 12, weight: .medium))
                .lineLimit(1)
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .opacity(0.7)
            }
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .opacity(0.65)
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(palette.fg)
        .padding(.horizontal, compact ? 7.5 : 9.5)
        .padding(.vertical, compact ? 3 : 4)
        .background(palette.bg, in: Capsule())
    }
}

struct FeishuLinkPill: View {
    let rawURL: String
    var compact: Bool = true
    @State private var hovering = false

    private var targetURL: URL? { JobBoardSchema.normalizedURL(rawURL) }

    var body: some View {
        if let url = targetURL {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "link")
                        .font(.system(size: 10, weight: .medium))
                    Text(JobBoardSchema.shortURLTitle(rawURL))
                        .font(.system(size: compact ? 11 : 11.5, weight: .medium))
                        .lineLimit(1)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .opacity(0.75)
                }
                .foregroundStyle(DQStyle.accent)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(
                    (hovering ? DQStyle.accent.opacity(0.14) : DQStyle.soft),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .help(url.absoluteString)
            .onHover { hovering = $0 }
        } else {
            Text(rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : rawURL)
                .font(.system(size: 11.5))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
        }
    }
}

struct FeishuColorPickerRow: View {
    @Binding var selectedColor: String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(JobBoardPalette.allCases) { color in
                let isSelected = JobBoardPalette.resolve(selectedColor) == color
                Button {
                    selectedColor = color.rawValue
                } label: {
                    ZStack {
                        Circle().fill(color.bg).frame(width: 20, height: 20)
                        Circle().fill(color.dot).frame(width: 10, height: 10)
                        if isSelected {
                            Circle().strokeBorder(color.fg, lineWidth: 1.75).frame(width: 20, height: 20)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .help(color.label)
            }
        }
    }
}

struct FeishuOptionCellButton: View {
    let selectedOption: JobBoardOption?
    var dotColor: Color? = nil
    let placeholder: String
    let options: [JobBoardOption]
    var allowClear: Bool = true
    var showStagePickerOnCreate: Bool = false
    var triggerOnDoubleClick: Bool = false
    var fillCell: Bool = false
    var outcomeContext: JobBoardSchema.EditableStatusOutcomeContext? = nil
    var onSelectOutcome: ((String?) -> Void)? = nil
    let onSelect: (String?) -> Void
    let onAddOption: ((JobBoardOption) -> Void)?

    @State private var open = false
    @State private var hovering = false
    @State private var newLabel = ""
    @State private var newColor = "blue"
    @State private var newStage = JobBoardStage.inProgress.rawValue

    private var triggerLabel: some View {
        Group {
            if let opt = selectedOption {
                FeishuOptionPill(label: opt.label, palette: opt.palette, dotColor: dotColor, compact: true)
            } else {
                Text(placeholder)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary.opacity(hovering ? 0.9 : 0.6))
                    .padding(.horizontal, 6).padding(.vertical, 3)
            }
        }
        .padding(.horizontal, 2).padding(.vertical, 2)
        .background(hovering ? DQStyle.hover.opacity(0.7) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .frame(maxWidth: fillCell ? .infinity : nil, maxHeight: fillCell ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
    }

    var body: some View {
        Group {
            if triggerOnDoubleClick {
                triggerLabel
                    .onTapGesture(count: 2) { open = true }
                    .help("双击编辑")
            } else {
                Button {
                    open.toggle()
                } label: {
                    triggerLabel
                }
                .buttonStyle(.plain)
            }
        }
        .onHover { hovering = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                if let ctx = outcomeContext, let onSelectOutcome {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(ctx.stageLabel)结果")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                        let items: [(String?, String, JobBoardPalette)] = ctx.isOfferStage
                            ? [
                                (nil, "已获", .green),
                                ("pending", "待审批", .amber),
                                ("pass", "已接受", .green),
                                ("fail", "未过", .red),
                                ("declined", "已拒绝", .gray)
                            ]
                            : (ctx.isAutoAwaiting ? [] : [(nil, "进行中", .gray)]) + [
                                ("pending", "待结果", .amber),
                                ("pass", "通过", .green),
                                ("fail", "挂", .red),
                                ("declined", "已拒绝", .gray)
                            ]
                        FeishuWrapLayout(spacing: 4, lineSpacing: 4) {
                            ForEach(items, id: \.1) { val, title, pal in
                                let active = ctx.effectiveOutcome == val
                                Button {
                                    onSelectOutcome(val)
                                    open = false
                                } label: {
                                    Text(title)
                                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                                        .foregroundStyle(active ? pal.fg : DQStyle.secondary)
                                        .padding(.horizontal, 7.5).padding(.vertical, 3.5)
                                        .background(active ? pal.bg : DQStyle.canvas, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Divider()
                }
                Text(outcomeContext != nil ? "切换阶段" : "选择选项")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if allowClear {
                            Button {
                                onSelect(nil)
                                open = false
                            } label: {
                                HStack {
                                    Text("清空 / 未设置")
                                        .font(.system(size: 12))
                                        .foregroundStyle(DQStyle.secondary)
                                    Spacer()
                                    if selectedOption == nil {
                                        Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                    }
                                }
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(selectedOption == nil ? DQStyle.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(options) { opt in
                            let active = selectedOption?.id == opt.id
                            Button {
                                onSelect(opt.id)
                                open = false
                            } label: {
                                HStack(spacing: 8) {
                                    FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(DQStyle.accent)
                                    }
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(active ? DQStyle.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing, 8)
                }
                .frame(maxHeight: outcomeContext != nil ? 184 : 220)

                if let onAddOption {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("快捷新增选项")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                        HStack(spacing: 6) {
                            TextField("输入新选项名…", text: $newLabel).dqInput()
                            Button("添加") {
                                let clean = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !clean.isEmpty else { return }
                                let opt = JobBoardOption(
                                    id: showStagePickerOnCreate ? "st-\(UUID().uuidString.prefix(6))" : clean,
                                    label: clean,
                                    color: newColor,
                                    stage: showStagePickerOnCreate ? newStage : nil
                                )
                                onAddOption(opt)
                                onSelect(opt.id)
                                newLabel = ""
                                open = false
                            }
                            .buttonStyle(DQButtonStyle(prominent: true))
                            .disabled(newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        FeishuColorPickerRow(selectedColor: $newColor)
                        if showStagePickerOnCreate {
                            HStack(spacing: 6) {
                                Text("漏斗归类").font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                                Picker("漏斗归类", selection: $newStage) {
                                    ForEach(JobBoardStage.allCases) { st in
                                        Text(st.title).tag(st.rawValue)
                                    }
                                }
                                .labelsHidden().pickerStyle(.menu)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(width: 284)
            .background(DQStyle.surface)
        }
    }
}

struct FeishuWrapLayout: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineH: CGFloat = 0
        var usedW: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW {
                x = 0
                y += lineH + lineSpacing
                lineH = 0
            }
            usedW = max(usedW, x + sz.width)
            x += sz.width + spacing
            lineH = max(lineH, sz.height)
        }
        return CGSize(width: usedW, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineH: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX {
                x = bounds.minX
                y += lineH + lineSpacing
                lineH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            lineH = max(lineH, sz.height)
        }
    }
}

struct FeishuMultiOptionPills: View {
    let options: [JobBoardOption]
    var maxWidth: CGFloat? = nil
    var onRemove: ((String) -> Void)? = nil

    private static let measureFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    private static let badgeFont = NSFont.systemFont(ofSize: 11, weight: .medium)

    private static func pillWidth(_ label: String) -> CGFloat {
        ceil((label as NSString).size(withAttributes: [.font: measureFont]).width) + 15.5
    }

    private static func overflowBadgeWidth(_ hiddenCount: Int) -> CGFloat {
        let s = "+\(hiddenCount)" as NSString
        return ceil(s.size(withAttributes: [.font: badgeFont]).width) + 13
    }

    private var splitVisible: ([JobBoardOption], Int) {
        guard let limit = maxWidth, !options.isEmpty else { return (options, 0) }
        let spacing: CGFloat = 4
        let widths = options.map { Self.pillWidth($0.label) }
        let totalAll = widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
        if totalAll <= limit {
            return (options, 0)
        }
        var shown: [JobBoardOption] = []
        var used: CGFloat = 0
        for (idx, opt) in options.enumerated() {
            let w = widths[idx]
            let gap = shown.isEmpty ? 0 : spacing
            let remainingAfter = options.count - (idx + 1)
            let badgeSpace = remainingAfter > 0 ? (spacing + Self.overflowBadgeWidth(remainingAfter)) : 0
            if shown.isEmpty || used + gap + w + badgeSpace <= limit {
                shown.append(opt)
                used += gap + w
            } else {
                break
            }
        }
        return (shown, max(0, options.count - shown.count))
    }

    var body: some View {
        if maxWidth == nil {
            FeishuWrapLayout(spacing: 4, lineSpacing: 4) {
                ForEach(options) { opt in
                    FeishuOptionPill(
                        label: opt.label,
                        palette: opt.palette,
                        compact: true,
                        onRemove: onRemove.map { fn in { fn(opt.id) } }
                    )
                }
            }
        } else {
            let (shown, hiddenCount) = splitVisible
            HStack(spacing: 4) {
                ForEach(shown) { opt in
                    FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                }
                if hiddenCount > 0 {
                    Text("+\(hiddenCount)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(DQStyle.canvas, in: Capsule())
                }
            }
        }
    }
}

struct FeishuMultiOptionCellButton: View {
    let selectedValues: [String]
    let resolvedSelected: [JobBoardOption]
    let placeholder: String
    let options: [JobBoardOption]
    var maxWidth: CGFloat? = nil
    var bordered: Bool = false
    var triggerOnDoubleClick: Bool = false
    var fillCell: Bool = false
    let onChange: ([String]) -> Void
    let onAddOption: ((JobBoardOption) -> Void)?

    @State private var open = false
    @State private var hovering = false
    @State private var newLabel = ""
    @State private var newColor = "blue"

    private var mergedOptions: [JobBoardOption] {
        var list = options
        for sel in resolvedSelected {
            if !list.contains(where: { $0.id == sel.id || $0.label == sel.label }) {
                list.append(sel)
            }
        }
        return list
    }

    private func isSelected(_ opt: JobBoardOption) -> Bool {
        selectedValues.contains { $0 == opt.id || $0 == opt.label }
    }

    private func toggle(_ opt: JobBoardOption) {
        var next = selectedValues
        if isSelected(opt) {
            next.removeAll { $0 == opt.id || $0 == opt.label }
        } else {
            next.append(opt.id)
        }
        onChange(next)
    }

    private var triggerLabel: some View {
        Group {
            if resolvedSelected.isEmpty {
                Text(placeholder)
                    .font(.system(size: bordered ? 13 : 11.5))
                    .foregroundStyle(DQStyle.secondary.opacity(hovering ? 0.9 : 0.6))
                    .padding(.horizontal, bordered ? 10 : 6).padding(.vertical, bordered ? 9.5 : 3)
                    .frame(maxWidth: bordered ? .infinity : nil, minHeight: bordered ? 36 : nil, alignment: .leading)
            } else {
                FeishuMultiOptionPills(options: resolvedSelected, maxWidth: maxWidth)
                    .padding(.horizontal, bordered ? 10 : 2).padding(.vertical, bordered ? 6.5 : 2)
                    .frame(maxWidth: bordered ? .infinity : nil, minHeight: bordered ? 36 : nil, alignment: .leading)
            }
        }
        .background(
            bordered ? DQStyle.surface : (hovering ? DQStyle.hover.opacity(0.7) : .clear),
            in: RoundedRectangle(cornerRadius: bordered ? 9 : 7)
        )
        .overlay(
            RoundedRectangle(cornerRadius: bordered ? 9 : 7)
                .strokeBorder(bordered ? (open ? DQStyle.accent.opacity(0.6) : DQStyle.line) : .clear, lineWidth: (bordered && open) ? 1.5 : 1)
        )
        .frame(maxWidth: (bordered || fillCell) ? .infinity : nil, maxHeight: fillCell ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
    }

    var body: some View {
        let helpText: String = {
            let joined = resolvedSelected.map(\.label).joined(separator: " / ")
            if triggerOnDoubleClick {
                return joined.isEmpty ? "双击选择或新增选项" : "\(joined)（双击编辑）"
            }
            return joined.isEmpty ? "点击选择或新增选项" : joined
        }()
        Group {
            if triggerOnDoubleClick {
                triggerLabel
                    .onTapGesture(count: 2) { open = true }
            } else {
                Button {
                    open.toggle()
                } label: {
                    triggerLabel
                }
                .buttonStyle(.plain)
            }
        }
        .help(helpText)
        .onHover { hovering = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("选择选项")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    if !selectedValues.isEmpty {
                        Button("清空") { onChange([]) }
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            .buttonStyle(.plain)
                    }
                }
                if !resolvedSelected.isEmpty {
                    FeishuMultiOptionPills(options: resolvedSelected, maxWidth: nil) { removeID in
                        if let target = resolvedSelected.first(where: { $0.id == removeID }) {
                            toggle(target)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(mergedOptions) { opt in
                            let active = isSelected(opt)
                            Button { toggle(opt) } label: {
                                HStack(spacing: 8) {
                                    FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(DQStyle.accent)
                                    }
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(active ? DQStyle.hover : .clear, in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing, 8)
                }
                .frame(maxHeight: 205)

                if let onAddOption {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("快捷新增选项").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                        HStack(spacing: 6) {
                            TextField("输入新选项名…", text: $newLabel).dqInput()
                            Button("添加") {
                                let clean = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !clean.isEmpty else { return }
                                let opt = JobBoardOption(id: clean, label: clean, color: newColor)
                                onAddOption(opt)
                                if !isSelected(opt) {
                                    onChange(selectedValues + [opt.id])
                                }
                                newLabel = ""
                            }
                            .buttonStyle(DQButtonStyle(prominent: true))
                            .disabled(newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        FeishuColorPickerRow(selectedColor: $newColor)
                    }
                }
            }
            .padding(14)
            .frame(width: 288)
            .background(DQStyle.surface)
        }
    }
}

struct FeishuColumnResizeHandle: View {
    let currentWidth: CGFloat
    var minWidth: CGFloat = 68
    var maxWidth: CGFloat = 460
    let onLiveChange: (CGFloat) -> Void
    let onCommit: (CGFloat) -> Void
    let onReset: () -> Void

    @State private var hovering = false
    @State private var dragging = false
    @State private var dragStartWidth: CGFloat? = nil
    @State private var cursorPushed = false

    private func setCursor(_ active: Bool) {
        if active && !cursorPushed {
            NSCursor.resizeLeftRight.push()
            cursorPushed = true
        } else if !active && cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
    }

    var body: some View {
        ZStack {
            Color.clear.frame(width: 8)
            Rectangle()
                .fill((hovering || dragging) ? DQStyle.accent : DQStyle.line.opacity(0.75))
                .frame(width: (hovering || dragging) ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onHover { over in
            hovering = over
            setCursor(over || dragging)
        }
        .onDisappear { setCursor(false) }
        .onTapGesture(count: 2) { onReset() }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartWidth == nil { dragStartWidth = currentWidth }
                    dragging = true
                    setCursor(true)
                    let base = dragStartWidth ?? currentWidth
                    let clamped = min(maxWidth, max(minWidth, round(base + value.translation.width)))
                    onLiveChange(clamped)
                }
                .onEnded { value in
                    let base = dragStartWidth ?? currentWidth
                    let clamped = min(maxWidth, max(minWidth, round(base + value.translation.width)))
                    dragStartWidth = nil
                    dragging = false
                    setCursor(hovering)
                    onCommit(clamped)
                }
        )
        .help("拖拽调节列宽，双击恢复默认")
    }
}

struct FeishuPanelResizeDivider: View {
    @Binding var width: CGFloat
    var minWidth: CGFloat = 300
    var maxWidth: CGFloat = 580

    @State private var hovering = false
    @State private var dragging = false
    @State private var startWidth: CGFloat? = nil
    @State private var cursorPushed = false

    private func setCursor(_ active: Bool) {
        if active && !cursorPushed {
            NSCursor.resizeLeftRight.push()
            cursorPushed = true
        } else if !active && cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
    }

    var body: some View {
        ZStack {
            Color.clear.frame(width: 6)
            Rectangle()
                .fill((hovering || dragging) ? DQStyle.accent : DQStyle.line)
                .frame(width: (hovering || dragging) ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onHover { over in
            hovering = over
            setCursor(over || dragging)
        }
        .onDisappear { setCursor(false) }
        .onTapGesture(count: 2) { width = 375 }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if startWidth == nil { startWidth = width }
                    dragging = true
                    setCursor(true)
                    let base = startWidth ?? width
                    width = min(maxWidth, max(minWidth, round(base - value.translation.width)))
                }
                .onEnded { _ in
                    startWidth = nil
                    dragging = false
                    setCursor(hovering)
                }
        )
        .help("拖拽调节详情面板宽度，双击重置")
    }
}

final class InlineEditNSTextField: NSTextField {
    override var mouseDownCanMoveWindow: Bool { false }
    var onAttachToWindow: (() -> Void)?
    var onDetachFromWindow: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            onAttachToWindow?()
        } else {
            onDetachFromWindow?()
        }
    }
}

private struct FeishuInlineNSTextField: NSViewRepresentable {
    let initialText: String
    let fontSize: CGFloat
    let fontWeight: NSFont.Weight
    let onCommit: (String) -> Void
    let onCancel: () -> Void
    @Environment(\.isPaneVisible) private var isPaneVisible

    func makeCoordinator() -> Coordinator {
        Coordinator(onCommit: onCommit, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> InlineEditNSTextField {
        let field = InlineEditNSTextField()
        field.isEditable = true
        field.isSelectable = true
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.font = NSFont.systemFont(ofSize: fontSize, weight: fontWeight)
        field.textColor = DQStyle.inkNSColor
        field.stringValue = initialText
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultHigh, for: .vertical)

        let coordinator = context.coordinator
        coordinator.field = field
        field.onAttachToWindow = { [weak coordinator] in coordinator?.focusAndInstallMonitor() }
        field.onDetachFromWindow = { [weak coordinator] in coordinator?.cleanupMonitor() }
        AppKitVisibility.sync(field, isVisible: isPaneVisible)
        return field
    }

    func updateNSView(_ field: InlineEditNSTextField, context: Context) {
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
        AppKitVisibility.sync(field, isVisible: isPaneVisible)
        if !isPaneVisible {
            context.coordinator.commitIfActive()
        }
    }

    static func dismantleNSView(_ nsView: InlineEditNSTextField, coordinator: Coordinator) {
        coordinator.cleanupMonitor()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: InlineEditNSTextField, context: Context) -> CGSize? {
        let h = max(nsView.intrinsicContentSize.height, fontSize + 5)
        return CGSize(width: proposal.width ?? nsView.intrinsicContentSize.width, height: h)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onCommit: (String) -> Void
        var onCancel: () -> Void
        weak var field: InlineEditNSTextField?
        private var didFocus = false
        private var finished = false
        private var mouseMonitor: Any?

        init(onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func focusAndInstallMonitor() {
            guard !didFocus, !finished else { return }
            didFocus = true
            // Defer one runloop tick so the triggering double-click mouseUp finishes before focusing.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.finished, let field = self.field, let window = field.window else { return }
                field.layoutSubtreeIfNeeded()
                window.makeFirstResponder(field)
                if let editor = field.currentEditor() as? NSTextView {
                    let len = (field.stringValue as NSString).length
                    editor.selectedRange = NSRange(location: len, length: 0)
                }
                self.installOutsideClickMonitor()
            }
        }

        private func installOutsideClickMonitor() {
            guard mouseMonitor == nil else { return }
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, !self.finished, let field = self.field, let window = field.window else { return }
                    // Ignore clicks in auxiliary windows (e.g. macOS IME candidate panels).
                    guard event.window === window else { return }
                    let pt = field.convert(event.locationInWindow, from: nil)
                    if !field.bounds.insetBy(dx: -6, dy: -4).contains(pt) {
                        self.commit()
                    }
                }
                return event
            }
        }

        func cleanupMonitor() {
            if let monitor = mouseMonitor {
                NSEvent.removeMonitor(monitor)
                mouseMonitor = nil
            }
        }

        func commitIfActive() {
            commit()
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            commit()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if textView.hasMarkedText() { return false }
                commit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if textView.hasMarkedText() { return false }
                cancel()
                return true
            }
            if commandSelector == #selector(NSResponder.insertTab(_:)) ||
                commandSelector == #selector(NSResponder.insertBacktab(_:)) {
                commit()
                return true
            }
            return false
        }

        private func commit() {
            guard !finished else { return }
            finished = true
            cleanupMonitor()
            if let field, let window = field.window, window.firstResponder === field.currentEditor() {
                window.makeFirstResponder(nil)
            }
            onCommit(field?.stringValue ?? "")
        }

        private func cancel() {
            guard !finished else { return }
            finished = true
            cleanupMonitor()
            if let field, let window = field.window, window.firstResponder === field.currentEditor() {
                window.makeFirstResponder(nil)
            }
            onCancel()
        }
    }
}

private extension Font.Weight {
    var nsWeight: NSFont.Weight {
        switch self {
        case .semibold: return .semibold
        case .medium: return .medium
        case .bold: return .bold
        case .light: return .light
        default: return .regular
        }
    }
}

struct FeishuInlineTextCell: View {
    let text: String
    var placeholder: String = "—"
    var fontSize: CGFloat = 12
    var fontWeight: Font.Weight = .regular
    var color: Color = DQStyle.ink
    var lineLimit: Int = 1
    var fillHeight: Bool = true
    let onCommit: (String) -> Void

    @State private var editing = false

    var body: some View {
        if editing {
            FeishuInlineNSTextField(
                initialText: text,
                fontSize: fontSize,
                fontWeight: fontWeight.nsWeight,
                onCommit: { raw in
                    editing = false
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed != text { onCommit(trimmed) }
                },
                onCancel: {
                    editing = false
                }
            )
            .padding(.horizontal, 5).padding(.vertical, 2.5)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(DQStyle.accent, lineWidth: 1.25))
        } else {
            Text(text.isEmpty ? placeholder : text)
                .font(.system(size: fontSize, weight: fontWeight))
                .foregroundStyle(text.isEmpty ? DQStyle.secondary.opacity(0.55) : color)
                .lineLimit(lineLimit)
                .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    editing = true
                }
                .help("双击编辑")
        }
    }
}

struct FeishuInlineURLCell: View {
    let rawURL: String
    var placeholder: String = "—"
    let onCommit: (String) -> Void

    @State private var editing = false
    @State private var hoveringPill = false
    @State private var pendingOpenTask: Task<Void, Never>? = nil

    private var clean: String { rawURL.trimmingCharacters(in: .whitespacesAndNewlines) }

    enum PillClickAction: Equatable {
        case open
        case edit
    }

    nonisolated static func pillClickAction(forClickCount clickCount: Int) -> PillClickAction {
        clickCount >= 2 ? .edit : .open
    }

    private func beginEditing() {
        pendingOpenTask?.cancel()
        pendingOpenTask = nil
        editing = true
    }

    private func scheduleOpen(_ url: URL) {
        pendingOpenTask?.cancel()
        // Brief delay lets a double-click cancel browser launch and enter inline editing cleanly.
        pendingOpenTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }
            pendingOpenTask = nil
            NSWorkspace.shared.open(url)
        }
    }

    var body: some View {
        if editing {
            FeishuInlineNSTextField(
                initialText: rawURL,
                fontSize: 11.5,
                fontWeight: .regular,
                onCommit: { raw in
                    editing = false
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed != clean { onCommit(trimmed) }
                },
                onCancel: {
                    editing = false
                }
            )
            .padding(.horizontal, 5).padding(.vertical, 2.5)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(DQStyle.accent, lineWidth: 1.25))
        } else {
            ZStack(alignment: .leading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { beginEditing() }

                if let url = JobBoardSchema.normalizedURL(clean) {
                    Button {
                        let clickCount = NSApp.currentEvent?.type == .leftMouseUp
                            ? (NSApp.currentEvent?.clickCount ?? 1)
                            : 1
                        switch Self.pillClickAction(forClickCount: clickCount) {
                        case .edit:
                            beginEditing()
                        case .open:
                            scheduleOpen(url)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "link")
                                .font(.system(size: 10, weight: .medium))
                            Text(JobBoardSchema.shortURLTitle(clean))
                                .font(.system(size: 11, weight: .medium))
                                .underline(hoveringPill)
                                .lineLimit(1)
                        }
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(
                            (hoveringPill ? DQStyle.accent.opacity(0.16) : DQStyle.soft),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveringPill = $0 }
                    .help("单击打开：\(url.absoluteString)（双击编辑）")
                } else {
                    Text(clean.isEmpty ? placeholder : clean)
                        .font(.system(size: 11.5))
                        .foregroundStyle(clean.isEmpty ? DQStyle.secondary.opacity(0.55) : DQStyle.secondary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .onDisappear {
                pendingOpenTask?.cancel()
                pendingOpenTask = nil
            }
            .help(clean.isEmpty ? "双击输入链接" : "单击打开链接，双击编辑")
        }
    }
}

struct FeishuTimelineDateCell: View {
    let info: JobBoardSchema.TimelineColumnDisplay
    let allowClear: Bool
    let onCommit: (String) -> Void

    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Group {
            if info.isUpcoming {
                HStack(spacing: 4) {
                    Circle().fill(JobBoardPalette.orange.dot).frame(width: 5.5, height: 5.5)
                    Text(info.upcomingLabel.map { "\(info.primaryText) \($0)" } ?? info.primaryText)
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(JobBoardPalette.orange.fg)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(JobBoardPalette.orange.bg, in: Capsule())
            } else {
                Text(info.primaryText.isEmpty ? "—" : info.primaryText)
                    .font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(info.isClosed ? DQStyle.secondary.opacity(0.75) : DQStyle.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .background(hovering ? DQStyle.hover.opacity(0.75) : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { open = true }
        .help(info.tooltip.isEmpty ? "双击编辑时间" : "\(info.tooltip)（双击编辑时间）")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            FeishuCalendarPopoverView(
                initialValue: info.sortDate,
                defaultIncludeTime: info.sortDate.count > 10,
                allowClear: allowClear,
                onCommit: { next in
                    if next != info.sortDate { onCommit(next) }
                },
                onClose: { open = false }
            )
        }
    }
}

struct FeishuDateTimePickerButton: View {
    let value: String
    var placeholder: String = "选择日期"
    var defaultIncludeTime: Bool = false
    var allowClear: Bool = true
    var bordered: Bool = true
    var compact: Bool = false
    var font: Font = .system(size: 12)
    var textColor: Color = DQStyle.ink
    var triggerOnDoubleClick: Bool = false
    var fillCell: Bool = false
    let onChange: (String) -> Void

    @State private var open = false
    @State private var hovering = false

    private var cleanValue: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var triggerLabel: some View {
        HStack(spacing: 5) {
            Text(cleanValue.isEmpty ? placeholder : cleanValue)
                .font(font)
                .monospacedDigit()
                .foregroundStyle(cleanValue.isEmpty ? DQStyle.secondary.opacity(0.65) : textColor)
                .lineLimit(1)
            if bordered {
                Spacer(minLength: 2)
                if allowClear && !cleanValue.isEmpty && hovering {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary.opacity(0.75))
                        .onTapGesture { onChange("") }
                } else {
                    Image(systemName: "calendar")
                        .font(.system(size: compact ? 10.5 : 11.5))
                        .foregroundStyle(DQStyle.secondary.opacity(0.8))
                }
            }
        }
        .padding(.horizontal, bordered ? (compact ? 8 : 10) : 4)
        .padding(.vertical, bordered ? (compact ? 5.5 : 9) : 2)
        .frame(maxWidth: bordered ? .infinity : nil, minHeight: (bordered && !compact) ? 36 : nil, alignment: .leading)
        .background(
            bordered ? DQStyle.surface : (hovering ? DQStyle.hover.opacity(0.75) : .clear),
            in: RoundedRectangle(cornerRadius: bordered ? (compact ? 7 : 9) : 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: bordered ? (compact ? 7 : 9) : 6)
                .strokeBorder(bordered ? (open ? DQStyle.accent.opacity(0.6) : DQStyle.line) : .clear, lineWidth: (bordered && open) ? 1.5 : 1)
        )
        .frame(maxWidth: (bordered || fillCell) ? .infinity : nil, maxHeight: fillCell ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
    }

    var body: some View {
        Group {
            if triggerOnDoubleClick {
                triggerLabel
                    .onTapGesture(count: 2) { open = true }
                    .help("双击选择日期时间")
            } else {
                Button {
                    open.toggle()
                } label: {
                    triggerLabel
                }
                .buttonStyle(.plain)
            }
        }
        .onHover { hovering = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            FeishuCalendarPopoverView(
                initialValue: cleanValue,
                defaultIncludeTime: defaultIncludeTime,
                allowClear: allowClear,
                onCommit: { next in
                    if next != cleanValue { onChange(next) }
                },
                onClose: { open = false }
            )
        }
    }
}

private struct FeishuCalendarDayCell: View {
    let day: Int
    let isSelected: Bool
    let isToday: Bool
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            Text("\(day)")
                .font(.system(size: 12, weight: (isSelected || isToday) ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? .white : (isToday ? DQStyle.accent : DQStyle.ink))
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    isSelected ? DQStyle.accent
                        : (isToday ? DQStyle.soft : (hovering ? DQStyle.hover : .clear)),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct FeishuCalendarPopoverView: View {
    let initialValue: String
    let defaultIncludeTime: Bool
    let allowClear: Bool
    let onCommit: (String) -> Void
    let onClose: () -> Void

    @State private var viewYear: Int
    @State private var viewMonth: Int
    @State private var selYear: Int
    @State private var selMonth: Int
    @State private var selDay: Int
    @State private var selHour: Int
    @State private var selMinute: Int
    @State private var includeTime: Bool
    @State private var hasSelection: Bool
    @State private var dirty = false
    @State private var committedOrCleared = false

    private let todayYear: Int
    private let todayMonth: Int
    private let todayDay: Int

    private static let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private static let quickHours: [(String, Int, Int)] = [
        ("10:00", 10, 0), ("14:00", 14, 0), ("15:00", 15, 0), ("16:00", 16, 0), ("19:00", 19, 0)
    ]

    init(
        initialValue: String,
        defaultIncludeTime: Bool,
        allowClear: Bool,
        onCommit: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.initialValue = initialValue
        self.defaultIncludeTime = defaultIncludeTime
        self.allowClear = allowClear
        self.onCommit = onCommit
        self.onClose = onClose
        let cal = Calendar.current
        let nowC = cal.dateComponents([.year, .month, .day], from: Date())
        let ty = nowC.year ?? 2026
        let tm = nowC.month ?? 1
        let td = nowC.day ?? 1
        self.todayYear = ty
        self.todayMonth = tm
        self.todayDay = td

        if let parsed = JobBoardSchema.parseDateTime(initialValue) {
            let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: parsed.date)
            let y = c.year ?? ty
            let m = c.month ?? tm
            let d = c.day ?? td
            _viewYear = State(initialValue: y)
            _viewMonth = State(initialValue: m)
            _selYear = State(initialValue: y)
            _selMonth = State(initialValue: m)
            _selDay = State(initialValue: d)
            _selHour = State(initialValue: c.hour ?? 14)
            _selMinute = State(initialValue: c.minute ?? 0)
            _includeTime = State(initialValue: parsed.hasTime)
            _hasSelection = State(initialValue: true)
        } else {
            _viewYear = State(initialValue: ty)
            _viewMonth = State(initialValue: tm)
            _selYear = State(initialValue: ty)
            _selMonth = State(initialValue: tm)
            _selDay = State(initialValue: td)
            _selHour = State(initialValue: 14)
            _selMinute = State(initialValue: 0)
            _includeTime = State(initialValue: defaultIncludeTime)
            _hasSelection = State(initialValue: false)
        }
    }

    private func formatted() -> String {
        let dateStr = String(format: "%04d-%02d-%02d", selYear, selMonth, selDay)
        return includeTime ? String(format: "%@ %02d:%02d", dateStr, selHour, selMinute) : dateStr
    }

    private func shiftMonth(_ delta: Int) {
        var m = viewMonth + delta
        var y = viewYear
        if m < 1 { m = 12; y -= 1 }
        else if m > 12 { m = 1; y += 1 }
        viewYear = y
        viewMonth = m
    }

    private var weekRows: [[Int?]] {
        let cal = Calendar.current
        var firstComps = DateComponents()
        firstComps.year = viewYear
        firstComps.month = viewMonth
        firstComps.day = 1
        guard let firstDate = cal.date(from: firstComps),
              let range = cal.range(of: .day, in: .month, for: firstDate) else { return [] }
        let weekday = cal.component(.weekday, from: firstDate)
        let leading = (weekday + 5) % 7
        var flat: [Int?] = Array(repeating: nil, count: leading) + range.map { Optional($0) }
        while flat.count < 42 { flat.append(nil) }
        return stride(from: 0, to: 42, by: 7).map { Array(flat[$0..<($0 + 7)]) }
    }

    var body: some View {
        let rows = weekRows
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(DQIconButtonStyle())
                Spacer()
                Text("\(String(viewYear))年\(viewMonth)月")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(DQStyle.ink)
                Spacer()
                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(DQIconButtonStyle())
            }

            VStack(spacing: 3) {
                HStack(spacing: 2) {
                    ForEach(Self.weekdays, id: \.self) { w in
                        Text(w)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DQStyle.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 20)
                    }
                }
                ForEach(0..<rows.count, id: \.self) { rIdx in
                    HStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { cIdx in
                            if let day = rows[rIdx][cIdx] {
                                FeishuCalendarDayCell(
                                    day: day,
                                    isSelected: hasSelection && viewYear == selYear && viewMonth == selMonth && day == selDay,
                                    isToday: viewYear == todayYear && viewMonth == todayMonth && day == todayDay
                                ) {
                                    selYear = viewYear
                                    selMonth = viewMonth
                                    selDay = day
                                    hasSelection = true
                                    dirty = true
                                }
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 28)
                            }
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: 6) {
                Image(systemName: "clock").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                Text("具体时间").font(.system(size: 12)).foregroundStyle(DQStyle.ink)
                Toggle("", isOn: Binding(
                    get: { includeTime },
                    set: { includeTime = $0; hasSelection = true; dirty = true }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                Spacer()
                if includeTime {
                    HStack(spacing: 3) {
                        Menu {
                            ForEach(0..<24, id: \.self) { h in
                                Button(String(format: "%02d 时", h)) { selHour = h; hasSelection = true; dirty = true }
                            }
                        } label: {
                            Text(String(format: "%02d", selHour))
                                .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(DQStyle.ink)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DQStyle.line))
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                        Text(":").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                        Menu {
                            ForEach(stride(from: 0, to: 60, by: 5).map { $0 }, id: \.self) { m in
                                Button(String(format: "%02d 分", m)) { selMinute = m; hasSelection = true; dirty = true }
                            }
                        } label: {
                            Text(String(format: "%02d", selMinute))
                                .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(DQStyle.ink)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DQStyle.line))
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                    }
                }
            }

            if includeTime {
                HStack(spacing: 4) {
                    ForEach(Self.quickHours, id: \.0) { label, h, m in
                        let active = selHour == h && selMinute == m
                        Button {
                            selHour = h
                            selMinute = m
                            hasSelection = true
                            dirty = true
                        } label: {
                            Text(label)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium)).monospacedDigit()
                                .foregroundStyle(active ? DQStyle.accent : DQStyle.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3.5)
                                .background(active ? DQStyle.soft : DQStyle.canvas, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 6) {
                Button("今天") {
                    viewYear = todayYear
                    viewMonth = todayMonth
                    selYear = todayYear
                    selMonth = todayMonth
                    selDay = todayDay
                    hasSelection = true
                    dirty = true
                }
                .buttonStyle(DQButtonStyle())
                if allowClear && hasSelection {
                    Button("清空") {
                        committedOrCleared = true
                        onCommit("")
                        onClose()
                    }
                    .buttonStyle(DQButtonStyle())
                }
                Spacer()
                Button("确定") {
                    committedOrCleared = true
                    onCommit(formatted())
                    onClose()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
            }
        }
        .padding(14)
        .frame(width: 264)
        .background(DQStyle.surface)
        .onDisappear {
            if dirty && !committedOrCleared {
                onCommit(formatted())
            }
        }
    }
}
