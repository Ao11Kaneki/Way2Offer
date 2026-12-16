import Foundation

private struct SyncDevicesWrapperDTO: Codable, Sendable {
    let devices: [SyncDeviceDTO]
}

private struct SyncHistoryWrapperDTO: Codable, Sendable {
    let history: [SyncHistoryDTO]
}

private struct SyncDrillWrapperDTO: Codable, Sendable {
    let drill: SyncRecoveryDrillDTO
}

extension SyncHelperClient {
    func syncDevices() throws -> [SyncDeviceDTO] {
        let wrap: SyncDevicesWrapperDTO = try call(method: "sync_devices", payload: nil)
        return wrap.devices
    }

    func syncHistory(limit: Int = 20) throws -> [SyncHistoryDTO] {
        let wrap: SyncHistoryWrapperDTO = try call(method: "sync_history", payload: ["limit": limit])
        return wrap.history
    }

    func syncRecoveryDrill(passphrase: String = "", recoveryKey: String = "") throws -> SyncRecoveryDrillDTO {
        var p: [String: Any] = [:]
        if !passphrase.isEmpty { p["passphrase"] = passphrase }
        if !recoveryKey.isEmpty { p["recoveryKey"] = recoveryKey }
        let wrap: SyncDrillWrapperDTO = try call(method: "sync_recovery_drill", payload: p)
        return wrap.drill
    }

    func syncCreateSnapshot() throws -> SyncSnapshotResultDTO {
        try call(method: "sync_snapshot", payload: nil)
    }

    func syncRebuildEpoch(passphrase: String = "") throws -> SyncEpochRebuildDTO {
        var p: [String: Any] = [:]
        if !passphrase.isEmpty { p["passphrase"] = passphrase }
        return try call(method: "sync_rebuild_epoch", payload: p)
    }

    func syncRejoinEpoch(passphrase: String = "", recoveryKey: String = "", localWorkspaceJSON: String) throws -> SyncRejoinEpochDTO {
        var p: [String: Any] = ["localWorkspaceJson": localWorkspaceJSON]
        if !passphrase.isEmpty { p["passphrase"] = passphrase }
        if !recoveryKey.isEmpty { p["recoveryKey"] = recoveryKey }
        return try call(method: "sync_rejoin_epoch", payload: p)
    }
}
