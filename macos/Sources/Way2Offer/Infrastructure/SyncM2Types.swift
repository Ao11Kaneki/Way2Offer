import Foundation

struct SyncTaskIntent: Sendable, Equatable {
    let opID: String
    let kind: String // "task.progress.add" | "task.progress.set" | "task.complete.set" | "task.progress.undo"
    let goalID: String
    let taskID: String
    let day: String
    let timeZone: String
    let delta: Int?
    let value: Int?
    let completed: Bool?
    let optionID: String?
    let targetOpID: String?

    func asPayloadDict() -> [String: Any] {
        var d: [String: Any] = [
            "opID": opID,
            "kind": kind,
            "goalID": goalID.lowercased(),
            "uid": taskID.lowercased(),
            "day": day,
            "timeZone": timeZone
        ]
        if let delta { d["delta"] = delta }
        if let value { d["value"] = value }
        if let completed { d["completed"] = completed }
        if let optionID, !optionID.isEmpty { d["optionID"] = optionID.lowercased() }
        if let targetOpID, !targetOpID.isEmpty { d["targetOpID"] = targetOpID }
        return d
    }
}

struct SyncConnectInput: Sendable {
    var provider: String // "webdav" | "folder"
    var baseURL: String = ""
    var username: String = ""
    var password: String = ""
    var remoteDir: String = "/Way2Offer/"
    var folderPath: String = ""
    var passphrase: String = ""
    var recoveryKey: String = ""
    var deviceName: String = Host.current().localizedName ?? "Mac"
    var strategy: String = "merge"

    func asPayloadDict() -> [String: Any] {
        var d: [String: Any] = [
            "provider": provider,
            "deviceName": deviceName,
            "strategy": strategy
        ]
        if provider == "webdav" {
            d["baseURL"] = baseURL
            d["username"] = username
            d["password"] = password
            d["remoteDir"] = remoteDir
        } else {
            d["folderPath"] = folderPath
        }
        if !passphrase.isEmpty { d["passphrase"] = passphrase }
        if !recoveryKey.isEmpty { d["recoveryKey"] = recoveryKey }
        return d
    }
}

struct SyncStatusDTO: Codable, Equatable, Sendable {
    let state: String
    let enabled: Bool
    let paused: Bool
    let autoSync: Bool
    let provider: String?
    let remoteSummary: String?
    let repoID: String?
    let epoch: Int64?
    let deviceID: String?
    let deviceName: String?
    let hasPassword: Bool
    let hasPassphrase: Bool
    let lastCheckAtMs: Int64?
    let lastSuccessAtMs: Int64?
    let pendingCount: Int
    let conflictCount: Int
    let pendingVerification: Bool?
    let degradedMode: String?
    let backoffUntilMs: Int64?
    let activeSnapshotID: String?
    let lastSnapshotAtMs: Int64?
    let errorCode: String?
    let lastError: String?
    let scopeNotice: String

    static let disconnected = SyncStatusDTO(
        state: "disconnected", enabled: false, paused: false, autoSync: false,
        provider: nil, remoteSummary: nil, repoID: nil, epoch: nil, deviceID: nil, deviceName: nil,
        hasPassword: false, hasPassphrase: false, lastCheckAtMs: nil, lastSuccessAtMs: nil,
        pendingCount: 0, conflictCount: 0, pendingVerification: false, degradedMode: nil,
        backoffUntilMs: nil, activeSnapshotID: nil, lastSnapshotAtMs: nil, errorCode: nil, lastError: nil,
        scopeNotice: "全业务端到端加密增量同步（待办/目标/历史/便签/资料库/面试）· 支持 WebDAV 与本地同步文件夹"
    )
}

struct SyncProbeDTO: Codable, Equatable, Sendable {
    let ok: Bool
    let provider: String
    let supportsList: Bool
    let supportsIfNoneMatch: Bool
    let supportsConditionalWrite: Bool
    let supportsDelete: Bool
    let latencyMs: Int64
    let warnings: [String]?
    let error: String?
}

struct SyncPreviewDTO: Codable, Equatable, Sendable {
    let previewID: String
    let mode: String
    let provider: String
    let repoID: String?
    let epoch: Int64
    let strategy: String
    let localDigest: String
    let localTaskCount: Int
    let estimatedBytes: Int64
    let scopeNotice: String
    let encryptionNotice: String
    let probe: SyncProbeDTO
}

struct SyncConnectDTO: Codable, Equatable, Sendable {
    let status: SyncStatusDTO
    let recoveryKey: String?
    let backupPath: String?
    let workspaceJson: String?
    let quickNotesJson: String?
}

struct SyncRunDTO: Codable, Equatable, Sendable {
    let pushedTxs: Int
    let pulledTxs: Int
    let pendingBlocked: Int
    let changed: Bool
    let workspaceChanged: Bool?
    let quickNotesChanged: Bool?
    let libraryChanged: Bool?
    let interviewChanged: Bool?
    let objectsUploaded: Int?
    let objectsDownloaded: Int?
    let workspaceJson: String?
    let quickNotesJson: String?
    let status: SyncStatusDTO
}

struct SyncConflictDTO: Codable, Equatable, Identifiable, Sendable {
    let conflictID: String
    let repoID: String
    let uid: String
    let base: String
    let variants: String
    let variantsDigest: String?
    let resolution: String
    var id: String { conflictID }
}

struct SyncDiffDTO: Codable, Equatable, Sendable {
    let committed: Bool
    let txID: String?
    let status: SyncStatusDTO
    let workspaceJson: String?
    let quickNotesJson: String?
}

struct SyncResolveResultDTO: Codable, Equatable, Sendable {
    let status: SyncStatusDTO
    let workspaceJson: String?
    let quickNotesJson: String?
}

struct SyncDeviceDTO: Codable, Equatable, Identifiable, Sendable {
    let deviceID: String
    let isSelf: Bool
    let appliedSeq: UInt64
    let seenHead: UInt64
    var id: String { deviceID }
}

struct SyncHistoryDTO: Codable, Equatable, Identifiable, Sendable {
    let id: Int64
    let timestampMs: Int64
    let durationMs: Int64
    let pushedTxs: Int
    let pulledTxs: Int
    let objectsUploaded: Int
    let objectsDownloaded: Int
    let bytesUp: Int64
    let bytesDown: Int64
    let requests: Int64
    let ok: Bool
    let errorCode: String?
    let errorSummary: String?
}

struct SyncRecoveryDrillDTO: Codable, Equatable, Sendable {
    let ok: Bool
    let usedKeyType: String
    let repoID: String
    let epoch: Int64
    let snapshotID: String?
    let snapshotFallback: Bool
    let replayedTxs: Int
    let verifiedObjects: Int
    let taskCount: Int
    let noteCount: Int
    let questionCount: Int
    let sessionCount: Int
    let conflictCount: Int
    let workspaceDigest: String?
    let libraryDigest: String?
    let durationMs: Int64
}

struct SyncSnapshotSummaryDTO: Codable, Equatable, Sendable {
    let snapshotID: String
    let epoch: Int64
    let createdAtMs: Int64
}

struct SyncSnapshotResultDTO: Codable, Equatable, Sendable {
    let snapshot: SyncSnapshotSummaryDTO
    let status: SyncStatusDTO
}

struct SyncEpochRebuildDTO: Codable, Equatable, Sendable {
    let oldEpoch: Int64
    let newEpoch: Int64
    let recoveryKey: String
    let snapshotID: String
    let backupPath: String?
    let status: SyncStatusDTO
}

struct SyncRejoinEpochDTO: Codable, Equatable, Sendable {
    let replayedOfflineOps: Int
    let status: SyncStatusDTO
    let workspaceJson: String?
    let quickNotesJson: String?
}
