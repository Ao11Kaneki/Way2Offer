import Foundation

private struct SyncConflictsWrapperDTO: Codable, Sendable {
    let conflicts: [SyncConflictDTO]
}

extension SyncHelperClient {
    func syncDiffWorkspace(
        workspaceJSON: String,
        beforeWorkspaceJSON: String? = nil,
        includeMirror: Bool = false,
        timeZone: String = TimeZone.current.identifier
    ) throws -> SyncDiffDTO {
        var payload: [String: Any] = [
            "workspaceJson": workspaceJSON,
            "timeZone": timeZone
        ]
        if let beforeWorkspaceJSON, !beforeWorkspaceJSON.isEmpty {
            payload["beforeWorkspaceJson"] = beforeWorkspaceJSON
        }
        if includeMirror { payload["includeMirror"] = true }
        return try call(method: "sync_diff_workspace", payload: payload)
    }

    func syncDiffQuickNotes(
        quickNotesJSON: String,
        beforeQuickNotesJSON: String? = nil,
        includeMirror: Bool = false
    ) throws -> SyncDiffDTO {
        var payload: [String: Any] = [
            "quickNotesJson": quickNotesJSON
        ]
        if let beforeQuickNotesJSON, !beforeQuickNotesJSON.isEmpty {
            payload["beforeQuickNotesJson"] = beforeQuickNotesJSON
        }
        if includeMirror { payload["includeMirror"] = true }
        return try call(method: "sync_diff_quicknotes", payload: payload)
    }

    func syncScanLibrary(allowMassDelete: Bool = false) throws -> SyncDiffDTO {
        try call(method: "sync_scan_library", payload: [
            "allowMassDelete": allowMassDelete
        ])
    }

    func syncConflicts() throws -> [SyncConflictDTO] {
        let wrap: SyncConflictsWrapperDTO = try call(method: "sync_conflicts", payload: nil)
        return wrap.conflicts
    }

    func syncResolveConflict(
        conflictID: String,
        expectedVariantsDigest: String? = nil,
        variantKey: String? = nil,
        chosenValue: Int? = nil,
        restore: Bool = false,
        keepDeleted: Bool = false,
        localWorkspaceJSON: String
    ) throws -> SyncResolveResultDTO {
        var res: [String: Any] = [
            "conflictID": conflictID,
            "timeZone": TimeZone.current.identifier,
            "restore": restore,
            "keepDeleted": keepDeleted
        ]
        if let expectedVariantsDigest, !expectedVariantsDigest.isEmpty {
            res["expectedVariantsDigest"] = expectedVariantsDigest
        }
        if let variantKey, !variantKey.isEmpty { res["variantKey"] = variantKey }
        if let chosenValue { res["chosenValue"] = chosenValue }
        return try call(method: "sync_resolve_conflict", payload: [
            "resolve": res,
            "localWorkspaceJson": localWorkspaceJSON
        ])
    }
}
