import SwiftUI

@main
struct Way2OfferApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store: QuotaStore
    @StateObject private var noteStore: QuickNoteStore
    @StateObject private var interview: InterviewStore
    @StateObject private var sync: SyncCoordinator
    @StateObject private var updates: AppUpdateStore
    @Environment(\.scenePhase) private var scenePhase

    init() {
        OverlayScrollbarEnforcer.install()
        _store = StateObject(wrappedValue: AppWorkspace.store)
        _noteStore = StateObject(wrappedValue: AppWorkspace.noteStore)
        _interview = StateObject(wrappedValue: AppWorkspace.interview)
        _sync = StateObject(wrappedValue: AppWorkspace.sync)
        _updates = StateObject(wrappedValue: AppWorkspace.updates)
    }

    var body: some Scene {
        Window("Way2Offer", id: MainWindowScene.id) {
            ContentView()
                .environmentObject(store)
                .environmentObject(noteStore)
                .environmentObject(interview)
                .environmentObject(sync)
                .environmentObject(updates)
                .modifier(MainWindowLifecycle(delegate: appDelegate))
                .frame(minWidth: 760, minHeight: 560)
                .tint(DQStyle.accent)
                .environment(\.locale, store.language.locale)
                .onOpenURL { url in
                    appDelegate.handleOpenURL(url)
                }
        }
        .defaultSize(width: 1120, height: 760)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(store.text("新建待办", "New task")) {
                    appDelegate.showMainWindow()
                    store.sheet = store.activeGoal == nil ? .newGoal : .newTask
                }
                    .keyboardShortcut("n")
                Button(store.text("新建集合", "New collection")) {
                    appDelegate.showMainWindow()
                    store.sheet = store.activeGoal == nil ? .newGoal : .newCategory
                }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button(store.text("新建目标", "New goal")) {
                    appDelegate.showMainWindow()
                    store.sheet = .newGoal
                }.keyboardShortcut("n", modifiers: [.command, .option])
                Divider()
                Button(store.text("学习目标", "Learning goals")) {
                    appDelegate.showMainWindow()
                    store.route = .goals
                }.keyboardShortcut("1")
                Button(store.text("每日任务", "Daily tasks")) {
                    appDelegate.showMainWindow()
                    store.route = .workspace
                }.keyboardShortcut("2")
                Button(store.text("知识库", "Library")) {
                    appDelegate.showMainWindow()
                    store.route = .library
                }.keyboardShortcut("3")
                Button(store.text("投递进度", "Applications")) {
                    appDelegate.showMainWindow()
                    store.route = .applications
                }.keyboardShortcut("4")
                Button(store.text("模拟面试", "Interview")) {
                    appDelegate.showMainWindow()
                    store.route = .interview
                }.keyboardShortcut("5")
                Button(store.text("便签", "Notes")) {
                    appDelegate.showMainWindow()
                    store.route = .notes
                }.keyboardShortcut("6")
            }
            CommandMenu(store.text("练习", "Practice")) {
                Button(store.text("模拟面试", "Interview")) {
                    appDelegate.showMainWindow()
                    store.route = .interview
                }.keyboardShortcut("i", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button(store.text("设置…", "Settings…")) {
                    appDelegate.showMainWindow()
                    store.route = .settings
                }
                    .keyboardShortcut(",")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.importPendingWidgetActions()
                store.advanceDay(to: Date())
                sync.syncOnForeground()
            }
        }
    }
}
