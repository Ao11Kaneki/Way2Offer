import XCTest
@testable import Way2Offer

final class InterviewExperienceAndSyncTests: XCTestCase {
    private func makeTempLibrary() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("w2o-exp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("data"), withIntermediateDirectories: true)
        let bank = """
        {"schema_version":1,"projects":[{"id":"demo-proj","name":"示例项目","prefix":"DP"}],"questions":[],"interviews":[]}
        """
        try Data(bank.utf8).write(to: root.appendingPathComponent("data/bank.json"))
        try Data("{}".utf8).write(to: root.appendingPathComponent("data/coach-config.json"))
        return root
    }

    @MainActor
    func testRegisterExperienceAndCreateExperienceQuestionAndEngineOrder() throws {
        let root = try makeTempLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let ws = root.appendingPathComponent("work-materials")
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)

        let prefs = UserDefaults(suiteName: "w2o-test-\(UUID().uuidString)")!
        let store = InterviewStore(preferences: prefs)
        store.connect(root, remember: false)

        // Prefix collision with existing project should fail.
        XCTAssertThrowsError(try store.registerExperience(name: "冲突实习", kind: .internship, prefix: "DP"))

        let expID = try store.registerExperience(
            name: "XX科技-推荐实习",
            kind: .internship,
            prefix: "SX1",
            company: "XX科技",
            role: "后端实习生",
            period: "2026-06 ~ 2026-09",
            workspaceRoot: ws.path,
            confidentiality: .strict,
            techStack: ["Go", "Redis"],
            ownership: "主导召回延迟优化"
        )
        try store.initializeExperienceWorkspace(at: ws)
        XCTAssertTrue(FileManager.default.fileExists(atPath: ws.appendingPathComponent("01_简历与总结").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ws.appendingPathComponent("放入素材说明.md").path))

        var expDraft = InterviewQuestionDraft(section: "实习/正职", experience: expID, topic: "性能优化")
        expDraft.title = "如何把召回链路 P99 延迟降低 40%？"
        expDraft.answer = "通过本地缓存与并发批处理将 P99 降低 40%。"
        expDraft.followup1 = "本地缓存一致性怎么保证？"
        expDraft.followupAnswer1 = "采用短 TTL 加关键事件异步失效。"
        expDraft.followup2 = "压测口径是什么？"
        expDraft.followupAnswer2 = "峰值流量灰度 7 天监控均值。"
        let expQID = try store.createQuestion(draft: expDraft, addToMemorization: true)
        XCTAssertEqual(expQID, "SX1-001")

        var projDraft = InterviewQuestionDraft(section: "项目", project: "demo-proj", topic: "架构")
        projDraft.title = "项目整体架构如何拆分？"
        projDraft.answer = "按领域拆分为网关、订单和库存模块。"
        projDraft.followup1 = "如何保证幂等？"
        projDraft.followupAnswer1 = "唯一请求号加状态机防重。"
        projDraft.followup2 = "失败怎么重试？"
        projDraft.followupAnswer2 = "本地消息表定时补偿。"
        let projQID = try store.createQuestion(draft: projDraft, addToMemorization: true)
        XCTAssertEqual(projQID, "DP-001")

        let plan = store.engine.makePlan(
            role: "后端工程师",
            projects: ["demo-proj"],
            experiences: [expID],
            sections: ["实习/正职", "项目"],
            total: 4,
            reviews: 0
        )
        XCTAssertEqual(plan.items.first, "SX1-001", "Experience questions should come before project questions in realistic order")
        XCTAssertTrue(plan.items.contains("DP-001"))

        XCTAssertTrue(InterviewExperienceBootstrapOptions().includeSVG)
        let prompt = try XCTUnwrap(store.experienceBootstrapPrompt(experienceID: expID))
        XCTAssertTrue(prompt.contains("way2offer-experience-bootstrap/SKILL.md"))
        XCTAssertTrue(prompt.contains("experience-docs.schema.json"))
        XCTAssertTrue(prompt.contains("严格脱敏"))
        XCTAssertTrue(prompt.contains(ws.path))
        let outline = try XCTUnwrap(store.experienceBootstrapPrompt(
            experienceID: expID, options: .init(stage: .outline, alignResume: false)
        ))
        XCTAssertTrue(outline.contains("跳过简历核对与映射表"))
        let task = try XCTUnwrap(outline.components(separatedBy: "- 具体任务：").last)
        XCTAssertFalse(task.contains("简历映射表"))
        let docsPrompt = try XCTUnwrap(store.experienceBootstrapPrompt(
            experienceID: expID, options: .init(stage: .docs)
        ))
        XCTAssertTrue(docsPrompt.contains("循环动画 SVG"))
        XCTAssertTrue(docsPrompt.contains("不复刻“置身事内/置身事外”"))
        let bankPrompt = try XCTUnwrap(store.experienceBootstrapPrompt(
            experienceID: expID, options: .init(stage: .bank)
        ))
        XCTAssertTrue(bankPrompt.contains("memorization_answer"))
        XCTAssertTrue(bankPrompt.contains("口述速答"))
    }

    @MainActor
    func testSelectiveObsidianSyncExcludesUncheckedSectionsAndCleansUp() throws {
        let root = try makeTempLibrary()
        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent("w2o-out-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outDir)
        }

        let prefs = UserDefaults(suiteName: "w2o-sync-\(UUID().uuidString)")!
        let store = InterviewStore(preferences: prefs)
        store.connect(root, remember: false)

        // With no experience data yet, experience sync sections default to unchecked.
        XCTAssertFalse(store.syncSections.contains(.experienceBank))
        XCTAssertFalse(store.syncSections.contains(.experienceDocs))

        let expID = try store.registerExperience(name: "某厂正职", kind: .fullTime, prefix: "FT1")
        let md = root.appendingPathComponent("复盘.md")
        try "# 正职复盘\n\n📌 面试呼应 FT1-001\n".write(to: md, atomically: true, encoding: .utf8)
        try store.addExperienceDocs(experienceID: expID, urls: [md], mode: .copied)

        // Enable experience docs, export to outDir -> 09_实习正职文档 exists.
        try store.setSyncSections([.allBank, .experienceDocs])
        try store.prepareBankDocuments(to: outDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("01_总题库/_目录.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("09_实习正职文档/_目录.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("03_项目题库").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("08_实习正职题库").path))

        // Uncheck experienceDocs -> managed 09_实习正职文档 is cleaned up.
        try store.setSyncSections([.allBank])
        try store.prepareBankDocuments(to: outDir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("09_实习正职文档").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("01_总题库/_目录.md").path))
    }
}
