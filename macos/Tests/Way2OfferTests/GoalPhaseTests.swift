import Foundation
import Testing
@testable import Way2Offer

private final class GoalPhaseMemoryRepository: WorkspaceRepository {
    var workspace: WorkspaceData?
    func load(from url: URL) throws -> WorkspaceData? { workspace }
    func write(_ data: WorkspaceData, to url: URL) throws { workspace = data }
}

@MainActor
struct GoalPhaseTests {
    private var start: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 1))! }
    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: start)! }

    private func makeStore() -> QuotaStore {
        QuotaStore(storageURL: URL(fileURLWithPath: "/tmp/goal-phase-test-unused.json"),
                   preferences: nil, now: start, repository: GoalPhaseMemoryRepository())
    }

    @Test func offPhaseTasksSkipCarryoverAndDoNotCauseMissed() throws {
        let store = makeStore()
        let studyID = try #require(store.addGoalPhase(name: "学习中", activate: true, now: start))
        let internID = try #require(store.addGoalPhase(name: "实习中", activate: false, now: start))

        var codeTop = TaskDraft()
        codeTop.title = "CodeTop"; codeTop.amount = "3"; codeTop.phaseIDs = [studyID]; codeTop.date = start
        store.addTask(codeTop, now: start)

        var internLog = TaskDraft()
        internLog.title = "实习复盘"; internLog.amount = "1"; internLog.phaseIDs = [internID]; internLog.date = start
        store.addTask(internLog, now: start)

        // Day 0 in "学习中": finish 1 of 3 CodeTop -> 2 carryover next day.
        let codeTopID = store.tasks[0].id
        let internLogID = store.tasks[1].id
        store.setProgress(codeTopID, value: 1)
        store.advanceDay(to: day(1))
        #expect(store.tasks.first { $0.id == codeTopID }?.carryOver == 2)
        #expect(store.tasks.first { $0.id == internLogID }?.carryOver == 0)

        // Day 1: switch to "实习中", finish 实习复盘 only -> day is complete, CodeTop does not add fresh debt.
        #expect(store.activateGoalPhase(internID, now: day(1)))
        #expect(store.baseline(on: day(1)).map(\.id) == [internLogID])
        store.setProgress(internLogID, value: 1)
        #expect(store.status(on: day(1)) == .complete)
        store.advanceDay(to: day(2))

        // CodeTop keeps old carryover (2), does not add fresh 3.
        #expect(store.status(on: day(1)) == .complete)
        #expect(store.tasks.first { $0.id == codeTopID }?.carryOver == 2)
        #expect(store.tasks.first { $0.id == internLogID }?.carryOver == 0)
    }

    @Test func completingStudyTaskDuringInternshipIncrementsBothTotalAndStudyPhaseDays() throws {
        let store = makeStore()
        let studyID = try #require(store.addGoalPhase(name: "学习中", activate: true, now: start))
        let internID = try #require(store.addGoalPhase(name: "实习中", activate: true, now: start))

        var codeTop = TaskDraft()
        codeTop.title = "CodeTop"; codeTop.amount = "2"; codeTop.phaseIDs = [studyID]; codeTop.date = start
        store.addTask(codeTop, now: start)

        var internLog = TaskDraft()
        internLog.title = "实习复盘"; internLog.amount = "1"; internLog.phaseIDs = [internID]; internLog.date = start
        store.addTask(internLog, now: start)

        let codeTopID = store.tasks[0].id
        let internLogID = store.tasks[1].id

        // Day 0 in "实习中": only complete CodeTop (belongs to "学习中").
        store.setProgress(codeTopID, value: 1)
        #expect(store.data.studiedDayCount == 1)
        #expect(store.data.studiedDayCount(for: studyID) == 1)
        #expect(store.data.studiedDayCount(for: internID) == 0)

        // Advance to Day 1, complete 实习复盘 + CodeTop.
        store.advanceDay(to: day(1))
        store.setProgress(internLogID, value: 1)
        store.setProgress(codeTopID, value: 2)
        #expect(store.data.studiedDayCount == 2)
        #expect(store.data.studiedDayCount(for: studyID) == 2)
        #expect(store.data.studiedDayCount(for: internID) == 1)
    }

    @Test func phaseLifecycleRenameEndReopenDeleteAndJournal() throws {
        let store = makeStore()
        let p1 = try #require(store.addGoalPhase(name: "学习中", activate: true, now: start))
        let p2 = try #require(store.addGoalPhase(name: "实习中", activate: true, now: day(2)))
        #expect(store.activePhase?.id == p2)
        #expect(store.renameGoalPhase(p2, name: "后端实习"))
        #expect(store.activePhase?.name == "后端实习")
        #expect(!store.renameGoalPhase(p2, name: "学习中")) // duplicate rejected

        // End active phase -> falls back to remaining non-ended phase.
        #expect(store.endGoalPhase(p2, now: day(5)))
        let ended = try #require(store.goalPhases.first { $0.id == p2 })
        #expect(ended.isEnded)
        #expect(ended.endedAt == day(5))
        #expect(store.activePhase?.id == p1)

        // Goal journal records phase changes and endings.
        let records = store.activeGoal?.records ?? []
        #expect(records.contains { $0.kind == .phaseChanged })
        #expect(records.contains { $0.kind == .phaseEnded && $0.content == "后端实习" })

        // Reopen and delete cleans up task phaseIDs.
        var draft = TaskDraft()
        draft.title = "实习任务"; draft.phaseIDs = [p2]; draft.date = day(5)
        store.addTask(draft, now: day(5))
        #expect(store.reopenGoalPhase(p2, activate: true, now: day(6)))
        #expect(store.activePhase?.id == p2)
        #expect(store.deleteGoalPhase(p2, now: day(6)))
        #expect(store.tasks.first?.phaseIDs == nil)
    }

    @Test func widgetFiltersToCurrentPhaseAndExposesPhaseName() throws {
        let store = makeStore()
        let studyID = try #require(store.addGoalPhase(name: "学习中", activate: true, now: start))
        let internID = try #require(store.addGoalPhase(name: "实习中", activate: true, now: start))

        var studyTask = TaskDraft()
        studyTask.title = "CodeTop"; studyTask.phaseIDs = [studyID]; studyTask.date = start
        store.addTask(studyTask, now: start)

        var internTask = TaskDraft()
        internTask.title = "实习复盘"; internTask.phaseIDs = [internID]; internTask.date = start
        store.addTask(internTask, now: start)

        var generalTask = TaskDraft()
        generalTask.title = "通用阅读"; generalTask.date = start
        store.addTask(generalTask, now: start)

        let catalog = WidgetGoalCatalog(workspace: store.data, now: start)
        let snapshot = try #require(catalog.goals.first)
        #expect(snapshot.activePhaseName == "实习中")
        #expect(snapshot.tasks(on: start).map(\.title) == ["实习复盘", "通用阅读"])
    }

    @Test func defaultStudyPhaseMigratesExistingHistoryAndTasks() throws {
        var data = WorkspaceData()
        data.currentDay = start
        data.tasks = [LearningTask(title: "CodeTop", unit: .count, target: 2, createdAt: start, completed: 2)]
        data.advanceDay(to: day(1))
        data.tasks[0].completed = 2
        data.advanceDay(to: day(2))
        #expect(data.goalPhases == nil)

        let migrated = data.ensureDefaultStudyPhase(createdAt: start)
        #expect(migrated)
        let phase = try #require(data.activePhase)
        #expect(phase.name == "学习中")
        #expect(phase.startedAt == start)
        #expect(data.tasks[0].phaseIDs == [phase.id])

        let stats = data.phaseStats(for: phase.id)
        #expect(stats.studiedDays == 2)
        #expect(stats.met == 2)
        #expect(stats.boundTaskCount == 1)
    }

    @Test func phaseNoteCreationUpdateClearingAndLegacyDecoding() throws {
        let now = Date()
        var data = WorkspaceData(currentDay: now)
        let created = data.addPhase(name: "学习中", note: "  冲刺秋招  ", now: now)
        let id = try #require(created)
        #expect(data.activePhase?.trimmedNote == "冲刺秋招")

        let updated = data.updatePhase(id, name: "实习中", note: "字节后端")
        #expect(updated)
        #expect(data.activePhase?.name == "实习中")
        #expect(data.activePhase?.trimmedNote == "字节后端")

        let cleared = data.updatePhaseNote(id, note: "   ")
        #expect(cleared)
        #expect(data.activePhase?.note == nil)
        #expect(data.activePhase?.trimmedNote == nil)

        let tooLong = data.updatePhaseNote(id, note: String(repeating: "a", count: 61))
        #expect(!tooLong)

        let legacyJSON = #"{"id":"11111111-1111-1111-1111-111111111111","name":"旧状态","intervals":[]}"#
        let decoded = try JSONDecoder().decode(GoalPhase.self, from: Data(legacyJSON.utf8))
        #expect(decoded.name == "旧状态")
        #expect(decoded.note == nil)
    }
}
