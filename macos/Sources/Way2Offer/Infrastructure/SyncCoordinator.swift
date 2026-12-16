import Foundation
import SwiftUI

@MainActor
final class SyncCoordinator: ObservableObject {
    @Published var status: SyncStatusDTO = .disconnected
    @Published var conflicts: [SyncConflictDTO] = []
    @Published var devices: [SyncDeviceDTO] = []
    @Published var history: [SyncHistoryDTO] = []
    @Published var lastDrillResult: SyncRecoveryDrillDTO?
    @Published var lastPreview: SyncPreviewDTO?
    @Published var issuedRecoveryKey: String?
    @Published var errorMessage: String?
    @Published var busy: Bool = false

    private let stateDir: URL
    private let helperURL: URL
    private let customLibraryDir: URL?
    let useKeychain: Bool
    var memorySecrets: [String: String] = [:]
    var client: SyncHelperClient?
    weak var store: QuotaStore?
    weak var noteStore: QuickNoteStore?
    weak var interviewStore: InterviewStore?
    var debounceTask: Task<Void, Never>?
    var pollTask: Task<Void, Never>?
    var idlePollRounds: Int = 0
    private var pendingConnectInput: SyncConnectInput?

    let rpcQueue = DispatchQueue(label: "app.way2offer.sync.rpc", qos: .utility)
    var serialTail: Task<Void, Never>?
    var syncInFlight: Bool = false
    var attachInProgress: Bool = false
    var pendingForegroundSync: Bool = false
    var localWorkspaceEpoch: UInt64 = 0
    var localQuickNotesEpoch: UInt64 = 0
    var lastObservedWorkspaceJSON: String = ""
    var lastObservedQuickNotesJSON: String = ""
    var needsWorkspaceMirrorApply: Bool = false
    var needsQuickNotesMirrorApply: Bool = false
    var isShutDown: Bool = false

    nonisolated static let acctPassphrase = "sync.passphrase"
    nonisolated static let acctPassword = "sync.webdav.password"
    nonisolated static let acctRecovery = "sync.recoveryKey"

    init(
        stateDir: URL = AppStoragePaths.appSupportFolder.appendingPathComponent("SyncState", isDirectory: true),
        libraryDir: URL? = nil,
        helperURL: URL = SyncHelperClient.bundledHelperURL,
        useKeychain: Bool = true
    ) {
        self.stateDir = stateDir
        self.customLibraryDir = libraryDir
        self.helperURL = helperURL
        self.useKeychain = useKeychain
    }

    var resolvedLibraryDir: URL? { interviewStore?.root ?? customLibraryDir }

    func attach(to store: QuotaStore, noteStore: QuickNoteStore? = nil, interviewStore: InterviewStore? = nil) {
        self.store = store
        self.noteStore = noteStore
        self.interviewStore = interviewStore
        store.onTaskProgressIntent = { [weak self] intent in
            self?.handleLocalIntent(intent)
        }
        store.onWorkspaceSaved = { [weak self] in
            self?.handleLocalWorkspaceSaved()
        }
        noteStore?.onNotesSaved = { [weak self] in
            self?.handleLocalQuickNotesSaved()
        }
        interviewStore?.onLibraryMutated = { [weak self] in
            self?.scheduleLibraryScan()
        }
        // Only auto-start helper if a persisted sync-config.json already exists (default OFF).
        let cfgURL = stateDir.appendingPathComponent("sync-config.json")
        if FileManager.default.fileExists(atPath: cfgURL.path) {
            lastObservedWorkspaceJSON = currentWorkspaceJSON()
            lastObservedQuickNotesJSON = currentQuickNotesJSON()
            attachInProgress = true
            enqueueSerializedFireAndForget { [weak self] in
                guard let self, !self.isShutDown else { return }
                defer { self.attachInProgress = false }
                _ = try? await self.ensureClientStartedLocked()
                await self.drainBufferedIntentsAndDiffLocked()
                await self.refreshConflictsLocked()
                self.startPollingIfNeeded()
                if self.pendingForegroundSync {
                    self.pendingForegroundSync = false
                    if self.status.enabled && !self.status.paused && self.status.autoSync && !self.syncInFlight {
                        Task { [weak self] in _ = try? await self?.syncNow() }
                    }
                }
            }
        }
    }

    func shutdown() {
        isShutDown = true
        debounceTask?.cancel()
        pollTask?.cancel()
        client?.shutdown()
        client = nil
    }

    nonisolated func runOnRPCQueue<T: Sendable>(
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            rpcQueue.async {
                do {
                    cont.resume(returning: try work())
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func enqueueSerialized<T: Sendable>(
        _ operation: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        let previous = serialTail
        let task = Task<T, Error> { @MainActor in
            await previous?.value
            return try await operation()
        }
        serialTail = Task<Void, Never> { @MainActor in
            _ = try? await task.value
        }
        return try await task.value
    }

    func enqueueSerializedFireAndForget(
        _ operation: @escaping @MainActor () async -> Void
    ) {
        let previous = serialTail
        serialTail = Task<Void, Never> { @MainActor in
            await previous?.value
            await operation()
        }
    }

    func flushPendingOperations() async {
        while let tail = serialTail {
            await tail.value
            if serialTail == tail { break }
        }
    }

    func saveSecretsOffMain(_ entries: [(account: String, value: String)]) async {
        if useKeychain {
            _ = try? await runOnRPCQueue {
                for entry in entries {
                    try? InterviewSecret.save(entry.value, account: entry.account)
                }
            }
        } else {
            for entry in entries {
                if entry.value.isEmpty {
                    memorySecrets.removeValue(forKey: entry.account)
                } else {
                    memorySecrets[entry.account] = entry.value
                }
            }
        }
    }

    func ensureClientStartedLocked() async throws -> SyncHelperClient {
        if isShutDown { throw SyncHelperError.unexpectedEOF }
        if let client {
            let st = try await runOnRPCQueue { try client.syncStatus() }
            self.status = st
            return client
        }
        let helperURL = self.helperURL
        let stateDir = self.stateDir
        let libraryDir = self.resolvedLibraryDir
        let wsJSON = currentWorkspaceJSON()
        let qnJSON = currentQuickNotesJSON()
        let useKeychain = self.useKeychain
        let memSecrets = self.memorySecrets
        let (c, st): (SyncHelperClient, SyncStatusDTO) = try await runOnRPCQueue {
            let load: (String) -> String = { account in
                useKeychain ? InterviewSecret.load(account: account) : (memSecrets[account] ?? "")
            }
            let c = try SyncHelperClient(executableURL: helperURL)
            _ = try c.hello()
            let st = try c.syncInit(
                stateDir: stateDir,
                libraryDir: libraryDir,
                workspaceJSON: wsJSON,
                quickNotesJSON: qnJSON,
                passphrase: load(Self.acctPassphrase),
                password: load(Self.acctPassword),
                recoveryKey: load(Self.acctRecovery)
            )
            return (c, st)
        }
        if isShutDown {
            c.shutdown()
            throw SyncHelperError.unexpectedEOF
        }
        self.client = c
        self.status = st
        return c
    }

    func currentWorkspaceJSON() -> String {
        guard let store, let data = try? SyncCanonicalCodec.encodeWorkspaceJSON(store.data) else {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    func currentQuickNotesJSON() -> String {
        guard let noteStore, let data = try? noteStore.exportJSONData() else {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    func testConnection(_ input: SyncConnectInput) async throws -> SyncProbeDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            return try await self.runOnRPCQueue { try c.syncTest(input: input) }
        }
    }

    func previewConnect(_ input: SyncConnectInput) async throws -> SyncPreviewDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let wsJSON = self.currentWorkspaceJSON()
            let qnJSON = self.currentQuickNotesJSON()
            let preview = try await self.runOnRPCQueue {
                try c.syncPreview(input: input, workspaceJSON: wsJSON, quickNotesJSON: qnJSON)
            }
            self.lastPreview = preview
            self.pendingConnectInput = input
            return preview
        }
    }

    func confirmConnect(previewID: String, strategy: String = "merge") async throws -> SyncConnectDTO {
        try await enqueueSerialized {
            self.busy = true; defer { self.busy = false }
            self.errorMessage = nil
            let c = try await self.ensureClientStartedLocked()
            let startWSEpoch = self.localWorkspaceEpoch
            let startQNEpoch = self.localQuickNotesEpoch
            let wsJSON = self.currentWorkspaceJSON()
            let res = try await self.runOnRPCQueue {
                try c.syncConnect(previewID: previewID, strategy: strategy, localWorkspaceJSON: wsJSON)
            }
            if let input = self.pendingConnectInput {
                var toSave: [(String, String)] = []
                if !input.passphrase.isEmpty { toSave.append((Self.acctPassphrase, input.passphrase)) }
                if !input.password.isEmpty { toSave.append((Self.acctPassword, input.password)) }
                if !input.recoveryKey.isEmpty { toSave.append((Self.acctRecovery, input.recoveryKey)) }
                if !toSave.isEmpty { await self.saveSecretsOffMain(toSave) }
            }
            self.pendingConnectInput = nil
            self.lastPreview = nil
            self.status = res.status
            if let rk = res.recoveryKey, !rk.isEmpty {
                self.issuedRecoveryKey = rk
            }
            self.applyOrDeferRemoteWorkspace(res.workspaceJson, startEpoch: startWSEpoch)
            self.applyOrDeferRemoteQuickNotes(res.quickNotesJson, startEpoch: startQNEpoch)
            if self.lastObservedWorkspaceJSON.isEmpty { self.lastObservedWorkspaceJSON = self.currentWorkspaceJSON() }
            if self.lastObservedQuickNotesJSON.isEmpty { self.lastObservedQuickNotesJSON = self.currentQuickNotesJSON() }
            try? self.interviewStore?.reloadFromRemoteSync()
            await self.refreshConflictsLocked()
            self.startPollingIfNeeded()
            return res
        }
    }
}
