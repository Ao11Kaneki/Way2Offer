import Foundation

struct SyncStatusWrapperDTO: Codable, Sendable { let status: SyncStatusDTO }
struct SyncProbeWrapperDTO: Codable, Sendable { let probe: SyncProbeDTO }
struct SyncPreviewWrapperDTO: Codable, Sendable { let preview: SyncPreviewDTO }
struct SyncCommitDTO: Codable, Sendable {
    let txID: String
    let status: SyncStatusDTO
    let workspaceJson: String?
}
struct SyncDisconnectDTO: Codable, Sendable { let pendingUnsent: Int; let status: SyncStatusDTO }

extension SyncHelperClient {
    func syncInit(
        stateDir: URL,
        libraryDir: URL? = nil,
        workspaceJSON: String,
        quickNotesJSON: String = "",
        passphrase: String = "",
        password: String = "",
        recoveryKey: String = ""
    ) throws -> SyncStatusDTO {
        var payload: [String: Any] = [
            "stateDir": stateDir.path,
            "workspaceJson": workspaceJSON,
            "quickNotesJson": quickNotesJSON,
            "passphrase": passphrase,
            "password": password,
            "recoveryKey": recoveryKey
        ]
        if let libraryDir { payload["libraryDir"] = libraryDir.path }
        let wrap: SyncStatusWrapperDTO = try call(method: "sync_init", payload: payload)
        return wrap.status
    }

    func syncTest(input: SyncConnectInput) throws -> SyncProbeDTO {
        let wrap: SyncProbeWrapperDTO = try call(method: "sync_test", payload: input.asPayloadDict())
        return wrap.probe
    }

    func syncPreview(input: SyncConnectInput, workspaceJSON: String, quickNotesJSON: String = "") throws -> SyncPreviewDTO {
        let wrap: SyncPreviewWrapperDTO = try call(method: "sync_preview", payload: [
            "input": input.asPayloadDict(),
            "workspaceJson": workspaceJSON,
            "quickNotesJson": quickNotesJSON
        ])
        return wrap.preview
    }

    func syncConnect(previewID: String, strategy: String = "merge", localWorkspaceJSON: String) throws -> SyncConnectDTO {
        try call(method: "sync_connect", payload: [
            "confirm": ["previewID": previewID, "strategy": strategy, "autoSync": true],
            "localWorkspaceJson": localWorkspaceJSON
        ])
    }

    func syncCommitIntent(workspaceJSON: String, intent: SyncTaskIntent, includeMirror: Bool = false) throws -> SyncCommitDTO {
        var payload: [String: Any] = [
            "workspaceJson": workspaceJSON,
            "op": intent.asPayloadDict()
        ]
        if includeMirror { payload["includeMirror"] = true }
        return try call(method: "sync_commit_intent", payload: payload)
    }

    func syncRun(localWorkspaceJSON: String) throws -> SyncRunDTO {
        try call(method: "sync_run", payload: ["localWorkspaceJson": localWorkspaceJSON])
    }

    func syncStatus() throws -> SyncStatusDTO {
        let wrap: SyncStatusWrapperDTO = try call(method: "sync_status", payload: nil)
        return wrap.status
    }

    func syncPause() throws -> SyncStatusDTO {
        let wrap: SyncStatusWrapperDTO = try call(method: "sync_pause", payload: nil)
        return wrap.status
    }

    func syncResume() throws -> SyncStatusDTO {
        let wrap: SyncStatusWrapperDTO = try call(method: "sync_resume", payload: nil)
        return wrap.status
    }

    func syncDisconnect() throws -> SyncDisconnectDTO {
        try call(method: "sync_disconnect", payload: nil)
    }
}
