import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

private struct InterviewLibraryRootKey: EnvironmentKey {
    static let defaultValue: URL? = nil
}

extension EnvironmentValues {
    var interviewLibraryRoot: URL? {
        get { self[InterviewLibraryRootKey.self] }
        set { self[InterviewLibraryRootKey.self] = newValue }
    }
}

enum InterviewQuestionAssets {
    static let folderName = AppStoragePaths.interviewQuestionImagesFolder
    static let allowedExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "svg"]
    static let maxImageBytes = 16 * 1024 * 1024
    static let allowedContentTypes: [UTType] = {
        var types: [UTType] = [.png, .jpeg, .webP, .gif, .svg]
        return types
    }()

    private nonisolated(unsafe) static let imageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    static func saveImageData(_ data: Data, preferredExtension: String, libraryRoot: URL) throws -> String {
        guard !data.isEmpty else { throw InterviewError.message("图片内容为空。") }
        guard data.count <= maxImageBytes else { throw InterviewError.message("单张图片不能超过 16 MB。") }
        var ext = preferredExtension.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if ext == "jpeg" { ext = "jpg" }
        guard allowedExtensions.contains(ext) else {
            throw InterviewError.message("仅支持 PNG / JPG / WebP / GIF / SVG 图片。")
        }
        let digest = SHA256.hash(data: data)
        let hexPrefix = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        let filename = "\(hexPrefix).\(ext)"
        let folder = libraryRoot.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: target.path) {
            try data.write(to: target, options: .atomic)
        }
        return "\(folderName)/\(filename)"
    }

    static func saveImageFile(at url: URL, libraryRoot: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else {
            throw InterviewError.message("仅支持 PNG / JPG / WebP / GIF / SVG 图片。")
        }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > maxImageBytes {
            throw InterviewError.message("单张图片不能超过 16 MB。")
        }
        let data = try Data(contentsOf: url)
        return try saveImageData(data, preferredExtension: ext, libraryRoot: libraryRoot)
    }

    static func pngData(fromTIFF tiffData: Data) -> Data? {
        if let rep = NSBitmapImageRep(data: tiffData),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        if let image = NSImage(data: tiffData),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        return nil
    }

    static func extractClipboardImages(from pasteboard: NSPasteboard = .general) -> [(data: Data, ext: String)]? {
        // 1. Image file URLs copied from Finder
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            let validImageURLs = urls.filter { url in
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
                    return false
                }
                return allowedExtensions.contains(url.pathExtension.lowercased())
            }
            if validImageURLs.count == urls.count {
                var results: [(Data, String)] = []
                for url in validImageURLs {
                    if let data = try? Data(contentsOf: url), !data.isEmpty, data.count <= maxImageBytes {
                        results.append((data, url.pathExtension.lowercased()))
                    }
                }
                return results.isEmpty ? nil : results
            }
        }

        // 2. Direct image payload (screenshots, browser "Copy Image", WeChat/Snipaste, etc.)
        let candidates: [(NSPasteboard.PasteboardType, String)] = [
            (.png, "png"),
            (NSPasteboard.PasteboardType("public.jpeg"), "jpg"),
            (NSPasteboard.PasteboardType("org.webmproject.webp"), "webp"),
            (NSPasteboard.PasteboardType("com.compuserve.gif"), "gif"),
            (.tiff, "tiff")
        ]
        guard let matched = candidates.first(where: { pasteboard.data(forType: $0.0) != nil }),
              let rawData = pasteboard.data(forType: matched.0),
              !rawData.isEmpty else {
            return nil
        }

        // Disambiguate rich text from Word/Excel/Keynote (which also place TIFF snapshots alongside RTF+text).
        if let plain = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !plain.isEmpty {
            if pasteboard.data(forType: .rtf) != nil {
                return nil
            }
            let html = pasteboard.string(forType: .html)?.lowercased() ?? ""
            let looksLikeImageHTML = html.contains("<img")
            let loweredPlain = plain.lowercased()
            let looksLikeImageNameOrURL = allowedExtensions.contains(where: { loweredPlain.hasSuffix(".\($0)") })
            if !looksLikeImageHTML && !looksLikeImageNameOrURL {
                return nil
            }
        }

        if matched.1 == "tiff" {
            guard let png = pngData(fromTIFF: rawData) else { return nil }
            return [(png, "png")]
        }
        return [(rawData, matched.1)]
    }

    static func resolveImageURL(for source: String, libraryRoot: URL?) -> URL? {
        guard let libraryRoot else { return nil }
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'"))
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("http://"),
              !trimmed.hasPrefix("https://"),
              !trimmed.hasPrefix("data:"),
              !trimmed.hasPrefix("/") else {
            return nil
        }
        let decoded = trimmed.removingPercentEncoding ?? trimmed
        let normalized = decoded.hasPrefix("./") ? String(decoded.dropFirst(2)) : decoded
        guard !normalized.isEmpty, !normalized.contains("\0") else { return nil }
        let canonicalRoot = URL(fileURLWithPath: libraryRoot.path, isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let resolved = URL(fileURLWithPath: normalized, relativeTo: canonicalRoot)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let prefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        guard resolved.path.hasPrefix(prefix) else { return nil }
        guard allowedExtensions.contains(resolved.pathExtension.lowercased()) else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir), !isDir.boolValue else {
            return nil
        }
        return resolved
    }

    static func loadImage(for source: String, libraryRoot: URL?) -> NSImage? {
        guard let url = resolveImageURL(for: source, libraryRoot: libraryRoot) else { return nil }
        let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let stamp = vals?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let size = vals?.fileSize ?? 0
        let key = "\(url.path)|\(stamp)|\(size)" as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        imageCache.setObject(image, forKey: key)
        return image
    }

    static func displaySize(for image: NSImage) -> CGSize {
        let logical = image.size
        if logical.width > 1, logical.height > 1 {
            return logical
        }
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return CGSize(width: CGFloat(rep.pixelsWide), height: CGFloat(rep.pixelsHigh))
        }
        return CGSize(width: 480, height: 320)
    }

    static func syncToExport(from libraryRoot: URL, to destination: URL) throws {
        let fm = FileManager.default
        let srcDir = libraryRoot.appendingPathComponent(folderName, isDirectory: true)
        guard fm.fileExists(atPath: srcDir.path) else { return }
        let dstDir = destination.appendingPathComponent(folderName, isDirectory: true)
        let files = (try? fm.contentsOfDirectory(
            at: srcDir,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let validFiles = files.filter { file in
            let vals = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return vals?.isRegularFile == true && vals?.isSymbolicLink != true
                && allowedExtensions.contains(file.pathExtension.lowercased())
        }
        guard !validFiles.isEmpty else { return }
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        for src in validFiles {
            let dst = dstDir.appendingPathComponent(src.lastPathComponent)
            if fm.fileExists(atPath: dst.path) {
                let sData = try? Data(contentsOf: src)
                let dData = try? Data(contentsOf: dst)
                if sData == dData { continue }
                try? fm.removeItem(at: dst)
            }
            try fm.copyItem(at: src, to: dst)
        }
    }
}
