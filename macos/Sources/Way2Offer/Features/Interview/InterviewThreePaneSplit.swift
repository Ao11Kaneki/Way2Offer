import SwiftUI
import AppKit

/// Pure, deterministic width calculation for the three-pane library layout.
/// Guarantees that open panes + collapsed 22pt rails + 1pt dividers always sum to `totalWidth`
/// regardless of the order of window resizes and pane collapse/expand actions.
struct ThreePaneLayout: Equatable {
    static let railWidth: CGFloat = 22
    static let dividerWidth: CGFloat = 1
    static let leftMin: CGFloat = 140
    static let leftMax: CGFloat = 300
    static let middleMin: CGFloat = 175
    static let middleMax: CGFloat = 500
    static let rightMin: CGFloat = 240

    let leftWidth: CGFloat
    let middleWidth: CGFloat
    let rightWidth: CGFloat
    let showLeftDivider: Bool
    let showRightDivider: Bool

    static func compute(
        totalWidth: CGFloat,
        preferredLeft: CGFloat?,
        preferredMiddle: CGFloat?,
        leftCollapsed: Bool,
        middleCollapsed: Bool,
        rightCollapsed: Bool
    ) -> ThreePaneLayout {
        let total = max(0, floor(totalWidth))
        let fixedDividers = 2 * dividerWidth
        let collapsedRails = (leftCollapsed ? railWidth : 0)
            + (middleCollapsed ? railWidth : 0)
            + (rightCollapsed ? railWidth : 0)
        let available = max(0, total - fixedDividers - collapsedRails)

        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            let hi = max(0, high)
            let lo = min(low, hi)
            return min(max(value, lo), hi)
        }

        let targetLeft = preferredLeft ?? clamp(round(total * 0.19), 165, 250)
        let targetMiddle = preferredMiddle ?? clamp(round(total * 0.28), 210, 380)

        switch (leftCollapsed, middleCollapsed, rightCollapsed) {
        case (false, true, true):
            return ThreePaneLayout(leftWidth: available, middleWidth: railWidth, rightWidth: railWidth, showLeftDivider: false, showRightDivider: false)
        case (true, false, true):
            return ThreePaneLayout(leftWidth: railWidth, middleWidth: available, rightWidth: railWidth, showLeftDivider: false, showRightDivider: false)
        case (true, true, false):
            return ThreePaneLayout(leftWidth: railWidth, middleWidth: railWidth, rightWidth: available, showLeftDivider: false, showRightDivider: false)
        case (false, false, true):
            let lMax = min(leftMax, max(leftMin, available - middleMin))
            let l = clamp(targetLeft, leftMin, lMax)
            let m = max(0, available - l)
            return ThreePaneLayout(leftWidth: l, middleWidth: m, rightWidth: railWidth, showLeftDivider: true, showRightDivider: false)
        case (false, true, false):
            let lMax = min(leftMax, max(leftMin, available - rightMin))
            let l = clamp(targetLeft, leftMin, lMax)
            let r = max(0, available - l)
            return ThreePaneLayout(leftWidth: l, middleWidth: railWidth, rightWidth: r, showLeftDivider: true, showRightDivider: false)
        case (true, false, false):
            let mMax = min(middleMax, max(middleMin, available - rightMin))
            let m = clamp(targetMiddle, middleMin, mMax)
            let r = max(0, available - m)
            return ThreePaneLayout(leftWidth: railWidth, middleWidth: m, rightWidth: r, showLeftDivider: false, showRightDivider: true)
        case (false, false, false):
            let lMax = min(leftMax, max(leftMin, available - middleMin - rightMin))
            let l = clamp(targetLeft, leftMin, lMax)
            let mMax = min(middleMax, max(middleMin, available - l - rightMin))
            let m = clamp(targetMiddle, middleMin, mMax)
            let r = max(0, available - l - m)
            return ThreePaneLayout(leftWidth: l, middleWidth: m, rightWidth: r, showLeftDivider: true, showRightDivider: true)
        case (true, true, true):
            return ThreePaneLayout(leftWidth: railWidth, middleWidth: railWidth, rightWidth: max(railWidth, total - 2 * railWidth), showLeftDivider: false, showRightDivider: false)
        }
    }
}

struct ThreePaneSplitView<Left: View, Middle: View, Right: View>: View {
    @Binding var leftWidth: CGFloat?
    @Binding var middleWidth: CGFloat?
    @Binding var leftCollapsed: Bool
    @Binding var middleCollapsed: Bool
    @Binding var rightCollapsed: Bool
    var fullRight: Bool = false
    let leftTitle: String
    let middleTitle: String
    let rightTitle: String
    @ViewBuilder let left: () -> Left
    @ViewBuilder let middle: () -> Middle
    @ViewBuilder let right: () -> Right

    var body: some View {
        GeometryReader { proxy in
            let layout = ThreePaneLayout.compute(
                totalWidth: proxy.size.width,
                preferredLeft: leftWidth,
                preferredMiddle: middleWidth,
                leftCollapsed: leftCollapsed,
                middleCollapsed: middleCollapsed,
                rightCollapsed: rightCollapsed
            )
            HStack(spacing: 0) {
                if !fullRight {
                    if leftCollapsed {
                        CollapsedPaneRail(title: leftTitle, expandIcon: "chevron.right") { leftCollapsed = false }
                            .frame(width: layout.leftWidth, height: proxy.size.height)
                    } else {
                        left()
                            .frame(width: layout.leftWidth, height: proxy.size.height)
                            .clipped()
                    }

                    if layout.showLeftDivider {
                        SplitDividerHandle(
                            currentValue: layout.leftWidth,
                            onDrag: { newWidth in
                                let maxAllowed = min(
                                    ThreePaneLayout.leftMax,
                                    max(ThreePaneLayout.leftMin, proxy.size.width - (middleCollapsed ? 0 : ThreePaneLayout.middleMin) - (rightCollapsed ? ThreePaneLayout.railWidth : ThreePaneLayout.rightMin))
                                )
                                leftWidth = min(max(newWidth, ThreePaneLayout.leftMin), maxAllowed)
                            },
                            onReset: { leftWidth = nil }
                        )
                    } else {
                        Rectangle().fill(DQStyle.line).frame(width: 1)
                    }

                    if middleCollapsed {
                        CollapsedPaneRail(title: middleTitle, expandIcon: "chevron.right") { middleCollapsed = false }
                            .frame(width: layout.middleWidth, height: proxy.size.height)
                    } else {
                        middle()
                            .frame(width: layout.middleWidth, height: proxy.size.height)
                            .clipped()
                    }

                    if layout.showRightDivider {
                        SplitDividerHandle(
                            currentValue: layout.middleWidth,
                            onDrag: { newWidth in
                                let maxAllowed = min(
                                    ThreePaneLayout.middleMax,
                                    max(ThreePaneLayout.middleMin, proxy.size.width - layout.leftWidth - ThreePaneLayout.rightMin)
                                )
                                middleWidth = min(max(newWidth, ThreePaneLayout.middleMin), maxAllowed)
                            },
                            onReset: { middleWidth = nil }
                        )
                    } else {
                        Rectangle().fill(DQStyle.line).frame(width: 1)
                    }
                }

                if !fullRight && rightCollapsed {
                    CollapsedPaneRail(title: rightTitle, expandIcon: "chevron.left") { rightCollapsed = false }
                        .frame(width: layout.rightWidth, height: proxy.size.height)
                } else {
                    right()
                        .frame(width: fullRight ? proxy.size.width : layout.rightWidth, height: proxy.size.height)
                        .clipped()
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
    }
}

private struct SplitDividerHandle: View {
    let currentValue: CGFloat
    let onDrag: (CGFloat) -> Void
    let onReset: () -> Void
    @State private var dragStart: CGFloat?
    @State private var hovering = false
    @State private var cursorPushed = false

    private func updateCursor(_ active: Bool) {
        if active, !cursorPushed {
            NSCursor.resizeLeftRight.push()
            cursorPushed = true
        } else if !active, cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
    }

    var body: some View {
        Rectangle()
            .fill(hovering || dragStart != nil ? DQStyle.accent.opacity(0.6) : DQStyle.line)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 7)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        hovering = inside
                        updateCursor(inside || dragStart != nil)
                    }
                    .onDisappear {
                        dragStart = nil
                        hovering = false
                        updateCursor(false)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 3, coordinateSpace: .global)
                            .onChanged { value in
                                if dragStart == nil {
                                    dragStart = currentValue
                                    updateCursor(true)
                                }
                                if let start = dragStart {
                                    onDrag(start + value.translation.width)
                                }
                            }
                            .onEnded { _ in
                                dragStart = nil
                                updateCursor(hovering)
                            }
                    )
                    .simultaneousGesture(
                        TapGesture(count: 2).onEnded {
                            if dragStart == nil { onReset() }
                        }
                    )
            }
            .zIndex(10)
    }
}

struct CollapsedPaneRail: View {
    let title: String
    let expandIcon: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: expandIcon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(hovering ? DQStyle.accent : DQStyle.secondary)
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(hovering ? DQStyle.accent : DQStyle.secondary.opacity(0.45))
                    .frame(width: 4, height: 42)
                Text(title.map(String.init).joined(separator: "\n"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(hovering ? DQStyle.accent : DQStyle.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(hovering ? DQStyle.soft.opacity(0.85) : DQStyle.surface.opacity(0.65))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("展开\(title)栏")
    }
}
