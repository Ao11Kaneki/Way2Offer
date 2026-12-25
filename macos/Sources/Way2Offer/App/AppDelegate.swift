import AppKit

/// Proxies NSWindowDelegate so SwiftUI keeps its internal window lifecycle
/// while close button / Cmd+W hides the main window instead of destroying state.
@MainActor
private final class MainWindowCloseProxy: NSObject, NSWindowDelegate {
    weak var originalDelegate: NSWindowDelegate?
    weak var appDelegate: AppDelegate?

    init(original: NSWindowDelegate?, appDelegate: AppDelegate) {
        self.originalDelegate = original
        self.appDelegate = appDelegate
        super.init()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let appDelegate, !appDelegate.isTerminating {
            appDelegate.hideMainWindow(sender)
            return false
        }
        return originalDelegate?.windowShouldClose?(sender) ?? true
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return originalDelegate?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let originalDelegate, originalDelegate.responds(to: aSelector) {
            return originalDelegate
        }
        return super.forwardingTarget(for: aSelector)
    }
}

// Swift Package executables do not automatically receive the activation policy
// of a bundled macOS application. Without it, mouse clicks can work while the
// app never becomes the keyboard's foreground recipient.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var reopenMainWindow: (() -> Void)?
    private(set) var isTerminating = false
    private weak var mainWindow: NSWindow?
    private var windowProxy: MainWindowCloseProxy?
    private var lastHandledURL: (url: URL, at: Date)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        DQAppearance.applyStored()
        if let url = Bundle.main.url(forResource: "Way2Offer", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = icon
        }
        // Keep shared URLCache lean for long-running background residency.
        URLCache.shared.memoryCapacity = 4 * 1024 * 1024
        URLCache.shared.diskCapacity = 0
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isTerminating = true
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func registerMainWindow(_ window: NSWindow) {
        mainWindow = window
        SecondaryWindowLevelCoordinator.shared.registerMainWindow(window)
        // Only wrap once; re-wrap if SwiftUI replaces the delegate later on macOS 14/15.
        if !(window.delegate is MainWindowCloseProxy) {
            let proxy = MainWindowCloseProxy(original: window.delegate, appDelegate: self)
            windowProxy = proxy
            window.delegate = proxy
        }
    }

    func hideMainWindow(_ window: NSWindow? = nil) {
        let target = window ?? mainWindow
        target?.orderOut(nil)
        // Release transient HTTP/image caches while hidden so background RAM stays minimal.
        URLCache.shared.removeAllCachedResponses()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleOpenURL(url)
        }
    }

    func handleOpenURL(_ url: URL) {
        let now = Date()
        if let prev = lastHandledURL, prev.url == url, now.timeIntervalSince(prev.at) < 0.6 {
            return
        }
        lastHandledURL = (url, now)
        let store = AppWorkspace.store
        if url.scheme == "way2offer", url.host == "interview" {
            switch url.path {
            case "/start", "/continue":
                store.requestInterviewFromWidget(.continueOrBank)
            case "/bank":
                store.requestInterviewFromWidget(.bank)
            case "/free":
                store.requestInterviewFromWidget(.free)
            case "/memorize":
                store.requestInterviewFromWidget(.memorize)
            case "/review":
                store.requestInterviewFromWidget(.review)
            case "/applications":
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let rawSheet = items.first(where: { $0.name == "sheet" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
                let sheetID = (rawSheet == nil || rawSheet!.isEmpty || rawSheet == "__all__") ? nil : rawSheet
                let rawRecord = items.first(where: { $0.name == "record" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
                let recordID = (rawRecord == nil || rawRecord!.isEmpty) ? nil : rawRecord
                store.requestInterviewFromWidget(.applications, sheetID: sheetID, recordID: recordID)
            default:
                store.route = .interview
            }
            showMainWindow()
        } else if url.scheme == "way2offer", url.host == "library" {
            store.route = .library
            store.sheet = nil
            showMainWindow()
        } else if store.openWidgetDestination(url) {
            showMainWindow()
        } else if url.scheme == "way2offer" {
            showMainWindow()
        }
    }

    func showMainWindow() {
        AppWorkspace.store.advanceDay(to: Date())
        AppWorkspace.store.importPendingWidgetActions()
        SecondaryWindowLevelCoordinator.shared.syncAll(appActive: true)
        if let window = mainWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.collectionBehavior.insert(.moveToActiveSpace)
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            if let topSheet = SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: window) {
                topSheet.makeKeyAndOrderFront(nil)
            }
            NSApp.activate()
            return
        }
        for window in NSApp.windows where window.isMiniaturized && !(window is NSPanel) {
            window.deminiaturize(nil)
        }
        reopenMainWindow?()
        NSApp.activate()
    }
}

