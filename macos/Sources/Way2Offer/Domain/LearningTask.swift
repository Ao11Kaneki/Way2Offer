import Foundation

struct DailyQuizSpec: Codable, Equatable, Sendable {
    static let sectionOrder = ["项目", "八股", "算法", "实习/正职"]
    var projectQuota: Int = 3
    var knowledgeQuota: Int = 5
    var algorithmQuota: Int = 2
    var experienceQuota: Int = 0
    var reviewRatioCap: Double = 0.4
    var onlyMemorizationBank: Bool = true
    var projectIDs: [String]?
    var experienceIDs: [String]?
    var totalQuota: Int {
        max(0, projectQuota) + max(0, knowledgeQuota) + max(0, algorithmQuota) + max(0, experienceQuota)
    }
    func quota(for section: String) -> Int {
        switch section {
        case "项目": projectQuota
        case "八股": knowledgeQuota
        case "算法": algorithmQuota
        case "实习/正职": experienceQuota
        default: 0
        }
    }
}

struct LearningTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var categoryID: UUID?
    var unit: TaskUnit
    var target: Int
    var goalTarget: Int?
    var daily: Bool = true
    var scheduledDate: Date = Date()
    var createdAt: Date = Date()
    var completed: Int = 0
    var carryOver: Int = 0
    var activeTarget: Int?
    // Optional fields keep existing v1/v2 workspaces decodable.
    var learningState: TaskLearningState?
    var stateChangedAt: Date?
    var countUnit: String?
    // A transfer is dated so it can only reduce the quota on the intended day.
    var advanceCredit: Int?
    var advanceDate: Date?
    var activeAdvance: Int?
    var advanceSent: Int?
    var options: [TaskOption]?
    var selectedOptionID: UUID?
    var optionCompleted: [UUID: Int]?
    // Missing in older workspaces, where every scheduled task was required.
    var completionRequired: Bool?
    var phaseIDs: [UUID]?
    var dailyQuiz: DailyQuizSpec?
    var isDailyQuiz: Bool { dailyQuiz != nil }
    var isRequired: Bool { completionRequired ?? true }
    var selectedOption: TaskOption? {
        options?.first { $0.id == selectedOptionID } ?? options?.first
    }
    var isLearningActive: Bool { learningState == nil }

    /// Completed progress for a specific option today.
    func completed(for optionID: UUID) -> Int {
        max(0, optionCompleted?[optionID] ?? 0)
    }

    /// Ordered breakdown of options that have recorded progress today.
    var activeOptionProgress: [TaskOptionProgress] {
        guard let options, !options.isEmpty else { return [] }
        let counts = optionCompleted ?? [:]
        var rows: [TaskOptionProgress] = []
        for option in options {
            let amount = counts[option.id] ?? 0
            if amount > 0 {
                rows.append(TaskOptionProgress(id: option.id, title: option.title, completed: amount))
            }
        }
        return rows
    }

    /// Applies a new total completed value, attributing the delta to the active option (or specific option).
    mutating func applyCompleted(_ newCompleted: Int, optionID: UUID? = nil) {
        let clamped = max(0, min(newCompleted, 1_000_000))
        let delta = clamped - completed
        completed = clamped
        guard let options, !options.isEmpty else {
            optionCompleted = nil
            return
        }
        if clamped == 0 {
            optionCompleted = nil
            return
        }
        let targetID = optionID.flatMap { id in options.first { $0.id == id }?.id }
            ?? selectedOption?.id
            ?? options[0].id
        var map = optionCompleted ?? [:]
        // Remove any stale keys not in current options
        let validIDs = Set(options.map(\.id))
        map = map.filter { validIDs.contains($0.key) && $0.value > 0 }
        let existingSum = map.values.reduce(0, +)
        if existingSum != clamped - delta {
            // Reconcile if legacy progress existed before per-option tracking
            let unattributed = max(0, (clamped - delta) - existingSum)
            if unattributed > 0 {
                map[targetID, default: 0] += unattributed
            }
        }
        if delta > 0 {
            map[targetID, default: 0] += delta
        } else if delta < 0 {
            var remainingToSubtract = -delta
            // Subtract from the target option first
            if let current = map[targetID], current > 0 {
                let take = min(current, remainingToSubtract)
                map[targetID] = current - take
                if map[targetID] == 0 { map.removeValue(forKey: targetID) }
                remainingToSubtract -= take
            }
            // If more needs to be subtracted, take from other options in reverse order
            if remainingToSubtract > 0 {
                for option in options.reversed() where remainingToSubtract > 0 {
                    guard let current = map[option.id], current > 0 else { continue }
                    let take = min(current, remainingToSubtract)
                    map[option.id] = current - take
                    if map[option.id] == 0 { map.removeValue(forKey: option.id) }
                    remainingToSubtract -= take
                }
            }
        }
        optionCompleted = map.isEmpty ? nil : map
    }

    var totalTarget: Int { max(0, (activeTarget ?? target) - (activeAdvance ?? 0)) + carryOver }
    var progress: Double { totalTarget == 0 && (activeAdvance ?? 0) > 0 ? 1 : min(Double(completed) / Double(max(totalTarget, 1)), 1) }
    var isDone: Bool { (totalTarget == 0 && (activeTarget ?? target) > 0 && (activeAdvance ?? 0) > 0) || (totalTarget > 0 && completed >= totalTarget) }
    var totalGoalTarget: Int? {
        guard let goalTarget, (activeTarget ?? target) > 0 else { return nil }
        return max(0, goalTarget - (activeAdvance ?? 0)) + carryOver
    }
    var goalMet: Bool { totalGoalTarget.map { completed >= $0 } ?? false }

    /// Revisions may shrink an explicit transfer, but must never create one.
    mutating func reconcilePendingAdvance(on day: Date, calendar: Calendar = .current) {
        let next = calendar.date(byAdding: .day, value: 1, to: day)
        let matches = next.flatMap { next in advanceDate.map { calendar.isDate($0, inSameDayAs: next) } } ?? false
        let amount = daily && isScheduled(on: day) && matches
            ? min(max(0, advanceSent ?? 0), max(0, advanceCredit ?? 0), target, max(0, completed - totalTarget)) : 0
        advanceSent = amount > 0 ? amount : nil
        advanceCredit = amount > 0 ? amount : nil
        advanceDate = amount > 0 ? next : nil
    }
    func isActionable(on date: Date) -> Bool { isLearningActive && (isScheduled(on: date) || carryOver > 0) }
    func isScheduled(on date: Date, calendar: Calendar = .current) -> Bool {
        isLearningActive && calendar.startOfDay(for: createdAt) <= calendar.startOfDay(for: date)
            && (daily || calendar.isDate(scheduledDate, inSameDayAs: date))
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, categoryID, unit, target, daily, scheduledDate, createdAt
        case goalTarget = "recommendedTarget"
        case completed, carryOver, activeTarget, learningState, stateChangedAt, countUnit
        case advanceCredit, advanceDate, activeAdvance, advanceSent
        case options, selectedOptionID, optionCompleted, completionRequired, phaseIDs, dailyQuiz
    }
}

