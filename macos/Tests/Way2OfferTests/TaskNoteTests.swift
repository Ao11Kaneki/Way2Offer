import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskNoteTests {
    @Test func notesArePerDayEditableAndSurviveRolloverPauseAndDeletion() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaNotes-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        let next = Calendar.current.date(byAdding: .day, value: 1, to: now)!
        let store = QuotaStore(storageURL: folder, preferences: nil, now: now)
        var draft = TaskDraft(); draft.title = "Java"
        store.addTask(draft, now: now)
        let id = try #require(store.tasks.first?.id)
        store.setProgress(id, value: 3)
        let completed = store.tasks[0].completed
        #expect(store.saveNote(for: id, content: "  学到第 8 节\n集合类型  ", on: now, now: now))
        let noteID = try #require(store.note(for: id, on: now)?.id)
        #expect(store.note(for: id, on: now)?.content == "学到第 8 节\n集合类型")
        #expect(store.saveNote(for: id, content: "学到第 9 节", on: now, now: now))
        #expect(store.note(for: id, on: now)?.id == noteID)
        #expect(store.taskNotes.count == 1)
        #expect(store.tasks[0].completed == completed)
        store.advanceDay(to: next)
        #expect(store.note(for: id, on: next) == nil)
        #expect(store.saveNote(for: id, content: "开始学习泛型", on: next, now: next))
        #expect(store.stopLearning(id, as: .paused, now: next))
        let restored = QuotaStore(storageURL: folder, preferences: nil, now: next)
        #expect(restored.taskNotes == store.taskNotes)
        #expect(restored.note(for: id, on: now)?.content == "学到第 9 节")
        #expect(restored.saveNote(for: id, content: "  ", on: next, now: next))
        #expect(restored.note(for: id, on: next) == nil)
        restored.deleteTask(id)
        #expect(restored.taskNotes.count == 1)
        #expect(restored.taskNotes[0].title == "Java")
    }

    @Test func noteValidationAndLegacyCompatibility() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaNotes-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil)
        var draft = TaskDraft(); draft.title = "Study"; store.addTask(draft)
        let id = store.tasks[0].id
        #expect(!store.saveNote(for: UUID(), content: "missing"))
        #expect(!store.saveNote(for: id, content: String(repeating: "A", count: 10_001)))
        #expect(store.saveNote(for: id, content: ""))
        #expect(store.taskNotes.isEmpty)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(store.data)) as? [String: Any])
        object.removeValue(forKey: "taskNotes")
        let legacy = try JSONDecoder().decode(WorkspaceData.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.taskNotes == nil)
    }
}
