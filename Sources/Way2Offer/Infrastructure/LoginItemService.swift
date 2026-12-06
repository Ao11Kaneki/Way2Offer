import Foundation
import ServiceManagement

/// Never writes a preference pretending the login item is enabled: status is
/// always read from macOS, including approval pending in System Settings.
enum LoginItemState: Equatable { case off, on, approvalRequired, unavailable }

@MainActor
protocol LoginItemManaging {
    var state: LoginItemState { get }
    func setEnabled(_ enabled: Bool) throws
    func openSystemSettings()
}

@MainActor
struct SystemLoginItemService: LoginItemManaging {
    var state: LoginItemState {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return .unavailable }
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .approvalRequired
        // Let registration report a precise error if Launch Services has not
        // discovered a newly installed/replaced app yet.
        case .notRegistered, .notFound: return .off
        @unknown default: return .unavailable
        }
    }
    func setEnabled(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() }
        else { try SMAppService.mainApp.unregister() }
    }
    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class LoginItemSettings: ObservableObject {
    @Published private(set) var state: LoginItemState
    @Published var error: String?
    private let service: any LoginItemManaging
    init(service: any LoginItemManaging = SystemLoginItemService()) {
        self.service = service
        state = service.state
    }
    var enabled: Bool { state == .on || state == .approvalRequired }
    func refresh() { state = service.state }
    func setEnabled(_ enabled: Bool) {
        guard state != .unavailable else { return }
        error = nil
        do { try service.setEnabled(enabled) } catch { self.error = error.localizedDescription }
        refresh()
    }
    func openSystemSettings() { service.openSystemSettings() }
}
