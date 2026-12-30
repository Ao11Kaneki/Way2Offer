import Foundation

/// Reversible removal: keep files together with their original paths in a local archive.
enum InterviewArchive {
    static func move(_ files: [URL], library: URL, cloud: URL? = nil) throws -> URL {
        let fm = FileManager.default
        let archive = library.appendingPathComponent("已删除/" + InterviewClock.identifier())
        var moved: [(URL, URL)] = []
        do {
            for file in Set(files) where fm.fileExists(atPath: file.path) {
                let base: URL; let group: String
                if let cloud, file.standardizedFileURL.path.hasPrefix(cloud.standardizedFileURL.path + "/") { base = cloud; group = "Obsidian" }
                else { base = library; group = "本地资料库" }
                guard file.standardizedFileURL.path.hasPrefix(base.standardizedFileURL.path + "/") else { throw InterviewError.message("删除路径不在资料目录内。") }
                let prefix = base.standardizedFileURL.path.hasSuffix("/") ? base.standardizedFileURL.path : base.standardizedFileURL.path + "/"
                let relative = String(file.standardizedFileURL.path.dropFirst(prefix.count))
                let target = archive.appendingPathComponent(group + "/" + relative)
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: target); moved.append((file, target))
            }
            try fm.createDirectory(at: archive, withIntermediateDirectories: true)
            let note = "# 已删除资料\n\n从软件中移除的记录保存在这里。子目录保留原路径；需要恢复时，退出 Way2Offer，再将文件放回对应资料目录并刷新。Obsidian 子目录内为原同步副本。题库删除前的快照保存在 data/backups/。\n"
            try note.write(to: archive.appendingPathComponent("恢复说明.md"), atomically: true, encoding: .utf8)
        } catch {
            for (original, target) in moved.reversed() { try? fm.moveItem(at: target, to: original) }
            throw error
        }
        return archive
    }
    static func recordFiles(in folder: URL) throws -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return [] }
        let listDirs: Set<String> = [InterviewBankExport.listsDirectory, "06_背诵清单", "05_背诵清单", "背诵清单", "01_每日背诵", "每日背诵"]
        var results: [URL] = []
        for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let name = file.lastPathComponent
            if listDirs.contains(name) {
                let entries = (try? fm.contentsOfDirectory(at: file, includingPropertiesForKeys: nil)) ?? []
                if entries.contains(where: { $0.lastPathComponent == InterviewProjectDocs.listsEntryFilename }) {
                    results.append(contentsOf: entries.filter { $0.lastPathComponent != InterviewProjectDocs.listsEntryFilename })
                } else {
                    results.append(file)
                }
                continue
            }
            if name == "sessions" || name == "memorization" || name == "free_sessions" || name.hasPrefix("评分包") ||
                (name.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) != nil && ["md", "json"].contains(file.pathExtension.lowercased())) {
                results.append(file)
            }
        }
        return results
    }
}
