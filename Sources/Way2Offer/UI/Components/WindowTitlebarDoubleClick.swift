import AppKit
import SwiftUI

/// Fill the current screen's usable area, remembering the user's previous size.
struct WindowMaximization {
    private var restoreFrame: NSRect?
    private var maximizedFrame: NSRect?

    mutating func toggle(current: NSRect, visibleFrame: NSRect) -> NSRect {
        if Self.matches(current, visibleFrame) || maximizedFrame.map({ Self.matches(current, $0) }) == true {
            let previous = restoreFrame ?? NSRect(
                x: visibleFrame.midX - min(980, visibleFrame.width) / 2,
                y: visibleFrame.midY - min(760, visibleFrame.height) / 2,
                width: min(980, visibleFrame.width), height: min(760, visibleFrame.height)
            )
            restoreFrame = nil
            maximizedFrame = nil
            // The display or Dock arrangement may have changed since maximizing.
            let size = NSSize(width: min(previous.width, visibleFrame.width), height: min(previous.height, visibleFrame.height))
            return NSRect(
                x: min(max(previous.minX, visibleFrame.minX), visibleFrame.maxX - size.width),
                y: min(max(previous.minY, visibleFrame.minY), visibleFrame.maxY - size.height),
                width: size.width, height: size.height
            )
        }
        restoreFrame = current
        maximizedFrame = visibleFrame
        return visibleFrame
    }

    private static func matches(_ lhs: NSRect, _ rhs: NSRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 1 && abs(lhs.minY - rhs.minY) < 1 &&
            abs(lhs.width - rhs.width) < 1 && abs(lhs.height - rhs.height) < 1
    }
}

/// Observe only this window's native title bar; leave content and window buttons alone.
struct WindowTitlebarDoubleClick: NSViewRepresentable {
    func makeNSView(context: Context) -> TitlebarObserver { TitlebarObserver() }
    func updateNSView(_ view: TitlebarObserver, context: Context) {}
    static func dismantleNSView(_ view: TitlebarObserver, coordinator: ()) { view.stopObserving() }

    final class TitlebarObserver: NSView {
        private var monitor: Any?
        private var maximization = WindowMaximization()
        private var suppressMouseUp = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                let consumed = MainActor.assumeIsolated { self.map { $0.handle(event) == nil } ?? false }
                return consumed ? nil : event
            }
        }

        func stopObserving() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            suppressMouseUp = false
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            if event.type == .leftMouseUp, suppressMouseUp {
                suppressMouseUp = false
                return nil
            }
            guard event.clickCount == 2, let window, event.window === window,
                  window.styleMask.contains(.resizable), !window.styleMask.contains(.fullScreen),
                  window.attachedSheet == nil, let screen = window.screen,
                  let close = window.standardWindowButton(.closeButton) else { return event }
            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
                .compactMap { window.standardWindowButton($0) }
            let point = event.locationInWindow
            let closeFrame = close.convert(close.bounds, to: nil)
            let titlebar = NSRect(x: 0, y: closeFrame.minY - 6, width: window.frame.width,
                                  height: window.frame.height - closeFrame.minY + 6)
            guard titlebar.contains(point), !buttons.contains(where: {
                $0.convert($0.bounds, to: nil).insetBy(dx: -4, dy: -4).contains(point)
            }) else { return event }
            if event.type == .leftMouseDown {
                suppressMouseUp = true
                let frame = maximization.toggle(current: window.frame, visibleFrame: screen.visibleFrame)
                DispatchQueue.main.async { [weak window] in
                    // Avoid AppKit's synchronous frame-stepping resize loop, which re-layouts SwiftUI/WKWebView every tick.
                    window?.setFrame(frame, display: true, animate: false)
                }
            }
            // Consume both halves so AppKit's system double-click preference
            // cannot also minimize or perform a second zoom.
            return nil
        }
    }
}
