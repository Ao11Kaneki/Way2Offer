import Foundation
import Testing
@testable import Way2Offer

private struct SyncM3NoopWidgetPublisher: WidgetPublishing {
    func publish(_ workspace: WorkspaceData) throws {}
}

struct SyncM3EndToEndTests {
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
    @Test func macFullWorkspaceQuickNotesConflictResolveAndCrossDayWidgetT05() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Way2Offer-M3-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let helperURL = try Self.resolveOrBuildHelper(in: root)
        let syncFolder = root.appendingPathComponent("SharedM3Folder", isDirectory: true)
        try fm.createDirectory(at: syncFolder, withIntermediateDirectories: true)

        let cal = Calendar.current
        let day1 = cal.startOfDay(for: Date())
        let day2 = try #require(cal.date(byAdding: .day, value: 1, to: day1))
        let day1Key = WorkspaceData.dayKey(day1)

        var seedWS = try SyncCanonicalCodec.decodeWorkspaceJSON(Data(contentsOf: Self.fixtureURL))
        seedWS.currentDay = day1
        seedWS.language = .chinese
        let goalID = try #require(seedWS.selectedGoalID)
        let taskID = try #require(UUID(uuidString: "55555555-5555-4555-8555-555555555555"))
        if let idx = seedWS.tasks.firstIndex(where: { $0.id == taskID }) {
            seedWS.tasks[idx].completed = 3
            seedWS.tasks[idx].carryOver = 0
            seedWS.tasks[idx].optionCompleted = nil
            seedWS.tasks[idx].advanceSent = nil
            seedWS.tasks[idx].advanceCredit = nil
            seedWS.tasks[idx].advanceDate = nil
            seedWS.tasks[idx].activeAdvance = nil
        }

        let w2oA = root.appendingPathComponent("devA/Way2Offer.w2odata")
        try LocalWorkspaceRepository().write(seedWS, to: w2oA)
        let storeA = QuotaStore(storageURL: w2oA, preferences: nil, now: day1, widgetPublisher: SyncM3NoopWidgetPublisher())
        let notesA = QuickNoteStore(storageURL: root.appendingPathComponent("devA/quick-notes.json"))
        let stateA = root.appendingPathComponent("stateA", isDirectory: true)
        let syncA = SyncCoordinator(stateDir: stateA, helperURL: helperURL, useKeychain: false)
        syncA.attach(to: storeA, noteStore: notesA)

        let w2oB = root.appendingPathComponent("devB/Way2Offer.w2odata")
        var emptyB = WorkspaceData()
        emptyB.currentDay = day1
        emptyB.language = .english
        try LocalWorkspaceRepository().write(emptyB, to: w2oB)
        let storeB = QuotaStore(storageURL: w2oB, preferences: nil, now: day1, widgetPublisher: SyncM3NoopWidgetPublisher())
        let notesB = QuickNoteStore(storageURL: root.appendingPathComponent("devB/quick-notes.json"))
        let syncB = SyncCoordinator(stateDir: root.appendingPathComponent("stateB", isDirectory: true), helperURL: helperURL, useKeychain: false)
        syncB.attach(to: storeB, noteStore: notesB)
        defer { syncB.shutdown() }

        let inA = SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m3-pass-99", deviceName: "Mac-A")
        let prevA = try await syncA.previewConnect(inA)
        _ = try await syncA.confirmConnect(previewID: prevA.previewID)

        let inB = SyncConnectInput(provider: "folder", folderPath: syncFolder.path, passphrase: "mac-m3-pass-99", deviceName: "Mac-B")
        let prevB = try await syncB.previewConnect(inB)
        _ = try await syncB.confirmConnect(previewID: prevB.previewID, strategy: "replace_local")
        #expect(storeB.language == .english)

        // 1. Workspace full entities (Category + RestDay) + QuickNote sync to Mac B while preserving B's language.
        storeA.addCategory("分布式系统")
        let note = notesA.createNote(title: "八股便签", content: "L1\nL2\nL3", dayKey: day1Key, now: day1)
        _ = try await syncA.syncNow()
        _ = try await syncB.syncNow()
        #expect(storeB.categories.contains(where: { $0.name == "分布式系统" }))
        #expect(notesB.note(id: note.id)?.content == "L1\nL2\nL3")
        #expect(storeB.language == .english)

        // 2. T02: Language change on B produces ZERO pending ops.
        storeB.setLanguage(.chinese)
        storeB.setLanguage(.english)
        await syncB.flushPendingOperations()
        #expect(syncB.status.pendingCount == 0)

        // 3. QuickNote disjoint auto-merge + overlapping conflict + resolveConflict.
        notesA.updateNote(id: note.id, content: "L1-A\nL2\nL3", now: day1)
        notesA.flushPendingSave()
        notesB.updateNote(id: note.id, content: "L1\nL2\nL3-B", now: day1)
        notesB.flushPendingSave()
        _ = try await syncA.syncNow()
        _ = try await syncB.syncNow()
        _ = try await syncA.syncNow()
        #expect(notesA.note(id: note.id)?.content == "L1-A\nL2\nL3-B")
        #expect(notesB.note(id: note.id)?.content == "L1-A\nL2\nL3-B")
        #expect(syncA.conflicts.isEmpty)

        notesA.updateNote(id: note.id, content: "L1-A\nL2-A\nL3-B", now: day1)
        notesA.flushPendingSave()
        notesB.updateNote(id: note.id, content: "L1-A\nL2-B\nL3-B", now: day1)
        notesB.flushPendingSave()
        _ = try await syncA.syncNow()
        _ = try await syncB.syncNow()
        _ = try await syncA.syncNow()
        #expect(syncA.conflicts.count == 1)
        let cid = try #require(syncA.conflicts.first?.conflictID)
        let varsDict = try #require(JSONSerialization.jsonObject(with: Data(syncA.conflicts[0].variants.utf8)) as? [String: Any])
        let pickKey = try #require(varsDict.keys.sorted().first)
        try await syncA.resolveConflict(conflictID: cid, variantKey: pickKey)
        _ = try await syncA.syncNow()
        _ = try await syncB.syncNow()
        #expect(syncA.conflicts.isEmpty && syncB.conflicts.isEmpty)
        #expect(notesA.note(id: note.id)?.content == notesB.note(id: note.id)?.content)

        // 4. T05: Widget +1 on Day 1 -> process restart -> cross-day rollover on both -> converge without drift!
        let widgetDir = root.appendingPathComponent("WidgetContainer", isDirectory: true)
        try fm.createDirectory(at: widgetDir, withIntermediateDirectories: true)
        try WidgetGoalCatalog(workspace: storeA.data, now: day1).write(to: widgetDir)
        let enqueued = try WidgetActionQueue.enqueue(.increment, goalID: goalID, taskID: taskID, day: day1Key, in: widgetDir)
        #expect(enqueued)
        syncA.shutdown() // simulate Mac A exiting before consuming widget queue

        // Mac B rolls over to Day 2 first (day1 completed=3/10 -> day2 carryOver=7).
        storeB.advanceDay(to: day2)
        _ = try await syncB.syncNow()

        // Mac A restarts on Day 2: consumes persisted Day 1 widget opID, rolls to Day 2, re-attaches SyncCoordinator!
        let storeA2 = QuotaStore(storageURL: w2oA, preferences: nil, now: day1, widgetPublisher: SyncM3NoopWidgetPublisher())
        #expect(storeA2.importPendingWidgetActions(from: widgetDir, now: day2))
        storeA2.advanceDay(to: day2)
        let syncA2 = SyncCoordinator(stateDir: stateA, helperURL: helperURL, useKeychain: false)
        syncA2.memorySecrets[SyncCoordinator.acctPassphrase] = "mac-m3-pass-99"
        syncA2.attach(to: storeA2, noteStore: notesA)
        defer { syncA2.shutdown() }

        _ = try await syncA2.syncNow()
        _ = try await syncB.syncNow()
        _ = try await syncA2.syncNow()

        #expect(storeA2.data.dayRecords?[day1Key]?.tasks.first(where: { $0.id == taskID })?.completed == 4)
        #expect(storeB.data.dayRecords?[day1Key]?.tasks.first(where: { $0.id == taskID })?.completed == 4)
        #expect(storeA2.tasks.first(where: { $0.id == taskID })?.carryOver == 6)
        #expect(storeB.tasks.first(where: { $0.id == taskID })?.carryOver == 6)
        #expect(storeA2.tasks.first(where: { $0.id == taskID })?.completed == 0)
        #expect(storeB.tasks.first(where: { $0.id == taskID })?.completed == 0)
    }
}
