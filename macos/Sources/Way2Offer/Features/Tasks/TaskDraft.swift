import Foundation

struct TaskDraft: Equatable {
    var title = ""
    var amount = "3"
    var unit: TaskUnit = .count
    var countUnit = ""
    var categoryID: UUID?
    var goalAmount = ""
    var daily = true
    var completionRequired = true
    var phaseIDs: Set<UUID> = []
    var date = Date()
    var optionsEnabled = false
    var options = [TaskOption(title: ""), TaskOption(title: "")]
    init() {}
    init(task: LearningTask) {
        title = task.title
        amount = String(task.target)
        unit = task.unit
        countUnit = task.countUnit ?? ""
        categoryID = task.categoryID
        goalAmount = task.goalTarget.map(String.init) ?? ""
        daily = task.daily
        completionRequired = task.isRequired
        phaseIDs = Set(task.phaseIDs ?? [])
        date = task.scheduledDate
        optionsEnabled = !(task.options ?? []).isEmpty
        if let saved = task.options, !saved.isEmpty { options = saved }
    }

    func normalizedPhaseIDs(orderedBy phases: [GoalPhase]) -> [UUID]? {
        let valid = phases.map(\.id).filter { phaseIDs.contains($0) }
        return valid.isEmpty ? nil : valid
    }
    var validTarget: Int? {
        guard let value = Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)), (1...100_000).contains(value) else { return nil }
        return value
    }
    var validGoalTarget: Int? {
        guard let value = Int(goalAmount.trimmingCharacters(in: .whitespacesAndNewlines)),
              let basic = validTarget, (basic...100_000).contains(value) else { return nil }
        return value
    }
    var goalIsValid: Bool {
        goalAmount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || validGoalTarget != nil
    }
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && validTarget != nil && goalIsValid && countUnitIsValid && optionsAreValid
    }
    var normalizedOptions: [TaskOption]? {
        guard optionsEnabled else { return nil }
        return options.map { option in
            var option = option
            option.title = option.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return option
        }
    }
    var optionsAreValid: Bool {
        guard let options = normalizedOptions else { return true }
        let titles = options.map { $0.title.lowercased() }
        return (2...8).contains(options.count) && Set(titles).count == titles.count &&
            Set(options.map(\.id)).count == options.count && options.allSatisfy {
                !$0.title.isEmpty && $0.title.count <= 30 && $0.title.rangeOfCharacter(from: .newlines) == nil
            }
    }
    var normalizedCountUnit: String? {
        let value = countUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        return unit == .count && !value.isEmpty ? value : nil
    }
    var countUnitIsValid: Bool {
        guard let value = normalizedCountUnit else { return true }
        return value.count <= 12 && value.rangeOfCharacter(from: .newlines) == nil
    }
    mutating func selectUnit(_ value: TaskUnit, resetDefaults: Bool = true) {
        unit = value
        if resetDefaults {
            amount = String(value.defaultTarget)
            goalAmount = ""
        }
    }
}

struct TaskWorkConversionChoice: Identifiable {
    var source: TaskWorkUnitTotal
    var amount = ""
    var discarded = false
    var id: String { source.id }
    var input: TaskWorkConversionInput? {
        if discarded { return TaskWorkConversionInput(source: source, convertedTotal: 0) }
        guard let value = Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)),
              (0...1_000_000).contains(value) else { return nil }
        return TaskWorkConversionInput(source: source, convertedTotal: value)
    }
}
