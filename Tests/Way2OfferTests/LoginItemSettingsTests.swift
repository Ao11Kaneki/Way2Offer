import Foundation
import Testing
@testable import Way2Offer

@MainActor
private final class MockLoginItemService: LoginItemManaging {
    var state: LoginItemState = .off
    var requested: [Bool] = []
    var failure: Error?
    var needsApproval = false
    var settingsOpened = false
    func setEnabled(_ enabled: Bool) throws {
        requested.append(enabled)
        if let failure { throw failure }
        state = enabled ? (needsApproval ? .approvalRequired : .on) : .off
    }
    func openSystemSettings() { settingsOpened = true }
}

@MainActor
struct LoginItemSettingsTests {
    @Test func enableDisableReflectsSystemState() {
        let service = MockLoginItemService()
        let settings = LoginItemSettings(service: service)
        settings.setEnabled(true)
        #expect(settings.enabled)
        settings.setEnabled(false)
        #expect(!settings.enabled)
        #expect(service.requested == [true, false])
    }
    @Test func pendingApprovalAndExternalChangesAreVisible() {
        let service = MockLoginItemService()
        service.needsApproval = true
        let settings = LoginItemSettings(service: service)
        settings.setEnabled(true)
        #expect(settings.state == .approvalRequired)
        settings.openSystemSettings()
        #expect(service.settingsOpened)
        service.state = .off
        settings.refresh()
        #expect(!settings.enabled)
    }
    @Test func failedRegistrationDoesNotPretendToSucceed() {
        let service = MockLoginItemService()
        service.failure = CocoaError(.featureUnsupported)
        let settings = LoginItemSettings(service: service)
        settings.setEnabled(true)
        #expect(settings.error != nil)
        #expect(settings.state == .off)
    }
    @Test func unbundledBuildNeverRegisters() {
        let service = MockLoginItemService()
        service.state = .unavailable
        let settings = LoginItemSettings(service: service)
        settings.setEnabled(true)
        #expect(service.requested.isEmpty)
    }
}
