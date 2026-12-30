import Foundation

/// One-way copies of study documents only. Instructions and source materials stay local.
enum InterviewSync {
    static func copy(from local: URL, to destination: URL) throws -> Int {
        let fm = FileManager.default
        let source = local.resolvingSymlinksInPath().standardizedFileURL
        let target = destination.resolvingSymlinksInPath().standardizedFileURL
        guard source.path != target.path, !target.path.hasPrefix(source.path + "/"), !source.path.hasPrefix(target.path + "/") else {
            throw InterviewError.message("同步目录不能与本地练习记录重叠。")
        }
        let sourceBankPaths = try InterviewBankExport.paths(in: source)
        let hasBankManifest = fm.fileExists(atPath: source.appendingPathComponent(InterviewBankExport.manifest).path)
        let bankReady = hasBankManifest && sourceBankPaths.allSatisfy {
            InterviewBankExport.directories.contains(String($0.split(separator: "/")[0]))
        }
        let sourceProjectDocPaths: Set<String> = {
            let url = source.appendingPathComponent(InterviewProjectDocs.manifest)
            if fm.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url),
               let list = try? JSONDecoder().decode([String].self, from: data) {
                return Set(list)
            }
            return []
        }()
        // A pending Agent batch may leave the previous export in place. Sync saved sittings
        // while retaining that bank until the app can regenerate its new layout.
        let bankPaths = bankReady ? sourceBankPaths : []
        let previousBankPaths = try InterviewBankExport.paths(in: target)
        var relativePaths = bankPaths.union(sourceProjectDocPaths)
        if let files = fm.enumerator(atPath: source.path) {
            for case let relative as String in files {
                if relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { files.skipDescendants(); continue }
                if isDailyDocument(relative) { relativePaths.insert(relative) }
            }
        }
        // Check every bank document before any writes or removals.
        for relative in bankPaths {
            let file = try InterviewBankExport.file(relative, in: source)
            guard InterviewBankExport.owned(try String(contentsOf: file, encoding: .utf8)) else { throw InterviewError.message("本地题库文档与生成清单不一致，请重新生成题库。") }
            let output = try InterviewBankExport.file(relative, in: target)
            if fm.fileExists(atPath: output.path), !InterviewBankExport.owned(try String(contentsOf: output, encoding: .utf8)) { throw InterviewError.message("同步目录存在同名个人文件，未覆盖：" + relative) }
        }
        try InterviewBankExport.ensureDirectories(in: target)
        if !bankPaths.isEmpty { try InterviewBankExport.saveManifest(previousBankPaths.union(bankPaths), in: target) }
        var count = 0
        for relative in relativePaths.sorted() {
            let file = source.appendingPathComponent(relative)
            let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true, file.resolvingSymlinksInPath().path.hasPrefix(source.path + "/") else { throw InterviewError.message("同步文档路径异常。") }
            let output = target.appendingPathComponent(relative)
            guard output.resolvingSymlinksInPath().path.hasPrefix(target.path + "/") else { throw InterviewError.message("同步文档不能写到目录之外。") }
            let bytes = try Data(contentsOf: file)
            if (try? Data(contentsOf: output)) == bytes { continue }
            try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: output, options: .atomic)
            count += 1
        }
        let hasProjectDocManifest = fm.fileExists(atPath: source.appendingPathComponent(InterviewProjectDocs.manifest).path)
        let previousProjectDocPaths = (try? InterviewProjectDocs.loadManifest(in: target)) ?? []
        if hasProjectDocManifest {
            try InterviewProjectDocs.pruneOwned(previousProjectDocPaths.subtracting(sourceProjectDocPaths), in: target)
            try InterviewProjectDocs.saveManifest(sourceProjectDocPaths, in: target)
        } else if !previousProjectDocPaths.isEmpty {
            try InterviewProjectDocs.pruneOwned(previousProjectDocPaths, in: target)
            try? fm.removeItem(at: target.appendingPathComponent(InterviewProjectDocs.manifest))
        }
        if bankReady {
            try InterviewBankExport.prune(previousBankPaths.subtracting(bankPaths), in: target)
            try InterviewBankExport.updateMemorizationFolders(current: bankPaths, previous: previousBankPaths, in: target)
            try InterviewBankExport.saveManifest(bankPaths, in: target)
        }
        try InterviewBankExport.retireLegacy(in: target, banks: bankReady)
        return count
    }

    private static func isDailyDocument(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/").map(String.init)
        guard let name = parts.last, name.hasSuffix(".md") else { return false }
        // Daily memorization is the only per-practice document sent to Obsidian.
        // Reports and plan/session exports remain in the local library.
        guard parts.count == 2 else { return false }
        return parts[0] == InterviewBankExport.listsDirectory && (name.hasSuffix(" 面试.md") || name.hasSuffix(" AI面试.md") || name.hasSuffix(" 外部AI面试.md") || name.hasSuffix(" 背诵.md") || name.hasSuffix("-每日背诵.md") || name == InterviewProjectDocs.listsEntryFilename)
    }
}
