import SwiftUI
import AppKit

/// Anchors a native menu to a SwiftUI button without creating a popover window.
struct DQMenuAnchor: NSViewRepresentable {
    enum Item {
        case action(String, selected: Bool = false, () -> Void)
        case separator
    }

    @MainActor
    final class Reference {
        fileprivate weak var view: NSView?

        func popUp(_ items: [Item]) {
            guard let anchor = view, anchor.window != nil else { return }
            let menu = NSMenu()
            let selection = Selection()
            for (index, item) in items.enumerated() {
                switch item {
                case let .action(title, selected, _):
                    let menuItem = NSMenuItem(title: title, action: #selector(Selection.choose(_:)), keyEquivalent: "")
                    menuItem.target = selection
                    menuItem.tag = index
                    menuItem.state = selected ? .on : .off
                    menu.addItem(menuItem)
                case .separator:
                    menu.addItem(.separator())
                }
            }
            menu.popUp(positioning: nil, at: CGPoint(x: anchor.bounds.minX, y: anchor.bounds.minY), in: anchor)
            // Commit changes after AppKit finishes handling the menu.
            if let index = selection.index, case let .action(_, _, action) = items[index] { action() }
        }
    }

    let reference: Reference

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        reference.view = view
    }

    private final class Selection: NSObject {
        var index: Int?

        @objc func choose(_ item: NSMenuItem) { index = item.tag }
    }
}

// Cool silver paper in light appearance, midnight ocean blue in dark appearance.
enum DQStyle {
    static let accent = adaptive(light: 0x165A9E, dark: 0x5EB7F2)
    static let accentFill = adaptive(light: 0x165A9E, dark: 0x246DB8)
    static let success = adaptive(light: 0x1D7A6C, dark: 0x4CC3AE)
    static let danger = adaptive(light: 0xB84A52, dark: 0xDF7A82)
    static let warning = adaptive(light: 0x8F6A3E, dark: 0xC9A270)
    static let inkNSColor = adaptiveNSColor(light: 0x111C2E, dark: 0xEDF3FA)
    static let ink = Color(nsColor: inkNSColor)
    // High-contrast slate gray so small captions stay readable in both appearances.
    static let secondary = adaptive(light: 0x55657D, dark: 0x8EA2BE)
    static let canvas = adaptive(light: 0xF5F7FA, dark: 0x0D1524)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x141F33)
    static let line = adaptive(light: 0xDDE4EE, dark: 0x243552)
    static let soft = adaptive(light: 0xE8F2FC, dark: 0x173254)
    static let hover = adaptive(light: 0xEFF3F8, dark: 0x1C2A42)
    /// Recessed track behind segmented controls.
    static let track = adaptive(light: 0xEBF0F5, dark: 0x09101C)
    static let shadow = Color.black.opacity(0.05)
    static let fast = Animation.easeOut(duration: 0.10)
    static let spring = Animation.easeOut(duration: 0.14)
    static func adaptiveNSColor(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        }
    }
    static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: adaptiveNSColor(light: light, dark: dark))
    }
}

enum DQAppearance: String {
    case light
    case dark

    static let storageKey = "way2offer.appearance"

    var colorScheme: ColorScheme { self == .dark ? .dark : .light }

    static var stored: DQAppearance? {
        UserDefaults.standard.string(forKey: storageKey).flatMap(DQAppearance.init(rawValue:))
    }

    @MainActor
    static func applyStored() {
        apply(stored)
    }

    @MainActor
    static func apply(_ mode: DQAppearance?) {
        if let mode {
            UserDefaults.standard.set(mode.rawValue, forKey: storageKey)
            NSApp?.appearance = NSAppearance(named: mode == .dark ? .darkAqua : .aqua)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
            NSApp?.appearance = nil
        }
    }
}

struct DQButtonStyle: ButtonStyle {
    var prominent = false
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        DQButtonBody(configuration: configuration, prominent: prominent, destructive: destructive)
    }
}

// ButtonStyle can't hold state, so hover and enablement live in a small view.
private struct DQButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let destructive: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    private var fill: Color { destructive ? DQStyle.danger : (prominent ? DQStyle.accentFill : DQStyle.accent) }
    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(prominent ? Color.white : (destructive ? fill : DQStyle.ink))
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(prominent ? fill.opacity(hovering && isEnabled ? 0.9 : 1) : (hovering && isEnabled ? DQStyle.hover : DQStyle.surface))
                    .shadow(color: prominent && isEnabled ? fill.opacity(0.25) : DQStyle.shadow, radius: 2, y: 1)
            }
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(prominent ? .clear : DQStyle.line, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.07), value: configuration.isPressed)
    }
}

/// Borderless icon/label button that reveals a soft background on hover.
struct DQIconButtonStyle: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View {
        DQIconButtonBody(configuration: configuration, active: active)
    }
}

private struct DQIconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let active: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    var body: some View {
        configuration.label
            .padding(.horizontal, 7).padding(.vertical, 4)
            .foregroundStyle(active ? DQStyle.accent : (hovering && isEnabled ? DQStyle.ink : DQStyle.secondary))
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(active ? DQStyle.soft : (hovering && isEnabled ? DQStyle.hover : .clear)))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .onHover { hovering = $0 }
    }
}

struct ChoiceButton: View {
    let title: String
    let icon: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .font(.system(size: 13, weight: .medium))
            .padding(10).foregroundStyle(selected ? DQStyle.accent : (hovering ? DQStyle.ink : DQStyle.secondary))
            .background(selected ? DQStyle.soft : (hovering ? DQStyle.hover : DQStyle.surface))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? DQStyle.accent.opacity(0.35) : DQStyle.line))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(DQStyle.fast, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct FieldLabel: View {
    let title: String
    var body: some View {
        Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
    }
}

/// Inline validation message with an icon so errors aren't conveyed by color alone.
struct FieldError: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.system(size: 11)).foregroundStyle(DQStyle.danger)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

extension View {
    func dqInput() -> some View { modifier(DQInputModifier()) }
    /// Standard bordered card used for list rows and panels.
    func dqCard(radius: CGFloat = 12, fill: Color = DQStyle.surface) -> some View {
        self.background(RoundedRectangle(cornerRadius: radius).fill(fill).shadow(color: DQStyle.shadow, radius: 3, y: 1))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(DQStyle.line).allowsHitTesting(false))
    }
}

// Highlights the border while the field has keyboard focus.
private struct DQInputModifier: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).font(.system(size: 13))
            .focused($focused)
            .padding(10).background(DQStyle.surface)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(focused ? DQStyle.accent.opacity(0.6) : DQStyle.line, lineWidth: focused ? 1.5 : 1)
                .allowsHitTesting(false))
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

/// Compact direct-typing numeric input replacing Stepper across forms.
struct DQNumberInput: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var prefix: String = ""
    var suffix: String = ""
    var width: CGFloat = 58
    @State private var text: String
    @FocusState private var focused: Bool

    init(value: Binding<Int>, in range: ClosedRange<Int>, prefix: String = "", suffix: String = "", width: CGFloat = 58) {
        self._value = value
        self.range = range
        self.prefix = prefix
        self.suffix = suffix
        self.width = width
        self._text = State(initialValue: String(value.wrappedValue))
    }

    var body: some View {
        HStack(spacing: 5) {
            if !prefix.isEmpty {
                Text(prefix).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            }
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium)).monospacedDigit()
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .frame(width: width)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(focused ? DQStyle.accent.opacity(0.6) : DQStyle.line, lineWidth: focused ? 1.5 : 1)
                        .allowsHitTesting(false)
                )
                .onChange(of: text) { _, newValue in
                    let digits = newValue.filter(\.isNumber)
                    if digits != newValue {
                        text = digits
                        return
                    }
                    if let parsed = Int(digits) {
                        let clamped = min(max(parsed, range.lowerBound), range.upperBound)
                        if value != clamped { value = clamped }
                    }
                }
                .onChange(of: value) { _, newValue in
                    let currentClamped = Int(text).map { min(max($0, range.lowerBound), range.upperBound) }
                    if currentClamped != newValue {
                        text = String(newValue)
                    }
                }
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { commit() }
                }
                .onSubmit { commit() }
            if !suffix.isEmpty {
                Text(suffix).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            }
        }
    }

    private func commit() {
        let clamped = Int(text).map { min(max($0, range.lowerBound), range.upperBound) } ?? value
        if value != clamped { value = clamped }
        text = String(clamped)
    }
}

struct FormHeading: View {
    let title: String
    var body: some View {
        Text(title).font(.system(size: 21, weight: .semibold)).tracking(-0.4).foregroundStyle(DQStyle.ink)
            .padding(.bottom, 4)
    }
}

/// Unified top-right close button shared by all secondary feature sheets/dialogs.
struct DQSheetCloseButton: View {
    let action: () -> Void
    var label: String = "关闭"
    var cancelShortcut: Bool = true
    var body: some View {
        if cancelShortcut {
            Button(action: action) { Image(systemName: "xmark") }
                .buttonStyle(DQIconButtonStyle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(label)
        } else {
            Button(action: action) { Image(systemName: "xmark") }
                .buttonStyle(DQIconButtonStyle())
                .accessibilityLabel(label)
        }
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var button: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 22, weight: .light))
                .foregroundStyle(DQStyle.accent).frame(width: 56, height: 56)
                .background(DQStyle.soft).clipShape(RoundedRectangle(cornerRadius: 16))
            Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(DQStyle.ink)
            if let subtitle {
                Text(subtitle).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 280)
            }
            if let button, let action {
                Button(action: action) { Label(button, systemImage: "plus") }
                    .buttonStyle(DQButtonStyle(prominent: true)).padding(.top, 6)
            }
        }.frame(maxWidth: .infinity).padding(.vertical, 52)
    }
}

/// Page title with an optional subtitle and trailing accessories; one size for every main page.
struct PageHeader<Heading: View, Trailing: View>: View {
    var subtitle: String? = nil
    @ViewBuilder var heading: () -> Heading
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                heading()
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DQStyle.ink)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        .contentTransition(.numericText())
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
    }
}

extension PageHeader where Heading == Text {
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(subtitle: subtitle, heading: { Text(title).tracking(-0.5) }, trailing: trailing)
    }
}

extension PageHeader where Heading == Text, Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Pill segmented control drawn in SwiftUI so tabs, filters and periods share one look.
struct DQSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    var fill = false
    var animateSelection = true
    @Namespace private var pill
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = option.value == selection
                Button {
                    if animateSelection { withAnimation(DQStyle.fast) { selection = option.value } }
                    else { selection = option.value }
                } label: {
                    Text(option.title).font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .lineLimit(1).fixedSize()
                        .foregroundStyle(selected ? DQStyle.ink : DQStyle.secondary)
                        .padding(.horizontal, 12).frame(maxWidth: fill ? .infinity : nil).frame(height: 24)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6).fill(DQStyle.surface)
                                    .shadow(color: Color.black.opacity(0.08), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(2).background(RoundedRectangle(cornerRadius: 8).fill(DQStyle.track))
            .fixedSize(horizontal: !fill, vertical: true)
    }
}

/// Previous / title / next pager with a labeled "back to current" button, used for months and periods.
struct DQPager: View {
    let title: String
    let currentTitle: String
    var isCurrent = false
    var canGoForward = true
    var titleWidth: CGFloat? = nil
    var previousHelp = ""
    var nextHelp = ""
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onCurrent: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            Button(action: onPrevious) { Image(systemName: "chevron.left").frame(width: 14, height: 16) }
                .help(previousHelp).accessibilityLabel(previousHelp)
            Text(title).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(DQStyle.ink)
                .frame(minWidth: titleWidth).frame(maxWidth: titleWidth == nil ? .infinity : titleWidth)
            Button(action: onNext) { Image(systemName: "chevron.right").frame(width: 14, height: 16) }
                .disabled(!canGoForward).help(nextHelp).accessibilityLabel(nextHelp)
            Button(action: onCurrent) { Text(currentTitle).font(.system(size: 11, weight: .medium)) }
                .disabled(isCurrent).help(currentTitle)
        }.buttonStyle(DQIconButtonStyle())
    }
}

/// Status legend dot + label, shared by calendars and statistics.
struct StatusLegend: View {
    let items: [(DayStatus, String)]
    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(item.0.color.opacity(0.85)).frame(width: 8, height: 8)
                    Text(item.1)
                }
            }
        }.font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
    }
}

/// Bridges external mouse vertical scroll-wheel and left-button drag panning onto a 1D horizontal ScrollView.
private struct DQHorizontalScrollBridge: NSViewRepresentable {
    @Environment(\.isPaneVisible) private var isPaneVisible
    let allowDragPan: Bool

    func makeNSView(context: Context) -> BridgeView {
        let v = BridgeView()
        v.allowDragPan = allowDragPan
        v.isPaneVisible = isPaneVisible
        return v
    }

    func updateNSView(_ nsView: BridgeView, context: Context) {
        nsView.allowDragPan = allowDragPan
        nsView.isPaneVisible = isPaneVisible
        if !isPaneVisible {
            nsView.cancelActiveDrag()
        }
    }

    static func dismantleNSView(_ nsView: BridgeView, coordinator: ()) {
        nsView.tearDownMonitor()
    }

    final class BridgeView: NSView {
        var allowDragPan: Bool = true
        var isPaneVisible: Bool = true
        private nonisolated(unsafe) var monitor: Any?
        private var downPoint: NSPoint?
        private var downOriginX: CGFloat = 0
        private var didDrag = false

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                installMonitorIfNeeded()
            } else {
                tearDownMonitor()
            }
        }

        func cancelActiveDrag() {
            if didDrag {
                NSCursor.pop()
                didDrag = false
            }
            downPoint = nil
        }

        private func installMonitorIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.scrollWheel, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
            ) { [weak self] event in
                guard let self else { return event }
                return self.handleEvent(event)
            }
        }

        func tearDownMonitor() {
            cancelActiveDrag()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func handleEvent(_ event: NSEvent) -> NSEvent? {
            guard isPaneVisible, let win = window, event.window === win, win.attachedSheet == nil, !isHiddenOrHasHiddenAncestor,
                  let sv = enclosingScrollView, let doc = sv.documentView else {
                return event
            }
            let clip = sv.contentView
            let maxX = max(0, doc.frame.width - clip.bounds.width)
            let maxY = max(0, doc.frame.height - clip.bounds.height)
            guard maxX > 0.5, maxY <= 2 else { return event }

            switch event.type {
            case .scrollWheel:
                let pt = sv.convert(event.locationInWindow, from: nil)
                guard sv.bounds.contains(pt) else { return event }
                if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX), abs(event.scrollingDeltaY) > 0.01 {
                    let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : (event.scrollingDeltaY * 26)
                    let curX = clip.bounds.origin.x
                    let nextX = min(max(0, curX - delta), maxX)
                    if abs(nextX - curX) > 0.05 {
                        clip.scroll(to: NSPoint(x: nextX, y: clip.bounds.origin.y))
                        sv.reflectScrolledClipView(clip)
                        return nil
                    }
                }
                return event
            case .leftMouseDown:
                guard allowDragPan else { return event }
                let pt = sv.convert(event.locationInWindow, from: nil)
                guard sv.bounds.contains(pt) else { return event }
                downPoint = event.locationInWindow
                downOriginX = clip.bounds.origin.x
                didDrag = false
                return event
            case .leftMouseDragged:
                guard allowDragPan, let start = downPoint else { return event }
                let dx = event.locationInWindow.x - start.x
                let dy = event.locationInWindow.y - start.y
                if !didDrag && abs(dx) > 5 && abs(dx) > abs(dy) {
                    didDrag = true
                    NSCursor.closedHand.push()
                }
                if didDrag {
                    let nextX = min(max(0, downOriginX - dx), maxX)
                    clip.scroll(to: NSPoint(x: nextX, y: clip.bounds.origin.y))
                    sv.reflectScrolledClipView(clip)
                    return nil
                }
                return event
            case .leftMouseUp:
                guard downPoint != nil else { return event }
                let wasDragging = didDrag
                downPoint = nil
                didDrag = false
                if wasDragging {
                    NSCursor.pop()
                    return NSEvent.mouseEvent(
                        with: .leftMouseUp,
                        location: NSPoint(x: -10000, y: -10000),
                        modifierFlags: event.modifierFlags,
                        timestamp: event.timestamp,
                        windowNumber: event.windowNumber,
                        context: nil,
                        eventNumber: event.eventNumber,
                        clickCount: 0,
                        pressure: 0
                    )
                }
                return event
            default:
                return event
            }
        }
    }
}

extension View {
    func dqHorizontalMouseScroll(allowDragPan: Bool = true) -> some View {
        background(DQHorizontalScrollBridge(allowDragPan: allowDragPan))
    }
}

enum DQLinkified {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func attributed(_ raw: String) -> AttributedString {
        var result = AttributedString(raw)
        guard raw.contains("http://") || raw.contains("https://"), let detector else { return result }
        let ns = raw as NSString
        let matches = detector.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            guard let url = match.url,
                  (url.scheme == "http" || url.scheme == "https"),
                  let swiftRange = Range(match.range, in: raw),
                  let attrRange = Range(swiftRange, in: result) else { continue }
            result[attrRange].link = url
            result[attrRange].foregroundColor = DQStyle.accent
            result[attrRange].underlineStyle = .single
        }
        return result
    }
}
