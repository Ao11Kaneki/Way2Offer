import XCTest
@testable import Way2Offer

final class InterviewProjectDocRendererTests: XCTestCase {
    func testPreprocessRewritesAnchorsQuestionsAndLocalSVG() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferDocRendererTest-\(UUID().uuidString)")
        let assets = dir.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"10\" height=\"10\"/></svg>"
        try svg.write(to: assets.appendingPathComponent("demo.svg"), atomically: true, encoding: .utf8)

        let md = """
        ---
        title: test
        ---
        - [[#旅程一：身份与目录|旅程一]]
        > 📌 **面试呼应 `QH-001`**
        ```mermaid
        flowchart TD
          A["QH-001"] --> B
        ```
        ![动画示意图](./assets/demo.svg)
        """

        let result = InterviewProjectDocRenderer.preprocessMarkdown(
            md,
            sourceDirectory: dir,
            questionDisplayIDs: ["QH-001"]
        )

        XCTAssertFalse(result.contains("title: test"), "YAML frontmatter should be stripped")
        XCTAssertTrue(result.contains("class=\"doc-anchor\""), "Obsidian heading link should become doc-anchor")
        XCTAssertTrue(result.contains("data-heading=\"旅程一：身份与目录\""))
        XCTAssertTrue(result.contains("class=\"q-link\" href=\"way2offer://question/QH-001\""), "Question token should become clickable pill")
        XCTAssertTrue(result.contains("A[\"QH-001\"] --> B"), "Mermaid code fence must stay untouched")
        XCTAssertTrue(result.contains("data:image/svg+xml;base64,"), "Local SVG should be embedded as base64 data URI")
    }

    func testNewQuestionDraftAndAnswerDecoder() throws {
        var draft = InterviewQuestionDraft(section: "八股", project: "", topic: "Redis")
        draft.title = "Redis 持久化 RDB 和 AOF 怎么选？"
        draft.answer = "核心结论：RDB 适合冷备和快速恢复，AOF 保证更低数据丢失。"
        draft.aliases = "RDB与AOF对比\nRDB与AOF对比"
        draft.answerStatus = "AI按内置Skill生成"

        let record = try draft.newRecord(projects: [], catalog: ["缓存与 Redis": ["Redis"]])
        XCTAssertEqual(record.text("section"), "八股")
        XCTAssertEqual(record.text("topic"), "Redis")
        XCTAssertEqual(record.strings("aliases"), ["RDB与AOF对比"])
        XCTAssertEqual(record.text("answer_status"), "AI按内置Skill生成")

        let json = """
        ```json
        {"answer":"1. RDB 快照\\n2. AOF 追加日志","aliases":["Redis 持久化"]}
        ```
        """
        let decoded = InterviewQuestionAnswerGenerator.decodeResponse(json)
        XCTAssertTrue(decoded.answer.contains("RDB 快照"))
        XCTAssertEqual(decoded.aliases, ["Redis 持久化"])
    }

    func testDuplicateDetectionAndCustomOrdering() {
        let q1 = InterviewQuestion(raw: ["id": .string("BG-001"), "section": .string("八股"), "topic": .string("Redis"), "title": .string("Redis 持久化 RDB 和 AOF 怎么选？"), "aliases": .strings(["RDB和AOF的区别"])])
        let q2 = InterviewQuestion(raw: ["id": .string("BG-002"), "section": .string("八股"), "topic": .string("MySQL"), "title": .string("MySQL 索引失效有哪些场景？")])
        let q3 = InterviewQuestion(raw: ["id": .string("BG-003"), "section": .string("八股"), "topic": .string("Redis"), "title": .string("Redis 缓存穿透、击穿和雪崩怎么解决？")])

        let exactHits = InterviewQuestionDraft.findDuplicates(title: "RDB和AOF的区别", in: [q1, q2, q3])
        XCTAssertEqual(exactHits.first?.question.id, "BG-001")
        XCTAssertEqual(exactHits.first?.isExact, true)

        let fuzzyHits = InterviewQuestionDraft.findDuplicates(title: "Redis 持久化 RDB 和 AOF 区别", in: [q1, q2, q3])
        XCTAssertEqual(fuzzyHits.first?.question.id, "BG-001")

        let reordered = InterviewBankCatalog.ranked([q1, q3], customOrder: ["BG-003", "BG-001"])
        XCTAssertEqual(reordered.map(\.id), ["BG-003", "BG-001"])

        let catalog = ["缓存与 Redis": ["Redis"], "数据库与存储": ["MySQL"]]
        let groups = InterviewBankCatalog.groups([q1, q2], projects: [], catalog: catalog, groupOrder: ["八股:缓存与 Redis", "八股:数据库与存储"])
        XCTAssertEqual(groups.map(\.title), ["缓存与 Redis", "数据库与存储"])
    }

    func testPreprocessMatchesAlphanumericSingleAndLongProjectPrefixes() {
        let dir = FileManager.default.temporaryDirectory
        let md = "呼应 `K8S-001`、A-002 以及 `ORDERFLOW-012`"
        let result = InterviewProjectDocRenderer.preprocessMarkdown(
            md,
            sourceDirectory: dir,
            questionDisplayIDs: ["K8S-001", "A-002", "ORDERFLOW-012"]
        )
        XCTAssertTrue(result.contains("data-qid=\"K8S-001\""))
        XCTAssertTrue(result.contains("data-qid=\"A-002\""))
        XCTAssertTrue(result.contains("data-qid=\"ORDERFLOW-012\""))
    }

    func testAnswerGeneratorExtractsChineseKeywordsAndAgentSingleAnswerRules() throws {
        let keywords = InterviewQuestionAnswerGenerator.extractKeywords(from: "缓存穿透、击穿与雪崩及 Redis 分布式锁怎么实现？")
        XCTAssertTrue(keywords.contains("Redis"))
        XCTAssertTrue(keywords.contains("缓存"))
        XCTAssertTrue(keywords.contains("分布式锁"))

        let skillText = InterviewQuestionAnswerGenerator.loadBuiltInSkill(libraryRoot: nil)
        XCTAssertTrue(skillText.contains("单答案规范"))
        XCTAssertTrue(skillText.contains("项目实战联动"))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AnswerGenTest-\(UUID().uuidString)")
        let docsDir = root.appendingPathComponent("项目文档")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try "第一段无关内容。\n\n在 OrderFlow 中使用 Redis Lua 脚本做热点库存原子预扣，并通过分布式锁兜底缓存击穿。".write(
            to: docsDir.appendingPathComponent("orderflow.md"),
            atomically: true,
            encoding: .utf8
        )
        let context = InterviewQuestionAnswerGenerator.loadRegisteredProjectsLinkageContext(
            title: "缓存击穿怎么解决？",
            topic: "Redis",
            libraryRoot: root,
            projects: [["id": .string("of"), "name": .string("OrderFlow")]],
            projectDocs: [InterviewProjectDoc(id: "d1", projectID: "of", title: "OrderFlow全景", mode: .copied, storedFile: "orderflow.md")]
        )
        XCTAssertTrue(context.contains("热点库存原子预扣"))
    }
}
