import Foundation

/// Persistence boundary: a future sync provider can operate on WorkspaceData
/// without depending on SwiftUI or file-picker behavior.
protocol WorkspaceRepository {
    func load(from url: URL) throws -> WorkspaceData?
    func write(_ data: WorkspaceData, to url: URL) throws
}

struct JSONWorkspaceRepository: WorkspaceRepository {
    func load(from url: URL) throws -> WorkspaceData? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        var workspace = try JSONDecoder().decode(WorkspaceData.self, from: Data(contentsOf: url))
        guard (1...2).contains(workspace.version) else { throw CocoaError(.fileReadUnknown) }
        if workspace.version == 1 {
            let backup = url.deletingLastPathComponent().appendingPathComponent("Way2Offer-v1-\(UUID().uuidString).json")
            try FileManager.default.copyItem(at: url, to: backup)
            workspace.version = 2
            try write(workspace, to: url)
        }
        return workspace
    }

    func write(_ data: WorkspaceData, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
    }
}
