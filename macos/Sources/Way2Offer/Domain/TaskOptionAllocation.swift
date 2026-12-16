import Foundation

extension TaskWorkUnitTotal {
    static func normalizedCountUnit(_ unit: TaskUnit, _ countUnit: String?) -> String? {
        guard unit == .count else { return nil }
        let trimmed = countUnit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension TaskOptionAllocation {
    /// Deterministic Hamilton largest-remainder scaling whose sum always equals `targetSum`.
    static func distributeProportionally(weights: [Int], targetSum: Int) -> [Int] {
        guard targetSum > 0, !weights.isEmpty else { return Array(repeating: 0, count: weights.count) }
        let weightSum = weights.reduce(0) { $0 + max(0, $1) }
        guard weightSum > 0 else { return Array(repeating: 0, count: weights.count) }
        var floors: [Int] = []
        var remainders: [(index: Int, fraction: Double)] = []
        floors.reserveCapacity(weights.count)
        for (index, weight) in weights.enumerated() {
            let exact = Double(max(0, weight)) * Double(targetSum) / Double(weightSum)
            let floorVal = Int(floor(exact))
            floors.append(floorVal)
            remainders.append((index, exact - Double(floorVal)))
        }
        let leftover = max(0, targetSum - floors.reduce(0, +))
        remainders.sort { $0.fraction == $1.fraction ? $0.index < $1.index : $0.fraction > $1.fraction }
        for idx in 0..<min(leftover, remainders.count) {
            floors[remainders[idx].index] += 1
        }
        return floors
    }
}

extension WorkspaceData {
    @discardableResult
    mutating func setOptionAllocations(
        for taskID: UUID, unit: TaskUnit, countUnit: String?, values: [UUID: Int]
    ) -> Bool {
        guard let task = tasks.first(where: { $0.id == taskID }),
              let options = task.options, !options.isEmpty else { return false }
        let validIDs = Set(options.map(\.id))
        guard Set(values.keys).isSubset(of: validIDs),
              values.values.allSatisfy({ (0...1_000_000).contains($0) }) else { return false }
        let normalizedCU = TaskWorkUnitTotal.normalizedCountUnit(unit, countUnit)
        let unitID = TaskWorkUnitTotal(unit: unit, countUnit: normalizedCU, total: 0).id
        let requestedSum = values.values.reduce(0, +)
        if requestedSum > 0 {
            guard let breakdown = accumulatedWork(for: taskID).optionBreakdowns.first(where: { $0.id == unitID }),
                  requestedSum <= breakdown.unattributedPool else { return false }
        }
        var updated = (taskOptionAllocations ?? []).filter { !($0.taskID == taskID && $0.unitKey == unitID) }
        for option in options {
            if let amount = values[option.id], amount > 0 {
                updated.append(TaskOptionAllocation(
                    taskID: taskID, unit: unit, countUnit: normalizedCU,
                    optionID: option.id, optionTitle: option.title, amount: amount
                ))
            }
        }
        taskOptionAllocations = updated.isEmpty ? nil : updated
        return true
    }

    mutating func reconcileOptionAllocations(
        for taskID: UUID,
        preferredDeductions: [String: [UUID: Int]] = [:],
        previousPools: [String: Int]? = nil
    ) {
        guard var all = taskOptionAllocations, all.contains(where: { $0.taskID == taskID }) else { return }
        let pools = Dictionary(uniqueKeysWithValues: accumulatedWork(for: taskID).optionBreakdowns.map { ($0.id, $0.unattributedPool) })
        if !preferredDeductions.isEmpty {
            // Only deduct up to each unit's actual unattributed-pool shrinkage so backfilling new attributed work leaves manual allocations intact.
            var budgetByUnit: [String: Int] = [:]
            if let previousPools {
                for unitKey in preferredDeductions.keys {
                    budgetByUnit[unitKey] = max(0, (previousPools[unitKey] ?? 0) - (pools[unitKey] ?? 0))
                }
            }
            for idx in all.indices where all[idx].taskID == taskID {
                let unitKey = all[idx].unitKey
                guard let delta = preferredDeductions[unitKey]?[all[idx].optionID], delta > 0 else { continue }
                let budget = previousPools == nil ? delta : (budgetByUnit[unitKey] ?? 0)
                let take = min(all[idx].amount, delta, budget)
                guard take > 0 else { continue }
                all[idx].amount -= take
                if previousPools != nil { budgetByUnit[unitKey] = budget - take }
            }
            all.removeAll { $0.amount <= 0 }
        }
        guard !all.isEmpty else { taskOptionAllocations = nil; return }
        let unitKeys = Set(all.filter { $0.taskID == taskID }.map(\.unitKey))
        for unitID in unitKeys {
            let pool = pools[unitID] ?? 0
            let indices = all.indices.filter { all[$0].taskID == taskID && all[$0].unitKey == unitID }
            var excess = indices.reduce(0) { $0 + all[$1].amount } - pool
            guard excess > 0 else { continue }
            for idx in indices.reversed() where excess > 0 {
                let take = min(all[idx].amount, excess)
                all[idx].amount -= take
                excess -= take
            }
        }
        all.removeAll { $0.amount <= 0 }
        taskOptionAllocations = all.isEmpty ? nil : all
    }

    mutating func reconcileOptionAllocationsForUpdatedOptions(for taskID: UUID, newOptions: [TaskOption]?) {
        guard var all = taskOptionAllocations, all.contains(where: { $0.taskID == taskID }) else { return }
        guard let newOptions, !newOptions.isEmpty else {
            all.removeAll { $0.taskID == taskID }
            taskOptionAllocations = all.isEmpty ? nil : all
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: newOptions.map { ($0.id, $0.title) })
        all = all.compactMap { entry in
            guard entry.taskID == taskID else { return entry }
            guard let title = byID[entry.optionID], entry.amount > 0 else { return nil }
            var copy = entry; copy.optionTitle = title
            return copy
        }
        taskOptionAllocations = all.isEmpty ? nil : all
    }

    mutating func migrateOptionAllocationsOnConversion(for taskID: UUID, conversions: [TaskWorkConversion]) {
        guard var all = taskOptionAllocations, !conversions.isEmpty,
              all.contains(where: { $0.taskID == taskID }) else { return }
        for conversion in conversions {
            let sourceID = conversion.source.id
            let matching = all.filter { $0.taskID == taskID && $0.unitKey == sourceID && $0.amount > 0 }
            guard !matching.isEmpty else { continue }
            all.removeAll { $0.taskID == taskID && $0.unitKey == sourceID }
            guard conversion.convertedTotal > 0, conversion.source.total > 0 else { continue }
            let rawSum = matching.reduce(0) { $0 + $1.amount }
            let scaledSum = Int((Double(rawSum) * Double(conversion.convertedTotal) / Double(conversion.source.total)).rounded())
            guard scaledSum > 0 else { continue }
            let scaled = TaskOptionAllocation.distributeProportionally(weights: matching.map(\.amount), targetSum: scaledSum)
            let targetCU = TaskWorkUnitTotal.normalizedCountUnit(conversion.unit, conversion.countUnit)
            let targetUnitKey = TaskWorkUnitTotal(unit: conversion.unit, countUnit: targetCU, total: 0).id
            for (entry, amount) in zip(matching, scaled) where amount > 0 {
                if let idx = all.firstIndex(where: {
                    $0.taskID == taskID && $0.unitKey == targetUnitKey && $0.optionID == entry.optionID
                }) {
                    all[idx].amount += amount
                } else {
                    all.append(TaskOptionAllocation(
                        taskID: taskID, unit: conversion.unit, countUnit: targetCU,
                        optionID: entry.optionID, optionTitle: entry.optionTitle, amount: amount
                    ))
                }
            }
        }
        taskOptionAllocations = all.isEmpty ? nil : all
        reconcileOptionAllocations(for: taskID)
    }

    mutating func mergeOptionAllocations(
        from secondaryID: UUID, into primaryID: UUID, mergedOptions: [TaskOption]?
    ) {
        guard var all = taskOptionAllocations else { return }
        let optionByID = Dictionary(uniqueKeysWithValues: (mergedOptions ?? []).map { ($0.id, $0) })
        let optionByTitle = Dictionary(uniqueKeysWithValues: (mergedOptions ?? []).map {
            ($0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), $0)
        })
        var merged: [TaskOptionAllocation] = []
        for entry in all {
            guard entry.taskID == primaryID || entry.taskID == secondaryID else {
                merged.append(entry); continue
            }
            guard let opts = mergedOptions, !opts.isEmpty, entry.amount > 0 else { continue }
            let canonical = optionByID[entry.optionID]
                ?? optionByTitle[entry.optionTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
            guard let target = canonical else { continue }
            let normalizedCU = TaskWorkUnitTotal.normalizedCountUnit(entry.unit, entry.countUnit)
            let unitKey = TaskWorkUnitTotal(unit: entry.unit, countUnit: normalizedCU, total: 0).id
            if let idx = merged.firstIndex(where: {
                $0.taskID == primaryID && $0.unitKey == unitKey && $0.optionID == target.id
            }) {
                merged[idx].amount = min(1_000_000, merged[idx].amount + entry.amount)
            } else {
                merged.append(TaskOptionAllocation(
                    taskID: primaryID, unit: entry.unit, countUnit: normalizedCU,
                    optionID: target.id, optionTitle: target.title, amount: entry.amount
                ))
            }
        }
        all = merged
        taskOptionAllocations = all.isEmpty ? nil : all
        reconcileOptionAllocations(for: primaryID)
    }
}
