import AppKit
import SwiftUI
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
        let original = NSRect(x: 200, y: 300, width: 480, height: 420)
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

@Suite(.serialized)
@MainActor
struct SecondaryWindowLevelTests {
    private func makeTestWindow(width: CGFloat = 320, height: CGFloat = 220, style: NSWindow.StyleMask = [.titled, .closable]) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: width, height: height),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func secondaryAndDescendantWindowsFloatAboveMainWhileActiveAndDropWhenInactive() {
        let center = NotificationCenter()
        let coordinator = SecondaryWindowLevelCoordinator(
            notificationCenter: center,
            isAppActive: { true },
            allWindows: { [] }
        )

        let main = makeTestWindow(width: 600, height: 400)
        let subwindow = makeTestWindow(width: 360, height: 260)
        let detached = makeTestWindow(width: 300, height: 220)
        let level3Sheet = makeTestWindow(width: 220, height: 140, style: [.titled])
        defer {
            subwindow.endSheet(level3Sheet)
            detached.close()
            subwindow.close()
            main.close()
        }

        coordinator.registerMainWindow(main)
        coordinator.register(subwindow)
        subwindow.orderFront(nil)
        subwindow.beginSheet(level3Sheet) { _ in }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        // Auto-tracks any other titled secondary window once it becomes key.
        center.post(name: NSWindow.didBecomeKeyNotification, object: detached)

        #expect(main.level == .normal)
        #expect(subwindow.level == .floating)
        #expect(level3Sheet.level == .floating)
        #expect(detached.level == .floating)
        #expect(SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: subwindow) === level3Sheet)
        #expect(SecondaryWindowLevelCoordinator.rootAncestor(of: level3Sheet) === subwindow)

        // Switching to another app restores normal level across secondary & descendant windows.
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        #expect(main.level == .normal)
        #expect(subwindow.level == .normal)
        #expect(level3Sheet.level == .normal)
        #expect(detached.level == .normal)

        // Reactivating Way2Offer restores floating above main for all secondary & descendant windows.
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        #expect(main.level == .normal)
        #expect(subwindow.level == .floating)
        #expect(level3Sheet.level == .floating)
        #expect(detached.level == .floating)
    }

    @Test func mainWindowSheetsAndSystemPanelsAreNotPromotedOrDemoted() {
        let center = NotificationCenter()
        let coordinator = SecondaryWindowLevelCoordinator(
            notificationCenter: center,
            isAppActive: { true },
            allWindows: { [] }
        )

        let main = makeTestWindow(width: 500, height: 400)
        let mainSheet = makeTestWindow(width: 260, height: 180, style: [.titled])
        let nestedSheet = makeTestWindow(width: 180, height: 120, style: [.titled])
        let modalPanel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 240, height: 160),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
        modalPanel.isReleasedWhenClosed = false
        modalPanel.level = .modalPanel
        defer {
            mainSheet.endSheet(nestedSheet)
            main.endSheet(mainSheet)
            modalPanel.close()
            main.close()
        }

        coordinator.registerMainWindow(main)
        main.orderFront(nil)
        main.beginSheet(mainSheet) { _ in }
        mainSheet.beginSheet(nestedSheet) { _ in }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        center.post(name: NSWindow.didBecomeKeyNotification, object: nestedSheet)
        center.post(name: NSWindow.didBecomeKeyNotification, object: modalPanel)
        center.post(name: NSApplication.didResignActiveNotification, object: nil)

        #expect(main.level == .normal)
        #expect(mainSheet.level == .normal)
        #expect(nestedSheet.level == .normal)
        #expect(modalPanel.level == .modalPanel)
        #expect(SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: main) === nestedSheet)
    }

    @Test func presentedSheetConfigurationsHavePositiveSheetDimensions() {
        let now = Date()
        let id = UUID()
        let cases: [PresentedSheet] = [
            .learningRecords(id, now), .newGoal, .editGoal(id), .goalRecords(id), .managePhases,
            .newTask, .editTask(id), .mergeTasks(id, UUID()), .stopTask(id), .taskNote(id),
            .taskWork(id), .advanceTask(id), .taskArchive, .newCategory, .renameCategory(id),
            .leave, .leaveOn(now), .supplementRecord(now)
        ]
        for sheet in cases {
            let config = sheet.windowConfiguration
            #expect(config.idealWidth >= config.minWidth)
            #expect(config.idealHeight >= config.minHeight)
            #expect(config.minWidth >= 300)
            #expect(config.minHeight >= 180)
        }
    }

    @Test func quickNoteAgentPromptPresentsAsMainWindowSheetRequest() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("way2offer-qn-agent-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let manager = QuickNoteWindowManager()
        let noteStore = QuickNoteStore(storageURL: dir.appendingPathComponent("notes.json"))
        let note = noteStore.createNote(dayKey: "2026-12-20")
        let interview = InterviewStore(preferences: UserDefaults(suiteName: "QNAgentSheet-\(UUID().uuidString)")!)
        let quota = QuotaStore(storageURL: dir.appendingPathComponent("ws.w2odata"), preferences: nil)
        defer { manager.closeAgentPromptWindow() }

        manager.openAgentPromptWindow(
            noteStore: noteStore,
            interview: interview,
            quota: quota,
            initialScope: .single(note.id),
            preselectedNoteIDs: [note.id]
        )

        let first = manager.agentPromptRequest
        #expect(first != nil)
        #expect(first?.preselectedNoteIDs == [note.id])
        if case .single(let id) = first?.initialScope {
            #expect(id == note.id)
        } else {
            Issue.record("Expected .single scope")
        }

        // Re-opening replaces the sheet request with the new scope.
        manager.openAgentPromptWindow(
            noteStore: noteStore,
            interview: interview,
            quota: quota,
            initialScope: .all
        )
        let second = manager.agentPromptRequest
        #expect(second != nil)
        #expect(second?.id != first?.id)
        if case .all = second?.initialScope {
            // ok
        } else {
            Issue.record("Expected .all scope")
        }

        manager.closeAgentPromptWindow()
        #expect(manager.agentPromptRequest == nil)
    }

    @Test func questionListContextMenuResolvesRowIdentityMenuActionsAndScreenPoint() async throws {
        let rowView = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 60))
        let cell = NSView(frame: rowView.bounds)
        let anchor = QuestionRowIdentityView(questionID: "BG-719")
        cell.addSubview(anchor)
        rowView.addSubview(cell)
        #expect(QuestionListTableBridge.Coordinator.questionID(in: rowView) == "BG-719")

        // Cell reuse updates the identity anchor in place.
        anchor.questionID = "BG-720"
        #expect(QuestionListTableBridge.Coordinator.questionID(in: rowView) == "BG-720")

        var invoked: [String] = []
        let built = QuestionListBuiltMenu.build([
            .item("在新标签页中打开") { invoked.append("open") },
            .separator,
            .item("置顶此题") { invoked.append("pin") },
            .submenu("移动分类", [
                .submenu("数据库", [
                    .item("MySQL", checked: true, enabled: false) { invoked.append("noop") },
                    .item("Redis") { invoked.append("move-redis") }
                ], checked: true)
            ])
        ])
        #expect(built.menu.autoenablesItems == false)
        #expect(built.menu.items.count == 4)
        #expect(built.menu.items[1].isSeparatorItem)
        _ = built.menu.items[0].target?.perform(built.menu.items[0].action, with: built.menu.items[0])
        _ = built.menu.items[2].target?.perform(built.menu.items[2].action, with: built.menu.items[2])
        let dbSub = try #require(built.menu.items[3].submenu?.items.first)
        #expect(dbSub.state == .on)
        let mysqlItem = try #require(dbSub.submenu?.items[0])
        #expect(mysqlItem.state == .on)
        #expect(mysqlItem.isEnabled == false)
        #expect(mysqlItem.target == nil)
        let redisItem = try #require(dbSub.submenu?.items[1])
        #expect(redisItem.isEnabled == true)
        _ = redisItem.target?.perform(redisItem.action, with: redisItem)
        #expect(invoked == ["open", "pin", "move-redis"])

        let win = makeTestWindow(width: 400, height: 300)
        defer { win.close() }
        let localPt = NSPoint(x: 150, y: 80)
        let expected = win.convertPoint(toScreen: localPt)
        let actual = QuestionListTableBridge.Coordinator.popupScreenPoint(for: localPt, in: win)
        #expect(abs(actual.x - expected.x) < 0.01)
        #expect(abs(actual.y - expected.y) < 0.01)

        // End-to-end check on a scrolled SwiftUI List: row 26 resolves exact questionID.
        let listWindow = makeTestWindow(width: 340, height: 420)
        defer { listWindow.close() }
        let items = (1...30).map { "BG-\($0)" }
        let host = NSHostingView(rootView:
            List(items, id: \.self) { id in
                Text(id)
                    .padding(.vertical, 7)
                    .background(QuestionRowIdentityAnchor(questionID: id).frame(width: 0, height: 0))
            }
            .listStyle(.plain)
            .background(QuestionListTableBridge(isVisible: true, makeMenu: { _ in nil }).frame(width: 0, height: 0))
        )
        host.frame = NSRect(x: 0, y: 0, width: 340, height: 420)
        listWindow.contentView = host
        listWindow.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))

        func findTable(_ view: NSView) -> NSTableView? {
            if let tv = view as? NSTableView { return tv }
            for sub in view.subviews { if let found = findTable(sub) { return found } }
            return nil
        }
        let table = findTable(host)
        #expect(table != nil)
        #expect(table?.allowsTypeSelect == false)
        table?.scrollRowToVisible(26)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        table?.scrollRowToVisible(26)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(80))

        let row26View = table?.rowView(atRow: 25, makeIfNecessary: false)
        #expect(row26View != nil)
        #expect(row26View.flatMap { QuestionListTableBridge.Coordinator.questionID(in: $0) } == "BG-26")
    }

    @Test func overlayScrollbarEnforcerForcesOverlayAndAutoHideEvenWhenLegacyRequested() {
        OverlayScrollbarEnforcer.install()
        OverlayScrollbarEnforcer.install() // idempotent

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        scroll.autohidesScrollers = false
        scroll.scrollerStyle = .legacy
        #expect(scroll.scrollerStyle == .overlay)
        #expect(scroll.autohidesScrollers == true)

        let win = makeTestWindow(width: 300, height: 300)
        defer { win.close() }
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        container.addSubview(scroll)
        win.contentView = container
        #expect(scroll.scrollerStyle == .overlay)
        #expect(scroll.autohidesScrollers == true)
    }

    @Test func presentedSheetUpdatesDoNotBroadcastQuotaStoreObjectWillChange() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sheet-iso-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = QuotaStore(storageURL: dir.appendingPathComponent("workspace.json"), preferences: nil)
        var quotaEmits = 0
        var sheetEmits = 0
        let c1 = store.objectWillChange.sink { _ in quotaEmits += 1 }
        let c2 = store.sheetState.objectWillChange.sink { _ in sheetEmits += 1 }
        defer { c1.cancel(); c2.cancel() }

        store.sheet = .newTask
        #expect(store.sheet?.id == PresentedSheet.newTask.id)
        #expect(sheetEmits == 1)
        #expect(quotaEmits == 0)

        store.sheet = nil
        #expect(store.sheet == nil)
        #expect(sheetEmits == 2)
        #expect(quotaEmits == 0)
    }
}
