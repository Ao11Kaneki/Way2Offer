import Foundation

/// Single source of truth for on-disk paths, filenames and storage keys shared
/// across the main app, widget extension and interview library.
enum AppStoragePaths {
    static let workspaceLocationDefaultsKey = "Way2Offer.workspaceDirectory"

    static let workspaceFileName = "Way2Offer.w2odata"
    static let quickNotesFileName = "quick-notes.json"
    static let workspaceBackupsFolderName = "Backups"

    static let widgetFallbackSubpath = "Library/Application Support/Way2Offer/Widgets"

    static let interviewBankPath = "data/bank.json"
    static let interviewConfigPath = "data/coach-config.json"
    static let interviewProjectDocsPath = "data/project-docs.json"
    static let interviewProjectDocsStorageFolder = "项目文档"
    static let interviewExperienceDocsPath = "data/experience-docs.json"
    static let interviewExperienceDocsStorageFolder = "实习正职文档"
    static let interviewResumesPath = "data/resumes.json"
    static let interviewResumesStorageFolder = "个人简历"
    static let interviewBackupsFolderPath = "data/backups"
    static let interviewPendingExportPath = "data/.export-pending.json"
    static let interviewBankLockPath = "data/.bank-write.lock"
    static let interviewImportJournalPath = "data/.app-import-journal.json"
    static let interviewDraftsFolderPath = "面经/应用草稿"
    static let interviewBatchDraftPath = "面经/批量草稿.json"
    static let interviewStagedImagesFolderPath = "面经/.待识别图片"
    static let interviewQuestionImagesFolder = "题目图片"

    static var appSupportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Way2Offer", isDirectory: true)
    }

    static var defaultWorkspaceFolder: URL { appSupportFolder }

    static var defaultInterviewLibraryURL: URL {
        appSupportFolder.appendingPathComponent("InterviewLibrary", isDirectory: true)
    }

    static func workspaceBackupsFolder(for storageURL: URL) -> URL {
        storageURL.deletingLastPathComponent()
            .appendingPathComponent(workspaceBackupsFolderName, isDirectory: true)
    }
}
