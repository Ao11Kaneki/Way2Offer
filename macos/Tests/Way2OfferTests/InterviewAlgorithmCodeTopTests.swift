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

    @Test func companyCodeTopParsingCachingReuseAndSafePruning() throws {
        let companiesJSON = #"[{"id":1,"name":"字节跳动"},{"id":6,"name":"腾讯"}]"#
        let companies = try InterviewLibrary.parseCodeTopCompanies(Data(companiesJSON.utf8))
        #expect(companies.map(\.name) == ["字节跳动", "腾讯"])

        let bytedance = companies[0]
        let page1: [String: Any] = [
            "count": 874,
            "list": [
                [
                    "value": 704,
                    "leetcode": ["frontend_question_id": "3", "title": "无重复字符的最长子串", "level": 2, "slug_title": "longest-substring-without-repeating-characters", "expand": false]
                ],
                [
                    "value": 307,
                    "leetcode": ["frontend_question_id": "25", "title": "K 个一组翻转链表", "level": 3, "slug_title": "reverse-nodes-in-k-group", "expand": false]
                ],
                [
                    "value": 210,
                    "leetcode": ["frontend_question_id": "199", "title": "二叉树的右视图", "level": 2, "slug_title": "binary-tree-right-side-view", "expand": false]
                ]
            ]
        ]
        let parsed = try InterviewLibrary.parseOfficialCodeTopPages([page1], existingTopics: ["3": "滑动窗口"], company: bytedance)
        #expect(parsed.integer("total_count") == 874)
        #expect(parsed.integer("company_id") == 1)
        #expect(parsed.records("questions")[0].integer("frequency") == 704)
        #expect(parsed.records("questions")[0].text("topic") == "滑动窗口")

        // Verify per-company disk cache round-trip.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Way2Offer-CTCompany-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = InterviewRepository(root: root)
        try repo.write(parsed, path: InterviewLibrary.codetopCompanyCachePath(bytedance.id), create: true)
        let cached = InterviewLibrary.loadCodeTopCompanyCatalogInfo(companyID: bytedance.id, libraryRoot: root)
        #expect(cached.totalCount == 874)
        #expect(cached.questions.count == 3)

        // Start with a bank that already has LC #3 (global CodeTop #1 with a note).
        let sol = InterviewAlgorithmSolution(name: "滑动窗口", note: "O(n)", code: "// code")
        let initial: InterviewRecord = [
            "schema_version": .number(1),
            "projects": .array([]),
            "questions": .array([
                .object([
                    "id": .string("CT-001"),
                    "section": .string("算法"),
                    "project_id": .null,
                    "title": .string("无重复字符的最长子串"),
                    "topic": .string("哈希表"),
                    "algorithm_set": .string("CodeTop"),
                    "codetop_rank": .number(1),
                    "leetcode_id": .string("3"),
                    "difficulty": .string("中等"),
                    "solutions": .array([.object(sol.record)])
                ])
            ]),
            "interviews": .array([])
        ]

        // Import ByteDance Top 3: LC #3 is reused without altering codetop_rank; #25 & #199 are added as CTC-1-*.
        let imported = try InterviewLibrary.applyCodeTopCompanySelection(
            to: initial,
            company: bytedance,
            topN: 3,
            catalog: cached.questions
        )
        #expect(imported.reused == 1)
        #expect(imported.added == 2)
        #expect(imported.removed == 0)
        let qs = imported.bank.records("questions").map(InterviewQuestion.init(raw:))
        #expect(qs.count == 3)
        let lc3 = try #require(qs.first { $0.id == "CT-001" })
        #expect(lc3.codetopRank == 1)
        #expect(lc3.solutions.count == 1)

        // Lookup maps each question to exact ByteDance rank and frequency.
        let ranks = InterviewLibrary.companyRankLookup(catalog: cached.questions, questions: qs)
        #expect(ranks["CT-001"] == .init(rank: 1, frequency: 704))
        let q25 = try #require(qs.first { $0.leetcodeID == "25" })
        let q199 = try #require(qs.first { $0.leetcodeID == "199" })
        #expect(ranks[q25.id] == .init(rank: 2, frequency: 307))
        #expect(ranks[q199.id] == .init(rank: 3, frequency: 210))

        // Annotate #199, then shrink to Top 1: #25 (untouched) is pruned, #199 (with note) & CT-001 are preserved.
        var annotated = imported.bank
        var cards = annotated.records("questions")
        let idx199 = try #require(cards.firstIndex { $0.text("id") == q199.id })
        cards[idx199]["solutions"] = .array([.object(sol.record)])
        annotated["questions"] = .array(cards.map(InterviewValue.object))

        let shrunk = try InterviewLibrary.applyCodeTopCompanySelection(
            to: annotated,
            company: bytedance,
            topN: 1,
            catalog: cached.questions
        )
        #expect(shrunk.removed == 1)
        #expect(shrunk.keptWithNotes == 1)
        let remainingIDs = Set(shrunk.bank.records("questions").map { $0.text("id") })
        #expect(remainingIDs.contains("CT-001"))
        #expect(remainingIDs.contains(q199.id))
        #expect(!remainingIDs.contains(q25.id))
    }
}
