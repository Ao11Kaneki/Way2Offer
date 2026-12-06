import Darwin
import Foundation

enum InterviewImportStorage {
    static let bankPath = AppStoragePaths.interviewBankPath
    private static let lockPath = AppStoragePaths.interviewBankLockPath

    static func coordinatedBankWrite(root: URL, _ action: () throws -> Void) throws {
        let lockURL = root.appendingPathComponent(lockPath)
        let descriptor = open(lockURL.path, O_WRONLY | O_CREAT | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw InterviewError.message("无法打开题库写入锁。") }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            throw InterviewError.message("题库正在被另一进程写入。请稍后重试。")
        }
        defer { flock(descriptor, LOCK_UN) }
        try action()
    }
}
