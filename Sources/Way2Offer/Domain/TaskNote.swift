import Foundation

/// One editable learning note per task and local calendar day.
struct TaskNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var taskID: UUID
    var title: String
    let day: Date
    var content: String
    var updatedAt: Date
}

extension WorkspaceData {
    /// Snapshot titles allow notes on historical tasks even after deletion.
    mutating func setNote(taskID: UUID, title: String, content: String, on date: Date, now: Date) {
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        var notes = taskNotes ?? []
        if let index = notes.firstIndex(where: { $0.taskID == taskID && Calendar.current.isDate($0.day, inSameDayAs: date) }) {
            if content.isEmpty { notes.remove(at: index) }
            else if notes[index].content != content { notes[index].content = content; notes[index].updatedAt = now }
        } else if !content.isEmpty {
            notes.append(TaskNote(taskID: taskID, title: title, day: Calendar.current.startOfDay(for: date), content: content, updatedAt: now))
        }
        if !notes.isEmpty || taskNotes != nil { taskNotes = notes }
    }
}
