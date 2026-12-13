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

    @Test func animatedSVGSwapsBetweenStaticAndAnimatedWhenHostVisibilityToggles() async throws {
        final class LoadWaiter: NSObject, WKNavigationDelegate {
            var onFinish: (() -> Void)?
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
                onFinish?()
                onFinish = nil
            }
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferAnimToggle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let animSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 40" width="120" height="40">
          <style>@keyframes p { 0% { opacity: 0.4; } 100% { opacity: 1; } } .r { animation: p 2s infinite; }</style>
          <rect class="r" width="100" height="30" fill="#165a9e"/>
        </svg>
        """
        try animSVG.write(to: dir.appendingPathComponent("flow.svg"), atomically: true, encoding: .utf8)

        let processed = InterviewProjectDocRenderer.preprocessMarkdown(
            "![图1](./flow.svg)\n\n<div style=\"height:2400px;\"></div>\n\n![图2](./flow.svg)",
            sourceDirectory: dir,
            questionDisplayIDs: []
        )
        let html = InterviewProjectDocRenderer.buildHTML(preprocessedMarkdown: processed, isDark: false)

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(WebAssetsSchemeHandler(), forURLScheme: "way2offer-asset")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        let webView = VisibilityAwareWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 500), configuration: config)
        let waiter = LoadWaiter()
        webView.navigationDelegate = waiter
        window.contentView = webView

        // Offscreen window is not effectively visible.
        #expect(!webView.isEffectivelyVisible)

        await withCheckedContinuation { continuation in
            waiter.onFinish = { continuation.resume() }
            webView.loadHTMLString(html, baseURL: URL(string: "way2offer-asset://local/")!)
        }
        try await Task.sleep(for: .milliseconds(250))

        // Starts paused (static src) for both images while hostAnimationsActive is false.
        let initialStates = try await webView.evaluateJavaScript("""
            Array.from(document.querySelectorAll('img.doc-img')).map(img => ({
                isStatic: img.getAttribute('src') === img.dataset.staticSrc,
                isAnimated: img.getAttribute('src') === img.dataset.animatedSrc,
                hasBoth: Boolean(img.dataset.staticSrc && img.dataset.animatedSrc && img.dataset.staticSrc !== img.dataset.animatedSrc)
            }))
        """) as? [[String: Any]] ?? []
        #expect(initialStates.count == 2)
        #expect(initialStates[0]["hasBoth"] as? Bool == true)
        #expect(initialStates[0]["isStatic"] as? Bool == true)
        #expect(initialStates[1]["isStatic"] as? Bool == true)

        // Activating host animations plays ONLY the in-viewport image; offscreen image stays static.
        _ = try await webView.evaluateJavaScript("window.__setAnimationsActive(true)")
        try await Task.sleep(for: .milliseconds(150))
        let activeStates = try await webView.evaluateJavaScript("""
            Array.from(document.querySelectorAll('img.doc-img')).map(img => img.getAttribute('src') === img.dataset.animatedSrc)
        """) as? [Bool] ?? []
        #expect(activeStates == [true, false])

        // Pausing host animations immediately freezes the visible image back to static.
        _ = try await webView.evaluateJavaScript("window.__setAnimationsActive(false)")
        try await Task.sleep(for: .milliseconds(100))
        let pausedStates = try await webView.evaluateJavaScript("""
            Array.from(document.querySelectorAll('img.doc-img')).map(img => img.getAttribute('src') === img.dataset.staticSrc)
        """) as? [Bool] ?? []
        #expect(pausedStates == [true, true])
    }
}
