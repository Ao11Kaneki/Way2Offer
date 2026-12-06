import AppKit
import UniformTypeIdentifiers

extension QuotaStore {
    @discardableResult
    func chooseStorageFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = text("选择学习工作区保存目录，现有目标、任务、学习记录与随手便签将复制到新目录（旧目录原文件会保留）。",
                             "Choose a folder for your learning workspace. Existing goals, tasks, records and quick notes will be copied there (original files remain untouched).")
        panel.prompt = text("选择目录", "Choose folder")
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        do {
            try relocate(to: folder)
            return folder
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func revealStorage() {
        NSWorkspace.shared.activateFileViewerSelecting([storageURL.deletingLastPathComponent()])
    }

    func revealBackups() {
        let folder = backupsFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @discardableResult
    func exportBackupWithPanel() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Way2Offer-backup-\(Self.dayKey(Date())).json"
        panel.message = text("导出学习工作区的完整 JSON 备份（包含所有目标、任务、历史记录与笔记）。",
                             "Export a full JSON backup of your learning workspace.")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try exportWorkspaceBackup(to: url)
            return true
        } catch {
            errorMessage = "\(text("导出备份失败", "Backup export failed")): \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func restoreBackupWithPanel() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "w2odata"), UTType(filenameExtension: "cddata"), UTType(filenameExtension: "dqdata")].compactMap { $0 }
        panel.directoryURL = backupsFolderURL
        panel.message = text("选择要恢复的备份文件（.json、.w2odata、.cddata 或 .dqdata）。恢复前会自动备份当前学习数据。",
                             "Choose a backup file (.json, .w2odata, .cddata, or .dqdata) to restore. Your current data will be backed up first.")
        panel.prompt = text("恢复备份", "Restore")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try restoreWorkspaceBackup(from: url)
            return true
        } catch {
            errorMessage = "\(text("恢复备份失败", "Backup restore failed")): \(error.localizedDescription)"
            return false
        }
    }
}
