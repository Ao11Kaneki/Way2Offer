import Foundation

struct TaskCategory: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
}

