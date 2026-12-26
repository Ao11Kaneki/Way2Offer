import Foundation

/// The app scene and background widget intents share one writer and live state.
@MainActor
enum AppWorkspace {
    static let store: QuotaStore = {
        let env = ProcessInfo.processInfo.environment
        let previewURL = env["WAY2OFFER_WORKSPACE"].map { URL(fileURLWithPath: $0) }
        return QuotaStore(storageURL: previewURL, preferences: previewURL == nil ? .standard : nil)
    }()

    static let noteStore: QuickNoteStore = QuickNoteStore()
    static let interview: InterviewStore = InterviewStore()
    static let updates: AppUpdateStore = AppUpdateStore()

    static let sync: SyncCoordinator = {
        let coordinator = SyncCoordinator()
        coordinator.attach(to: store, noteStore: noteStore, interviewStore: interview)
        return coordinator
    }()
}
