import Foundation
import WidgetKit

@MainActor
protocol WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws
}

@MainActor
struct SystemWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {
        // The Swift Package build has neither extension nor snapshot setting.
        let storageMode = Bundle.main.object(forInfoDictionaryKey: "Way2OfferWidgetStorage") as? String
        guard WidgetWorkspace.configuredGroup != nil || storageMode == "local" else { return }
        guard let folder = WidgetWorkspace.containerURL() else {
            throw NSError(domain: "Way2Offer.Widget", code: 1, userInfo: [NSLocalizedDescriptionKey:
                workspace.language.text("无法访问小组件快照目录。", "Cannot access the widget snapshot folder.")])
        }
        try WidgetGoalCatalog(workspace: workspace).write(to: folder)
        WidgetWorkspace.removeLegacySnapshot(in: folder)
        WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferTasks")
        WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferCalendar")
    }
}
