import Foundation

extension SyncCoordinator {
    func handleLocalIntent(_ intent: SyncTaskIntent) {
        guard status.enabled || attachInProgress else { return }
        localWorkspaceEpoch &+= 1
        let capturedEpoch = localWorkspaceEpoch
        enqueueSerializedFireAndForget { [weak self] in
            guard let self, self.status.enabled, !self.isShutDown else { return }
            let wsJSON = self.currentWorkspaceJSON()
            self.lastObservedWorkspaceJSON = wsJSON
            do {
                let c = try await self.ensureClientStartedLocked()
                let needMirror = self.needsWorkspaceMirrorApply
                let res = try await self.runOnRPCQueue {
                    try c.syncCommitIntent(workspaceJSON: wsJSON, intent: intent, includeMirror: needMirror)
                }
                self.status = res.status
                if needMirror, self.localWorkspaceEpoch == capturedEpoch {
                    self.applyHelperWorkspaceIfPresent(res.workspaceJson)
                    self.needsWorkspaceMirrorApply = false
                }
                if res.status.autoSync && !res.status.paused {
                    self.scheduleDebouncedSync()
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    @discardableResult
    func syncNow() async throws -> SyncRunDTO {
        debounceTask?.cancel()
        return try await enqueueSerialized {
            self.syncInFlight = true
            self.busy = true
            defer {
                self.syncInFlight = false
                self.busy = false
            }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let startWSEpoch = self.localWorkspaceEpoch
            let startQNEpoch = self.localQuickNotesEpoch
            let wsJSON = self.currentWorkspaceJSON()
            do {
                let res = try await self.runOnRPCQueue { try c.syncRun(localWorkspaceJSON: wsJSON) }
                self.status = res.status
                if res.changed || res.pushedTxs > 0 || res.status.pendingCount > 0 {
                    self.idlePollRounds = 0
                } else {
                    self.idlePollRounds += 1
                }
                if res.changed {
                    self.applyOrDeferRemoteWorkspace(res.workspaceJson, startEpoch: startWSEpoch)
                    self.applyOrDeferRemoteQuickNotes(res.quickNotesJson, startEpoch: startQNEpoch)
                    if res.libraryChanged == true || res.interviewChanged == true {
                        try? self.interviewStore?.reloadFromRemoteSync()
                    }
                }
                await self.refreshConflictsLocked()
                return res
            } catch {
                self.errorMessage = error.localizedDescription
                if let st = try? await self.runOnRPCQueue({ try c.syncStatus() }) {
                    self.status = st
                }
                throw error
            }
        }
    }

    func scheduleLibraryScan(allowMassDelete: Bool = false) {
        guard status.enabled || attachInProgress else { return }
        enqueueSerializedFireAndForget { [weak self] in
            await self?.scanLibraryChangesLocked(allowMassDelete: allowMassDelete)
        }
    }

    func scanLibraryChanges(allowMassDelete: Bool = false) async {
        _ = try? await enqueueSerialized {
            await self.scanLibraryChangesLocked(allowMassDelete: allowMassDelete)
        }
    }

    func scanLibraryChangesLocked(allowMassDelete: Bool = false) async {
        guard status.enabled, !isShutDown else { return }
        do {
            let c = try await ensureClientStartedLocked()
            let res = try await runOnRPCQueue { try c.syncScanLibrary(allowMassDelete: allowMassDelete) }
            self.status = res.status
            if res.committed && res.status.autoSync && !res.status.paused {
                scheduleDebouncedSync()
            }
        } catch {
            errorMessage = error.localizedDescription
            if let c = client, let st = try? await runOnRPCQueue({ try c.syncStatus() }) {
                self.status = st
            }
        }
    }

    func handleLocalWorkspaceSaved() {
        guard status.enabled || attachInProgress else { return }
        localWorkspaceEpoch &+= 1
        let capturedEpoch = localWorkspaceEpoch
        enqueueSerializedFireAndForget { [weak self] in
            guard let self, self.status.enabled, !self.isShutDown else { return }
            let afterWS = self.currentWorkspaceJSON()
            guard !afterWS.isEmpty else { return }
            let beforeWS = self.lastObservedWorkspaceJSON
            self.lastObservedWorkspaceJSON = afterWS
            do {
                let c = try await self.ensureClientStartedLocked()
                let needMirror = self.needsWorkspaceMirrorApply
                let beforeArg = (needMirror && !beforeWS.isEmpty) ? beforeWS : nil
                let res = try await self.runOnRPCQueue {
                    try c.syncDiffWorkspace(workspaceJSON: afterWS, beforeWorkspaceJSON: beforeArg, includeMirror: needMirror)
                }
                self.status = res.status
                if needMirror, self.localWorkspaceEpoch == capturedEpoch {
                    self.applyHelperWorkspaceIfPresent(res.workspaceJson)
                    self.needsWorkspaceMirrorApply = false
                }
                if res.committed && res.status.autoSync && !res.status.paused {
                    self.scheduleDebouncedSync()
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func handleLocalQuickNotesSaved() {
        guard status.enabled || attachInProgress else { return }
        let afterQN = currentQuickNotesJSON()
        guard !afterQN.isEmpty else { return }
        let beforeQN = lastObservedQuickNotesJSON
        lastObservedQuickNotesJSON = afterQN
        localQuickNotesEpoch &+= 1
        let capturedEpoch = localQuickNotesEpoch
        enqueueSerializedFireAndForget { [weak self] in
            guard let self, self.status.enabled, !self.isShutDown else { return }
            do {
                let c = try await self.ensureClientStartedLocked()
                let needMirror = self.needsQuickNotesMirrorApply
                let beforeArg = (needMirror && !beforeQN.isEmpty) ? beforeQN : nil
                let res = try await self.runOnRPCQueue {
                    try c.syncDiffQuickNotes(quickNotesJSON: afterQN, beforeQuickNotesJSON: beforeArg, includeMirror: needMirror)
                }
                self.status = res.status
                if needMirror, self.localQuickNotesEpoch == capturedEpoch {
                    self.applyHelperQuickNotesIfPresent(res.quickNotesJson)
                    self.needsQuickNotesMirrorApply = false
                }
                if res.committed && res.status.autoSync && !res.status.paused {
                    self.scheduleDebouncedSync()
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func drainBufferedIntentsAndDiffLocked() async {
        guard status.enabled, !isShutDown, let store else { return }
        let buffered = store.drainPendingSyncIntents()
        for intent in buffered {
            do {
                let c = try await ensureClientStartedLocked()
                let wsJSON = currentWorkspaceJSON()
                let res = try await runOnRPCQueue { try c.syncCommitIntent(workspaceJSON: wsJSON, intent: intent) }
                self.status = res.status
                if res.status.autoSync && !res.status.paused { scheduleDebouncedSync() }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        let wsJSON = currentWorkspaceJSON()
        if !wsJSON.isEmpty, let c = try? await ensureClientStartedLocked() {
            if let res = try? await runOnRPCQueue({ try c.syncDiffWorkspace(workspaceJSON: wsJSON) }) {
                self.status = res.status
                if res.committed && res.status.autoSync && !res.status.paused { scheduleDebouncedSync() }
            }
            lastObservedWorkspaceJSON = wsJSON
        }
        let qnJSON = currentQuickNotesJSON()
        if !qnJSON.isEmpty, let c = try? await ensureClientStartedLocked() {
            if let res = try? await runOnRPCQueue({ try c.syncDiffQuickNotes(quickNotesJSON: qnJSON) }) {
                self.status = res.status
                if res.committed && res.status.autoSync && !res.status.paused { scheduleDebouncedSync() }
            }
            lastObservedQuickNotesJSON = qnJSON
        }
        await scanLibraryChangesLocked()
    }

    func refreshConflicts() async {
        _ = try? await enqueueSerialized { await self.refreshConflictsLocked() }
    }

    func refreshConflictsLocked() async {
        guard status.enabled, let c = client else {
            conflicts = []
            return
        }
        conflicts = (try? await runOnRPCQueue { try c.syncConflicts() }) ?? []
    }

    func resolveConflict(conflictID: String, expectedVariantsDigest: String? = nil, variantKey: String? = nil, chosenValue: Int? = nil, restore: Bool = false, keepDeleted: Bool = false) async throws {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let startWSEpoch = self.localWorkspaceEpoch
            let startQNEpoch = self.localQuickNotesEpoch
            let wsJSON = self.currentWorkspaceJSON()
            let res = try await self.runOnRPCQueue {
                try c.syncResolveConflict(
                    conflictID: conflictID, expectedVariantsDigest: expectedVariantsDigest,
                    variantKey: variantKey, chosenValue: chosenValue,
                    restore: restore, keepDeleted: keepDeleted, localWorkspaceJSON: wsJSON
                )
            }
            self.status = res.status
            self.applyOrDeferRemoteWorkspace(res.workspaceJson, startEpoch: startWSEpoch)
            self.applyOrDeferRemoteQuickNotes(res.quickNotesJson, startEpoch: startQNEpoch)
            try? self.interviewStore?.reloadFromRemoteSync()
            await self.refreshConflictsLocked()
            if res.status.autoSync && !res.status.paused {
                self.scheduleDebouncedSync()
            }
        }
    }

    func syncOnForeground() {
        // Always check for external Agent imports even when remote sync is OFF (Section 6.2 L193).
        try? interviewStore?.reloadIfBankChanged()
        if attachInProgress {
            pendingForegroundSync = true
            return
        }
        guard status.enabled && !status.paused && status.autoSync else { return }
        idlePollRounds = 0
        guard !syncInFlight else { return }
        Task { [weak self] in _ = try? await self?.syncNow() }
    }

    func togglePause() async throws {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            let c = try await self.ensureClientStartedLocked()
            let shouldResume = self.status.paused
            let st = try await self.runOnRPCQueue {
                shouldResume ? try c.syncResume() : try c.syncPause()
            }
            self.status = st
            if st.paused {
                self.debounceTask?.cancel()
                self.pollTask?.cancel()
            } else {
                self.startPollingIfNeeded()
            }
        }
    }

    func disconnect() async throws {
        debounceTask?.cancel()
        pollTask?.cancel()
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            if let c = self.client {
                let res = try await self.runOnRPCQueue { try c.syncDisconnect() }
                self.status = res.status
            } else {
                self.status = .disconnected
            }
            self.conflicts = []
            self.issuedRecoveryKey = nil
            self.lastPreview = nil
            self.needsWorkspaceMirrorApply = false
            self.needsQuickNotesMirrorApply = false
            await self.clearStoredSecrets()
        }
    }

    func applyOrDeferRemoteWorkspace(_ wsJSON: String?, startEpoch: UInt64) {
        guard let wsJSON, !wsJSON.isEmpty else { return }
        if localWorkspaceEpoch == startEpoch {
            applyHelperWorkspaceIfPresent(wsJSON)
            needsWorkspaceMirrorApply = false
        } else {
            needsWorkspaceMirrorApply = true
        }
    }

    func applyOrDeferRemoteQuickNotes(_ qnJSON: String?, startEpoch: UInt64) {
        guard let qnJSON, !qnJSON.isEmpty else { return }
        if localQuickNotesEpoch == startEpoch {
            applyHelperQuickNotesIfPresent(qnJSON)
            needsQuickNotesMirrorApply = false
        } else {
            needsQuickNotesMirrorApply = true
        }
    }

    func applyHelperWorkspaceIfPresent(_ wsJSON: String?) {
        guard let wsJSON, !wsJSON.isEmpty, let store else { return }
        if let decoded = try? SyncCanonicalCodec.decodeWorkspaceJSON(Data(wsJSON.utf8)) {
            store.applyRemoteWorkspace(decoded)
            lastObservedWorkspaceJSON = currentWorkspaceJSON()
        }
    }

    func applyHelperQuickNotesIfPresent(_ qnJSON: String?) {
        guard let qnJSON, !qnJSON.isEmpty, let noteStore else { return }
        try? noteStore.applyRemoteNotes(from: Data(qnJSON.utf8))
        lastObservedQuickNotesJSON = currentQuickNotesJSON()
    }

    func scheduleDebouncedSync() {
        idlePollRounds = 0
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            _ = try? await self?.syncNow()
        }
    }

    func startPollingIfNeeded() {
        pollTask?.cancel()
        guard status.enabled && status.autoSync && !status.paused else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                let waitSeconds: Int
                if let self {
                    if self.status.pendingCount > 0 || self.idlePollRounds < 3 {
                        waitSeconds = 30
                    } else if self.idlePollRounds < 6 {
                        waitSeconds = 120
                    } else {
                        waitSeconds = 300
                    }
                } else {
                    break
                }
                try? await Task.sleep(for: .seconds(waitSeconds))
                guard !Task.isCancelled, let self, self.status.enabled, !self.status.paused, self.status.autoSync else { break }
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                if let until = self.status.backoffUntilMs, until > nowMs { continue }
                guard !self.syncInFlight else { continue }
                _ = try? await self.syncNow()
            }
        }
    }

    private func clearStoredSecrets() async {
        await saveSecretsOffMain([
            (Self.acctPassphrase, ""),
            (Self.acctPassword, ""),
            (Self.acctRecovery, "")
        ])
    }
}
