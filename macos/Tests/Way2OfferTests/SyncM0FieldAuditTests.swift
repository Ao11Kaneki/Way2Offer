import Foundation
import Testing
@testable import Way2Offer

struct SyncM0FieldAuditTests {
    static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Way2OfferTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent() // repo root
    }

    static var manifestURL: URL {
        repoRoot.appendingPathComponent("web/backend/internal/syncproto/field_manifest.json")
    }

    static func loadEntityRules() throws -> [String: [String: String]] {
        let data = try Data(contentsOf: manifestURL)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(root["entities"] as? [String: [String: String]])
    }

    private func assertEncodedKeysClassified<T: Encodable>(
        _ value: T,
        entity: String,
        rules: [String: [String: String]]
    ) throws {
        let allowed = try #require(rules[entity], "Missing entity \(entity) in field_manifest.json")
        let data = try JSONEncoder().encode(value)
        let dict = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in dict.keys {
            #expect(allowed[key] != nil, "Unclassified Swift field \(entity).\(key) — add to field_manifest.json")
        }
    }

    @Test func swiftJCSMatchesRFC8785Vector() throws {
        let raw = Data("{\"b\":[],\"a\":null,\"\u{fb33}\":1,\"\u{1f4cc}\":\"pin\",\"html\":\"<a>&b\",\"neg0\":-0.0,\"int\":42}".utf8)
        let canon = try SyncCanonicalCodec.canonicalJSON(from: raw)
        let got = String(decoding: canon, as: UTF8.self)
        #expect(got == "{\"a\":null,\"b\":[],\"html\":\"<a>&b\",\"int\":42,\"neg0\":0,\"\u{1f4cc}\":\"pin\",\"\u{fb33}\":1}")
    }

    @Test func allSwiftPersistedStructsClassifiedInManifest() throws {
        let rules = try Self.loadEntityRules()
        let now = Date(timeIntervalSinceReferenceDate: 818899200)
        let id = UUID()

        let opt = TaskOption(id: id, title: "面试", action: .interview)
        let dq = DailyQuizSpec(projectQuota: 3, knowledgeQuota: 5, algorithmQuota: 2, experienceQuota: 1, reviewRatioCap: 0.4, onlyMemorizationBank: true, projectIDs: ["p1"], experienceIDs: ["e1"])
        let task = LearningTask(
            id: id, title: "T", categoryID: id, unit: .count, target: 5, goalTarget: 8,
            daily: true, scheduledDate: now, createdAt: now, completed: 3, carryOver: 1,
            activeTarget: 5, learningState: .paused, stateChangedAt: now, countUnit: "题",
            advanceCredit: 1, advanceDate: now, activeAdvance: 0, advanceSent: 1,
            options: [opt], selectedOptionID: id, optionCompleted: [id: 3],
            completionRequired: true, phaseIDs: [id], dailyQuiz: dq
        )
        var dayTask = DayTaskRecord(task: task)
        dayTask.progressRecorded = true
        dayTask.advanceSent = 1
        dayTask.advanceReceived = 0
        dayTask.optionProgress = [TaskOptionProgress(id: id, title: "面试", completed: 5)]
        let dayRec = DayLearningRecord(
            date: now, tasks: [dayTask], onLeave: false, skipFreshQuota: false,
            inferred: false, updatedAt: now, legacyCredit: [id: 2],
            originalStatus: .excellent, deletedTaskIDs: [id], onRest: false
        )
        let phase = GoalPhase(id: id, name: "P", note: "N", intervals: [GoalPhaseInterval(start: now, end: now)], endedAt: now)
        let goalRec = GoalRecord(id: id, date: now, kind: .created, content: "c")
        let ws = WorkspaceData(
            version: 2, language: .chinese, categories: [TaskCategory(id: id, name: "C")],
            tasks: [task], leaves: [LeaveRecord(id: id, start: now, days: 1, reason: "r", carryForward: false)],
            history: ["2026-12-14": .excellent], currentDay: now,
            taskLifecycleRecords: [TaskLifecycleRecord(task: task, action: .paused, date: now)],
            taskNotes: [TaskNote(id: id, taskID: id, title: "T", day: now, content: "c", updatedAt: now)],
            dayRecords: ["2026-12-14": dayRec],
            taskWorkConversions: [TaskWorkConversion(taskID: id, throughDay: now, source: TaskWorkUnitTotal(unit: .minutes, countUnit: nil, total: 30), unit: .count, countUnit: "题", convertedTotal: 3)],
            taskOptionAllocations: [TaskOptionAllocation(taskID: id, unit: .count, countUnit: "题", optionID: id, optionTitle: "面试", amount: 2)],
            studyDaysBeforeCurrentDay: 5,
            goals: [LearningGoal(id: id, title: "G", createdAt: now, completedAt: now, records: [goalRec], workspace: GoalWorkspace(WorkspaceData()))],
            selectedGoalID: id, restDays: ["2026-12-07"], restPromptDismissedDay: "2026-12-14",
            goalPhases: [phase], activePhaseID: id
        )

        try assertEncodedKeysClassified(ws, entity: "WorkspaceData", rules: rules)
        try assertEncodedKeysClassified(GoalWorkspace(ws), entity: "GoalWorkspace", rules: rules)
        try assertEncodedKeysClassified(ws.goals![0], entity: "LearningGoal", rules: rules)
        try assertEncodedKeysClassified(goalRec, entity: "GoalRecord", rules: rules)
        try assertEncodedKeysClassified(phase, entity: "GoalPhase", rules: rules)
        try assertEncodedKeysClassified(phase.intervals[0], entity: "GoalPhaseInterval", rules: rules)
        try assertEncodedKeysClassified(ws.categories[0], entity: "TaskCategory", rules: rules)
        try assertEncodedKeysClassified(task, entity: "LearningTask", rules: rules)
        try assertEncodedKeysClassified(dq, entity: "DailyQuizSpec", rules: rules)
        try assertEncodedKeysClassified(opt, entity: "TaskOption", rules: rules)
        try assertEncodedKeysClassified(dayTask.optionProgress![0], entity: "TaskOptionProgress", rules: rules)
        try assertEncodedKeysClassified(ws.taskOptionAllocations![0], entity: "TaskOptionAllocation", rules: rules)
        try assertEncodedKeysClassified(ws.taskLifecycleRecords![0], entity: "TaskLifecycleRecord", rules: rules)
        try assertEncodedKeysClassified(ws.taskNotes![0], entity: "TaskNote", rules: rules)
        try assertEncodedKeysClassified(ws.leaves[0], entity: "LeaveRecord", rules: rules)
        try assertEncodedKeysClassified(ws.taskWorkConversions![0].source, entity: "TaskWorkUnitTotal", rules: rules)
        try assertEncodedKeysClassified(ws.taskWorkConversions![0], entity: "TaskWorkConversion", rules: rules)
        try assertEncodedKeysClassified(dayTask, entity: "DayTaskRecord", rules: rules)
        try assertEncodedKeysClassified(dayRec, entity: "DayLearningRecord", rules: rules)
    }
}
