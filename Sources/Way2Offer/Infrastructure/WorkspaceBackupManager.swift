import Foundation

/// Lightweight rolling backup and JSON export/restore for the main workspace file.
enum WorkspaceBackupManager {
    static let defaultMaxBackups = 10

    /// Creates at most one automatic backup per calendar day before overwriting
    /// an existing workspace file, then prunes older backups beyond `keep`.
    @discardableResult
    static func createDailyBackupIfNeeded(for storageURL: URL, now: Date = Date(), keep: Int = defaultMaxBackups) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: storageURL.path) else { return nil }
        let folder = AppStoragePaths.workspaceBackupsFolder(for: storageURL)
        let ext = storageURL.pathExtension.isEmpty ? "w2odata" : storageURL.pathExtension
        let target = folder.appendingPathComponent("workspace-\(WorkspaceData.dayKey(now)).\(ext)")
        guard !fm.fileExists(atPath: target.path) else { return nil }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let bytes = try Data(contentsOf: storageURL)
            try bytes.write(to: target, options: .atomic)
            prune(in: folder, keep: keep)
            return target
        } catch {
            return nil
        }
    }

    /// Forces a timestamped backup before destructive/recovery operations such as restore.
    @discardableResult
    static func createBackup(for storageURL: URL, label: String, now: Date = Date(), keep: Int = defaultMaxBackups) throws -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: storageURL.path) else { return nil }
        let folder = AppStoragePaths.workspaceBackupsFolder(for: storageURL)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = storageURL.pathExtension.isEmpty ? "w2odata" : storageURL.pathExtension
        let stamp = timestampString(now)
        let target = folder.appendingPathComponent("workspace-\(label)-\(stamp).\(ext)")
        let bytes = try Data(contentsOf: storageURL)
        try bytes.write(to: target, options: .atomic)
        prune(in: folder, keep: keep)
        return target
    }

    static func exportJSON(_ data: WorkspaceData, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(data)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }

    static func loadBackup(from url: URL) throws -> WorkspaceData {
        guard let loaded = try LocalWorkspaceRepository().load(from: url) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return loaded
    }

    static func prune(in folder: URL, keep: Int = defaultMaxBackups) {
        guard keep > 0 else { return }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let backups = files.filter { file in
            let name = file.lastPathComponent
            let isFile = (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            return isFile && name.hasPrefix("workspace-")
        }.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate == rDate ? lhs.lastPathComponent > rhs.lastPathComponent : lDate > rDate
        }
        guard backups.count > keep else { return }
        for obsolete in backups.dropFirst(keep) {
            try? fm.removeItem(at: obsolete)
        }
    }

    private static func timestampString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: date)
    }
}
