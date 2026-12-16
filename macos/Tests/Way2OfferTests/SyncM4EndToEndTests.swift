import Foundation
import Testing
@testable import Way2Offer

private struct SyncM4NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}

struct SyncM4EndToEndTests {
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
    @Test func macInterviewLibrarySyncPendingGateAndZeroReuploadT07T10() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Way2Offer-M4-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let helperURL = try Self.resolveOrBuildHelper(in: root)
        let syncFolder = root.appendingPathComponent("SharedM4Folder", isDirectory: true)
        try fm.createDirectory(at: syncFolder, withIntermediateDirectories: true)

        let libA = root.appendingPathComponent("libA", isDirectory: true)
        let libB = root.appendingPathComponent("libB", isDirectory: true)
        let pngData = Data(repeating: 0xAB, count: 65536)

        try Self.writeFile(Data(#"{"schema_version":1,"projects":[{"id":"p1","name":"Demo","prefix":"DM","source_root":"/Users/a/src"}],"questions":[{"id":"DM-001","section":"项目","project_id":"p1","title":"架构演进","answer":"分层演进"}]}"#.utf8), to: libA.appendingPathComponent("data/bank.json"))
        try Self.writeFile(Data(#"{"schema_version":1,"link_questions":true,"documents":[{"id":"d1","project_id":"p1","title":"全景","mode":"linked","source_path":"/Users/a/src/doc.md","stored_file":"项目文档/p1/doc.md"}]}"#.utf8), to: libA.appendingPathComponent("data/project-docs.json"))
        try Self.writeFile(Data("# 全景文档 V1\n".utf8), to: libA.appendingPathComponent("项目文档/p1/doc.md"))
        try Self.writeFile(pngData, to: libA.appendingPathComponent("项目文档/p1/arch.png"))

        try Self.writeFile(Data(#"{"schema_version":1,"projects":[],"questions":[]}"#.utf8), to: libB.appendingPathComponent("data/bank.json"))
        try Self.writeFile(Data(#"{"schema_version":1,"link_questions":false,"documents":[{"id":"d1","project_id":"p1","title":"全景","mode":"linked","source_path":"/Users/b/local/doc.md","stored_file":"项目文档/p1/doc.md"}]}"#.utf8), to: libB.appendingPathComponent("data/project-docs.json"))

        let suiteNameA = "way2offer.m4.testA.\(UUID().uuidString)"
        let suiteNameB = "way2offer.m4.testB.\(UUID().uuidString)"
        let prefsA = try #require(UserDefaults(suiteName: suiteNameA))
        let prefsB = try #require(UserDefaults(suiteName: suiteNameB))
        defer {
            prefsA.removePersistentDomain(forName: suiteNameA)
            prefsB.removePersistentDomain(forName: suiteNameB)
        }

        let storeA = QuotaStore(storageURL: root.appendingPathComponent("devA/Way2Offer.w2odata"), preferences: nil, widgetPublisher: SyncM4NoopWidgetPublisher())
        let interviewA = InterviewStore(preferences: prefsA)
        interviewA.connect(libA, remember: false)
        let syncA = SyncCoordinator(stateDir: root.appendingPathComponent("stateA", isDirectory: true), libraryDir: libA, helperURL: helperURL, useKeychain: false)
        syncA.attach(to: storeA, interviewStore: interviewA)
        defer { syncA.shutdown() }

        let storeB = QuotaStore(storageURL: root.appendingPathComponent("devB/Way2Offer.w2odata"), preferences: nil, widgetPublisher: SyncM4NoopWidgetPublisher())
        let interviewB = InterviewStore(preferences: prefsB)
        interviewB.connect(libB, remember: false)
        let syncB = SyncCoordinator(stateDir: root.appendingPathComponent("stateB", isDirectory: true), libraryDir: libB, helperURL: helperURL, useKeychain: false)
        syncB.attach(to: storeB, interviewStore: interviewB)
        defer { syncB.shutdown() }

        // 1. Connect Mac A -> Mac B joins and automatically reloads InterviewStore + receives PNG while keeping B's local source_path!
        let prevA = try await syncA.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m4-pass-99", deviceName: "Mac-A"))
        _ = try await syncA.confirmConnect(previewID: prevA.previewID)

        let prevB = try await syncB.previewConnect(SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m4-pass-99", deviceName: "Mac-B"))
        _ = try await syncB.confirmConnect(previewID: prevB.previewID, strategy: "replace_local")

        #expect(interviewB.questions.count == 1)
        #expect(interviewB.questions.first?.id == "DM-001")
        #expect(try Data(contentsOf: libB.appendingPathComponent("项目文档/p1/arch.png")) == pngData)
        #expect(interviewB.projectDocs.linkQuestions == false)
        #expect(interviewB.projectDocs.documents.first?.sourcePath == "/Users/b/local/doc.md")

        // 2. T07: .export-pending.json holds library publishing on Mac A; clearing it publishes atomically to Mac B!
        try Self.writeFile(Data(#"{"pending":true}"#.utf8), to: libA.appendingPathComponent("data/.export-pending.json"))
        try Self.writeFile(Data(#"{"schema_version":1,"projects":[{"id":"p1","name":"Demo","prefix":"DM","source_root":"/Users/a/src"}],"questions":[{"id":"DM-001","section":"项目","project_id":"p1","title":"架构演进","answer":"分层演进"},{"id":"BG-099","section":"八股","title":"面经新题","answer":"标准答案"}]}"#.utf8), to: libA.appendingPathComponent("data/bank.json"))
        await syncA.scanLibraryChanges()
        #expect(syncA.status.pendingVerification == true)
        #expect(syncA.status.state == "pending_verification")
        _ = try await syncB.syncNow()
        #expect(interviewB.questions.count == 1) // half-baked question did NOT leak!

        try fm.removeItem(at: libA.appendingPathComponent("data/.export-pending.json"))
        _ = try await syncA.syncNow()
        let runB = try await syncB.syncNow()
        #expect(runB.libraryChanged == true)
        #expect(interviewB.questions.count == 2)

        // 3. T10: Editing only doc.md uploads ONLY 1 object (zero re-upload of 64 KiB arch.png)!
        try Self.writeFile(Data("# 全景文档 V2\n".utf8), to: libA.appendingPathComponent("项目文档/p1/doc.md"))
        let runA2 = try await syncA.syncNow()
        #expect(runA2.objectsUploaded == 1)
        _ = try await syncB.syncNow()
        #expect(try String(contentsOf: libB.appendingPathComponent("项目文档/p1/doc.md"), encoding: .utf8) == "# 全景文档 V2\n")
    }
}
