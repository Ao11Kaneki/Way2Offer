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

struct TaskAccumulatedWork: Equatable {
    var days: [TaskWorkDay]
    var conversions: [TaskWorkConversion] = []
    var optionTotals: [TaskOptionUnitTotal] {
        var counts: [String: TaskOptionUnitTotal] = [:]
        var order: [String] = []
        for day in days {
            for option in day.optionProgress ?? [] where option.completed > 0 {
                let item = TaskOptionUnitTotal(title: option.title, unit: day.unit, countUnit: day.countUnit, total: option.completed)
                if counts[item.id] != nil {
                    counts[item.id]?.total += option.completed
                } else {
                    counts[item.id] = item
                    order.append(item.id)
                }
            }
        }
        return order.compactMap { counts[$0] }
    }
    var totalsByUnit: [TaskWorkUnitTotal] {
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
            combined.date = conversion.throughDay
            combined.unit = conversion.unit
            combined.countUnit = conversion.countUnit
            combined.completed = Int((Double(total) * Double(conversion.convertedTotal) / Double(conversion.source.total)).rounded())
            if combined.completed > 0 { amounts.append(combined) }
        }
        let groups = Dictionary(grouping: amounts) {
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
        var result: [UUID: TaskAccumulatedWork] = [:]
        let allIDs = Set(rowsByTask.keys).union(conversionsByTask.keys)
        for id in allIDs {
            let sorted = (rowsByTask[id] ?? []).sorted { $0.date > $1.date }
            result[id] = TaskAccumulatedWork(days: sorted, conversions: conversionsByTask[id] ?? [])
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
        return TaskAccumulatedWork(days: rows, conversions: (taskWorkConversions ?? []).filter { $0.taskID == taskID })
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
