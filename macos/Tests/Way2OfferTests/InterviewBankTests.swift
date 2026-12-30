import Foundation
import Testing
@testable import Way2Offer

private struct BankFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("InterviewBank-" + UUID().uuidString)
    var repo: InterviewRepository { InterviewRepository(root: root) }
    var local: URL { root.appendingPathComponent("练习记录") }
    var cloud: URL { root.appendingPathComponent("Cloud") }
    init() throws {
        let questions = [
            Self.question("R1", topic: "Redis", sources: ["a"]),
            Self.question("R2", topic: "MySQL", sources: ["a", "b", "c", "a"]),
            Self.question("A1", topic: "Agent工程与安全", sources: ["a", "b"]),
            Self.question("A2", topic: "RAG", sources: ["a", "b", "c", "d"]),
            Self.question("P1", section: "项目", project: "orderflow", topic: "订单状态机", sources: ["a"])
        ]
        try repo.write(["projects": .array([.object(["id": .string("orderflow"), "name": .string("OrderFlow")])]), "questions": .array(questions.map { .object($0.raw) }), "custom_root": .object(["keep": .bool(true)])], path: "data/bank.json", create: true)
        try repo.write([:], path: "data/coach-config.json", create: true)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
    static func question(_ id: String, section: String = "八股", project: String = "", topic: String, sources: [String] = []) -> InterviewQuestion {
        var raw: InterviewRecord = ["id": .string(id), "title": .string("题目 " + id), "section": .string(section), "project_id": project.isEmpty ? .null : .string(project), "topic": .string(topic), "answer": .string("原始详细答案"), "memorization_answer": .string("1. **结论**：原始总结。"), "key_points": .strings(["机制"]), "boundaries": .strings(["边界"]), "seen_in": .strings(sources), "custom_question": .bool(true)]
        if section == "项目" { raw["followups"] = .array([.object(["q": .string("追问一"), "a": .string("回答一")]), .object(["q": .string("追问二"), "a": .string("回答二")])]) }
        return InterviewQuestion(raw: raw)
    }
    @MainActor func store() -> InterviewStore {
        let store = InterviewStore(preferences: UserDefaults(suiteName: "BankTest-" + UUID().uuidString)!)
        store.connect(root); return store
    }
}

@MainActor
struct InterviewBankTests {
    @Test func unnumberedFoldersMigrateInOrderWithNotesSelectedCardsAndSittingDocuments() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1", "P1"], included: true)
        let documents = InterviewBankExport.documents(questions: store.questions, projects: store.projects, selected: store.memorizationBankIDs, tag: "")
        for root in [f.local, f.cloud] {
            var oldPaths = Set<String>()
            for (path, text) in documents {
                let old = String(path.dropFirst(3)); oldPaths.insert(old)
                try f.repo.writeText(text, to: root.appendingPathComponent(old))
            }
            try InterviewBankExport.saveManifest(oldPaths, in: root)
            try f.repo.writeText("保留项目笔记", to: root.appendingPathComponent("项目题库/项目题库-OrderFlow/笔记.md"))
            try f.repo.writeText("保留收藏笔记", to: root.appendingPathComponent("背诵题库/项目题库-OrderFlow/笔记.md"))
            try f.repo.writeText("历史清单", to: root.appendingPathComponent("背诵清单/2026-11-13 20.00 背诵.md"))
        }
        try store.exportBank()
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            let visible = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { !$0.hasPrefix(".") }.sorted()
            #expect(visible == ["01_总题库", "03_项目题库", "04_八股题库", "05_背诵题库", "06_背诵与复盘"])
            #expect(try String(contentsOf: root.appendingPathComponent("03_项目题库/项目题库-OrderFlow/笔记.md"), encoding: .utf8) == "保留项目笔记")
            #expect(try String(contentsOf: root.appendingPathComponent("05_背诵题库/项目题库-OrderFlow/笔记.md"), encoding: .utf8) == "保留收藏笔记")
            #expect(try String(contentsOf: root.appendingPathComponent("06_背诵与复盘/2026-11-13 20.00 背诵.md"), encoding: .utf8) == "历史清单")
            #expect(try InterviewBankExport.paths(in: root) == Set(documents.keys))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/_目录.md").path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/八股题库-AI与大模型").path))
        }
        #expect(try InterviewSync.copy(from: f.local, to: f.cloud) == 0)
    }

    @Test func exportUsesFiveFoldersAndKeepsTotalProjectGenericAndSelectedPoolsSeparate() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["P1", "R1"], included: true)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            let names = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { !$0.hasPrefix(".") }
            #expect(Set(names) == Set(["01_总题库", "03_项目题库", "04_八股题库", "05_背诵题库", "06_背诵与复盘"]))
            let paths = try InterviewBankExport.paths(in: root)
            func ids(in directory: String) -> Set<String> {
                if directory == InterviewBankExport.memorizationDirectory {
                    let text = paths.filter { $0.hasPrefix(directory + "/") }.compactMap { try? String(contentsOf: root.appendingPathComponent($0), encoding: .utf8) }.joined()
                    return Set(store.questions.filter { text.contains("`\($0.id)` ·") }.map(\.id))
                }
                return Set(paths.filter { $0.hasPrefix(directory + "/") && !$0.hasSuffix("/_目录.md") }.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent })
            }
            #expect(ids(in: "01_总题库") == ["R1", "R2", "A1", "A2", "P1"])
            #expect(ids(in: "03_项目题库") == ["P1"])
            #expect(ids(in: "04_八股题库") == ["R1", "R2", "A1", "A2"])
            #expect(ids(in: "05_背诵题库") == ["R1", "P1"])
            #expect(!paths.contains { $0.hasPrefix("05_背诵题库/") && $0.hasSuffix("/_目录.md") })
            let files = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("05_背诵题库").path)
            #expect(Set(files) == ["01_项目题库-OrderFlow.md", "02_八股题库-数据库与缓存"])
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/02_八股题库-数据库与缓存/01_Redis.md").path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/八股题库-AI与大模型").path))
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("04_八股题库/02_八股题库-数据库与缓存/01_MySQL/R2.md").path))
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("04_八股题库/02_八股题库-数据库与缓存/02_Redis/R1.md").path))
            let index = try String(contentsOf: root.appendingPathComponent("03_项目题库/_目录.md"), encoding: .utf8)
            #expect(index.contains("OrderFlow")); #expect(!index.contains("Redis"))
        }
    }

    @Test func numberedFolderMigrationRetainsNotesAndSittingDocumentsAndRemovesOldManagedPaths() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        let generated = InterviewDocuments.frontmatter(kind: "bank-card") + "旧生成题卡"
        for root in [f.local, f.cloud] {
            try f.repo.writeText(generated, to: root.appendingPathComponent("04_题库完整版/八股题库-缓存与Redis/R1.md"))
            try InterviewBankExport.saveManifest(["04_题库完整版/八股题库-缓存与Redis/R1.md"], in: root)
            try f.repo.writeText("个人笔记", to: root.appendingPathComponent("03_背诵题库/八股题库-缓存与Redis/我的笔记.md"))
            try f.repo.writeText("项目收藏笔记", to: root.appendingPathComponent("03_背诵题库/项目题库-OrderFlow/我的笔记.md"))
            try f.repo.writeText("旧项目合集", to: root.appendingPathComponent("02_项目题库/项目题库-OrderFlow.md"))
            try f.repo.writeText("项目笔记", to: root.appendingPathComponent("02_项目题库/自用/笔记.md"))
            try f.repo.writeText(InterviewDocuments.frontmatter(kind: "daily-memorize", sittingID: "old") + "历史背诵清单", to: root.appendingPathComponent("01_每日背诵/2026-11-01 20.00 背诵.md"))
            try f.repo.writeText("旧06笔记", to: root.appendingPathComponent("06_背诵清单/2026-11-02 20.00 背诵.md"))
        }
        try store.exportBank()
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            for name in ["01_每日背诵", "02_项目题库", "03_背诵题库", "04_题库完整版", "06_背诵清单"] { #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path)) }
            #expect(try String(contentsOf: root.appendingPathComponent("05_背诵题库/八股题库-缓存与Redis/我的笔记.md"), encoding: .utf8) == "个人笔记")
            #expect(try String(contentsOf: root.appendingPathComponent("05_背诵题库/项目题库-OrderFlow/我的笔记.md"), encoding: .utf8) == "项目收藏笔记")
            #expect(try String(contentsOf: root.appendingPathComponent("03_项目题库/自用/笔记.md"), encoding: .utf8) == "项目笔记")
            #expect(try String(contentsOf: root.appendingPathComponent("06_背诵与复盘/2026-11-01 20.00 背诵.md"), encoding: .utf8).contains("历史背诵清单"))
            #expect(try String(contentsOf: root.appendingPathComponent("06_背诵与复盘/2026-11-02 20.00 背诵.md"), encoding: .utf8) == "旧06笔记")
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("01_总题库/03_八股题库-数据库与缓存/02_Redis/R1.md").path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("03_项目题库/项目题库-OrderFlow.md").path))
            let archived = try #require(FileManager.default.enumerator(atPath: root.appendingPathComponent(".way2offer-archive").path))
            #expect(archived.allObjects.compactMap { $0 as? String }.contains { $0.hasSuffix("02_项目题库/项目题库-OrderFlow.md") })
        }
        #expect(try InterviewSync.copy(from: f.local, to: f.cloud) == 0)
    }

    @Test func pendingLegacyBankStaysAvailableWhileNewSittingDocumentsSync() throws {
        let f = try BankFixture(); defer { f.remove() }
        let legacy = "04_题库完整版/八股题库-缓存与Redis/R1.md"
        for root in [f.local, f.cloud] {
            try f.repo.writeText(InterviewDocuments.frontmatter(kind: "bank-card") + "保留旧题库直到验收", to: root.appendingPathComponent(legacy))
            try InterviewBankExport.saveManifest([legacy], in: root)
        }
        let sitting = "06_背诵与复盘/2026-11-13 20.00 背诵.md"
        try f.repo.writeText("已保存的背诵清单", to: f.local.appendingPathComponent(sitting))
        #expect(try InterviewSync.copy(from: f.local, to: f.cloud) == 1)
        #expect(FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent(legacy).path))
        #expect(try InterviewBankExport.paths(in: f.cloud) == [legacy])
        #expect(try String(contentsOf: f.cloud.appendingPathComponent(sitting), encoding: .utf8) == "已保存的背诵清单")
    }

    @Test func synchronizationRenamesLegacyRootAndPreservesConfigurationAndQuestionBank() async throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store(), old = f.cloud.appendingPathComponent("模拟面试复盘")
        try f.repo.writeText("保留的手写说明", to: old.appendingPathComponent("个人笔记.md"))
        try store.saveOutputFolder(old)
        let bank = try Data(contentsOf: f.repo.url("data/bank.json"))
        await store.synchronize()
        let target = f.cloud.appendingPathComponent("Way2Offer知识库")
        #expect(store.syncError == nil); #expect(store.outputFolder == target)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(try String(contentsOf: target.appendingPathComponent("个人笔记.md"), encoding: .utf8) == "保留的手写说明")
        #expect(try f.repo.read("data/coach-config.json").text("memorize_dir") == target.path)
        #expect(try Data(contentsOf: f.repo.url("data/bank.json")) == bank)
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("04_八股题库/_目录.md").path))
        await store.synchronize(); #expect(store.syncError == nil)
    }

    @Test func rootRenameConflictsAndConcurrentSettingsChangesDoNotLoseOriginalFiles() async throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store(), old = f.cloud.appendingPathComponent("模拟面试复盘"), target = f.cloud.appendingPathComponent("Way2Offer知识库")
        try f.repo.writeText("旧目录笔记", to: old.appendingPathComponent("笔记.md"))
        try f.repo.writeText("已有新目录笔记", to: target.appendingPathComponent("笔记.md"))
        try store.saveOutputFolder(old)
        await store.synchronize()
        #expect(store.syncError != nil)
        #expect(try String(contentsOf: old.appendingPathComponent("笔记.md"), encoding: .utf8) == "旧目录笔记")
        #expect(try String(contentsOf: target.appendingPathComponent("笔记.md"), encoding: .utf8) == "已有新目录笔记")
        try FileManager.default.removeItem(at: target)
        let repo = f.repo; var config = try repo.read("data/coach-config.json"); config["concurrent"] = .bool(true)
        try repo.write(config, path: "data/coach-config.json")
        await store.synchronize()
        #expect(store.syncError != nil)
        #expect(FileManager.default.fileExists(atPath: old.appendingPathComponent("笔记.md").path))
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(try repo.read("data/coach-config.json")["concurrent"] == .bool(true))
    }

    @Test func resolveSyncDestinationMatchesCaseInsensitiveAndExistingRootsWithoutNesting() throws {
        let f = try BankFixture(); defer { f.remove() }
        let fm = FileManager.default
        let vault = f.cloud.appendingPathComponent("Obsidian", isDirectory: true)
        let lowerRoot = vault.appendingPathComponent("Way2offer知识库", isDirectory: true)
        try fm.createDirectory(at: lowerRoot, withIntermediateDirectories: true)

        // Selecting a case-variant folder directly must not append a nested Way2Offer知识库.
        #expect(InterviewBankExport.resolveSyncDestination(for: lowerRoot).path == lowerRoot.standardizedFileURL.path)
        // Selecting the outer vault reuses the existing case-variant child folder on disk.
        #expect(InterviewBankExport.resolveSyncDestination(for: vault).path == lowerRoot.standardizedFileURL.path)
        // Selecting an already-nested path collapses back to the outer root.
        let nested = lowerRoot.appendingPathComponent("Way2Offer知识库", isDirectory: true)
        #expect(InterviewBankExport.resolveSyncDestination(for: nested).path == lowerRoot.standardizedFileURL.path)

        // Selecting a custom-named folder that already holds synced directories must not nest either.
        let custom = vault.appendingPathComponent("我的题库", isDirectory: true)
        try fm.createDirectory(at: custom.appendingPathComponent("01_总题库"), withIntermediateDirectories: true)
        try fm.createDirectory(at: custom.appendingPathComponent("04_八股题库"), withIntermediateDirectories: true)
        #expect(InterviewBankExport.resolveSyncDestination(for: custom).path == custom.standardizedFileURL.path)
    }

    @Test func synchronizationUnwrapsNestedDuplicateRootWithoutDeletingNestedFiles() async throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        let outer = f.cloud.appendingPathComponent("Way2offer知识库", isDirectory: true)
        let nested = outer.appendingPathComponent("Way2Offer知识库", isDirectory: true)
        try f.repo.writeText("手写笔记", to: nested.appendingPathComponent("保留.md"))
        try store.saveOutputFolder(nested)

        await store.synchronize()
        #expect(store.syncError == nil)
        #expect(store.outputFolder?.standardizedFileURL.path == outer.standardizedFileURL.path)
        #expect(FileManager.default.fileExists(atPath: outer.appendingPathComponent("04_八股题库/_目录.md").path))
        // Existing files inside the old nested folder are left untouched for the user to inspect/remove.
        #expect(FileManager.default.fileExists(atPath: nested.appendingPathComponent("保留.md").path))
    }

    @Test func customCategoriesPersistAndCanBeUsedForEditingAndBothExports() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.addTopicFamily("存储引擎")
        #expect(f.store().topicCatalog["存储引擎"] == [])
        try store.addTechnicalTopic("LSM Tree", to: "存储引擎")
        try store.setMemorizationBank(["R1"], included: true)
        let q = try #require(store.questions.first { $0.id == "R1" })
        var draft = InterviewQuestionDraft(q); draft.topic = "LSM Tree/写放大"
        try store.updateQuestion(q, draft: draft)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            for (directory, relative) in [
                ("01_总题库", "01_总题库/03_八股题库-存储引擎/01_LSM Tree/R1.md"),
                ("04_八股题库", "04_八股题库/02_八股题库-存储引擎/01_LSM Tree/R1.md"),
                ("05_背诵题库", "05_背诵题库/01_八股题库-存储引擎/01_LSM Tree.md")
            ] {
                _ = directory
                #expect(try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8).contains("LSM Tree/写放大"))
            }
        }
        #expect(f.store().bankGroups.contains { $0.title == "存储引擎" })
        #expect(f.store().topicCatalog["存储引擎"] == ["LSM Tree"])
    }

    @Test func renamingBuiltInFamilyAndTopicAndMovingTopicUpdateQuestionsAndSyncWithoutTouchingHistory() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1", "R2"], included: true)
        let q = try #require(store.questions.first { $0.id == "R1" })
        var draft = InterviewQuestionDraft(q); draft.topic = "Redis/持久化/恢复"
        try store.updateQuestion(q, draft: draft)
        let before = try #require(store.questions.first { $0.id == "R1" })
        try f.repo.write(["session_id": .string("old"), "status": .string("finished"), "events": .array([.object(["event_id": .string("Q1"), "question_id": .string(q.id), "reference_snapshot": .object(before.raw)])])], path: "练习记录/sessions/old.json", create: true)
        let history = try Data(contentsOf: f.repo.url("练习记录/sessions/old.json"))
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        try store.renameTopicFamily("数据库与缓存", to: "存储技术")
        try store.updateTechnicalTopic("Redis", in: "存储技术", name: "Redis 核心", family: "消息队列")
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        let changed = try #require(store.questions.first { $0.id == "R1" })
        var expected = before.raw; expected["topic"] = .string("Redis 核心/持久化/恢复")
        #expect(changed.raw == expected)
        #expect(store.memorizationBankIDs == ["R1", "R2"])
        #expect(f.store().topicCatalog["数据库与缓存"] == nil)
        #expect(f.store().topicCatalog["存储技术"] == ["MySQL", "Elasticsearch", "PostgreSQL"])
        for root in [f.local, f.cloud] {
            for (directory, mqFolder, storageFolder) in [
                ("01_总题库", "04_八股题库-消息队列/01_Redis 核心", "03_八股题库-存储技术/01_MySQL"),
                ("04_八股题库", "03_八股题库-消息队列/01_Redis 核心", "02_八股题库-存储技术/01_MySQL")
            ] {
                #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(directory + "/八股题库-数据库与缓存/R1.md").path))
                #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(directory + "/" + storageFolder + "/R1.md").path))
                #expect(try String(contentsOf: root.appendingPathComponent(directory + "/" + mqFolder + "/R1.md"), encoding: .utf8).contains("Redis 核心/持久化/恢复"))
                #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(directory + "/" + storageFolder + "/R2.md").path))
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/02_Redis.md").path))
            let moved = try String(contentsOf: root.appendingPathComponent("05_背诵题库/02_八股题库-消息队列/01_Redis 核心.md"), encoding: .utf8)
            #expect(moved.contains("`R1` ·")); #expect(moved.contains("Redis 核心/持久化/恢复")); #expect(!moved.contains("`R2` ·"))
            let remaining = try String(contentsOf: root.appendingPathComponent("05_背诵题库/01_八股题库-存储技术/01_MySQL.md"), encoding: .utf8)
            #expect(remaining.contains("`R2` ·")); #expect(!remaining.contains("`R1` ·"))
        }
        #expect(try Data(contentsOf: f.repo.url("练习记录/sessions/old.json")) == history)
    }

    @Test func categoryValidationRejectsAmbiguityAndOnlyDeletesUnusedNames() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        let before = try Data(contentsOf: f.repo.url("data/bank.json"))
        #expect(throws: InterviewError.self) { try store.addTopicFamily("AI与大模型") }
        #expect(throws: InterviewError.self) { try store.addTopicFamily("Java") }
        #expect(throws: InterviewError.self) { try store.addTopicFamily("大类/子类") }
        #expect(throws: InterviewError.self) { try store.addTechnicalTopic("redis", to: "AI与大模型") }
        #expect(throws: InterviewError.self) { try store.renameTopicFamily("AI与大模型", to: "数据库与缓存") }
        #expect(throws: InterviewError.self) { try store.updateTechnicalTopic("Redis", in: "数据库与缓存", name: "MySQL", family: "数据库与缓存") }
        #expect(throws: InterviewError.self) { try store.deleteTopicFamily("数据库与缓存") }
        #expect(throws: InterviewError.self) { try store.deleteTechnicalTopic("Redis", in: "数据库与缓存") }
        #expect(try Data(contentsOf: f.repo.url("data/bank.json")) == before)
        try store.addTopicFamily("空大类"); try store.addTechnicalTopic("空主题", to: "空大类")
        try store.deleteTechnicalTopic("空主题", in: "空大类"); try store.deleteTopicFamily("空大类")
        #expect(f.store().topicCatalog["空大类"] == nil)
        var invalid = try f.repo.read("data/bank.json"); invalid["topic_catalog"] = .object(["错误": .strings(["主题", "主题"])])
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(invalid) }
        invalid["topic_catalog"] = .object(["错误": .number(1)])
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(invalid) }
    }

    @Test func staleTaxonomyAndActiveTopicRenameCannotPartiallyChangeBank() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store(), other = f.store()
        try other.renameTopicFamily("AI与大模型", to: "人工智能")
        let before = try Data(contentsOf: f.repo.url("data/bank.json"))
        #expect(throws: InterviewError.self) { try store.addTopicFamily("外部覆盖") }
        #expect(try Data(contentsOf: f.repo.url("data/bank.json")) == before)
        try f.repo.write(["session_id": .string("active"), "status": .string("active"), "events": .array([.object(["event_id": .string("Q1"), "question_id": .string("R1")])])], path: "练习记录/sessions/active.json", create: true)
        try store.reload()
        #expect(throws: InterviewError.self) { try store.updateTechnicalTopic("Redis", in: "数据库与缓存", name: "Redis 核心", family: "数据库与缓存") }
        #expect(try Data(contentsOf: f.repo.url("data/bank.json")) == before)
    }

    @Test func malformedExternalBankIsRejectedBeforeEditingOrCollecting() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store(), repo = f.repo
        var bank = try repo.read("data/bank.json")
        bank["questions"] = .array(bank.records("questions").map(InterviewValue.object) + [.object(bank.records("questions")[0])])
        try repo.write(bank, path: "data/bank.json")
        let before = try Data(contentsOf: repo.url("data/bank.json"))
        #expect(throws: InterviewError.self) { try store.setMemorizationBank(["R1"], included: true) }
        #expect(throws: InterviewError.self) { try store.addTopicFamily("新分类") }
        #expect(try Data(contentsOf: repo.url("data/bank.json")) == before)
    }

    @Test func categoriesRankAllQuestionsByUniqueSourceCountWithoutPriorityFiltering() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        let ai = try #require(store.bankGroups.first { $0.title == "AI与大模型" })
        #expect(store.bankQuestions(in: ai).map(\.id) == ["A2", "A1"])
        let db = try #require(store.bankGroups.first { $0.title == "数据库与缓存" })
        #expect(store.bankQuestions(in: db).map(\.id) == ["R2", "R1"])
        #expect(store.questions.first { $0.id == "R2" }?.seen == 3)
        #expect(store.memorizationBank.isEmpty)
    }

    @Test func singleAndCategorySelectionsAreIdempotentPersistentAndMergeIntoTheSameDocument() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1"], included: true)
        let singlePath = "05_背诵题库/01_八股题库-数据库与缓存/01_Redis.md"
        #expect(FileManager.default.fileExists(atPath: f.local.appendingPathComponent(singlePath).path))
        let db = try #require(store.bankGroups.first { $0.title == "数据库与缓存" })
        try store.setMemorizationBank(Set(store.bankQuestions(in: db).map(\.id)), included: true)
        try store.setMemorizationBank(["P1"], included: true)
        let before = try Data(contentsOf: f.root.appendingPathComponent("data/bank.json"))
        try store.setMemorizationBank(["R1", "R2"], included: true)
        #expect(try Data(contentsOf: f.root.appendingPathComponent("data/bank.json")) == before)
        #expect(f.store().memorizationBankIDs == ["R1", "R2", "P1"])
        #expect(FileManager.default.fileExists(atPath: f.local.appendingPathComponent("05_背诵题库/01_项目题库-OrderFlow.md").path))
        let mysqlDoc = try String(contentsOf: f.local.appendingPathComponent("05_背诵题库/02_八股题库-数据库与缓存/01_MySQL.md"), encoding: .utf8)
        let redisDoc = try String(contentsOf: f.local.appendingPathComponent("05_背诵题库/02_八股题库-数据库与缓存/02_Redis.md"), encoding: .utf8)
        #expect(mysqlDoc.contains("共 1 题")); #expect(mysqlDoc.contains("`R2` ·")); #expect(!mysqlDoc.contains("`R1` ·"))
        #expect(redisDoc.contains("共 1 题")); #expect(redisDoc.contains("`R1` ·")); #expect(!redisDoc.contains("`A1` ·"))
        #expect(!redisDoc.contains("<details>"))
        #expect(redisDoc.components(separatedBy: "**总结**").count == 2)
        #expect(redisDoc.components(separatedBy: "**详细**").count == 2)
        let index = try String(contentsOf: f.local.appendingPathComponent("01_总题库/03_八股题库-数据库与缓存/_目录.md"), encoding: .utf8)
        #expect(index.contains("MySQL")); #expect(index.contains("Redis"))
        let repo = f.repo; var bank = try repo.read("data/bank.json")
        bank["questions"] = .array(bank.records("questions").map(InterviewValue.object) + [.object(BankFixture.question("R3", topic: "Redis", sources: ["x", "y"]).raw)])
        try repo.write(bank, path: "data/bank.json"); try store.reload()
        #expect(!store.memorizationBankIDs.contains("R3"))
        try store.setMemorizationBank(["R3"], included: true)
        let mergedRedis = try String(contentsOf: f.local.appendingPathComponent("05_背诵题库/02_八股题库-数据库与缓存/02_Redis.md"), encoding: .utf8)
        #expect(mergedRedis.contains("共 2 题"))
        #expect(try #require(mergedRedis.range(of: "`R3` ·")).lowerBound < #require(mergedRedis.range(of: "`R1` ·")).lowerBound)
    }

    @Test func mergedMemorizationMigratesManagedCardsAndIndexesWhileRetainingPersonalNotes() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1", "R2", "P1"], included: true)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        let bankBefore = try Data(contentsOf: f.repo.url("data/bank.json"))
        let prefix = InterviewBankExport.memorizationDirectory + "/"
        for root in [f.local, f.cloud] {
            var paths = try InterviewBankExport.paths(in: root)
            for path in paths.filter({ $0.hasPrefix(prefix) }) {
                try FileManager.default.removeItem(at: root.appendingPathComponent(path))
                paths.remove(path)
            }
            for q in store.memorizationBank {
                let group = InterviewBankCatalog.group(q, projects: store.projects)
                let path = prefix + group.folder + "/" + q.id + ".md"
                try f.repo.writeText(InterviewDocuments.frontmatter(kind: "bank-card") + InterviewDocuments.cards([q], tag: ""), to: root.appendingPathComponent(path))
                paths.insert(path)
            }
            let index = prefix + "八股题库-数据库与缓存/_目录.md"
            try f.repo.writeText(InterviewDocuments.frontmatter(kind: "bank-index") + "旧目录", to: root.appendingPathComponent(index))
            paths.insert(index)
            try InterviewBankExport.saveManifest(paths, in: root)
            try f.repo.writeText("个人笔记", to: root.appendingPathComponent(prefix + "八股题库-数据库与缓存/笔记.md"))
        }
        try store.exportBank()
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            let paths = try InterviewBankExport.paths(in: root).filter { $0.hasPrefix(prefix) }
            #expect(paths == [
                prefix + "01_项目题库-OrderFlow.md",
                prefix + "02_八股题库-数据库与缓存/01_MySQL.md",
                prefix + "02_八股题库-数据库与缓存/02_Redis.md"
            ])
            let textR1 = try String(contentsOf: root.appendingPathComponent(prefix + "02_八股题库-数据库与缓存/02_Redis.md"), encoding: .utf8)
            let textR2 = try String(contentsOf: root.appendingPathComponent(prefix + "02_八股题库-数据库与缓存/01_MySQL.md"), encoding: .utf8)
            #expect(textR1.contains("共 1 题")); #expect(textR1.contains("`R1` ·"))
            #expect(textR2.contains("共 1 题")); #expect(textR2.contains("`R2` ·"))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(prefix + "项目题库-OrderFlow").path))
            let retained = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(prefix + "八股题库-数据库与缓存").path)
            #expect(retained == ["笔记.md"])
            #expect(try String(contentsOf: root.appendingPathComponent(prefix + "八股题库-数据库与缓存/笔记.md"), encoding: .utf8) == "个人笔记")
        }
        #expect(try InterviewSync.copy(from: f.local, to: f.cloud) == 0)
        #expect(try Data(contentsOf: f.repo.url("data/bank.json")) == bankBefore)
    }

    @Test func unfinishedAnswersDoNotFreezeCurrentTitlesOrClassificationInAnyBank() async throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.exportBank()
        let fullPath = "04_八股题库/02_八股题库-数据库与缓存/02_Redis/R1.md"
        let fullBefore = try Data(contentsOf: f.local.appendingPathComponent(fullPath))
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        var questions = bank.records("questions")
        var unfinished = BankFixture.question("R3", topic: "Redis").raw
        unfinished["answer"] = .string("")
        questions.append(unfinished)
        bank["questions"] = .array(questions.map(InterviewValue.object))
        try repo.write(bank, path: "data/bank.json")
        try store.reload()
        try store.setMemorizationBank(["R1", "R2"], included: true)
        #expect(store.syncError == nil)
        try store.renameTopicFamily("数据库与缓存", to: "存储技术")
        let q = try #require(store.questions.first { $0.id == "R1" })
        var draft = InterviewQuestionDraft(q); draft.title = "当前题目标题"
        try store.updateQuestion(q, draft: draft)
        try store.saveOutputFolder(f.cloud)
        await store.synchronize()
        #expect(store.syncError == nil)
        let text = try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-存储技术/02_Redis.md"), encoding: .utf8)
        #expect(text.contains("共 1 题")); #expect(text.contains("`R1` ·"))
        #expect(!text.contains("`R3` ·"))
        #expect(text.contains("当前题目标题"))
        for (directory, cacheFolder, oldFolder) in [
            ("01_总题库", "03_八股题库-存储技术/02_Redis", "03_八股题库-数据库与缓存"),
            ("04_八股题库", "02_八股题库-存储技术/02_Redis", "02_八股题库-数据库与缓存")
        ] {
            let path = f.cloud.appendingPathComponent(directory + "/" + cacheFolder + "/R1.md")
            #expect(try String(contentsOf: path, encoding: .utf8).contains("当前题目标题"))
            let pending = try String(contentsOf: f.cloud.appendingPathComponent(directory + "/" + cacheFolder + "/R3.md"), encoding: .utf8)
            #expect(pending.contains("详细待补充。"))
            #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent(directory + "/" + oldFolder).path))
        }
        #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent(fullPath).path))
        #expect(!FileManager.default.fileExists(atPath: f.local.appendingPathComponent(fullPath).path))
        #expect(!fullBefore.isEmpty)
        try store.setMemorizationBank(["R3"], included: true)
        await store.synchronize()
        #expect(store.syncError == nil)
        let selected = try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-存储技术/02_Redis.md"), encoding: .utf8)
        #expect(selected.contains("共 2 题")); #expect(selected.contains("详细待补充。"))
    }

    @Test func legacyBusinessCategoryMigratesToSceneDesignWithoutChangingCardsOrHistory() throws {
        let f = try BankFixture(); defer { f.remove() }
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        let legacy = BankFixture.question("YW-004", section: "业务", topic: "协作与复盘", sources: ["来源"]).raw
        bank["questions"] = .array(bank.records("questions").map(InterviewValue.object) + [.object(legacy)])
        bank["memorization_bank_ids"] = .strings(["YW-004"])
        try repo.write(bank, path: "data/bank.json")
        let before = try Data(contentsOf: repo.url("data/bank.json"))
        try repo.write(["session_id": .string("history"), "status": .string("finished"), "events": .array([.object(["event_id": .string("Q1"), "question_id": .string("YW-004"), "reference_snapshot": .object(legacy)])])], path: "练习记录/sessions/history.json", create: true)
        let history = try Data(contentsOf: repo.url("练习记录/sessions/history.json"))
        let store = f.store()
        let migrated = try #require(store.questions.first { $0.id == "YW-004" })
        var expected = legacy; expected["section"] = .string("八股")
        #expect(migrated.raw == expected)
        #expect(InterviewBankCatalog.group(migrated, projects: store.projects, catalog: store.topicCatalog).title == "场景题")
        #expect(store.memorizationBankIDs == ["YW-004"])
        #expect(!InterviewBankCatalog.sections.contains("业务"))
        let backups = try repo.list("data/backups")
        #expect(backups.count == 1)
        #expect(try JSONDecoder().decode(InterviewRecord.self, from: Data(contentsOf: backups[0])) == JSONDecoder().decode(InterviewRecord.self, from: before))
        try store.reload()
        #expect(try repo.list("data/backups").count == 1)
        try store.exportBank()
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("01_总题库/03_八股题库-场景题/01_协作与复盘/YW-004.md").path))
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/01_八股题库-场景题/01_协作与复盘.md").path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("01_总题库/业务题库").path))
        }
        #expect(try Data(contentsOf: repo.url("练习记录/sessions/history.json")) == history)
    }

    @Test func businessMigrationWaitsForPendingAgentBatch() throws {
        let f = try BankFixture(); defer { f.remove() }
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        bank["questions"] = .array(bank.records("questions").map(InterviewValue.object) + [.object(BankFixture.question("YW-1", section: "业务", topic: "协作与复盘").raw)])
        try repo.write(bank, path: "data/bank.json")
        try repo.write(["question_ids": .strings(["YW-1"])], path: "data/.export-pending.json", create: true)
        let before = try Data(contentsOf: repo.url("data/bank.json"))
        let store = f.store()
        #expect(try Data(contentsOf: repo.url("data/bank.json")) == before)
        #expect(try repo.list("data/backups").isEmpty)
        #expect(throws: InterviewError.self) { try store.exportBank() }
        try FileManager.default.removeItem(at: repo.url("data/.export-pending.json"))
        try store.reload()
        #expect(!store.questions.contains { $0.section == "业务" })
    }

    @Test func editsMoveSelectedQuestionsAndPruneSyncedOldPathsWithoutChangingHistory() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1"], included: true)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        let q = try #require(store.questions.first { $0.id == "R1" })
        let history: InterviewRecord = ["session_id": .string("history"), "status": .string("finished"), "events": .array([.object(["event_id": .string("Q1"), "question_id": .string(q.id), "reference_snapshot": .object(q.raw)])])]
        try f.repo.write(history, path: "练习记录/sessions/history.json", create: true)
        let historyBefore = try Data(contentsOf: f.root.appendingPathComponent("练习记录/sessions/history.json"))
        try f.repo.writeText("个人笔记", to: f.cloud.appendingPathComponent("05_背诵题库/八股题库-数据库与缓存/我的笔记.md"))
        var draft = InterviewQuestionDraft(q); draft.title = "修改后的标题"; draft.topic = "Kafka/分区"
        draft.answer = "更新后的详细答案"; draft.summary = "1. **结论**：更新后的总结。"
        try store.updateQuestion(q, draft: draft)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for root in [f.local, f.cloud] {
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/01_Redis.md").path))
            let newPath = root.appendingPathComponent("05_背诵题库/01_八股题库-消息队列/01_Kafka.md")
            let text = try String(contentsOf: newPath, encoding: .utf8)
            #expect(text.contains("修改后的标题")); #expect(text.contains("更新后的详细答案"))
            #expect(text.contains("更新后的总结"))
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("01_总题库/04_八股题库-消息队列/01_Kafka/R1.md").path))
        }
        #expect(try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/八股题库-数据库与缓存/我的笔记.md"), encoding: .utf8) == "个人笔记")
        #expect(try Data(contentsOf: f.root.appendingPathComponent("练习记录/sessions/history.json")) == historyBefore)
        let bank = try f.repo.read("data/bank.json")
        #expect(bank["custom_root"]?.object["keep"] == .bool(true))
        #expect(bank.records("questions").first { $0.text("id") == "R1" }?["custom_question"] == .bool(true))
        #expect(store.memorizationBankIDs == ["R1"])
    }

    @Test func removingSelectionAndDeletingQuestionCleanOnlyTheirManagedDocuments() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1", "R2"], included: true)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        try store.setMemorizationBank(["R1"], included: false)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        let remaining = try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/01_MySQL.md"), encoding: .utf8)
        #expect(remaining.contains("`R2` ·")); #expect(!remaining.contains("`R1` ·"))
        #expect(remaining.contains("共 1 题"))
        #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/02_Redis.md").path))
        #expect(FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("01_总题库/03_八股题库-数据库与缓存/02_Redis/R1.md").path))
        try store.deleteQuestion(try #require(store.questions.first { $0.id == "R2" }))
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("01_总题库/03_八股题库-数据库与缓存/01_MySQL/R2.md").path))
        #expect(store.memorizationBankIDs.isEmpty)
        for root in [f.local, f.cloud] {
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存").path))
            #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("05_背诵题库").path))
        }
    }

    @Test func sectionChangesValidateProjectFollowupsAndPreserveStableIDAndSources() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store(), q = try #require(f.store().questions.first { $0.id == "R1" })
        var draft = InterviewQuestionDraft(q); draft.section = "项目"; draft.project = "orderflow"; draft.topic = "订单状态机"
        #expect(throws: InterviewError.self) { try store.updateQuestion(q, draft: draft) }
        draft.followup1 = "状态机入口？"; draft.followupAnswer1 = "回答一"; draft.followup2 = "状态机边界？"; draft.followupAnswer2 = "回答二"
        try store.updateQuestion(q, draft: draft)
        let project = try #require(store.questions.first { $0.id == q.id })
        #expect(project.project == "orderflow"); #expect(project.seen == q.seen); #expect(project.followups.count == 2)
        draft = InterviewQuestionDraft(project); draft.section = "八股"; draft.topic = "Redis"
        try store.updateQuestion(project, draft: draft)
        let generic = try #require(store.questions.first { $0.id == q.id })
        #expect(generic.raw["project_id"] == .null); #expect(generic.followups.count == 2)
        // 八股 supports unlimited followups (0, 1, or 3+) and rejects incomplete pairs.
        draft = InterviewQuestionDraft(generic)
        draft.followups.append(.init(question: "为什么不用本地缓存？", answer: "多实例一致性难维护，需配合分布式缓存或失效广播。"))
        try store.updateQuestion(generic, draft: draft)
        let genericThree = try #require(store.questions.first { $0.id == q.id })
        #expect(genericThree.followups.count == 3)
        draft = InterviewQuestionDraft(genericThree)
        draft.followups = [.init(question: "缺少回答的追问", answer: "")]
        #expect(throws: InterviewError.self) { try store.updateQuestion(genericThree, draft: draft) }
        draft = InterviewQuestionDraft(genericThree)
        draft.followups = []
        try store.updateQuestion(genericThree, draft: draft)
        let genericEmpty = try #require(store.questions.first { $0.id == q.id })
        #expect(genericEmpty.followups.isEmpty)
        draft = InterviewQuestionDraft(genericEmpty); draft.topic = "订单状态机"
        #expect(throws: InterviewError.self) { try store.updateQuestion(genericEmpty, draft: draft) }
    }

    @Test func staleEditsPendingAgentWorkAndBackupFailureCannotOverwriteBank() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store(), q = try #require(store.questions.first { $0.id == "R1" })
        var draft = InterviewQuestionDraft(q); draft.title = "新标题"
        let repo = f.repo; var bank = try repo.read("data/bank.json")
        var records = bank.records("questions"); records[0]["answer"] = .string("Agent 已修改")
        bank["questions"] = .array(records.map(InterviewValue.object)); try repo.write(bank, path: "data/bank.json")
        let before = try Data(contentsOf: repo.url("data/bank.json"))
        #expect(throws: InterviewError.self) { try store.updateQuestion(q, draft: draft) }
        #expect(try Data(contentsOf: repo.url("data/bank.json")) == before)
        try store.reload()
        let current = try #require(store.questions.first { $0.id == "R1" })
        try repo.write(["question_ids": .strings(["R1"])], path: "data/.export-pending.json", create: true)
        #expect(throws: InterviewError.self) { try store.updateQuestion(current, draft: draft) }
        #expect(throws: InterviewError.self) { try store.setMemorizationBank(["R1"], included: true) }
        try FileManager.default.removeItem(at: repo.url("data/.export-pending.json"))
        try repo.writeText("无法创建备份目录", to: repo.url("data/backups"))
        #expect(throws: (any Error).self) { try store.updateQuestion(current, draft: draft) }
        #expect(try Data(contentsOf: repo.url("data/bank.json")) == before)
    }

    @Test func legacyHighBankIsArchivedAndNoLongerSynchronized() throws {
        let f = try BankFixture(); defer { f.remove() }
        let old = "03_高频八股题库/03_高频八股题库-Java与JVM.md"
        for folder in [f.local, f.cloud] {
            try f.repo.writeText("旧生成题库", to: folder.appendingPathComponent(old))
            try f.repo.writeText("用户笔记", to: folder.appendingPathComponent("03_高频八股题库/我的笔记.md"))
        }
        try f.store().exportBank()
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        for folder in [f.local, f.cloud] {
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(old).path))
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("03_高频八股题库/我的笔记.md").path))
            let enumerator = try #require(FileManager.default.enumerator(atPath: folder.appendingPathComponent(".way2offer-archive").path))
            #expect(enumerator.allObjects.compactMap { $0 as? String }.contains { $0.hasSuffix(old) })
        }
    }

    @Test func exportHandlesFolderCollisionsAndNeverOverwritesUserNotesOrEscapesRoot() throws {
        let f = try BankFixture(); defer { f.remove() }
        let projects: [InterviewRecord] = [["id": .string("a"), "name": .string("A/B")], ["id": .string("b"), "name": .string("A:B")]]
        let questions = [BankFixture.question("../A", section: "项目", project: "a", topic: "章节"), BankFixture.question("..:A", section: "项目", project: "b", topic: "章节")]
        let documents = InterviewBankExport.documents(questions: questions, projects: projects, selected: Set(questions.map(\.id)), tag: "")
        #expect(documents.keys.allSatisfy(InterviewBankExport.isBankPath))
        #expect(Set(documents.keys.filter { $0.hasPrefix("05_背诵题库/") }.map { $0.components(separatedBy: "/")[1] }).count == 2)
        try InterviewBankExport.write(documents, to: f.local)
        let path = try #require(documents.keys.first { $0.hasPrefix("05_背诵题库/") })
        try f.repo.writeText("个人内容", to: f.cloud.appendingPathComponent(path))
        #expect(throws: InterviewError.self) { try InterviewSync.copy(from: f.local, to: f.cloud) }
        #expect(try String(contentsOf: f.cloud.appendingPathComponent(path), encoding: .utf8) == "个人内容")
        try f.repo.writeText("本地个人内容", to: f.local.appendingPathComponent(path))
        #expect(throws: InterviewError.self) { try InterviewBankExport.write(documents, to: f.local) }
        #expect(try String(contentsOf: f.local.appendingPathComponent(path), encoding: .utf8) == "本地个人内容")
        #expect(throws: InterviewError.self) { try InterviewBankExport.file("05_背诵题库/../越界.md", in: f.local) }
    }

    @Test func editingAutomaticallySyncsAndCloudFailureKeepsSavedChangesForRetry() async throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["R1"], included: true)
        let unavailable = f.root.appendingPathComponent("unavailable")
        try f.repo.writeText("不是文件夹", to: unavailable)
        try store.saveOutputFolder(unavailable)
        let q = try #require(store.questions.first { $0.id == "R1" })
        var draft = InterviewQuestionDraft(q); draft.title = "离线保存的标题"
        try store.updateQuestion(q, draft: draft)
        for _ in 0..<100 {
            if store.syncError != nil && !store.syncing { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.syncError != nil)
        #expect(f.store().questions.first { $0.id == "R1" }?.title == "离线保存的标题")
        try store.saveOutputFolder(f.cloud)
        await store.synchronize()
        #expect(store.syncError == nil)
        let text = try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/01_Redis.md"), encoding: .utf8)
        #expect(text.contains("离线保存的标题"))
        let saved = try #require(store.questions.first { $0.id == "R1" })
        draft = InterviewQuestionDraft(saved); draft.title = "自动同步的标题"
        try store.updateQuestion(saved, draft: draft)
        for _ in 0..<100 {
            if (try? String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/01_Redis.md"), encoding: .utf8))?.contains("自动同步的标题") == true && !store.syncing { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try String(contentsOf: f.cloud.appendingPathComponent("05_背诵题库/01_八股题库-数据库与缓存/01_Redis.md"), encoding: .utf8).contains("自动同步的标题"))
    }

    @Test func timestampsRoundTripWithAndWithoutFractionalSeconds() throws {
        let original = try #require(InterviewClock.parse("2026-11-13T12:30:00+08:00"))
        let roundTrip = try #require(InterviewClock.parse(InterviewClock.timestamp(original)))
        #expect(abs(original.timeIntervalSince(roundTrip)) < 0.001)
    }

    @Test func interruptedCopyTracksNewFilesSoRemovedSelectionsDoNotBecomeOrphans() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        try store.setMemorizationBank(["A1", "R1"], included: true)
        let legacy = "05_背诵题库/阻断目录/旧题.md"
        try f.repo.writeText(InterviewDocuments.frontmatter(kind: "bank-card") + "迁移中的旧题卡", to: f.local.appendingPathComponent(legacy))
        try InterviewBankExport.saveManifest(InterviewBankExport.paths(in: f.local).union([legacy]), in: f.local)
        let blocker = f.cloud.appendingPathComponent("05_背诵题库/阻断目录")
        try f.repo.writeText("阻止目录创建", to: blocker)
        #expect(throws: (any Error).self) { try InterviewSync.copy(from: f.local, to: f.cloud) }
        let oldPath = "05_背诵题库/01_八股题库-AI与大模型/01_Agent工程与安全.md"
        #expect(FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent(oldPath).path))
        try store.setMemorizationBank(["A1"], included: false)
        try FileManager.default.removeItem(at: blocker)
        _ = try InterviewSync.copy(from: f.local, to: f.cloud)
        #expect(!FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent(oldPath).path))
        #expect(FileManager.default.fileExists(atPath: f.cloud.appendingPathComponent("01_总题库/02_八股题库-AI与大模型/01_Agent工程与安全/A1.md").path))
    }

    @Test func exportIncludesPerCategorySequentialNumbers() throws {
        let f = try BankFixture(); defer { f.remove() }
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        var qs = bank.records("questions")
        qs.append(BankFixture.question("R3", topic: "Redis", sources: ["s1", "s2"]).raw)
        bank["questions"] = .array(qs.map(InterviewValue.object))
        try repo.write(bank, path: "data/bank.json")
        let store = f.store()
        try store.setMemorizationBank(["R1", "R3"], included: true)
        let docs = InterviewBankExport.documents(questions: store.questions, projects: store.projects, selected: store.memorizationBankIDs, tag: "", catalog: store.topicCatalog)
        let memDoc = try #require(docs["05_背诵题库/01_八股题库-数据库与缓存/01_Redis.md"])
        #expect(memDoc.contains("### 1. "))
        #expect(memDoc.contains("### 2. "))
        #expect(memDoc.contains("第 1/2 题"))
        #expect(memDoc.contains("第 2/2 题"))
        let subIndexDoc = try #require(docs["04_八股题库/02_八股题库-数据库与缓存/02_Redis/_目录.md"])
        #expect(subIndexDoc.contains("1. [R3 · "))
        #expect(subIndexDoc.contains("2. [R1 · "))
        let cardDoc = try #require(docs["04_八股题库/02_八股题库-数据库与缓存/02_Redis/R3.md"])
        #expect(cardDoc.contains("第 1/2 题"))
        let cardDoc2 = try #require(docs["04_八股题库/02_八股题库-数据库与缓存/02_Redis/R1.md"])
        #expect(cardDoc2.contains("第 2/2 题"))
    }

    @Test func saveGroupOrderPersistsDragReorderAndPreservesOtherSections() throws {
        let f = try BankFixture(); defer { f.remove() }
        let store = f.store()
        let knowledge = store.bankGroups.filter { $0.section == "八股" }
        #expect(knowledge.count >= 2)
        let reversed = knowledge.map(\.id).reversed().map { $0 }
        try store.saveGroupOrder(["项目:keep-me"])
        try store.saveGroupOrder(reversed)
        #expect(store.groupOrder == ["项目:keep-me"] + reversed)
        #expect(f.store().bankGroups.filter { $0.section == "八股" }.map(\.id) == reversed)
    }

    @Test func pinQuestionsFloatsToTopSupportsMultiPinnedReorderAndCleansOnDelete() throws {
        let f = try BankFixture(); defer { f.remove() }
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        var qs = bank.records("questions")
        qs.append(BankFixture.question("R3", topic: "Redis", sources: []).raw)
        bank["questions"] = .array(qs.map(InterviewValue.object))
        try repo.write(bank, path: "data/bank.json")

        let store = f.store()
        let r1 = try #require(store.questions.first { $0.id == "R1" })
        let r3 = try #require(store.questions.first { $0.id == "R3" })
        let a1 = try #require(store.questions.first { $0.id == "A1" })
        let redisGroup = InterviewBankCatalog.group(r1, projects: store.projects, experiences: store.experiences, catalog: store.topicCatalog)

        // Default order in Redis group: R2 (3 seen), R1 (1 seen), R3 (0 seen)
        #expect(store.cachedRankedByGroup[redisGroup.id]?.map(\.id) == ["R2", "R1", "R3"])

        // Pin R3 (0 seen) -> jumps ahead of R2 (3 seen) and R1
        try store.setQuestionPinned(r3, pinned: true)
        #expect(store.cachedRankedByGroup[redisGroup.id]?.map(\.id) == ["R3", "R2", "R1"])

        // Pin A1 in another group, then pin R1 in Redis -> pinned order is [R1, A1, R3]
        try store.setQuestionPinned(a1, pinned: true)
        try store.setQuestionPinned(r1, pinned: true)
        #expect(store.pinnedQuestionIDs == ["R1", "A1", "R3"])
        #expect(store.cachedRankedByGroup[redisGroup.id]?.map(\.id) == ["R1", "R3", "R2"])

        // Drag-reorder pinned questions inside Redis: [R3, R1] -> A1's slot stays untouched
        try store.reorderPinnedQuestions(["R3", "R1"])
        #expect(store.pinnedQuestionIDs == ["R3", "A1", "R1"])
        #expect(f.store().cachedRankedByGroup[redisGroup.id]?.map(\.id) == ["R3", "R1", "R2"])

        // Unpin R3 -> R1 stays pinned at #1, R2 (higher seen) ranks ahead of unpinned R3
        try store.setQuestionPinned(r3, pinned: false)
        #expect(store.pinnedQuestionIDs == ["A1", "R1"])
        #expect(store.cachedRankedByGroup[redisGroup.id]?.map(\.id) == ["R1", "R2", "R3"])

        // Deleting pinned question R1 cleans pinned_question_ids
        let freshR1 = try #require(store.questions.first { $0.id == "R1" })
        try store.deleteQuestion(freshR1)
        #expect(store.pinnedQuestionIDs == ["A1"])

        // Starred questions persist, toggle cleanly, and clean up on question delete
        let freshR3 = try #require(store.questions.first { $0.id == "R3" })
        let freshA1 = try #require(store.questions.first { $0.id == "A1" })
        try store.toggleStarred(freshR3)
        try store.toggleStarred(freshA1)
        #expect(store.starredQuestionIDs == Set(["R3", "A1"]))
        #expect(f.store().starredQuestionIDs == Set(["R3", "A1"]))
        try store.toggleStarred(freshA1)
        #expect(store.starredQuestionIDs == Set(["R3"]))
        try store.deleteQuestion(try #require(store.questions.first { $0.id == "R3" }))
        #expect(store.starredQuestionIDs.isEmpty)

        // Default memorization view preference persists in coach-config.json
        #expect(!store.defaultLibraryMemorization)
        try store.setDefaultLibraryMemorization(true)
        #expect(store.defaultLibraryMemorization)
        #expect(f.store().defaultLibraryMemorization)
        try store.setDefaultLibraryMemorization(false)
        #expect(!f.store().defaultLibraryMemorization)
    }

    @Test func editorPreservesThirdFollowupAndDeleteProjectCleansOrphanReferences() throws {
        let f = try BankFixture(); defer { f.remove() }
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        var qs = bank.records("questions")
        // Add a project question with 3 followups, referenced by R1's related_ids and a personal interview
        let p3: InterviewRecord = [
            "id": .string("Q-003"), "section": .string("项目"), "project_id": .string("orderflow"),
            "title": .string("三追问项目题"), "topic": .string("订单状态机"), "answer": .string("完整答案"),
            "seen_in": .strings([]),
            "followups": .array([
                .object(["q": .string("追问1"), "a": .string("答1")]),
                .object(["q": .string("追问2"), "a": .string("答2")]),
                .object(["q": .string("追问3"), "a": .string("答3")])
            ])
        ]
        qs.append(p3)
        if let idx = qs.firstIndex(where: { $0.text("id") == "R1" }) {
            qs[idx]["related_ids"] = .strings(["Q-003"])
        }
        bank["questions"] = .array(qs.map(InterviewValue.object))
        bank["personal_interviews"] = .array([.object([
            "id": .string("PI-1"), "source_name": .string("2026-12-09 某厂 一面"),
            "project_ids": .strings(["orderflow"]),
            "items": .array([.object([
                "raw_question": .string("原题"),
                "followups": .array([
                    .object(["q": .string("现场追问一"), "a": .string("追问一回答")]),
                    .object(["q": .string("现场追问二"), "a": .string("追问二回答")])
                ]),
                "question_id": .string("Q-003")
            ])])
        ])])
        try repo.write(bank, path: "data/bank.json")

        let store = f.store()
        let q3 = try #require(store.questions.first { $0.id == "Q-003" })
        #expect(q3.followups.count == 3)
        var draft = InterviewQuestionDraft(q3)
        draft.followup1 = "追问1-修订"
        try store.updateQuestion(q3, draft: draft)
        let afterEdit = try #require(store.questions.first { $0.id == "Q-003" })
        #expect(afterEdit.followups.count == 3)
        #expect(afterEdit.followups[0].question == "追问1-修订")
        #expect(afterEdit.followups[2].question == "追问3")

        try store.deleteProject(id: "orderflow")
        let updated = try repo.read("data/bank.json")
        #expect(!updated.records("questions").contains { $0.text("id") == "Q-003" })
        let r1 = try #require(updated.records("questions").first { $0.text("id") == "R1" })
        #expect(!r1.strings("related_ids").contains("Q-003"))
        let pi = try #require(updated.records("personal_interviews").first)
        #expect(pi.strings("project_ids").isEmpty)
        #expect(pi.records("items").count == 1)
        #expect(pi.records("items").first?.text("raw_question") == "原题")
        let parsedPI = PersonalInterview(raw: pi)
        #expect(parsedPI.items.first?.followups == [
            PersonalInterviewFollowup(q: "现场追问一", a: "追问一回答"),
            PersonalInterviewFollowup(q: "现场追问二", a: "追问二回答")
        ])
        #expect(pi.records("items").first?.text("question_id").isEmpty == true)
        let exportedDocs = InterviewBankExport.documents(questions: store.questions, projects: [], selected: [], tag: "", personalInterviews: [parsedPI])
        let piDoc = try #require(exportedDocs.values.first { $0.contains("现场追问一") })
        #expect(piDoc.contains("#### 追问 1：现场追问一") && piDoc.contains("追问一回答") && piDoc.contains("#### 追问 2：现场追问二"))
    }

    @Test func exportPrunesOrphanedConflictCopiesAndLegacyGeneratedFoldersWhileKeepingUserNotes() throws {
        let f = try BankFixture(); defer { f.remove() }
        let fm = FileManager.default
        let questions = [BankFixture.question("R1", section: "八股", project: "", topic: "Redis")]
        let documents = InterviewBankExport.documents(questions: questions, projects: [], selected: ["R1"], tag: "")

        // Simulate iCloud "* 2.md" conflict copies (both legacy commitday and way2offer headers) in an old numbered folder.
        let staleDir = f.cloud.appendingPathComponent("04_八股题库/05_八股题库-消息与分布式", isDirectory: true)
        try fm.createDirectory(at: staleDir, withIntermediateDirectories: true)
        try "---\ncommitday: true\nrecord_version: 1\ntype: bank-card\n---\nold card".write(
            to: staleDir.appendingPathComponent("BG-001 2.md"), atomically: true, encoding: .utf8
        )
        try "---\nway2offer: true\nrecord_version: 1\ntype: bank-index\n---\nold index".write(
            to: staleDir.appendingPathComponent("_目录 2.md"), atomically: true, encoding: .utf8
        )
        // Simulate a user-authored note in the same bank tree that must never be deleted.
        let personalNote = f.cloud.appendingPathComponent("04_八股题库/我的个人笔记.md")
        try "个人手写笔记".write(to: personalNote, atomically: true, encoding: .utf8)

        try InterviewBankExport.write(documents, to: f.cloud)

        #expect(!fm.fileExists(atPath: staleDir.path))
        #expect(try String(contentsOf: personalNote, encoding: .utf8) == "个人手写笔记")
    }

    @Test func followupFrequencySortingPersonalFirstAndLosslessEditorPreservation() throws {
        var raw = BankFixture.question("R1", section: "八股", project: "", topic: "Redis").raw
        raw["followups"] = .array([
            .object(["q": .string("零次追问"), "a": .string("答零")]),
            .object(["q": .string("高频追问"), "a": .string("答高"), "seen_in": .strings(["S1", "S2", "S3"])]),
            .object(["q": .string("个人追问"), "a": .string("答个"), "seen_in": .strings(["S4"]), "personal_seen_in": .strings(["S4"])]),
            .object(["q": .string("中频追问"), "a": .string("答中"), "seen_in": .strings(["S5", "S6"])])
        ])
        let q = InterviewQuestion(raw: raw)
        #expect(q.followups.map(\.question) == ["个人追问", "高频追问", "中频追问", "零次追问"])
        #expect(q.followups[0].frequencyLabel == "面经 1 次（含个人 1 次）")
        #expect(q.followups[1].frequencyLabel == "面经 3 次")
        #expect(q.followups[3].frequencyLabel == "")

        var draft = InterviewQuestionDraft(q)
        #expect(draft.followups.map(\.question) == ["零次追问", "高频追问", "个人追问", "中频追问"])
        draft.followups[1].answer = "更新后的答高"
        let updated = try draft.record(from: q, projects: [], catalog: InterviewBankCatalog.topics)
        let savedQ = InterviewQuestion(raw: updated)
        #expect(savedQ.rawFollowups[1].answer == "更新后的答高")
        #expect(savedQ.rawFollowups[1].seenIn == ["S1", "S2", "S3"])
        #expect(savedQ.rawFollowups[2].personalSeenIn == ["S4"])
    }

    @MainActor @Test func moveQuestionClassificationPreservesDetailAndResetsScopedNumbers() throws {
        #expect(InterviewStore.retargetedTopic(from: "Java 并发/ThreadLocal", toBaseTopic: "Java 基础") == "Java 基础/ThreadLocal")
        #expect(InterviewStore.retargetedTopic(from: "Redis/Redis", toBaseTopic: "Redis") == "Redis")
        #expect(InterviewStore.retargetedTopic(from: "MySQL", toBaseTopic: "Redis") == "Redis")

        let f = try BankFixture()
        defer { f.remove() }
        let repo = f.repo
        var bank = try repo.read("data/bank.json")
        var p1 = BankFixture.question("PA-001", section: "项目", project: "p", topic: "核心链路").raw
        p1["interview_rank"] = .number(1)
        p1["display_number"] = .number(1)
        let g1 = BankFixture.question("G1", section: "八股", project: "", topic: "Java并发/线程池").raw
        bank["projects"] = .array([
            .object(["id": .string("p"), "name": .string("项目甲"), "prefix": .string("PA")]),
            .object(["id": .string("p2"), "name": .string("项目乙"), "prefix": .string("PB")])
        ])
        bank["questions"] = .array([.object(p1), .object(g1)])
        try repo.write(bank, path: "data/bank.json")

        let store = f.store()
        #expect(store.error == nil)

        let knowledgeQ = try #require(store.questions.first { $0.id == "G1" })
        try store.moveQuestionClassification(knowledgeQ, toTopic: "Redis")
        let movedKnowledge = try #require(store.questions.first { $0.id == "G1" })
        #expect(movedKnowledge.topic == "Redis/线程池")

        #expect(throws: InterviewError.self) {
            try store.moveQuestionClassification(movedKnowledge, toTopic: "不存在的主题")
        }

        let projectQ = try #require(store.questions.first { $0.id == "PA-001" })
        try store.moveQuestionClassification(projectQ, toProject: "p2")
        let movedProject = try #require(store.questions.first { $0.id == "PA-001" })
        #expect(movedProject.project == "p2")
        #expect(movedProject.raw["interview_rank"] == nil)
        #expect(movedProject.raw["display_number"] == nil)
    }
}
