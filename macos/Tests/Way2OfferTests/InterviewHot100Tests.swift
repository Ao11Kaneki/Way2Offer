import Foundation
import Testing
@testable import Way2Offer

struct InterviewHot100Tests {
    @Test func bundledHot100CatalogHas100ProblemsAcross17Groups() {
        let info = InterviewLibrary.loadHot100CatalogInfo()
        #expect(info.questions.count == 100)
        let groups = Set(info.questions.map { $0.text("hot100_group") }).filter { !$0.isEmpty }
        #expect(groups.count == 17)
        #expect(info.questions.first?.text("leetcode_id") == "1")
        #expect(info.questions.first?.text("slug") == "two-sum")
    }

    @Test func parsesOfficialHot100GraphQLPayload() throws {
        let payload: [String: Any] = [
            "data": [
                "studyPlanV2Detail": [
                    "name": "LeetCode 热题 100",
                    "planSubGroups": [
                        [
                            "slug": "hash",
                            "name": "哈希",
                            "questions": [
                                [
                                    "questionFrontendId": "1",
                                    "titleSlug": "two-sum",
                                    "translatedTitle": "两数之和",
                                    "difficulty": "EASY"
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let parsed = try InterviewLibrary.parseHot100GraphQL(payload)
        let items = parsed.records("questions")
        #expect(items.count == 1)
        #expect(items[0].integer("hot100_rank", 0) == 1)
        #expect(items[0].text("hot100_group") == "哈希")
        #expect(items[0].text("difficulty") == "简单")
        #expect(items[0].text("slug") == "two-sum")
    }

    @Test func coexistsWithCodeTopWithoutDuplicatesAndPreservesSharedNotes() throws {
        var bank: InterviewRecord = [
            "schema_version": .number(2),
            "projects": .array([]),
            "questions": .array([]),
            "memorization_bank_ids": .array([])
        ]

        // 1. Seed CodeTop Top 50 first.
        let ct50 = try InterviewLibrary.applyCodeTopSelection(to: bank, topN: 50)
        bank = ct50.bank
        #expect(bank.records("questions").count == 50)

        // Attach a user solution to LC 1 (present in both CodeTop and Hot 100) if present.
        var qs = bank.records("questions")
        let twoSumIdx = try #require(qs.firstIndex(where: { $0.text("leetcode_id") == "1" }))
        let twoSumID = qs[twoSumIdx].text("id")
        qs[twoSumIdx]["solutions"] = .array([.object(["id": .string("s1"), "name": .string("哈希表"), "language": .string("Swift"), "code": .string("// ok"), "note": .string("")])])
        bank["questions"] = .array(qs.map(InterviewValue.object))

        // 2. Enable Hot 100 alongside CodeTop: shared problems must be linked, never duplicated.
        let hotOn = try InterviewLibrary.applyHot100Selection(to: bank, enabled: true)
        bank = hotOn.bank
        #expect(hotOn.linked > 0)
        #expect(hotOn.added + hotOn.linked == 100)
        let afterBoth = bank.records("questions").map(InterviewQuestion.init(raw:))
        #expect(afterBoth.filter(\.isInHot100).count == 100)
        #expect(afterBoth.filter(\.isInCodeTop).count == 50)
        #expect(afterBoth.filter { $0.leetcodeID == "1" }.count == 1)
        let twoSum = try #require(afterBoth.first(where: { $0.id == twoSumID }))
        #expect(twoSum.solutions.count == 1)
        #expect(twoSum.isInCodeTop && twoSum.isInHot100)

        // 3. Lower CodeTop to 0: shared Hot 100 cards must stay intact (only codetop_rank cleared).
        let ct0 = try InterviewLibrary.applyCodeTopSelection(to: bank, topN: 0)
        bank = ct0.bank
        let afterCT0 = bank.records("questions").map(InterviewQuestion.init(raw:))
        #expect(afterCT0.filter(\.isInHot100).count == 100)
        #expect(afterCT0.filter(\.isInCodeTop).isEmpty)

        // 4. Disable Hot 100: untouched cards removed, but LC 1 with user solution is preserved.
        let hotOff = try InterviewLibrary.applyHot100Selection(to: bank, enabled: false)
        bank = hotOff.bank
        let afterAllOff = bank.records("questions").map(InterviewQuestion.init(raw:))
        #expect(afterAllOff.count == 1)
        #expect(afterAllOff[0].id == twoSumID)
        #expect(afterAllOff[0].solutions.count == 1)
        #expect(hotOff.keptWithNotes == 1)
        #expect(hotOff.removed == 99)
    }
}
