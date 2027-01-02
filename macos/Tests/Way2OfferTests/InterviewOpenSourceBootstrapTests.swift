import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct InterviewOpenSourceBootstrapTests {
    private func freshLibrary() throws -> (URL, InterviewStore) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenSourceBootstrap-\(UUID().uuidString)", isDirectory: true)
        try InterviewLibrary.prepare(at: root)
        let store = InterviewStore(preferences: UserDefaults(suiteName: "OpenSource-\(UUID().uuidString)")!)
        store.connect(root)
        return (root, store)
    }

    @Test func registerProjectValidatesPrefixAndBuildsAgentBootstrapPrompt() throws {
        let (root, store) = try freshLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(store.questions.isEmpty)
        #expect(throws: InterviewError.self) {
            try store.registerProject(name: "BadPrefix", prefix: "123", sourceRoot: "")
        }

        try store.registerProject(name: "OrderFlow", prefix: "of", sourceRoot: "/tmp/orderflow")
        #expect(store.projects.count == 1)
        #expect(store.projects[0].text("prefix") == "OF")
        #expect(store.projects[0].text("source_root") == "/tmp/orderflow")

        // Duplicate prefix must be rejected.
        #expect(throws: InterviewError.self) {
            try store.registerProject(name: "Other", prefix: "OF", sourceRoot: "")
        }

        let prompt = try #require(store.projectBootstrapPrompt())
        #expect(prompt.contains("way2offer-project-bootstrap/SKILL.md"))
        #expect(prompt.contains("profiles/backend.md"))
        #expect(prompt.contains("OrderFlow"))
        #expect(prompt.contains("/tmp/orderflow"))
        #expect(prompt.contains("阶段 1 · 源码测绘与考点大纲"))
        #expect(prompt.contains("业务 Leader 面"))

        let docsPrompt = try #require(store.projectBootstrapPrompt(
            options: InterviewBootstrapOptions(domain: .backend, stage: .docs, includeSVG: false)
        ))
        #expect(docsPrompt.contains("宏观视角与业务 Leader 面复盘"))

        let aiPrompt = try #require(store.projectBootstrapPrompt(
            options: InterviewBootstrapOptions(
                domain: .aiAgent,
                stage: .bank,
                questionCount: 20,
                includeSVG: false,
                extraFocus: "工具调度与容错"
            )
        ))
        #expect(aiPrompt.contains("profiles/ai-agent.md"))
        #expect(aiPrompt.contains("阶段 3 · 源码取证写入题库与验收"))
        #expect(aiPrompt.contains("20 题"))
        #expect(aiPrompt.contains("工具调度与容错"))
    }

    @Test func demoBankLoadsOnlyIntoEmptyBankAndNeverOverwritesExistingQuestions() throws {
        let (root, store) = try freshLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        try store.loadDemoBank()
        #expect(store.questions.count == 6)
        #expect(store.projects.contains { $0.text("id") == "demo-orderflow" })
        #expect(store.questions.allSatisfy { $0.seen == 0 })

        // Once non-empty, loadDemoBank must refuse to overwrite user data.
        #expect(throws: InterviewError.self) {
            try store.loadDemoBank()
        }
    }

    @Test func refreshAgentTemplatesUpdatesSkillsAndSchemasWithoutTouchingUserBank() throws {
        let (root, store) = try freshLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        try store.loadDemoBank()
        let bankBefore = try Data(contentsOf: root.appendingPathComponent(AppStoragePaths.interviewBankPath))

        // Simulate an older library missing the new skill/schema and having an outdated AGENT.md.
        let fm = FileManager.default
        let skillURL = root.appendingPathComponent(".agents/skills/way2offer-project-bootstrap/SKILL.md")
        let schemaURL = root.appendingPathComponent("schemas/bank.schema.json")
        let templateURL = root.appendingPathComponent("templates/项目学习文档模板.md")
        let mermaidExamplesURL = root.appendingPathComponent("templates/mermaid-examples.md")
        let svg1URL = root.appendingPathComponent("templates/assets/example-01-race-comparison.svg")
        let svg2URL = root.appendingPathComponent("templates/assets/example-02-balance-bar-slide.svg")
        let svg3URL = root.appendingPathComponent("templates/assets/example-03-atomic-pointer-switch.svg")
        try? fm.removeItem(at: skillURL)
        try? fm.removeItem(at: schemaURL)
        try? fm.removeItem(at: templateURL)
        try? fm.removeItem(at: mermaidExamplesURL)
        try? fm.removeItem(at: svg1URL)
        try Data("旧版 AGENT 规则".utf8).write(to: root.appendingPathComponent("AGENT.md"))

        try store.refreshAgentTemplates()
        #expect(fm.fileExists(atPath: skillURL.path))
        #expect(fm.fileExists(atPath: schemaURL.path))
        #expect(fm.fileExists(atPath: templateURL.path))
        #expect(fm.fileExists(atPath: mermaidExamplesURL.path))
        #expect(fm.fileExists(atPath: svg1URL.path))
        #expect(fm.fileExists(atPath: svg2URL.path))
        #expect(fm.fileExists(atPath: svg3URL.path))
        #expect(try Data(contentsOf: root.appendingPathComponent(AppStoragePaths.interviewBankPath)) == bankBefore)

        // Second refresh should be a no-op (0 updated files).
        let secondCount = try InterviewLibrary.refreshAgentTemplates(in: root)
        #expect(secondCount == 0)
    }

    @Test func bundledSkillsAreDiscoverableAndInstallableForExternalAgents() throws {
        let (root, store) = try freshLibrary()
        let externalSkillsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalAgentSkills-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: externalSkillsDir)
        }

        let skills = store.bundledSkills()
        let ids = Set(skills.map(\.id))
        #expect(ids.contains("way2offer-project-bootstrap"))
        #expect(ids.contains("way2offer-import"))
        #expect(skills.allSatisfy { $0.isSyncedToLibrary })
        #expect(skills.allSatisfy { !$0.description.isEmpty })

        // Install all bundled skills into an external Agent skills directory.
        let installedCount = try store.installAllBundledSkills(intoSkillsDirectory: externalSkillsDir)
        #expect(installedCount == skills.count)
        let fm = FileManager.default
        for skill in skills {
            let installedFile = externalSkillsDir.appendingPathComponent("\(skill.id)/SKILL.md")
            #expect(fm.fileExists(atPath: installedFile.path))
            #expect(try Data(contentsOf: installedFile) == Data(contentsOf: skill.skillFileURL))
        }
    }

    @Test func knowledgeBankAndBulkImportPromptsIncludeProjectLinkage() throws {
        let (root, store) = try freshLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        try store.registerProject(name: "OrderFlow", prefix: "OF", sourceRoot: "/tmp/orderflow")

        let bootstrapPrompt = try #require(store.externalKnowledgeBankPrompt(
            mode: .bootstrapFromScratch,
            role: "Java 后端",
            questionCount: 25,
            extraFocus: "线程池与 Kafka"
        ))
        #expect(bootstrapPrompt.contains("Java 后端"))
        #expect(bootstrapPrompt.contains("25"))
        #expect(bootstrapPrompt.contains("OrderFlow"))
        #expect(bootstrapPrompt.contains("项目实战联动"))
        #expect(bootstrapPrompt.contains("seen_in"))

        let optimizePrompt = try #require(store.externalKnowledgeBankPrompt(
            mode: .optimizeAndLinkProjects,
            role: "",
            memorizationOnly: true,
            skipOptimized: true
        ))
        #expect(optimizePrompt.contains("OrderFlow"))
        #expect(optimizePrompt.contains("项目实战联动"))
        #expect(optimizePrompt.contains("AGENT.md"))
        #expect(optimizePrompt.contains("memorization_bank_ids"))
        #expect(optimizePrompt.contains("answer_optimized"))
        #expect(optimizePrompt.contains("默认跳过已标记"))

        let fullReoptimizePrompt = try #require(store.externalKnowledgeBankPrompt(
            mode: .optimizeAndLinkProjects,
            role: "",
            memorizationOnly: false,
            skipOptimized: false
        ))
        #expect(fullReoptimizePrompt.contains("覆盖全部八股题库"))
        #expect(fullReoptimizePrompt.contains("不跳过已优化标记"))

        let optimizedQ = InterviewQuestion(raw: [
            "id": .string("BG-001"),
            "title": .string("线程池核心参数"),
            "section": .string("八股"),
            "topic": .string("Java 并发"),
            "answer_optimized": .bool(true),
            "answer_optimized_at": .string("2026-12-04")
        ])
        #expect(optimizedQ.isAnswerOptimized)
        #expect(optimizedQ.answerOptimizedAt == "2026-12-04")
        let plainQ = InterviewQuestion(raw: [
            "id": .string("BG-002"),
            "title": .string("Redis 持久化"),
            "section": .string("八股"),
            "topic": .string("Redis")
        ])
        #expect(!plainQ.isAnswerOptimized)

        let bulkWithLink = try #require(store.externalBulkBankImportPrompt(linkProjects: true))
        #expect(bulkWithLink.contains("项目实战联动"))
        #expect(bulkWithLink.contains("项目题与实习/正职题至少附 2 条深挖追问"))
        #expect(bulkWithLink.contains("八股题按需配置无上限追问"))
        #expect(bulkWithLink.contains("完全取代默认 `topics.json`"))
        let bulkWithoutLink = try #require(store.externalBulkBankImportPrompt(linkProjects: false))
        #expect(!bulkWithoutLink.contains("项目实战联动"))

        let importPrompt = try #require(store.externalImportPrompt)
        #expect(importPrompt.contains("背诵版单答案"))
        #expect(!importPrompt.contains("双版本答案"))
    }

    @Test func bundledSkillsDetectMissingProfileAndCopyPromptMaterializesMissingTemplates() throws {
        let (root, store) = try freshLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        let profileURL = root.appendingPathComponent(".agents/skills/way2offer-project-bootstrap/profiles/ai-agent.md")
        let projectDocsSchemaURL = root.appendingPathComponent("schemas/project-docs.schema.json")
        try FileManager.default.removeItem(at: profileURL)
        try FileManager.default.removeItem(at: projectDocsSchemaURL)

        let skillsBefore = store.bundledSkills()
        let bootstrapBefore = try #require(skillsBefore.first(where: { $0.id == "way2offer-project-bootstrap" }))
        #expect(!bootstrapBefore.isSyncedToLibrary)

        // Copying bootstrap prompt auto-syncs missing template files without touching user bank.
        store.copyProjectBootstrapPrompt(options: InterviewBootstrapOptions(domain: .aiAgent, stage: .docs))
        #expect(FileManager.default.fileExists(atPath: profileURL.path))
        #expect(FileManager.default.fileExists(atPath: projectDocsSchemaURL.path))
        let skillsAfter = store.bundledSkills()
        let bootstrapAfter = try #require(skillsAfter.first(where: { $0.id == "way2offer-project-bootstrap" }))
        #expect(bootstrapAfter.isSyncedToLibrary)
    }

    @Test func multiProjectAndExperienceImportPromptsAndOutdatedTemplateDetection() throws {
        let (root, store) = try freshLibrary()
        defer { try? FileManager.default.removeItem(at: root) }

        try store.registerProject(name: "OrderFlow", prefix: "OF", sourceRoot: "")
        try store.registerProject(name: "AgentHub", prefix: "AH", sourceRoot: "")
        let expID = try store.registerExperience(name: "某厂后端", kind: .internship, prefix: "SX")
        let ofID = try #require(store.projects.first(where: { $0.text("prefix") == "OF" })?.text("id"))
        let ahID = try #require(store.projects.first(where: { $0.text("prefix") == "AH" })?.text("id"))

        let othersPrompt = try #require(store.externalInterviewImportPrompt(
            isPersonal: false, projectIDs: [ofID, ahID], experienceIDs: [expID]
        ))
        #expect(othersPrompt.contains("他人面经（通用八股）"))
        #expect(!othersPrompt.contains("--project-interview \(ofID)"))

        let personalMulti = try #require(store.externalInterviewImportPrompt(
            isPersonal: true, projectIDs: [ofID, ahID], experienceIDs: [expID]
        ))
        #expect(personalMulti.contains("--personal --dry-run"))
        #expect(personalMulti.contains("问题全部单独保留"))
        #expect(personalMulti.contains("逐题标记项目关联"))
        #expect(personalMulti.contains("OrderFlow"))
        #expect(personalMulti.contains("AgentHub"))
        #expect(personalMulti.contains("某厂后端"))

        let bulkMulti = try #require(store.externalBulkBankImportPrompt(
            projectIDs: [ofID, ahID], experienceIDs: [expID]
        ))
        #expect(bulkMulti.contains("OrderFlow"))
        #expect(bulkMulti.contains("AgentHub"))
        #expect(bulkMulti.contains("某厂后端"))

        #expect(!store.hasOutdatedImportTemplates)
        let libPy = root.appendingPathComponent("tools/library.py")
        try "# outdated\n".write(to: libPy, atomically: true, encoding: .utf8)
        #expect(store.hasOutdatedImportTemplates)
        try store.refreshAgentTemplates()
        #expect(!store.hasOutdatedImportTemplates)
    }
}
