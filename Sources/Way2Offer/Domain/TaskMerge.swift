import Foundation

enum TaskMergeHistorySource: String, CaseIterable, Hashable {
    case keepPrimary, keepSecondary, combineBoth, fresh
}

struct TaskMergePlan {
    var primaryID: UUID
    var secondaryID: UUID
    var title: String
    var categoryID: UUID?
    var unit: TaskUnit
    var countUnit: String?
    var target: Int
    var goalTarget: Int?
    var daily: Bool
    var scheduledDate: Date
    var completionRequired: Bool
    var options: [TaskOption]?
    var phaseIDs: [UUID]? = nil
    var historySource: TaskMergeHistorySource
}

extension WorkspaceData {
    /// Combines options from both tasks, deduplicating by case-insensitive title.
    /// Returns nil when fewer than 2 or more than 8 unique options result.
    static func mergedOptions(primary: [TaskOption]?, secondary: [TaskOption]?) -> [TaskOption]? {
        var result: [TaskOption] = []
        var seen: Set<String> = []
        for option in (primary ?? []) + (secondary ?? []) {
            let trimmed = option.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            var clean = option
            clean.title = trimmed
            result.append(clean)
        }
        return (2...8).contains(result.count) ? result : nil
    }

    @discardableResult
    mutating func mergeTasks(_ plan: TaskMergePlan, now: Date = Date()) -> UUID? {
        guard plan.primaryID != plan.secondaryID else { return nil }
        let trimmedTitle = plan.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCountUnit: String? = {
            guard plan.unit == .count, let raw = plan.countUnit?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
            return raw
        }()
        if let cu = normalizedCountUnit, cu.count > 12 || cu.rangeOfCharacter(from: .newlines) != nil { return nil }
        guard !trimmedTitle.isEmpty, (1...100_000).contains(plan.target) else { return nil }
        if let goal = plan.goalTarget, !(plan.target...100_000).contains(goal) { return nil }
        let normalizedOptions: [TaskOption]? = plan.options.map { options in
            options.map { opt in
                var copy = opt
                copy.title = opt.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return copy
            }
        }
        if let opts = normalizedOptions {
            let titles = opts.map { $0.title.lowercased() }
            guard (2...8).contains(opts.count), Set(titles).count == opts.count, Set(opts.map(\.id)).count == opts.count,
                  opts.allSatisfy({ !$0.title.isEmpty && $0.title.count <= 30 && $0.title.rangeOfCharacter(from: .newlines) == nil }) else {
                return nil
            }
        }

        advanceDay(to: now)
        guard let primaryIndex = tasks.firstIndex(where: { $0.id == plan.primaryID && $0.isLearningActive }),
              let secondaryIndex = tasks.firstIndex(where: { $0.id == plan.secondaryID && $0.isLearningActive }) else {
            return nil
        }

        let primary = tasks[primaryIndex]
        let secondary = tasks[secondaryIndex]
        let insertIndex = min(primaryIndex, secondaryIndex)
        let sameMeasure: (LearningTask) -> Bool = { task in
            task.unit == plan.unit && (plan.unit != .count || task.countUnit == normalizedCountUnit)
        }

        var merged: LearningTask
        switch plan.historySource {
        case .keepPrimary:
            retainLearningProgress(secondary)
            merged = Self.buildInheritedTask(
                base: primary, title: trimmedTitle, categoryID: plan.categoryID,
                unit: plan.unit, countUnit: normalizedCountUnit, target: plan.target,
                goalTarget: plan.goalTarget, daily: plan.daily, scheduledDate: plan.scheduledDate,
                completionRequired: plan.completionRequired, options: normalizedOptions,
                keepProgress: sameMeasure(primary), currentDay: currentDay,
                retainBase: { retainLearningProgress(primary) }
            )
            merged.phaseIDs = plan.phaseIDs
        case .keepSecondary:
            retainLearningProgress(primary)
            merged = Self.buildInheritedTask(
                base: secondary, title: trimmedTitle, categoryID: plan.categoryID,
                unit: plan.unit, countUnit: normalizedCountUnit, target: plan.target,
                goalTarget: plan.goalTarget, daily: plan.daily, scheduledDate: plan.scheduledDate,
                completionRequired: plan.completionRequired, options: normalizedOptions,
                keepProgress: sameMeasure(secondary), currentDay: currentDay,
                retainBase: { retainLearningProgress(secondary) }
            )
            merged.phaseIDs = plan.phaseIDs
        case .fresh:
            retainLearningProgress(primary)
            retainLearningProgress(secondary)
            let activeTarget = plan.daily || Calendar.current.isDate(plan.scheduledDate, inSameDayAs: currentDay) ? plan.target : 0
            merged = LearningTask(
                title: trimmedTitle, categoryID: plan.categoryID, unit: plan.unit, target: plan.target,
                goalTarget: plan.goalTarget, daily: plan.daily, scheduledDate: plan.scheduledDate,
                createdAt: now, activeTarget: activeTarget, countUnit: normalizedCountUnit,
                options: normalizedOptions, selectedOptionID: normalizedOptions?.first?.id,
                completionRequired: plan.completionRequired, phaseIDs: plan.phaseIDs
            )
        case .combineBoth:
            var combined = Self.buildCombinedTask(
                primary: primary, secondary: secondary, title: trimmedTitle, categoryID: plan.categoryID,
                unit: plan.unit, countUnit: normalizedCountUnit, target: plan.target,
                goalTarget: plan.goalTarget, daily: plan.daily, scheduledDate: plan.scheduledDate,
                completionRequired: plan.completionRequired, options: normalizedOptions,
                pMatch: sameMeasure(primary), sMatch: sameMeasure(secondary), currentDay: currentDay
            )
            combined.phaseIDs = plan.phaseIDs
            if !sameMeasure(primary) { retainLearningProgress(primary) }
            if !sameMeasure(secondary) { retainLearningProgress(secondary) }
            if !combined.isActionable(on: currentDay) {
                if sameMeasure(primary) && primary.isActionable(on: currentDay) { retainLearningProgress(primary) }
                if sameMeasure(secondary) && secondary.isActionable(on: currentDay) { retainLearningProgress(secondary) }
            }
            combined.reconcilePendingAdvance(on: currentDay)
            merged = combined
            mergeHistoryRecords(from: secondary, into: primary, mergedTitle: trimmedTitle, preferredUnit: plan.unit)
        }

        tasks.removeAll { $0.id == primary.id || $0.id == secondary.id }
        tasks.insert(merged, at: min(insertIndex, tasks.count))
        switch plan.historySource {
        case .keepPrimary:
            reconcileOptionAllocationsForUpdatedOptions(for: primary.id, newOptions: normalizedOptions)
            reconcileOptionAllocations(for: primary.id)
        case .keepSecondary:
            reconcileOptionAllocationsForUpdatedOptions(for: secondary.id, newOptions: normalizedOptions)
            reconcileOptionAllocations(for: secondary.id)
        case .combineBoth:
            mergeOptionAllocations(from: secondary.id, into: primary.id, mergedOptions: normalizedOptions)
        case .fresh:
            break
        }
        return merged.id
    }

    private static func buildInheritedTask(
        base: LearningTask, title: String, categoryID: UUID?, unit: TaskUnit, countUnit: String?,
        target: Int, goalTarget: Int?, daily: Bool, scheduledDate: Date, completionRequired: Bool,
        options: [TaskOption]?, keepProgress: Bool, currentDay: Date, retainBase: () -> Void
    ) -> LearningTask {
        var updated = base
        updated.title = title
        updated.categoryID = categoryID
        updated.unit = unit
        updated.countUnit = countUnit
        updated.options = options
        updated.selectedOptionID = options?.first(where: { $0.id == base.selectedOptionID })?.id ?? options?.first?.id
        updated.target = target
        updated.goalTarget = goalTarget
        updated.daily = daily
        updated.completionRequired = completionRequired
        updated.scheduledDate = scheduledDate

        if keepProgress {
            updated.optionCompleted = remapOptionCompleted(base.optionCompleted, totalCompleted: base.completed,
                                                           options: options, selectedID: updated.selectedOptionID)
        } else {
            retainBase()
            updated.completed = 0
            updated.carryOver = 0
            updated.activeAdvance = nil
            updated.advanceCredit = nil
            updated.advanceDate = nil
            updated.advanceSent = nil
            updated.optionCompleted = nil
        }

        let scheduleChanged = base.daily != daily || (!daily && !Calendar.current.isDate(base.scheduledDate, inSameDayAs: scheduledDate))
        if scheduleChanged {
            updated.activeTarget = updated.isScheduled(on: currentDay) ? target : 0
        } else if (base.activeTarget ?? base.target) > 0 {
            updated.activeTarget = target
        }
        updated.reconcilePendingAdvance(on: currentDay)
        if keepProgress && base.isActionable(on: currentDay) && !updated.isActionable(on: currentDay) {
            retainBase()
        }
        return updated
    }

    private static func buildCombinedTask(
        primary: LearningTask, secondary: LearningTask, title: String, categoryID: UUID?,
        unit: TaskUnit, countUnit: String?, target: Int, goalTarget: Int?, daily: Bool,
        scheduledDate: Date, completionRequired: Bool, options: [TaskOption]?,
        pMatch: Bool, sMatch: Bool, currentDay: Date
    ) -> LearningTask {
        var combined = primary
        combined.createdAt = min(primary.createdAt, secondary.createdAt)
        combined.title = title
        combined.categoryID = categoryID
        combined.unit = unit
        combined.countUnit = countUnit
        combined.options = options
        combined.selectedOptionID = options?.first(where: { $0.id == primary.selectedOptionID })?.id
            ?? options?.first(where: { $0.id == secondary.selectedOptionID })?.id
            ?? options?.first?.id
        combined.target = target
        combined.goalTarget = goalTarget
        combined.daily = daily
        combined.scheduledDate = scheduledDate
        combined.completionRequired = completionRequired
        combined.activeTarget = daily || Calendar.current.isDate(scheduledDate, inSameDayAs: currentDay) ? target : 0

        let matching = [pMatch ? primary : nil, sMatch ? secondary : nil].compactMap { $0 }
        if matching.isEmpty {
            combined.completed = 0
            combined.carryOver = 0
            combined.activeAdvance = nil
            combined.advanceCredit = nil
            combined.advanceDate = nil
            combined.advanceSent = nil
            combined.optionCompleted = nil
        } else {
            combined.completed = min(1_000_000, matching.reduce(0) { $0 + $1.completed })
            combined.carryOver = min(1_000_000, matching.reduce(0) { $0 + $1.carryOver })
            let totalActiveAdvance = matching.reduce(0) { $0 + ($1.activeAdvance ?? 0) }
            combined.activeAdvance = totalActiveAdvance > 0 ? totalActiveAdvance : nil

            let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: currentDay)
            let pendingAdvances = matching.filter { task in
                guard let nextDay, let advDate = task.advanceDate else { return false }
                return Calendar.current.isDate(advDate, inSameDayAs: nextDay)
            }
            let totalCredit = pendingAdvances.reduce(0) { $0 + ($1.advanceCredit ?? 0) }
            let totalSent = pendingAdvances.reduce(0) { $0 + ($1.advanceSent ?? 0) }
            combined.advanceCredit = totalCredit > 0 ? totalCredit : nil
            combined.advanceSent = totalSent > 0 ? totalSent : nil
            combined.advanceDate = totalCredit > 0 ? nextDay : nil

            var rawOptions: [UUID: Int] = [:]
            for task in matching {
                if let map = task.optionCompleted, !map.isEmpty {
                    for (optID, val) in map where val > 0 { rawOptions[optID, default: 0] += val }
                } else if task.completed > 0, let fallback = task.selectedOption?.id ?? options?.first?.id {
                    rawOptions[fallback, default: 0] += task.completed
                }
            }
            combined.optionCompleted = remapOptionCompleted(rawOptions.isEmpty ? nil : rawOptions,
                                                            totalCompleted: combined.completed,
                                                            options: options, selectedID: combined.selectedOptionID)
        }
        return combined
    }

    private static func remapOptionCompleted(
        _ raw: [UUID: Int]?, totalCompleted: Int, options: [TaskOption]?, selectedID: UUID?
    ) -> [UUID: Int]? {
        guard let options, !options.isEmpty else { return nil }
        let fallbackID = selectedID ?? options[0].id
        if let raw, !raw.isEmpty {
            let validIDs = Set(options.map(\.id))
            var mapped: [UUID: Int] = [:]
            var orphaned = 0
            for (optID, val) in raw where val > 0 {
                if validIDs.contains(optID) { mapped[optID, default: 0] += val }
                else { orphaned += val }
            }
            if orphaned > 0 { mapped[fallbackID, default: 0] += orphaned }
            return mapped.isEmpty ? nil : mapped
        }
        return totalCompleted > 0 ? [fallbackID: totalCompleted] : nil
    }

    private mutating func mergeHistoryRecords(
        from secondary: LearningTask, into primary: LearningTask, mergedTitle: String, preferredUnit: TaskUnit
    ) {
        if var records = dayRecords {
            for (key, var record) in records where !Calendar.current.isDate(record.date, inSameDayAs: currentDay) {
                let idxA = record.tasks.firstIndex { $0.id == primary.id }
                let idxB = record.tasks.firstIndex { $0.id == secondary.id }
                if idxA == nil, let b = idxB {
                    record.tasks[b].id = primary.id
                    record.deletedTaskIDs?.removeAll { $0 == primary.id }
                    if let credit = record.legacyCredit?.removeValue(forKey: secondary.id) {
                        var map = record.legacyCredit ?? [:]
                        map[primary.id, default: 0] += credit
                        record.legacyCredit = map
                    }
                    records[key] = record
                } else if let a = idxA, let b = idxB {
                    let rowA = record.tasks[a]
                    let rowB = record.tasks[b]
                    let sameUnit = rowA.unit == rowB.unit && (rowA.unit != .count || rowA.countUnit == rowB.countUnit)
                    if sameUnit {
                        record.tasks[a] = Self.combineDayRow(rowA, rowB, title: mergedTitle, record: record)
                        record.tasks.remove(at: b)
                        if let credit = record.legacyCredit?.removeValue(forKey: secondary.id) {
                            var map = record.legacyCredit ?? [:]
                            map[primary.id, default: 0] += credit
                            record.legacyCredit = map
                        }
                    } else if rowB.unit == preferredUnit && rowA.unit != preferredUnit {
                        record.tasks[a].id = secondary.id
                        record.tasks[b].id = primary.id
                        if var map = record.legacyCredit {
                            let cA = map.removeValue(forKey: primary.id)
                            let cB = map.removeValue(forKey: secondary.id)
                            if let cA { map[secondary.id] = cA }
                            if let cB { map[primary.id] = cB }
                            record.legacyCredit = map.isEmpty ? nil : map
                        }
                    }
                    records[key] = record
                }
            }
            dayRecords = records
        }

        if let notes = taskNotes {
            var remaining: [TaskNote] = []
            for var note in notes {
                guard note.taskID == secondary.id else { remaining.append(note); continue }
                if let matchIndex = remaining.firstIndex(where: {
                    $0.taskID == primary.id && Calendar.current.isDate($0.day, inSameDayAs: note.day)
                }) {
                    let combined = remaining[matchIndex].content + "\n\n[\(secondary.title)] " + note.content
                    remaining[matchIndex].content = String(combined.prefix(10_000))
                    remaining[matchIndex].updatedAt = max(remaining[matchIndex].updatedAt, note.updatedAt)
                } else {
                    note.taskID = primary.id
                    note.title = mergedTitle
                    remaining.append(note)
                }
            }
            // In case a primary note appeared after a secondary note in the original array
            var deduped: [TaskNote] = []
            for note in remaining {
                if note.taskID == primary.id,
                   let existingIdx = deduped.firstIndex(where: {
                       $0.taskID == primary.id && Calendar.current.isDate($0.day, inSameDayAs: note.day)
                   }) {
                    let combined = deduped[existingIdx].content + "\n\n" + note.content
                    deduped[existingIdx].content = String(combined.prefix(10_000))
                    deduped[existingIdx].updatedAt = max(deduped[existingIdx].updatedAt, note.updatedAt)
                } else {
                    deduped.append(note)
                }
            }
            taskNotes = deduped
        }

        if var conversions = taskWorkConversions {
            for idx in conversions.indices where conversions[idx].taskID == secondary.id {
                conversions[idx].taskID = primary.id
            }
            taskWorkConversions = conversions
        }

        if var lifecycle = taskLifecycleRecords {
            for idx in lifecycle.indices where lifecycle[idx].taskID == secondary.id {
                lifecycle[idx].taskID = primary.id
            }
            taskLifecycleRecords = lifecycle
        }
    }

    private static func combineDayRow(
        _ rowA: DayTaskRecord, _ rowB: DayTaskRecord, title: String, record: DayLearningRecord
    ) -> DayTaskRecord {
        var combined = rowA
        combined.title = title
        combined.baseline += rowB.baseline
        if rowA.goal != nil || rowB.goal != nil {
            combined.goal = (rowA.goal ?? rowA.baseline) + (rowB.goal ?? rowB.baseline)
        }
        combined.carryOver = min(1_000_000, rowA.carryOver + rowB.carryOver)
        combined.completed = min(1_000_000, rowA.completed + rowB.completed)
        if rowA.progressRecorded != nil || rowB.progressRecorded != nil {
            combined.progressRecorded = record.hasProgress(for: rowA) || record.hasProgress(for: rowB)
        }
        if rowA.advanceSent != nil || rowB.advanceSent != nil {
            combined.advanceSent = (rowA.advanceSent ?? 0) + (rowB.advanceSent ?? 0)
        }
        if rowA.advanceReceived != nil || rowB.advanceReceived != nil {
            combined.advanceReceived = (rowA.advanceReceived ?? 0) + (rowB.advanceReceived ?? 0)
        }
        if rowA.completionRequired != nil || rowB.completionRequired != nil {
            combined.completionRequired = rowA.isRequired || rowB.isRequired
        }
        var mergedOpts: [TaskOption] = []
        var seenOptIDs: Set<UUID> = []
        for opt in (rowA.options ?? []) + (rowB.options ?? []) where seenOptIDs.insert(opt.id).inserted {
            mergedOpts.append(opt)
        }
        combined.options = mergedOpts.isEmpty ? nil : mergedOpts

        var progOrder: [UUID] = []
        var progByID: [UUID: TaskOptionProgress] = [:]
        for entry in (rowA.optionProgress ?? []) + (rowB.optionProgress ?? []) {
            if var existing = progByID[entry.id] {
                existing.completed += entry.completed
                progByID[entry.id] = existing
            } else {
                progOrder.append(entry.id)
                progByID[entry.id] = entry
            }
        }
        let mergedProg = progOrder.compactMap { progByID[$0] }
        combined.optionProgress = mergedProg.isEmpty ? nil : mergedProg
        return combined
    }
}
