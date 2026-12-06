import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskOrderMenuTests {
    @Test func menuMovesPersistAndPreserveFilteredTaskSlots() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaOrder-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil)
        for title in ["A", "Hidden", "B", "C"] {
            var draft = TaskDraft(); draft.title = title; store.addTask(draft)
        }
        let ids = store.tasks.map(\.id)
        #expect(store.moveTaskInOrder(ids[3], direction: .top, visibleIDs: [ids[0], ids[2], ids[3]]))
        #expect(store.tasks.map(\.id) == [ids[3], ids[1], ids[0], ids[2]])
        #expect(store.moveTaskInOrder(ids[3], direction: .down, visibleIDs: [ids[3], ids[0], ids[2]]))
        #expect(store.tasks.map(\.id) == [ids[0], ids[1], ids[3], ids[2]])
        #expect(store.moveTaskInOrder(ids[2], direction: .up, visibleIDs: [ids[0], ids[3], ids[2]]))
        #expect(store.tasks.map(\.id) == [ids[0], ids[1], ids[2], ids[3]])
        #expect(store.moveTaskInOrder(ids[0], direction: .bottom, visibleIDs: [ids[0], ids[2], ids[3]]))
        #expect(store.tasks.map(\.id) == [ids[2], ids[1], ids[3], ids[0]])
        let restored = QuotaStore(storageURL: folder, preferences: nil)
        #expect(restored.tasks == store.tasks)
        #expect(!store.moveTaskInOrder(ids[2], direction: .up, visibleIDs: [ids[2], ids[3], ids[0]]))
        #expect(!store.moveTaskInOrder(ids[0], direction: .bottom, visibleIDs: [ids[2], ids[3], ids[0]]))
        #expect(!store.moveTaskInOrder(UUID(), direction: .top, visibleIDs: ids))
    }
}
