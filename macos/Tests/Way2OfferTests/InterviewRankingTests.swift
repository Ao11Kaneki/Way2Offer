import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct InterviewRankingTests {
    private func question(_ id: String, project: String = "p", rank: InterviewValue? = nil, seen: Int = 0) -> InterviewQuestion {
        var raw: InterviewRecord = ["id": .string(id), "title": .string(id), "section": .string(project.isEmpty ? "八股" : "项目"),
            "project_id": project.isEmpty ? .null : .string(project), "topic": .string("Redis"), "answer": .string("详细答案"),
            "memorization_answer": .string("1. **总结**：当前机制。"), "key_points": .strings(["机制"]), "boundaries": .strings(["边界"]),
            "seen_in": .strings((0..<seen).map { "来源\($0)" }), "followups": .array([
                .object(["q": .string("问题一"), "a": .string("答案一")]), .object(["q": .string("问题二"), "a": .string("答案二")])])]
        raw["interview_rank"] = rank
        return InterviewQuestion(raw: raw)
    }
    private var projects: [InterviewRecord] { ["p", "other"].map { ["id": .string($0), "name": .string($0)] } }
    private func bank(_ questions: [InterviewQuestion]) -> InterviewRecord {
        ["projects": .array(projects.map(InterviewValue.object)), "questions": .array(questions.map { .object($0.raw) })]
    }

    @Test func frequencyPrecedesNumberWithoutChangingMixedPoolSlotsOrGenericOrder() {
        let rows = [question("unranked", seen: 10), question("second", rank: .number(2), seen: 9),
            question("generic", project: "", seen: 8), question("other-second", project: "other", rank: .number(2), seen: 7),
            question("other-first", project: "other", rank: .number(1), seen: 1), question("first", rank: .number(1))]
        let ranked = InterviewBankCatalog.ranked(rows)
        #expect(ranked.map(\.id) == ["unranked", "second", "generic", "other-second", "other-first", "first"])
        #expect(ranked.map(\.project) == rows.map(\.project))
        #expect(InterviewBankCatalog.ranked(Array(rows.reversed())).map(\.id) == ranked.map(\.id))
        let legacy = [question("b", seen: 2), question("a", seen: 2), question("c", seen: 3)]
        #expect(InterviewBankCatalog.ranked(legacy).map(\.id) == ["c", "a", "b"])
        #expect(rows.first?.seen == 10 && rows.last?.seen == 0)
        #expect(InterviewBankCatalog.ranked([question("a", rank: .number(2)), question("z", rank: .number(1))]).map(\.id) == ["z", "a"])
    }

    @Test func personalSeenPrecedesExternalFrequencyAndFrequencyBreaksTies() {
        func bg(_ id: String, seen: [String], personal: [String] = []) -> InterviewQuestion {
            var raw = question(id, project: "", seen: 0).raw
            raw["seen_in"] = .strings(seen)
            if !personal.isEmpty { raw["personal_seen_in"] = .strings(personal) }
            return InterviewQuestion(raw: raw)
        }
        let high = bg("BG-740", seen: (1...8).map { "外部\($0)" })
        let mid = bg("BG-115", seen: (1...5).map { "外部\($0)" })
        let tiedPlain = bg("BG-347", seen: ["外部1", "外部2"])
        let tiedPersonal = bg("BG-485", seen: ["外部1", "个人1"], personal: ["个人1"])
        let personalOnly = bg("BG-732", seen: [], personal: ["个人1"])
        let zero = bg("BG-733", seen: [])
        let ranked = InterviewBankCatalog.ranked([zero, tiedPlain, personalOnly, tiedPersonal, mid, high])
        #expect(ranked.map(\.id) == ["BG-485", "BG-732", "BG-740", "BG-115", "BG-347", "BG-733"])
    }

    @Test func pendingSourcesAndArchivedSourcesDoNotCountAndNumbersBreakFrequencyTies() throws {
        var first = question("OF-034", rank: .number(9)).raw
        first["display_number"] = .number(1)
        first.removeValue(forKey: "seen_in")
        first["archived_seen_in"] = .strings(["旧面经", "旧面经二"])
        first["frequency_reset_at"] = .string("2026-11-16")
        var second = question("OF-045").raw; second["display_number"] = .number(2)
        let a = InterviewQuestion(raw: first), b = InterviewQuestion(raw: second)
        #expect(a.seen == 0 && b.seen == 0)
        #expect(a.frequencyLabel == "待累计面经" && a.displayID == "OF-001")
        #expect(InterviewBankCatalog.ranked([b, a]).map(\.displayID) == ["OF-001", "OF-002"])
        second["seen_in"] = .strings(["新面经", "新面经"])
        let observed = InterviewQuestion(raw: second)
        #expect(observed.seen == 1 && observed.frequencyLabel == "面经 1 次")
        #expect(InterviewBankCatalog.ranked([a, observed]).map(\.displayID) == ["OF-002", "OF-001"])
        try InterviewLibrary.validate(bank([a, observed]))
        #expect(try JSONDecoder().decode(InterviewRecord.self, from: JSONEncoder().encode(first)) == first)
    }

    @Test func invalidDuplicateAndNonProjectDisplayNumbersAreRejected() throws {
        var first = question("OF-034").raw; first["display_number"] = .number(1)
        var second = question("OF-045").raw; second["display_number"] = .number(1)
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([InterviewQuestion(raw: first), InterviewQuestion(raw: second)])) }
        second["project_id"] = .string("other")
        try InterviewLibrary.validate(bank([InterviewQuestion(raw: first), InterviewQuestion(raw: second)]))
        for value in [InterviewValue.null, .bool(true), .string("1"), .number(0), .number(-1), .number(1.5), .number(.infinity), .number(2147483648)] {
            first["display_number"] = value
            #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([InterviewQuestion(raw: first)])) }
        }
        first["display_number"] = .number(1); first["section"] = .string("八股")
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([InterviewQuestion(raw: first)])) }
        first["section"] = .string("项目"); first["archived_seen_in"] = .number(3)
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([InterviewQuestion(raw: first)])) }
    }

    @Test func invalidAndDuplicateRanksAreRejectedWhileRanksCanRepeatAcrossProjects() throws {
        try InterviewLibrary.validate(bank([question("a", rank: .number(1)), question("b", project: "other", rank: .number(1))]))
        for value in [InterviewValue.null, .bool(true), .string("1"), .number(0), .number(-1), .number(1.5), .number(.infinity), .number(2147483648)] {
            #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([question("a", rank: value)])) }
        }
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([question("a", rank: .number(1)), question("b", rank: .number(1))])) }
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank([question("a", project: "", rank: .number(1))])) }
    }

    @Test func editsAndJSONRoundTripsKeepRanksAndReclassificationClearsOldProjectRank() throws {
        var raw = question("OF-034", rank: .number(1), seen: 3).raw
        raw["display_number"] = .number(1)
        let q = InterviewQuestion(raw: raw)
        let encoded = try JSONEncoder().encode(bank([q]))
        let decoded = try JSONDecoder().decode(InterviewRecord.self, from: encoded)
        #expect(decoded.records("questions").first?["interview_rank"] == .number(1))
        var draft = InterviewQuestionDraft(q); draft.title = "新题干"
        let edited = try draft.record(from: q, projects: projects)
        #expect(edited["interview_rank"] == .number(1))
        #expect(edited["seen_in"] == q.raw["seen_in"])
        #expect(edited["display_number"] == .number(1) && edited["id"] == .string("OF-034"))
        draft.project = "other"
        #expect(try draft.record(from: q, projects: projects)["interview_rank"] == nil)
        #expect(try draft.record(from: q, projects: projects)["display_number"] == nil)
        draft.section = "八股"; draft.topic = "Redis"
        #expect(try draft.record(from: q, projects: projects, catalog: ["缓存": ["Redis"]])["interview_rank"] == nil)
    }

    @Test func everyProjectExportAndSelectedCollectionUseTheSameOrder() throws {
        let rows = [question("unranked", seen: 10), question("second", rank: .number(2), seen: 9), question("first", rank: .number(1))]
        let docs = InterviewBankExport.documents(questions: rows, projects: projects, selected: Set(rows.map(\.id)), tag: "")
        for directory in ["01_总题库", "03_项目题库"] {
            let text = try #require(docs[directory + "/01_项目题库-p/_目录.md"])
            #expect(try #require(text.range(of: "unranked ·")).lowerBound < #require(text.range(of: "second ·")).lowerBound)
            #expect(try #require(text.range(of: "second ·")).lowerBound < #require(text.range(of: "first ·")).lowerBound)
            #expect(text.contains("同次数按编号"))
        }
        let selected = try #require(docs["05_背诵题库/01_项目题库-p.md"])
        #expect(try #require(selected.range(of: "`unranked`")).lowerBound < #require(selected.range(of: "`second`")).lowerBound)
        #expect(selected.contains("面经 10 次"))
    }

    @Test func displayNumberRenamesExportsWhilePlansAndBookmarksKeepQuestionIdentity() throws {
        var raw = question("OF-034").raw; raw["display_number"] = .number(1)
        let q = InterviewQuestion(raw: raw)
        let docs = InterviewBankExport.documents(questions: [q], projects: projects, selected: [q.id], tag: "")
        #expect(docs["03_项目题库/01_项目题库-p/OF-001.md"]?.contains("`OF-001`") == true)
        #expect(docs["03_项目题库/01_项目题库-p/OF-034.md"] == nil)
        #expect(docs["05_背诵题库/01_项目题库-p.md"]?.contains("待累计面经") == true)
        #expect(q.id == "OF-034")
        let engine = InterviewEngine(questions: [q], sessions: [], config: [:])
        let plan = InterviewPlan(id: "fixed", raw: ["items": .strings([q.id])])
        try engine.validate(plan, projects: ["p"], sections: ["项目"])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["DAILYQUOTA_RANKING_FIXTURE"] != nil))
    func approvedLibraryAndFixedPlansFollowTheReviewedOrder() throws {
        let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["DAILYQUOTA_RANKING_FIXTURE"]))
        let repo = InterviewRepository(root: root), raw = try repo.read("data/bank.json")
        try InterviewLibrary.validate(raw)
        let rows = raw.records("questions").map(InterviewQuestion.init(raw:)), expected = try repo.read("expected.json")
        let engine = InterviewEngine(questions: rows, sessions: [], config: [:])
        for (pid, ids) in expected {
            #expect(InterviewBankCatalog.ranked(rows.filter { $0.project == pid }).map(\.id) == ids.list.map(\.text))
        }
        for file in try FileManager.default.contentsOfDirectory(at: repo.url("data/plans"), includingPropertiesForKeys: nil) {
            let plan = InterviewPlan(id: file.lastPathComponent, raw: try repo.read("data/plans/" + file.lastPathComponent))
            try engine.validate(plan, projects: Array(expected.keys), sections: ["项目"])
            var session = InterviewSession(raw: ["session_id": .string("acceptance"), "status": .string("active"), "projects": .strings(Array(expected.keys)), "sections": .strings(["项目"]), "plan": .object(plan.raw), "events": .array([])])
            for id in plan.items {
                #expect(try engine.next(session).id == id)
                var events = session.events
                events.append(InterviewEvent(raw: ["event_id": .string(id), "question_id": .string(id), "disposition": .string("known")]))
                session.events = events
            }
        }
        let docs = InterviewBankExport.documents(questions: rows, projects: raw.records("projects"), selected: Set(raw.strings("memorization_bank_ids")), tag: "")
        try InterviewBankExport.write(docs, to: repo.url("验收导出"))
    }

    @Test func companyCatalogAggregatesRelatedSubsidiariesAndRanksByCompanyFrequency() throws {
        func bg(_ id: String, seenIn: [String], personal: [String] = [], archived: [String] = []) -> InterviewQuestion {
            var raw: InterviewRecord = [
                "id": .string(id), "title": .string(id), "section": .string("八股"),
                "project_id": .null, "topic": .string("Redis"), "answer": .string("答案"),
                "seen_in": .strings(seenIn)
            ]
            if !personal.isEmpty { raw["personal_seen_in"] = .strings(personal) }
            if !archived.isEmpty { raw["archived_seen_in"] = .strings(archived) }
            return InterviewQuestion(raw: raw)
        }
        let algo = InterviewQuestion(raw: ["id": .string("ALG-001"), "title": .string("LRU"), "section": .string("算法"), "topic": .string("链表"), "seen_in": .strings(["2026-04-01 腾讯一面"])])
        let q1 = bg("BG-001", seenIn: ["2026-03-10 腾讯后台一面", "2026-04-02 腾娱一面", "2026-10-20 TME 后端 一面", "2025-03-11 WXG 微信支付团队一面"])
        let q2 = bg("BG-002", seenIn: ["2026-04-01 字节一面", "2026-04-02 字节二面", "2026-04-03 字节三面", "2026-04-05 腾讯云智一面"])
        let q3 = bg("BG-003", seenIn: ["2026-04-01 strategy apartment senior"], archived: ["2026-01-01 腾讯旧面经"])
        let q4 = bg("BG-004", seenIn: ["2026-05-01 一面"], personal: ["2026-05-01 一面"])
        let pi = PersonalInterview(raw: ["id": .string("PI-1"), "source_name": .string("2026-05-01 一面"), "company": .string("腾娱")])
        let all = [algo, q1, q2, q3, q4]

        let tencent = try #require(InterviewCompanyCatalog.query("腾讯公司", questions: all, personalInterviews: [pi]))
        #expect(tencent.resolution.displayName == "腾讯")
        #expect(tencent.resolution.family?.name == "腾讯")
        // q4 has personal Tencent match -> top; then q1 (4 Tencent sources) before q2 (1 Tencent source despite 4 total); algo & q3 excluded.
        #expect(tencent.matches.map(\.question.id) == ["BG-004", "BG-001", "BG-002"])
        #expect(tencent.matches[1].companySeenCount == 4)
        #expect(tencent.uniqueSourceCount == 6)

        // Direct subsidiary query resolves parentFamily for 1-click expansion and does not false-match ASCII substrings.
        let tengyu = try #require(InterviewCompanyCatalog.query("腾娱", questions: all, personalInterviews: [pi]))
        #expect(tengyu.resolution.parentFamily?.name == "腾讯")
        #expect(tengyu.matches.map(\.question.id) == ["BG-004", "BG-001"])

        // Unlisted company free-text query works directly.
        let custom = bg("BG-005", seenIn: ["2026-05-30 法大大Java实习面经"])
        let fadada = try #require(InterviewCompanyCatalog.query("法大大公司", questions: all + [custom]))
        #expect(fadada.matches.map(\.question.id) == ["BG-005"])

        let available = InterviewCompanyCatalog.availableCompanies(questions: all + [custom], personalInterviews: [pi])
        #expect(available.first?.name == "腾讯")
        #expect(available.contains(where: { $0.name == "字节跳动" && $0.questionCount == 1 }))
    }

    @Test func markdownViewParsesFencedCodeBlocksPreservingIndentationAndAngleBrackets() {
        let md = """
        简介段落。

        ```cpp
        class ThreadPool {
        public:
            void submit() {
                std::lock_guard<std::mutex> lock(mutex_);
            }
        };
        ```

        - 要点一
          ```sql
          SELECT * FROM t;
          ```
        """
        let blocks = InterviewMarkdownView.parseBlocks(md)
        let expectedCpp = [
            "class ThreadPool {",
            "public:",
            "    void submit() {",
            "        std::lock_guard<std::mutex> lock(mutex_);",
            "    }",
            "};"
        ].joined(separator: "\n")
        #expect(blocks == [
            .paragraph("简介段落。"),
            .spacer,
            .codeBlock(language: "cpp", code: expectedCpp),
            .spacer,
            .bullet(level: 0, body: "要点一"),
            .codeBlock(language: "sql", code: "SELECT * FROM t;")
        ])
    }
}
