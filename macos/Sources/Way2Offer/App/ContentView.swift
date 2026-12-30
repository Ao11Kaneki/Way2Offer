import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var updates: AppUpdateStore
    @StateObject private var noteWindows = QuickNoteWindowManager()
    @StateObject private var detailWindows = InterviewDetailWindowManager()
    @State private var dayMonitor = DayBoundaryMonitor()
    @State private var toast: DQToast?
    @State private var libraryVisited = false
    @State private var applicationsVisited = false
    @State private var interviewVisited = false
    @State private var tasksVisited = false
    @State private var notesVisited = false

    private var isTasksRoute: Bool {
        switch store.route {
        case .goals, .settings, .library, .applications, .interview, .notes: false
        default: store.activeGoal != nil
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            Rectangle().fill(DQStyle.line).frame(width: 1).ignoresSafeArea(edges: .top)
            ZStack(alignment: .topLeading) {
                DQStyle.canvas.ignoresSafeArea()

                if store.route == .goals || (store.activeGoal == nil && !isTasksRoute && store.route != .settings && store.route != .library && store.route != .applications && store.route != .interview && store.route != .notes) {
                    goalsPage
                        .background(DQStyle.canvas)
                        .zIndex(1)
                } else if store.route == .settings {
                    SettingsView()
                        .background(DQStyle.canvas)
                        .zIndex(1)
                }

                if tasksVisited || isTasksRoute {
                    let visible = isTasksRoute
                    TaskListView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .opacity(visible ? 1 : 0)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .environment(\.isPaneVisible, visible)
                        .zIndex(visible ? 1 : 0)
                }

                if applicationsVisited || store.route == .applications {
                    let visible = store.route == .applications
                    JobApplicationsRootView(interview: interview, quota: store, widgetRequest: store.interviewWidgetRequest)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .opacity(visible ? 1 : 0)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .environment(\.isPaneVisible, visible)
                        .zIndex(visible ? 1 : 0)
                }

                if interviewVisited || store.route == .interview {
                    let visible = store.route == .interview
                    InterviewView(interview: interview, quota: store, widgetRequest: store.interviewWidgetRequest)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .opacity(visible ? 1 : 0)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .environment(\.isPaneVisible, visible)
                        .zIndex(visible ? 1 : 0)
                }

                if libraryVisited || store.route == .library {
                    let visible = store.route == .library
                    InterviewLibraryRootView(interview: interview, quota: store, isVisible: visible)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .clipped()
                        .opacity(visible ? 1 : 0)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .environment(\.isPaneVisible, visible)
                        .zIndex(visible ? 1 : 0)
                }

                if notesVisited || store.route == .notes {
                    let visible = store.route == .notes
                    QuickNotesView(quota: store)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .opacity(visible ? 1 : 0)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .environment(\.isPaneVisible, visible)
                        .zIndex(visible ? 1 : 0)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .animation(nil, value: store.route)
            .onChange(of: store.route) { _, newRoute in
                if newRoute == .library { libraryVisited = true }
                if newRoute == .applications { applicationsVisited = true }
                if newRoute == .interview { interviewVisited = true }
                if newRoute == .notes { notesVisited = true }
                if isTasksRoute { tasksVisited = true }
            }
            .onAppear {
                if store.route == .library { libraryVisited = true }
                if store.route == .applications { applicationsVisited = true }
                if store.route == .interview { interviewVisited = true }
                if store.route == .notes { notesVisited = true }
                if isTasksRoute { tasksVisited = true }
            }
        }
        .environmentObject(interview)
        .environmentObject(noteStore)
        .environmentObject(noteWindows)
        .environmentObject(detailWindows)
        .environmentObject(store.sheetState)
        .environment(\.interviewLibraryRoot, interview.root)
        .foregroundStyle(DQStyle.ink)
        // Window-level toast: pinned to the top of the window so pages with
        // scrollable content (settings) never carry the notice along while scrolling.
        .dqToast($toast)
        .onChange(of: store.toast) { _, value in
            guard let value else { return }
            toast = value
            store.toast = nil
        }
        .onChange(of: interview.notice) { _, value in
            guard let value, !value.isEmpty else { return }
            toast = DQToast(text: value)
            interview.notice = nil
        }
        .onChange(of: noteStore.errorMessage) { _, value in
            guard let value, !value.isEmpty else { return }
            toast = DQToast(text: value, kind: .failure)
            noteStore.errorMessage = nil
        }
        .onChange(of: interview.syncError) { _, value in
            guard let value, !value.isEmpty else { return }
            toast = DQToast(text: store.text("同步未完成，可重试：\(value)", "Sync incomplete, please retry: \(value)"), kind: .failure)
        }
        .sheet(item: $noteWindows.agentPromptRequest) { request in
            QuickNoteAgentPromptSheet(
                noteStore: noteStore,
                interview: interview,
                initialScope: request.initialScope,
                preselectedNoteIDs: request.preselectedNoteIDs
            )
            .environment(\.locale, store.language.locale)
            .tint(DQStyle.accent)
            .foregroundStyle(DQStyle.ink)
        }
        .sheet(isPresented: $updates.showModal) {
            AppUpdateSheet()
                .environment(\.locale, store.language.locale)
                .tint(DQStyle.accent)
                .foregroundStyle(DQStyle.ink)
        }
        .task {
            try? await Task.sleep(for: .seconds(2.5))
            _ = await updates.checkForUpdates(manual: false, language: store.language)
            let inInterview = interview.activeFreeSessionID != nil ||
                interview.sessions.contains(where: { $0.id == interview.selectedSessionID && $0.active })
            if updates.shouldAutoPrompt && store.sheet == nil && noteWindows.agentPromptRequest == nil && !inInterview {
                updates.showModal = true
            }
        }
        .modifier(SubwindowPresenter(store: store, sheetState: store.sheetState))
        .background(RouteFocusReset(route: store.route).frame(width: 0, height: 0))
        .modifier(WorkspaceErrorAlert())
        .modifier(DayRefreshModifier(store: store, dayMonitor: dayMonitor))
    }

    private var goalsPage: some View {
        GoalsView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DayRefreshModifier: ViewModifier {
    let store: QuotaStore
    let dayMonitor: DayBoundaryMonitor

    func body(content: Content) -> some View {
        content
            .onAppear { startMonitor() }
            .onDisappear { dayMonitor.stop() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in refresh() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in refresh() }
    }

    private func startMonitor() {
        dayMonitor.start {
            _ = store.importPendingWidgetActions()
            store.advanceDay(to: Date())
        }
    }

    private func refresh() {
        _ = store.importPendingWidgetActions()
        store.advanceDay(to: Date())
        startMonitor()
    }
}

private struct PaneVisibleKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var isPaneVisible: Bool {
        get { self[PaneVisibleKey.self] }
        set { self[PaneVisibleKey.self] = newValue }
    }
}

/// Syncs SwiftUI keep-alive visibility onto underlying AppKit views so hidden WKWebView/PDFView/NSScrollView
/// instances stop receiving scroll, gesture, tracking-area, and first-responder keyboard events.
@MainActor
enum AppKitVisibility {
    static func sync(_ view: NSView, isVisible: Bool) {
        let shouldHide = !isVisible
        if view.isHidden != shouldHide {
            view.isHidden = shouldHide
        }
        if shouldHide,
           let window = view.window,
           let responder = window.firstResponder as? NSView,
           responder === view || responder.isDescendant(of: view) {
            window.makeFirstResponder(nil)
        }
    }
}

private struct RouteFocusReset: NSViewRepresentable {
    let route: Route

    func makeCoordinator() -> Coordinator { Coordinator(route: route) }
    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard context.coordinator.route != route else { return }
        context.coordinator.route = route
        if let window = nsView.window, window.firstResponder is NSView {
            window.makeFirstResponder(nil)
        }
    }

    final class Coordinator {
        var route: Route
        init(route: Route) { self.route = route }
    }
}

