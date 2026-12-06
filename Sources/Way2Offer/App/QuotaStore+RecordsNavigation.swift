import Foundation

extension QuotaStore {
    /// Every entry opens the same records window. Active goals are selected
    /// before editable history is shown; completed goals remain read-only.
    @discardableResult
    func showLearningRecords(goalID: UUID? = nil, date: Date = Date(), selectedDay: Date? = nil, now: Date = Date()) -> Bool {
        let id = goalID ?? activeGoal?.id
        guard let id, let goal = goals.first(where: { $0.id == id }) else { return false }
        if !goal.isComplete {
            guard selectGoal(id, now: now) else { return false }
            advanceDay(to: now)
        }
        sheet = .learningRecords(id, date, selectedDay)
        return true
    }
}
