import Foundation
import Testing
@testable import Way2Offer

private struct ProjectDocsFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("InterviewProjectDocs-" + UUID().uuidString)
    let sourceDir = FileManager.default.temporaryDirectory.appendingPathComponent("ProjectDocsSrc-" + UUID().uuidString)
    var repo: InterviewRepository { InterviewRepository(root: root) }
    var cloud: URL { root.appendingPathComponent("CloudObsidian") }

    init() throws {
        let q1Raw: InterviewRecord = [
            "id": .string("OF-051"),
            "display_number": .number(8),
            "title": .string("订单预占与扣减"),
            "section": .string("项目"),
            "project_id": .string("orderflow"),
            "topic": .string("订单状态机"),
            "answer": .string("详细答案"),
            "memorization_answer": .string("1. **结论**：背诵版。"),
            "key_points": .strings(["要点"]),
            "boundaries": .strings(["边界"]),
            "followups": .array([
                .object(["q": .string("追问一"), "a": .string("回答一")]),
                .object(["q": .string("追问二"), "a": .string("回答二")])
            ]),
            "seen_in": .strings([])
        ]
        let bgRaw: InterviewRecord = [
            "id": .string("BG-012"),
            "title": .string("Redis Lua 原子性"),
            "section": .string("八股"),
            "project_id": .null,
            "topic": .string("Redis"),
            "answer": .string("八股详细答案"),
            "memorization_answer": .string("1. **原子**：Lua 单线程。"),
            "key_points": .strings(["要点"]),
            "boundaries": .strings(["边界"]),
            "seen_in": .strings([])
        ]
        let bank: InterviewRecord = [
            "projects": .array([
                .object(["id": .string("orderflow"), "name": .string("OrderFlow"), "prefix": .string("OF"), "source_root": .string("/tmp/of")]),
                .object(["id": .string("agenthub"), "name": .string("AgentHub"), "prefix": .string("AH"), "source_root": .string("/tmp/ah")])
            ]),
            "questions": .array([.object(q1Raw), .object(bgRaw)])
        ]
        try repo.write(bank, path: "data/bank.json", create: true)
        try repo.write([:], path: "data/coach-config.json", create: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: sourceDir)
    }

    @MainActor func store() -> InterviewStore {
        let store = InterviewStore(preferences: UserDefaults(suiteName: "ProjectDocsTest-" + UUID().uuidString)!)
        store.connect(root)
        return store
    }
}

@MainActor
struct InterviewProjectDocsTests {
    @Test func legacyZeroTwoToZeroFiveFoldersMigrateInReverseOrderWithoutCollisions() throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let store = f.store()
        try f.repo.writeText("旧项目笔记", to: f.cloud.appendingPathComponent("02_项目题库/自用/笔记.md"))
        try f.repo.writeText("旧八股笔记", to: f.cloud.appendingPathComponent("03_八股题库/自用/八股.md"))
        try f.repo.writeText("旧背诵笔记", to: f.cloud.appendingPathComponent("04_背诵题库/自用/背诵.md"))
        try f.repo.writeText("旧清单", to: f.cloud.appendingPathComponent("05_背诵清单/2026-11-20 10.00 背诵.md"))

        try store.saveOutputFolder(f.cloud)
        // Drive export + retireLegacy cleanly via synchronize
        try InterviewBankExport.write(
            InterviewBankExport.documents(questions: store.questions, projects: store.projects, selected: store.memorizationBankIDs, tag: "", catalog: store.topicCatalog),
            to: f.cloud
        )
        try InterviewBankExport.retireLegacy(in: f.cloud, banks: true)

        #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("02_项目题库").path))
        #expect(try String(contentsOf: f.cloud.appendingPathComponent("03_项目题库/自用/笔记.md"), encoding: .utf8) == "旧项目笔记")
        #expect(try String(contentsOf: f.cloud.appendingPathComponent("04_八股题库/自用/八股.md"), encoding: .utf8) == "旧八股笔记")
        #expect(try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/自用/背诵.md"), encoding: .utf8) == "旧背诵笔记")
        #expect(try String(contentsOf: f.cloud.appendingPathComponent("06_背诵与复盘/2026-11-20 10.00 背诵.md"), encoding: .utf8) == "旧清单")
    }

    @Test func wikilinkConversionRewritesInlineAndBareIDsWhileProtectingCodeBlocksAndLinks() throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let store = f.store()
        let map = InterviewProjectDocs.wikilinkMap(questions: store.questions, projects: store.projects, catalog: store.topicCatalog)
        #expect(map["OF-008"] == "03_项目题库/01_项目题库-OrderFlow/OF-008")
        #expect(map["BG-012"] == "04_八股题库/01_八股题库-数据库与缓存/01_Redis/BG-012")

        let input = """
        ---
        title: 自定义文档
        author: Alice
        ---

        > 📌 **面试呼应 `OF-008`**
        正文直接提 OF-008 和 `BG-012`，但是 `OF-008 扩展` 不变。
        已有链接 [[OF-008]] 和 [OF-008](https://example.com/OF-008) 不变，路径前缀 foo/OF-008 和 OF-008.md 不变。

        ```markdown
        代码块中的 `OF-008` 和 OF-008 不应转换
        ```
        """

        let converted = InterviewProjectDocs.convertQuestionWikilinks(in: input, map: map)
        #expect(converted.contains("> 📌 **面试呼应 [[03_项目题库/01_项目题库-OrderFlow/OF-008|OF-008]]**"))
        #expect(converted.contains("正文直接提 [[03_项目题库/01_项目题库-OrderFlow/OF-008|OF-008]] 和 [[04_八股题库/01_八股题库-数据库与缓存/01_Redis/BG-012|BG-012]]"))
        #expect(converted.contains("`OF-008 扩展`"))
        #expect(converted.contains("[[OF-008]]"))
        #expect(converted.contains("[OF-008](https://example.com/OF-008)"))
        #expect(converted.contains("foo/OF-008"))
        #expect(converted.contains("OF-008.md"))
        #expect(converted.contains("代码块中的 `OF-008` 和 OF-008 不应转换"))
    }

    @Test func syncMergesFrontmatterProtectsPersonalFilesAndRetainsCopiesWhenLinkedSourceMissing() async throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let store = f.store()
        let sourceFile = f.sourceDir.appendingPathComponent("OrderFlow全景.md")
        let sourceContent = """
        ---
        author: Tester
        ---
        # OrderFlow 全景

        核心考点 `OF-008`
        """
        try sourceContent.write(to: sourceFile, atomically: true, encoding: .utf8)

        try store.saveOutputFolder(f.cloud)
        try store.addProjectDocs(projectID: "orderflow", urls: [sourceFile], mode: .linked)
        await store.synchronize()
        #expect(store.syncError == nil)

        // Source file must remain completely untouched
        #expect(try String(contentsOf: sourceFile, encoding: .utf8) == sourceContent)

        let syncedDoc = f.cloud.appendingPathComponent("02_项目文档/OrderFlow全景.md")
        let syncedText = try String(contentsOf: syncedDoc, encoding: .utf8)
        #expect(syncedText.contains("way2offer: true"))
        #expect(syncedText.contains("type: project-doc"))
        #expect(syncedText.contains("author: Tester"))
        #expect(syncedText.contains("[[03_项目题库/01_项目题库-OrderFlow/OF-008|OF-008]]"))

        let indexText = try String(contentsOf: f.cloud.appendingPathComponent("02_项目文档/_目录.md"), encoding: .utf8)
        #expect(indexText.contains("[[02_项目文档/OrderFlow全景|OrderFlow全景]]"))

        let entryPath = f.cloud.appendingPathComponent("06_背诵与复盘/_项目文档入口.md")
        #expect(FileManager.default.fileExists(atPath: entryPath.path))

        // Removing the linked source file should NOT delete the existing synced Obsidian copy
        try FileManager.default.removeItem(at: sourceFile)
        await store.synchronize()
        #expect(store.syncError == nil)
        #expect(FileManager.default.fileExists(atPath: syncedDoc.path))
        #expect(store.notice?.contains("源文件暂未找到") == true)

        // Personal file collision must refuse to overwrite
        let personal = f.cloud.appendingPathComponent("02_项目文档/冲突文档.md")
        try "用户手写内容".write(to: personal, atomically: true, encoding: .utf8)
        let clashSrc = f.sourceDir.appendingPathComponent("冲突文档.md")
        try "# 新导入".write(to: clashSrc, atomically: true, encoding: .utf8)
        try store.addProjectDocs(projectID: "agenthub", urls: [clashSrc], mode: .copied)
        await store.synchronize()
        #expect(store.syncError != nil)
        #expect(try String(contentsOf: personal, encoding: .utf8) == "用户手写内容")
    }

    @Test func memorizationListIncludesDocBannerAndClearHistoryKeepsListsEntry() async throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let store = f.store()
        let src = f.sourceDir.appendingPathComponent("OrderFlow学习文档.md")
        try "# 文档\n内容 OF-008".write(to: src, atomically: true, encoding: .utf8)
        try store.saveOutputFolder(f.cloud)
        try store.addProjectDocs(projectID: "orderflow", urls: [src], mode: .linked)
        try store.generateDailyMemorization(role: "后端", projects: ["orderflow"], sections: ["项目"], total: 1, reviews: 0)
        await store.synchronize()
        #expect(store.syncError == nil)

        let list = try #require(store.memorizationLists.first)
        let dailyDocPath = f.cloud.appendingPathComponent("06_背诵与复盘/\(store.memorizeDocName(for: list))")
        let dailyText = try String(contentsOf: dailyDocPath, encoding: .utf8)
        #expect(dailyText.contains("> 📖 关联项目文档：[[02_项目文档/OrderFlow学习文档|OrderFlow学习文档]]"))

        let entryPath = f.cloud.appendingPathComponent("06_背诵与复盘/_项目文档入口.md")
        #expect(FileManager.default.fileExists(atPath: entryPath.path))

        try store.clearHistory()
        #expect(!FileManager.default.fileExists(atPath: dailyDocPath.path))
        #expect(FileManager.default.fileExists(atPath: entryPath.path))
    }

    @Test func bootstrapPromptDefaultsAndModesReflectProjectDocStatus() throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let store = f.store()
        #expect(store.defaultBootstrapMode(projectID: "orderflow") == .docsAndBank)
        let docsAndBankPrompt = try #require(store.projectBootstrapPrompt(
            projectID: "orderflow",
            options: InterviewBootstrapOptions(domain: .backend, stage: .allInOne, questionCount: 15, includeSVG: true)
        ))
        #expect(docsAndBankPrompt.contains("way2offer-project-bootstrap/SKILL.md"))
        #expect(docsAndBankPrompt.contains("profiles/backend.md"))
        #expect(docsAndBankPrompt.contains("未登记文档"))
        #expect(docsAndBankPrompt.contains("生成全景学习文档"))
        #expect(docsAndBankPrompt.contains("写入 15 道互嵌题号项目题"))

        let src = f.sourceDir.appendingPathComponent("OrderFlow.md")
        try "# OrderFlow".write(to: src, atomically: true, encoding: .utf8)
        try store.addProjectDocs(projectID: "orderflow", urls: [src], mode: .linked)

        #expect(store.defaultBootstrapMode(projectID: "orderflow") == .bankOnly)
        #expect(store.defaultBootstrapMode(projectID: "agenthub") == .docsAndBank)
        #expect(store.defaultBootstrapMode(projectID: nil) == .docsAndBank)

        let docsOnlyPrompt = try #require(store.projectBootstrapPrompt(
            projectID: "orderflow",
            mode: .docsOnly,
            options: InterviewBootstrapOptions(domain: .aiAgent, stage: .docs, includeSVG: false)
        ))
        #expect(docsOnlyPrompt.contains("profiles/ai-agent.md"))
        #expect(docsOnlyPrompt.contains("已登记文档"))
        #expect(docsOnlyPrompt.contains("阶段 2 · 系统全景学习文档"))
    }

    @Test func syncCopiesRewritesAndPrunesReferencedLocalImages() async throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let store = f.store()
        let assetsDir = f.sourceDir.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
        let svgURL = assetsDir.appendingPathComponent("arch.svg")
        let svgData = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"></svg>".utf8)
        try svgData.write(to: svgURL)

        let outsideFile = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).png")
        try Data("outside".utf8).write(to: outsideFile)
        defer { try? FileManager.default.removeItem(at: outsideFile) }

        let srcDoc = f.sourceDir.appendingPathComponent("图解文档.md")
        try """
        # 图解文档

        ![架构图](./assets/arch.svg)
        ![越界图](../\(outsideFile.lastPathComponent))
        """.write(to: srcDoc, atomically: true, encoding: .utf8)

        try store.saveOutputFolder(f.cloud)
        try store.addProjectDocs(projectID: "orderflow", urls: [srcDoc], mode: .linked)
        let doc = try #require(store.projectDocs.documents.first)
        let folder = InterviewProjectDocs.assetFolderName(for: doc)

        await store.synchronize()
        #expect(store.syncError == nil)

        let syncedDoc = f.cloud.appendingPathComponent("02_项目文档/图解文档.md")
        let syncedText = try String(contentsOf: syncedDoc, encoding: .utf8)
        #expect(syncedText.contains("![架构图](_assets/\(folder)/arch.svg)"))
        #expect(!syncedText.contains("_assets/\(folder)/\(outsideFile.lastPathComponent)"))

        let syncedAsset = f.cloud.appendingPathComponent("02_项目文档/_assets/\(folder)/arch.svg")
        #expect(try Data(contentsOf: syncedAsset) == svgData)
        #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("02_项目文档/_assets/\(folder)/\(outsideFile.lastPathComponent)").path))

        // Removing the image link from the source doc and re-syncing prunes the obsolete copied image.
        try "# 图解文档\n\n仅文本".write(to: srcDoc, atomically: true, encoding: .utf8)
        await store.synchronize()
        #expect(store.syncError == nil)
        #expect(!FileManager.default.fileExists(atPath: syncedAsset.path))
    }

    @Test func wikilinkMapRespectsCustomGroupOrderAndDecodesTolerantProjectDocs() throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let qOrder = InterviewQuestion(raw: ["id": .string("OF-001"), "title": .string("Q"), "section": .string("项目"), "project_id": .string("orderflow"), "topic": .string("T"), "answer": .string("A")])
        let qAgent = InterviewQuestion(raw: ["id": .string("AH-001"), "title": .string("N"), "section": .string("项目"), "project_id": .string("agenthub"), "topic": .string("T"), "answer": .string("A")])
        let projects: [InterviewRecord] = [
            ["id": .string("orderflow"), "name": .string("OrderFlow"), "prefix": .string("OF")],
            ["id": .string("agenthub"), "name": .string("AgentHub"), "prefix": .string("AH")]
        ]
        // Custom order puts OrderFlow first (01_) and AgentHub second (02_), reversing alphabetical order.
        let map = InterviewProjectDocs.wikilinkMap(
            questions: [qOrder, qAgent],
            projects: projects,
            groupOrder: ["project:orderflow", "project:agenthub"]
        )
        #expect(map["OF-001"] == "03_项目题库/01_项目题库-OrderFlow/OF-001")
        #expect(map["AH-001"] == "03_项目题库/02_项目题库-AgentHub/AH-001")

        // Missing added_at and redundant 项目文档/ prefix should still decode and resolve safely.
        let json = """
        {"schema_version":1,"documents":[{"id":"d1","project_id":"orderflow","title":"全景","mode":"copied","stored_file":"项目文档/全景.md"}]}
        """
        let decoded = try JSONDecoder().decode(InterviewProjectDocsRegistry.self, from: Data(json.utf8))
        #expect(decoded.documents.count == 1)
        #expect(decoded.documents[0].addedAt == "")
        let resolved = InterviewProjectDocs.resolvedSourceURL(for: decoded.documents[0], libraryRoot: f.root)
        #expect(resolved?.lastPathComponent == "全景.md")
        #expect(resolved?.deletingLastPathComponent().lastPathComponent == "项目文档")
    }

    @Test func linkedDocInProjectRepoAllowsParentRelativeImagesAndRemovingCopiedDocCleansAssets() async throws {
        let f = try ProjectDocsFixture(); defer { f.remove() }
        let repoDir = FileManager.default.temporaryDirectory.appendingPathComponent("RepoRoot-\(UUID().uuidString)")
        let docsDir = repoDir.appendingPathComponent("docs")
        let assetsDir = repoDir.appendingPathComponent("assets")
        defer { try? FileManager.default.removeItem(at: repoDir) }
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        let svg = Data("<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>".utf8)
        try svg.write(to: assetsDir.appendingPathComponent("flow.svg"))
        let docFile = docsDir.appendingPathComponent("arch.md")
        try "# 架构\n\n![流程图](../assets/flow.svg)".write(to: docFile, atomically: true, encoding: .utf8)

        // Update orderflow project source_root to repoDir using a single repo instance.
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        var projects = bank.records("projects")
        projects[0]["source_root"] = .string(repoDir.path)
        bank["projects"] = .array(projects.map(InterviewValue.object))
        try repo.write(bank, path: "data/bank.json")

        let store = f.store()
        try store.saveOutputFolder(f.cloud)
        try store.addProjectDocs(projectID: "orderflow", urls: [docFile], mode: .linked)
        await store.synchronize()
        #expect(store.syncError == nil)
        let linkedDoc = try #require(store.projectDocs.documents.first)
        let linkedFolder = InterviewProjectDocs.assetFolderName(for: linkedDoc)
        #expect(FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("02_项目文档/_assets/\(linkedFolder)/flow.svg").path))

        // Add as copied doc and then remove: local copied _assets/<id> must be cleaned up.
        try store.addProjectDocs(projectID: "orderflow", urls: [docFile], mode: .copied)
        let copiedDoc = try #require(store.projectDocs.documents.last(where: { $0.mode == .copied }))
        let localAssets = f.root.appendingPathComponent("项目文档/_assets/\(copiedDoc.id)")
        #expect(FileManager.default.fileExists(atPath: localAssets.path))
        try store.removeProjectDoc(id: copiedDoc.id)
        #expect(!FileManager.default.fileExists(atPath: localAssets.path))
    }
}
