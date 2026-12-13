import Foundation

enum TaskOptionAction: String, Codable, CaseIterable, Identifiable {
    case none, interview, memorize
    var id: String { rawValue }
    func label(_ language: AppLanguage) -> String {
        switch self {
        case .none: language.text("仅作标记", "Label only")
        case .interview: language.text("完整面试", "Full interview")
        case .memorize: language.text("直接背诵", "Memorize")
        }
    }
}

struct TaskOption: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var action: TaskOptionAction = .none

    static var interviewOptions: [TaskOption] {
        [TaskOption(title: "完整面试", action: .interview), TaskOption(title: "直接背诵", action: .memorize)]
    }
}

/// Snapshot of completed amount for a specific task option on a single day.
struct TaskOptionProgress: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var completed: Int
}

/// Cumulative-only attribution of historically unattributed work to a specific option.
/// Daily snapshots stay untouched; amounts are bounded by the unattributed pool per unit.
struct TaskOptionAllocation: Codable, Equatable {
    var taskID: UUID
    var unit: TaskUnit
    var countUnit: String?
    var optionID: UUID
    var optionTitle: String
    var amount: Int

    var unitKey: String {
        TaskWorkUnitTotal(unit: unit, countUnit: countUnit, total: 0).id
    }
}

struct InterviewEntryRequest: Identifiable, Equatable {
    let id = UUID()
    let action: TaskOptionAction
}
