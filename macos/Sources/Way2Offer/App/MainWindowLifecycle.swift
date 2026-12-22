import SwiftUI
import AppKit
import Combine

enum MainWindowScene {
    static let id = "way2offer-main-v2"
}

/// Keeps all secondary and descendant windows above the main window while Way2Offer is active,
/// matching the sticky-note floating behavior, and restores `.normal` when switching to other apps.
@MainActor
final class SecondaryWindowLevelCoordinator {
    static let shared = SecondaryWindowLevelCoordinator()

    private weak var mainWindow: NSWindow?
    private let trackedWindows = NSHashTable<NSWindow>.weakObjects()
    private let isAppActiveProvider: @MainActor () -> Bool
    private let allWindowsProvider: @MainActor () -> [NSWindow]
    private var cancellables: Set<AnyCancellable> = []

    init(
        notificationCenter: NotificationCenter = .default,
        isAppActive: @escaping @MainActor () -> Bool = { NSApp?.isActive ?? true },
        allWindows: @escaping @MainActor () -> [NSWindow] = { NSApp?.windows ?? [] }
    ) {
        self.isAppActiveProvider = isAppActive
        self.allWindowsProvider = allWindows

        notificationCenter.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.syncAll(appActive: true) }
            .store(in: &cancellables)
        notificationCenter.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in self?.syncAll(appActive: false) }
            .store(in: &cancellables)
        notificationCenter.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                self?.handleWindowActivated(window)
            }
            .store(in: &cancellables)
        notificationCenter.publisher(for: NSWindow.didBecomeMainNotification)
            .sink { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                self?.handleWindowActivated(window)
            }
            .store(in: &cancellables)
        notificationCenter.publisher(for: NSWindow.willCloseNotification)
            .sink { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                self?.unregister(window)
            }
            .store(in: &cancellables)
    }

    func registerMainWindow(_ window: NSWindow) {
        mainWindow = window
        trackedWindows.remove(window)
        if window.level != .normal {
            window.level = .normal
        }
    }

    func register(_ window: NSWindow, appActive: Bool? = nil) {
        let root = Self.rootAncestor(of: window)
        guard root !== mainWindow else { return }
        trackedWindows.add(root)
        syncLevel(for: root, appActive: appActive)
    }

    func unregister(_ window: NSWindow) {
        trackedWindows.remove(window)
    }

    func syncAll(appActive: Bool? = nil) {
        let active = appActive ?? isAppActiveProvider()
        if mainWindow != nil {
            for window in allWindowsProvider() where window.isVisible || window.isMiniaturized {
                let root = Self.rootAncestor(of: window)
                if shouldAutoTrack(root) {
                    trackedWindows.add(root)
                }
            }
        }
        for window in trackedWindows.allObjects {
            syncLevel(for: window, appActive: active)
        }
    }

    static func rootAncestor(of window: NSWindow) -> NSWindow {
        var current = window
        while let parent = current.sheetParent ?? current.parent {
            current = parent
        }
        return current
    }

    static func topmostAttachedSheet(of window: NSWindow) -> NSWindow? {
        var current = window.attachedSheet
        while let next = current?.attachedSheet {
            current = next
        }
        return current
    }

    private func handleWindowActivated(_ window: NSWindow) {
        let root = Self.rootAncestor(of: window)
        guard shouldAutoTrack(root) else { return }
        register(root)
    }

    private func shouldAutoTrack(_ window: NSWindow) -> Bool {
        guard let mainWindow, window !== mainWindow else { return false }
        guard window.sheetParent == nil, window.parent == nil else { return false }
        guard !(window is NSSavePanel) else { return false }
        guard window.styleMask.contains(.titled), window.canBecomeKey else { return false }
        guard window.level.rawValue <= NSWindow.Level.floating.rawValue else { return false }
        return true
    }

    private func syncLevel(for window: NSWindow, appActive: Bool? = nil) {
        guard window !== mainWindow else {
            if window.level != .normal { window.level = .normal }
            return
        }
        let active = appActive ?? isAppActiveProvider()
        let target: NSWindow.Level = active ? .floating : .normal
        if window.level != target {
            window.level = target
        }
    }
}

private struct MainWindowRegistrar: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window { onWindow(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window { onWindow(window) }
        }
    }
}

/// Capture the scene's openWindow action and NSWindow while alive so closing
/// hides the window in background while preserving exact UI state.
struct MainWindowLifecycle: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    let delegate: AppDelegate

    func body(content: Content) -> some View {
        content
            .background(WindowTitlebarDoubleClick().frame(width: 0, height: 0))
            .background(MainWindowRegistrar { window in
                delegate.registerMainWindow(window)
            }.frame(width: 0, height: 0))
            .onAppear {
                delegate.reopenMainWindow = { openWindow(id: MainWindowScene.id) }
            }
    }
}
