import Foundation

extension QuotaStore {
    static func yesterday(relativeTo now: Date = Date()) -> Date {
        Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: now))!
    }

    func learningRecord(on date: Date) -> DayLearningRecord { data.learningRecord(on: date) }

    @discardableResult
    func deleteLearningRecord(for taskID: UUID, on date: Date, now: Date = Date()) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard day < Calendar.current.startOfDay(for: now), activeGoal?.isComplete == false else { return false }
        return updateWorkspace { data in
            data.advanceDay(to: now)
            return data.deleteLearningRecord(for: taskID, on: day, now: now)
        }
    }

    @discardableResult
    func supplementProgress(on date: Date, amounts: [UUID: Int], optionAmounts: [UUID: [UUID: Int]] = [:],
                            notes: [UUID: String] = [:], creditLegacyCarry: Bool = false, now: Date = Date()) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard day < Calendar.current.startOfDay(for: now), !amounts.isEmpty || !notes.isEmpty,
              amounts.values.allSatisfy({ (0...1_000_000).contains($0) }),
              notes.values.allSatisfy({ $0.count <= 10_000 }) else { return false }
        advanceDay(to: now)
        var record = data.learningRecord(on: day)
        let ids = Set(record.tasks.map(\.id))
        guard Set(amounts.keys).isSubset(of: ids), Set(notes.keys).isSubset(of: ids),
              Set(optionAmounts.keys).isSubset(of: amounts.keys) else { return false }
        var optionDeductions: [UUID: [String: [UUID: Int]]] = [:]
        for index in record.tasks.indices {
            var row = record.tasks[index]
            guard let amount = amounts[row.id] else { continue }
            let previousByOption = Dictionary(uniqueKeysWithValues: (row.optionProgress ?? []).map { ($0.id, $0.completed) })
            let breakdown: [TaskOptionProgress]
            if let values = optionAmounts[row.id] {
                let options = data.backfillOptions(for: row)
                guard !options.isEmpty, Set(values.keys).isSubset(of: options.map(\.id)),
                      values.values.allSatisfy({ (0...amount).contains($0) }),
                      values.values.reduce(0, +) <= amount else { return false }
                row.options = options
                breakdown = options.compactMap { option in
                    guard let completed = values[option.id], completed > 0 else { return nil }
                    return TaskOptionProgress(id: option.id, title: option.title, completed: completed)
                }
            } else {
                breakdown = row.optionProgress(upTo: amount)
            }
            let unitKey = TaskWorkUnitTotal(unit: row.unit, countUnit: row.countUnit, total: 0).id
            var deltaMap: [UUID: Int] = [:]
            for item in breakdown {
                let gain = item.completed - (previousByOption[item.id] ?? 0)
                if gain > 0 { deltaMap[item.id] = gain }
            }
            if !deltaMap.isEmpty { optionDeductions[row.id, default: [:]][unitKey] = deltaMap }
            row.optionProgress = breakdown.isEmpty ? nil : breakdown
            row.completed = amount
            let validAdvance = row.validAdvanceSent()
            row.advanceSent = validAdvance > 0 ? validAdvance : nil
            if record.inferred { row.progressRecorded = true }
            record.tasks[index] = row
        }
        record.updatedAt = now
        return persistHistoryCorrection(record, notes: notes, creditLegacyCarry: creditLegacyCarry,
                                        now: now, optionDeductions: optionDeductions)
    }
}
