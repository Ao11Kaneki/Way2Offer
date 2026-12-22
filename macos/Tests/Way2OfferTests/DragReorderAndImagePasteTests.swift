import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Way2Offer

@MainActor
struct DragReorderAndImagePasteTests {
    @Test func markdownParsesStandaloneMixedAndEscapesCodeImages() {
        let md = """
        核心架构如下：
        ![系统架构](题目图片/a1b2c3d4e5f60718.png)
        - 流程说明见图：![流程图](题目图片/0011223344556677.jpg "主流程")
        ![](<题目图片/my photo.webp>)
        内联代码 `![not-img](题目图片/skip.png)` 不应解析
        ```markdown
        ![fenced](题目图片/fenced.png)
        ```
        """
        let blocks = InterviewMarkdownView.parseBlocks(md)
        #expect(blocks.contains(.image(alt: "系统架构", source: "题目图片/a1b2c3d4e5f60718.png")))
        #expect(blocks.contains(.bullet(level: 0, body: "流程说明见图：")))
        #expect(blocks.contains(.image(alt: "流程图", source: "题目图片/0011223344556677.jpg")))
        #expect(blocks.contains(.image(alt: "", source: "题目图片/my photo.webp")))
        #expect(!blocks.contains(where: {
            if case .image(_, let src) = $0 { return src.contains("skip.png") || src.contains("fenced.png") }
            return false
        }))
        #expect(blocks.contains(.codeBlock(language: "markdown", code: "![fenced](题目图片/fenced.png)")))
    }

    @Test func questionAssetsSaveDeduplicateResolveSafelyAndExport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferAssets-\(UUID())")
        let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferExport-\(UUID())")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: exportDir)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01])
        let rel1 = try InterviewQuestionAssets.saveImageData(pngBytes, preferredExtension: "PNG", libraryRoot: root)
        let rel2 = try InterviewQuestionAssets.saveImageData(pngBytes, preferredExtension: "png", libraryRoot: root)
        #expect(rel1 == rel2)
        #expect(rel1.hasPrefix("题目图片/"))
        #expect(rel1.hasSuffix(".png"))

        let resolved = InterviewQuestionAssets.resolveImageURL(for: rel1, libraryRoot: root)
        #expect(resolved != nil)
        #expect(FileManager.default.fileExists(atPath: resolved!.path))
        #expect(InterviewQuestionAssets.resolveImageURL(for: "../outside.png", libraryRoot: root) == nil)
        #expect(InterviewQuestionAssets.resolveImageURL(for: "/etc/passwd", libraryRoot: root) == nil)
        #expect(InterviewQuestionAssets.resolveImageURL(for: "https://example.com/a.png", libraryRoot: root) == nil)

        #expect(throws: Error.self) {
            _ = try InterviewQuestionAssets.saveImageData(Data(), preferredExtension: "png", libraryRoot: root)
        }
        #expect(throws: Error.self) {
            _ = try InterviewQuestionAssets.saveImageData(pngBytes, preferredExtension: "exe", libraryRoot: root)
        }

        try InterviewQuestionAssets.syncToExport(from: root, to: exportDir)
        let exportedFile = exportDir.appendingPathComponent(rel1)
        #expect(FileManager.default.fileExists(atPath: exportedFile.path))
    }

    @Test func dropEdgeComputesTopBottomAndBlocksCrossSection() {
        let ids = ["a", "b", "c", "d"]
        #expect(RowReorderDropDelegate.dropEdge(for: "b", section: "bg", orderedIDs: ids, draggingID: "d", draggingSection: "bg", dropTargetID: "b") == .top)
        #expect(RowReorderDropDelegate.dropEdge(for: "c", section: "bg", orderedIDs: ids, draggingID: "a", draggingSection: "bg", dropTargetID: "c") == .bottom)
        #expect(RowReorderDropDelegate.dropEdge(for: "b", section: "bg", orderedIDs: ids, draggingID: "d", draggingSection: "proj", dropTargetID: "b") == nil)
    }

    @Test func quotaStoreReorderCategoriesPersists() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferCatOrder-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = QuotaStore(storageURL: folder, preferences: nil)
        guard let c1 = store.addCategory("算法"), let c2 = store.addCategory("八股"), let c3 = store.addCategory("项目") else {
            Issue.record("Failed to add categories")
            return
        }
        #expect(store.reorderCategories([c3, c1, c2]))
        #expect(store.categories.map(\.id) == [c3, c1, c2])
        let restored = QuotaStore(storageURL: folder, preferences: nil)
        #expect(restored.categories.map(\.id) == [c3, c1, c2])
        #expect(!store.reorderCategories([c1, c2]))
    }

    @Test func highlightedCodeBlockAlignsLineNumbersAndCodeHeightWithCJKComments() {
        _ = NSApplication.shared
        let code = (1...28).map { i in
            i % 4 == 0 ? "" : "    void m\(i)() { System.out.println(\"中文注释\(i)\"); } // 说明"
        }.joined(separator: "\n")

        let codeOnly = NSHostingView(rootView:
            Text(InterviewCodeHighlighter.attributedString(code))
                .font(.system(size: 12.5, design: .monospaced))
                .lineSpacing(4)
                .fixedSize(horizontal: true, vertical: true)
        )
        let block = NSHostingView(rootView: HighlightedCodeBlock(code: code))
        // 20pt vertical padding (10 top + 10 bottom); block height must match code height without extra blank rows.
        #expect(abs(block.fittingSize.height - (codeOnly.fittingSize.height + 20)) <= 1.0)
    }
}
