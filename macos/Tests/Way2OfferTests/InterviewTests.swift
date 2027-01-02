import AppKit
import Foundation
import Security
import Testing
@testable import Way2Offer

private func question(_ id: String, section: String = "八股", project: String = "", topic: String = "Redis", priority: Bool = false, seen: Int = 0, answer: String = "参考答案") -> InterviewQuestion {
    InterviewQuestion(raw: ["id": .string(id), "title": .string("题目 " + id), "section": .string(section), "project_id": .string(project), "topic": .string(topic), "answer": .string(answer), "key_points": .strings(["步骤", "边界"]), "boundaries": .strings(["以项目实现为准"]), "priority": .string(priority ? "重点高频" : ""), "seen_in": .strings((0..<seen).map { "来源\($0)" })])
}
private func event(_ id: String, q: String, date: String, score: Int? = nil, skipped: Bool = false) -> InterviewEvent {
    var raw: InterviewRecord = ["event_id": .string(id), "question_id": .string(q), "title": .string("题 " + q), "section": .string("八股"), "asked_at": .string(date), "disposition": .string(skipped ? "skipped" : "answered"), "answer_text": .string(skipped ? "" : "  原话\n保留空格  ")]
    if let score { raw["score"] = .number(Double(score)) }
    return InterviewEvent(raw: raw)
}
private func session(_ id: String = "s", events: [InterviewEvent] = [], plan: InterviewPlan? = nil, mode: String = "cover", projects: [String] = ["p1", "p2"], sections: [String] = ["项目", "八股"]) -> InterviewSession {
    var raw: InterviewRecord = ["session_id": .string(id), "status": .string("active"), "created_at": .string("2026-11-01T10:00:00+08:00"), "role": .string("后端工程师"), "project_ids": .strings(projects), "sections": .strings(sections), "mode": .string(mode), "events": .array(events.map { .object($0.raw) }), "agent_extension": .object(["retain": .bool(true)])]
    if let plan { raw["plan"] = .object(plan.raw) }
    return InterviewSession(raw: raw)
}
private struct InterviewFixture {
    let root: URL
    let repo: InterviewRepository
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("DailyQuotaInterview-" + UUID().uuidString)
        repo = InterviewRepository(root: root)
        let qs = [question("P1", section: "项目", project: "p1"), question("P2", section: "项目", project: "p2"), question("BG1", priority: true), question("BG2", topic: "MySQL")]
        try repo.write(["projects": .array([.object(["id": .string("p1"), "name": .string("项目一")]), .object(["id": .string("p2"), "name": .string("项目二")])]), "questions": .array(qs.map { .object($0.raw) })], path: "data/bank.json", create: true)
        try repo.write(["questions_per_session": .number(20), "pass_score": .number(60)], path: "data/coach-config.json", create: true)
    }
    func remove() { try? FileManager.default.removeItem(at: root) }
}

struct InterviewTopicTests {
    @Test(arguments: [
        ("Java并发/ThreadLocal", "Java"),
        ("Spring/事务", "Java"),
        ("Go并发/Channel", "Go"),
        ("Python并发/GIL", "Python"),
        ("数据结构与算法/DAG调度", "计算机基础"),
        ("计算机网络/TCP", "计算机基础"),
        ("操作系统/虚拟内存", "计算机基础"),
        ("RocketMQ/事务消息", "消息队列"),
        ("大模型原理/Transformer", "AI与大模型"),
        ("Agent框架与MCP/工具调用", "AI与大模型"),
        ("Redis/缓存穿透", "数据库与缓存"),
        ("MySQL/索引", "数据库与缓存"),
        ("Elasticsearch/倒排索引", "数据库与缓存"),
        ("分布式理论/事务", "分布式与微服务"),
        ("业务场景/短链接", "场景题"),
        ("  rEdIs/缓存  ", "数据库与缓存"),
        ("Spring事务", "Java"),
        ("诊断助手与工具边界", "其他"),
        ("并发", "其他"),
        ("", "其他")
    ])
    func groupsByPrimarySubject(topic: String, family: String) {
        #expect(InterviewDocuments.topicFamily(topic) == family)
    }

    @Test func shippedTopicCatalogMatchesLibraryAndExportGrouping() throws {
        let url = try #require(InterviewLibrary.templatesURL).appendingPathComponent("topics.json")
        let catalog = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: url))
        #expect(catalog.count == 11)
        #expect(InterviewDocuments.topicFamily("业务场景/方案取舍") == "场景题")
        #expect(InterviewDocuments.topicSubcategory("计算机网络/TCP", catalog: catalog) == "计算机网络")
        #expect(InterviewDocuments.topicSubcategory("RocketMQ/事务消息", catalog: catalog) == "RocketMQ")
        for (family, topics) in catalog {
            #expect(InterviewDocuments.topicFamily(family) == family)
            for topic in topics {
                #expect(InterviewDocuments.topicFamily(topic) == family)
                #expect(InterviewDocuments.topicFamily(topic + "/工具与任务") == family)
                #expect(InterviewDocuments.topicSubcategory(topic + "/细分", catalog: catalog) == topic)
            }
        }
    }
}

struct InterviewEngineTests {
    @Test func dailyPlanRotatesProjectsAndTopics() throws {
        let qs = (1...10).map { question("P\($0)", section: "项目", project: "p1") } + (1...10).map { question("N\($0)", section: "项目", project: "p2") } + (1...20).map { question("H\($0)", topic: $0 % 2 == 0 ? "Redis" : "Java", priority: true) } + [question("K1", topic: "Kafka")]
        let engine = InterviewEngine(questions: qs, sessions: [], config: [:])
        let plan = engine.makePlan(role: "后端", projects: ["p1", "p2"], sections: ["项目", "八股"], total: 20, reviews: 4)
        #expect(plan.items.count == 20)
        #expect(plan.items.filter { $0.hasPrefix("P") }.count == 5)
        #expect(plan.items.filter { $0.hasPrefix("N") }.count == 5)
        #expect(plan.items.contains("K1"))
        #expect(Array(plan.items.filter { $0.hasPrefix("P") || $0.hasPrefix("N") }.prefix(4)) == ["P1", "N1", "P2", "N2"])
        try engine.validate(plan, projects: ["p1", "p2"], sections: ["项目", "八股"])
    }
    @Test func projectOnlyPlanFillsTargetAcrossProjects() {
        let qs = (1...5).flatMap { i in
            [question("P\(i)", section: "项目", project: "p1"), question("N\(i)", section: "项目", project: "p2")]
        }
        let engine = InterviewEngine(questions: qs, sessions: [], config: [:])
        let plan = engine.makePlan(role: "后端", projects: ["p1", "p2"], sections: ["项目"], total: 10, reviews: 0)
        #expect(plan.items == qs.map(\.id))
    }
    @Test(arguments: [0, 3, 8, 12])
    func dailyDefaultsUseEightEightEightAndFillMissingReviews(dueCount: Int) throws {
        let qs = (1...20).map { question("P\($0)", section: "项目", project: "p1") }
            + (1...20).map { question("H\($0)", priority: true) }
            + (1...12).map { question("R\($0)") }
            + [question("LOW")]
        let records = (0..<dueCount).map { event("Q\($0)", q: "R\($0 + 1)", date: "2026-10-01T00:00:00+08:00", score: 50) }
        let engine = InterviewEngine(questions: qs, sessions: [session(events: records)], config: [:])
        let date = try #require(InterviewClock.parse("2026-11-03T12:00:00+08:00"))
        let plan = engine.makePlan(role: "后端", projects: ["p1"], sections: ["项目", "八股"], date: date)
        let reviewCount = min(dueCount, 8)
        let projectCount = Int((Double(24 - reviewCount) * 0.5).rounded(.toNearestOrEven))
        #expect(plan.items.count == 24)
        #expect(Set(plan.items).count == 24)
        #expect(plan.reviews.count == reviewCount)
        #expect(plan.items.filter { $0.hasPrefix("P") }.count == projectCount)
        #expect(plan.items.filter { $0.hasPrefix("H") }.count == 24 - reviewCount - projectCount)
        #expect(!plan.items.contains("LOW"))
        try engine.validate(plan, projects: ["p1"], sections: ["项目", "八股"])
    }
    @Test func dueReviewsUseShanghaiDaysAndIgnoreSkippedAnswers() throws {
        let qs = [question("weak"), question("good"), question("skip")]
        let s = session(events: [event("Q001", q: "weak", date: "2026-11-01T23:50:00+08:00", score: 55), event("Q002", q: "good", date: "2026-11-01T01:00:00+08:00", score: 85), event("Q003", q: "skip", date: "2026-11-01T01:00:00+08:00", skipped: true)])
        let e = InterviewEngine(questions: qs, sessions: [s], config: [:])
        let today = try #require(InterviewClock.parse("2026-11-01T16:05:00Z")) // Nov 2 in Shanghai.
        #expect(e.due(on: today).map(\.id) == ["weak"])
        #expect(e.history["skip"]?.records.isEmpty == true)
        #expect(InterviewEngine.interval(e.history["good"]!.records) == 3)
    }
    @Test func reviewSelectionHonoursProjectAndSectionFilters() throws {
        let qs = [question("P1", section: "项目", project: "p1"), question("P2", section: "项目", project: "p2"), question("BG1")]
        let old = session(events: [event("Q1", q: "P1", date: "2026-10-01T00:00:00+08:00", score: 50), event("Q2", q: "P2", date: "2026-10-01T00:00:00+08:00", score: 50)])
        let engine = InterviewEngine(questions: qs, sessions: [old], config: [:])
        let plan = engine.makePlan(role: "后端", projects: ["p1"], sections: ["项目", "八股"], reviews: 20, newCount: 1)
        #expect(plan.reviews == ["P1"])
        #expect(!plan.items.contains("P2"))
    }
    @Test func familiarityExtendsReviewIntervalsAndUnknownResetsThem() throws {
        let day = try #require(InterviewClock.parse("2026-11-01T12:00:00+08:00"))
        var events: [InterviewEvent] = []
        for (index, state) in ["known", "known", "unknown", "known"].enumerated() {
            let date = try #require(InterviewClock.calendar.date(byAdding: .day, value: index, to: day))
            var e = event("Q\(index)", q: "A", date: InterviewClock.timestamp(date))
            e.raw["disposition"] = .string(state)
            if state == "unknown" { e.raw["score"] = .number(0) }
            events.append(e)
            let engine = InterviewEngine(questions: [question("A")], sessions: [session(events: events)], config: [:])
            #expect(InterviewEngine.interval(engine.history["A"]!.records) == [3, 7, 1, 3][index])
        }
        var answered = event("Q4", q: "B", date: InterviewClock.timestamp(day))
        answered.raw["answer_text"] = .string("正常回答")
        let mixed = session(events: events + [answered])
        #expect(InterviewAIClient.gradingPayload(session: mixed, questions: []).map { $0.object.text("event_id") } == ["Q4"])
        var graded = mixed; var gradedEvents = mixed.events
        gradedEvents[4].raw["score"] = .number(80); graded.events = gradedEvents
        #expect(graded.average == 40) // Familiarity adds no score; inability counts as zero.
    }
    @Test func fixedPlanStopsAndExplicitExtraCanContinue() throws {
        let qs = [question("BG1"), question("BG2")]
        let plan = InterviewPlan(id: "p", raw: ["title": .string("固定卷"), "items": .strings(["BG1"]), "reviews": .strings(["BG1"])])
        let s = session(events: [event("Q1", q: "BG1", date: InterviewClock.timestamp())], plan: plan, sections: ["八股"])
        let engine = InterviewEngine(questions: qs, sessions: [s], config: ["questions_per_session": .number(1)])
        #expect(throws: InterviewError.self) { try engine.next(s) }
        #expect(try engine.next(s, extra: true).id == "BG2")
        #expect(s.plan?.reviews == ["BG1"])
    }
    @Test func selectionAvoidsPreviousSessionAndPrioritizesUnpracticedAndStarred() throws {
        let qs = [question("A", priority: true, seen: 1), question("B", seen: 8), question("C", seen: 4), question("blank", seen: 100, answer: "")]
        let old = session("old", events: [event("Q1", q: "A", date: InterviewClock.timestamp(), score: 80)], sections: ["八股"])
        let fresh = session("new", mode: "daily", sections: ["八股"])
        let engine = InterviewEngine(questions: qs, sessions: [old], config: [:])
        #expect(try engine.next(fresh).id == "B")
        #expect(try InterviewEngine(questions: qs, sessions: [], config: [:]).next(fresh).id == "A")
    }
    @Test func rejectsDuplicateWrongScopeAndUnpreparedPlans() {
        let e = InterviewEngine(questions: [question("A"), question("B", answer: "")], sessions: [], config: [:])
        for ids in [["A", "A"], ["B"], ["missing"], []] {
            let p = InterviewPlan(id: "p", raw: ["items": .strings(ids)])
            #expect(throws: InterviewError.self) { try e.validate(p, projects: [], sections: ["八股"]) }
        }
    }
}

@MainActor
struct InterviewWorkflowTests {
    @Test func sharedSessionPreservesUnknownFieldsAndRejectsAgentConflict() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let original = session()
        try fixture.repo.write(original.raw, path: "练习记录/sessions/s.json", create: true)
        let app = InterviewRepository(root: fixture.root); var raw = try app.read("练习记录/sessions/s.json")
        raw["role"] = .string("新岗位")
        try app.write(raw, path: "练习记录/sessions/s.json")
        #expect(try fixture.repo.read("练习记录/sessions/s.json")["agent_extension"] == original.raw["agent_extension"])
        var agent = try fixture.repo.read("练习记录/sessions/s.json"); agent["agent_extra"] = .bool(true)
        try fixture.repo.write(agent, path: "练习记录/sessions/s.json")
        #expect(throws: InterviewError.self) { try app.write(raw, path: "练习记录/sessions/s.json") }
        #expect(try fixture.repo.read("练习记录/sessions/s.json")["agent_extra"] == .bool(true))
    }
    @Test func answeringResumeSelfAssessmentFinishAndExportsUseSharedFormat() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewTest-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        #expect(store.questions.count == 4)
        let plan = InterviewPlan(id: "test", raw: ["title": .string("两题卷"), "items": .strings(["BG1", "BG2"]), "reviews": .strings(["BG2"])])
        try store.start(role: "测试", projects: ["p1"], sections: ["八股"], mode: "cover", plan: plan)
        let id = try #require(store.current?.id)
        let rawAnswer = "  我先说结论。\n然后说明边界。  "
        try store.answer(rawAnswer)
        #expect(store.current?.events.first?.answer == rawAnswer)
        #expect(throws: InterviewError.self) { try store.answer("不能覆盖") }
        try store.next()
        let resumed = InterviewStore(preferences: prefs)
        #expect(resumed.current?.id == id)
        #expect(resumed.current?.pending?.questionID == "BG2")
        #expect(resumed.current?.plan?.reviews == ["BG2"])
        #expect(throws: InterviewError.self) { try resumed.finish() }
        try resumed.assess(.unknown)
        #expect(throws: InterviewError.self) { try resumed.finish() }
        try resumed.finish(allowUngraded: true)
        #expect(resumed.current?.active == false)
        let saved = try fixture.repo.read("练习记录/sessions/\(id).json")
        #expect(saved.text("status") == "finished")
        #expect(saved.records("events")[1].text("disposition") == "unknown")
        #expect(FileManager.default.fileExists(atPath: fixture.repo.url(saved.text("report")).path))
        #expect(!FileManager.default.fileExists(atPath: fixture.repo.url("data/bank.json.bak").path))
    }
    @Test func projectReviewStartsWithoutRegisteredExperience() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: "InterviewReview-" + UUID().uuidString)!)
        store.connect(fixture.root, remember: false)
        let plan = InterviewPlan(id: "review", raw: ["items": .strings(["P1"]), "reviews": .strings(["P1"])])
        #expect(throws: InterviewError.self) {
            try store.start(role: "后端", projects: ["p2"], sections: InterviewBankCatalog.sections, mode: "plan", plan: plan)
        }
        try store.start(role: "后端", projects: ["p1"], sections: InterviewBankCatalog.sections, mode: "plan", plan: plan)
        #expect(store.current?.pending?.questionID == "P1")
    }
    @Test func selfAssessmentsPersistScheduleAndFinishWithoutAI() async throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewAssessment-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        let plan = InterviewPlan(id: "p", raw: ["items": .strings(["BG1", "BG2"])])
        try store.start(role: "测试", projects: [], sections: ["八股"], mode: "cover", plan: plan)
        let id = try #require(store.current?.id)
        store.saveDraft("草稿", session: id, event: "Q001")
        try store.assess(.known)
        #expect(store.current?.average == nil)
        #expect(store.engine.history["BG1"]?.average == nil)
        #expect(store.draft(session: id, event: "Q001").isEmpty)
        #expect(throws: InterviewError.self) { try store.assess(.unknown) }
        try store.next()
        let resumed = InterviewStore(preferences: prefs)
        try resumed.assess(.unknown)
        let s = try #require(resumed.current)
        #expect(s.events.map(\.disposition) == ["known", "unknown"])
        #expect(s.events.map(\.score) == [nil, 0])
        #expect(s.average == 0)
        #expect(InterviewAIClient.gradingPayload(session: s, questions: resumed.questions).isEmpty)
        let assessed = try #require(InterviewClock.parse(s.events[0].raw.text("assessed_at")))
        let tomorrow = try #require(InterviewClock.calendar.date(byAdding: .day, value: 1, to: assessed))
        let thirdDay = try #require(InterviewClock.calendar.date(byAdding: .day, value: 3, to: assessed))
        #expect(resumed.engine.due(on: tomorrow).map(\.id) == ["BG2"])
        #expect(Set(resumed.engine.due(on: thirdDay).map(\.id)) == ["BG1", "BG2"])
        let nextPlan = resumed.engine.makePlan(role: "测试", projects: [], sections: ["八股"], date: assessed)
        #expect(nextPlan.items.isEmpty) // Neither assessment is a new question again.
        await resumed.gradeAndFinish() // No configured API is required for self-assessments.
        #expect(resumed.error == nil)
        let finished = try #require(resumed.current)
        #expect(!finished.active)
        let report = try String(contentsOf: fixture.repo.url(finished.raw.text("report")), encoding: .utf8)
        #expect(report.contains("### 题目 BG1"))
        #expect(!report.contains("自评熟练，不计入均分"))
        #expect(report.components(separatedBy: "**回答原话**").count - 1 == 1)
        #expect(report.contains("不会（自评）；分数：0"))
        #expect(report.contains("及格：0/1"))
        let daily = InterviewDocuments.memorizeDoc(session: finished, questions: resumed.questions, tag: resumed.tag)
        #expect(daily.contains("完整面试 ·")); #expect(daily.contains("题目 BG1"))
        let snapshot = InterviewWidgetSnapshotFactory.make(sessions: [finished], questions: resumed.questions, dueReviews: 0)
        #expect(snapshot.averageScore == 0); #expect(snapshot.scoredAnswers == 1)
    }
    @Test func failedReloadDoesNotAdvanceRevisionsOrAllowStaleOverwrite() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        try fixture.repo.write(session().raw, path: "练习记录/sessions/s.json", create: true)
        let prefs = UserDefaults(suiteName: "InterviewTest-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        var changed = try fixture.repo.read("练习记录/sessions/s.json"); changed["role"] = .string("Agent改过的岗位")
        try fixture.repo.write(changed, path: "练习记录/sessions/s.json")
        try fixture.repo.writeText("broken", to: fixture.repo.url("data/plans/broken.json"))
        #expect(throws: (any Error).self) { try store.reload() }
        #expect(throws: InterviewError.self) { try store.addFollowup("追问") }
        #expect(try fixture.repo.read("练习记录/sessions/s.json").text("role") == "Agent改过的岗位")
    }
    @Test func memorizationNeverLeaksUnaskedQuestionsFromFinishedPlan() {
        let qs = [question("A"), question("B")]
        let p = InterviewPlan(id: "p", raw: ["items": .strings(["A", "B"])])
        var s = session(events: [event("Q1", q: "A", date: InterviewClock.timestamp())], plan: p)
        let active = InterviewDocuments.memorize(session: s, questions: qs, tag: "重点高频")
        #expect(!active.contains("<details>"))
        s.raw["status"] = .string("finished")
        let finished = InterviewDocuments.memorize(session: s, questions: qs, tag: "重点高频")
        #expect(finished.contains("题目 A")); #expect(!finished.contains("题目 B"))
    }
    @Test func exportBlockedForPendingBankAndDailyReviewsHaveLightStandard() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewTest-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        try fixture.repo.write(["reason": .string("待补答案")], path: "data/.export-pending.json", create: true)
        #expect(throws: InterviewError.self) { try store.exportBank() }
        let p = InterviewPlan(id: "p", raw: ["title": .string("每日卷"), "items": .strings(["BG1", "BG2"]), "reviews": .strings(["BG2"])])
        let text = InterviewDocuments.memorize(plan: p, questions: store.questions, tag: store.tag)
        #expect(text.contains("## 新练")); #expect(text.contains("## 复述")); #expect(text.contains("一句结论、一个关键名词、一个边界"))
    }
}

// Exercise real request/response parsing without a network service or real key.
private final class InterviewStubProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var requestData = request.httpBody
        if requestData == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = Data(); var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let count = stream.read(&buffer, maxLength: buffer.count); if count <= 0 { break }; bytes.append(buffer, count: count) }
            requestData = bytes
        }
        let body = requestData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let validRequest = request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key" && body?["model"] as? String == "fixture" && body?["stream"] as? Bool == false && (body?["messages"] as? [[String: String]])?.map { $0["role"] ?? "" } == ["system", "user"]
        let failure = request.url?.path.contains("failure") == true || !validRequest
        let content = "```json\n{\"grades\":[{\"event_id\":\"Q1\",\"score\":85,\"feedback\":\"骨架正确\",\"missed\":[],\"improved\":\"先说结论，再补充关键名词和边界。\"}],\"summary\":\"巩固边界\"}\n```"
        let bytes = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
        let response = HTTPURLResponse(url: request.url!, statusCode: failure ? 503 : 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: bytes); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
struct InterviewAITests {
    private func client(path: String = "chat/completions") -> InterviewAIClient {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [InterviewStubProtocol.self]
        return InterviewAIClient(settings: InterviewAISettings(endpoint: "https://model.example/" + path, model: "fixture"), key: "test-key", transport: URLSession(configuration: config))
    }
    @Test func gradeParsesFencedJSONAndRequiresEveryAnsweredEvent() async throws {
        let e = event("Q1", q: "BG1", date: InterviewClock.timestamp())
        let packet = try await client().grade(session: session(events: [e]), questions: [question("BG1")])
        #expect(packet.grades[0].score == 85)
        #expect(throws: InterviewError.self) { try packet.validate(expected: ["Q1", "Q2"]) }
        let duplicates = InterviewGradePacket(grades: [packet.grades[0], packet.grades[0]], summary: nil)
        #expect(throws: InterviewError.self) { try duplicates.validate(expected: ["Q1"]) }
    }
    @Test func rejectsInvalidScoreAndHTTPFailure() async throws {
        let g = InterviewGrade(event_id: "Q1", score: 101, feedback: "x", missed: [], improved: "x")
        #expect(throws: InterviewError.self) { try InterviewGradePacket(grades: [g], summary: nil).validate(expected: ["Q1"]) }
        await #expect(throws: InterviewError.self) { try await client(path: "failure").request(system: "x", payload: "x") }
    }
    @Test func insecureRemoteEndpointIsRejectedBeforeSendingAnswers() async {
        let c = InterviewAIClient(settings: InterviewAISettings(endpoint: "http://remote.example/v1/chat/completions", model: "fixture"), key: "")
        await #expect(throws: InterviewError.self) { try await c.request(system: "x", payload: "private answer") }
    }
    @Test func gradingUsesFrozenReferencesAndVersionedPolicy() async throws {
        var e = event("Q1", q: "BG1", date: InterviewClock.timestamp())
        e.raw["reference_snapshot"] = .object(question("BG1", answer: "提问时的答案").raw)
        let payload = InterviewAIClient.gradingPayload(session: session(events: [e]), questions: [question("BG1", answer: "后来改过的答案")])
        let record = try #require(payload.first?.object)
        #expect(record["reference"]?.object.text("answer") == "提问时的答案")
        #expect(InterviewAIClient.gradingPrompt.contains(InterviewAIClient.rubricVersion))
        #expect(InterviewAIClient.gradingPrompt.contains("未实际问到的追问不作为必答内容"))
        #expect(try await client().grade(session: session(events: [e]), questions: []).grades.count == 1)
    }
}

@MainActor
struct InterviewRealFixtureTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DAILYQUOTA_INTERVIEW_TEST_FIXTURE"] != nil))
    func realBankMatchesPythonPlansAndExportsWithoutChangingBank() throws {
        let root = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["DAILYQUOTA_INTERVIEW_TEST_FIXTURE"]))
        let repo = InterviewRepository(root: root)
        let originalBank = try Data(contentsOf: repo.url("data/bank.json"))
        let prefs = UserDefaults(suiteName: "InterviewReal-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(root)
        #expect(store.error == nil); #expect(store.questions.count == 623); #expect(store.sessions.count == 4)
        let expected = try repo.read("expected-plans.json")
        let date = try #require(InterviewClock.parse("2026-11-02T12:00:00+08:00"))
        let projects = store.projects.map { $0.text("id") }
        let daily = store.engine.makePlan(role: store.role, projects: projects, sections: ["项目", "八股"], date: date, total: 20, reviews: 4)
        #expect(daily.items == expected["daily"]?.object.strings("items"))
        let sprint = store.engine.makePlan(role: store.role, projects: projects, sections: ["项目", "八股"], date: date, reviews: 22, newCount: 11, ratio: 0.6)
        #expect(sprint.items == expected["sprint"]?.object.strings("items"))
        let bankBeforeExport = try Data(contentsOf: repo.url("data/bank.json"))
        try store.exportBank()
        #expect(try Data(contentsOf: repo.url("data/bank.json")) == bankBeforeExport)
        let exports = try InterviewBankExport.paths(in: repo.url("练习记录"))
        #expect(!exports.contains { $0.contains("高频八股") })
        for q in store.questions {
            #expect(try exports.filter { $0.hasPrefix("01_总题库/") && !$0.hasSuffix("/_目录.md") }.contains { path in
                try String(contentsOf: repo.url("练习记录/" + path), encoding: .utf8).contains("`\(q.id)`")
            })
        }
        try store.exportPlan(daily)
        let old = try #require(store.sessions.first(where: { !$0.active }))
        try store.exportReport(old)
        try store.exportMemorize(session: old)
        let active = try #require(store.sessions.first(where: { $0.active }))
        #expect(active.plan?.items.isEmpty == false)
        #expect(try Data(contentsOf: repo.url("data/bank.json")) == originalBank)
    }
}

struct InterviewLibraryMigrationTests {
    @Test func migrationCopiesMaterialsResolvesPathsAndNeverOverwritesUpdates() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let destination = fixture.root.appendingPathComponent("../Migrated-" + UUID().uuidString).standardizedFileURL
        let docs = fixture.root.appendingPathComponent("../Docs-" + UUID().uuidString).standardizedFileURL
        defer { try? FileManager.default.removeItem(at: destination); try? FileManager.default.removeItem(at: docs) }
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try Data("源码学习资料".utf8).write(to: docs.appendingPathComponent("说明.md"))
        var bank = try fixture.repo.read("data/bank.json")
        var projects = bank.records("projects")
        projects[0]["source_root"] = .string("../business-source")
        projects[0]["docs_root"] = .string(docs.path)
        bank["projects"] = .array(projects.map { .object($0) })
        try fixture.repo.write(bank, path: "data/bank.json")
        try fixture.repo.writeText("旧提示词", to: fixture.repo.url("AGENT.md"))
        try fixture.repo.writeText("原始面经", to: fixture.repo.url("面经/原文/一面.md"))
        let original = try Data(contentsOf: fixture.repo.url("data/bank.json"))
        try InterviewLibrary.prepare(at: destination, importing: fixture.root)
        let migrated = InterviewRepository(root: destination)
        let copiedBank = try migrated.read("data/bank.json")
        #expect(copiedBank.records("questions").count == 4)
        #expect(copiedBank.records("projects")[0].text("source_root") == fixture.root.appendingPathComponent("../business-source").standardizedFileURL.path)
        #expect(try String(contentsOf: migrated.url("项目/项目一/学习文档/说明.md"), encoding: .utf8) == "源码学习资料")
        #expect(try String(contentsOf: migrated.url("legacy/迁移前提示词/AGENT.md"), encoding: .utf8) == "旧提示词")
        #expect(FileManager.default.fileExists(atPath: migrated.url(".cursor/rules/interview.mdc").path))
        #expect(FileManager.default.fileExists(atPath: migrated.url(".github/copilot-instructions.md").path))
        #expect(FileManager.default.fileExists(atPath: migrated.url(".agents/skills/way2offer-import/SKILL.md").path))
        #expect(FileManager.default.fileExists(atPath: migrated.url(".agents/skills/way2offer-import/agents/openai.yaml").path))
        #expect(InterviewLibraryDocument.list(in: destination).contains { $0.path == "面经/原文/一面.md" })
        var edited = copiedBank; edited["agent_version"] = .number(2)
        try migrated.write(edited, path: "data/bank.json")
        try InterviewLibrary.prepare(at: destination, importing: fixture.root)
        #expect(try migrated.read("data/bank.json")["agent_version"] == .number(2))
        #expect(try Data(contentsOf: fixture.repo.url("data/bank.json")) == original)
    }
    @Test func unavailableMigrationSourceDoesNotCreateAnEmptyLibrary() throws {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(throws: InterviewError.self) { try InterviewLibrary.prepare(at: target, importing: target.appendingPathComponent("missing")) }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }
}

@MainActor
struct InterviewLibraryRefreshTests {
    @Test func externalQuestionsRefreshAtRuntimeAndInvalidUpdatePreservesLoadedBank() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewRefresh-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        var bank = try fixture.repo.read("data/bank.json")
        bank["questions"] = .array(bank.records("questions").map { .object($0) } + [.object(question("BG3").raw)])
        try fixture.repo.write(bank, path: "data/bank.json")
        try store.reload()
        #expect(store.questions.contains { $0.id == "BG3" })
        try fixture.repo.write(["questions": .array([])], path: "data/bank.json")
        #expect(throws: InterviewError.self) { try store.reload() }
        #expect(store.questions.count == 5)
    }
    @Test func outputFolderPersistsAndConcurrentAgentSettingsAreProtected() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewOutput-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        let output = fixture.root.appendingPathComponent("Obsidian")
        try store.saveOutputFolder(output)
        #expect(try fixture.repo.read("data/coach-config.json").text("memorize_dir") == output.path)
        #expect(store.outputFolder?.path == output.path)
        var config = try fixture.repo.read("data/coach-config.json"); config["agent_extension"] = .bool(true)
        try fixture.repo.write(config, path: "data/coach-config.json")
        #expect(throws: InterviewError.self) { try store.saveOutputFolder(nil) }
        #expect(try fixture.repo.read("data/coach-config.json")["agent_extension"] == .bool(true))
        try store.reload(); try store.saveOutputFolder(nil)
        #expect(try fixture.repo.read("data/coach-config.json")["agent_extension"] == .bool(true))
    }
}

struct InterviewDailyMemorizeTests {
    @Test func studyDocumentsShowBriefLatestFeedbackAndLeaveFamiliarCardsPlain() {
        let qs = [question("A"), question("B"), question("C"), question("D")]
        var a = event("Q1", q: "A", date: "2026-11-02T03:00:00+08:00", score: 65)
        a.raw["missed"] = .strings(["缺少原子性说明", "未说明过期边界", "不应全部输出"])
        var known = event("Q2", q: "B", date: "2026-11-02T03:00:00+08:00")
        known.raw["disposition"] = .string("known"); known.raw["answer_text"] = .string("")
        var unknown = event("Q3", q: "C", date: "2026-11-02T03:00:00+08:00", score: 0)
        unknown.raw["disposition"] = .string("unknown"); unknown.raw["answer_text"] = .string("")
        let ungraded = event("Q4", q: "D", date: "2026-11-02T03:00:00+08:00")
        var first = session("later-id", events: [a, known, unknown, ungraded])
        first.raw["status"] = .string("finished"); first.raw["finished_at"] = .string("2026-11-02T04:00:00+08:00")
        let daily = InterviewDocuments.memorizeDoc(session: first, questions: qs, tag: "高频")
        #expect(daily.contains("> 65 分 · 不足：缺少原子性说明；未说明过期边界"))
        #expect(!daily.contains("不应全部输出"))
        #expect(daily.contains("> 0 分 · 不足：尚不能独立作答。"))
        #expect(daily.contains("> 待评分"))
        #expect(!daily.contains("自评")); #expect(!daily.contains("熟练"))
        let familiar = daily.components(separatedBy: "### 题目 B")[1].components(separatedBy: "### 题目 C")[0]
        #expect(!familiar.contains("分")); #expect(familiar.contains("总结待补充"))
        var improved = a; improved.raw["score"] = .number(90); improved.raw["missed"] = .strings([])
        var second = session("earlier-id", events: [improved])
        second.raw["status"] = .string("finished"); second.raw["finished_at"] = .string("2026-11-02T05:00:00+08:00")
        // Each sitting keeps its own document with its own attempt score.
        let firstDoc = InterviewDocuments.memorizeDoc(session: first, questions: qs, tag: "高频")
        let secondDoc = InterviewDocuments.memorizeDoc(session: second, questions: qs, tag: "高频")
        #expect(firstDoc.contains("> 65 分")); #expect(!firstDoc.contains("> 90 分"))
        #expect(secondDoc.contains("> 90 分")); #expect(!secondDoc.contains("> 65 分"))
    }
    @Test func dailyDocumentMergesCompletedSessionsAndExcludesUnaskedOrActiveQuestions() {
        let qs = [question("A"), question("B"), question("C")]
        let plan = InterviewPlan(id: "p", raw: ["items": .strings(["A", "C"])])
        var first = session("first", events: [event("Q1", q: "A", date: "2026-11-01T00:00:00+08:00")], plan: plan)
        first.raw["status"] = .string("finished"); first.raw["finished_at"] = .string("2026-11-02T01:00:00+08:00")
        var second = session("second", events: [event("Q1", q: "A", date: "2026-11-02T03:00:00+08:00"), event("Q2", q: "B", date: "2026-11-02T03:00:00+08:00", skipped: true)])
        second.raw["status"] = .string("finished"); second.raw["finished_at"] = .string("2026-11-02T03:00:00+08:00")
        let active = session("active", events: [event("Q1", q: "C", date: "2026-11-02T04:00:00+08:00")])
        // Each finished sitting exports its own document with only its asked questions.
        let firstDoc = InterviewDocuments.memorizeDoc(session: first, questions: qs, tag: "重点高频")
        let secondDoc = InterviewDocuments.memorizeDoc(session: second, questions: qs, tag: "重点高频")
        _ = active
        #expect(firstDoc.contains("### 题目 A")); #expect(!firstDoc.contains("### 题目 B")); #expect(!firstDoc.contains("题目 C"))
        #expect(secondDoc.components(separatedBy: "### 题目 A").count - 1 == 1)
        #expect(secondDoc.contains("### 题目 B"))
    }
}

@MainActor
struct InterviewLocalFirstSyncTests {
    private func waitForSync(_ store: InterviewStore) async throws {
        for _ in 0..<300 {
            if !store.syncing && (store.syncError != nil || store.notice == "已同步至 Obsidian。") { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("自动同步未在预期时间内结束")
    }
    @Test func finishingSavesLocallyBeforeAutomaticallySyncingMarkdown() async throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let cloud = FileManager.default.temporaryDirectory.appendingPathComponent("Obsidian-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cloud) }
        let prefs = UserDefaults(suiteName: "InterviewCloud-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root); try store.saveOutputFolder(cloud)
        try store.start(role: "同步验证", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        try store.answer("保存原话，再生成复盘和每日背诵。")
        try store.finish(allowUngraded: true)
        let finished = try #require(store.current)
        let report = finished.raw.text("report")
        let daily = "06_背诵与复盘/\(store.memorizeDocName(for: finished))"
        #expect(FileManager.default.fileExists(atPath: fixture.repo.url(report).path))
        #expect(!FileManager.default.fileExists(atPath: cloud.path))
        await Task.yield(); try await waitForSync(store)
        #expect(store.syncError == nil)
        #expect(FileManager.default.fileExists(atPath: cloud.appendingPathComponent(daily).path))
        #expect(!FileManager.default.fileExists(atPath: fixture.repo.url("练习记录/" + daily).path))
        #expect(!FileManager.default.fileExists(atPath: cloud.appendingPathComponent(URL(fileURLWithPath: report).lastPathComponent).path))
        #expect(!FileManager.default.fileExists(atPath: cloud.appendingPathComponent("sessions").path))
    }
    @Test func cloudFailurePreservesFinishedSessionAndRetryCopiesLocalDocuments() async throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let cloud = FileManager.default.temporaryDirectory.appendingPathComponent("UnavailableCloud-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cloud) }
        try Data("临时阻挡同步目录".utf8).write(to: cloud)
        let prefs = UserDefaults(suiteName: "InterviewCloudFailure-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root); try store.saveOutputFolder(cloud)
        try store.start(role: "失败重试", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        try store.answer("同步失败也要保留本地回答。")
        try store.finish(allowUngraded: true)
        let s = try #require(store.current)
        await Task.yield(); try await waitForSync(store)
        #expect(store.syncError != nil); #expect(store.current?.active == false)
        #expect(try fixture.repo.read("练习记录/sessions/\(s.id).json").text("status") == "finished")
        #expect(FileManager.default.fileExists(atPath: fixture.repo.url(s.raw.text("report")).path))
        try FileManager.default.removeItem(at: cloud)
        await store.synchronize()
        #expect(store.syncError == nil)
        #expect(FileManager.default.fileExists(atPath: cloud.appendingPathComponent("06_背诵与复盘/\(store.memorizeDocName(for: s))").path))
    }
    @Test func syncRejectsOverlappingDirectories() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let local = fixture.repo.url("练习记录")
        #expect(throws: InterviewError.self) { try InterviewSync.copy(from: local, to: local.appendingPathComponent("Cloud")) }
    }
    @Test func syncOnlyCopiesStudyDocumentsAndKeepsInstructionsLocal() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let cloud = fixture.repo.url("Obsidian")
        let study = ["06_背诵与复盘/2026-11-02 09.00 面试.md", "06_背诵与复盘/2026-11-02 10.00 AI面试.md", "06_背诵与复盘/2026-11-02 11.00 外部AI面试.md", "06_背诵与复盘/2026-11-02 21.14.37 背诵.md"]
        let localOnly = ["2026-11-02-面试复盘.md", "试卷-背诵清单.md", "README.md", "readme.md", "AGENT.md", "资料格式.md", "06_背诵与复盘/README.md", "06_背诵与复盘/我的笔记.md", "01_总题库/README.md", "03_高频八股题库/AGENTS.md", "03_高频八股题库/03_高频八股题库-Java.md", "sessions/回答.md", "data/说明.md"]
        for file in study + localOnly { try fixture.repo.writeText(file, to: fixture.repo.url("练习记录/" + file)) }
        try fixture.repo.writeText("用户自己的笔记", to: cloud.appendingPathComponent("个人笔记.md"))
        #expect(try InterviewSync.copy(from: fixture.repo.url("练习记录"), to: cloud) == study.count)
        for file in study { #expect(FileManager.default.fileExists(atPath: cloud.appendingPathComponent(file).path)) }
        for file in localOnly {
            #expect(!FileManager.default.fileExists(atPath: cloud.appendingPathComponent(file).path))
            #expect(FileManager.default.fileExists(atPath: fixture.repo.url("练习记录/" + file).path))
        }
        #expect(try String(contentsOf: cloud.appendingPathComponent("个人笔记.md"), encoding: .utf8) == "用户自己的笔记")
    }
    @Test func freeSessionImportAndDeleteAutoSyncsToObsidian() async throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let cloud = FileManager.default.temporaryDirectory.appendingPathComponent("FreeSyncCloud-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cloud) }
        let prefs = UserDefaults(suiteName: "InterviewFreeSync-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root); try store.saveOutputFolder(cloud)
        let revBefore = store.reloadRevision
        let receipt = """
        {"company":"富辰方舟","role":"AI应用开发","round":"技术一面","overall_score":58,"jd_match_score":56,"hire_recommendation":"待定","summary":"基础扎实但深度不足","questions":[{"title":"RAG检索优化","score":60,"feedback":"需补充重排细节"}]}
        """
        let imported = try store.importExternalInterviewReceipt(
            rawText: receipt, companyName: "富辰方舟", role: "AI应用开发",
            roundTitle: "技术一面", questionCount: 1, topicsSummary: "AI", providerName: "外部 AI"
        )
        #expect(store.reloadRevision > revBefore)
        await Task.yield(); try await waitForSync(store)
        #expect(store.syncError == nil)
        let exportedRel = "06_背诵与复盘/\(store.memorizeDocName(for: imported))"
        let exportedURL = cloud.appendingPathComponent(exportedRel)
        #expect(FileManager.default.fileExists(atPath: exportedURL.path))
        let content = try String(contentsOf: exportedURL, encoding: .utf8)
        #expect(content.contains("sitting_id: \(imported.id)"))
        #expect(content.contains("富辰方舟 · AI应用开发"))
        #expect(content.contains("RAG检索优化"))

        try store.deleteFreeSession(imported)
        await Task.yield(); try await waitForSync(store)
        #expect(!FileManager.default.fileExists(atPath: exportedURL.path))
    }
}

@MainActor
struct InterviewRecordManagementTests {
    @Test func practiceStatisticsRefreshAfterAnswerAndExternalReload() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: "InterviewHistory-" + UUID().uuidString)!)
        store.connect(fixture.root)
        try store.start(role: "验证", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        let questionID = try #require(store.current?.pending?.questionID)
        #expect(store.engine.history[questionID]?.asked == 1)
        #expect(store.engine.history[questionID]?.records.isEmpty == true)
        try store.answer("先说结论，再说边界")
        #expect(store.engine.history[questionID]?.records.count == 1)
        let s = try #require(store.current)
        var raw = try fixture.repo.read("练习记录/sessions/\(s.id).json")
        var events = raw.records("events"); events[0]["score"] = .number(55)
        raw["events"] = .array(events.map { .object($0) })
        try fixture.repo.write(raw, path: "练习记录/sessions/\(s.id).json")
        try store.reload()
        #expect(store.engine.history[questionID]?.average == 55)
    }
    @Test func clearHistoryArchivesLocalAndCloudRecordsButKeepsQuestionBankAndRawSources() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let cloud = fixture.root.appendingPathComponent("Obsidian")
        let prefs = UserDefaults(suiteName: "InterviewClear-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root); try store.saveOutputFolder(cloud)
        let bankBefore = try Data(contentsOf: fixture.repo.url("data/bank.json"))
        try fixture.repo.write(session().raw, path: "练习记录/sessions/s.json", create: true)
        try fixture.repo.write(["items": .strings(["BG1"])], path: "data/plans/old.json", create: true)
        for file in ["练习记录/2026-11-01-面试复盘.md", "练习记录/评分包.json", "练习记录/06_背诵清单/2026-11-01-每日背诵.md", "Obsidian/2026-11-01-D1-背诵清单.md", "Obsidian/06_背诵清单/2026-11-01-每日背诵.md", "legacy/模拟记录/旧记录.md", "面经/原文/保留.md", "Obsidian/01_总题库/题库.md"] { try fixture.repo.writeText("原内容", to: fixture.repo.url(file)) }
        try store.reload(); try store.clearHistory()
        #expect(store.sessions.isEmpty); #expect(store.plans.isEmpty); #expect(store.engine.history.isEmpty)
        #expect(try Data(contentsOf: fixture.repo.url("data/bank.json")) == bankBefore)
        #expect(FileManager.default.fileExists(atPath: fixture.repo.url("面经/原文/保留.md").path))
        #expect(FileManager.default.fileExists(atPath: cloud.appendingPathComponent("01_总题库/题库.md").path))
        #expect(!FileManager.default.fileExists(atPath: cloud.appendingPathComponent("2026-11-01-D1-背诵清单.md").path))
        let archived = try FileManager.default.contentsOfDirectory(at: fixture.repo.url("已删除"), includingPropertiesForKeys: nil)
        #expect(archived.count == 1)
        #expect(FileManager.default.fileExists(atPath: archived[0].appendingPathComponent("本地资料库/练习记录/sessions/s.json").path))
        #expect(FileManager.default.fileExists(atPath: archived[0].appendingPathComponent("Obsidian/06_背诵清单/2026-11-01-每日背诵.md").path))
    }
    @Test func deletingOneSessionUpdatesHistoryAndRejectsExternalEdits() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let original = session("s", events: [event("Q1", q: "BG1", date: InterviewClock.timestamp(), score: 50)])
        try fixture.repo.write(original.raw, path: "练习记录/sessions/s.json", create: true)
        let prefs = UserDefaults(suiteName: "InterviewDelete-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        var modified = try fixture.repo.read("练习记录/sessions/s.json"); modified["role"] = .string("外部修改")
        try fixture.repo.write(modified, path: "练习记录/sessions/s.json")
        #expect(throws: InterviewError.self) { try store.deleteSession(original) }
        try store.reload(); try store.deleteSession(try #require(store.current))
        #expect(store.sessions.isEmpty); #expect(store.engine.history.isEmpty)
    }
    @Test func questionRemovalProtectsActiveSessionsAndSnapshotsKeepHistoricalReferences() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewQuestionRemoval-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        try store.start(role: "快照验证", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        let pending = try #require(store.current?.pending)
        let q = try #require(store.questions.first { $0.id == pending.questionID })
        #expect(pending.raw["reference_snapshot"] == .object(q.raw))
        #expect(throws: InterviewError.self) { try store.deleteQuestion(q) }
        try store.answer("原话"); try store.finish(allowUngraded: true)
        let completed = try #require(store.current)
        try store.deleteQuestion(q)
        #expect(!store.questions.contains { $0.id == q.id })
        let text = InterviewDocuments.memorize(session: completed, questions: store.questions, tag: store.tag)
        #expect(text.contains(q.answer)); #expect(text.contains(q.title))
        #expect(text.hasPrefix("---\nway2offer: true\nrecord_version: 1"))
        #expect(!text.contains("\n# "))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.repo.url("data/backups").path).count == 1)
    }
    @Test func deletingPlanKeepsTheSessionPlanSnapshot() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: "InterviewPlanDelete-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        let p = try store.generatePlan(role: "试卷", projects: [], sections: ["八股"], total: 2, reviews: 0, fresh: nil, ratio: nil)
        try store.start(role: "试卷", projects: [], sections: ["八股"], mode: "cover", plan: p)
        let before = store.current?.plan?.items
        try store.deletePlan(p)
        #expect(store.plans.isEmpty); #expect(store.current?.plan?.items == before)
    }
}

struct InterviewAnswerEditionTests {
    private func card(_ id: String = "A", detailed: String = "详细实现过程", short: String? = "**原子性**：先校验，再修改。") -> InterviewQuestion {
        var raw = question(id, answer: detailed).raw
        if let short { raw["memorization_answer"] = .string(short) }
        raw["followups"] = .array([.object(["q": .string("额外追问"), "a": .string("追问细节")])])
        return InterviewQuestion(raw: raw)
    }
    private func completed(_ q: InterviewQuestion, snapshot: Bool = true) -> InterviewSession {
        var e = event("Q1", q: q.id, date: "2026-11-05T12:00:00+08:00", score: 70)
        if snapshot { e.raw["reference_snapshot"] = .object(q.raw) }
        var s = session(events: [e]); s.raw["status"] = .string("finished")
        s.raw["finished_at"] = .string("2026-11-05T12:01:00+08:00")
        return s
    }
    @Test func reportOnlyIncludesKeyPointsWhenPresent() {
        let q = card()
        #expect(InterviewDocuments.report(completed(q), questions: [q], pass: 60).contains("步骤；边界"))
        var raw = q.raw
        raw.removeValue(forKey: "key_points")
        let single = InterviewQuestion(raw: raw)
        #expect(!InterviewDocuments.report(completed(single), questions: [single], pass: 60).contains("**必要要点**"))
    }
    @Test func dailyUsesUnifiedSummaryDetailBoundaryLayout() {
        let q = card()
        let text = InterviewDocuments.memorizeDoc(session: completed(q), questions: [q], tag: "")
        #expect(text.contains("完整面试 · 2026-11-05 12:01 · 1 题"))
        #expect(text.contains(q.memorizationAnswer)); #expect(text.contains("answer_edition: summary-detail-boundary"))
        #expect(!text.contains("<details>")); #expect(!text.contains("<summary>"))
        #expect(text.range(of: "**总结**")!.lowerBound < text.range(of: "**详细**")!.lowerBound)
        #expect(text.range(of: "**详细**")!.lowerBound < text.range(of: "**边界**")!.lowerBound)
        #expect(text.range(of: q.memorizationAnswer)!.lowerBound < text.range(of: q.answer)!.lowerBound)
        #expect(text.contains(q.answer))
        #expect(!text.contains("**要点**")); #expect(text.contains("**边界**"))
        let full = InterviewDocuments.cards([q], tag: "")
        #expect(full.contains("**总结**")); #expect(full.contains("**详细**"))
        #expect(full.contains(q.answer)); #expect(full.contains(q.memorizationAnswer))
        #expect(!full.contains("**要点**")); #expect(full.contains("**边界**"))
        // Follow-ups render in the unified layout for both 八股 and project questions.
        #expect(full.contains("**边界**\n\n- 以项目实现为准\n\n**追问 1 · 额外追问**\n\n追问细节"))
        var projectRaw = card("P1").raw; projectRaw["section"] = .string("项目"); projectRaw["project_id"] = .string("p1")
        let project = InterviewDocuments.cards([InterviewQuestion(raw: projectRaw)], tag: "")
        #expect(project.contains("**边界**\n\n- 以项目实现为准\n\n**追问 1 · 额外追问**\n\n追问细节"))
    }
    @Test func singleAnswerCardsOmitLegacySummaryDetailBoundaryHeadings() {
        let single = InterviewQuestion(raw: [
            "id": .string("S1"), "title": .string("单答案题"), "section": .string("项目"), "project_id": .string("p1"),
            "topic": .string("架构"), "answer": .string("一句话结论。\n\n- **要点一**：机制说明"),
            "followups": .array([.object(["q": .string("追问一"), "a": .string("简明回答")])])
        ])
        #expect(!single.hasLegacySections)
        let md = InterviewDocuments.cards([single], tag: "")
        #expect(!md.contains("**总结**")); #expect(!md.contains("**详细**")); #expect(!md.contains("**边界**"))
        #expect(md.contains("一句话结论。\n\n- **要点一**：机制说明"))
        #expect(md.contains("**追问 1 · 追问一**\n\n简明回答"))
    }
    @Test func oralAnswerCardsUseOralAndDetailHeadingsWithoutLegacyBoundary() throws {
        let dual = InterviewQuestion(raw: [
            "id": .string("BG-901"), "title": .string("为什么用 B+ 树？"), "section": .string("八股"),
            "topic": .string("MySQL"),
            "memorization_answer": .string("核心就是降树高少磁盘 IO，并且叶子链表适合范围查询。"),
            "answer": .string("详细对比红黑树、B 树与 Hash 索引。"),
            "followups": .array([.object(["q": .string("什么是回表？"), "a": .string("二级索引查主键再查聚簇索引。")])])
        ])
        #expect(dual.hasOralAnswer)
        #expect(!dual.hasLegacyBoundaries)
        let md = InterviewDocuments.cards([dual], tag: "")
        #expect(md.contains("**口述速答**")); #expect(md.contains("**详细解析**"))
        #expect(!md.contains("**总结**")); #expect(!md.contains("**边界**"))
        #expect(md.range(of: "**口述速答**")!.lowerBound < md.range(of: "**详细解析**")!.lowerBound)

        var createDraft = InterviewQuestionDraft(section: "八股", topic: "MySQL", title: "测试题", answer: "完整解析")
        createDraft.summary = "45 秒口述稿"
        let created = try createDraft.newRecord(projects: [])
        #expect(created.text("memorization_answer") == "45 秒口述稿")

        var editDraft = InterviewQuestionDraft(dual)
        editDraft.summary = "   "
        let cleared = try editDraft.record(from: dual, projects: [])
        #expect(cleared["memorization_answer"] == nil)

        let decoded = InterviewQuestionAnswerGenerator.decodeResponse(#"{"memorization_answer":"口述版","answer":"详解版"}"#)
        #expect(decoded.memorizationAnswer == "口述版")
        #expect(decoded.answer == "详解版")
    }
    @Test func personalInterviewCountsExportAndDeletionWorkEndToEnd() throws {
        var q = question("BG-001", topic: "Redis", answer: "单答案内容").raw
        q["seen_in"] = .strings(["旧来源-1", "旧来源-2"])
        q["personal_seen_in"] = .strings(["2026-12-01 · 字节跳动 · 后端 · 一面"])
        let parsed = InterviewQuestion(raw: q)
        #expect(parsed.frequencyLabel == "面经 2 次（含个人 1 次）")

        let interview = PersonalInterview(raw: [
            "id": .string("PI-001"),
            "source_name": .string("2026-12-01 · 字节跳动 · 后端 · 一面"),
            "company": .string("字节跳动"),
            "role": .string("后端开发"),
            "round": .string("一面"),
            "date": .string("2026-12-01"),
            "result": .string("通过"),
            "notes": .string("Redis 问得较深"),
            "items": .array([
                .object(["raw_question": .string("Redis 穿透怎么解？"), "question_id": .string("BG-001")]),
                .object(["raw_question": .string("自我介绍一下"), "note": .string("- **背景**：Java/AI 工程方向\n- **亮点**：主导网关与 Agent 项目")])
            ])
        ])
        let docs = InterviewBankExport.documents(questions: [parsed], projects: [], selected: [], tag: "", personalInterviews: [interview])
        let piPath = try #require(docs.keys.first { $0.hasPrefix("07_个人面经/") })
        let piText = try #require(docs[piPath])
        #expect(piText.contains("企业：字节跳动"))
        #expect(piText.contains("岗位：后端开发"))
        #expect(piText.contains("Redis 问得较深"))
        #expect(piText.contains("面试官主问：Redis 穿透怎么解？"))
        #expect(piText.contains("**个人回答 / 复盘笔记**\n\n- **背景**：Java/AI 工程方向"))
        let prefilled = InterviewQuestionDraft(section: "八股", topic: "Redis", title: "自我介绍一下", answer: "第一人称口述稿")
        #expect(prefilled.title == "自我介绍一下")
        #expect(prefilled.answer == "第一人称口述稿")
    }
    @Test func oldSnapshotsCanUseNewShortAnswerOnlyForUnchangedDetailedReference() {
        let old = card(short: nil); let s = completed(old)
        let updated = card()
        let text = InterviewDocuments.memorizeDoc(session: s, questions: [updated], tag: "")
        #expect(text.contains(updated.memorizationAnswer)); #expect(text.contains(old.answer))
        let changed = card(detailed: "已更换技术方案", short: "**新方案**：另一条链路。")
        let historical = InterviewDocuments.memorizeDoc(session: s, questions: [changed], tag: "")
        #expect(historical.contains("总结待补充")); #expect(!historical.contains(changed.memorizationAnswer))
        #expect(historical.contains(old.answer)); #expect(!historical.contains(changed.answer))
        #expect(s.events[0].raw["reference_snapshot"] == .object(old.raw))
    }
    @Test func snapshotAnswersSurviveEditsAndDeletionAndLegacyShowsPendingSummary() {
        let old = card(); let s = completed(old)
        for current in [[card(detailed: "修改后的答案", short: "新版背诵")], []] {
            let text = InterviewDocuments.memorizeDoc(session: s, questions: current, tag: "")
            #expect(text.contains(old.memorizationAnswer)); #expect(!text.contains("新版背诵"))
        }
        let legacy = card(short: " \n ")
        let text = InterviewDocuments.memorizeDoc(session: completed(legacy, snapshot: false), questions: [legacy], tag: "")
        #expect(text.contains("总结待补充")); #expect(text.contains(legacy.answer))
    }
    @Test func styledAnswerPreservesLineBreaksAndBoldKeywords() {
        let text = "1. **原子性**：先校验。\n2. **边界**：不跨库。"
        let styled = InterviewDocuments.styledAnswer(text)
        #expect(String(styled.characters) == "1. 原子性：先校验。\n2. 边界：不跨库。")
        #expect(styled.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
    }
    @Test func validationRejectsWrongShortAnswerTypeButAcceptsLegacy() throws {
        var q = card().raw
        func bank(_ raw: InterviewRecord) -> InterviewRecord { ["projects": .array([]), "questions": .array([.object(raw)])] }
        try InterviewLibrary.validate(bank(q))
        q["memorization_answer"] = .number(1)
        #expect(throws: InterviewError.self) { try InterviewLibrary.validate(bank(q)) }
        q.removeValue(forKey: "memorization_answer")
        try InterviewLibrary.validate(bank(q))
    }
    @Test @MainActor func syncRegeneratesExistingLongDailyDocumentWithoutChangingSession() async throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let cloud = fixture.root.appendingPathComponent("Cloud")
        var bank = try fixture.repo.read("data/bank.json")
        let q = card("BG1")
        bank["questions"] = .array([.object(q.raw)])
        try fixture.repo.write(bank, path: "data/bank.json")
        let s = completed(q)
        try fixture.repo.write(s.raw, path: "练习记录/sessions/s.json", create: true)
        let sessionBytes = try Data(contentsOf: fixture.repo.url("练习记录/sessions/s.json"))
        var cfg = try fixture.repo.read("data/coach-config.json"); cfg["memorize_dir"] = .string(cloud.path)
        try fixture.repo.write(cfg, path: "data/coach-config.json")
        let prefs = UserDefaults(suiteName: "InterviewEditionSync-" + UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        let relative = "06_背诵与复盘/\(store.memorizeDocName(for: s))"
        try fixture.repo.writeText("旧详细版清单：" + q.answer, to: fixture.repo.url("练习记录/" + relative))
        await store.synchronize()
        #expect(store.syncError == nil)
        let text = try String(contentsOf: cloud.appendingPathComponent(relative), encoding: .utf8)
        #expect(text.contains(q.memorizationAnswer)); #expect(text.contains(q.answer))
        #expect(try Data(contentsOf: fixture.repo.url("练习记录/sessions/s.json")) == sessionBytes)
        await store.synchronize()
        #expect(try String(contentsOf: cloud.appendingPathComponent(relative), encoding: .utf8) == text)
    }
}

@MainActor
struct DirectMemorizationTests {
    @Test func sameDayGenerationsAreIndependentAndPreserveCreationOrder() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        try store.generateDailyMemorization(role: "原配置", projects: [], sections: ["八股"], total: 2, reviews: 0)
        let original = try #require(store.memorizationLists.first).raw
        try store.generateDailyMemorization(role: "新配置", projects: [], sections: ["八股"], total: 1, reviews: 0)
        let updated = try #require(store.memorizationLists.first)
        #expect(store.memorizationLists.count == 2)
        #expect(updated.id != store.memorizationLists[1].id)
        #expect(updated.questions.count == 1)
        #expect(updated.raw.text("role") == "新配置")
        #expect(updated.raw.strings("sections") == ["八股"])
        #expect(updated.raw.integer("total") == 1)
        #expect(store.sessions.isEmpty && store.plans.isEmpty)
        #expect(store.memorizationLists[1].raw == original)
        #expect(throws: InterviewError.self) { try store.generateDailyMemorization(role: "无效", projects: [], sections: ["项目"], total: 1, reviews: 0) }
        #expect(store.memorizationLists.first?.raw == updated.raw)
        #expect(try fixture.repo.read("练习记录/memorization/\(updated.id).json") == updated.raw)
        try store.deleteMemorization(updated)
        #expect(store.memorizationLists.count == 1)
        let documentURL = try #require(store.dailyMemorizationURL())
        #expect(FileManager.default.fileExists(atPath: documentURL.path))
    }

    @Test func sittingsRotateFreshQuestionsBySittingNotByDate() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        var bank = try fixture.repo.read("data/bank.json")
        bank["questions"] = .array((1...12).map { n in .object(question("N\(n)").raw) })
        try fixture.repo.write(bank, path: "data/bank.json")
        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        func sitting(_ index: Int) -> Set<String> {
            // Lists sort by file name; same-second runs shuffle that order, so
            // compare sittings by creation time instead.
            Set(store.memorizationLists.sorted { $0.createdAt < $1.createdAt }[index].questions.map(\.id))
        }
        // Fixed dates only: rotation follows the sitting sequence, so crossing
        // midnight (or staying on the same day) must not matter.
        let dayOne = try #require(InterviewClock.parse("2026-11-02T10:00:00+08:00"))
        let dayTwo = dayOne.addingTimeInterval(86_400)
        try store.generateDailyMemorization(role: "轮换", projects: [], sections: ["八股"], total: 3, reviews: 0, date: dayOne)
        try store.generateDailyMemorization(role: "轮换", projects: [], sections: ["八股"], total: 3, reviews: 0, date: dayTwo)
        #expect(sitting(1).isDisjoint(with: sitting(0)))
        try store.generateDailyMemorization(role: "轮换", projects: [], sections: ["八股"], total: 3, reviews: 0, date: dayTwo)
        #expect(sitting(2).isDisjoint(with: sitting(0).union(sitting(1))))
        // Fourth sitting exhausts the twelve-question pool; the fifth wraps around
        // to the earliest questions instead of failing.
        try store.generateDailyMemorization(role: "轮换", projects: [], sections: ["八股"], total: 3, reviews: 0, date: dayTwo)
        #expect(sitting(3).isDisjoint(with: sitting(0).union(sitting(1)).union(sitting(2))))
        try store.generateDailyMemorization(role: "轮换", projects: [], sections: ["八股"], total: 3, reviews: 0, date: dayTwo)
        #expect(store.memorizationLists.count == 5)
        #expect(sitting(4) == sitting(0))
    }

    @Test func generationPreservesSeparateSittingsAndDoesNotCreateExamHistory() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let prefs = UserDefaults(suiteName: UUID().uuidString)!
        let store = InterviewStore(preferences: prefs); store.connect(fixture.root)
        let now = try #require(InterviewClock.parse("2026-11-07T12:00:00+08:00"))
        try store.start(role: "Test", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        let sessions = store.sessions.map(\.raw); let currentID = store.current?.id
        let history = store.engine.history.mapValues(\.asked)
        try store.generateDailyMemorization(role: "后端", projects: ["p1", "p2"], sections: ["项目", "八股"], total: 3, reviews: 1, date: now)
        #expect(store.sessions.map(\.raw) == sessions)
        #expect(store.current?.id == currentID)
        #expect(store.engine.history.mapValues(\.asked) == history)
        #expect(store.plans.isEmpty)
        #expect(store.memorizationLists.count == 1)
        let original = store.memorizationLists[0].raw
        #expect(store.dailyMemorizationQuestions(on: now).count == 3)
        let document = try String(contentsOf: #require(store.dailyMemorizationURL(on: now)), encoding: .utf8)
        #expect(!document.contains("同日合并去重"))
        #expect(document.contains("**总结**")); #expect(document.contains("**详细**"))
        #expect(!document.contains("<details>"))
        let firstID = try #require(store.memorizationLists.first?.id)
        #expect(store.selectedMemorizationDay == firstID)
        try store.generateDailyMemorization(role: "Changed", projects: [], sections: ["八股"], total: 1, reviews: 0, date: now)
        #expect(store.memorizationLists.count == 2)
        #expect(store.memorizationLists.first?.raw != original)
        let reloaded = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        reloaded.connect(fixture.root)
        #expect(reloaded.memorizationLists.count == 2)
        #expect(reloaded.dailyMemorizationQuestions(on: now).map(\.id) == store.dailyMemorizationQuestions(on: now).map(\.id))
        let next = now.addingTimeInterval(86_400)
        try reloaded.generateDailyMemorization(role: "后端", projects: [], sections: ["八股"], total: 1, reviews: 0, date: next)
        #expect(reloaded.memorizationLists.count == 3)
        #expect(reloaded.dailyMemorizationQuestions(on: next).count == 1)
        #expect(reloaded.hasDailyMemorization(on: now))
    }

    @Test func directAndExamSittingsExportSeparateDocuments() throws {
        var a = question("A").raw; a["memorization_answer"] = .string("**幂等**：唯一键去重。")
        var b = question("B").raw; b["memorization_answer"] = .string("**缓存**：先更新库再删缓存。")
        let list = InterviewMemorization(raw: ["day": .string("2026-11-07"), "created_at": .string("2026-11-07T09:00:00+08:00"), "questions": .array([.object(a)])])
        var exam = session(events: [event("Q1", q: "A", date: "2026-11-07T10:00:00+08:00", score: 50), event("Q2", q: "B", date: "2026-11-07T10:01:00+08:00", score: 85)])
        exam.raw["status"] = .string("finished"); exam.raw["finished_at"] = .string("2026-11-07T11:00:00+08:00")
        let listDoc = InterviewDocuments.memorizeDoc(list: list, tag: "")
        #expect(listDoc.contains("直接背诵 · 2026-11-07"))
        #expect(listDoc.contains("**幂等**")); #expect(!listDoc.contains("### 题目 B"))
        let examDoc = InterviewDocuments.memorizeDoc(session: exam, questions: [InterviewQuestion(raw: a), InterviewQuestion(raw: b)], tag: "")
        #expect(examDoc.contains("完整面试 · 2026-11-07 11:00 · 2 题"))
        #expect(examDoc.contains("**幂等**")); #expect(examDoc.contains("**缓存**"))
        #expect(examDoc.contains("参考答案"))
        #expect(examDoc.contains("**总结**")); #expect(examDoc.contains("**详细**"))
        #expect(!examDoc.contains("<details>"))
        #expect(!examDoc.contains("练习原话"))
    }

    @Test func invalidGenerationWritesNothingAndClearArchivesDirectLists() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        #expect(throws: InterviewError.self) { try store.generateDailyMemorization(role: "Test", projects: [], sections: ["项目"], total: 3, reviews: 0) }
        #expect(store.memorizationLists.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.repo.url("练习记录/memorization").path))
        try store.generateDailyMemorization(role: "Test", projects: [], sections: ["八股"], total: 2, reviews: 0)
        try store.clearHistory()
        #expect(store.memorizationLists.isEmpty)
        #expect(store.questions.count == 4)
        let archived = try FileManager.default.subpathsOfDirectory(atPath: fixture.root.appendingPathComponent("已删除").path)
        #expect(archived.contains { $0.contains("/memorization/") && $0.hasSuffix(".json") })
    }

    @Test func deletingExamKeepsDirectDailyDocument() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        try store.generateDailyMemorization(role: "Test", projects: [], sections: ["八股"], total: 2, reviews: 0)
        try store.start(role: "Test", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        try store.assess(.unknown); try store.finish(allowUngraded: true)
        let finished = try #require(store.current)
        try store.deleteSession(finished)
        #expect(store.sessions.isEmpty)
        #expect(store.memorizationLists.count == 1)
        let text = try String(contentsOf: #require(store.dailyMemorizationURL()), encoding: .utf8)
        #expect(text.contains("直接背诵 · "))
        #expect(text.contains("· 2 题"))
    }
}

@MainActor
struct MemorizationReviewTests {
    @Test func deletingDirectSelectionArchivesItAndKeepsExamDailyDetails() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        try store.generateDailyMemorization(role: "Test", projects: [], sections: ["八股"], total: 2, reviews: 0)
        let list = try #require(store.memorizationLists.first)
        #expect(store.selectedMemorizationDay == list.id)
        try store.start(role: "Test", projects: [], sections: ["八股"], mode: "cover", plan: nil)
        try store.assess(.unknown); try store.finish(allowUngraded: true)
        let session = try #require(store.current)
        try store.deleteMemorization(list)
        #expect(store.memorizationLists.isEmpty)
        #expect(store.selectedMemorizationDay == nil)
        #expect(store.current?.raw == session.raw)
        let text = try String(contentsOf: #require(store.dailyMemorizationURL()), encoding: .utf8)
        #expect(text.contains("完整面试 · "))
        #expect(!text.contains("直接背诵："))
        #expect(text.contains("**总结**")); #expect(!text.contains("<details>"))
        let archive = try FileManager.default.subpathsOfDirectory(atPath: fixture.root.appendingPathComponent("已删除").path)
        #expect(archive.contains { $0.contains("/memorization/") && $0.hasSuffix(".json") })
    }

    @Test func deletingDirectSelectionRejectsExternalChanges() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        try store.generateDailyMemorization(role: "Test", projects: [], sections: ["八股"], total: 2, reviews: 0)
        let list = try #require(store.memorizationLists.first)
        let path = "练习记录/memorization/\(list.id).json"
        var raw = try fixture.repo.read(path); raw["role"] = .string("Externally edited")
        try fixture.repo.write(raw, path: path)
        #expect(throws: InterviewError.self) { try store.deleteMemorization(list) }
        #expect(try fixture.repo.read(path) == raw)
    }
}

struct JDMemorizationTests {
    @Test func selectorEnforcesStrictScoreFloorAndNoPadding() async throws {
        let qs = [
            question("BG1", topic: "Redis"),
            question("BG2", topic: "MySQL"),
            question("BG3", topic: "JVM"),
            question("P1", section: "项目", project: "p1", topic: "RAG 检索")
        ]
        let input = InterviewJDSelectionInput(
            company: "星云科技",
            role: "AI Agent 工程师",
            jobDescription: "负责 RAG 检索与 Redis 高并发缓存架构",
            projects: [["id": .string("p1"), "name": .string("AgentHub"), "stacks": .strings(["Python", "RAG"])]],
            experiences: [],
            questions: qs,
            selectedProjects: ["p1"],
            selectedSections: ["项目", "八股"],
            maxCount: 20
        )
        let result = try await InterviewJDMemorizationSelector.select(input: input) { _, _ in
            """
            ```json
            {
              "jd_summary": "聚焦 RAG 检索与 Redis 缓存",
              "core_requirements": ["RAG 检索", "Redis 缓存"],
              "selected": [
                {"id": "BG1", "score": 92, "jd_requirement": "Redis 缓存", "reason": "直接对应高并发缓存"},
                {"id": "BG1", "score": 90, "jd_requirement": "重复", "reason": "重复项"},
                {"id": "BG3", "score": 68, "jd_requirement": "通用基础", "reason": "低于80分应过滤"},
                {"id": "FAKE-1", "score": 99, "jd_requirement": "不存在", "reason": "幻觉ID"},
                {"id": "P1", "score": 95, "jd_requirement": "RAG 检索", "reason": "直接对应 RAG 项目落地"}
              ],
              "gaps": ["Kubernetes"]
            }
            ```
            """
        }
        #expect(result.questionIDs == ["P1", "BG1"])
        #expect(result.matches["P1"]?.score == 95)
        #expect(result.gaps == ["Kubernetes"])
    }

    @Test func selectorStopsImmediatelyWhenTwoStageFindsNoMatchingGroups() async {
        let qs = (1...150).map { i in question(String(format: "Q%03d", i), topic: i % 2 == 0 ? "JVM" : "Redis") }
        let input = InterviewJDSelectionInput(
            role: "FPGA 芯片验证",
            jobDescription: "熟悉 Verilog 与芯片仿真验证",
            projects: [],
            experiences: [],
            questions: qs,
            selectedProjects: [],
            selectedSections: ["八股"],
            maxCount: 10
        )
        await #expect(throws: InterviewError.self) {
            _ = try await InterviewJDMemorizationSelector.select(input: input) { _, _ in
                #"{"jd_summary":"FPGA","core_requirements":["Verilog"],"excluded_stacks":["Java","Redis"],"selected_groups":[],"keywords":["Verilog"]}"#
            }
        }
    }

    @MainActor
    @Test func storeGeneratesJDPaperFromFullBankAndExportsNotes() async throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        // Keep memorization_bank_ids limited to BG2 to verify JD mode searches full knowledge base (BG1)
        var bank = try fixture.repo.read("data/bank.json")
        bank["memorization_bank_ids"] = .strings(["BG2"])
        try fixture.repo.write(bank, path: "data/bank.json")

        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)
        let list = try await store.generateJDMemorization(
            company: "字节跳动",
            role: "后端研发工程师",
            jobDescription: "熟悉 Redis 高并发缓存架构设计",
            projects: ["p1"],
            sections: ["项目", "八股"],
            maxCount: 10
        ) { _, _ in
            #"{"jd_summary":"聚焦 Redis 高并发缓存","core_requirements":["Redis 缓存"],"selected":[{"id":"BG1","score":94,"jd_requirement":"Redis 缓存","reason":"直接命中 Redis 核心考点"},{"id":"BG2","score":70,"jd_requirement":"泛基础","reason":"低于门槛应被剔除"}],"gaps":["Go 并发"]}"#
        }
        #expect(list.isJDTargeted)
        #expect(list.questions.map(\.id) == ["BG1"])
        #expect(list.jdTitle == "字节跳动 · 后端研发工程师")
        #expect(list.jdGaps == ["Go 并发"])
        #expect(store.jobDescriptions.contains { $0.company == "字节跳动" && $0.role == "后端研发工程师" })
        let exported = try String(contentsOf: #require(store.dailyMemorizationURL()), encoding: .utf8)
        #expect(exported.contains("AI 精选试卷"))
        #expect(exported.contains("契合 94"))
        #expect(exported.contains("Go 并发"))
    }

    @MainActor
    @Test func externalJDSelectionAndPersonalInterviewStandaloneLinkPriorityWorkEndToEnd() throws {
        let fixture = try InterviewFixture(); defer { fixture.remove() }
        // Seed BG1 with 3 others' interviews and BG2 with 0; then link BG2 from personal interview -> BG2 MUST rank first
        var bank = try fixture.repo.read("data/bank.json")
        var qs = bank.records("questions")
        for i in qs.indices where qs[i].text("id") == "BG1" {
            qs[i]["seen_in"] = .strings(["面经1", "面经2", "面经3"])
        }
        bank["questions"] = .array(qs.map(InterviewValue.object))
        try fixture.repo.write(bank, path: "data/bank.json")

        let store = InterviewStore(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        store.connect(fixture.root)

        let extracted = PersonalInterviewExtractor.extractLocally(
            rawText: "1. 讲一下 BG2\n2. 题库里没有的新问题（应独立保留）",
            questions: store.questions
        )
        #expect(extracted.count == 2)
        var tagged = extracted
        tagged[0].linkedQuestionIDs = ["BG2"]
        tagged[0].questionID = "BG2"
        tagged[1].projectIDs = ["p1"]
        let beforeCount = store.questions.count
        let savedJD = try #require(store.saveJobDescription(existingID: nil, company: "字节跳动", role: "后端", content: "熟悉 Redis 与分布式系统"))
        let created = try store.createPersonalInterview(
            company: "字节跳动", role: "后端", round: "一面", date: "2026-12-15",
            result: "通过", notes: "", rawText: "1. 讲一下 BG2\n2. 题库里没有的新问题（应独立保留）",
            items: tagged,
            jdID: savedJD.id
        )
        // Must NOT create any new bank question, and must keep both items standalone
        #expect(store.questions.count == beforeCount)
        #expect(created.jdID == savedJD.id)
        #expect(created.items.count == 2)
        #expect(created.items[1].linkedQuestionIDs.isEmpty)
        #expect(created.items[1].projectIDs == ["p1"])
        // Quick-update and clear jd_id cleanly
        try store.updatePersonalInterviewJD(created, jdID: "")
        let clearedPI = try #require(store.personalInterviews.first { $0.id == created.id })
        #expect(clearedPI.jdID.isEmpty)
        try store.updatePersonalInterview(clearedPI, company: "字节跳动", role: "后端", round: "一面", date: "2026-12-15", result: "通过", notes: "", jdID: savedJD.id)
        let relinkedPI = try #require(store.personalInterviews.first { $0.id == created.id })
        #expect(relinkedPI.jdID == savedJD.id)

        // Multi-round chaining: 1面 -> 2面 -> 3面, JD auto-inheritance, cycle guard, delete-middle healing
        let round2 = try store.createPersonalInterview(
            company: "字节跳动", role: "后端", round: "二面", date: "2026-12-16",
            result: "通过", notes: "", rawText: "1. 系统设计",
            items: [PersonalInterviewItem(rawQuestion: "系统设计", coveredPoints: ["答清分片思路"], missed: ["漏答热点隔离"])],
            previousInterviewID: relinkedPI.id,
            category: "日常实习"
        )
        #expect(round2.category == "日常实习")
        #expect(round2.items.first?.coveredPoints == ["答清分片思路"])
        #expect(round2.items.first?.missed == ["漏答热点隔离"])
        try store.addPersonalInterviewCategory("秋招提前批")
        #expect(store.personalInterviewCategories.contains("秋招提前批"))
        try store.renamePersonalInterviewCategory(from: "秋招提前批", to: "提前批")
        #expect(store.personalInterviewCategories.contains("提前批"))
        try store.deletePersonalInterviewCategory("提前批")
        #expect(!store.personalInterviewCategories.contains("提前批"))
        #expect(round2.previousInterviewID == relinkedPI.id)
        #expect(round2.jdID == savedJD.id) // inherited from round 1
        let round3 = try store.createPersonalInterview(
            company: "字节跳动", role: "后端", round: "三面", date: "2026-12-17",
            result: "待结果", notes: "", rawText: "1. 主管面项目复盘",
            items: [PersonalInterviewItem(rawQuestion: "主管面项目复盘")],
            previousInterviewID: round2.id
        )
        let chain = PersonalInterview.chain(containing: round2.id, in: store.personalInterviews)
        #expect(chain.map(\.id) == [relinkedPI.id, round2.id, round3.id])
        #expect(PersonalInterview.wouldCreateCycle(selfID: relinkedPI.id, previousID: round3.id, in: store.personalInterviews))
        #expect(throws: Error.self) {
            try store.updatePersonalInterviewLink(relinkedPI, previousInterviewID: round3.id)
        }
        // Deleting round 2 re-links round 3 directly to round 1
        let latestRound2 = try #require(store.personalInterviews.first { $0.id == round2.id })
        try store.deletePersonalInterview(latestRound2)
        let healedChain = PersonalInterview.chain(containing: round3.id, in: store.personalInterviews)
        #expect(healedChain.map(\.id) == [relinkedPI.id, round3.id])
        // Personal interview hits always take top priority: BG2 (personalSeen == 1) ranks ahead of BG1 (seen == 3, personalSeen == 0)
        let bgRanked = InterviewBankCatalog.ranked(store.questions.filter { $0.section == "八股" })
        #expect(bgRanked.prefix(2).map(\.id) == ["BG2", "BG1"])

        // External JD prompt + response import works without API key
        let jdInput = InterviewJDSelectionInput(
            company: "美团", role: "后端", jobDescription: "熟悉 BG2 核心考点",
            projects: store.projects, experiences: store.experiences, questions: store.questions,
            selectedProjects: ["p1"], selectedSections: ["八股"], maxCount: 10
        )
        let built = try InterviewJDMemorizationSelector.buildExternalPrompt(input: jdInput)
        #expect(built.prompt.contains("BG2"))
        #expect(built.prompt.contains("个人面经1次"))
        let externalReply = """
        ```json
        {"jd_summary":"BG2","core_requirements":["BG2"],"selected":[{"id":"BG2","score":96,"jd_requirement":"BG2","reason":"直接命中"}],"gaps":[]}
        ```
        """
        let imported = try store.importExternalJDMemorization(
            rawResponse: externalReply,
            company: "美团", role: "后端", jobDescription: "熟悉 BG2 核心考点",
            projects: ["p1"], sections: ["八股"], maxCount: 10
        )
        #expect(imported.isJDTargeted)
        #expect(imported.questions.map(\.id) == ["BG2"])

        // Custom requirement memorization: preserves AI interleaved order, supports starred pool, and uses source_mode = custom
        let bg1Q = try #require(store.questions.first { $0.id == "BG1" })
        let bg2Q = try #require(store.questions.first { $0.id == "BG2" })
        try store.toggleStarred(bg2Q)
        let starredInput = InterviewJDSelectionInput(
            role: "后端", jobDescription: "围绕已标记题拷打底层原理",
            projects: store.projects, experiences: store.experiences, questions: store.questions,
            selectedProjects: ["p1"], selectedSections: ["八股"], maxCount: 10,
            selectionKind: .custom, allowedQuestionIDs: store.allowedQuestionIDs(for: .starred)
        )
        let starredPrompt = try InterviewJDMemorizationSelector.buildExternalPrompt(input: starredInput)
        #expect(starredPrompt.candidateCount == 1)
        #expect(starredPrompt.prompt.contains("BG2"))
        #expect(!starredPrompt.prompt.contains("[BG1]"))

        let customReply = """
        ```json
        {"paper_title":"八股拷打专项","jd_summary":"交叉拷打","core_requirements":["缓存","项目联动"],"selected":[{"id":"BG2","score":88,"jd_requirement":"缓存","reason":"先拷打八股"},{"id":"\(bg1Q.id)","score":72,"jd_requirement":"项目联动","reason":"延伸追问"}],"gaps":[]}
        ```
        """
        let customPaper = try store.importExternalCustomMemorization(
            rawResponse: customReply,
            role: "后端", requirement: "结合八股拷打项目", pool: .all,
            projects: ["p1"], sections: ["八股"], maxCount: 10
        )
        #expect(customPaper.isCustomTargeted)
        #expect(!customPaper.isJDTargeted)
        #expect(customPaper.displayTitle == "八股拷打专项")
        #expect(customPaper.questions.map(\.id) == ["BG2", "BG1"])

        // AI free-generation mode combining JD + custom requirement: builds linked prompt, strips fabricated related_ids, preserves followups
        let genInput = InterviewJDSelectionInput(
            company: "美团", role: "后端", jobDescription: "熟悉高并发缓存与分布式架构",
            customRequirement: "一道题联动多道八股深挖",
            projects: store.projects, experiences: store.experiences, questions: store.questions,
            selectedProjects: ["p1"], selectedSections: ["八股"], maxCount: 6,
            selectionKind: .custom, generationMode: .aiGenerate
        )
        let genPrompt = try InterviewJDMemorizationSelector.buildExternalPrompt(input: genInput)
        #expect(genPrompt.prompt.contains("熟悉高并发缓存与分布式架构"))
        #expect(genPrompt.prompt.contains("一道题联动多道八股深挖"))
        #expect(genPrompt.prompt.contains("### 八股"))
        #expect(!genPrompt.prompt.contains("摘要:"))
        let genReply = """
        ```json
        {"paper_title":"JD八股联动卷","jd_summary":"综合拷打","core_requirements":["缓存一致性"],"questions":[{"title":"结合高并发场景深挖缓存一致性与底层原理","topic":"八股联动","section":"综合联动","answer":"先分析读写并发冲突，再给兜底方案。","followups":[{"q":"延时双删失败怎么兜底？","a":"订阅 binlog 异步重试。"}],"related_ids":["BG2","FAKE-999","BG1"],"jd_requirement":"高并发缓存","reason":"联动两道核心八股"}]}
        ```
        """
        let genPaper = try store.importExternalTargetedMemorization(
            generationMode: .aiGenerate, rawResponse: genReply,
            company: "美团", role: "后端", jobDescription: "熟悉高并发缓存与分布式架构",
            requirement: "一道题联动多道八股深挖", pool: .all,
            projects: ["p1"], sections: ["八股"], maxCount: 6
        )
        #expect(genPaper.sourceMode == "ai_generate")
        #expect(genPaper.isAIGenerated)
        #expect(genPaper.isJDTargeted)
        #expect(genPaper.questions.map(\.id) == ["AI-01"])
        #expect(genPaper.questions.first?.raw.strings("related_ids") == ["BG2", "BG1"])
        #expect(genPaper.questions.first?.followups.count == 1)
        let genExported = try String(contentsOf: #require(store.dailyMemorizationURL()), encoding: .utf8)
        #expect(genExported.contains("AI 联动试卷"))
        #expect(genExported.contains("联动原题：BG2、BG1"))

        // Reopened external import without JD/requirement, with default bankSelect mode & smaller maxCount, auto-detects aiGenerate without truncating
        let reopenedReply = "\u{FEFF}" + """
        {"paper_title":"重进导入联动卷","jd_summary":"自动识别","core_requirements":["缓存"],"questions":[{"title":"联动题一","topic":"缓存","section":"综合联动","answer":"回答一","followups":[{"q":"追问一","a":"答案一"}],"related_ids":["BG2"]},{"title":"联动题二","topic":"锁","section":"综合联动","answer":"回答二","followups":[],"related_ids":["BG1"]}],"gaps":[]}
        """
        let reopenedPaper = try store.importExternalTargetedMemorization(
            generationMode: .bankSelect, rawResponse: reopenedReply,
            role: "后端", jobDescription: "", requirement: "", pool: .all,
            projects: [], sections: [], maxCount: 1
        )
        #expect(reopenedPaper.sourceMode == "ai_generate")
        #expect(reopenedPaper.displayTitle == "重进导入联动卷")
        #expect(reopenedPaper.questions.map(\.id) == ["AI-01", "AI-02"])

        // Pure JSON receipt file with UTF-8 BOM parses directly as structuredJSON
        let bomReceipt = "\u{FEFF}{\"company\":\"字节跳动\",\"role\":\"后端\",\"round\":\"技术一面\",\"overall_score\":86,\"summary\":\"表现稳健\",\"questions\":[{\"title\":\"Redis缓存\",\"score\":85}]}"
        let parsedReceipt = FreeAIInterviewReceiptParser.parse(from: bomReceipt)
        #expect(parsedReceipt.format == .structuredJSON)
        #expect(parsedReceipt.company == "字节跳动")
        #expect(parsedReceipt.summary?.overallScore == 86)

        // Deleting BG2 must preserve personal interview standalone item while clearing its link
        if let bg2 = store.questions.first(where: { $0.id == "BG2" }) {
            try store.deleteQuestion(bg2)
            let refreshedPI = store.personalInterviews.first { $0.id == created.id }
            #expect(refreshedPI?.items.count == 2)
            #expect(refreshedPI?.items[0].linkedQuestionIDs.isEmpty == true)
        }
    }
}

@Suite(.serialized)
struct InterviewSecretVaultTests {
    private final class MockStore: @unchecked Sendable {
        var items: [String: Data] = [:]
        var readAccounts: [String] = []
        var denyVault = false
        var backend: InterviewSecret.KeychainBackend {
            InterviewSecret.KeychainBackend(
                read: { _, account in
                    self.readAccounts.append(account)
                    if self.denyVault && account == InterviewSecret.vaultAccount {
                        return (errSecAuthFailed, nil)
                    }
                    if let d = self.items[account] { return (errSecSuccess, d) }
                    return (errSecItemNotFound, nil)
                },
                delete: { _, account in
                    self.items.removeValue(forKey: account)
                    return errSecSuccess
                },
                add: { _, account, data in
                    self.items[account] = data
                    return errSecSuccess
                }
            )
        }
    }

    @Test func consolidatesSecretsIntoSingleVaultAndSkipsUnsavedProbes() throws {
        let suite = "InterviewSecretVaultTests.\(UUID().uuidString)"
        let defs = try #require(UserDefaults(suiteName: suite))
        let mock = MockStore()
        InterviewSecret.configureForTesting(backend: mock.backend, defaults: defs)
        defer { InterviewSecret.resetToLiveForTesting(); defs.removePersistentDomain(forName: suite) }

        try InterviewSecret.save("pass-1", account: "sync.passphrase")
        try InterviewSecret.save("webdav-2", account: "sync.webdav.password")
        try InterviewSecret.save("sk-ai-3", account: InterviewSecret.defaultAccount)
        #expect(Set(mock.items.keys) == [InterviewSecret.vaultAccount])

        // Simulate app restart (empty RAM cache, persisted UserDefaults + single Keychain vault)
        mock.readAccounts.removeAll()
        InterviewSecret.configureForTesting(backend: mock.backend, defaults: defs)
        #expect(InterviewSecret.load(account: "sync.passphrase") == "pass-1")
        #expect(InterviewSecret.load(account: "sync.webdav.password") == "webdav-2")
        #expect(InterviewSecret.load(account: "sync.recoveryKey") == "")
        #expect(InterviewSecret.load(account: InterviewSecret.defaultAccount) == "sk-ai-3")
        // Entire launch + AI load performs ONLY ONE Keychain read!
        #expect(mock.readAccounts == [InterviewSecret.vaultAccount])
    }

    @Test func migratesLegacyItemAndDoesNotLoopOrClobberOnDenial() throws {
        let suite = "InterviewSecretVaultTests.\(UUID().uuidString)"
        let defs = try #require(UserDefaults(suiteName: suite))
        let mock = MockStore()
        mock.items["sync.passphrase"] = Data("legacy-secret".utf8)
        defs.set(true, forKey: "interview.ai.keyStored.sync.passphrase")
        InterviewSecret.configureForTesting(backend: mock.backend, defaults: defs)
        defer { InterviewSecret.resetToLiveForTesting(); defs.removePersistentDomain(forName: suite) }

        #expect(InterviewSecret.load(account: "sync.passphrase") == "legacy-secret")
        #expect(mock.items["sync.passphrase"] == nil)
        #expect(mock.items[InterviewSecret.vaultAccount] != nil)

        // Simulate restart where user denies vault access: no repeated prompts, and save refuses clobbering
        mock.denyVault = true
        mock.readAccounts.removeAll()
        InterviewSecret.configureForTesting(backend: mock.backend, defaults: defs)
        #expect(InterviewSecret.load(account: "sync.passphrase") == "")
        #expect(InterviewSecret.load(account: "sync.passphrase") == "")
        #expect(mock.readAccounts == [InterviewSecret.vaultAccount, "sync.passphrase"])
        #expect(throws: InterviewError.self) {
            try InterviewSecret.save("sk-new", account: InterviewSecret.defaultAccount)
        }
    }

    @Test func detailTabKeepAliveCoversAllTabKindsWithoutDuplicates() {
        let pi: InterviewDetailTab = .personalInterview("pi-1")
        let q: InterviewDetailTab = .question("NA-001")
        let doc: InterviewDetailTab = .projectDoc("doc-1")
        let expDoc: InterviewDetailTab = .experienceDoc("exp-1")
        let ext: InterviewDetailTab = .externalInterview("ext-1")
        let resume: InterviewDetailTab = .resume("res-1")

        let live = InterviewDetailTab.liveTabs(
            openTabs: [pi, q, doc, expDoc, ext],
            currentTab: q,
            replacedOldTab: resume
        )
        #expect(live == [pi, q, doc, expDoc, ext, resume])

        // Closing a tab removes it from liveTabs while keeping remaining tabs alive.
        let afterClose = InterviewDetailTab.liveTabs(
            openTabs: [pi, doc],
            currentTab: pi,
            replacedOldTab: nil
        )
        #expect(afterClose == [pi, doc])
    }

    @MainActor @Test func createPersonalInterviewAllowsRawTextOnlyAndUpdatesRawText() throws {
        let f = try InterviewFixture()
        defer { f.remove() }
        let prefs = UserDefaults(suiteName: "PersonalRawOnly-\(UUID().uuidString)")!
        let store = InterviewStore(preferences: prefs)
        store.connect(f.root)

        // Completely empty items + rawText + notes must still be rejected.
        #expect(throws: InterviewError.self) {
            try store.createPersonalInterview(
                company: "优游信息科技",
                role: "开发工程师",
                round: "一面",
                date: "2026-12-26",
                result: "通过",
                notes: "   ",
                rawText: "  ",
                items: []
            )
        }

        // Raw-text-only record (no extracted items) succeeds and persists cleanly.
        let saved = try store.createPersonalInterview(
            company: "优游信息科技",
            role: "开发工程师",
            round: "一面",
            date: "2026-12-26",
            result: "通过",
            notes: "",
            rawText: "纯闲聊，就不用记录了",
            items: []
        )
        #expect(saved.items.isEmpty)
        #expect(saved.rawText == "纯闲聊，就不用记录了")

        let stored = try #require(store.personalInterviews.first(where: { $0.id == saved.id }))
        try store.updatePersonalInterview(
            stored,
            company: stored.company,
            role: stored.role,
            round: stored.round,
            date: stored.date,
            result: stored.result,
            notes: "氛围不错",
            rawText: "纯闲聊，约了二面"
        )
        let updated = try #require(store.personalInterviews.first(where: { $0.id == saved.id }))
        #expect(updated.rawText == "纯闲聊，约了二面")
        #expect(updated.notes == "氛围不错")
    }

    @Test func aiGenerateRelevanceRankingChineseBigramsSkipCatalogAndStage1() async throws {
        // 1. Pure Chinese JD + unrelated project/personal-seen questions: relevant general questions must rank ahead of unrelated project/personal-seen items
        let rel1 = InterviewQuestion(raw: [
            "id": .string("BG-SYNC"), "section": .string("八股"), "topic": .string("分布式/数据同步"),
            "title": .string("增量数据同步与车云实时传输如何保障低延迟与可靠性？"),
            "answer": .string("通过 WebSocket 长连接与增量版本号实现浏览器实时推送。"),
        ])
        let rel2 = InterviewQuestion(raw: [
            "id": .string("BG-SCHED"), "section": .string("八股"), "topic": .string("分布式/调度"),
            "title": .string("任务调度分配与版本流转状态机如何设计？"),
            "answer": .string("基于有向无环图调度与版本比对。"),
        ])
        let falseGo = InterviewQuestion(raw: [
            "id": .string("BG-ALGO"), "section": .string("八股"), "topic": .string("算法基础"),
            "title": .string("MongoDB 与 algorithm 常见索引对比"),
            "answer": .string("讨论 mongo 存储结构。"),
        ])
        let trueGo = InterviewQuestion(raw: [
            "id": .string("BG-GO"), "section": .string("八股"), "topic": .string("Go/并发"),
            "title": .string("Go 协程调度与高并发链路优化"),
            "answer": .string("GMP 模型与 channel 背压控制。"),
        ])
        let unrelatedProj = InterviewQuestion(raw: [
            "id": .string("PR-OLD"), "section": .string("项目"), "project_id": .string("p1"),
            "topic": .string("电商/秒杀"), "title": .string("秒杀系统如何防止库存超卖？"),
            "answer": .string("使用 Lua 扣减库存。"), "personal_seen_in": .strings(["一面", "二面"]),
        ])
        var filler: [InterviewQuestion] = [unrelatedProj, falseGo, trueGo, rel1, rel2]
        for i in 1...70 {
            let topic = i <= 35 ? "JVM/垃圾回收" : "前端/CSS布局"
            filler.append(InterviewQuestion(raw: [
                "id": .string(String(format: "NOISE-%02d", i)), "section": .string("八股"), "topic": .string(topic),
                "title": .string("无关题目 \(i) 关于 \(topic)"),
                "answer": .string(i == 1 ? "JDK 8 版本下的分代回收机制。" : "探讨分代回收与盒模型排版细节。"),
                "personal_seen_in": i <= 10 ? .strings(["旧面经"]) : .strings([]),
            ]))
        }
        let project: InterviewRecord = [
            "id": .string("p1"), "name": .string("实时消息平台"),
            "stacks": .strings(["Go", "Redis", "Kafka"]),
            "summary": .string("负责长连接推送与高并发消息链路"),
        ]
        let jd = "参与地图采建制发验全链路开发，负责建图调度、发版流转与版本管理；参与动态图层服务与增量数据同步；参与车云实时链路与浏览器实时数据传输，熟悉 Go。"
        let ranked = InterviewJDMemorizationSelector.rankReferencePoolDetailed(
            eligible: filler, jd: jd, requirement: "围绕岗位职责扩充知识", role: "地图平台研发实习生",
            company: "新石器慧通", entityOverview: "- 项目：实时消息平台（技术栈:Go, Redis）",
            limit: InterviewJDMemorizationSelector.generateReferenceLimit
        )
        let topIDs = ranked.references.prefix(3).map(\.id)
        #expect(topIDs.contains("BG-SYNC"))
        #expect(topIDs.contains("BG-SCHED"))
        #expect(topIDs.contains("BG-GO"))
        #expect(!topIDs.contains("PR-OLD"))
        #expect(!topIDs.contains("BG-ALGO"))
        #expect(ranked.references.count <= 26) // Noise cutoff avoids dumping 70 unrelated questions
        #expect(ranked.matchedCount == 3) // Stray 1-bigram body hit in NOISE-01 must not count as high relevance

        // 2. skipQuestionCatalog ("不参考") works with empty sections/questions and omits catalog
        let skipInput = InterviewJDSelectionInput(
            company: "新石器慧通", role: "地图平台研发实习生", jobDescription: jd,
            customRequirement: "岗位业务扩充，不出八股", projects: [project], experiences: [],
            questions: filler, selectedProjects: ["p1"], selectedSections: [],
            maxCount: 6, selectionKind: .custom, generationMode: .aiGenerate,
            skipQuestionCatalog: true
        )
        let skipBuilt = try InterviewJDMemorizationSelector.buildExternalPrompt(input: skipInput)
        #expect(skipBuilt.candidateCount == 0)
        #expect(skipBuilt.matchedCount == 0)
        #expect(skipBuilt.prompt.contains("实时消息平台"))
        #expect(skipBuilt.prompt.contains("未附带知识库原题目录"))
        #expect(!skipBuilt.prompt.contains("[NOISE-01]"))

        // 3. Direct-AI aiGenerate triggers Stage 1 semantic filter (> 60 eligible) and still generates when Stage 1 picks []
        actor Recorder {
            var calls = 0
            var payloads: [String] = []
            func record(_ p: String) -> Int {
                calls += 1
                payloads.append(p)
                return calls
            }
        }
        let rec = Recorder()
        let directInput = InterviewJDSelectionInput(
            company: "新石器慧通", role: "地图平台研发实习生", jobDescription: jd,
            customRequirement: "围绕岗位职责原创场景题", projects: [project], experiences: [],
            questions: filler, selectedProjects: ["p1"], selectedSections: ["项目", "八股"],
            maxCount: 2, selectionKind: .custom, generationMode: .aiGenerate
        )
        let directRes = try await InterviewJDMemorizationSelector.select(input: directInput) { _, payload in
            let idx = await rec.record(payload)
            if idx == 1 {
                return #"{"jd_summary":"地图平台与车云实时链路","core_requirements":["车云实时传输","动态图层增量同步"],"excluded_stacks":["JVM","CSS"],"selected_groups":[],"keywords":["实时传输","增量同步","Go"]}"#
            }
            return #"{"paper_title":"地图平台岗位专题","jd_summary":"聚焦车云实时链路与增量同步","core_requirements":["车云实时传输"],"questions":[{"title":"车端到云端再到浏览器的实时地图推送链路如何设计？","topic":"车云实时链路×Go","section":"岗位专题","answer":"我会按接入网关、增量订阅和断线补推三层来设计。","followups":[{"q":"弱网断线重连怎么保证增量不丢？","a":"基于单调递增版本号做断点增量拉取。"}],"related_ids":[],"score":96,"jd_requirement":"车云实时链路","reason":"直接命中岗位核心职责"}],"gaps":[]}"#
        }
        let callCount = await rec.calls
        let stage2Payload = await rec.payloads.last ?? ""
        #expect(callCount == 2)
        #expect(directRes.questionIDs == ["AI-01"])
        #expect(stage2Payload.contains("车云实时传输"))
        #expect(!stage2Payload.contains("[NOISE-01]"))
    }

    @MainActor @Test func externalInterviewPracticeCountPersistsAndClampsAtZero() async throws {
        let f = try InterviewFixture()
        defer { f.remove() }
        let rawDir = f.root.appendingPathComponent("面经/原文", isDirectory: true)
        let recDir = f.root.appendingPathComponent("面经/导入记录", isDirectory: true)
        try FileManager.default.createDirectory(at: rawDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recDir, withIntermediateDirectories: true)
        try "1. 自我介绍\n2. MySQL 索引".write(to: rawDir.appendingPathComponent("shopee.md"), atomically: true, encoding: .utf8)
        let recJSON = """
        {"workflow_version":2,"source":{"name":"2026-12 Shopee 一面","company":"Shopee","role":"后端","round":"一面","interview_date":"2026-12","kind":"interview","raw_file":"面经/原文/shopee.md"},"question_ids":["BG1"],"coverage":[],"reviews":[]}
        """
        try Data(recJSON.utf8).write(to: recDir.appendingPathComponent("shopee-1.json"))

        let store = InterviewStore(preferences: UserDefaults(suiteName: "ExtPractice-\(UUID().uuidString)")!)
        store.connect(f.root)
        for _ in 0..<50 where store.externalInterviews.isEmpty {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.externalInterviews.first?.id == "shopee-1")
        #expect(store.externalInterviews.first?.practiceCount == 0)

        let c1 = try store.adjustExternalInterviewPracticeCount(id: "shopee-1", delta: 1)
        let c2 = try store.adjustExternalInterviewPracticeCount(id: "shopee-1", delta: 1)
        #expect(c1 == 1 && c2 == 2)
        #expect(store.externalInterviews.first?.practiceCount == 2)

        // Reload from disk preserves practice_count and original fields
        let reloaded = ExternalInterviewLoader.loadAll(from: f.root)
        #expect(reloaded.first?.practiceCount == 2)
        #expect(reloaded.first?.company == "Shopee")
        #expect(reloaded.first?.linkedQuestionIDs == ["BG1"])

        // Decrementing below 0 clamps at 0 and omits practice_count cleanly
        _ = try store.adjustExternalInterviewPracticeCount(id: "shopee-1", delta: -1)
        let c0 = try store.adjustExternalInterviewPracticeCount(id: "shopee-1", delta: -5)
        #expect(c0 == 0)
        #expect(ExternalInterviewLoader.loadAll(from: f.root).first?.practiceCount == 0)
    }

    @Test func detailTabDragDetachHysteresisAndReorderLogic() {
        let bar = NSRect(x: 400, y: 700, width: 500, height: 36)

        // Inside or slightly outside the tab bar stays in reorder mode.
        #expect(!InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 520, y: 718), tabBarRect: bar, wasDetached: false))
        #expect(!InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 520, y: 675), tabBarRect: bar, wasDetached: false))
        #expect(!InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 940, y: 718), tabBarRect: bar, wasDetached: false))

        // Dragging clearly below, above, or past horizontal bounds triggers detach.
        #expect(InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 520, y: 660), tabBarRect: bar, wasDetached: false))
        #expect(InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 520, y: 770), tabBarRect: bar, wasDetached: false))
        #expect(InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 960, y: 718), tabBarRect: bar, wasDetached: false))

        // Hysteresis: once detached, hovering at 20pt outside still stays detached until entering <= 14pt.
        #expect(InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 520, y: 680), tabBarRect: bar, wasDetached: true))
        #expect(!InterviewTabDragLogic.shouldDetach(cursor: NSPoint(x: 520, y: 690), tabBarRect: bar, wasDetached: true))

        // Reorder calculation across varying tab widths.
        let a: InterviewDetailTab = .question("Q1")
        let b: InterviewDetailTab = .externalInterview("E1")
        let c: InterviewDetailTab = .projectDoc("D1")
        let tabs = [a, b, c]
        let frames: [InterviewDetailTab: CGRect] = [
            a: CGRect(x: 10, y: 5, width: 60, height: 26),   // midX 40
            b: CGRect(x: 74, y: 5, width: 160, height: 26),  // midX 154
            c: CGRect(x: 238, y: 5, width: 100, height: 26)  // midX 288
        ]

        #expect(InterviewTabDragLogic.reorderDestination(for: a, cursorX: 120, tabs: tabs, frames: frames) == nil)
        let moveRight1 = InterviewTabDragLogic.reorderDestination(for: a, cursorX: 160, tabs: tabs, frames: frames)
        #expect(moveRight1?.from == 0 && moveRight1?.to == 2)
        let moveRight2 = InterviewTabDragLogic.reorderDestination(for: a, cursorX: 300, tabs: tabs, frames: frames)
        #expect(moveRight2?.from == 0 && moveRight2?.to == 3)
        let moveLeft = InterviewTabDragLogic.reorderDestination(for: c, cursorX: 150, tabs: tabs, frames: frames)
        #expect(moveLeft?.from == 2 && moveLeft?.to == 1)
    }

    @Test func detailWindowGeometryClampsDropPointsWithinVisibleScreen() {
        let visible = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = InterviewDetailWindowGeometry.defaultSize(for: .externalInterview("ext-1"))

        let centered = InterviewDetailWindowGeometry.frame(
            forDropPoint: NSPoint(x: 720, y: 800),
            size: size,
            visibleFrame: visible
        )
        #expect(centered.width == size.width)
        #expect(centered.height == size.height)
        #expect(abs(centered.midX - 720) < 1)
        #expect(centered.minX >= 16 && centered.maxX <= 1424)
        #expect(centered.minY >= 16 && centered.maxY <= 884)

        // Dropping near bottom-right corner clamps cleanly inside visible bounds.
        let clamped = InterviewDetailWindowGeometry.frame(
            forDropPoint: NSPoint(x: 1435, y: 20),
            size: InterviewDetailWindowGeometry.defaultSize(for: .projectDoc("doc-1")),
            visibleFrame: visible
        )
        #expect(clamped.maxX <= visible.maxX - 16)
        #expect(clamped.minY >= visible.minY + 16)
        #expect(clamped.minX >= visible.minX + 16)
        #expect(clamped.maxY <= visible.maxY - 16)
    }

    @MainActor @Test func detailWindowManagerOpensDeduplicatesAndFloatsAboveMainWhileActive() throws {
        let f = try InterviewFixture()
        defer { f.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: "DetachedWin-\(UUID().uuidString)")!)
        store.connect(f.root)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("w2o-det-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        _ = NSApplication.shared
        let quota = QuotaStore(storageURL: tempDir.appendingPathComponent("workspace.json"), preferences: nil)
        let noteStore = QuickNoteStore(storageURL: tempDir.appendingPathComponent("notes.json"))
        let noteWindows = QuickNoteWindowManager()

        let center = NotificationCenter()
        let coordinator = SecondaryWindowLevelCoordinator(notificationCenter: center, isAppActive: { true }, allWindows: { [] })
        let main = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        main.isReleasedWhenClosed = false
        defer { main.close() }
        coordinator.registerMainWindow(main)

        let manager = InterviewDetailWindowManager(levelCoordinator: coordinator)
        defer { manager.closeAllWindows() }

        let qTab: InterviewDetailTab = .question("BG1")
        let extTab: InterviewDetailTab = .externalInterview("ext-1")
        manager.openWindow(for: qTab, dropScreenPoint: NSPoint(x: 600, y: 600), store: store, quota: quota, noteStore: noteStore, noteWindows: noteWindows)
        manager.openWindow(for: qTab, dropScreenPoint: NSPoint(x: 640, y: 580), store: store, quota: quota, noteStore: noteStore, noteWindows: noteWindows)
        manager.openWindow(for: extTab, dropScreenPoint: nil, store: store, quota: quota, noteStore: noteStore, noteWindows: noteWindows)

        #expect(manager.openTabs == [qTab, extTab])
        #expect(manager.isOpen(qTab))
        #expect(manager.isOpen(extTab))

        let detachedWindows = (NSApp?.windows ?? []).filter { $0 !== main && $0.title == qTab.metadata(in: store).title }
        #expect(detachedWindows.count == 1)
        #expect(detachedWindows.first?.level == .floating)
        #expect(main.level == .normal)

        // Switching away from Way2Offer drops detached windows back to normal level.
        center.post(name: NSApplication.didResignActiveNotification, object: nil)
        #expect(detachedWindows.first?.level == .normal)
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        #expect(detachedWindows.first?.level == .floating)

        manager.closeWindow(for: qTab)
        #expect(!manager.isOpen(qTab))
        #expect(manager.openTabs == [extTab])

        manager.closeAllWindows()
        #expect(manager.openTabs.isEmpty)
    }

    @MainActor @Test func detailWindowSupportsStripCollapseAndDockBack() throws {
        let f = try InterviewFixture()
        defer { f.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: "DetachedDock-\(UUID().uuidString)")!)
        store.connect(f.root)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("w2o-dock-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        _ = NSApplication.shared
        let quota = QuotaStore(storageURL: tempDir.appendingPathComponent("workspace.json"), preferences: nil)
        let noteStore = QuickNoteStore(storageURL: tempDir.appendingPathComponent("notes.json"))
        let noteWindows = QuickNoteWindowManager()

        let manager = InterviewDetailWindowManager()
        defer { manager.closeAllWindows() }

        // Dock zone & insertion index geometry checks.
        let zone = NSRect(x: 400, y: 760, width: 600, height: 36)
        #expect(InterviewTabDragLogic.isInsideDockZone(cursor: NSPoint(x: 500, y: 775), dockZoneRect: zone))
        #expect(InterviewTabDragLogic.isInsideDockZone(cursor: NSPoint(x: 500, y: 745), dockZoneRect: zone))
        #expect(!InterviewTabDragLogic.isInsideDockZone(cursor: NSPoint(x: 500, y: 710), dockZoneRect: zone))

        let t1: InterviewDetailTab = .question("Q1")
        let t2: InterviewDetailTab = .externalInterview("E1")
        let frames: [InterviewDetailTab: CGRect] = [
            t1: CGRect(x: 10, y: 5, width: 100, height: 26),  // midX 60
            t2: CGRect(x: 114, y: 5, width: 100, height: 26)  // midX 164
        ]
        #expect(InterviewTabDragLogic.dockInsertionIndex(cursorX: 30, tabs: [t1, t2], frames: frames) == 0)
        #expect(InterviewTabDragLogic.dockInsertionIndex(cursorX: 100, tabs: [t1, t2], frames: frames) == 1)
        #expect(InterviewTabDragLogic.dockInsertionIndex(cursorX: 200, tabs: [t1, t2], frames: frames) == 2)
        #expect(InterviewTabDragLogic.dockInsertionIndex(cursorX: 50, tabs: [], frames: [:]) == 0)

        // Open detached doc window, collapse via miniaturize -> 40pt strip, expand via zoom -> restores height.
        let docTab: InterviewDetailTab = .projectDoc("doc-1")
        manager.openWindow(for: docTab, dropScreenPoint: NSPoint(x: 700, y: 700), initialScrollY: 120, store: store, quota: quota, noteStore: noteStore, noteWindows: noteWindows)
        manager.updateDocScrollY(for: docTab, scrollY: 480)

        let win = (NSApp?.windows ?? []).first { $0.title == docTab.metadata(in: store).title }
        #expect(win != nil)
        let originalMaxY = win?.frame.maxY ?? 0
        let originalHeight = win?.frame.height ?? 0
        #expect(originalHeight >= InterviewDetailWindowGeometry.minSize.height)

        win?.miniaturize(nil)
        #expect(manager.isCollapsed(docTab))
        #expect(abs((win?.frame.height ?? 0) - InterviewDetailWindowGeometry.collapsedHeight) < 1)
        #expect(abs((win?.frame.maxY ?? 0) - originalMaxY) < 2)

        win?.zoom(nil)
        #expect(!manager.isCollapsed(docTab))
        #expect((win?.frame.height ?? 0) >= InterviewDetailWindowGeometry.minSize.height)

        // Dock back delivers tab, insertion index, and latest scrollY, then closes detached window.
        var docked: (tab: InterviewDetailTab, index: Int?, scrollY: Double)?
        manager.dockTarget = InterviewDetailDockTarget(
            dockZoneScreenRect: { zone },
            insertionIndex: { _ in 1 },
            onDock: { tab, idx, scrollY in docked = (tab, idx, scrollY) }
        )
        manager.dockBack(tab: docTab, insertIndex: 1)
        #expect(docked?.tab == docTab)
        #expect(docked?.index == 1)
        #expect(docked?.scrollY == 480)
        #expect(!manager.isOpen(docTab))
        #expect(!manager.isCollapsed(docTab))
    }

    @MainActor @Test func focusModeKeyMonitorOnlyDefersToEditableTextResponders() {
        let editableTV = NSTextView()
        editableTV.isEditable = true
        let readOnlyTV = NSTextView()
        readOnlyTV.isEditable = false

        let editableTF = NSTextField()
        editableTF.isEditable = true
        let readOnlyTF = NSTextField(labelWithString: "readonly")
        readOnlyTF.isEditable = false

        #expect(FocusModeKeyMonitor.shouldDeferPlainKey(to: editableTV))
        #expect(!FocusModeKeyMonitor.shouldDeferPlainKey(to: readOnlyTV))
        #expect(FocusModeKeyMonitor.shouldDeferPlainKey(to: editableTF))
        #expect(!FocusModeKeyMonitor.shouldDeferPlainKey(to: readOnlyTF))
        #expect(!FocusModeKeyMonitor.shouldDeferPlainKey(to: nil))
    }

    @MainActor @Test func detachedWindowPreservesBodyViewInstanceAndFrameAcrossCollapseAndExpand() throws {
        let f = try InterviewFixture()
        defer { f.remove() }
        let store = InterviewStore(preferences: UserDefaults(suiteName: "DetachedPreserve-\(UUID().uuidString)")!)
        store.connect(f.root)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("w2o-preserve-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        _ = NSApplication.shared
        let quota = QuotaStore(storageURL: tempDir.appendingPathComponent("workspace.json"), preferences: nil)
        let noteStore = QuickNoteStore(storageURL: tempDir.appendingPathComponent("notes.json"))
        let noteWindows = QuickNoteWindowManager()
        let manager = InterviewDetailWindowManager()
        defer { manager.closeAllWindows() }

        let tab: InterviewDetailTab = .resume("res-1")
        manager.openWindow(for: tab, dropScreenPoint: NSPoint(x: 680, y: 680), store: store, quota: quota, noteStore: noteStore, noteWindows: noteWindows)
        let win = (NSApp?.windows ?? []).first { $0.contentView is DetachedDetailContainerView }
        let container = win?.contentView as? DetachedDetailContainerView
        #expect(container != nil)
        let bodyBefore = container?.bodyView
        let frameBefore = container?.bodyView.frame ?? .zero
        #expect(frameBefore.height > 300)
        #expect(container?.bodyView.isHidden == false)

        // Collapse to 40pt strip: bodyView stays mounted, hidden, and frozen at its pre-collapse frame.
        win?.miniaturize(nil)
        #expect(manager.isCollapsed(tab))
        #expect(container?.bodyView === bodyBefore)
        #expect(container?.bodyView.isHidden == true)
        #expect(container?.bodyView.frame == frameBefore)

        // Expand back: exact same bodyView instance is revealed at full size with zero recreation.
        win?.zoom(nil)
        #expect(!manager.isCollapsed(tab))
        #expect(container?.bodyView === bodyBefore)
        #expect(container?.bodyView.isHidden == false)
        #expect(abs((container?.bodyView.frame.height ?? 0) - frameBefore.height) < 2)
    }
}
