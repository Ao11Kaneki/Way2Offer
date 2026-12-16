import Foundation
import Testing
@testable import Way2Offer

struct SyncM0RoundTripTests {
    private static var fixtureRoot: URL {
        SyncM0FieldAuditTests.repoRoot
            .appendingPathComponent("web/backend/internal/syncproto/testdata/m0-fixture")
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
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let msg = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw SyncHelperError.protocolError("go build helper failed: \(msg)")
        }
        return binaryURL
    }

    @Test func swiftAndGoHelperHandshakeSQLiteAndRoundTripMatch() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("Way2Offer-M0-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let helperURL = try Self.resolveOrBuildHelper(in: tempDir)
        let client = try SyncHelperClient(executableURL: helperURL)
        defer { client.shutdown() }

        // 1. Protocol handshake & zero-CGO SQLite WAL probe
        let hello = try client.hello()
        #expect(hello.protocol == 1)
        #expect(hello.sqliteDriver == "modernc.org/sqlite")

        let dbURL = tempDir.appendingPathComponent("sync-db/state.sqlite")
        let probe = try client.sqliteProbe(dbPath: dbURL.path)
        #expect(probe.journalMode.lowercased() == "wal")
        #expect(!probe.sqliteVersion.isEmpty)

        // 2. Native .w2odata LZFSE round-trip vs Web goal-switched workspace
        let swiftFixtureData = try Data(contentsOf: Self.fixtureRoot.appendingPathComponent("workspace_swift.json"))
        let webFixtureData = try Data(contentsOf: Self.fixtureRoot.appendingPathComponent("workspace_web_switched_goal.json"))
        let w2oURL = tempDir.appendingPathComponent("Way2Offer.w2odata")
        let importedSwift = try SyncCanonicalCodec.importWorkspaceJSON(swiftFixtureData, to: w2oURL)
        #expect(importedSwift.language == .chinese)
        let exportedSwiftData = try #require(try SyncCanonicalCodec.exportWorkspaceJSON(from: w2oURL))

        let canonSwift = try client.canonicalizeWorkspace(json: String(decoding: exportedSwiftData, as: UTF8.self))
        let canonWeb = try client.canonicalizeWorkspace(json: String(decoding: webFixtureData, as: UTF8.self))
        #expect(canonSwift.sha256 == canonWeb.sha256)
        #expect(canonSwift.canonicalJson == canonWeb.canonicalJson)

        // Verify Swift JCS SHA-256 matches Go JCS SHA-256 byte-for-byte
        let swiftReJCS = try SyncCanonicalCodec.canonicalJSON(from: Data(canonSwift.canonicalJson.utf8))
        #expect(SyncCanonicalCodec.sha256Hex(swiftReJCS) == canonSwift.sha256)

        // 3. Apply canonical workspace onto Device B (en + Goal 2) preserving Device B settings
        var deviceB = try SyncCanonicalCodec.decodeWorkspaceJSON(swiftFixtureData)
        deviceB.language = .english
        let goal2ID = try #require(UUID(uuidString: "22222222-2222-4222-8222-222222222222"))
        deviceB.selectGoal(goal2ID, now: Date(timeIntervalSinceReferenceDate: 818899200))
        deviceB.restPromptDismissedDay = "2026-12-14"
        let deviceBJSON = try String(decoding: SyncCanonicalCodec.encodeWorkspaceJSON(deviceB), as: UTF8.self)
        let applied = try client.applyWorkspace(canonicalJSON: canonSwift.canonicalJson, localWorkspaceJSON: deviceBJSON, forSwift: true)
        let deviceBURL = tempDir.appendingPathComponent("DeviceB.w2odata")
        let restoredB = try SyncCanonicalCodec.importWorkspaceJSON(Data(applied.workspaceJson.utf8), to: deviceBURL)
        #expect(restoredB.language == .english)
        #expect(restoredB.selectedGoalID == goal2ID)
        #expect(restoredB.restPromptDismissedDay == "2026-12-14")
        let restoredBData = try #require(try SyncCanonicalCodec.exportWorkspaceJSON(from: deviceBURL))
        let restoredBCanon = try client.canonicalizeWorkspace(json: String(decoding: restoredBData, as: UTF8.self))
        #expect(restoredBCanon.sha256 == canonSwift.sha256)

        // 4. Lossless Swift ProjectDocs & ExperienceDocs round-trip + library canonical match
        let libCopy = tempDir.appendingPathComponent("library", isDirectory: true)
        try fm.copyItem(at: Self.fixtureRoot.appendingPathComponent("library"), to: libCopy)
        let origLib = try client.canonicalizeLibrary(directoryURL: Self.fixtureRoot.appendingPathComponent("library"))
        let pDocs = try InterviewProjectDocs.load(from: libCopy)
        #expect(pDocs.documents[0].updatedAt == "2026-12-14T08:30:00Z")
        #expect(pDocs.documents[0].sourceCommit == "abc1234")
        try InterviewProjectDocs.save(pDocs, to: libCopy)
        let eDocs = try InterviewExperienceDocs.load(from: libCopy)
        #expect(eDocs.documents[0].updatedAt == "2026-12-14T08:30:00Z")
        try InterviewExperienceDocs.save(eDocs, to: libCopy)
        let roundTrippedLib = try client.canonicalizeLibrary(directoryURL: libCopy)
        #expect(roundTrippedLib.sha256 == origLib.sha256)

        // 5. Quick notes canonicalization & unclassified field rejection
        let qnRaw = try Data(contentsOf: Self.fixtureRoot.appendingPathComponent("quick-notes.json"))
        let qnCanon = try client.canonicalizeQuickNotes(json: String(decoding: qnRaw, as: UTF8.self))
        #expect(qnCanon.canonicalJson.contains("dddddddd-dddd-4ddd-8ddd-ddddddddddd1"))

        let badDoc = "{\"id\":\"d1\",\"project_id\":\"p1\",\"title\":\"t\",\"mode\":\"copied\",\"added_at\":\"\",\"unknown_v2\":1}"
        do {
            _ = try client.validateDocument(entity: "ProjectDoc", json: badDoc)
            Issue.record("Expected unclassifiedField error")
        } catch let err as SyncHelperError {
            if case .unclassifiedField = err { } else { Issue.record("Unexpected SyncHelperError: \(err)") }
        }
    }
}
