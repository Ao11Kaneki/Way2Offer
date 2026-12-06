import Foundation
import Testing
@testable import Way2Offer

@Suite("InterviewAlgorithmCodeTopTests")
struct InterviewAlgorithmCodeTopTests {
    @Test func algorithmQuestionsNeverAccumulateSeenInAndMigrationStripsLegacyCounts() throws {
        let legacyBank: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([]),
            "questions": .array([
                .object([
                    "id": .string("BG-001"),
                    "section": .string("八股"),
                    "project_id": .null,
                    "title": .string("Redis 持久化"),
                    "topic": .string("Redis"),
                    "answer": .string("详细答案"),
                    "seen_in": .strings(["2026-11-01 字节 一面"])
                ]),
                .object([
                    "id": .string("ALG-001"),
                    "section": .string("算法"),
                    "project_id": .null,
                    "title": .string("反转链表"),
                    "topic": .string("链表"),
                    "method_summary": .string("双指针迭代"),
                    "seen_in": .strings(["2026-11-01 字节 一面", "2026-11-02 腾讯 二面"]),
                    "archived_seen_in": .strings(["2026-10-01 阿里 一面"]),
                    "frequency_reset_at": .string("2026-10-15")
                ])
            ]),
            "interviews": .array([])
        ]

        let rawAlg = InterviewQuestion(raw: legacyBank.records("questions")[1])
        #expect(rawAlg.seen == 0)
        #expect(rawAlg.frequencyLabel.isEmpty)

        let migrated = try InterviewLibrary.migratingAlgorithmBank(from: legacyBank)
        let migratedBG = migrated.records("questions").first { $0.text("id") == "BG-001" }!
        let migratedAlg = migrated.records("questions").first { $0.text("id") == "ALG-001" }!
        #expect(migratedBG.strings("seen_in") == ["2026-11-01 字节 一面"])
        #expect(migratedAlg["seen_in"] == nil)
        #expect(migratedAlg["archived_seen_in"] == nil)
        #expect(migratedAlg["frequency_reset_at"] == nil)
        #expect(migratedAlg["method_summary"] == nil)
    }

    @Test func codeTopSelectionSupportsExpandShrinkPreserveNotesAndRanking() throws {
        let initial: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([]),
            "questions": .array([
                .object([
                    "id": .string("ALG-002"),
                    "section": .string("算法"),
                    "project_id": .null,
                    "title": .string("反转链表"),
                    "topic": .string("链表"),
                    "method_summary": .string("双指针迭代反转")
                ])
            ]),
            "memorization_bank_ids": .strings(["ALG-002"]),
            "interviews": .array([])
        ]

        let catalog = InterviewLibrary.loadCodeTopCatalog()
        #expect(catalog.count >= 500)

        // Import Top 30: existing "反转链表" (CodeTop #3) should be merged in-place without duplication.
        let top30 = try InterviewLibrary.applyCodeTopSelection(to: initial, topN: 30)
        #expect(top30.added == 29)
        #expect(top30.removed == 0)
        #expect(top30.bank.integer("codetop_top_n") == 30)
        let merged = try #require(top30.bank.records("questions").first { $0.text("id") == "ALG-002" })
        #expect(InterviewQuestion(raw: merged).codetopRank == 3)

        // Ranking puts CodeTop #1, #2, #3 in exact order.
        let ranked = InterviewBankCatalog.ranked(top30.bank.records("questions").map(InterviewQuestion.init(raw:)))
        #expect(ranked.prefix(3).compactMap(\.codetopRank) == [1, 2, 3])
        #expect(ranked[2].id == "ALG-002")

        // Add user solution note to rank #25, then shrink to Top 10: #25 must be preserved!
        var withNote = top30.bank
        var cards = withNote.records("questions")
        let idx25 = try #require(cards.firstIndex { InterviewQuestion(raw: $0).codetopRank == 25 })
        let sol1 = InterviewAlgorithmSolution(name: "快慢指针 + 反转", note: "时间 O(n)，空间 O(1)", code: "void reorderList(ListNode head) {}")
        let sol2 = InterviewAlgorithmSolution(name: "线性表双指针", note: "时间 O(n)，空间 O(n)", code: "// array approach")
        cards[idx25]["solutions"] = .array([.object(sol1.record), .object(sol2.record)])
        withNote["questions"] = .array(cards.map(InterviewValue.object))

        let shrunk = try InterviewLibrary.applyCodeTopSelection(to: withNote, topN: 10)
        #expect(shrunk.removed == 19)
        #expect(shrunk.keptWithNotes == 1)
        #expect(shrunk.bank.integer("codetop_top_n") == 10)
        let keptCard = try #require(shrunk.bank.records("questions").first { InterviewQuestion(raw: $0).codetopRank == 25 })
        let keptModel = InterviewQuestion(raw: keptCard)
        #expect(keptModel.solutions.map(\.name) == ["快慢指针 + 反转", "线性表双指针"])
        #expect(keptModel.prepared)

        // Markdown export includes custom method names and code blocks, with no frequency label.
        let md = InterviewDocuments.cards([keptModel], tag: "重点高频")
        #expect(md.contains("CodeTop #25"))
        #expect(md.contains("解法 1 · 快慢指针 + 反转"))
        #expect(md.contains("解法 2 · 线性表双指针"))
        #expect(md.contains("void reorderList(ListNode head) {}"))
        #expect(!md.contains("待累计面经"))
        #expect(!md.contains("面经 "))
    }

    @Test func remoteCodeTopJSONParsesAndCacheOverridesBundledVersion() throws {
        let sample = """
        {
          "generatedAt": "2026-11-30T08:00:00Z",
          "taxonomies": { "tags": [{"id": 1, "name": "Sliding Window"}] },
          "questions": {
            "100": { "displayId": "3", "title": "无重复字符的最长子串", "level": 2, "slug": "longest-substring-without-repeating-characters" }
          },
          "indexes": {
            "overall": [{"questionId": 100, "frequency": 1200}],
            "tags": { "1": [{"questionId": 100}] }
          }
        }
        """
        let parsed = try InterviewLibrary.parseRemoteCodeTopJSON(Data(sample.utf8))
        #expect(parsed.text("updated_at") == "2026-11-30")
        let qs = parsed.records("questions")
        #expect(qs.count == 1)
        #expect(qs[0].text("topic") == "滑动窗口")
        #expect(qs[0].integer("codetop_rank") == 1)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Way2Offer-CTCache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = InterviewRepository(root: root)
        try repo.write(parsed, path: InterviewLibrary.codetopCachePath, create: true)
        let loaded = InterviewLibrary.loadCodeTopCatalogInfo(libraryRoot: root)
        #expect(loaded.updatedAt == "2026-11-30")
        #expect(loaded.questions.count == 1)
    }
}
