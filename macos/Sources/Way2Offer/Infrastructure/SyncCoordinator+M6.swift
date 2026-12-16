import Foundation

extension SyncCoordinator {
    func refreshDevices() async {
        _ = try? await enqueueSerialized {
            guard self.status.enabled, let c = self.client else { self.devices = []; return }
            self.devices = (try? await self.runOnRPCQueue { try c.syncDevices() }) ?? []
        }
    }

    func refreshHistory(limit: Int = 20) async {
        _ = try? await enqueueSerialized {
            guard self.status.enabled, let c = self.client else { self.history = []; return }
            self.history = (try? await self.runOnRPCQueue { try c.syncHistory(limit: limit) }) ?? []
        }
    }

    @discardableResult
    func runRecoveryDrill(passphrase: String = "", recoveryKey: String = "") async throws -> SyncRecoveryDrillDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let res = try await self.runOnRPCQueue {
                try c.syncRecoveryDrill(passphrase: passphrase, recoveryKey: recoveryKey)
            }
            self.lastDrillResult = res
            return res
        }
    }

    @discardableResult
    func createSnapshot() async throws -> SyncSnapshotResultDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let res = try await self.runOnRPCQueue { try c.syncCreateSnapshot() }
            self.status = res.status
            return res
        }
    }

    @discardableResult
    func rebuildEpoch(passphrase: String = "") async throws -> SyncEpochRebuildDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let res = try await self.runOnRPCQueue { try c.syncRebuildEpoch(passphrase: passphrase) }
            self.status = res.status
            self.issuedRecoveryKey = res.recoveryKey
            return res
        }
    }

    @discardableResult
    func rejoinEpoch(passphrase: String = "", recoveryKey: String = "") async throws -> SyncRejoinEpochDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let startWSEpoch = self.localWorkspaceEpoch
            let startQNEpoch = self.localQuickNotesEpoch
            let wsJSON = self.currentWorkspaceJSON()
            let res = try await self.runOnRPCQueue {
                try c.syncRejoinEpoch(passphrase: passphrase, recoveryKey: recoveryKey, localWorkspaceJSON: wsJSON)
            }
            self.status = res.status
            self.applyOrDeferRemoteWorkspace(res.workspaceJson, startEpoch: startWSEpoch)
            self.applyOrDeferRemoteQuickNotes(res.quickNotesJson, startEpoch: startQNEpoch)
            try? self.interviewStore?.reloadFromRemoteSync()
            await self.refreshConflictsLocked()
            return res
        }
    }
}
