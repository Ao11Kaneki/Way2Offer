import Foundation
import Testing
@testable import Way2Offer

private struct SyncM6NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}

struct SyncM6EndToEndTests {
    private static func resolveOrBuildHelper(in tempDir: URL) throws -> URL {
        if let envPath = ProcessInfo.processInfo.environment["WAY2OFFER_SYNC_HELPER"],
           FileManager.default.isExecutableFile(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }
        let binaryURL = tempDir.appendingPathComponent("way2offer-sync-helper")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = ["go", "build", "-o", binaryURL.path, "./cmd/way2offer-sync-helper"]
        proc.currentDirectoryURL = SyncM0FieldAuditTests.repoRoot.appendingPathComponent("web/backend")
        var env = ProcessInfo.processInfo.environment
        env["CGO_ENABLED"] = "0"
        proc.environment = env
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw SyncHelperError.protocolError("go build helper exited \(proc.terminationStatus)")
        }
        return binaryURL
    }

    private static func writeFile(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    @MainActor
    @Test func macM6SnapshotRecoveryDrillHistoryAndEpochRejoinPreservingOfflineEditsT14T17() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Way2Offer-M6-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let helperURL = try Self.resolveOrBuildHelper(in: root)
        let syncFolder = root.appendingPathComponent("SharedM6Folder", isDirectory: true)
        try fm.createDirectory(at: syncFolder, withIntermediateDirectories: true)

        let libA = root.appendingPathComponent("libA", isDirectory: true)
        let libB = root.appendingPathComponent("libB", isDirectory: true)
        try Self.writeFile(Data(#"{"schema_version":1,"projects":[],"questions":[{"id":"BG-001","section":"八股","topic":"Go","title":"GMP调度","answer":"MPG模型"}]}"#.utf8), to: libA.appendingPathComponent("data/bank.json"))
        try Self.writeFile(Data(#"{"schema_version":1,"projects":[],"questions":[]}"#.utf8), to: libB.appendingPathComponent("data/bank.json"))

        let suiteA = "way2offer.m6.testA.\(UUID().uuidString)"
        let suiteB = "way2offer.m6.testB.\(UUID().uuidString)"
        let prefsA = try #require(UserDefaults(suiteName: suiteA))
        let prefsB = try #require(UserDefaults(suiteName: suiteB))
        defer {
            prefsA.removePersistentDomain(forName: suiteA)
            prefsB.removePersistentDomain(forName: suiteB)
        }

        let now = Date()
        let fixtureURL = SyncM0FieldAuditTests.repoRoot.appendingPathComponent("web/backend/internal/syncproto/testdata/m0-fixture/workspace_swift.json")
        var seedWS = try SyncCanonicalCodec.decodeWorkspaceJSON(Data(contentsOf: fixtureURL))
        seedWS.currentDay = Calendar.current.startOfDay(for: now)
        let taskID = try #require(UUID(uuidString: "55555555-5555-4555-8555-555555555555"))
        let w2oA = root.appendingPathComponent("devA/Way2Offer.w2odata")
        try LocalWorkspaceRepository().write(seedWS, to: w2oA)
        let storeA = QuotaStore(storageURL: w2oA, preferences: nil, now: now, widgetPublisher: SyncM6NoopWidgetPublisher())
        let ivA = InterviewStore(preferences: prefsA)
        ivA.connect(libA, remember: false)
        let syncA = SyncCoordinator(stateDir: root.appendingPathComponent("stateA", isDirectory: true), libraryDir: libA, helperURL: helperURL, useKeychain: false)
        syncA.attach(to: storeA, interviewStore: ivA)
        defer { syncA.shutdown() }

        let w2oB = root.appendingPathComponent("devB/Way2Offer.w2odata")
        var emptyB = WorkspaceData()
        emptyB.currentDay = Calendar.current.startOfDay(for: now)
        try LocalWorkspaceRepository().write(emptyB, to: w2oB)
        let storeB = QuotaStore(storageURL: w2oB, preferences: nil, now: now, widgetPublisher: SyncM6NoopWidgetPublisher())
        let ivB = InterviewStore(preferences: prefsB)
        ivB.connect(libB, remember: false)
        let syncB = SyncCoordinator(stateDir: root.appendingPathComponent("stateB", isDirectory: true), libraryDir: libB, helperURL: helperURL, useKeychain: false)
        syncB.attach(to: storeB, interviewStore: ivB)
        defer { syncB.shutdown() }

        // 1. Connect Mac A & Mac B; verify formal release scopeNotice, devices list, and sync history.
        let prevA = try await syncA.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m6-pass-1", deviceName: "Mac-A"))
        let connA = try await syncA.confirmConnect(previewID: prevA.previewID)
        let recKey1 = try #require(connA.recoveryKey)
        #expect(!syncA.status.scopeNotice.contains("隔离测试"))

        let prevB = try await syncB.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m6-pass-1", deviceName: "Mac-B"))
        _ = try await syncB.confirmConnect(previewID: prevB.previewID, strategy: "replace_local")
        await syncB.refreshDevices()
        await syncB.refreshHistory()
        #expect(syncB.devices.count >= 2)
        #expect(!syncB.history.isEmpty)

        // 2. Mac A creates verified snapshot & runs isolated recovery drill with recoveryKey (T17).
        let snapRes = try await syncA.createSnapshot()
        #expect(!snapRes.snapshot.snapshotID.isEmpty)
        let drill = try await syncA.runRecoveryDrill(recoveryKey: recKey1)
        #expect(drill.ok)
        #expect(drill.usedKeyType == "recovery_key")
        #expect(drill.questionCount == 1)
        #expect(drill.taskCount >= 1)

        // 3. T14: Mac B makes an offline +3 edit (12 -> 15) while Mac A rebuilds Epoch 1 -> 2!
        storeB.adjustProgress(taskID, delta: 3)
        let reb = try await syncA.rebuildEpoch(passphrase: "mac-m6-pass-2")
        #expect(reb.oldEpoch == 1 && reb.newEpoch == 2 && !reb.recoveryKey.isEmpty)

        // Mac B tries to sync on old epoch -> MUST hit error (epoch_mismatch) & keep pending outbox!
        await #expect(throws: Error.self) {
            _ = try await syncB.syncNow()
        }
        #expect(syncB.status.state == "epoch_mismatch" || syncB.status.errorCode == "EPOCH_MISMATCH")

        // Mac B explicitly rejoins Epoch 2 -> preserves offline +3 edit (12 + 3 = 15) and syncs to Mac A!
        let rejoin = try await syncB.rejoinEpoch(passphrase: "mac-m6-pass-2")
        #expect(rejoin.status.epoch == 2)
        #expect(rejoin.replayedOfflineOps >= 1)
        _ = try await syncA.syncNow()
        #expect(storeA.tasks.first(where: { $0.id == taskID })?.completed == 15)
        #expect(storeB.tasks.first(where: { $0.id == taskID })?.completed == 15)
    }
}
