import Foundation
import Testing
@testable import Way2Offer

private struct SyncM2NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}

struct SyncM2EndToEndTests {
    private static var fixtureURL: URL {
        SyncM0FieldAuditTests.repoRoot
            .appendingPathComponent("web/backend/internal/syncproto/testdata/m0-fixture/workspace_swift.json")
    }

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

    @MainActor
    @Test func macSyncCoordinatorEndToEndEncryptedSyncAndOfflineConvergence() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Way2Offer-M2-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let helperURL = try Self.resolveOrBuildHelper(in: root)
        let syncFolder = root.appendingPathComponent("SharedEncryptedFolder", isDirectory: true)
        try fm.createDirectory(at: syncFolder, withIntermediateDirectories: true)

        let now = Date()
        var seedWS = try SyncCanonicalCodec.decodeWorkspaceJSON(Data(contentsOf: Self.fixtureURL))
        seedWS.currentDay = Calendar.current.startOfDay(for: now)
        seedWS.language = .chinese
        let taskID = try #require(UUID(uuidString: "55555555-5555-4555-8555-555555555555"))

        let w2oA = root.appendingPathComponent("devA/Way2Offer.w2odata")
        try LocalWorkspaceRepository().write(seedWS, to: w2oA)
        let storeA = QuotaStore(storageURL: w2oA, preferences: nil, now: now, widgetPublisher: SyncM2NoopWidgetPublisher())
        let syncA = SyncCoordinator(stateDir: root.appendingPathComponent("stateA", isDirectory: true), helperURL: helperURL, useKeychain: false)
        syncA.attach(to: storeA)
        defer { syncA.shutdown() }

        let w2oB = root.appendingPathComponent("devB/Way2Offer.w2odata")
        var emptyB = WorkspaceData()
        emptyB.currentDay = Calendar.current.startOfDay(for: now)
        emptyB.language = .english
        try LocalWorkspaceRepository().write(emptyB, to: w2oB)
        let storeB = QuotaStore(storageURL: w2oB, preferences: nil, now: now, widgetPublisher: SyncM2NoopWidgetPublisher())
        let syncB = SyncCoordinator(stateDir: root.appendingPathComponent("stateB", isDirectory: true), helperURL: helperURL, useKeychain: false)
        syncB.attach(to: storeB)
        defer { syncB.shutdown() }

        // 1. Device A initializes encrypted repo; Device B joins and keeps English UI language.
        let inA = SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m2-pass-99", deviceName: "Mac-A")
        let prevA = try await syncA.previewConnect(inA)
        #expect(prevA.mode == "init_empty")
        let connA = try await syncA.confirmConnect(previewID: prevA.previewID)
        #expect((connA.recoveryKey ?? "").isEmpty == false)

        let inB = SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m2-pass-99", deviceName: "Mac-B")
        let prevB = try await syncB.previewConnect(inB)
        #expect(prevB.mode == "join_existing")
        _ = try await syncB.confirmConnect(previewID: prevB.previewID, strategy: "replace_local")
        #expect(storeB.language == .english)
        #expect(storeB.tasks.first(where: { $0.id == taskID })?.completed == 12)

        // 2. Concurrent offline edits: Mac A (+1, -1, +2 => +2) and Mac B (+3) converge to 17.
        storeA.incrementProgress(taskID)
        storeA.adjustProgress(taskID, delta: -1)
        storeA.adjustProgress(taskID, delta: 2)
        storeB.adjustProgress(taskID, delta: 3)

        _ = try await syncA.syncNow()
        _ = try await syncB.syncNow()
        _ = try await syncA.syncNow()

        #expect(storeA.tasks.first(where: { $0.id == taskID })?.completed == 17)
        #expect(storeB.tasks.first(where: { $0.id == taskID })?.completed == 17)
        #expect(storeB.language == .english)
        #expect(syncA.status.pendingCount == 0 && syncB.status.pendingCount == 0)

        // 3. Verify toggleComplete on Mac B syncs back to Mac A (17 -> 0) and persists .w2odata.
        let taskB = try #require(storeB.tasks.first(where: { $0.id == taskID }))
        storeB.toggleComplete(taskB)
        _ = try await syncB.syncNow()
        _ = try await syncA.syncNow()
        #expect(storeA.tasks.first(where: { $0.id == taskID })?.completed == 0)
        let reloadedA = try #require(try LocalWorkspaceRepository().load(from: w2oA))
        #expect(reloadedA.tasks.first(where: { $0.id == taskID })?.completed == 0)

        try await syncA.disconnect()
        #expect(syncA.status.enabled == false)
    }

    @MainActor
    @Test func syncNowDoesNotBlockMainActorAndPreservesConcurrentLocalEdits() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Way2Offer-Async-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let realHelper = try Self.resolveOrBuildHelper(in: root)
        let delayedHelper = root.appendingPathComponent("delayed-helper.py")
        let script = """
        #!/usr/bin/env python3
        import json, struct, subprocess, sys, time
        proc = subprocess.Popen([\(String(reflecting: realHelper.path))], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        def read_exact(stream, n):
            buf = bytearray()
            while len(buf) < n:
                chunk = stream.read(n - len(buf))
                if not chunk:
                    return None
                buf.extend(chunk)
            return bytes(buf)
        try:
            while True:
                hdr = read_exact(sys.stdin.buffer, 4)
                if not hdr:
                    break
                length = struct.unpack('>I', hdr)[0]
                body = read_exact(sys.stdin.buffer, length)
                if body is None:
                    break
                req = json.loads(body.decode('utf-8'))
                if req.get('method') == 'sync_run':
                    time.sleep(0.5)
                proc.stdin.write(hdr + body)
                proc.stdin.flush()
                rhdr = read_exact(proc.stdout, 4)
                if not rhdr:
                    break
                rlen = struct.unpack('>I', rhdr)[0]
                rbody = read_exact(proc.stdout, rlen)
                if rbody is None:
                    break
                sys.stdout.buffer.write(rhdr + rbody)
                sys.stdout.buffer.flush()
                if req.get('method') == 'shutdown':
                    break
        finally:
            try:
                proc.stdin.close()
            except Exception:
                pass
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except Exception:
                proc.kill()
        """
        try Data(script.utf8).write(to: delayedHelper)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: delayedHelper.path)

        let syncFolder = root.appendingPathComponent("SharedAsyncFolder", isDirectory: true)
        try fm.createDirectory(at: syncFolder, withIntermediateDirectories: true)

        let now = Date()
        var seedWS = try SyncCanonicalCodec.decodeWorkspaceJSON(Data(contentsOf: Self.fixtureURL))
        seedWS.currentDay = Calendar.current.startOfDay(for: now)

        let w2oA = root.appendingPathComponent("devA/Way2Offer.w2odata")
        try LocalWorkspaceRepository().write(seedWS, to: w2oA)
        let storeA = QuotaStore(storageURL: w2oA, preferences: nil, now: now, widgetPublisher: SyncM2NoopWidgetPublisher())
        let syncA = SyncCoordinator(stateDir: root.appendingPathComponent("stateA", isDirectory: true), helperURL: realHelper, useKeychain: false)
        syncA.attach(to: storeA)
        defer { syncA.shutdown() }

        let w2oB = root.appendingPathComponent("devB/Way2Offer.w2odata")
        var emptyB = WorkspaceData()
        emptyB.currentDay = Calendar.current.startOfDay(for: now)
        try LocalWorkspaceRepository().write(emptyB, to: w2oB)
        let storeB = QuotaStore(storageURL: w2oB, preferences: nil, now: now, widgetPublisher: SyncM2NoopWidgetPublisher())
        let syncB = SyncCoordinator(stateDir: root.appendingPathComponent("stateB", isDirectory: true), helperURL: delayedHelper, useKeychain: false)
        syncB.attach(to: storeB)
        defer { syncB.shutdown() }

        let prevA = try await syncA.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "async-pass-99", deviceName: "Mac-A"))
        _ = try await syncA.confirmConnect(previewID: prevA.previewID)
        let prevB = try await syncB.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "async-pass-99", deviceName: "Mac-B"))
        _ = try await syncB.confirmConnect(previewID: prevB.previewID, strategy: "replace_local")

        // Mac A pushes a remote category while Mac B is about to run a slow 500ms syncNow.
        storeA.addCategory("RemoteCat")
        _ = try await syncA.syncNow()

        let startedAt = ContinuousClock.now
        let inFlightSync = Task { try await syncB.syncNow() }
        // Give sync_run a brief moment to enter the 500ms sleep inside delayed-helper.
        try await Task.sleep(for: .milliseconds(60))

        // MainActor MUST stay responsive while slow syncNow is in flight!
        let editStart = ContinuousClock.now
        storeB.addCategory("LocalCat")
        let editElapsed = ContinuousClock.now - editStart
        let totalBeforeSyncDone = ContinuousClock.now - startedAt
        #expect(editElapsed < .milliseconds(200))
        #expect(totalBeforeSyncDone < .milliseconds(400))

        _ = try await inFlightSync.value
        await syncB.flushPendingOperations()

        // Both remote and concurrent local edits must survive immediately on B without clobbering.
        #expect(storeB.categories.contains(where: { $0.name == "RemoteCat" }))
        #expect(storeB.categories.contains(where: { $0.name == "LocalCat" }))

        // And syncing back to A must NOT emit a spurious delete of RemoteCat.
        _ = try await syncB.syncNow()
        _ = try await syncA.syncNow()
        #expect(storeA.categories.contains(where: { $0.name == "RemoteCat" }))
        #expect(storeA.categories.contains(where: { $0.name == "LocalCat" }))
    }
}
