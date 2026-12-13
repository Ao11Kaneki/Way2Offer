import Foundation

extension QuotaStore {
    var goals: [LearningGoal] { data.goals ?? [] }
    var activeGoal: LearningGoal? { data.selectedGoal }

    @discardableResult
    func addGoal(title: String, now: Date = Date()) -> UUID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 120 else { return nil }
        let goal = LearningGoal(title: title, createdAt: now,
                                records: [GoalRecord(date: now, kind: .created, content: "")])
        guard updateWorkspace({ data in
            data.adoptLegacyGoal(now: now)
            data.advanceDay(to: now)
            data.goals?.append(goal)
            data.selectGoal(goal.id, now: now)
            return true
        }) else { return nil }
        sheet = nil; route = .workspace
        return goal.id
    }

    @discardableResult
    func renameGoal(_ id: UUID, title: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 120 else { return false }
        return updateWorkspace { data in
            guard let index = data.goals?.firstIndex(where: { $0.id == id }) else { return false }
            data.goals?[index].title = title
            return true
        }
    }

    @discardableResult
    func selectGoal(_ id: UUID, now: Date = Date()) -> Bool {
        guard let goal = goals.first(where: { $0.id == id }), !goal.isComplete else { return false }
        if id != data.selectedGoalID {
            guard updateWorkspace({ data in
                data.advanceDay(to: now)
                data.selectGoal(id, now: now)
                return true
            }) else { return false }
        }
        sheet = nil; route = .workspace
        return true
    }

    @discardableResult
    func completeGoal(_ id: UUID, now: Date = Date()) -> Bool {
        guard updateWorkspace({ data in
            guard let index = data.goals?.firstIndex(where: { $0.id == id && !$0.isComplete }) else { return false }
            if id == data.selectedGoalID {
                data.advanceDay(to: now)
            } else if var workspace = data.workspace(for: id) {
                workspace.restoreStoppedLearningHistory()
                workspace.advanceDay(to: now)
                data.goals?[index].workspace = GoalWorkspace(workspace)
            }
            data.goals?[index].completedAt = now
            data.goals?[index].records.append(GoalRecord(date: now, kind: .finished, content: ""))
            if id == data.selectedGoalID {
                let next = data.goals?.first { !$0.isComplete }?.id
                data.selectGoal(next, now: now)
            }
            return true
        }) else { return false }
        sheet = nil; route = .goals
        return true
    }

    @discardableResult
    func deleteGoal(_ id: UUID, now: Date = Date()) -> Bool {
        guard updateWorkspace({ data in
            guard data.goals?.contains(where: { $0.id == id }) == true else { return false }
            if id == data.selectedGoalID {
                let next = data.goals?.first { $0.id != id && !$0.isComplete }?.id
                data.selectGoal(next, now: now)
            }
            data.goals?.removeAll { $0.id == id }
            return true
        }) else { return false }
        sheet = nil; route = .goals
        return true
    }

    @discardableResult
    func addGoalNote(_ id: UUID, content: String, now: Date = Date()) -> Bool {
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, content.count <= 10_000 else { return false }
        return updateWorkspace { data in
            guard let index = data.goals?.firstIndex(where: { $0.id == id }) else { return false }
            data.goals?[index].records.append(GoalRecord(date: now, kind: .note, content: content))
            return true
        }
    }

    @discardableResult
    func deleteGoalNote(_ recordID: UUID, goalID: UUID) -> Bool {
        updateWorkspace { data in
            guard let index = data.goals?.firstIndex(where: { $0.id == goalID }),
                  data.goals?[index].records.contains(where: { $0.id == recordID && $0.kind == .note }) == true else { return false }
            data.goals?[index].records.removeAll { $0.id == recordID }
            return true
        }
    }

    @discardableResult
    func deleteArchivedTask(_ id: UUID) -> Bool {
        updateWorkspace { data in
            let task = data.tasks.first(where: { $0.id == id })
            guard task?.isLearningActive == false || data.taskLifecycleRecords?.contains(where: { $0.taskID == id }) == true else { return false }
            if let task, !task.isLearningActive, task.stateChangedAt.map({ Calendar.current.isDate($0, inSameDayAs: data.currentDay) }) == true {
                data.retainLearningProgress(task)
            }
            data.tasks.removeAll { $0.id == id && !$0.isLearningActive }
            data.taskLifecycleRecords?.removeAll { $0.taskID == id }
            return true
        }
    }

    /// Removes one status-change entry only. The archive sheet's row button must not
    /// fall through to deleteArchivedTask, which would drop every record of the task.
    @discardableResult
    func deleteTaskLifecycleRecord(_ id: UUID) -> Bool {
        updateWorkspace { data in
            guard data.taskLifecycleRecords?.contains(where: { $0.id == id }) == true else { return false }
            data.taskLifecycleRecords?.removeAll { $0.id == id }
            return true
        }
    }

    // MARK: - Goal Phases

    var goalPhases: [GoalPhase] { data.phases }
    var activePhase: GoalPhase? { data.activePhase }

    @discardableResult
    func addGoalPhase(name: String, note: String? = nil, activate: Bool = true, now: Date = Date()) -> UUID? {
        var createdID: UUID?
        guard updateWorkspace({ data in
            data.advanceDay(to: now)
            let previousName = data.activePhase?.name
            guard let id = data.addPhase(name: name, note: note, activate: activate, now: now) else { return false }
            createdID = id
            if data.activePhaseID == id, let phase = data.phases.first(where: { $0.id == id }) {
                Self.appendPhaseRecord(to: &data, kind: .phaseChanged,
                                       content: previousName.map { "\($0) → \(phase.name)" } ?? phase.name,
                                       now: now)
            }
            return true
        }) else { return nil }
        return createdID
    }

    @discardableResult
    func renameGoalPhase(_ id: UUID, name: String) -> Bool {
        updateWorkspace { data in
            data.renamePhase(id, name: name)
        }
    }

    @discardableResult
    func updateGoalPhase(_ id: UUID, name: String, note: String?) -> Bool {
        updateWorkspace { data in
            data.updatePhase(id, name: name, note: note)
        }
    }

    @discardableResult
    func updateGoalPhaseNote(_ id: UUID, note: String?) -> Bool {
        updateWorkspace { data in
            data.updatePhaseNote(id, note: note)
        }
    }

    @discardableResult
    func activateGoalPhase(_ id: UUID, now: Date = Date()) -> Bool {
        updateWorkspace { data in
            data.advanceDay(to: now)
            let previousID = data.activePhase?.id
            let previousName = data.activePhase?.name
            guard data.activatePhase(id, now: now) else { return false }
            if previousID != id, let next = data.phases.first(where: { $0.id == id }) {
                Self.appendPhaseRecord(to: &data, kind: .phaseChanged,
                                       content: previousName.map { "\($0) → \(next.name)" } ?? next.name,
                                       now: now)
            }
            return true
        }
    }

    @discardableResult
    func endGoalPhase(_ id: UUID, now: Date = Date()) -> Bool {
        updateWorkspace { data in
            data.advanceDay(to: now)
            guard let name = data.phases.first(where: { $0.id == id })?.name else { return false }
            guard data.endPhase(id, now: now) else { return false }
            Self.appendPhaseRecord(to: &data, kind: .phaseEnded, content: name, now: now)
            return true
        }
    }

    @discardableResult
    func reopenGoalPhase(_ id: UUID, activate: Bool = false, now: Date = Date()) -> Bool {
        updateWorkspace { data in
            data.advanceDay(to: now)
            let previousName = data.activePhase?.name
            guard data.reopenPhase(id, activate: activate, now: now) else { return false }
            if data.activePhaseID == id, let next = data.phases.first(where: { $0.id == id }) {
                Self.appendPhaseRecord(to: &data, kind: .phaseChanged,
                                       content: previousName.map { "\($0) → \(next.name)" } ?? next.name,
                                       now: now)
            }
            return true
        }
    }

    @discardableResult
    func deleteGoalPhase(_ id: UUID, now: Date = Date()) -> Bool {
        updateWorkspace { data in
            data.advanceDay(to: now)
            return data.deletePhase(id, now: now)
        }
    }

    private static func appendPhaseRecord(to data: inout WorkspaceData, kind: GoalRecordKind, content: String, now: Date) {
        guard let goalID = data.selectedGoalID,
              let index = data.goals?.firstIndex(where: { $0.id == goalID }) else { return }
        data.goals?[index].records.append(GoalRecord(date: now, kind: kind, content: content))
    }
}
