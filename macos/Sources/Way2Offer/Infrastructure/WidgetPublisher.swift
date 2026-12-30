import Foundation
import WidgetKit

@MainActor
protocol WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws
}

@MainActor
struct SystemWidgetPublisher: WidgetPublishing {
    nonisolated static let backgroundQueue = DispatchQueue(label: "app.way2offer.widget-publish", qos: .utility)

    static var isEnabled: Bool {
        let storageMode = Bundle.main.object(forInfoDictionaryKey: "Way2OfferWidgetStorage") as? String
        return WidgetWorkspace.configuredGroup != nil || storageMode == "local"
    }

    func publish(_ workspace: WorkspaceData) throws {
        // The Swift Package build has neither extension nor snapshot setting.
        guard Self.isEnabled else { return }
        guard let folder = WidgetWorkspace.containerURL() else {
            throw NSError(domain: "Way2Offer.Widget", code: 1, userInfo: [NSLocalizedDescriptionKey:
                workspace.language.text("无法访问小组件快照目录。", "Cannot access the widget snapshot folder.")])
        }
        try WidgetGoalCatalog(workspace: workspace).write(to: folder)
        WidgetWorkspace.removeLegacySnapshot(in: folder)
        WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferTasks")
        WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferCalendar")
    }

    nonisolated static func writeAndReloadAsync(catalogData: Data, folder: URL) {
        backgroundQueue.async {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let destination = folder.appendingPathComponent(WidgetGoalCatalog.fileName)
                try catalogData.write(to: destination, options: .atomic)
                WidgetWorkspace.removeLegacySnapshot(in: folder)
                WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferTasks")
                WidgetCenter.shared.reloadTimelines(ofKind: "Way2OfferCalendar")
            } catch {
                // Best-effort background refresh; next foreground/terminate flush retries cleanly.
            }
        }
    }
}
