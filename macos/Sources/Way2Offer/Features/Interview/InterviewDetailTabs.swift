import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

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

    @State private var hoveredTab: InterviewDetailTab?
    @State private var draggingTab: InterviewDetailTab?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(tabs) { tab in
                        tabChip(tab)
                            .id(tab)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .dqHorizontalMouseScroll(allowDragPan: false)
            }
            .onChange(of: isVisible ? activeTab : nil, initial: true) { _, target in
                if let target {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
        .frame(height: 36)
        .background(DQStyle.surface.opacity(0.55))
        .overlay(alignment: .bottom) { Rectangle().fill(DQStyle.line).frame(height: 1) }
    }

    private func tabChip(_ tab: InterviewDetailTab) -> some View {
        let isActive = activeTab == tab
        let isHovered = hoveredTab == tab
        let meta = metadata(for: tab)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        return HStack(spacing: 5) {
            Button {
                onSelect(tab)
            } label: {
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
            }
            .buttonStyle(.plain)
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
            shape.strokeBorder(isActive ? DQStyle.accent.opacity(0.35) : (isHovered ? DQStyle.line : .clear), lineWidth: 1)
        )
        .contentShape(shape)
        .onHover { inside in
            if draggingTab != nil && NSEvent.pressedMouseButtons == 0 {
                draggingTab = nil
            }
            hoveredTab = inside ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
        .contextMenu {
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
        .onDrag {
            draggingTab = tab
            return NSItemProvider(object: tab.dragIdentifier as NSString)
        }
        .onDrop(
            of: [.text],
            delegate: TabDropDelegate(target: tab, tabs: tabs, draggingTab: $draggingTab, onMove: onMove)
        )
    }

    private struct TabDropDelegate: DropDelegate {
        let target: InterviewDetailTab
        let tabs: [InterviewDetailTab]
        @Binding var draggingTab: InterviewDetailTab?
        let onMove: (Int, Int) -> Void

        func validateDrop(info: DropInfo) -> Bool {
            draggingTab != nil
        }

        func dropEntered(info: DropInfo) {
            guard let source = draggingTab,
                  source != target,
                  let from = tabs.firstIndex(of: source),
                  let to = tabs.firstIndex(of: target) else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                onMove(from, to > from ? to + 1 : to)
            }
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .move)
        }

        func performDrop(info: DropInfo) -> Bool {
            draggingTab = nil
            return true
        }
    }

    private func metadata(for tab: InterviewDetailTab) -> (icon: String, title: String, tooltip: String) {
        switch tab {
        case .projectDoc(let id):
            let title = docsByID[id]?.title ?? "项目文档"
            return ("doc.richtext", title, title)
        case .experienceDoc(let id):
            let title = experienceDocsByID[id]?.title ?? "实习/正职文档"
            return ("briefcase", title, title)
        case .personalInterview(let id):
            guard let pi = personalInterviewsByID[id] else {
                return ("person.text.rectangle", "个人面经", "个人面经")
            }
            let tip = pi.role.isEmpty ? pi.displayTitle : "\(pi.displayTitle) · \(pi.role)"
            return ("person.text.rectangle", pi.displayTitle, tip)
        case .externalInterview(let id):
            guard let ext = externalInterviewsByID[id] else {
                return ("doc.text.magnifyingglass", "外部面经", "外部面经")
            }
            return ("doc.text.magnifyingglass", ext.displayTitle, ext.name)
        case .resume(let id):
            guard let resume = resumesByID[id] else {
                return ("doc.text", "个人简历", "个人简历")
            }
            return (resume.iconName, resume.title, "\(resume.title) · \(resume.formatLabel)")
        case .question(let id):
            guard let q = questionsByID[id] else {
                return ("text.book.closed", "题目", "题目")
            }
            let icon = q.isAlgorithm ? "chevron.left.forwardslash.chevron.right" : "text.book.closed"
            let label = q.displayID.isEmpty ? q.title : "\(q.displayID) \(q.title)"
            return (icon, label, "\(q.displayID) · \(q.title)")
        }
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
                guard let hostWindow = self.hostView?.window,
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
                if let responder = hostWindow.firstResponder {
                    if responder is NSTextView || responder is NSTextField || responder is WKWebView {
                        return event
                    }
                    if let view = responder as? NSView, Self.isInsideWebView(view) {
                        return event
                    }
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

        private static func isInsideWebView(_ view: NSView) -> Bool {
            var cursor: NSView? = view
            while let current = cursor {
                if current is WKWebView { return true }
                cursor = current.superview
            }
            return false
        }
    }
}
