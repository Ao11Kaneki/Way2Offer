import Foundation

extension WorkspaceData {
    /// Delete one day's quota, progress and note. Incoming debt still flows
    /// through the day; its fresh quota, completion and outgoing prepay do not.
    @discardableResult
    mutating func deleteLearningRecord(for taskID: UUID, on date: Date, now: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard day < currentDay else { return false }
        let key = Self.dayKey(day)
        let hasRow = dayRecords?[key]?.tasks.contains { $0.id == taskID } == true
        let hasNote = taskNotes?.contains {
            $0.taskID == taskID && Calendar.current.isDate($0.day, inSameDayAs: day)
        } == true
        guard hasRow || hasNote else { return false }
        if var record = dayRecords?[key] {
            record.tasks.removeAll { $0.id == taskID }
            if record.deletedTaskIDs == nil { record.deletedTaskIDs = [] }
            if record.deletedTaskIDs?.contains(taskID) == false { record.deletedTaskIDs?.append(taskID) }
            record.updatedAt = now
            if hasRow { correctLearningRecord(record) }
            else { dayRecords?[key] = record }
        }
        taskNotes?.removeAll { $0.taskID == taskID && Calendar.current.isDate($0.day, inSameDayAs: day) }
        reconcileOptionAllocations(for: taskID)
        return true
    }

    func learningRecord(on date: Date) -> DayLearningRecord {
        let day = Calendar.current.startOfDay(for: date)
        if day == currentDay { return currentLearningRecord() }
        if var record = dayRecords?[Self.dayKey(day)] {
            if record.inferred, record.originalStatus == nil { record.originalStatus = history[Self.dayKey(day)] }
            return record
        }
        // Old workspaces only stored a day colour. Never present reconstructed
        // progress as fact or guess old carryover from today's outstanding amount.
        let records = tasks.compactMap { task -> DayTaskRecord? in
            guard Calendar.current.startOfDay(for: task.createdAt) <= day,
                  task.daily || Calendar.current.isDate(task.scheduledDate, inSameDayAs: day) else { return nil }
            let end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
            let actions = (taskLifecycleRecords ?? []).filter { $0.taskID == task.id && $0.date < end }
                .sorted { $0.date < $1.date }
            if let last = actions.last, last.action != .resumed { return nil }
            if actions.isEmpty, let changed = task.stateChangedAt,
               !task.isLearningActive && changed < day { return nil }
            var record = DayTaskRecord(task: task)
            record.baseline = task.target; record.carryOver = 0; record.completed = 0
            record.advanceSent = nil; record.advanceReceived = nil
            record.progressRecorded = false
            record.optionProgress = nil
            return record
        }
        let leave = leave(on: day)
        let rest = leave == nil && isRestDay(on: day)
        return DayLearningRecord(date: day, tasks: records, onLeave: leave != nil,
                                 skipFreshQuota: leave?.carryForward == false || rest, inferred: true,
                                 originalStatus: history[Self.dayKey(day)], onRest: rest ? true : nil)
    }

    func backfillOptions(for row: DayTaskRecord) -> [TaskOption] {
        if let options = row.options { return options }

        // Legacy rows recorded only options with progress. Keep those labels and
        // use compatible options on the current task for entries missing from the snapshot.
        let task = tasks.first { $0.id == row.id && $0.unit == row.unit && $0.countUnit == row.countUnit }
        var options = task?.options ?? []
        for progress in row.optionProgress ?? [] {
            if let index = options.firstIndex(where: { $0.id == progress.id }) {
                options[index].title = progress.title
            } else {
                options.append(TaskOption(id: progress.id, title: progress.title))
            }
        }
        return options
    }

    /// Propagate a changed remainder through the original settlement chain.
    /// A gap, reset, or changed unit ends the chain instead of guessing debt.
    mutating func correctLearningRecord(_ record: DayLearningRecord, creditLegacyCarry: Bool = false) {
        var record = record
        let key = Self.dayKey(record.date)
        let old = dayRecords?[key]
        if record.inferred, creditLegacyCarry, !record.skipFreshQuota {
            // Explicit legacy opt-in: only new baseline completion can offset
            // existing debt. Store the credited boundary to avoid double credit.
            for row in record.tasks where row.isRequired {
                let boundary = min(row.baseline, row.completed)
                let credited = old?.legacyCredit?[row.id] ?? 0
                guard boundary > credited,
                      let index = tasks.firstIndex(where: { $0.id == row.id && $0.unit == row.unit }) else { continue }
                tasks[index].carryOver = max(0, tasks[index].carryOver - (boundary - credited))
                if record.legacyCredit == nil { record.legacyCredit = [:] }
                record.legacyCredit?[row.id] = boundary
            }
        }
        if dayRecords == nil { dayRecords = [:] }
        dayRecords?[key] = record
        history[key] = record.status
        guard let old, !old.inferred else { return }
        // A removed row contributes no fresh quota or completion. Preserve its
        // incoming carry so deleting a day cannot erase debt from earlier days.
        let removed = old.tasks.filter { prior in
            record.deletedTaskIDs?.contains(prior.id) == true && !record.tasks.contains { $0.id == prior.id }
        }
            .map { prior in
                var row = prior
                row.baseline = 0; row.goal = nil; row.completed = 0
                row.advanceSent = nil; row.advanceReceived = nil
                return row
            }
        for row in record.tasks + removed {
            guard let prior = old.tasks.first(where: { $0.id == row.id }) else { continue }
            var previousCarry = prior.outgoingCarry(skipFreshQuota: old.skipFreshQuota)
            var correctedCarry = row.outgoingCarry(skipFreshQuota: record.skipFreshQuota)
            var previousAdvance = prior.advanceSent ?? 0
            var correctedAdvance = row.advanceSent ?? 0
            var cursor = Calendar.current.date(byAdding: .day, value: 1, to: record.date)!
            while cursor < currentDay && (previousCarry != correctedCarry || previousAdvance != correctedAdvance) {
                let nextKey = Self.dayKey(cursor)
                guard var next = dayRecords?[nextKey], !next.inferred,
                      let index = next.tasks.firstIndex(where: { $0.id == row.id }),
                      next.tasks[index].unit == row.unit,
                      next.tasks[index].carryOver == previousCarry,
                      (next.tasks[index].advanceReceived ?? 0) == previousAdvance else { break }
                let originalRow = next.tasks[index]
                next.tasks[index].carryOver = correctedCarry
                next.tasks[index].advanceReceived = correctedAdvance > 0 ? correctedAdvance : nil
                let validSent = next.tasks[index].validAdvanceSent()
                next.tasks[index].advanceSent = validSent > 0 ? validSent : nil
                previousCarry = originalRow.outgoingCarry(skipFreshQuota: next.skipFreshQuota)
                correctedCarry = next.tasks[index].outgoingCarry(skipFreshQuota: next.skipFreshQuota)
                previousAdvance = originalRow.advanceSent ?? 0
                correctedAdvance = next.tasks[index].advanceSent ?? 0
                dayRecords?[nextKey] = next
                history[nextKey] = next.status
                cursor = Calendar.current.date(byAdding: .day, value: 1, to: cursor)!
            }
            if cursor == currentDay, let index = tasks.firstIndex(where: { $0.id == row.id }),
               tasks[index].isLearningActive, tasks[index].unit == row.unit, tasks[index].carryOver == previousCarry,
               (tasks[index].activeAdvance ?? 0) == previousAdvance {
                tasks[index].carryOver = correctedCarry
                tasks[index].activeAdvance = correctedAdvance > 0 ? correctedAdvance : nil
                tasks[index].reconcilePendingAdvance(on: currentDay)
            }
        }
    }
}
