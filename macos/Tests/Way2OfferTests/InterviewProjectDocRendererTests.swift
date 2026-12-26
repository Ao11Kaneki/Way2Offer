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
        > 📌 **面试呼应 `OF-001`**
        ```mermaid
        flowchart TD
          A["OF-001"] --> B
        ```
        ![动画示意图](./assets/demo.svg)
        """

        let result = InterviewProjectDocRenderer.preprocessMarkdown(
            md,
            sourceDirectory: dir,
            questionDisplayIDs: ["OF-001"]
        )

        XCTAssertFalse(result.contains("title: test"), "YAML frontmatter should be stripped")
        XCTAssertTrue(result.contains("class=\"doc-anchor\""), "Obsidian heading link should become doc-anchor")
        XCTAssertTrue(result.contains("data-heading=\"旅程一：身份与目录\""))
        XCTAssertTrue(result.contains("class=\"q-link\" href=\"way2offer://question/OF-001\""), "Question token should become clickable pill")
        XCTAssertTrue(result.contains("A[\"OF-001\"] --> B"), "Mermaid code fence must stay untouched")
        XCTAssertTrue(result.contains("data:image/svg+xml;base64,"), "Local SVG should be embedded as base64 data URI")
        XCTAssertFalse(result.contains("data-animated-src="), "Static SVG should not generate dual data URIs")
    }

    func testAnimatedSVGGeneratesValidStaticFallbackAndPreservesOriginal() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferAnimSVGTest-\(UUID().uuidString)")
        let assets = dir.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let cssSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40" width="100" height="40">
          <style>
            @keyframes move { 0% { width: 10px; } 100% { width: 80px; } }
            .bar { animation: move 4s ease-in-out infinite; }
          </style>
          <rect class="bar" x="0" y="10" width="10" height="20" fill="#16a34a"/>
        </svg>
        """
        let smilSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40" width="100" height="40">
          <circle cx="20" cy="20" r="8" fill="#2563eb">
            <animate attributeName="cx" from="20" to="80" dur="3s" repeatCount="indefinite"/>
          </circle>
        </svg>
        """
        try cssSVG.write(to: assets.appendingPathComponent("css.svg"), atomically: true, encoding: .utf8)
        try smilSVG.write(to: assets.appendingPathComponent("smil.svg"), atomically: true, encoding: .utf8)

        let frozenCSS = try XCTUnwrap(InterviewProjectDocRenderer.staticSVGData(from: Data(cssSVG.utf8)))
        let frozenCSSText = try XCTUnwrap(String(data: frozenCSS, encoding: .utf8))
        XCTAssertTrue(frozenCSSText.contains("animation:none !important"))
        XCTAssertTrue(XMLParser(data: frozenCSS).parse(), "Static CSS SVG must remain valid XML")

        let frozenSMIL = try XCTUnwrap(InterviewProjectDocRenderer.staticSVGData(from: Data(smilSVG.utf8)))
        let frozenSMILText = try XCTUnwrap(String(data: frozenSMIL, encoding: .utf8))
        XCTAssertFalse(frozenSMILText.contains("<animate"))
        XCTAssertTrue(XMLParser(data: frozenSMIL).parse(), "Static SMIL SVG must remain valid XML")

        let processed = InterviewProjectDocRenderer.preprocessMarkdown(
            "![动画](./assets/css.svg)",
            sourceDirectory: dir,
            questionDisplayIDs: []
        )
        XCTAssertTrue(processed.contains("data-static-src=\"data:image/svg+xml;base64,"))
        XCTAssertTrue(processed.contains("data-animated-src=\"data:image/svg+xml;base64,"))
        let expectedStatic = "data:image/svg+xml;base64,\(frozenCSS.base64EncodedString())"
        let expectedAnimated = "data:image/svg+xml;base64,\(Data(cssSVG.utf8).base64EncodedString())"
        XCTAssertTrue(processed.contains("src=\"\(expectedStatic)\""))
        XCTAssertTrue(processed.contains("data-animated-src=\"\(expectedAnimated)\""))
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

    func testPreprocessSeparatesBlockquoteFromFollowingNumberedListItem() {
        let dir = FileManager.default.temporaryDirectory
        let md = """
        > 📌 **面试呼应 `NA-006`**
        > 必答关键词：预留+max_tokens / usage 冲正
        3. **模型调用回执**：
           * 设想一个故障
        """
        let result = InterviewProjectDocRenderer.preprocessMarkdown(
            md,
            sourceDirectory: dir,
            questionDisplayIDs: ["NA-006"]
        )
        XCTAssertTrue(
            result.contains("必答关键词：预留+max_tokens / usage 冲正\n\n3. **模型调用回执**："),
            "Callout blockquote must be separated by a blank line from a following ordered list item"
        )
        XCTAssertTrue(
            result.contains("NA-006</a>**\n> 必答关键词"),
            "Lines belonging to the same blockquote must stay grouped"
        )
    }

    func testAnswerGeneratorExtractsChineseKeywordsAndAgentSingleAnswerRules() throws {
        let keywords = InterviewQuestionAnswerGenerator.extractKeywords(from: "缓存穿透、击穿与雪崩及 Redis 分布式锁怎么实现？")
        XCTAssertTrue(keywords.contains("Redis"))
        XCTAssertTrue(keywords.contains("缓存"))
        XCTAssertTrue(keywords.contains("分布式锁"))

        let skillText = InterviewQuestionAnswerGenerator.loadBuiltInSkill(libraryRoot: nil)
        XCTAssertTrue(skillText.contains("双层答案规范"))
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

    func testPersonalAnswerContextFusesLinkedKnowledgeTaggedProjectsAndStacks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PersonalAnsCtx-\(UUID().uuidString)")
        let docsDir = root.appendingPathComponent("项目文档")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try "简介段。\n\nQuotaHub 通过本地 Outbox 表与 Kafka UTC 桶聚合实现用量统计，并用 event_id 唯一键防重复消费。".write(
            to: docsDir.appendingPathComponent("quotahub.md"),
            atomically: true,
            encoding: .utf8
        )

        let bgCard = InterviewQuestion(raw: [
            "id": .string("BG-103"),
            "section": .string("八股"),
            "topic": .string("消息队列"),
            "title": .string("消息事件全链路可靠性怎么保证？"),
            "answer": .string("生产端确认 + Broker 刷盘 + 消费端幂等与重试死信队列。"),
            "followups": .array([.object([
                "q": .string("重复消费怎么幂等？"),
                "a": .string("使用全局唯一 event_id 落库唯一索引兜底。")
            ])])
        ])
        let projCard = InterviewQuestion(raw: [
            "id": .string("QH-018"),
            "section": .string("项目"),
            "project_id": .string("qh"),
            "topic": .string("异步事件"),
            "title": .string("QuotaHub 为何同时用 RocketMQ 和 Kafka？"),
            "answer": .string("settle 事务同库写 Outbox 投递 Kafka 批聚合，体验额度单经 RocketMQ 削峰。")
        ])
        let extraBg = InterviewQuestion(raw: [
            "id": .string("BG-264"),
            "section": .string("八股"),
            "topic": .string("消息队列"),
            "title": .string("Kafka 和 RocketMQ 有什么区别？"),
            "answer": .string("RocketMQ 偏业务延迟与死信队列，Kafka 偏高吞吐批处理。")
        ])
        let deprecatedBg = InterviewQuestion(raw: [
            "id": .string("BG-999"),
            "section": .string("八股"),
            "status": .string("deprecated"),
            "topic": .string("消息队列"),
            "title": .string("Kafka 废弃题"),
            "answer": .string("不应该出现在上下文里")
        ])

        let ctx = InterviewQuestionAnswerGenerator.buildPersonalAnswerContext(
            rawQuestion: "项目里 Kafka 和 RocketMQ 怎么用？重复消费如何保证幂等？",
            projectIDs: ["qh"],
            experienceIDs: [],
            linkedQuestionIDs: ["BG-103", "QH-018", "BG-999"],
            questions: [bgCard, projCard, extraBg, deprecatedBg],
            libraryRoot: root,
            projects: [[
                "id": .string("qh"),
                "name": .string("QuotaHub"),
                "stacks": .strings(["Java 21", "Kafka", "RocketMQ"])
            ]],
            projectDocs: [InterviewProjectDoc(id: "d1", projectID: "qh", title: "QuotaHub全景", mode: .copied, storedFile: "quotahub.md")],
            experiences: [],
            experienceDocs: [],
            resumes: []
        )

        XCTAssertEqual(ctx.explicitProjects, ["QuotaHub"])
        XCTAssertTrue(ctx.knowledgeContext.contains("BG-103"))
        XCTAssertTrue(ctx.knowledgeContext.contains("BG-264"))
        XCTAssertFalse(ctx.knowledgeContext.contains("BG-999"))
        XCTAssertTrue(ctx.projectContext.contains("QH-018"))
        XCTAssertTrue(ctx.projectContext.contains("Java 21、Kafka、RocketMQ"))
        XCTAssertTrue(ctx.projectContext.contains("UTC 桶聚合"))

        let extPrompt = InterviewQuestionAnswerGenerator.externalPersonalAnswerPrompt(
            rawQuestion: "项目里 Kafka 和 RocketMQ 怎么用？",
            company: "字节跳动",
            role: "后端实习生",
            round: "一面",
            libraryRoot: root,
            projectNames: ["QuotaHub"],
            linkedQuestionSummaries: ["QH-018（QuotaHub 为何同时用 RocketMQ 和 Kafka？）", "BG-103（消息事件全链路可靠性）"]
        )
        XCTAssertTrue(extPrompt.contains("QuotaHub"))
        XCTAssertTrue(extPrompt.contains("QH-018"))
    }

    @MainActor
    func testDocRendererNoNestedAnchorMarkdownBlocksAndExperienceSkillPrompt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Way2OfferDocAnchorTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let md = """
        参考 [[OF-001]] 和 [架构概览](#系统架构) 以及 OF-001
        """
        let processed = InterviewProjectDocRenderer.preprocessMarkdown(
            md,
            sourceDirectory: dir,
            questionDisplayIDs: ["OF-001"]
        )
        XCTAssertFalse(processed.contains("<a class=\"q-link\" href=\"way2offer://question/OF-001\"><a "), "Must not nest anchor tags around [[OF-001]]")
        let html = InterviewProjectDocRenderer.buildHTML(preprocessedMarkdown: processed, isDark: false)
        XCTAssertTrue(html.contains("window.__jumpToHeading"), "Rendered HTML should expose TOC jump helper")
        XCTAssertTrue(html.contains("window.__findInDoc"), "Rendered HTML should expose find-in-doc helper")
        XCTAssertTrue(html.contains("href.startsWith('#')"), "Rendered HTML should handle standard markdown #heading anchors")

        let blocks = InterviewMarkdownView.parseBlocks("""
        ## 核心结论
        > 这是重点提示
        ---
        | 字段 | 说明 |
        | --- | --- |
        | id | 主键 |
        """)
        XCTAssertTrue(blocks.contains(.heading(level: 2, body: "核心结论")))
        XCTAssertTrue(blocks.contains(.blockquote("这是重点提示")))
        XCTAssertTrue(blocks.contains(.divider))
        XCTAssertTrue(blocks.contains(.table(headers: ["字段", "说明"], rows: [["id", "主键"]])))

        let nioRes = try XCTUnwrap(InterviewCompanyCatalog.resolve("蔚来"))
        XCTAssertTrue(nioRes.keywords.contains("nio"))
        let nioQ = InterviewQuestion(raw: [
            "id": .string("BG-NIO"),
            "section": .string("八股"),
            "topic": .string("Go"),
            "title": .string("GMP 调度"),
            "seen_in": .strings(["2026-nio-后端一面.md"])
        ])
        let nioHit = InterviewCompanyCatalog.query("蔚来", questions: [nioQ])
        XCTAssertEqual(nioHit?.matches.map(\.question.id), ["BG-NIO"])

        let expDraft = InterviewQuestionDraft(section: "实习/正职", experience: "exp-1", topic: "稳定性", title: "线上限流降级怎么做的？")
        let expPrompt = InterviewQuestionAnswerGenerator.externalSkillPrompt(
            draft: expDraft,
            libraryRoot: dir,
            projects: [["id": .string("p1"), "name": .string("OrderFlow")]],
            experiences: [["id": .string("exp-1"), "name": .string("字节后端实习")]]
        )
        XCTAssertTrue(expPrompt.contains("字节后端实习"))
        XCTAssertFalse(expPrompt.contains("项目联动"))
    }
}
