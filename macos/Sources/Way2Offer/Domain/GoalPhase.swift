import Foundation

struct GoalPhaseInterval: Codable, Equatable {
    var start: Date
    var end: Date?

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date)
        let first = calendar.startOfDay(for: start)
        if day < first { return false }
        if let end { return day <= calendar.startOfDay(for: end) }
        return true
    }
}

struct GoalPhase: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var note: String? = nil
    var intervals: [GoalPhaseInterval] = []
    var endedAt: Date?

    var isEnded: Bool { endedAt != nil }
    var startedAt: Date? { intervals.map(\.start).min() }
    var trimmedNote: String? {
        guard let raw = note?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }
}

extension LearningTask {
    /// Tasks with no assigned phases apply to every phase.
    func matchesPhase(_ activePhaseID: UUID?) -> Bool {
        guard let activePhaseID, let phaseIDs, !phaseIDs.isEmpty else { return true }
        return phaseIDs.contains(activePhaseID)
    }

    func isRequiredInPhase(_ activePhaseID: UUID?) -> Bool {
        isRequired && matchesPhase(activePhaseID)
    }
}

extension WorkspaceData {
    var phases: [GoalPhase] { goalPhases ?? [] }
    var activePhase: GoalPhase? { phases.first { $0.id == activePhaseID && !$0.isEnded } }

    func isTaskActiveInCurrentPhase(_ task: LearningTask) -> Bool {
        task.matchesPhase(activePhase?.id)
    }

    func isTaskRequiredInCurrentPhase(_ task: LearningTask) -> Bool {
        task.isRequiredInPhase(activePhase?.id)
    }

    func phase(on date: Date, calendar: Calendar = .current) -> GoalPhase? {
        if calendar.isDate(date, inSameDayAs: currentDay) { return activePhase }
        let day = calendar.startOfDay(for: date)
        return phases.last { phase in
            phase.intervals.contains { $0.contains(day, calendar: calendar) }
        }
    }

    /// Counts distinct days where tasks belonging to `phaseID` had recorded progress,
    /// plus days active in `phaseID` where general (unassigned) tasks had progress.
    func studiedDayCount(for phaseID: UUID) -> Int {
        studiedDayCountBeforeCurrentDay(for: phaseID) + (hasStudiedToday(for: phaseID) ? 1 : 0)
    }

    func studiedDayCountBeforeCurrentDay(for phaseID: UUID) -> Int {
        guard let phase = phases.first(where: { $0.id == phaseID }) else { return 0 }
        let calendar = Calendar.current
        let taskPhases = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.phaseIDs ?? []) })
        var keys = Set<String>()
        for record in (dayRecords ?? [:]).values where !calendar.isDate(record.date, inSameDayAs: currentDay) {
            let day = calendar.startOfDay(for: record.date)
            let isInPhase = phase.intervals.contains { $0.contains(day, calendar: calendar) }
            let matched = record.tasks.contains { row in
                guard record.hasProgress(for: row), row.completed > 0 else { return false }
                let assigned = taskPhases[row.id] ?? []
                if assigned.contains(phaseID) { return true }
                return assigned.isEmpty && isInPhase
            }
            if matched { keys.insert(Self.dayKey(day)) }
        }
        return keys.count
    }

    func hasStudiedToday(for phaseID: UUID) -> Bool {
        guard phases.contains(where: { $0.id == phaseID }) else { return false }
        let taskPhases = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.phaseIDs ?? []) })
        let isInPhase = activePhase?.id == phaseID
        let record = currentLearningRecord()
        return record.tasks.contains { row in
            guard record.hasProgress(for: row), row.completed > 0 else { return false }
            let assigned = taskPhases[row.id] ?? []
            if assigned.contains(phaseID) { return true }
            return assigned.isEmpty && isInPhase
        }
    }

    @discardableResult
    mutating func addPhase(name: String, note: String? = nil, activate: Bool = true, now: Date = Date()) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 30 else { return nil }
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedNote, trimmedNote.count > 60 { return nil }
        guard !phases.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return nil }
        let day = Calendar.current.startOfDay(for: now)
        var list = phases
        let shouldActivate = activate || activePhase == nil
        if shouldActivate { closeActivePhaseInterval(in: &list, on: day) }
        let normalizedNote = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        let phase = GoalPhase(name: trimmed, note: normalizedNote, intervals: shouldActivate ? [GoalPhaseInterval(start: day, end: nil)] : [])
        list.append(phase)
        goalPhases = list
        if shouldActivate { activePhaseID = phase.id }
        return phase.id
    }

    @discardableResult
    mutating func renamePhase(_ id: UUID, name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 30,
              var list = goalPhases, let index = list.firstIndex(where: { $0.id == id }),
              !list.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return false }
        list[index].name = trimmed
        goalPhases = list
        return true
    }

    @discardableResult
    mutating func updatePhase(_ id: UUID, name: String, note: String?) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 30,
              (trimmedNote?.count ?? 0) <= 60,
              var list = goalPhases, let index = list.firstIndex(where: { $0.id == id }),
              !list.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return false }
        list[index].name = trimmed
        list[index].note = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        goalPhases = list
        return true
    }

    @discardableResult
    mutating func updatePhaseNote(_ id: UUID, note: String?) -> Bool {
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmedNote?.count ?? 0) <= 60,
              var list = goalPhases, let index = list.firstIndex(where: { $0.id == id }) else { return false }
        list[index].note = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        goalPhases = list
        return true
    }

    @discardableResult
    mutating func activatePhase(_ id: UUID, now: Date = Date()) -> Bool {
        guard var list = goalPhases, let index = list.firstIndex(where: { $0.id == id }) else { return false }
        let day = Calendar.current.startOfDay(for: now)
        if activePhaseID == id && !list[index].isEnded { return true }
        closeActivePhaseInterval(in: &list, on: day)
        list[index].endedAt = nil
        if let last = list[index].intervals.indices.last, list[index].intervals[last].end == nil {
            // Already open
        } else if let last = list[index].intervals.indices.last,
                  let end = list[index].intervals[last].end,
                  Calendar.current.isDate(end, inSameDayAs: day) {
            list[index].intervals[last].end = nil
        } else {
            list[index].intervals.append(GoalPhaseInterval(start: day, end: nil))
        }
        goalPhases = list
        activePhaseID = id
        return true
    }

    @discardableResult
    mutating func endPhase(_ id: UUID, now: Date = Date()) -> Bool {
        guard var list = goalPhases, let index = list.firstIndex(where: { $0.id == id }), !list[index].isEnded else { return false }
        let day = Calendar.current.startOfDay(for: now)
        if let last = list[index].intervals.indices.last, list[index].intervals[last].end == nil {
            list[index].intervals[last].end = max(Calendar.current.startOfDay(for: list[index].intervals[last].start), day)
        } else if list[index].intervals.isEmpty {
            list[index].intervals.append(GoalPhaseInterval(start: day, end: day))
        }
        list[index].endedAt = day
        goalPhases = list
        if activePhaseID == id {
            if let next = list.first(where: { !$0.isEnded }) {
                _ = activatePhase(next.id, now: now)
            } else {
                activePhaseID = nil
            }
        }
        return true
    }

    @discardableResult
    mutating func reopenPhase(_ id: UUID, activate: Bool = false, now: Date = Date()) -> Bool {
        guard var list = goalPhases, let index = list.firstIndex(where: { $0.id == id }), list[index].isEnded else { return false }
        list[index].endedAt = nil
        goalPhases = list
        if activate || activePhase == nil {
            return activatePhase(id, now: now)
        }
        return true
    }

    @discardableResult
    mutating func deletePhase(_ id: UUID, now: Date = Date()) -> Bool {
        guard var list = goalPhases, list.contains(where: { $0.id == id }) else { return false }
        list.removeAll { $0.id == id }
        goalPhases = list.isEmpty ? nil : list
        for index in tasks.indices {
            if var assigned = tasks[index].phaseIDs {
                assigned.removeAll { $0 == id }
                tasks[index].phaseIDs = assigned.isEmpty ? nil : assigned
            }
        }
        if activePhaseID == id {
            activePhaseID = nil
            if let next = list.first(where: { !$0.isEnded }) {
                _ = activatePhase(next.id, now: now)
            }
        }
        return true
    }

    struct PhaseStats: Equatable {
        var studiedDays: Int
        var met: Int
        var excellent: Int
        var missed: Int
        var leave: Int
        var rest: Int
        var boundTaskCount: Int
        var generalTaskCount: Int
    }

    /// Aggregates study days, status counts and active task counts for one phase.
    func phaseStats(for phaseID: UUID) -> PhaseStats {
        guard let phase = phases.first(where: { $0.id == phaseID }) else {
            return PhaseStats(studiedDays: 0, met: 0, excellent: 0, missed: 0, leave: 0, rest: 0, boundTaskCount: 0, generalTaskCount: 0)
        }
        let calendar = Calendar.current
        let todayKey = Self.dayKey(currentDay)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        var met = 0, excellent = 0, missed = 0, leave = 0, rest = 0
        func tally(_ status: DayStatus) {
            switch status {
            case .complete: met += 1
            case .excellent: excellent += 1
            case .missed: missed += 1
            case .leave: leave += 1
            case .rest: rest += 1
            case .neutral: break
            }
        }

        if activePhase?.id == phaseID {
            let todayStatus = currentLearningRecord().status
            if todayStatus != .missed { tally(todayStatus) }
        }

        for (key, status) in history where key != todayKey {
            guard let date = formatter.date(from: key), Self.dayKey(date) == key else { continue }
            if phase.intervals.contains(where: { $0.contains(date, calendar: calendar) }) {
                tally(status)
            }
        }

        let activeTasks = tasks.filter(\.isLearningActive)
        let boundCount = activeTasks.filter { $0.phaseIDs?.contains(phaseID) == true }.count
        let generalCount = activeTasks.filter { ($0.phaseIDs ?? []).isEmpty }.count

        return PhaseStats(studiedDays: studiedDayCount(for: phaseID),
                          met: met, excellent: excellent, missed: missed, leave: leave, rest: rest,
                          boundTaskCount: boundCount, generalTaskCount: generalCount)
    }

    /// Migrates an existing goal that already has learning history into a default "学习中" phase,
    /// assigning its existing tasks to that phase so all past progress is counted under it.
    @discardableResult
    mutating func ensureDefaultStudyPhase(createdAt: Date? = nil) -> Bool {
        guard goalPhases == nil else { return false }
        let hasHistory = !history.isEmpty || !(dayRecords ?? [:]).isEmpty
        guard hasHistory else { return false }
        let start = learningPeriod(createdAt: createdAt ?? selectedGoal?.createdAt).start
        let phase = GoalPhase(name: language.text("学习中", "Studying"),
                              intervals: [GoalPhaseInterval(start: start, end: nil)])
        goalPhases = [phase]
        activePhaseID = phase.id
        for index in tasks.indices where (tasks[index].phaseIDs ?? []).isEmpty {
            tasks[index].phaseIDs = [phase.id]
        }
        return true
    }

    private func closeActivePhaseInterval(in list: inout [GoalPhase], on day: Date) {
        guard let currentID = activePhaseID,
              let index = list.firstIndex(where: { $0.id == currentID }),
              let last = list[index].intervals.indices.last,
              list[index].intervals[last].end == nil else { return }
        let start = Calendar.current.startOfDay(for: list[index].intervals[last].start)
        list[index].intervals[last].end = max(start, day)
    }
}
