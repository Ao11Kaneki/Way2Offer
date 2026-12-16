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

    @Test func quickNoteCollapseKeepsTopEdgeAndRestoresHeight() {
        let original = NSRect(x: 200, y: 300, width: 400, height: 390)
        let collapsed = QuickNoteWindowGeometry.collapsedFrame(from: original)
        #expect(collapsed.height == QuickNoteWindowGeometry.collapsedHeight)
        #expect(collapsed.maxY == original.maxY)
        #expect(collapsed.width == QuickNoteWindowGeometry.collapsedMaxWidth)

        let expanded = QuickNoteWindowGeometry.expandedFrame(
            from: collapsed,
            restoredHeight: original.height,
            restoredWidth: original.width,
            visibleFrame: usable
        )
        #expect(expanded == original)
    }

    @Test func quickNoteExpandNearBottomClampsInsideVisibleScreen() {
        let lowBar = NSRect(x: 200, y: 80, width: 280, height: QuickNoteWindowGeometry.collapsedHeight)
        let expanded = QuickNoteWindowGeometry.expandedFrame(from: lowBar, restoredHeight: 390, visibleFrame: usable)
        #expect(expanded.minY >= usable.minY + 12)
        #expect(expanded.width == QuickNoteWindowGeometry.expandedMinSize.width)
    }
}
