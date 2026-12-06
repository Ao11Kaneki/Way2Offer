import Foundation

/// Unified backup manager for `InterviewLibrary/data/backups/`.
/// Keeps backup creation inside bank-write locks, throttles frequent metadata
/// toggles, and enforces a rolling retention cap.
enum InterviewBackupManager {
    static let defaultMaxBackups = 30
    static let lightOperationThrottleInterval: TimeInterval = 600

    enum Reason: String {
        case edit = "bank-edit"
        case delete = "bank-delete"
        case memorization = "bank-memorization"
        case importApp = "bank-app"
        case migration = "bank-migration"
        case configMigration = "config-migration"
    }

    /// Writes raw bank/config bytes to `data/backups/` and prunes older files.
    /// For `.memorization`, skips writing if any recent backup exists within the
    /// throttle window to avoid dozens of full snapshots during bulk toggling.
    @discardableResult
    static func backupBytes(
        _ bytes: Data,
        root: URL,
        reason: Reason,
        now: Date = Date(),
        keep: Int = defaultMaxBackups
    ) throws -> URL? {
        let fm = FileManager.default
        let folder = root.appendingPathComponent(AppStoragePaths.interviewBackupsFolderPath, isDirectory: true)
        if reason == .memorization, hasRecentBackup(in: folder, now: now) {
            return nil
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("\(reason.rawValue)-\(InterviewClock.identifier()).json")
        try bytes.write(to: target, options: .atomic)
        prune(root: root, keep: keep)
        return target
    }

    static func prune(root: URL, keep: Int = defaultMaxBackups) {
        guard keep > 0 else { return }
        let fm = FileManager.default
        let folder = root.appendingPathComponent(AppStoragePaths.interviewBackupsFolderPath, isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let backups = files.filter { file in
            file.pathExtension == "json" &&
            ((try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true)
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

    private static func hasRecentBackup(in folder: URL, now: Date) -> Bool {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return false }
        for file in files where file.pathExtension == "json" {
            if let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               now.timeIntervalSince(modified) >= 0,
               now.timeIntervalSince(modified) < lightOperationThrottleInterval {
                return true
            }
        }
        return false
    }
}
