import Foundation

extension WorkspaceData {
    func leave(on date: Date) -> LeaveRecord? {
        leaves.first { $0.contains(Calendar.current.startOfDay(for: date)) }
    }
    func status(on date: Date) -> DayStatus {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: currentDay) { return currentLearningRecord().status }
        if leave(on: date) != nil { return .leave }
        if isRestDay(on: date) { return .rest }
        return history[Self.dayKey(date)] ?? .neutral
    }
    static var gregorianCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = Calendar.current.timeZone
        return cal
    }
    static func dayKey(_ date: Date) -> String {
        let parts = gregorianCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // Settle each elapsed day once, retaining only the outstanding amount.
    mutating func advanceDay(to now: Date, recordDetails: Bool = true) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        currentDay = calendar.startOfDay(for: currentDay)
        guard currentDay < today else { return }
        while currentDay < today {
            let day = currentDay
            let leave = leave(on: day)
            let rest = leave == nil && isRestDay(on: day)
            let record = currentLearningRecord()
            if let count = studyDaysBeforeCurrentDay, record.hasStudyActivity {
                studyDaysBeforeCurrentDay = count + 1
            }
            if recordDetails {
                if dayRecords == nil { dayRecords = [:] }
                dayRecords?[Self.dayKey(day)] = record
            }
            history[Self.dayKey(day)] = record.status
            let recordedTaskIDs = Set(record.tasks.map(\.id))
            for index in tasks.indices {
                let task = tasks[index]
                tasks[index].advanceSent = nil
                guard task.isLearningActive, recordedTaskIDs.contains(task.id) else { continue }
                if task.isDailyQuiz {
                    tasks[index].carryOver = 0
                } else if task.isActionable(on: day) {
                    // Optional tasks and off-phase tasks skip fresh debt while preserving older carryover.
                    tasks[index].carryOver = DayTaskRecord(task: task, requiredOverride: isTaskRequiredInCurrentPhase(task))
                        .outgoingCarry(skipFreshQuota: leave?.carryForward == false || rest)
                }
                // A rescheduled task's retained work belongs to the day it was recorded.
                tasks[index].completed = 0
                tasks[index].optionCompleted = nil
            }
            guard let nextRaw = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let next = calendar.startOfDay(for: nextRaw)
            currentDay = next
            for index in tasks.indices {
                let task = tasks[index]
                if task.isLearningActive {
                    let scheduled = task.isScheduled(on: next)
                    tasks[index].activeTarget = scheduled ? task.target : 0
                    let appliesToday = scheduled && task.daily && task.advanceDate.map {
                        calendar.isDate($0, inSameDayAs: next)
                    } == true
                    tasks[index].activeAdvance = appliesToday ? task.advanceCredit : nil
                }
                tasks[index].advanceCredit = nil
                tasks[index].advanceDate = nil
            }
        }
    }

}
