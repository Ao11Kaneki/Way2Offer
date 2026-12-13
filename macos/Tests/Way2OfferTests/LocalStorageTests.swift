import Foundation
import Testing
@testable import Way2Offer

struct LocalStorageTests {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferStorage-\(UUID())") }

    @Test func compressedStorageRoundTripsAllRecordsAndRejectsCorruptData() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Way2Offer.w2odata")
        var workspace = WorkspaceData()
        workspace.tasks = [LearningTask(title: "测试中文", unit: .count, target: 3, goalTarget: 5)]
        let day = workspace.currentDay
        workspace.advanceDay(to: Calendar.current.date(byAdding: .day, value: 1, to: day)!)
        workspace.setNote(taskID: workspace.tasks[0].id, title: "测试中文", content: "中文\nEmoji 🚀", on: day, now: day)
        let repository = LocalWorkspaceRepository()
        try repository.write(workspace, to: url)
        #expect(try repository.load(from: url) == workspace)
        try Data("corrupt".utf8).write(to: url)
        #expect(throws: (any Error).self) { try repository.load(from: url) }
    }

    @Test func fiveYearsOfHistoryUseLessDiskAndWidgetMemoryWithoutLosingRecords() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let calendar = Calendar.current
        var workspace = WorkspaceData()
        workspace.currentDay = calendar.date(from: DateComponents(year: 2021, month: 1, day: 1))!
        workspace.tasks = (0..<10).map { LearningTask(title: "Learning task \($0)", unit: $0 == 0 ? .minutes : .count,
                                                    target: $0 == 0 ? 30 : 3, goalTarget: $0 == 0 ? 40 : 5,
                                                    createdAt: workspace.currentDay) }
        for _ in 0..<1826 {
            for index in workspace.tasks.indices { workspace.tasks[index].completed = workspace.tasks[index].totalTarget }
            workspace.advanceDay(to: calendar.date(byAdding: .day, value: 1, to: workspace.currentDay)!)
        }
        let json = try JSONEncoder().encode(workspace)
        let url = folder.appendingPathComponent("Way2Offer.w2odata")
        let repository = LocalWorkspaceRepository()
        let clock = ContinuousClock()
        let writeStart = clock.now
        try repository.write(workspace, to: url)
        let writeTime = writeStart.duration(to: clock.now)
        let readStart = clock.now
        #expect(try repository.load(from: url) == workspace)
        let readTime = readStart.duration(to: clock.now)
        let packed = try Data(contentsOf: url)
        let widget = try JSONEncoder().encode(WidgetWorkspace.displaySnapshot(workspace))
        #expect(packed.count < json.count / 3)
        #expect(widget.count < json.count / 20)
        print("Storage sample: 10 tasks × 1826 days; JSON \(json.count) bytes, LZFSE \(packed.count) bytes, widget \(widget.count) bytes; write \(writeTime), read \(readTime)")
    }

    @MainActor @Test func storeRelocationUsesCompactFormatAndProtectsExistingData() throws {
        let folder = folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source")
        var workspace = WorkspaceData(); workspace.language = .english
        try LocalWorkspaceRepository().write(workspace, to: source.appendingPathComponent("Way2Offer.w2odata"))
        let store = QuotaStore(storageURL: source.appendingPathComponent("Way2Offer.w2odata"), preferences: nil)
        #expect(store.storageURL.lastPathComponent == "Way2Offer.w2odata")
        #expect(store.language == .english)
        let destination = folder.appendingPathComponent("destination")
        try store.relocate(to: destination)
        #expect(try LocalWorkspaceRepository().load(from: store.storageURL) == store.data)
        #expect(throws: (any Error).self) { try store.relocate(to: source) }
    }
}
