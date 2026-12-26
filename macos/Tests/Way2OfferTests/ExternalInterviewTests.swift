import Foundation
import Testing
@testable import Way2Offer

struct ExternalInterviewTests {
    @Test func loadsRealInterviewsFiltersCompilationsDeduplicatesTitleAndProtectsRawPath() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("way2offer-ext-test-\(UUID().uuidString)", isDirectory: true)
        let recDir = root.appendingPathComponent("面经/导入记录", isDirectory: true)
        let rawDir = root.appendingPathComponent("面经/原文", isDirectory: true)
        try FileManager.default.createDirectory(at: recDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rawDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let rawContent = "timeline: 10.20一面\n1. 自我介绍\n2. HashMap 底层原理\n3. 手撕：最大子数组和"
        try rawContent.write(
            to: rawDir.appendingPathComponent("2026-05-01 腾讯 IEG日常实习一面.md"),
            atomically: true,
            encoding: .utf8
        )

        let v2Record: [String: Any] = [
            "workflow_version": 2,
            "source": [
                "name": "2026-05-01 腾讯 IEG日常实习一面",
                "company": "腾讯",
                "interview_date": "2026-05-01",
                "role": "腾讯IEG日常实习一面",
                "round": "一面",
                "kind": "interview",
                "raw_file": "面经/原文/2026-05-01 腾讯 IEG日常实习一面.md",
            ],
            "question_ids": ["BG-001"],
            "reviews": [["question_id": "BG-001"]],
            "coverage": [
                ["text": "2. HashMap 底层原理", "question_indexes": [0]],
            ],
        ]
        try JSONSerialization.data(withJSONObject: v2Record)
            .write(to: recDir.appendingPathComponent("2026-05-01 腾讯 IEG日常实习一面.json"))

        // Compilations, engineering maintenance docs & personal records must be excluded
        let compilationRecord: [String: Any] = [
            "source": [
                "name": "2026-11-02 HashMap 面试 10 连问",
                "company": "未知",
                "kind": "compilation",
                "raw_file": "面经/原文/x.md",
            ],
            "coverage": [["text": "HashMap", "question_indexes": []]],
        ]
        try JSONSerialization.data(withJSONObject: compilationRecord)
            .write(to: recDir.appendingPathComponent("comp.json"))

        let personalRecord: [String: Any] = [
            "source": ["name": "我的个人面经", "is_personal": true, "raw_file": "面经/原文/p.md"],
            "coverage": [["text": "测试", "question_indexes": []]],
        ]
        try JSONSerialization.data(withJSONObject: personalRecord)
            .write(to: recDir.appendingPathComponent("personal.json"))

        let loaded = ExternalInterviewLoader.loadAll(from: root)
        #expect(loaded.count == 1)
        let iv = try #require(loaded.first)
        #expect(iv.displayTitle == "腾讯 · IEG日常实习一面")
        #expect(iv.subtitle == "2026-05-01")
        #expect(iv.linkedQuestionIDs == ["BG-001"])

        let loadedRaw = ExternalInterviewLoader.loadRawText(for: iv, libraryRoot: root)
        #expect(loadedRaw == rawContent)

        // Path traversal must be rejected
        let evil = ExternalInterview(
            id: "evil", name: "evil", company: "x", role: "", round: "",
            interviewDate: "", rawFile: "../data/bank.json",
            linkedQuestionIDs: [], searchText: ""
        )
        #expect(ExternalInterviewLoader.loadRawText(for: evil, libraryRoot: root).isEmpty)

        // Full raw text exam script & prompt embedding
        let built = iv.buildExamScript(rawText: loadedRaw)
        #expect(built.script.contains("HashMap 底层原理"))
        #expect(built.script.contains("最大子数组和"))

        let prompt = ExternalAIInterviewPrompt.build(
            config: ExternalInterviewConfig(
                companyName: "腾讯",
                role: "后端开发",
                realInterviewTitle: iv.displayTitle,
                realInterviewScript: built.script
            ),
            resume: .embedded(title: "我的简历", text: "Java 后端", truncated: false)
        )
        #expect(prompt.contains("<real_interview_script>"))
        #expect(prompt.contains("真实面经整场实考模式"))
        #expect(prompt.contains("严禁照问对方项目"))
    }

    @Test func redirectsDeprecatedMergedQuestionIDsWithoutDuplicatesOrCycles() throws {
        let questions = [
            InterviewQuestion(raw: ["id": .string("BG-219"), "title": .string("Skill 设计"), "section": .string("八股"), "answer": .string("A")]),
            InterviewQuestion(raw: ["id": .string("BG-374"), "title": .string("旧卡1"), "section": .string("八股"), "answer": .string("B"), "status": .string("deprecated"), "deprecated_reason": .string("2026-12-19：并入 BG-219（合并）")]),
            InterviewQuestion(raw: ["id": .string("BG-500"), "title": .string("链式旧卡"), "section": .string("八股"), "answer": .string("C"), "status": .string("deprecated"), "deprecated_reason": .string("并入 BG-374")]),
            InterviewQuestion(raw: ["id": .string("BG-901"), "title": .string("环1"), "section": .string("八股"), "answer": .string("D"), "status": .string("deprecated"), "deprecated_reason": .string("并入 BG-902")]),
            InterviewQuestion(raw: ["id": .string("BG-902"), "title": .string("环2"), "section": .string("八股"), "answer": .string("E"), "status": .string("deprecated"), "deprecated_reason": .string("并入 BG-901")]),
        ]
        let redirects = ExternalInterviewLoader.deprecatedRedirectMap(from: questions)
        #expect(redirects["BG-374"] == "BG-219")
        #expect(redirects["BG-500"] == "BG-219")
        #expect(redirects["BG-901"] == nil)
        #expect(redirects["BG-902"] == nil)

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("way2offer-ext-redir-\(UUID().uuidString)", isDirectory: true)
        let recDir = root.appendingPathComponent("面经/导入记录", isDirectory: true)
        try FileManager.default.createDirectory(at: recDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let rec: [String: Any] = [
            "source": [
                "name": "2026-06-18 晓多科技 一面",
                "company": "晓多科技",
                "kind": "interview",
                "raw_file": "面经/原文/test.md",
            ],
            "question_ids": ["BG-374", "BG-500", "BG-219"],
            "coverage": [["text": "Skill", "question_indexes": [0, 1]]],
        ]
        try JSONSerialization.data(withJSONObject: rec)
            .write(to: recDir.appendingPathComponent("2026-06-18 晓多科技 一面.json"))

        let loaded = ExternalInterviewLoader.loadAll(from: root, idRedirects: redirects)
        #expect(loaded.first?.linkedQuestionIDs == ["BG-219"])
    }
}
