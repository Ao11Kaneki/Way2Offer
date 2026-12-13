import Foundation

enum TaskLearningState: String, Codable { case paused, finished }
enum TaskLifecycleAction: String, Codable { case paused, finished, resumed }

/// An immutable snapshot survives subsequent editing or deletion of the task.
struct TaskLifecycleRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var taskID: UUID
    let title: String
    let date: Date
    let action: TaskLifecycleAction
    let unit: TaskUnit
    let countUnit: String?
    let completed: Int
    let totalTarget: Int
    let carryOver: Int

    init(task: LearningTask, action: TaskLifecycleAction, date: Date) {
        taskID = task.id
        title = task.title
        self.date = date
        self.action = action
        unit = task.unit
        countUnit = task.countUnit
        completed = task.completed
        totalTarget = task.totalTarget
        carryOver = task.carryOver
    }
}
