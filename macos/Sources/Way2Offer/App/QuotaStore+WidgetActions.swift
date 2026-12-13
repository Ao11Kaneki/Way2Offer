import Foundation

extension QuotaStore {
    /// Legacy widgets complete a baseline; new widgets also send an explicit
    /// cancellation state or increment, always to the same dated goal.
    @discardableResult
    func completeWidgetTask(goalID: UUID, taskID: UUID, day: String, now: Date = Date()) -> Bool {
        applyWidgetTaskAction(.setCompletion(true), goalID: goalID, taskID: taskID, day: day, now: now)
    }

    @discardableResult
    func applyWidgetTaskAction(_ action: TaskProgressAction, goalID: UUID, taskID: UUID, day: String, now: Date = Date()) -> Bool {
        guard day == Self.dayKey(now),
              let goal = goals.first(where: { $0.id == goalID }), !goal.isComplete else { return false }
        return updateWorkspace { data in
            guard var workspace = data.workspace(for: goalID) else { return false }
            workspace.advanceDay(to: now)
            guard Calendar.current.isDate(workspace.currentDay, inSameDayAs: now),
                  let index = workspace.tasks.firstIndex(where: { $0.id == taskID && $0.isActionable(on: now) }) else { return false }
            workspace.tasks[index].applyCompleted(action.amount(for: workspace.tasks[index]))
            workspace.tasks[index].reconcilePendingAdvance(on: workspace.currentDay)
            if data.selectedGoalID == goalID { GoalWorkspace(workspace).apply(to: &data) }
            else if let index = data.goals?.firstIndex(where: { $0.id == goalID }) {
                data.goals?[index].workspace = GoalWorkspace(workspace)
            } else { return false }
            return true
        }
    }

    @discardableResult
    func applyWidgetTaskValue(_ value: Int, goalID: UUID, taskID: UUID, day: String, now: Date = Date()) -> Bool {
        guard day == Self.dayKey(now),
              let goal = goals.first(where: { $0.id == goalID }), !goal.isComplete else { return false }
        return updateWorkspace { data in
            guard var workspace = data.workspace(for: goalID) else { return false }
            workspace.advanceDay(to: now)
            guard Calendar.current.isDate(workspace.currentDay, inSameDayAs: now),
                  let index = workspace.tasks.firstIndex(where: { $0.id == taskID && $0.isActionable(on: now) }) else { return false }
            workspace.tasks[index].applyCompleted(min(max(0, value), 1_000_000))
            workspace.tasks[index].reconcilePendingAdvance(on: workspace.currentDay)
            if data.selectedGoalID == goalID { GoalWorkspace(workspace).apply(to: &data) }
            else if let index = data.goals?.firstIndex(where: { $0.id == goalID }) {
                data.goals?[index].workspace = GoalWorkspace(workspace)
            } else { return false }
            return true
        }
    }

    @discardableResult
    func importPendingWidgetActions(now: Date = Date()) -> Bool {
        guard let folder = WidgetWorkspace.containerURL() else { return true }
        return importPendingWidgetActions(from: folder, now: now)
    }

    @discardableResult
    func importPendingWidgetActions(from folder: URL, now: Date = Date()) -> Bool {
        do {
            return try WidgetActionQueue.consume(in: folder) { actions in
                let todayKey = Self.dayKey(now)
                let parser = DateFormatter()
                parser.calendar = WorkspaceData.gregorianCalendar
                parser.locale = Locale(identifier: "en_US_POSIX")
                parser.timeZone = Calendar.current.timeZone
                parser.dateFormat = "yyyy-MM-dd"
                let ordered = actions.enumerated().sorted { lhs, rhs in
                    lhs.element.day == rhs.element.day ? lhs.offset < rhs.offset : lhs.element.day < rhs.element.day
                }.map(\.element)
                var hasChanges = false
                return self.updateWorkspace { data in
                    for action in ordered where action.day <= todayKey {
                        guard let actionDate = parser.date(from: action.day),
                              let goal = (data.goals ?? []).first(where: { $0.id == action.goalID }),
                              !goal.isComplete,
                              var workspace = data.workspace(for: action.goalID) else { continue }
                        let currentKey = Self.dayKey(workspace.currentDay)
                        guard action.day >= currentKey else { continue }
                        workspace.advanceDay(to: actionDate)
                        guard Calendar.current.isDate(workspace.currentDay, inSameDayAs: actionDate),
                              let taskIndex = workspace.tasks.firstIndex(where: { $0.id == action.taskID && $0.isActionable(on: actionDate) }) else { continue }
                        let value = min(max(0, action.completed), 1_000_000)
                        guard workspace.tasks[taskIndex].completed != value else { continue }
                        workspace.tasks[taskIndex].applyCompleted(value)
                        workspace.tasks[taskIndex].reconcilePendingAdvance(on: workspace.currentDay)
                        if data.selectedGoalID == action.goalID {
                            GoalWorkspace(workspace).apply(to: &data)
                        } else if let goalIndex = data.goals?.firstIndex(where: { $0.id == action.goalID }) {
                            data.goals?[goalIndex].workspace = GoalWorkspace(workspace)
                        } else { continue }
                        hasChanges = true
                    }
                    return hasChanges
                } || !hasChanges
            }
        } catch {
            errorMessage = "\(text("小组件操作读取失败", "Could not read widget actions")): \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func openWidgetDestination(_ url: URL, now: Date = Date()) -> Bool {
        guard let destination = WidgetDestination(url: url, now: now) else { return false }
        let goalID: UUID?
        switch destination {
        case .workspace(let id), .calendar(let id, _): goalID = id
        }
        if let goalID {
            guard let goal = goals.first(where: { $0.id == goalID }) else { return false }
            if goal.isComplete {
                route = .goals
                switch destination {
                case .workspace: sheet = .goalRecords(goalID)
                case .calendar(_, let date): return showLearningRecords(goalID: goalID, date: date, now: now)
                }
                return true
            }
            guard selectGoal(goalID, now: now) else { return false }
        } else { route = .workspace; sheet = nil }
        if case .calendar(_, let date) = destination { return showLearningRecords(goalID: goalID, date: date, now: now) }
        return true
    }
}
