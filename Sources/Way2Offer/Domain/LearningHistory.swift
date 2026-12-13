import Foundation

enum HistoryPeriod: String, CaseIterable, Identifiable {
    case week, month, year
    var id: String { rawValue }
    func label(_ language: AppLanguage) -> String {
        switch self {
        case .week: language.text("周", "Week")
        case .month: language.text("月", "Month")
        case .year: language.text("年", "Year")
        }
    }
    var component: Calendar.Component {
        switch self { case .week: .weekOfYear; case .month: .month; case .year: .year }
    }
    func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        var calendar = calendar
        calendar.firstWeekday = 2; calendar.minimumDaysInFirstWeek = 4
        return calendar.dateInterval(of: component, for: date)!
    }
}

struct LearningHistoryDay: Identifiable {
    var date: Date
    var status: DayStatus
    var record: DayLearningRecord?
    var notes: [TaskNote]
    var isToday: Bool
    var id: String { WorkspaceData.dayKey(date) }
    var isInProgress: Bool { isToday && status == .missed }
    var completedTasks: Int {
        guard let record else { return 0 }
        return record.tasks.filter { $0.isRequired && record.hasProgress(for: $0) && ($0.baseline > 0 || $0.totalTarget > 0) && $0.completed >= $0.totalTarget }.count
    }
    var requiredTasks: Int {
        guard let record else { return 0 }
        return record.tasks.filter { $0.isRequired && record.hasProgress(for: $0) && ($0.baseline > 0 || $0.totalTarget > 0) }.count
    }
    var hasContent: Bool { record?.tasks.isEmpty == false || !notes.isEmpty || status != .neutral }
}

struct LearningHistorySummary {
    let days: [LearningHistoryDay]
    var met: Int { days.filter { $0.status == .complete }.count }
    var excellent: Int { days.filter { $0.status == .excellent }.count }
    var missed: Int { days.filter { $0.status == .missed && !$0.isToday }.count }
    var leave: Int { days.filter { $0.status == .leave }.count }
    var rest: Int { days.filter { $0.status == .rest }.count }
    var noteCount: Int { days.reduce(0) { $0 + $1.notes.count } }
    // Do not add quantities with unlike units, or reconstruct missing legacy totals.
    var completedTasks: Int { days.reduce(0) { $0 + $1.completedTasks } }
    var requiredTasks: Int { days.reduce(0) { $0 + $1.requiredTasks } }

    /// Group by task identity and recorded unit; names may change and equal
    /// names do not imply the same task. Today's live record is included once.
    var learningAmounts: [TaskLearningAmount] {
        var totals: [TaskLearningAmount] = []
        var indices: [TaskLearningAmount.ID: Int] = [:]
        for day in days.sorted(by: { $0.date > $1.date }) {
            guard let record = day.record else { continue }
            for row in record.tasks where record.hasProgress(for: row) && row.completed > 0 {
                let custom = row.unit == .count ? row.countUnit?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                let id = TaskLearningAmount.ID(taskID: row.id, unit: row.unit,
                                               countUnit: custom?.isEmpty == false ? custom : nil)
                let index: Int
                if let existing = indices[id] {
                    totals[existing].completed += row.completed
                    index = existing
                } else {
                    index = totals.count
                    indices[id] = index
                    totals.append(TaskLearningAmount(id: id, title: row.title, completed: row.completed))
                }
                for opt in row.optionProgress ?? [] where opt.completed > 0 {
                    if let optIdx = totals[index].optionProgress.firstIndex(where: { $0.title == opt.title }) {
                        totals[index].optionProgress[optIdx].completed += opt.completed
                    } else {
                        totals[index].optionProgress.append(opt)
                    }
                }
            }
        }
        return totals
    }
}

struct TaskLearningAmount: Identifiable, Equatable {
    struct ID: Hashable {
        var taskID: UUID
        var unit: TaskUnit
        var countUnit: String?
    }
    let id: ID
    let title: String
    var completed: Int
    var optionProgress: [TaskOptionProgress] = []
}

struct TaskWorkDay: Identifiable, Equatable {
    var date: Date
    var title: String
    var completed: Int
    var unit: TaskUnit
    var countUnit: String?
    var optionProgress: [TaskOptionProgress]?
    var id: String { WorkspaceData.dayKey(date) }
}

struct TaskOptionUnitTotal: Identifiable, Equatable {
    var title: String
    var unit: TaskUnit
    var countUnit: String?
    var total: Int
    var id: String { "\(title)|\(unit.rawValue)|\(countUnit ?? "")" }
}

struct TaskOptionBreakdownItem: Identifiable, Equatable {
    var id: String
    var optionID: UUID?
    var title: String
    var recorded: Int
    var allocated: Int
    var total: Int { recorded + allocated }
    var isCurrentOption: Bool
}

struct TaskOptionUnitBreakdown: Identifiable, Equatable {
    var unit: TaskUnit
    var countUnit: String?
    var total: Int
    var items: [TaskOptionBreakdownItem]
    var unattributedPool: Int
    var allocatedTotal: Int
    var remainingUnattributed: Int
    var id: String { TaskWorkUnitTotal(unit: unit, countUnit: countUnit, total: 0).id }
}

struct TaskAccumulatedWork: Equatable {
    var days: [TaskWorkDay]
    var conversions: [TaskWorkConversion] = []
    var allocations: [TaskOptionAllocation] = []
    var currentOptions: [TaskOption] = []

    var optionTotals: [TaskOptionUnitTotal] {
        var result: [TaskOptionUnitTotal] = []
        for breakdown in optionBreakdowns {
            let nonZero = breakdown.items.filter { $0.total > 0 }
                .sorted { $0.total > $1.total }
            for item in nonZero {
                result.append(TaskOptionUnitTotal(
                    title: item.title, unit: breakdown.unit, countUnit: breakdown.countUnit, total: item.total
                ))
            }
        }
        return result
    }

    var optionBreakdowns: [TaskOptionUnitBreakdown] {
        let groups = Dictionary(grouping: replayedDays) {
            TaskWorkUnitTotal(unit: $0.unit, countUnit: $0.countUnit, total: 0).id
        }
        let optionByID = Dictionary(uniqueKeysWithValues: currentOptions.map { ($0.id, $0) })
        let optionByTitle = Dictionary(uniqueKeysWithValues: currentOptions.map {
            ($0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), $0)
        })
        func canonical(id: UUID, title: String) -> (key: String, optionID: UUID?, title: String) {
            if let match = optionByID[id] { return ("id:\(match.id.uuidString)", match.id, match.title) }
            let norm = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = optionByTitle[norm.lowercased()] { return ("id:\(match.id.uuidString)", match.id, match.title) }
            return ("legacy:\(norm.lowercased())", nil, norm.isEmpty ? title : norm)
        }
        return groups.values.compactMap { rows -> TaskOptionUnitBreakdown? in
            guard let first = rows.first else { return nil }
            let normalizedCU = TaskWorkUnitTotal.normalizedCountUnit(first.unit, first.countUnit)
            let unitID = TaskWorkUnitTotal(unit: first.unit, countUnit: normalizedCU, total: 0).id
            let total = rows.reduce(0) { $0 + $1.completed }
            var recordedByKey: [String: Int] = [:]
            var legacyOrder: [String] = []
            var legacyTitle: [String: String] = [:]
            for day in rows {
                for opt in day.optionProgress ?? [] where opt.completed > 0 {
                    let c = canonical(id: opt.id, title: opt.title)
                    recordedByKey[c.key, default: 0] += opt.completed
                    if c.optionID == nil, legacyTitle[c.key] == nil {
                        legacyOrder.append(c.key); legacyTitle[c.key] = c.title
                    }
                }
            }
            let rawRecordedSum = recordedByKey.values.reduce(0, +)
            if rawRecordedSum > total {
                var excess = rawRecordedSum - total
                for key in (currentOptions.map { "id:\($0.id.uuidString)" } + legacyOrder).reversed() where excess > 0 {
                    guard let val = recordedByKey[key], val > 0 else { continue }
                    let take = min(val, excess); recordedByKey[key] = val - take; excess -= take
                }
            }
            let recordedSum = recordedByKey.values.reduce(0, +)
            let pool = max(0, total - recordedSum)
            var allocByKey: [String: Int] = [:]
            for alloc in allocations where alloc.unitKey == unitID && alloc.amount > 0 {
                let c = canonical(id: alloc.optionID, title: alloc.optionTitle)
                allocByKey[c.key, default: 0] += alloc.amount
                if c.optionID == nil, legacyTitle[c.key] == nil {
                    legacyOrder.append(c.key); legacyTitle[c.key] = c.title
                }
            }
            let orderedKeys = currentOptions.map { "id:\($0.id.uuidString)" } + legacyOrder
            var excessAlloc = allocByKey.values.reduce(0, +) - pool
            if excessAlloc > 0 {
                for key in orderedKeys.reversed() where excessAlloc > 0 {
                    guard let val = allocByKey[key], val > 0 else { continue }
                    let take = min(val, excessAlloc); allocByKey[key] = val - take; excessAlloc -= take
                }
            }
            var items: [TaskOptionBreakdownItem] = currentOptions.map { opt in
                let key = "id:\(opt.id.uuidString)"
                return TaskOptionBreakdownItem(
                    id: key, optionID: opt.id, title: opt.title,
                    recorded: recordedByKey[key] ?? 0, allocated: allocByKey[key] ?? 0, isCurrentOption: true
                )
            }
            for key in legacyOrder {
                let rec = recordedByKey[key] ?? 0, alc = allocByKey[key] ?? 0
                if rec > 0 || alc > 0 {
                    items.append(TaskOptionBreakdownItem(
                        id: key, optionID: nil, title: legacyTitle[key] ?? "",
                        recorded: rec, allocated: alc, isCurrentOption: false
                    ))
                }
            }
            let allocatedTotal = items.reduce(0) { $0 + $1.allocated }
            return TaskOptionUnitBreakdown(
                unit: first.unit, countUnit: normalizedCU, total: total, items: items,
                unattributedPool: pool, allocatedTotal: allocatedTotal,
                remainingUnattributed: max(0, pool - allocatedTotal)
            )
        }.sorted { $0.id < $1.id }
    }

    private var replayedDays: [TaskWorkDay] {
        // Replay conversions over the original records so backfills and deletions
        // still affect the cumulative amount. Daily quotas and history stay intact.
        var amounts = days
        for conversion in conversions where conversion.source.total > 0 {
            let matching = amounts.filter {
                $0.date <= conversion.throughDay &&
                TaskWorkUnitTotal(unit: $0.unit, countUnit: $0.countUnit, total: 0).id == conversion.source.id
            }
            guard var combined = matching.first else { continue }
            let total = matching.reduce(0) { $0 + $1.completed }
            amounts.removeAll {
                $0.date <= conversion.throughDay &&
                TaskWorkUnitTotal(unit: $0.unit, countUnit: $0.countUnit, total: 0).id == conversion.source.id
            }
            let newTotal = Int((Double(total) * Double(conversion.convertedTotal) / Double(conversion.source.total)).rounded())
            combined.date = conversion.throughDay
            combined.unit = conversion.unit
            combined.countUnit = conversion.countUnit
            combined.completed = newTotal
            combined.optionProgress = Self.scaleOptionProgress(
                from: matching, sourceTotal: conversion.source.total,
                convertedTotal: conversion.convertedTotal, cappedAt: newTotal
            )
            if combined.completed > 0 { amounts.append(combined) }
        }
        return amounts
    }

    private static func scaleOptionProgress(
        from rows: [TaskWorkDay], sourceTotal: Int, convertedTotal: Int, cappedAt: Int
    ) -> [TaskOptionProgress]? {
        guard cappedAt > 0, sourceTotal > 0, convertedTotal > 0 else { return nil }
        var order: [UUID] = []
        var byID: [UUID: TaskOptionProgress] = [:]
        for day in rows {
            for opt in day.optionProgress ?? [] where opt.completed > 0 {
                if var existing = byID[opt.id] {
                    existing.completed += opt.completed; byID[opt.id] = existing
                } else {
                    order.append(opt.id); byID[opt.id] = opt
                }
            }
        }
        let aggregated = order.compactMap { byID[$0] }
        let rawSum = aggregated.reduce(0) { $0 + $1.completed }
        guard rawSum > 0 else { return nil }
        let targetOptSum = min(cappedAt, Int((Double(rawSum) * Double(convertedTotal) / Double(sourceTotal)).rounded()))
        guard targetOptSum > 0 else { return nil }
        let scaled = TaskOptionAllocation.distributeProportionally(weights: aggregated.map(\.completed), targetSum: targetOptSum)
        let result = zip(aggregated, scaled).compactMap { opt, amount -> TaskOptionProgress? in
            amount > 0 ? TaskOptionProgress(id: opt.id, title: opt.title, completed: amount) : nil
        }
        return result.isEmpty ? nil : result
    }

    var totalsByUnit: [TaskWorkUnitTotal] {
        let groups = Dictionary(grouping: replayedDays) {
            TaskWorkUnitTotal(unit: $0.unit, countUnit: $0.countUnit, total: 0).id
        }
        return groups.values.compactMap { rows in
            guard let first = rows.first else { return nil }
            return TaskWorkUnitTotal(unit: first.unit, countUnit: first.countUnit,
                                     total: rows.reduce(0) { $0 + $1.completed })
        }.sorted { $0.label < $1.label }
    }
    var activeDays: Int { days.count }
}

struct TaskWorkUnitTotal: Codable, Identifiable, Equatable {
    var unit: TaskUnit
    var countUnit: String?
    var total: Int
    var label: String {
        let custom = unit == .count ? countUnit?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        return unit.rawValue + "|" + (custom ?? "")
    }
    var id: String { label }
}

struct TaskWorkConversionInput {
    var source: TaskWorkUnitTotal
    var convertedTotal: Int
}

struct TaskWorkConversion: Codable, Equatable {
    var taskID: UUID
    var throughDay: Date
    var source: TaskWorkUnitTotal
    var unit: TaskUnit
    var countUnit: String?
    // Zero discards this quantity from cumulative totals only.
    var convertedTotal: Int
}

extension WorkspaceData {
    var pastStudyDayCount: Int {
        if let studyDaysBeforeCurrentDay { return studyDaysBeforeCurrentDay }
        let dates = (dayRecords ?? [:]).values.filter {
            $0.date < currentDay && $0.hasStudyActivity
        }.map { Self.dayKey($0.date) }
        return Set(dates).count
    }

    var studiedDayCount: Int {
        pastStudyDayCount + (currentLearningRecord().hasStudyActivity ? 1 : 0)
    }

    struct StatusCounts: Equatable {
        var studied: Int
        var met: Int
        var excellent: Int
        var missed: Int
        var leave: Int
        var rest: Int
    }

    /// Single-pass status tally across historical days and today's live state.
    func statusCounts() -> StatusCounts {
        let todayKey = Self.dayKey(currentDay)
        let todayRecord = currentLearningRecord()
        let todayStatus = todayRecord.status
        var met = todayStatus == .complete ? 1 : 0
        var excellent = todayStatus == .excellent ? 1 : 0
        var missed = 0
        var leave = todayStatus == .leave ? 1 : 0
        var rest = todayStatus == .rest ? 1 : 0
        for (key, status) in history where key != todayKey {
            switch status {
            case .complete: met += 1
            case .excellent: excellent += 1
            case .missed: missed += 1
            case .leave: leave += 1
            case .rest: rest += 1
            case .neutral: break
            }
        }
        let studied = pastStudyDayCount + (todayRecord.hasStudyActivity ? 1 : 0)
        return StatusCounts(studied: studied, met: met, excellent: excellent, missed: missed, leave: leave, rest: rest)
    }

    /// Computes accumulated work for all requested task IDs in a single pass over `dayRecords`.
    func accumulatedWorkByTask() -> [UUID: TaskAccumulatedWork] {
        var rowsByTask: [UUID: [TaskWorkDay]] = [:]
        for record in (dayRecords ?? [:]).values where !Calendar.current.isDate(record.date, inSameDayAs: currentDay) {
            let dayDate = Calendar.current.startOfDay(for: record.date)
            for row in record.tasks where record.hasProgress(for: row) && row.completed > 0 {
                rowsByTask[row.id, default: []].append(
                    TaskWorkDay(date: dayDate, title: row.title, completed: row.completed, unit: row.unit,
                                countUnit: row.countUnit, optionProgress: row.optionProgress)
                )
            }
        }
        let today = currentLearningRecord()
        for row in today.tasks where today.hasProgress(for: row) && row.completed > 0 {
            rowsByTask[row.id, default: []].append(
                TaskWorkDay(date: currentDay, title: row.title, completed: row.completed, unit: row.unit,
                            countUnit: row.countUnit, optionProgress: row.optionProgress)
            )
        }
        let conversionsByTask = Dictionary(grouping: taskWorkConversions ?? [], by: \.taskID)
        let allocationsByTask = Dictionary(grouping: taskOptionAllocations ?? [], by: \.taskID)
        let optionsByTask = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.options ?? []) })
        var result: [UUID: TaskAccumulatedWork] = [:]
        let allIDs = Set(rowsByTask.keys).union(conversionsByTask.keys).union(allocationsByTask.keys)
        for id in allIDs {
            let sorted = (rowsByTask[id] ?? []).sorted { $0.date > $1.date }
            result[id] = TaskAccumulatedWork(
                days: sorted,
                conversions: conversionsByTask[id] ?? [],
                allocations: allocationsByTask[id] ?? [],
                currentOptions: optionsByTask[id] ?? []
            )
        }
        return result
    }

    /// Sums each saved day once and overlays today's live row, which is not
    /// persisted until rollover or task archival.
    func accumulatedWork(for taskID: UUID) -> TaskAccumulatedWork {
        var rows: [TaskWorkDay] = []
        for record in (dayRecords ?? [:]).values where !Calendar.current.isDate(record.date, inSameDayAs: currentDay) {
            guard let row = record.tasks.first(where: { $0.id == taskID }), record.hasProgress(for: row), row.completed > 0 else { continue }
            rows.append(TaskWorkDay(date: Calendar.current.startOfDay(for: record.date), title: row.title,
                                    completed: row.completed, unit: row.unit, countUnit: row.countUnit,
                                    optionProgress: row.optionProgress))
        }
        let today = currentLearningRecord()
        if let row = today.tasks.first(where: { $0.id == taskID }), today.hasProgress(for: row), row.completed > 0 {
            rows.append(TaskWorkDay(date: currentDay, title: row.title, completed: row.completed,
                                    unit: row.unit, countUnit: row.countUnit, optionProgress: row.optionProgress))
        }
        rows.sort { $0.date > $1.date }
        let currentOptions = tasks.first(where: { $0.id == taskID })?.options ?? []
        return TaskAccumulatedWork(
            days: rows,
            conversions: (taskWorkConversions ?? []).filter { $0.taskID == taskID },
            allocations: (taskOptionAllocations ?? []).filter { $0.taskID == taskID },
            currentOptions: currentOptions
        )
    }

    func workConversionSources(for taskID: UUID, unit: TaskUnit, countUnit: String?) -> [TaskWorkUnitTotal] {
        var work = accumulatedWork(for: taskID)
        work.days.removeAll { $0.date >= currentDay }
        let destination = TaskWorkUnitTotal(unit: unit, countUnit: countUnit, total: 0).id
        return work.totalsByUnit.filter { $0.id != destination }
    }

    func recordedLearningDay(on date: Date) -> LearningHistoryDay {
        let day = Calendar.current.startOfDay(for: date)
        let today = Calendar.current.isDate(day, inSameDayAs: currentDay)
        let record: DayLearningRecord?
        if today {
            record = currentLearningRecord()
        } else { record = day <= currentDay && dayRecords?[Self.dayKey(day)] != nil ? learningRecord(on: day) : nil }
        return LearningHistoryDay(date: day, status: status(on: day), record: record,
                                  notes: (taskNotes ?? []).filter { Calendar.current.isDate($0.day, inSameDayAs: day) }, isToday: today)
    }

    func learningSummary(period: HistoryPeriod, containing date: Date) -> LearningHistorySummary {
        let interval = period.interval(containing: date)
        let notesByDay = Dictionary(grouping: (taskNotes ?? []).filter { interval.contains($0.day) }, by: { Self.dayKey($0.day) })
        var days: [LearningHistoryDay] = []
        var cursor = interval.start
        while cursor < interval.end && cursor <= currentDay {
            let key = Self.dayKey(cursor)
            let isToday = Calendar.current.isDate(cursor, inSameDayAs: currentDay)
            let record = isToday ? recordedLearningDay(on: cursor).record : (dayRecords?[key] != nil ? learningRecord(on: cursor) : nil)
            let day = LearningHistoryDay(date: cursor, status: status(on: cursor), record: record,
                                         notes: notesByDay[key] ?? [], isToday: isToday)
            if day.hasContent { days.append(day) }
            cursor = Calendar.current.date(byAdding: .day, value: 1, to: cursor)!
        }
        return LearningHistorySummary(days: days)
    }
}
