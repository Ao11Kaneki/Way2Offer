import Foundation

extension WorkspaceData {
    func isRestDay(on date: Date) -> Bool {
        restDays?.contains(Self.dayKey(date)) == true
    }

    /// A day qualifies toward a 5-day streak if it was met/excellent, or if it
    /// was missed while still recording actual study activity (> 0).
    func qualifiesForRestStreak(on date: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard day < currentDay else { return false }
        switch status(on: day) {
        case .complete, .excellent:
            return true
        case .missed:
            return dayRecords?[Self.dayKey(day)]?.hasStudyActivity == true
        case .leave, .rest, .neutral:
            return false
        }
    }

    var consecutiveQualifyingStudyDaysBeforeToday: Int {
        let calendar = Calendar.current
        var count = 0
        var cursor = calendar.date(byAdding: .day, value: -1, to: currentDay)
        while let day = cursor, qualifiesForRestStreak(on: day) {
            count += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: day)
        }
        return count
    }

    var shouldOfferRestToday: Bool {
        guard leave(on: currentDay) == nil, !isRestDay(on: currentDay) else { return false }
        let todayKey = Self.dayKey(currentDay)
        guard restPromptDismissedDay != todayKey else { return false }
        let todayStatus = currentLearningRecord().status
        guard todayStatus != .complete && todayStatus != .excellent else { return false }

        let calendar = Calendar.current
        var hasMetOrExcellent = false
        for offset in 1...5 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: currentDay),
                  qualifiesForRestStreak(on: day) else { return false }
            let dayStatus = status(on: day)
            if dayStatus == .complete || dayStatus == .excellent {
                hasMetOrExcellent = true
            }
        }
        return hasMetOrExcellent
    }

    @discardableResult
    mutating func takeRest(on date: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard leave(on: day) == nil, !isRestDay(on: day) else { return false }
        let key = Self.dayKey(day)
        var days = Set(restDays ?? [])
        days.insert(key)
        restDays = days.sorted()

        if day == currentDay {
            restPromptDismissedDay = nil
        } else if day < currentDay {
            if dayRecords?[key] != nil {
                var record = learningRecord(on: day)
                record.onRest = true
                record.skipFreshQuota = true
                correctLearningRecord(record)
            } else {
                history[key] = .rest
            }
        }
        return true
    }

    @discardableResult
    mutating func addRest(start: Date, days: Int) -> Bool {
        guard (1...365).contains(days) else { return false }
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: start)
        var dates: [Date] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { return false }
            guard leave(on: day) == nil, !isRestDay(on: day) else { return false }
            dates.append(day)
        }
        for day in dates {
            _ = takeRest(on: day)
        }
        return true
    }

    @discardableResult
    mutating func cancelRest(on date: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        let key = Self.dayKey(day)
        guard var days = restDays, let index = days.firstIndex(of: key) else { return false }
        days.remove(at: index)
        restDays = days.isEmpty ? nil : days

        if day == currentDay {
            restPromptDismissedDay = key
        } else if day < currentDay {
            if var record = dayRecords?[key] {
                record.onRest = nil
                record.skipFreshQuota = false
                if record.originalStatus == .rest { record.originalStatus = nil }
                correctLearningRecord(record)
            } else if history[key] == .rest {
                history[key] = .neutral
            }
        }
        return true
    }

    mutating func dismissRestPromptToday() {
        restPromptDismissedDay = Self.dayKey(currentDay)
    }
}
