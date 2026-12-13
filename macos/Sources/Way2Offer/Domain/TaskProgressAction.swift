import Foundation

/// Shared by app rows and interactive widgets. Completion is an explicit
/// desired state so replaying a stale button cannot toggle progress twice.
enum TaskProgressAction {
    case setCompletion(Bool)
    case increment

    func amount(for task: LearningTask) -> Int {
        switch self {
        case .setCompletion(true): max(task.completed, min(task.totalTarget, 1_000_000))
        case .setCompletion(false): 0
        case .increment:
            min(max(0, task.completed), 1_000_000 - task.unit.incrementStep) + task.unit.incrementStep
        }
    }
}
