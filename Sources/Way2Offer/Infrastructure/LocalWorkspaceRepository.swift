import Foundation

/// LZFSE is supplied by Foundation; no package or background service is needed.
/// JSON remains the interchange schema, compressed only at the disk boundary.
struct LocalWorkspaceRepository: WorkspaceRepository {
    private static let magic = Data("Way2Offer-LZFSE-1\n".utf8)
    private static let supportedMagics: [Data] = [
        Data("Way2Offer-LZFSE-1\n".utf8),
        Data("CommitDay-LZFSE-1\n".utf8),
        Data("DailyQuota-LZFSE-1\n".utf8)
    ]

    func load(from url: URL) throws -> WorkspaceData? {
        if url.pathExtension.lowercased() == "json" { return try JSONWorkspaceRepository().load(from: url) }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decodeCompressed(from: url)
    }

    private func decodeCompressed(from url: URL) throws -> WorkspaceData? {
        let bytes = try Data(contentsOf: url)
        guard let matchedMagic = Self.supportedMagics.first(where: { bytes.starts(with: $0) }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let payload = bytes.dropFirst(matchedMagic.count)
        let decoded = try (Data(payload) as NSData).decompressed(using: .lzfse) as Data
        let workspace = try JSONDecoder().decode(WorkspaceData.self, from: decoded)
        guard workspace.version == 2 else { throw CocoaError(.fileReadUnknown) }
        return workspace
    }

    func write(_ data: WorkspaceData, to url: URL) throws {
        if url.pathExtension.lowercased() == "json" { try JSONWorkspaceRepository().write(data, to: url); return }
        let json = try JSONEncoder().encode(data)
        let compressed = try (json as NSData).compressed(using: .lzfse) as Data
        var bytes = Self.magic
        bytes.append(compressed)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }
}
