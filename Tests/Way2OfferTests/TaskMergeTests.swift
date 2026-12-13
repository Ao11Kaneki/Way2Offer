import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct TaskMergeTests {
    private func workspace() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferMerge-\(UUID())", isDirectory: true)
    }

    @Test func mergeKeepPrimaryRetainsSecondaryTodayProgress() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Calendar.current.startOfDay(for: Date())
        let url = folder.appendingPathComponent("Way2Offer.json")
        let store = QuotaStore(storageURL: url, preferences: nil, now: now)

        var draftA = TaskDraft(); draftA.title = "Task A"; draftA.amount = "3"
        var draftB = TaskDraft(); draftB.title = "Task B"; draftB.amount = "4"
        store.addTask(draftA, now: now)
        store.addTask(draftB, now: now)
        let idA = store.tasks[0].id
        let idB = store.tasks[1].id

        store.setProgress(idA, value: 2)
        store.setProgress(idB, value: 3)
        #expect(store.saveNote(for: idA, content: "Note A", on: now, now: now))

        var mergeDraft = TaskDraft(task: store.tasks[0])
        mergeDraft.title = "Merged AB"
        let mergedID = store.mergeTasks(idA, with: idB, draft: mergeDraft, historySource: .keepPrimary, now: now)

        #expect(mergedID == idA)
        #expect(store.tasks.count == 1)
        #expect(store.tasks[0].id == idA)
        #expect(store.tasks[0].title == "Merged AB")
        #expect(store.tasks[0].completed == 2)
        #expect(store.note(for: idA, on: now)?.content == "Note A")

        let todayRows = store.data.currentLearningRecord().tasks
        #expect(todayRows.contains(where: { $0.id == idA && $0.completed == 2 }))
        #expect(todayRows.contains(where: { $0.id == idB && $0.completed == 3 }))
        #expect(QuotaStore(storageURL: url, preferences: nil, now: now).data == store.data)
    }

    @Test func mergeKeepSecondaryPreservesSecondaryIdentity() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Calendar.current.startOfDay(for: Date())
        let day1 = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let store = QuotaStore(storageURL: folder.appendingPathComponent("Way2Offer.json"), preferences: nil, now: day1)

        var draftA = TaskDraft(); draftA.title = "Task A"
        var draftB = TaskDraft(); draftB.title = "Task B"; draftB.amount = "5"
        store.addTask(draftA, now: day1)
        store.addTask(draftB, now: day1)
        let idA = store.tasks[0].id
        let idB = store.tasks[1].id
        store.setProgress(idB, value: 4)
        store.advanceDay(to: now)
        store.setProgress(idB, value: 2)

        var mergeDraft = TaskDraft(task: store.tasks[1])
        mergeDraft.title = "Keep B"
        let mergedID = store.mergeTasks(idA, with: idB, draft: mergeDraft, historySource: .keepSecondary, now: now)

        #expect(mergedID == idB)
        #expect(store.tasks.count == 1)
        #expect(store.tasks[0].id == idB)
        #expect(store.tasks[0].completed == 2)
        #expect(store.tasks[0].carryOver == 1)
        #expect(store.accumulatedWork(for: idB).days.count == 2)
    }

    @Test func mergeCombineBothMergesHistoryNotesProgressAndConversions() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let day0 = Calendar.current.startOfDay(for: Date())
        let dayMinus2 = Calendar.current.date(byAdding: .day, value: -2, to: day0)!
        let dayMinus1 = Calendar.current.date(byAdding: .day, value: -1, to: day0)!
        let url = folder.appendingPathComponent("Way2Offer.json")
        let store = QuotaStore(storageURL: url, preferences: nil, now: dayMinus2)

        let opt1 = TaskOption(title: "Read")
        let opt2 = TaskOption(title: "Practice")
        var draftA = TaskDraft()
        draftA.title = "Algo"; draftA.amount = "3"; draftA.optionsEnabled = true; draftA.options = [opt1, opt2]
        store.addTask(draftA, now: dayMinus2)
        let idA = store.tasks[0].id
        store.setOptionProgress(idA, optionValues: [opt1.id: 2, opt2.id: 1])
        #expect(store.saveNote(for: idA, content: "Day -2 A", on: dayMinus2, now: dayMinus2))

        store.advanceDay(to: dayMinus1)
        let opt3 = TaskOption(title: "Review")
        let opt4 = TaskOption(title: "Quiz")
        var draftB = TaskDraft()
        draftB.title = "System"; draftB.amount = "2"; draftB.optionsEnabled = true; draftB.options = [opt3, opt4]
        store.addTask(draftB, now: dayMinus1)
        let idB = store.tasks[1].id
        store.setProgress(idA, value: 1)
        store.setOptionProgress(idB, optionValues: [opt3.id: 2])
        #expect(store.saveNote(for: idA, content: "Day -1 A", on: dayMinus1, now: dayMinus1))
        #expect(store.saveNote(for: idB, content: "Day -1 B", on: dayMinus1, now: dayMinus1))

        store.advanceDay(to: day0)
        store.setOptionProgress(idA, optionValues: [opt1.id: 2])
        store.setOptionProgress(idB, optionValues: [opt3.id: 1])
        #expect(store.updateWorkspace { data in
            data.taskWorkConversions = [TaskWorkConversion(
                taskID: idB, throughDay: dayMinus1,
                source: TaskWorkUnitTotal(unit: .minutes, countUnit: nil, total: 30),
                unit: .count, countUnit: nil, convertedTotal: 3
            )]
            data.taskLifecycleRecords = [TaskLifecycleRecord(task: data.tasks[1], action: .paused, date: dayMinus1)]
            return true
        })

        var mergeDraft = TaskDraft(task: store.tasks[0])
        mergeDraft.title = "Combined Study"
        mergeDraft.optionsEnabled = true
        mergeDraft.options = WorkspaceData.mergedOptions(primary: store.tasks[0].options, secondary: store.tasks[1].options)!
        let mergedID = store.mergeTasks(idA, with: idB, draft: mergeDraft, historySource: .combineBoth, now: day0)

        #expect(mergedID == idA)
        #expect(store.tasks.count == 1)
        #expect(store.tasks[0].completed == 3)
        #expect(store.tasks[0].carryOver == 2)
        #expect(store.tasks[0].completed(for: opt1.id) == 2)
        #expect(store.tasks[0].completed(for: opt3.id) == 1)
        #expect(store.accumulatedWork(for: idA).days.count == 3)
        #expect(store.note(for: idA, on: dayMinus2)?.content == "Day -2 A")
        let mergedDayMinus1Note = store.note(for: idA, on: dayMinus1)?.content ?? ""
        #expect(mergedDayMinus1Note.contains("Day -1 A"))
        #expect(mergedDayMinus1Note.contains("Day -1 B"))
        #expect(store.data.taskWorkConversions?.allSatisfy { $0.taskID == idA } == true)
        #expect(store.data.taskLifecycleRecords?.allSatisfy { $0.taskID == idA } == true)
        #expect(QuotaStore(storageURL: url, preferences: nil, now: day0).data == store.data)
    }

    @Test func mergeCombineBothDifferentUnitsOnSameDayAvoidsDuplicateIDs() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let dayMinus1 = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!
        let day0 = Calendar.current.date(byAdding: .day, value: 1, to: dayMinus1)!
        let store = QuotaStore(storageURL: folder.appendingPathComponent("Way2Offer.json"), preferences: nil, now: dayMinus1)

        var draftA = TaskDraft(); draftA.title = "Problems"; draftA.unit = .count; draftA.amount = "3"
        var draftB = TaskDraft(); draftB.title = "Reading"; draftB.unit = .minutes; draftB.amount = "30"
        store.addTask(draftA, now: dayMinus1)
        store.addTask(draftB, now: dayMinus1)
        let idA = store.tasks[0].id
        let idB = store.tasks[1].id
        store.setProgress(idA, value: 2)
        store.setProgress(idB, value: 20)
        store.advanceDay(to: day0)

        var mergeDraft = TaskDraft(task: store.tasks[0])
        mergeDraft.title = "Combined Mixed"
        let mergedID = store.mergeTasks(idA, with: idB, draft: mergeDraft, historySource: .combineBoth, now: day0)

        #expect(mergedID == idA)
        let pastRows = store.data.dayRecords?[WorkspaceData.dayKey(dayMinus1)]?.tasks ?? []
        #expect(pastRows.count == 2)
        #expect(Set(pastRows.map(\.id)).count == 2)
    }

    @Test func mergeFreshStartsCleanAndRetainsTodayRecords() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Calendar.current.startOfDay(for: Date())
        let store = QuotaStore(storageURL: folder.appendingPathComponent("Way2Offer.json"), preferences: nil, now: now)

        var draftA = TaskDraft(); draftA.title = "Task A"
        var draftB = TaskDraft(); draftB.title = "Task B"
        store.addTask(draftA, now: now)
        store.addTask(draftB, now: now)
        let idA = store.tasks[0].id
        let idB = store.tasks[1].id
        store.setProgress(idA, value: 2)
        store.setProgress(idB, value: 1)

        var freshDraft = TaskDraft()
        freshDraft.title = "Brand New"
        freshDraft.amount = "5"
        let mergedID = store.mergeTasks(idA, with: idB, draft: freshDraft, historySource: .fresh, now: now)

        #expect(mergedID != nil)
        #expect(mergedID != idA && mergedID != idB)
        #expect(store.tasks.count == 1)
        #expect(store.tasks[0].completed == 0)
        #expect(store.tasks[0].carryOver == 0)
        let todayRows = store.data.currentLearningRecord().tasks
        #expect(todayRows.contains(where: { $0.id == idA && $0.completed == 2 }))
        #expect(todayRows.contains(where: { $0.id == idB && $0.completed == 1 }))
    }

    @Test func mergedOptionsDeduplicatesAndRespectsLimit() {
        let a = [TaskOption(title: "Interview"), TaskOption(title: "Memorize")]
        let b = [TaskOption(title: " interview "), TaskOption(title: "Coding")]
        let merged = WorkspaceData.mergedOptions(primary: a, secondary: b)
        #expect(merged?.map(\.title) == ["Interview", "Memorize", "Coding"])

        let six = (1...6).map { TaskOption(title: "Opt \($0)") }
        let three = (7...9).map { TaskOption(title: "Opt \($0)") }
        #expect(WorkspaceData.mergedOptions(primary: six, secondary: three) == nil)
    }

    @Test func mergePreservesExplicitPhaseBindingsAcrossModes() throws {
        let folder = workspace()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 9))!
        let store = QuotaStore(storageURL: folder.appendingPathComponent("Way2Offer.json"), preferences: nil, now: now)

        let phase1 = try #require(store.addGoalPhase(name: "冲刺"))
        let phase2 = try #require(store.addGoalPhase(name: "复盘"))
        var dA = TaskDraft(); dA.title = "A"; dA.amount = "1"; dA.phaseIDs = [phase1]
        var dB = TaskDraft(); dB.title = "B"; dB.amount = "1"; dB.phaseIDs = [phase2]
        store.addTask(dA, now: now)
        store.addTask(dB, now: now)
        let idA = store.tasks[0].id, idB = store.tasks[1].id

        var mergedDraft = TaskDraft(task: store.tasks[0])
        mergedDraft.title = "AB"
        mergedDraft.phaseIDs = [phase1, phase2]
        let mergedID = try #require(store.mergeTasks(idA, with: idB, draft: mergedDraft, historySource: .combineBoth, now: now))
        let mergedTask = try #require(store.tasks.first { $0.id == mergedID })
        #expect(mergedTask.phaseIDs == [phase1, phase2])
    }
}
