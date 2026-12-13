import Foundation

/// The quota and progress as they were on this date, independent of later edits.
struct DayTaskRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var unit: TaskUnit
    var countUnit: String?
    var baseline: Int
    var goal: Int?
    var carryOver: Int
    var completed: Int
    var progressRecorded: Bool?
    var advanceSent: Int?
    var advanceReceived: Int?
    var completionRequired: Bool?
    // nil marks older snapshots that did not capture the list of options.
    var options: [TaskOption]?
    var optionProgress: [TaskOptionProgress]?
    var isRequired: Bool { completionRequired ?? true }
    var totalTarget: Int { max(0, baseline - (advanceReceived ?? 0)) + carryOver }
    var totalGoal: Int? { baseline > 0 ? goal.map { max(0, $0 - (advanceReceived ?? 0)) + carryOver } : nil }

    init(task: LearningTask) {
        self.init(task: task, requiredOverride: nil)
    }

    init(task: LearningTask, requiredOverride: Bool?) {
        id = task.id; title = task.title; unit = task.unit; countUnit = task.countUnit
        baseline = task.activeTarget ?? task.target; goal = task.goalTarget
        carryOver = task.carryOver; completed = task.completed
        advanceSent = task.advanceSent
        advanceReceived = task.activeAdvance
        completionRequired = requiredOverride ?? task.completionRequired
        options = task.options ?? []
        let breakdown = task.activeOptionProgress
        optionProgress = breakdown.isEmpty ? nil : breakdown
    }

    func optionProgress(upTo total: Int) -> [TaskOptionProgress] {
        var remaining = max(0, total)
        return (optionProgress ?? []).compactMap { option in
            let amount = min(remaining, option.completed)
            guard amount > 0 else { return nil }
            remaining -= amount
            return TaskOptionProgress(id: option.id, title: option.title, completed: amount)
        }
    }

    func outgoingCarry(skipFreshQuota: Bool) -> Int {
        max(0, (skipFreshQuota || !isRequired ? carryOver : totalTarget) - completed)
    }
    func validAdvanceSent() -> Int {
        min(max(0, advanceSent ?? 0), max(0, completed - totalTarget))
    }
}

struct DayLearningRecord: Codable, Equatable {
    var date: Date
    var tasks: [DayTaskRecord]
    var onLeave: Bool
    var skipFreshQuota: Bool
    var inferred: Bool = false
    var updatedAt: Date?
    var legacyCredit: [UUID: Int]?
    var originalStatus: DayStatus?
    // Keep explicit removals separate from rows missing in older snapshots.
    var deletedTaskIDs: [UUID]?
    var onRest: Bool?

    var isRestDay: Bool { onRest == true }

    func hasProgress(for row: DayTaskRecord) -> Bool {
        row.progressRecorded ?? (!inferred || row.completed > 0)
    }

    var hasStudyActivity: Bool {
        tasks.contains { hasProgress(for: $0) && $0.completed > 0 }
    }

    var status: DayStatus {
        if onLeave { return .leave }
        if isRestDay { return .rest }
        let required = tasks.filter { $0.isRequired && ($0.baseline > 0 || $0.totalTarget > 0) }
        guard !required.isEmpty else { return .neutral }
        guard required.allSatisfy({ hasProgress(for: $0) }) else { return originalStatus ?? .neutral }
        guard required.allSatisfy({ $0.completed >= $0.totalTarget }) else { return .missed }
        let goalsMet = required.filter { row in
            row.totalGoal.map { row.completed >= $0 } ?? false
        }.count
        // Round odd task counts down, but never award excellence with zero goals met.
        let excellenceThreshold = max(1, required.count / 2)
        return goalsMet >= excellenceThreshold ? .excellent : .complete
    }
}

extension WorkspaceData {
    /// Live rows override retained rows after a same-day resume. Archived work
    /// remains visible in history even though it is no longer an active task.
    func currentLearningRecord() -> DayLearningRecord {
        let retained = dayRecords?[Self.dayKey(currentDay)]?.tasks ?? []
        let retainedByID = Dictionary(uniqueKeysWithValues: retained.map { ($0.id, $0) })
        var rows = tasks.compactMap { task -> DayTaskRecord? in
            if task.isActionable(on: currentDay) {
                return DayTaskRecord(task: task, requiredOverride: isTaskRequiredInCurrentPhase(task))
            }
            if let row = retainedByID[task.id] { return row }
            // Older builds froze the task but did not retain its daily row.
            if !task.isLearningActive, task.completed > 0,
               let stopped = task.stateChangedAt,
               Calendar.current.isDate(stopped, inSameDayAs: currentDay) {
                return DayTaskRecord(task: task, requiredOverride: isTaskRequiredInCurrentPhase(task))
            }
            return nil
        }
        let liveIDs = Set(tasks.map(\.id))
        rows.append(contentsOf: retained.filter { !liveIDs.contains($0.id) })
        let leave = leave(on: currentDay)
        let rest = leave == nil && isRestDay(on: currentDay)
        return DayLearningRecord(date: currentDay, tasks: rows, onLeave: leave != nil,
                                 skipFreshQuota: leave?.carryForward == false || rest,
                                 onRest: rest ? true : nil)
    }

    /// Store only work removed from the live list, not a second copy of all
    /// active tasks. A resumed task can replace or undo its retained progress.
    mutating func retainLearningProgress(_ task: LearningTask) {
        let key = Self.dayKey(currentDay)
        var record = dayRecords?[key] ?? DayLearningRecord(date: currentDay, tasks: [], onLeave: false, skipFreshQuota: false)
        record.tasks.removeAll { $0.id == task.id }
        if task.completed > 0 || (task.activeAdvance ?? 0) > 0 {
            record.tasks.append(DayTaskRecord(task: task, requiredOverride: isTaskRequiredInCurrentPhase(task)))
        }
        guard !record.tasks.isEmpty || dayRecords?[key] != nil else { return }
        if dayRecords == nil { dayRecords = [:] }
        dayRecords?[key] = record
    }

    /// Repair rows omitted by older builds only where frozen task data and a
    /// dated stop event still agree. Never infer an unrecorded goal or quota.
    @discardableResult
    mutating func restoreStoppedLearningHistory() -> Bool {
        var changed = false
        for task in tasks where !task.isLearningActive && task.completed > 0 {
            guard let stopped = task.stateChangedAt, stopped < currentDay,
                  (taskLifecycleRecords ?? []).contains(where: {
                      $0.taskID == task.id && $0.date == stopped && $0.action != .resumed
                          && $0.unit == task.unit && $0.countUnit == task.countUnit
                          && $0.completed == task.completed && $0.totalTarget == task.totalTarget && $0.carryOver == task.carryOver
                  }) else { continue }
            let key = Self.dayKey(stopped)
            guard var record = dayRecords?[key], !record.inferred,
                  record.deletedTaskIDs?.contains(task.id) != true,
                  !record.tasks.contains(where: { $0.id == task.id }) else { continue }
            record.tasks.append(DayTaskRecord(task: task))
            dayRecords?[key] = record
            history[key] = record.status
            changed = true
        }
        return changed
    }
}
