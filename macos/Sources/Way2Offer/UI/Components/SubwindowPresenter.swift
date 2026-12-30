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

/// Presents workspace dialogs as native borderless sheets attached to the main window.
struct SubwindowPresenter: ViewModifier {
    let store: QuotaStore
    @ObservedObject var sheetState: PresentedSheetState

    func body(content: Content) -> some View {
        content.sheet(item: $sheetState.sheet) { selection in
            let config = selection.windowConfiguration
            SubwindowContent(selection: selection)
                .id(selection.id)
                .environmentObject(store)
                .environmentObject(sheetState)
                .environment(\.dismissSubwindow, { sheetState.sheet = nil })
                .frame(width: config.idealWidth, height: config.idealHeight)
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
    @EnvironmentObject private var sheetState: PresentedSheetState
    var presentsInSubwindow = false
    func body(content: Content) -> some View {
        content.alert(store.text("无法完成操作", "Unable to complete action"), isPresented: Binding(
            get: { store.errorMessage != nil && presentsInSubwindow == (sheetState.sheet != nil) },
            set: { if !$0 { store.errorMessage = nil } })) {
                Button(store.text("好", "OK")) { store.errorMessage = nil }
            } message: { Text(store.errorMessage ?? "") }
    }
}
