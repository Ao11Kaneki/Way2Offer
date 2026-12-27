import AppKit
import Combine
import SwiftUI

enum QuickNoteWindowGeometry {
    static let collapsedHeight: CGFloat = 40
    static let expandedMinSize = NSSize(width: 320, height: 260)
    static let collapsedMinWidth: CGFloat = 260
    static let collapsedMaxWidth: CGFloat = 320

    static func collapsedFrame(from current: NSRect, height: CGFloat = collapsedHeight) -> NSRect {
        let width = min(max(current.width, collapsedMinWidth), collapsedMaxWidth)
        return NSRect(x: current.minX, y: current.maxY - height, width: width, height: height)
    }

    static func expandedFrame(
        from current: NSRect,
        restoredHeight: CGFloat,
        restoredWidth: CGFloat? = nil,
        minSize: NSSize = expandedMinSize,
        visibleFrame: NSRect?
    ) -> NSRect {
        let targetHeight = max(restoredHeight, minSize.height)
        let clampedHeight = visibleFrame.map { min(targetHeight, max(minSize.height, $0.height - 24)) } ?? targetHeight
        let clampedWidth = max(restoredWidth ?? current.width, minSize.width)
        var originY = current.maxY - clampedHeight
        if let visibleFrame {
            originY = max(visibleFrame.minY + 12, originY)
        }
        return NSRect(x: current.minX, y: originY, width: clampedWidth, height: clampedHeight)
    }
}

private final class QuickNoteNSWindow: NSWindow {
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

struct QuickNoteAgentPromptRequest: Identifiable {
    let id = UUID()
    let initialScope: QuickNotePromptScope
    let preselectedNoteIDs: Set<UUID>
}

/// Manages multiple independent, freely movable native macOS windows for individual sticky notes.
@MainActor
final class QuickNoteWindowManager: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var openNoteIDs: Set<UUID> = []
    @Published private(set) var collapsedNoteIDs: Set<UUID> = []
    @Published var agentPromptRequest: QuickNoteAgentPromptRequest?

    private var windows: [UUID: QuickNoteNSWindow] = [:]
    private var expandedSizes: [UUID: NSSize] = [:]
    private var cascadeOffset: CGFloat = 0
    private var lastFocusedNoteID: UUID?
    private weak var lastNoteStore: QuickNoteStore?
    private let levelCoordinator: SecondaryWindowLevelCoordinator

    init(levelCoordinator: SecondaryWindowLevelCoordinator = .shared) {
        self.levelCoordinator = levelCoordinator
        super.init()
    }

    func isOpen(_ noteID: UUID) -> Bool {
        openNoteIDs.contains(noteID)
    }

    func isCollapsed(_ noteID: UUID) -> Bool {
        collapsedNoteIDs.contains(noteID)
    }

    func openWindow(
        for noteID: UUID,
        noteStore: QuickNoteStore,
        interview: InterviewStore,
        quota: QuotaStore
    ) {
        lastNoteStore = noteStore
        if let existing = windows[noteID] {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            if collapsedNoteIDs.contains(noteID) { toggleCollapse(for: noteID) }
            levelCoordinator.register(existing)
            activateWindow(existing, noteID: noteID)
            return
        }

        let initialSize = NSSize(width: 400, height: 390)
        let origin = nextWindowOrigin(size: initialSize)
        let window = QuickNoteNSWindow(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.tabbingMode = .disallowed
        window.backgroundColor = DQStyle.adaptiveNSColor(light: 0xFFFFFF, dark: 0x141F33)
        window.minSize = QuickNoteWindowGeometry.expandedMinSize
        window.title = noteStore.note(id: noteID)?.displayTitle ?? "便签"
        window.delegate = self
        window.onMiniaturize = { [weak self] in
            self?.toggleCollapse(for: noteID)
        }
        window.onExpandIfCollapsed = { [weak self] in
            guard let self, self.collapsedNoteIDs.contains(noteID) else { return false }
            self.toggleCollapse(for: noteID)
            return true
        }

        let content = QuickNoteFloatingWindowView(
            noteID: noteID,
            windowManager: self
        )
        .environmentObject(noteStore)
        .environmentObject(interview)
        .environmentObject(quota)
        .tint(DQStyle.accent)
        .foregroundStyle(DQStyle.ink)

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        // Wrap NSHostingView in a plain container so its top safe-area inset (32pt on macOS 26+)
        // does not inflate the window's minimum height to 72pt when collapsed to 40pt.
        let container = NSView(frame: NSRect(origin: .zero, size: initialSize))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        hosting.translatesAutoresizingMaskIntoConstraints = true
        container.addSubview(hosting)
        window.contentView = container
        windows[noteID] = window
        openNoteIDs.insert(noteID)
        levelCoordinator.register(window)
        activateWindow(window, noteID: noteID)
    }

    @discardableResult
    func createAndOpenWindow(
        dayKey: String? = nil,
        noteStore: QuickNoteStore,
        interview: InterviewStore,
        quota: QuotaStore
    ) -> QuickNote {
        let note = noteStore.createNote(dayKey: dayKey)
        openWindow(for: note.id, noteStore: noteStore, interview: interview, quota: quota)
        return note
    }

    func closeWindow(for noteID: UUID) {
        guard let window = windows.removeValue(forKey: noteID) else { return }
        levelCoordinator.unregister(window)
        window.makeFirstResponder(nil)
        lastNoteStore?.flushPendingSave()
        openNoteIDs.remove(noteID)
        collapsedNoteIDs.remove(noteID)
        expandedSizes.removeValue(forKey: noteID)
        window.onMiniaturize = nil
        window.onExpandIfCollapsed = nil
        window.delegate = nil
        window.close()
    }

    func toggleCollapse(for noteID: UUID) {
        guard let window = windows[noteID] else { return }
        if collapsedNoteIDs.contains(noteID) {
            collapsedNoteIDs.remove(noteID)
            let saved = expandedSizes[noteID] ?? NSSize(width: 400, height: 390)
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame
            let target = QuickNoteWindowGeometry.expandedFrame(
                from: window.frame,
                restoredHeight: saved.height,
                restoredWidth: saved.width,
                visibleFrame: visible
            )
            window.minSize = QuickNoteWindowGeometry.expandedMinSize
            window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            window.setFrame(target, display: true, animate: false)
        } else {
            window.makeFirstResponder(nil)
            lastNoteStore?.flushPendingSave()
            expandedSizes[noteID] = NSSize(
                width: max(window.frame.width, QuickNoteWindowGeometry.expandedMinSize.width),
                height: max(window.frame.height, QuickNoteWindowGeometry.expandedMinSize.height)
            )
            collapsedNoteIDs.insert(noteID)
            let h = QuickNoteWindowGeometry.collapsedHeight
            window.minSize = NSSize(width: QuickNoteWindowGeometry.collapsedMinWidth, height: h)
            window.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: h)
            let target = QuickNoteWindowGeometry.collapsedFrame(from: window.frame, height: h)
            window.setFrame(target, display: true, animate: false)
        }
    }

    func updateWindowTitle(for noteID: UUID, title: String) {
        guard let window = windows[noteID], window.title != title else { return }
        window.title = title
    }

    func openAgentPromptWindow(
        noteStore: QuickNoteStore,
        interview: InterviewStore,
        quota: QuotaStore,
        initialScope: QuickNotePromptScope,
        preselectedNoteIDs: Set<UUID> = []
    ) {
        agentPromptRequest = QuickNoteAgentPromptRequest(
            initialScope: initialScope,
            preselectedNoteIDs: preselectedNoteIDs
        )
        (NSApp?.delegate as? AppDelegate)?.showMainWindow()
    }

    func closeAgentPromptWindow() {
        agentPromptRequest = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow else { return }
        guard let match = windows.first(where: { $0.value === closed })?.key else { return }
        levelCoordinator.unregister(closed)
        closed.makeFirstResponder(nil)
        lastNoteStore?.flushPendingSave()
        windows.removeValue(forKey: match)
        openNoteIDs.remove(match)
        collapsedNoteIDs.remove(match)
        expandedSizes.removeValue(forKey: match)
    }

    private func activateWindow(_ window: NSWindow, noteID: UUID) {
        lastFocusedNoteID = noteID
        NSApp?.activate()
        let focusTarget = SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: window) ?? window
        focusTarget.makeKeyAndOrderFront(nil)
        // Re-assert key focus on the next tick so dismissing a SwiftUI popover cannot steal it back.
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window,
                  self.lastFocusedNoteID == noteID,
                  self.windows[noteID] === window,
                  window.isVisible else { return }
            NSApp?.activate()
            let target = SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: window) ?? window
            target.makeKeyAndOrderFront(nil)
        }
    }

    private func nextWindowOrigin(size: NSSize) -> NSPoint {
        let visible = (NSApp?.keyWindow?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let baseX = visible.midX - size.width / 2 + 120 + cascadeOffset
        let baseY = visible.midY - size.height / 2 + 40 - cascadeOffset
        cascadeOffset = (cascadeOffset + 28).truncatingRemainder(dividingBy: 140)
        let x = min(max(baseX, visible.minX + 24), visible.maxX - size.width - 24)
        let y = min(max(baseY, visible.minY + 24), visible.maxY - size.height - 24)
        return NSPoint(x: x, y: y)
    }
}

private struct QuickNoteFloatingWindowView: View {
    let noteID: UUID
    @ObservedObject var windowManager: QuickNoteWindowManager
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var quota: QuotaStore
    @State private var confirmDelete = false
    @State private var previewMarkdown = false
    @State private var focusBridge = QuickNoteFocusBridge()

    private var note: QuickNote? { noteStore.note(id: noteID) }
    private var collapsed: Bool { windowManager.isCollapsed(noteID) }

    var body: some View {
        Group {
            if let note {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Spacer().frame(width: 66)
                        if collapsed {
                            Text(note.displayTitle)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DQStyle.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            Button {
                                windowManager.toggleCollapse(for: noteID)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .buttonStyle(DQIconButtonStyle())
                            .help("展开便签")
                        } else {
                            Text(note.dayKey)
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(DQStyle.track, in: Capsule())
                            Spacer(minLength: 4)
                            Button {
                                noteStore.togglePinned(id: noteID)
                            } label: {
                                Image(systemName: note.pinned ? "pin.fill" : "pin")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(note.pinned ? DQStyle.accent : DQStyle.secondary)
                            }
                            .buttonStyle(DQIconButtonStyle(active: note.pinned))
                            .help(note.pinned ? "取消置顶" : "置顶便签")

                            Button {
                                if previewMarkdown {
                                    previewMarkdown = false
                                    DispatchQueue.main.async { focusBridge.insertCodeBlock() }
                                } else {
                                    focusBridge.insertCodeBlock()
                                }
                            } label: {
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                                    .font(.system(size: 10.5))
                            }
                            .buttonStyle(DQIconButtonStyle())
                            .help("插入代码块")

                            Button {
                                previewMarkdown.toggle()
                            } label: {
                                Image(systemName: previewMarkdown ? "pencil" : "eye")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(previewMarkdown ? DQStyle.accent : DQStyle.secondary)
                            }
                            .buttonStyle(DQIconButtonStyle(active: previewMarkdown))
                            .help(previewMarkdown ? "返回编辑" : "预览 Markdown")

                            Button {
                                windowManager.toggleCollapse(for: noteID)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .buttonStyle(DQIconButtonStyle())
                            .help("收起为标题条")
                        }
                        Button {
                            windowManager.openAgentPromptWindow(
                                noteStore: noteStore,
                                interview: interview,
                                quota: quota,
                                initialScope: .single(noteID),
                                preselectedNoteIDs: [noteID]
                            )
                        } label: {
                            if collapsed {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11.5, weight: .medium))
                            } else {
                                Label("问 Agent", systemImage: "sparkles")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .help("问外部 Agent")

                        if !collapsed {
                            Button {
                                if note.isEmpty {
                                    windowManager.closeWindow(for: noteID)
                                    noteStore.deleteNote(id: noteID)
                                } else {
                                    confirmDelete = true
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11.5))
                            }
                            .buttonStyle(DQIconButtonStyle())
                            .help("删除便签")
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: QuickNoteWindowGeometry.collapsedHeight)
                    .background(DQStyle.surface)

                    if !collapsed {
                        Rectangle().fill(DQStyle.line).frame(height: 1)

                        VStack(alignment: .leading, spacing: 8) {
                            QuickNoteTitleField(
                                placeholder: "便签标题",
                                text: note.title,
                                fontSize: 15,
                                onTextChange: { newValue in
                                    noteStore.updateNote(id: noteID, title: newValue)
                                    windowManager.updateWindowTitle(
                                        for: noteID,
                                        title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                                    )
                                },
                                onSubmit: {
                                    if previewMarkdown {
                                        previewMarkdown = false
                                        DispatchQueue.main.async { focusBridge.focusBody() }
                                    } else {
                                        focusBridge.focusBody()
                                    }
                                }
                            )
                            .padding(.horizontal, 14)
                            .padding(.top, 12)

                            Divider().padding(.horizontal, 14)

                            if previewMarkdown {
                                ScrollView {
                                    Group {
                                        if note.trimmedContent.isEmpty {
                                            Text("暂无内容")
                                                .font(.system(size: 13))
                                                .foregroundStyle(DQStyle.secondary.opacity(0.6))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        } else {
                                            InterviewMarkdownView(text: note.content, fontSize: 13, libraryRoot: interview.root)
                                                .textSelection(.enabled)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.bottom, 6)
                            } else {
                                ZStack(alignment: .topLeading) {
                                    if note.content.isEmpty {
                                        Text("支持 Markdown 与 ``` 代码块，随手记录灵感或待查知识点…")
                                            .font(.system(size: 13))
                                            .foregroundStyle(DQStyle.secondary.opacity(0.5))
                                            .padding(.horizontal, 15)
                                            .padding(.top, 6)
                                            .allowsHitTesting(false)
                                    }
                                    QuickNoteBodyEditor(
                                        text: note.content,
                                        fontSize: 13,
                                        lineSpacing: 4,
                                        contentInset: NSSize(width: 10, height: 6),
                                        focusBridge: focusBridge,
                                        autoFocusOnAppear: true,
                                        onTextChange: { newValue in
                                            noteStore.updateNote(id: noteID, content: newValue)
                                            windowManager.updateWindowTitle(
                                                for: noteID,
                                                title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                                            )
                                        }
                                    )
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.bottom, 6)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(collapsed ? DQStyle.surface : DQStyle.canvas)
                .ignoresSafeArea(edges: .top)
                .confirmationDialog("删除这条便签？", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("删除", role: .destructive) {
                        windowManager.closeWindow(for: noteID)
                        noteStore.deleteNote(id: noteID)
                    }
                } message: {
                    Text("删除后不可恢复。")
                }
            } else {
                InterviewEmptyState(icon: "note.text", title: "该便签已删除", detail: "可以关闭此窗口。")
                    .background(DQStyle.canvas)
            }
        }
        .onDisappear {
            noteStore.flushPendingSave()
        }
    }
}
