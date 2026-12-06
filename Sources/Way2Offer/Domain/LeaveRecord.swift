import Foundation

struct LeaveRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var days: Int
    var reason: String
    var carryForward: Bool
    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let first = calendar.startOfDay(for: start)
        let end = calendar.date(byAdding: .day, value: days, to: first) ?? first
        return date >= first && date < end
    }
}

extension WorkspaceData {
    /// Backdated leave uses the saved quotas and progress to repair settled debt.
    /// Dates without a snapshot keep their original history beneath the leave.
    @discardableResult
    mutating func addLeave(start: Date, days: Int, reason: String, carryForward: Bool) -> Bool {
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty, (1...365).contains(days) else { return false }
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: start)
        guard let end = calendar.date(byAdding: .day, value: days, to: first) else { return false }
        let leave = LeaveRecord(start: first, days: days, reason: reason, carryForward: carryForward)
        guard !leaves.contains(where: {
            $0.contains(first) || leave.contains(calendar.startOfDay(for: $0.start))
        }) else { return false }
        leaves.append(leave)

        var day = first
        while day < min(end, currentDay) {
            let key = Self.dayKey(day)
            if dayRecords?[key] != nil {
                var record = learningRecord(on: day)
                record.onLeave = true
                record.onRest = nil
                record.skipFreshQuota = !carryForward
                correctLearningRecord(record)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        if var existingRest = restDays {
            existingRest.removeAll { key in
                var cursor = first
                while cursor < end {
                    if Self.dayKey(cursor) == key { return true }
                    guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                    cursor = next
                }
                return false
            }
            restDays = existingRest.isEmpty ? nil : existingRest
        }
        return true
    }

    /// Remove one day without cancelling the other days in a leave interval.
    @discardableResult
    mutating func cancelLeave(on date: Date) -> Bool {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        guard let index = leaves.firstIndex(where: { $0.contains(day) }) else { return false }
        let leave = leaves.remove(at: index)
        let first = calendar.startOfDay(for: leave.start)
        let before = calendar.dateComponents([.day], from: first, to: day).day ?? 0
        let after = leave.days - before - 1
        var remaining: [LeaveRecord] = []
        if before > 0 {
            var prefix = leave
            prefix.days = before
            remaining.append(prefix)
        }
        if after > 0, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            var suffix = leave
            if before > 0 { suffix.id = UUID() }
            suffix.start = next
            suffix.days = after
            remaining.append(suffix)
        }
        leaves.insert(contentsOf: remaining, at: index)

        // Current progress and notes remain untouched. For settled days, use
        // their original quota snapshots to repair downstream carryover.
        if day < currentDay {
            let key = Self.dayKey(day)
            if var record = dayRecords?[key] {
                record.onLeave = false
                record.skipFreshQuota = false
                if record.originalStatus == .leave { record.originalStatus = nil }
                correctLearningRecord(record)
            } else if history[key] == .leave {
                history[key] = .neutral
            }
        }
        return true
    }

    /// End an ongoing interval today; keep its already elapsed leave days.
    @discardableResult
    mutating func cancelRemainingLeave(_ id: UUID, on date: Date) -> Bool {
        let day = Calendar.current.startOfDay(for: date)
        guard let index = leaves.firstIndex(where: { $0.id == id }) else { return false }
        let first = Calendar.current.startOfDay(for: leaves[index].start)
        let elapsed = max(0, Calendar.current.dateComponents([.day], from: first, to: day).day ?? 0)
        guard elapsed < leaves[index].days else { return false }
        if elapsed == 0 { leaves.remove(at: index) }
        else { leaves[index].days = elapsed }
        return true
    }
}

