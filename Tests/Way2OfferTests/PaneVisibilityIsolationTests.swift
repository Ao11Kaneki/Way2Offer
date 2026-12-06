import AppKit
import Testing
import WebKit
@testable import Way2Offer

@MainActor
struct PaneVisibilityIsolationTests {
    @Test func hidingViewSetsIsHiddenAndResignsFirstResponderForSelfAndDescendants() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        let childField = NSTextField(frame: NSRect(x: 10, y: 10, width: 100, height: 24))
        let unrelatedField = NSTextField(frame: NSRect(x: 220, y: 10, width: 100, height: 24))
        container.addSubview(childField)
        root.addSubview(container)
        root.addSubview(unrelatedField)
        window.contentView = root

        window.makeFirstResponder(childField)
        #expect(window.firstResponder != nil)

        AppKitVisibility.sync(container, isVisible: false)
        #expect(container.isHidden)
        #expect(window.firstResponder === window)

        // Hiding container must not disturb an unrelated focused control.
        window.makeFirstResponder(unrelatedField)
        let unrelatedResponder = window.firstResponder
        AppKitVisibility.sync(container, isVisible: false)
        #expect(window.firstResponder === unrelatedResponder)

        AppKitVisibility.sync(container, isVisible: true)
        #expect(!container.isHidden)
    }

    @Test func hiddenWebViewIgnoresHitTestAndPageDownWhilePreservingScrollPosition() async throws {
        final class LoadWaiter: NSObject, WKNavigationDelegate {
            var onFinish: (() -> Void)?
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
                onFinish?()
                onFinish = nil
            }
        }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        let webView = VisibilityAwareWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 400), configuration: WKWebViewConfiguration())
        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter
        window.contentView = webView

        await withCheckedContinuation { continuation in
            waiter.onFinish = { continuation.resume() }
            webView.loadHTMLString("<html><body style=\"height:3000px;margin:0;\">doc</body></html>", baseURL: nil)
        }
        let initialY = try await webView.evaluateJavaScript("window.scrollTo(0, 480); window.scrollY;") as? Double ?? -1
        #expect(initialY == 480)

        window.makeFirstResponder(webView)
        AppKitVisibility.sync(webView, isVisible: false)

        #expect(webView.isHidden)
        #expect(webView.hitTest(NSPoint(x: 200, y: 200)) == nil)
        #expect(window.firstResponder === window)

        if let keyEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: String(UnicodeScalar(NSPageDownFunctionKey)!),
            charactersIgnoringModifiers: String(UnicodeScalar(NSPageDownFunctionKey)!),
            isARepeat: false,
            keyCode: 121
        ) {
            window.sendEvent(keyEvent)
        }
        try await Task.sleep(for: .milliseconds(150))

        AppKitVisibility.sync(webView, isVisible: true)
        let scrollY = try await webView.evaluateJavaScript("window.scrollY") as? Double ?? -1
        #expect(scrollY == 480)
    }
}
