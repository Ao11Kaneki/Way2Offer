import AppKit
import Testing
@testable import Way2Offer

struct WindowMaximizationTests {
    let usable = NSRect(x: 0, y: 70, width: 1440, height: 805)

    @Test func doubleClickMaximizesToUsableAreaAndRestoresExactPreviousFrame() {
        var state = WindowMaximization()
        let original = NSRect(x: 180, y: 160, width: 840, height: 580)
        #expect(state.toggle(current: original, visibleFrame: usable) == usable)
        #expect(state.toggle(current: usable, visibleFrame: usable) == original)
        #expect(state.toggle(current: original, visibleFrame: usable) == usable)
    }
    @Test func manualResizeBecomesTheNewRestoreFrame() {
        var state = WindowMaximization()
        _ = state.toggle(current: NSRect(x: 20, y: 100, width: 840, height: 580), visibleFrame: usable)
        let resized = NSRect(x: 60, y: 120, width: 1000, height: 650)
        #expect(state.toggle(current: resized, visibleFrame: usable) == usable)
        #expect(state.toggle(current: usable, visibleFrame: usable) == resized)
    }
    @Test func monitorChangesKeepRestoredWindowOnTheCurrentScreen() {
        var state = WindowMaximization()
        let second = NSRect(x: -1920, y: 50, width: 1920, height: 1000)
        let original = NSRect(x: -1800, y: 200, width: 1000, height: 700)
        #expect(state.toggle(current: original, visibleFrame: second) == second)
        let restored = state.toggle(current: usable, visibleFrame: usable)
        #expect(usable.contains(restored))
        #expect(restored.size == original.size)
    }
    @Test func startingAtMaximumSizeStillAllowsRestoring() {
        var state = WindowMaximization()
        let restored = state.toggle(current: usable, visibleFrame: usable)
        #expect(restored.size == NSSize(width: 980, height: 760))
        #expect(usable.contains(restored))
    }
}
