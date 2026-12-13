import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct InterviewResumeTests {
    @Test func importRenameReorderAndDeleteResumes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferResume-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try InterviewLibrary.prepare(at: root)

        let defaults = UserDefaults(suiteName: "Way2OfferResume-\(UUID())")!
        let store = InterviewStore(preferences: defaults)
        store.connect(root, remember: false)

        let srcDir = root.appendingPathComponent("external")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let mdURL = srcDir.appendingPathComponent("后端简历.md")
        let pdfURL = srcDir.appendingPathComponent("Java简历.pdf")
        let badURL = srcDir.appendingPathComponent("notes.docx")
        try Data("# 简历内容".utf8).write(to: mdURL)
        try Data("%PDF-1.4\n%%EOF".utf8).write(to: pdfURL)
        try Data("bad".utf8).write(to: badURL)

        let added = try store.importResumes(urls: [mdURL, pdfURL])
        #expect(added.count == 2)
        #expect(store.resumes.map(\.title) == ["后端简历", "Java简历"])
        let storedPDF = try #require(InterviewResumes.resolvedFileURL(for: added[1], libraryRoot: root))
        #expect(FileManager.default.fileExists(atPath: storedPDF.path))

        #expect(throws: InterviewError.self) {
            _ = try store.importResumes(urls: [badURL])
        }

        try store.renameResume(id: added[0].id, to: "2026 后端主简历")
        #expect(store.resumes[0].title == "2026 后端主简历")

        try store.reorderResumes([added[1].id, added[0].id])
        #expect(store.resumes.map(\.id) == [added[1].id, added[0].id])

        try store.deleteResume(id: added[1].id)
        #expect(store.resumes.map(\.id) == [added[0].id])
        #expect(!FileManager.default.fileExists(atPath: storedPDF.path))
    }

    @Test func threePaneLayoutAlwaysSumsToTotalWidthAcrossAllCollapseCombinations() {
        let widths: [CGFloat] = [580, 760, 960, 1280, 1800]
        let prefs: [(CGFloat?, CGFloat?)] = [(nil, nil), (140, 175), (178, 240), (300, 500)]
        let states: [(Bool, Bool, Bool)] = [
            (false, false, false),
            (true, false, false),
            (false, true, false),
            (false, false, true),
            (true, true, false),
            (true, false, true),
            (false, true, true)
        ]
        for total in widths {
            for (pL, pM) in prefs {
                for (lC, mC, rC) in states {
                    let layout = ThreePaneLayout.compute(
                        totalWidth: total,
                        preferredLeft: pL,
                        preferredMiddle: pM,
                        leftCollapsed: lC,
                        middleCollapsed: mC,
                        rightCollapsed: rC
                    )
                    #expect(layout.leftWidth + layout.middleWidth + layout.rightWidth + 2 == floor(total))
                    #expect(layout.leftWidth >= 0 && layout.middleWidth >= 0 && layout.rightWidth >= 0)
                }
            }
        }
    }
}
