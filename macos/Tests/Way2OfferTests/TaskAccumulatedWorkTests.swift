import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskAccumulatedWorkTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 17))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }

    @Test func sumsHistoricalAndLiveCompletedCountsAndUpdatesAfterUndoAndBackfill() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: start)
        var draft = TaskDraft(); draft.title = "算法"; draft.amount = "3"
        store.addTask(draft, now: start)
        let id = store.tasks[0].id
        store.setProgress(id, value: 5)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 5)
        store.advanceDay(to: day(1))
        store.setProgress(id, value: 4)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 9)
        store.setProgress(id, value: 2)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 7)
        store.advanceDay(to: day(2))
        #expect(store.supplementProgress(on: day(1), amounts: [id: 6], now: day(2)))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 11)
        #expect(store.data.accumulatedWork(for: id).activeDays == 2)
    }

    @Test func includesRetainedProgressAfterArchiveOrDeleteButDoesNotDoubleCount() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: start)
        var draft = TaskDraft(); draft.title = "算法"
        store.addTask(draft, now: start)
        let id = store.tasks[0].id
        store.setProgress(id, value: 4)
        #expect(store.stopLearning(id, as: .finished, now: start))
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 4)
        store.deleteTask(id)
        #expect(store.data.accumulatedWork(for: id).totalsByUnit.first?.total == 4)
    }

    @Test func distinctTaskIdentifiersAndMinutesKeepTheirOwnUnits() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil, now: start)
        var count = TaskDraft(); count.title = "算法"; store.addTask(count, now: start)
        let countID = store.tasks[0].id
        var minutes = TaskDraft(); minutes.title = "Java"; minutes.selectUnit(.minutes); store.addTask(minutes, now: start)
        let minuteID = store.tasks[1].id
        store.setProgress(countID, value: 8); store.setProgress(minuteID, value: 45)
        #expect(store.data.accumulatedWork(for: countID).totalsByUnit.first?.total == 8)
        #expect(store.data.accumulatedWork(for: minuteID).totalsByUnit.first?.total == 45)
        #expect(store.data.accumulatedWork(for: minuteID).days.first?.unit == .minutes)
    }
}
