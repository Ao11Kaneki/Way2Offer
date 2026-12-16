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
        var step = 1
        let ok = withSuppressedSyncCallbacks {
            updateWorkspace { data in
                guard var workspace = data.workspace(for: goalID) else { return false }
                workspace.advanceDay(to: now)
                guard Calendar.current.isDate(workspace.currentDay, inSameDayAs: now),
                      let index = workspace.tasks.firstIndex(where: { $0.id == taskID && $0.isActionable(on: now) }) else { return false }
                step = workspace.tasks[index].unit.incrementStep
                workspace.tasks[index].applyCompleted(action.amount(for: workspace.tasks[index]))
                workspace.tasks[index].reconcilePendingAdvance(on: workspace.currentDay)
                if data.selectedGoalID == goalID { GoalWorkspace(workspace).apply(to: &data) }
                else if let index = data.goals?.firstIndex(where: { $0.id == goalID }) {
                    data.goals?[index].workspace = GoalWorkspace(workspace)
                } else { return false }
                return true
            }
        }
        if ok {
            let opID = "widget-\(UUID().uuidString.lowercased())"
            let intent: SyncTaskIntent
            switch action {
            case .increment:
                intent = SyncTaskIntent(opID: opID, kind: "task.progress.add", goalID: goalID.uuidString.lowercased(),
                                        taskID: taskID.uuidString.lowercased(), day: day, timeZone: TimeZone.current.identifier,
                                        delta: step, value: nil, completed: nil, optionID: nil, targetOpID: nil)
            case .setCompletion(let done):
                intent = SyncTaskIntent(opID: opID, kind: "task.complete.set", goalID: goalID.uuidString.lowercased(),
                                        taskID: taskID.uuidString.lowercased(), day: day, timeZone: TimeZone.current.identifier,
                                        delta: nil, value: nil, completed: done, optionID: nil, targetOpID: nil)
            }
            enqueueOrEmitSyncIntent(intent)
        }
        return ok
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
                var emittedIntents: [SyncTaskIntent] = []
                let saved = self.withSuppressedSyncCallbacks {
                    self.updateWorkspace { data in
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
                            let opID = action.opID ?? "widget-\(action.id.uuidString.lowercased())"
                            let kind = action.kind ?? "task.progress.set"
                            emittedIntents.append(SyncTaskIntent(
                                opID: opID, kind: kind, goalID: action.goalID.uuidString.lowercased(),
                                taskID: action.taskID.uuidString.lowercased(), day: action.day,
                                timeZone: TimeZone.current.identifier,
                                delta: action.delta,
                                value: action.kind == nil ? value : nil,
                                completed: action.targetCompleted,
                                optionID: nil, targetOpID: nil
                            ))
                            hasChanges = true
                        }
                        return hasChanges
                    }
                }
                if saved {
                    for intent in emittedIntents {
                        self.enqueueOrEmitSyncIntent(intent)
                    }
                }
                return saved || !hasChanges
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
