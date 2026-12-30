import AppKit
import SwiftUI

enum InterviewDetailWindowGeometry {
    static let collapsedHeight: CGFloat = 40
    static let collapsedMinWidth: CGFloat = 280
    static let collapsedMaxWidth: CGFloat = 360
    static let minSize = NSSize(width: 520, height: 400)

    static func defaultSize(for tab: InterviewDetailTab) -> NSSize {
        switch tab {
        case .projectDoc, .experienceDoc, .resume:
            NSSize(width: 900, height: 740)
        case .question, .personalInterview, .externalInterview:
            NSSize(width: 780, height: 680)
        }
    }

    static func collapsedFrame(from current: NSRect, height: CGFloat = collapsedHeight) -> NSRect {
        let width = min(max(current.width, collapsedMinWidth), collapsedMaxWidth)
        return NSRect(x: current.minX, y: current.maxY - height, width: width, height: height)
    }

    static func expandedFrame(
        from current: NSRect,
        restoredSize: NSSize,
        minSize: NSSize = minSize,
        visibleFrame: NSRect?
    ) -> NSRect {
        let targetHeight = max(restoredSize.height, minSize.height)
        let targetWidth = max(restoredSize.width, minSize.width)
        let clampedHeight = visibleFrame.map { min(targetHeight, max(minSize.height, $0.height - 24)) } ?? targetHeight
        let clampedWidth = visibleFrame.map { min(targetWidth, max(minSize.width, $0.width - 24)) } ?? targetWidth
        var originX = current.minX
        var originY = current.maxY - clampedHeight
        if let visibleFrame {
            originX = min(max(originX, visibleFrame.minX + 12), visibleFrame.maxX - clampedWidth - 12)
            originY = min(max(originY, visibleFrame.minY + 12), visibleFrame.maxY - clampedHeight - 12)
        }
        return NSRect(x: originX, y: originY, width: clampedWidth, height: clampedHeight)
    }

    static func frame(
        forDropPoint dropPoint: NSPoint?,
        size: NSSize,
        visibleFrame: NSRect,
        cascadeOffset: CGFloat = 0
    ) -> NSRect {
        let margin: CGFloat = 16
        let maxW = max(320, visibleFrame.width - margin * 2)
        let maxH = max(280, visibleFrame.height - margin * 2)
        let width = min(max(size.width, min(minSize.width, maxW)), maxW)
        let height = min(max(size.height, min(minSize.height, maxH)), maxH)

        let rawX: CGFloat
        let rawY: CGFloat
        if let dropPoint {
            rawX = dropPoint.x - width / 2
            rawY = dropPoint.y - height + 18
        } else {
            rawX = visibleFrame.midX - width / 2 + 48 + cascadeOffset
            rawY = visibleFrame.midY - height / 2 + 24 - cascadeOffset
        }

        let x = min(max(rawX, visibleFrame.minX + margin), visibleFrame.maxX - width - margin)
        let y = min(max(rawY, visibleFrame.minY + margin), visibleFrame.maxY - height - margin)
        return NSRect(x: x, y: y, width: width, height: height)
    }
}

private final class InterviewDetailNSWindow: NSWindow {
    var onMiniaturize: (() -> Void)?
    var onExpandIfCollapsed: (() -> Bool)?

    override func miniaturize(_ sender: Any?) {
        if let onMiniaturize {
            onMiniaturize()
        } else {
            super.miniaturize(sender)
        }
    }

    override func zoom(_ sender: Any?) {
        if onExpandIfCollapsed?() == true { return }
        super.zoom(sender)
    }
}

@MainActor
struct InterviewDetailDockTarget {
    let dockZoneScreenRect: () -> NSRect?
    let insertionIndex: (NSPoint) -> Int
    let onDock: (InterviewDetailTab, Int?, Double) -> Void
}

/// Manages standalone, resizable macOS windows detached from knowledge-library detail tabs.
@MainActor
final class InterviewDetailWindowManager: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var openTabs: Set<InterviewDetailTab> = []
    @Published private(set) var collapsedTabs: Set<InterviewDetailTab> = []
    @Published private(set) var dockHoverTab: InterviewDetailTab?
    @Published private(set) var dockHoverInsertIndex: Int?

    var dockTarget: InterviewDetailDockTarget?

    private var windows: [InterviewDetailTab: InterviewDetailNSWindow] = [:]
    private var expandedSizes: [InterviewDetailTab: NSSize] = [:]
    private var docScrollPositions: [InterviewDetailTab: Double] = [:]
    private var draggingTab: InterviewDetailTab?
    private var dragEndTimer: Timer?
    private var suppressMoveTracking = false
    private var cascadeOffset: CGFloat = 0
    private let levelCoordinator: SecondaryWindowLevelCoordinator

    init(levelCoordinator: SecondaryWindowLevelCoordinator = .shared) {
        self.levelCoordinator = levelCoordinator
        super.init()
    }

    func isOpen(_ tab: InterviewDetailTab) -> Bool {
        openTabs.contains(tab)
    }

    func isCollapsed(_ tab: InterviewDetailTab) -> Bool {
        collapsedTabs.contains(tab)
    }

    func updateDocScrollY(for tab: InterviewDetailTab, scrollY: Double) {
        docScrollPositions[tab] = scrollY
    }

    func openWindow(
        for tab: InterviewDetailTab,
        dropScreenPoint: NSPoint? = nil,
        initialScrollY: Double = 0,
        store: InterviewStore,
        quota: QuotaStore,
        noteStore: QuickNoteStore,
        noteWindows: QuickNoteWindowManager
    ) {
        if let existing = windows[tab] {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            if collapsedTabs.contains(tab) { toggleCollapse(for: tab) }
            if let dropScreenPoint {
                let targetVisible = screenVisibleFrame(containing: dropScreenPoint)
                let relocated = InterviewDetailWindowGeometry.frame(
                    forDropPoint: dropScreenPoint,
                    size: existing.frame.size,
                    visibleFrame: targetVisible
                )
                withSuppressedMoveTracking { existing.setFrameOrigin(relocated.origin) }
            }
            levelCoordinator.register(existing)
            activate(existing)
            return
        }

        let defaultSize = InterviewDetailWindowGeometry.defaultSize(for: tab)
        let visibleFrame = screenVisibleFrame(containing: dropScreenPoint)
        let offset = dropScreenPoint == nil ? nextCascadeOffset() : 0
        let frame = InterviewDetailWindowGeometry.frame(
            forDropPoint: dropScreenPoint,
            size: defaultSize,
            visibleFrame: visibleFrame,
            cascadeOffset: offset
        )

        let window = InterviewDetailNSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.tabbingMode = .disallowed
        window.minSize = InterviewDetailWindowGeometry.minSize
        window.backgroundColor = DQStyle.adaptiveNSColor(light: 0xF5F7FA, dark: 0x0E1523)
        window.title = tab.metadata(in: store).title
        window.delegate = self
        window.onMiniaturize = { [weak self] in
            self?.toggleCollapse(for: tab)
        }
        window.onExpandIfCollapsed = { [weak self] in
            guard let self, self.collapsedTabs.contains(tab) else { return false }
            self.toggleCollapse(for: tab)
            return true
        }

        docScrollPositions[tab] = initialScrollY
        let headerRoot = InterviewDetachedHeaderView(
            tab: tab,
            windowManager: self,
            store: store
        )
        .tint(DQStyle.accent)
        .foregroundStyle(DQStyle.ink)

        let bodyRoot = InterviewDetachedBodyView(
            tab: tab,
            initialScrollY: initialScrollY,
            windowManager: self,
            store: store,
            quota: quota,
            noteStore: noteStore,
            noteWindows: noteWindows
        )
        .environmentObject(store)
        .environmentObject(quota)
        .environmentObject(noteStore)
        .environmentObject(noteWindows)
        .environmentObject(self)
        .environment(\.interviewLibraryRoot, store.root)
        .environment(\.isPaneVisible, true)
        .environment(\.locale, quota.language.locale)
        .tint(DQStyle.accent)
        .foregroundStyle(DQStyle.ink)

        let headerHosting = NSHostingView(rootView: headerRoot)
        headerHosting.sizingOptions = []
        let bodyHosting = NSHostingView(rootView: bodyRoot)
        bodyHosting.sizingOptions = []
        // Plain NSView container prevents macOS 26+ safe-area insets from inflating collapsed height above 40pt
        // and freezes bodyHosting's frame while collapsed so PDF zoom, WKWebView, and ScrollView state survive intact.
        let container = DetachedDetailContainerView(
            frame: NSRect(origin: .zero, size: frame.size),
            headerView: headerHosting,
            bodyView: bodyHosting
        )
        window.contentView = container
        windows[tab] = window
        openTabs.insert(tab)
        levelCoordinator.register(window)
        activate(window)
    }

    func closeWindow(for tab: InterviewDetailTab) {
        guard let window = windows.removeValue(forKey: tab) else { return }
        if draggingTab == tab {
            draggingTab = nil
            stopDragEndTimer()
        }
        if dockHoverTab == tab {
            dockHoverTab = nil
            dockHoverInsertIndex = nil
        }
        levelCoordinator.unregister(window)
        openTabs.remove(tab)
        collapsedTabs.remove(tab)
        expandedSizes.removeValue(forKey: tab)
        docScrollPositions.removeValue(forKey: tab)
        window.onMiniaturize = nil
        window.onExpandIfCollapsed = nil
        window.makeFirstResponder(nil)
        window.delegate = nil
        window.contentView = nil
        window.close()
    }

    func closeAllWindows() {
        for tab in Array(windows.keys) {
            closeWindow(for: tab)
        }
    }

    func toggleCollapse(for tab: InterviewDetailTab) {
        guard let window = windows[tab] else { return }
        let container = window.contentView as? DetachedDetailContainerView
        if collapsedTabs.contains(tab) {
            collapsedTabs.remove(tab)
            let saved = expandedSizes[tab] ?? InterviewDetailWindowGeometry.defaultSize(for: tab)
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame
            let target = InterviewDetailWindowGeometry.expandedFrame(
                from: window.frame,
                restoredSize: saved,
                visibleFrame: visible
            )
            window.minSize = InterviewDetailWindowGeometry.minSize
            window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            withSuppressedMoveTracking { window.setFrame(target, display: true, animate: false) }
            container?.setCollapsed(false)
        } else {
            guard window.attachedSheet == nil else { return }
            window.makeFirstResponder(nil)
            expandedSizes[tab] = NSSize(
                width: max(window.frame.width, InterviewDetailWindowGeometry.minSize.width),
                height: max(window.frame.height, InterviewDetailWindowGeometry.minSize.height)
            )
            container?.setCollapsed(true)
            collapsedTabs.insert(tab)
            let h = InterviewDetailWindowGeometry.collapsedHeight
            window.minSize = NSSize(width: InterviewDetailWindowGeometry.collapsedMinWidth, height: h)
            window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: h)
            let target = InterviewDetailWindowGeometry.collapsedFrame(from: window.frame, height: h)
            withSuppressedMoveTracking { window.setFrame(target, display: true, animate: false) }
        }
    }

    func dockBack(tab: InterviewDetailTab, insertIndex: Int? = nil) {
        let scrollY = docScrollPositions[tab] ?? 0
        dockHoverTab = nil
        dockHoverInsertIndex = nil
        draggingTab = nil
        stopDragEndTimer()
        if let target = dockTarget {
            target.onDock(tab, insertIndex, scrollY)
        }
        closeWindow(for: tab)
        (NSApp?.delegate as? AppDelegate)?.showMainWindow()
    }

    func updateWindowTitle(for tab: InterviewDetailTab, title: String) {
        guard let window = windows[tab], window.title != title else { return }
        window.title = title
    }

    func windowDidMove(_ notification: Notification) {
        guard !suppressMoveTracking,
              let moved = notification.object as? NSWindow,
              let tab = tabForWindow(moved),
              (NSEvent.pressedMouseButtons & 1) != 0 else { return }
        draggingTab = tab
        updateDockHover(for: tab, window: moved, cursor: NSEvent.mouseLocation)
        startDragEndTimerIfNeeded()
    }

    func finishWindowDrag(for window: NSWindow) {
        stopDragEndTimer()
        guard let tab = tabForWindow(window) else { return }
        let wasTracking = draggingTab == tab || dockHoverTab == tab
        draggingTab = nil
        window.alphaValue = 1.0
        guard wasTracking || dockTarget != nil else { return }

        let cursor = NSEvent.mouseLocation
        if let target = dockTarget,
           let zone = target.dockZoneScreenRect(),
           InterviewTabDragLogic.isInsideDockZone(cursor: cursor, dockZoneRect: zone) {
            let idx = target.insertionIndex(cursor)
            dockBack(tab: tab, insertIndex: idx)
        } else {
            dockHoverTab = nil
            dockHoverInsertIndex = nil
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow,
              let match = tabForWindow(closed) else { return }
        if draggingTab == match {
            draggingTab = nil
            stopDragEndTimer()
        }
        if dockHoverTab == match {
            dockHoverTab = nil
            dockHoverInsertIndex = nil
        }
        levelCoordinator.unregister(closed)
        closed.makeFirstResponder(nil)
        windows.removeValue(forKey: match)
        openTabs.remove(match)
        collapsedTabs.remove(match)
        expandedSizes.removeValue(forKey: match)
        docScrollPositions.removeValue(forKey: match)
        closed.contentView = nil
    }

    private func tabForWindow(_ window: NSWindow) -> InterviewDetailTab? {
        windows.first(where: { $0.value === window })?.key
    }

    private func withSuppressedMoveTracking(_ work: () -> Void) {
        suppressMoveTracking = true
        defer { suppressMoveTracking = false }
        work()
    }

    private func updateDockHover(for tab: InterviewDetailTab, window: NSWindow, cursor: NSPoint) {
        if let target = dockTarget,
           let zone = target.dockZoneScreenRect(),
           InterviewTabDragLogic.isInsideDockZone(cursor: cursor, dockZoneRect: zone) {
            dockHoverTab = tab
            dockHoverInsertIndex = target.insertionIndex(cursor)
            if window.alphaValue != 0.82 { window.alphaValue = 0.82 }
        } else {
            if dockHoverTab == tab {
                dockHoverTab = nil
                dockHoverInsertIndex = nil
            }
            if window.alphaValue != 1.0 { window.alphaValue = 1.0 }
        }
    }

    private func startDragEndTimerIfNeeded() {
        guard dragEndTimer == nil else { return }
        let timer = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollDragEnd()
            }
        }
        dragEndTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopDragEndTimer() {
        dragEndTimer?.invalidate()
        dragEndTimer = nil
    }

    private func pollDragEnd() {
        guard let tab = draggingTab, let window = windows[tab] else {
            stopDragEndTimer()
            draggingTab = nil
            return
        }
        if (NSEvent.pressedMouseButtons & 1) == 0 {
            finishWindowDrag(for: window)
        } else {
            updateDockHover(for: tab, window: window, cursor: NSEvent.mouseLocation)
        }
    }

    private func activate(_ window: NSWindow) {
        NSApp?.activate()
        let target = SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: window) ?? window
        target.makeKeyAndOrderFront(nil)
    }

    private func screenVisibleFrame(containing point: NSPoint?) -> NSRect {
        if let point, let matched = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return matched.visibleFrame
        }
        return (NSApp?.keyWindow?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    }

    private func nextCascadeOffset() -> CGFloat {
        let current = cascadeOffset
        cascadeOffset = (cascadeOffset + 28).truncatingRemainder(dividingBy: 140)
        return current
    }
}

final class DetachedDetailContainerView: NSView {
    let headerView: NSView
    let bodyView: NSView
    private(set) var isCollapsed = false
    private let headerHeight: CGFloat

    override var isFlipped: Bool { true }

    init(
        frame: NSRect,
        headerView: NSView,
        bodyView: NSView,
        headerHeight: CGFloat = InterviewDetailWindowGeometry.collapsedHeight
    ) {
        self.headerView = headerView
        self.bodyView = bodyView
        self.headerHeight = headerHeight
        super.init(frame: frame)
        addSubview(bodyView)
        addSubview(headerView)
        layoutSubviews()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func setCollapsed(_ collapsed: Bool) {
        guard isCollapsed != collapsed else { return }
        isCollapsed = collapsed
        bodyView.isHidden = collapsed
        layoutSubviews()
    }

    override func layout() {
        super.layout()
        layoutSubviews()
    }

    private func layoutSubviews() {
        let w = bounds.width
        let h = bounds.height
        headerView.frame = NSRect(x: 0, y: 0, width: w, height: min(headerHeight, h))
        // Keep bodyView's frame frozen while collapsed so PDFView zoom, WKWebView DOM, and ScrollView offsets survive intact.
        if !isCollapsed {
            bodyView.frame = NSRect(x: 0, y: headerHeight, width: w, height: max(0, h - headerHeight))
        }
    }
}

private struct InterviewDetachedHeaderView: View {
    let tab: InterviewDetailTab
    @ObservedObject var windowManager: InterviewDetailWindowManager
    @ObservedObject var store: InterviewStore

    private var meta: InterviewDetailTabMetadata { tab.metadata(in: store) }
    private var collapsed: Bool { windowManager.isCollapsed(tab) }
    private var isDockHovering: Bool { windowManager.dockHoverTab == tab }

    var body: some View {
        ZStack {
            (isDockHovering ? DQStyle.accent.opacity(0.12) : DQStyle.surface)
            WindowDragHandleView(
                onDoubleClick: { window in
                    window.zoom(nil)
                },
                onDragEnded: { window in
                    windowManager.finishWindowDrag(for: window)
                }
            )
            HStack(spacing: 6) {
                Spacer().frame(width: 66)
                Image(systemName: meta.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DQStyle.accent)
                    .allowsHitTesting(false)
                Text(meta.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DQStyle.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .allowsHitTesting(false)
                if isDockHovering {
                    Text("松开放回标签栏")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                        .fixedSize()
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 4)
                Button {
                    windowManager.toggleCollapse(for: tab)
                } label: {
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(DQIconButtonStyle())
                .help(collapsed ? "展开窗口" : "收起为标题条")

                Button {
                    windowManager.dockBack(tab: tab)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(DQIconButtonStyle())
                .help("放回标签栏")
            }
            .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if !collapsed {
                Rectangle().fill(DQStyle.line).frame(height: 1)
            }
        }
        .ignoresSafeArea(edges: .top)
        .onChange(of: meta.title, initial: true) { _, newTitle in
            windowManager.updateWindowTitle(for: tab, title: newTitle)
        }
    }
}

private struct InterviewDetachedBodyView: View {
    let tab: InterviewDetailTab
    let windowManager: InterviewDetailWindowManager
    @ObservedObject var store: InterviewStore
    let quota: QuotaStore
    let noteStore: QuickNoteStore
    let noteWindows: QuickNoteWindowManager

    @State private var scrollY: Double
    @State private var editor: InterviewQuestion?
    @State private var showPersonalImport = false
    @State private var nextRoundPreviousID: String?

    init(
        tab: InterviewDetailTab,
        initialScrollY: Double,
        windowManager: InterviewDetailWindowManager,
        store: InterviewStore,
        quota: QuotaStore,
        noteStore: QuickNoteStore,
        noteWindows: QuickNoteWindowManager
    ) {
        self.tab = tab
        self.windowManager = windowManager
        self.store = store
        self.quota = quota
        self.noteStore = noteStore
        self.noteWindows = noteWindows
        _scrollY = State(initialValue: initialScrollY)
    }

    private var findTargetKey: String? {
        switch tab {
        case .projectDoc(let id): id
        case .experienceDoc(let id): "exp:" + id
        default: nil
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DQStyle.canvas)
            .ignoresSafeArea(edges: .top)
            .background(
                FocusModeKeyMonitor(
                    active: findTargetKey != nil,
                    enabled: false,
                    onMove: { _ in },
                    onFind: findTargetKey.map { key in
                        { NotificationCenter.default.post(name: .way2offerFindInDoc, object: key) }
                    }
                )
                .frame(width: 0, height: 0)
            )
            .sheet(item: $editor) { question in
                InterviewQuestionEditor(store: store, question: question)
            }
            .sheet(isPresented: $showPersonalImport, onDismiss: { nextRoundPreviousID = nil }) {
                PersonalInterviewImportSheet(store: store, initialPreviousInterviewID: nextRoundPreviousID) { created in
                    openDetached(.personalInterview(created.id))
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        let questionsByID = store.cachedQuestionsByID
        switch tab {
        case .projectDoc(let docID):
            if let doc = store.projectDocs.documents.first(where: { $0.id == docID }) {
                InterviewProjectDocView(
                    doc: doc,
                    store: store,
                    focusDetail: .constant(false),
                    showFocusToggle: false,
                    initialScrollY: scrollY,
                    onScrollYChange: {
                        scrollY = $0
                        windowManager.updateDocScrollY(for: tab, scrollY: $0)
                    },
                    onOpenQuestionByDisplayID: openQuestionByDisplayID
                )
                .id("detached-doc-\(doc.id)")
            } else {
                InterviewEmptyState(icon: "doc.questionmark", title: "文档不存在", detail: "")
            }
        case .experienceDoc(let docID):
            if let doc = store.experienceDocs.documents.first(where: { $0.id == docID }) {
                InterviewExperienceDocView(
                    doc: doc,
                    store: store,
                    focusDetail: .constant(false),
                    showFocusToggle: false,
                    initialScrollY: scrollY,
                    onScrollYChange: {
                        scrollY = $0
                        windowManager.updateDocScrollY(for: tab, scrollY: $0)
                    },
                    onOpenQuestionByDisplayID: openQuestionByDisplayID
                )
                .id("detached-expdoc-\(doc.id)")
            } else {
                InterviewEmptyState(icon: "doc.questionmark", title: "文档不存在", detail: "")
            }
        case .personalInterview(let pid):
            PersonalInterviewDetailColumn(
                store: store,
                interview: store.personalInterviews.first(where: { $0.id == pid }),
                questionsByID: questionsByID,
                focusDetail: .constant(false),
                showFocusToggle: false,
                onJumpToQuestion: { openDetached(.question($0)) },
                onSelectInterview: { openDetached(.personalInterview($0)) },
                onCreateNextRound: { prev in
                    nextRoundPreviousID = prev.id
                    showPersonalImport = true
                },
                onDeleted: {
                    windowManager.closeWindow(for: tab)
                }
            )
        case .externalInterview(let eid):
            ExternalInterviewDetailColumn(
                store: store,
                interview: store.externalInterviews.first(where: { $0.id == eid }),
                questionsByID: questionsByID,
                focusDetail: .constant(false),
                showFocusToggle: false,
                onJumpToQuestion: { openDetached(.question($0)) },
                onStartExam: { ext in
                    store.pendingExternalInterviewExam = ext
                    quota.route = .interview
                    (NSApp?.delegate as? AppDelegate)?.showMainWindow()
                }
            )
        case .resume(let rid):
            InterviewResumeDetailColumn(
                store: store,
                resume: store.resumes.first(where: { $0.id == rid }),
                focusDetail: .constant(false),
                showFocusToggle: false
            )
        case .question(let qid):
            if let q = questionsByID[qid] {
                InterviewQuestionDetailPane(
                    question: q,
                    store: store,
                    positionLabel: nil,
                    companySources: nil,
                    focusDetail: .constant(false),
                    showFocusToggle: false,
                    showEditActions: true,
                    onEdit: { editor = q },
                    onDelete: nil,
                    onOpenRelated: openQuestionByDisplayID
                )
            } else {
                InterviewEmptyState(icon: "text.book.closed", title: "题目不存在或已删除", detail: "")
            }
        }
    }

    private func openQuestionByDisplayID(_ displayID: String) {
        guard let q = store.questions.first(where: { $0.displayID == displayID }) else { return }
        openDetached(.question(q.id))
    }

    private func openDetached(_ target: InterviewDetailTab) {
        windowManager.openWindow(
            for: target,
            dropScreenPoint: nil,
            store: store,
            quota: quota,
            noteStore: noteStore,
            noteWindows: noteWindows
        )
    }
}

private struct WindowDragHandleView: NSViewRepresentable {
    let onDoubleClick: (NSWindow) -> Void
    let onDragEnded: (NSWindow) -> Void

    func makeNSView(context: Context) -> DragNSView {
        let view = DragNSView()
        view.onDoubleClick = onDoubleClick
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: DragNSView, context: Context) {
        nsView.onDoubleClick = onDoubleClick
        nsView.onDragEnded = onDragEnded
    }

    final class DragNSView: NSView {
        var onDoubleClick: ((NSWindow) -> Void)?
        var onDragEnded: ((NSWindow) -> Void)?

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                onDoubleClick?(window)
                return
            }
            window.performDrag(with: event)
            onDragEnded?(window)
        }
    }
}

@MainActor
final class DetailTabDockBridge: ObservableObject {
    weak var detailColumnView: NSView?
    weak var tabStripView: NSView?
    var tabFrames: [InterviewDetailTab: CGRect] = [:]
    var isLibraryVisible = true
    var isDetailCollapsed = false
    var openTabsSnapshot: [InterviewDetailTab] = []

    func dockZoneScreenRect() -> NSRect? {
        guard isLibraryVisible, !isDetailCollapsed,
              let view = detailColumnView,
              let window = view.window,
              window.isVisible, !window.isMiniaturized,
              !view.isHiddenOrHasHiddenAncestor else { return nil }
        let winRect = view.convert(view.bounds, to: nil)
        let screenRect = window.convertToScreen(winRect)
        let stripH = min(36, screenRect.height)
        return NSRect(x: screenRect.minX, y: screenRect.maxY - stripH, width: screenRect.width, height: stripH)
    }

    func insertionIndex(for screenPoint: NSPoint) -> Int {
        guard !openTabsSnapshot.isEmpty,
              let stripView = tabStripView,
              let window = stripView.window else { return openTabsSnapshot.count }
        let winPt = window.convertPoint(fromScreen: screenPoint)
        let stripX = stripView.convert(winPt, from: nil).x
        return InterviewTabDragLogic.dockInsertionIndex(cursorX: stripX, tabs: openTabsSnapshot, frames: tabFrames)
    }
}
