import AppKit
import Combine
import SwiftUI

struct SubwindowConfiguration {
    let minWidth: CGFloat
    let minHeight: CGFloat
    let idealWidth: CGFloat
    let idealHeight: CGFloat
}

private struct SubwindowDismissKey: EnvironmentKey {
    static let defaultValue: @MainActor () -> Void = {}
}

extension EnvironmentValues {
    var dismissSubwindow: @MainActor () -> Void {
        get { self[SubwindowDismissKey.self] }
        set { self[SubwindowDismissKey.self] = newValue }
    }
}

/// One nonmodal native window for the current editor or records page.
/// The controller lives with the workspace and releases its content on close.
struct SubwindowPresenter: NSViewRepresentable {
    @ObservedObject var store: QuotaStore
    var levelCoordinator: SecondaryWindowLevelCoordinator = .shared

    func makeCoordinator() -> Coordinator { Coordinator(store: store, levelCoordinator: levelCoordinator) }
    func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

    func updateNSView(_ nsView: NSView, context: Context) {
        // Avoid publishing a dismissal inside SwiftUI's view update pass.
        let coordinator = context.coordinator
        DispatchQueue.main.async { [weak coordinator] in coordinator?.presentSelection() }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.invalidate()
    }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        private let store: QuotaStore
        private let levelCoordinator: SecondaryWindowLevelCoordinator
        private var window: NSWindow?
        private var selectionID: String?
        private var isActive = true
        private var selectionSubscription: AnyCancellable?

        var currentWindow: NSWindow? { window }

        init(store: QuotaStore, levelCoordinator: SecondaryWindowLevelCoordinator = .shared) {
            self.store = store
            self.levelCoordinator = levelCoordinator
            super.init()
            selectionSubscription = store.$sheet.sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in self?.presentSelection(activate: true) }
            }
        }

        func presentSelection(activate: Bool = false) {
            guard isActive else { return }
            guard let selection = store.sheet else { close(); return }
            if selectionID == selection.id, let window {
                window.title = selection.windowTitle(language: store.language)
                levelCoordinator.register(window)
                if activate {
                    if window.isMiniaturized { window.deminiaturize(nil) }
                    NSApp?.activate()
                    window.makeKeyAndOrderFront(nil)
                    if let topSheet = SecondaryWindowLevelCoordinator.topmostAttachedSheet(of: window) {
                        topSheet.makeKeyAndOrderFront(nil)
                    }
                }
                return
            }

            // Clear the delegate before replacement, so the old window's
            // close event cannot dismiss the newly selected editor.
            close(clearSelection: false)
            let configuration = selection.windowConfiguration
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: configuration.idealWidth, height: configuration.idealHeight),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: configuration.minWidth, height: configuration.minHeight)
            window.title = selection.windowTitle(language: store.language)
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.tabbingMode = .disallowed
            window.delegate = self
            let hostingView = NSHostingView(rootView:
                SubwindowContent(selection: selection)
                    .background(WindowTitlebarDoubleClick().frame(width: 0, height: 0))
                    .environmentObject(store)
                    .environment(\.dismissSubwindow, { [weak self] in self?.close() }))
            // The native window owns sizing; form intrinsic heights must not
            // override its minimum size when fields or validation change.
            hostingView.sizingOptions = []
            window.contentView = hostingView
            self.window = window
            selectionID = selection.id
            levelCoordinator.register(window)
            window.center()
            NSApp?.activate()
            window.makeKeyAndOrderFront(nil)
        }

        func close(clearSelection: Bool = true) {
            if let window {
                levelCoordinator.unregister(window)
                window.delegate = nil
                window.close()
            }
            window = nil
            selectionID = nil
            if clearSelection, store.sheet != nil { store.sheet = nil }
        }

        func windowWillClose(_ notification: Notification) {
            guard let closed = notification.object as? NSWindow, closed === window else { return }
            levelCoordinator.unregister(closed)
            window = nil
            selectionID = nil
            store.sheet = nil
        }

        func invalidate() {
            isActive = false
            selectionSubscription = nil
            close()
        }
    }
}

private struct SubwindowContent: View {
    @EnvironmentObject private var store: QuotaStore
    let selection: PresentedSheet

    var body: some View {
        Group {
            switch selection {
            case .learningRecords(let goalID, let date, let selectedDay):
                LearningRecordsSheet(goalID: goalID, date: date, selectedDay: selectedDay)
            case .newGoal: GoalEditorSheet()
            case .editGoal(let id):
                if let goal = store.goals.first(where: { $0.id == id }) { GoalEditorSheet(goal: goal) }
            case .goalRecords(let id): GoalRecordsSheet(goalID: id)
            case .managePhases: GoalPhasesSheet()
            case .newTask: TaskEditorSheet()
            case .editTask(let id):
                if let task = store.tasks.first(where: { $0.id == id }) { TaskEditorSheet(task: task) }
            case .mergeTasks(let firstID, let secondID):
                if let first = store.tasks.first(where: { $0.id == firstID && $0.isLearningActive }),
                   let second = store.tasks.first(where: { $0.id == secondID && $0.isLearningActive }),
                   first.id != second.id {
                    MergeTasksSheet(primary: first, secondary: second)
                }
            case .stopTask(let id):
                if let task = store.tasks.first(where: { $0.id == id }) { StopLearningSheet(task: task) }
            case .taskNote(let id):
                if let task = store.tasks.first(where: { $0.id == id }) { TaskNoteSheet(task: task) }
            case .taskWork(let id, let focus):
                if let task = store.tasks.first(where: { $0.id == id }) {
                    TaskAccumulatedWorkSheet(task: task, initialFocus: focus)
                }
            case .advanceTask(let id):
                if let task = store.tasks.first(where: { $0.id == id }) { AdvanceLearningSheet(task: task) }
            case .taskArchive: TaskArchiveSheet()
            case .newCategory: CategorySheet(categoryID: nil)
            case .renameCategory(let id): CategorySheet(categoryID: id)
            case .leave: LeaveSheet()
            case .leaveOn(let date): LeaveSheet(start: date)
            case .supplementRecord(let date): SupplementRecordSheet(date: date)
            }
        }
        .environment(\.locale, store.language.locale)
        .tint(DQStyle.accent)
        .foregroundStyle(DQStyle.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DQStyle.canvas)
        .modifier(WorkspaceErrorAlert(presentsInSubwindow: true))
    }
}

struct WorkspaceErrorAlert: ViewModifier {
    @EnvironmentObject private var store: QuotaStore
    var presentsInSubwindow = false
    func body(content: Content) -> some View {
        content.alert(store.text("无法完成操作", "Unable to complete action"), isPresented: Binding(
            get: { store.errorMessage != nil && presentsInSubwindow == (store.sheet != nil) },
            set: { if !$0 { store.errorMessage = nil } })) {
                Button(store.text("好", "OK")) { store.errorMessage = nil }
            } message: { Text(store.errorMessage ?? "") }
    }
}
