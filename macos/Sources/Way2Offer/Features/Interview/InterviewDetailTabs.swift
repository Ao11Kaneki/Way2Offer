import SwiftUI
import AppKit
import Combine
import WebKit

enum InterviewDetailTab: Hashable, Identifiable {
    case question(String)
    case projectDoc(String)
    case experienceDoc(String)
    case personalInterview(String)
    case externalInterview(String)
    case resume(String)

    var id: Self { self }
    var dragIdentifier: String {
        switch self {
        case .question(let id): "q:\(id)"
        case .projectDoc(let id): "d:\(id)"
        case .experienceDoc(let id): "e:\(id)"
        case .personalInterview(let id): "pi:\(id)"
        case .externalInterview(let id): "ext:\(id)"
        case .resume(let id): "r:\(id)"
        }
    }

    /// Returns the deduplicated set of tabs to keep mounted so every tab type preserves
    /// its scroll offset and view state across tab switches and double-click promotions.
    static func liveTabs(
        openTabs: [InterviewDetailTab],
        currentTab: InterviewDetailTab?,
        replacedOldTab: InterviewDetailTab?
    ) -> [InterviewDetailTab] {
        var result: [InterviewDetailTab] = []
        var seen: Set<InterviewDetailTab> = []
        func appendUnique(_ tab: InterviewDetailTab?) {
            guard let tab, seen.insert(tab).inserted else { return }
            result.append(tab)
        }
        for tab in openTabs { appendUnique(tab) }
        appendUnique(currentTab)
        appendUnique(replacedOldTab)
        return result
    }

    func metadata(
        questionsByID: [String: InterviewQuestion],
        docsByID: [String: InterviewProjectDoc],
        experienceDocsByID: [String: InterviewExperienceDoc] = [:],
        personalInterviewsByID: [String: PersonalInterview] = [:],
        externalInterviewsByID: [String: ExternalInterview] = [:],
        resumesByID: [String: InterviewResume] = [:]
    ) -> InterviewDetailTabMetadata {
        switch self {
        case .projectDoc(let id):
            let title = docsByID[id]?.title ?? "项目文档"
            return InterviewDetailTabMetadata(icon: "doc.richtext", title: title, tooltip: title)
        case .experienceDoc(let id):
            let title = experienceDocsByID[id]?.title ?? "实习/正职文档"
            return InterviewDetailTabMetadata(icon: "briefcase", title: title, tooltip: title)
        case .personalInterview(let id):
            guard let pi = personalInterviewsByID[id] else {
                return InterviewDetailTabMetadata(icon: "person.text.rectangle", title: "个人面经", tooltip: "个人面经")
            }
            let tip = pi.role.isEmpty ? pi.displayTitle : "\(pi.displayTitle) · \(pi.role)"
            return InterviewDetailTabMetadata(icon: "person.text.rectangle", title: pi.displayTitle, tooltip: tip)
        case .externalInterview(let id):
            guard let ext = externalInterviewsByID[id] else {
                return InterviewDetailTabMetadata(icon: "doc.text.magnifyingglass", title: "外部面经", tooltip: "外部面经")
            }
            return InterviewDetailTabMetadata(icon: "doc.text.magnifyingglass", title: ext.displayTitle, tooltip: ext.name)
        case .resume(let id):
            guard let resume = resumesByID[id] else {
                return InterviewDetailTabMetadata(icon: "doc.text", title: "个人简历", tooltip: "个人简历")
            }
            return InterviewDetailTabMetadata(icon: resume.iconName, title: resume.title, tooltip: "\(resume.title) · \(resume.formatLabel)")
        case .question(let id):
            guard let q = questionsByID[id] else {
                return InterviewDetailTabMetadata(icon: "text.book.closed", title: "题目", tooltip: "题目")
            }
            let icon = q.isAlgorithm ? "chevron.left.forwardslash.chevron.right" : "text.book.closed"
            let label = q.displayID.isEmpty ? q.title : "\(q.displayID) \(q.title)"
            return InterviewDetailTabMetadata(icon: icon, title: label, tooltip: "\(q.displayID) · \(q.title)")
        }
    }

    @MainActor
    func metadata(in store: InterviewStore) -> InterviewDetailTabMetadata {
        switch self {
        case .question:
            return metadata(questionsByID: store.cachedQuestionsByID, docsByID: [:])
        case .projectDoc(let id):
            let doc = store.projectDocs.documents.first(where: { $0.id == id })
            return metadata(questionsByID: [:], docsByID: doc.map { [id: $0] } ?? [:])
        case .experienceDoc(let id):
            let doc = store.experienceDocs.documents.first(where: { $0.id == id })
            return metadata(questionsByID: [:], docsByID: [:], experienceDocsByID: doc.map { [id: $0] } ?? [:])
        case .personalInterview(let id):
            let item = store.personalInterviews.first(where: { $0.id == id })
            return metadata(questionsByID: [:], docsByID: [:], personalInterviewsByID: item.map { [id: $0] } ?? [:])
        case .externalInterview(let id):
            let item = store.externalInterviews.first(where: { $0.id == id })
            return metadata(questionsByID: [:], docsByID: [:], externalInterviewsByID: item.map { [id: $0] } ?? [:])
        case .resume(let id):
            let item = store.resumes.first(where: { $0.id == id })
            return metadata(questionsByID: [:], docsByID: [:], resumesByID: item.map { [id: $0] } ?? [:])
        }
    }
}

struct InterviewDetailTabMetadata: Equatable {
    let icon: String
    let title: String
    let tooltip: String
}

enum InterviewTabDragLogic {
    static let dragActivationDistance: CGFloat = 6
    static let enterDetachVerticalMargin: CGFloat = 28
    static let exitDetachVerticalMargin: CGFloat = 14
    static let enterDetachHorizontalMargin: CGFloat = 48
    static let exitDetachHorizontalMargin: CGFloat = 20

    static func shouldDetach(cursor: NSPoint, tabBarRect: NSRect, wasDetached: Bool) -> Bool {
        let vMargin = wasDetached ? exitDetachVerticalMargin : enterDetachVerticalMargin
        let hMargin = wasDetached ? exitDetachHorizontalMargin : enterDetachHorizontalMargin
        let expanded = tabBarRect.insetBy(dx: -hMargin, dy: -vMargin)
        return !expanded.contains(cursor)
    }

    static func reorderDestination(
        for tab: InterviewDetailTab,
        cursorX: CGFloat,
        tabs: [InterviewDetailTab],
        frames: [InterviewDetailTab: CGRect]
    ) -> (from: Int, to: Int)? {
        guard let from = tabs.firstIndex(of: tab) else { return nil }
        var target = from
        if from + 1 < tabs.count {
            for idx in (from + 1)..<tabs.count {
                guard let rect = frames[tabs[idx]] else { break }
                if cursorX > rect.midX {
                    target = idx
                } else {
                    break
                }
            }
        }
        if target == from, from > 0 {
            for idx in stride(from: from - 1, through: 0, by: -1) {
                guard let rect = frames[tabs[idx]] else { break }
                if cursorX < rect.midX {
                    target = idx
                } else {
                    break
                }
            }
        }
        guard target != from else { return nil }
        return (from, target > from ? target + 1 : target)
    }

    static func isInsideDockZone(cursor: NSPoint, dockZoneRect: NSRect) -> Bool {
        dockZoneRect.insetBy(dx: -8, dy: -18).contains(cursor)
    }

    static func dockInsertionIndex(
        cursorX: CGFloat,
        tabs: [InterviewDetailTab],
        frames: [InterviewDetailTab: CGRect]
    ) -> Int {
        for (idx, tab) in tabs.enumerated() {
            if let rect = frames[tab], cursorX < rect.midX {
                return idx
            }
        }
        return tabs.count
    }
}

struct InterviewDetailTabBar: View {
    let tabs: [InterviewDetailTab]
    let activeTab: InterviewDetailTab?
    let isVisible: Bool
    let questionsByID: [String: InterviewQuestion]
    let docsByID: [String: InterviewProjectDoc]
    var experienceDocsByID: [String: InterviewExperienceDoc] = [:]
    var personalInterviewsByID: [String: PersonalInterview] = [:]
    var externalInterviewsByID: [String: ExternalInterview] = [:]
    var resumesByID: [String: InterviewResume] = [:]
    var onSelect: (InterviewDetailTab) -> Void
    var onClose: (InterviewDetailTab) -> Void
    var onCloseOthers: (InterviewDetailTab) -> Void
    var onCloseRight: (InterviewDetailTab) -> Void
    var onCloseAll: () -> Void
    var onMove: (Int, Int) -> Void
    var onDetach: ((InterviewDetailTab, NSPoint?) -> Void)? = nil
    var dockInsertionIndex: Int? = nil
    var onDockStripUpdate: ((NSView?, [InterviewDetailTab: CGRect]) -> Void)? = nil

    private static let tabStripSpace = "InterviewDetailTabStrip"

    @State private var hoveredTab: InterviewDetailTab?
    @State private var draggingTab: InterviewDetailTab?
    @State private var isDetaching = false
    @State private var didReorderDuringDrag = false
    @State private var dragStartScreenPoint: NSPoint?
    @State private var tabFrames: [InterviewDetailTab: CGRect] = [:]
    @GestureState private var isGestureActive = false
    @StateObject private var dragController = TabDetachPreviewController()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(tabs.enumerated()), id: \.element) { idx, tab in
                        if dockInsertionIndex == idx {
                            dockInsertionMarker
                        }
                        tabChip(tab)
                            .id(tab)
                    }
                    if dockInsertionIndex == tabs.count {
                        dockInsertionMarker
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .coordinateSpace(name: Self.tabStripSpace)
                .background(TabBarViewAnchor { view in
                    dragController.tabStripView = view
                    onDockStripUpdate?(view, tabFrames)
                })
                .onPreferenceChange(TabFramePreferenceKey.self) { frames in
                    tabFrames = frames
                    onDockStripUpdate?(dragController.tabStripView, frames)
                }
                .dqHorizontalMouseScroll(allowDragPan: false)
            }
            .onChange(of: isVisible ? activeTab : nil, initial: true) { _, target in
                if let target {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
        .frame(height: 36)
        .background(dockInsertionIndex != nil ? DQStyle.accent.opacity(0.08) : DQStyle.surface.opacity(0.55))
        .background(TabBarViewAnchor { dragController.tabBarView = $0 })
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(dockInsertionIndex != nil ? DQStyle.accent.opacity(0.65) : DQStyle.line)
                .frame(height: dockInsertionIndex != nil ? 1.5 : 1)
        }
        .onChange(of: isGestureActive) { _, active in
            if !active && (draggingTab != nil || dragStartScreenPoint != nil) {
                resetDragState()
            }
        }
        .onDisappear { resetDragState() }
    }

    private var dockInsertionMarker: some View {
        Capsule()
            .fill(DQStyle.accent)
            .frame(width: 2.5, height: 20)
            .transition(.opacity)
    }

    private func tabChip(_ tab: InterviewDetailTab) -> some View {
        let isActive = activeTab == tab
        let isHovered = hoveredTab == tab
        let isDragging = draggingTab == tab
        let isDetachingThis = isDragging && isDetaching
        let meta = metadata(for: tab)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        return HStack(spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: meta.icon)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(isActive ? DQStyle.accent : DQStyle.secondary)
                Text(meta.title)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? Color.primary : DQStyle.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 165, alignment: .leading)
            }
            .padding(.leading, 9)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .accessibilityAddTraits(.isButton)
            .gesture(tabDragGesture(for: tab, meta: meta))

            Button {
                onClose(tab)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(DQStyle.secondary)
                    .frame(width: 15, height: 15)
                    .background(Circle().fill(isHovered ? DQStyle.track : .clear))
            }
            .buttonStyle(.plain)
            .opacity(isActive || isHovered ? 1 : 0.35)
            .padding(.trailing, 5)
            .help("关闭标签页")
        }
        .background(
            shape.fill(isActive ? Color(nsColor: .controlBackgroundColor) : (isHovered ? DQStyle.track.opacity(0.6) : .clear))
        )
        .overlay(
            shape.strokeBorder(
                isDragging && !isDetaching ? DQStyle.accent.opacity(0.65)
                : (isActive ? DQStyle.accent.opacity(0.35) : (isHovered ? DQStyle.line : .clear)),
                lineWidth: 1
            )
        )
        .shadow(color: isDragging && !isDetaching ? Color.black.opacity(0.08) : .clear, radius: 3, y: 1)
        .opacity(isDetachingThis ? 0.32 : 1)
        .contentShape(shape)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: TabFramePreferenceKey.self, value: [tab: geo.frame(in: .named(Self.tabStripSpace))])
            }
        )
        .onHover { inside in
            if draggingTab != nil && NSEvent.pressedMouseButtons == 0 {
                resetDragState()
            }
            hoveredTab = inside ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
        .contextMenu {
            if let onDetach {
                Button("在独立窗口中打开") { onDetach(tab, nil) }
                Divider()
            }
            Button("关闭当前标签页") { onClose(tab) }
            if tabs.count > 1 {
                Button("关闭其他标签页") { onCloseOthers(tab) }
                if let idx = tabs.firstIndex(of: tab), idx < tabs.count - 1 {
                    Button("关闭右侧标签页") { onCloseRight(tab) }
                }
                Divider()
                Button("关闭全部标签页") { onCloseAll() }
            }
        }
        .help(meta.tooltip)
    }

    private func tabDragGesture(for tab: InterviewDetailTab, meta: InterviewDetailTabMetadata) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isGestureActive) { _, state, _ in
                state = true
            }
            .onChanged { _ in
                let mouse = NSEvent.mouseLocation
                if dragStartScreenPoint == nil {
                    dragStartScreenPoint = mouse
                }
                if draggingTab == nil, let start = dragStartScreenPoint {
                    let distance = hypot(mouse.x - start.x, mouse.y - start.y)
                    guard distance >= InterviewTabDragLogic.dragActivationDistance else { return }
                    draggingTab = tab
                }
                guard draggingTab == tab else { return }

                if onDetach != nil, let barRect = dragController.tabBarScreenRect {
                    let detached = InterviewTabDragLogic.shouldDetach(
                        cursor: mouse,
                        tabBarRect: barRect,
                        wasDetached: isDetaching
                    )
                    if detached {
                        isDetaching = true
                        dragController.showPreview(icon: meta.icon, title: meta.title, at: mouse)
                        return
                    } else if isDetaching {
                        isDetaching = false
                        dragController.hidePreview()
                    }
                }

                if let stripX = dragController.stripX(forScreenPoint: mouse),
                   let move = InterviewTabDragLogic.reorderDestination(
                        for: tab,
                        cursorX: stripX,
                        tabs: tabs,
                        frames: tabFrames
                   ) {
                    didReorderDuringDrag = true
                    withAnimation(.easeInOut(duration: 0.14)) {
                        onMove(move.from, move.to)
                    }
                }
            }
            .onEnded { value in
                let wasDragging = draggingTab == tab
                let shouldDetachNow = isDetaching
                let didReorder = didReorderDuringDrag
                let dropPoint = NSEvent.mouseLocation
                resetDragState()
                if shouldDetachNow && wasDragging {
                    onDetach?(tab, dropPoint)
                } else if !didReorder && (!wasDragging || hypot(value.translation.width, value.translation.height) < 24) {
                    onSelect(tab)
                }
            }
    }

    private func resetDragState() {
        draggingTab = nil
        isDetaching = false
        didReorderDuringDrag = false
        dragStartScreenPoint = nil
        dragController.hidePreview()
    }

    private func metadata(for tab: InterviewDetailTab) -> InterviewDetailTabMetadata {
        tab.metadata(
            questionsByID: questionsByID,
            docsByID: docsByID,
            experienceDocsByID: experienceDocsByID,
            personalInterviewsByID: personalInterviewsByID,
            externalInterviewsByID: externalInterviewsByID,
            resumesByID: resumesByID
        )
    }
}

private struct TabFramePreferenceKey: PreferenceKey {
    static let defaultValue: [InterviewDetailTab: CGRect] = [:]
    static func reduce(value: inout [InterviewDetailTab: CGRect], nextValue: () -> [InterviewDetailTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct TabBarViewAnchor: NSViewRepresentable {
    let onView: (NSView) -> Void
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        onView(view)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        onView(nsView)
    }
}

@MainActor
private final class TabDetachPreviewController: ObservableObject {
    weak var tabBarView: NSView?
    weak var tabStripView: NSView?
    private var panel: NSPanel?
    private var currentKey: String?
    private var cancellables: Set<AnyCancellable> = []

    init() {
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in self?.hidePreview() }
            .store(in: &cancellables)
    }

    var tabBarScreenRect: NSRect? {
        guard let view = tabBarView, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    func stripX(forScreenPoint screenPoint: NSPoint) -> CGFloat? {
        guard let view = tabStripView, let window = view.window else { return nil }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        return view.convert(windowPoint, from: nil).x
    }

    func showPreview(icon: String, title: String, at screenPoint: NSPoint) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let key = "\(icon)|\(title)"
        if currentKey != key {
            currentKey = key
            let content = HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DQStyle.accent)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 200, alignment: .leading)
                HStack(spacing: 3) {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 10, weight: .semibold))
                    Text("独立窗口")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(DQStyle.accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(DQStyle.soft, in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(DQStyle.accent.opacity(0.45), lineWidth: 1)
            )
            .padding(6)

            let hosting = NSHostingView(rootView: content)
            let size = hosting.fittingSize
            hosting.frame = NSRect(origin: .zero, size: size)
            panel.contentView = hosting
            panel.setContentSize(size)
        }
        panel.appearance = tabBarView?.effectiveAppearance ?? NSApp?.effectiveAppearance
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: screenPoint.x - size.width / 2, y: screenPoint.y - size.height / 2))
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hidePreview() {
        currentKey = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 180, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return p
    }
}

/// Captures Up/Down arrow keys in focus mode and daily library shortcuts (`⌘F`, `⌘W`, `⌘N`, `⌘R`, `Esc`)
/// strictly scoped to the host window when no sheet/dialog is attached.
struct FocusModeKeyMonitor: NSViewRepresentable {
    var active: Bool = true
    var enabled: Bool
    var onMove: (Int) -> Void
    var onEscape: (() -> Void)? = nil
    var onFind: (() -> Void)? = nil
    var onCloseTab: (() -> Void)? = nil
    var onNewQuestion: (() -> Void)? = nil
    var onRefresh: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(
            active: active,
            enabled: enabled,
            onMove: onMove,
            onEscape: onEscape,
            onFind: onFind,
            onCloseTab: onCloseTab,
            onNewQuestion: onNewQuestion,
            onRefresh: onRefresh
        )
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.hostView = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.hostView = nsView
        context.coordinator.active = active
        context.coordinator.enabled = enabled
        context.coordinator.onMove = onMove
        context.coordinator.onEscape = onEscape
        context.coordinator.onFind = onFind
        context.coordinator.onCloseTab = onCloseTab
        context.coordinator.onNewQuestion = onNewQuestion
        context.coordinator.onRefresh = onRefresh
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    @MainActor
    final class Coordinator {
        weak var hostView: NSView?
        var active: Bool
        var enabled: Bool
        var onMove: (Int) -> Void
        var onEscape: (() -> Void)?
        var onFind: (() -> Void)?
        var onCloseTab: (() -> Void)?
        var onNewQuestion: (() -> Void)?
        var onRefresh: (() -> Void)?
        private var monitor: Any?

        init(
            active: Bool,
            enabled: Bool,
            onMove: @escaping (Int) -> Void,
            onEscape: (() -> Void)?,
            onFind: (() -> Void)?,
            onCloseTab: (() -> Void)?,
            onNewQuestion: (() -> Void)?,
            onRefresh: (() -> Void)?
        ) {
            self.active = active
            self.enabled = enabled
            self.onMove = onMove
            self.onEscape = onEscape
            self.onFind = onFind
            self.onCloseTab = onCloseTab
            self.onNewQuestion = onNewQuestion
            self.onRefresh = onRefresh
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.active else { return event }
                guard let hostView = self.hostView,
                      !hostView.isHiddenOrHasHiddenAncestor,
                      let hostWindow = hostView.window,
                      event.window === hostWindow,
                      hostWindow.attachedSheet == nil else { return event }

                let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

                // Daily command shortcuts
                if mods == [.command], let chars = event.charactersIgnoringModifiers?.lowercased() {
                    switch chars {
                    case "f":
                        if let onFind = self.onFind {
                            onFind()
                            return nil
                        }
                    case "w":
                        if let onCloseTab = self.onCloseTab {
                            onCloseTab()
                            return nil
                        }
                    case "n":
                        if let onNewQuestion = self.onNewQuestion {
                            onNewQuestion()
                            return nil
                        }
                    case "r":
                        if let onRefresh = self.onRefresh {
                            onRefresh()
                            return nil
                        }
                    default:
                        break
                    }
                }

                // Never hijack plain keys when editing text or interacting with a WebView.
                if FocusModeKeyMonitor.shouldDeferPlainKey(to: hostWindow.firstResponder) {
                    return event
                }

                if mods.isEmpty && event.keyCode == 53, let onEscape = self.onEscape {
                    onEscape()
                    return nil
                }

                guard self.enabled, mods.isEmpty else { return event }
                guard event.keyCode == 126 || event.keyCode == 125 else { return event }
                self.onMove(event.keyCode == 126 ? -1 : 1)
                return nil
            }
        }

        func remove() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        fileprivate static func isInsideWebView(_ view: NSView) -> Bool {
            var cursor: NSView? = view
            while let current = cursor {
                if current is WKWebView { return true }
                cursor = current.superview
            }
            return false
        }
    }

    @MainActor
    static func shouldDeferPlainKey(to responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        if let textView = responder as? NSTextView {
            return textView.isEditable
        }
        if let textField = responder as? NSTextField {
            return textField.isEditable
        }
        if responder is WKWebView {
            return true
        }
        if let view = responder as? NSView, Coordinator.isInsideWebView(view) {
            return true
        }
        return false
    }
}
