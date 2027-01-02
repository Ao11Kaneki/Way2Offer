import Foundation

struct InterviewEngine {
    let questions: [InterviewQuestion]
    let sessions: [InterviewSession]
    let config: InterviewRecord
    let allowedQuestionIDs: Set<String>?
    let history: [String: InterviewPractice]
    init(questions: [InterviewQuestion], sessions: [InterviewSession], config: InterviewRecord, allowedQuestionIDs: Set<String>? = nil) {
        self.questions = questions; self.sessions = sessions; self.config = config; self.allowedQuestionIDs = allowedQuestionIDs
        history = Self.makeHistory(sessions)
    }
    private static func makeHistory(_ sessions: [InterviewSession]) -> [String: InterviewPractice] {
        var result: [String: InterviewPractice] = [:]
        for s in sessions {
            for e in s.events where !e.questionID.isEmpty {
                result[e.questionID, default: InterviewPractice()].asked += 1
                if e.countsTowardScore || e.disposition == "known" || e.disposition == "vague", let d = InterviewClock.parse(e.raw.text("assessed_at", e.raw.text("asked_at"))) {
                    result[e.questionID, default: InterviewPractice()].records.append((d, e.countsTowardScore ? e.score : nil, e.reviewScore))
                }
            }
        }
        for id in Array(result.keys) { result[id]!.records.sort { $0.date < $1.date } }
        return result
    }
    static func interval(_ records: [(date: Date, score: Int?, reviewScore: Int?)]) -> Int {
        let intervals = [1, 3, 7, 14, 30]
        var step = 0
        for r in records { step = (r.reviewScore ?? 0) >= 80 ? min(step + 1, 4) : 0 }
        return (records.last?.reviewScore ?? 0) < 60 ? 1 : intervals[step]
    }
    func due(on date: Date = Date()) -> [(id: String, date: Date, score: Int)] {
        let today = InterviewClock.calendar.startOfDay(for: date)
        let activeIDs = Set(questions.filter { !$0.isDeprecated }.map(\.id))
        return history.compactMap { id, h -> (String, Date, Int)? in
            guard activeIDs.contains(id),
                  allowedQuestionIDs == nil || allowedQuestionIDs!.contains(id),
                  let last = h.records.last,
                  let next = InterviewClock.calendar.date(byAdding: .day, value: Self.interval(h.records), to: InterviewClock.calendar.startOfDay(for: last.date)), next <= today else { return nil }
            return (id, next, last.reviewScore ?? 0)
        }.sorted { a, b in a.1 != b.1 ? a.1 < b.1 : (a.2 != b.2 ? a.2 < b.2 : a.0 < b.0) }
    }
    func eligible(projects: [String], experiences: [String]? = nil, sections: [String], includeAlgorithms: Bool = false) -> [InterviewQuestion] {
        questions.filter {
            !$0.isDeprecated
                && (allowedQuestionIDs == nil || allowedQuestionIDs!.contains($0.id))
                && (includeAlgorithms || !$0.isAlgorithm)
                && $0.prepared
                && sections.contains($0.section)
                && ($0.section != "项目" || projects.contains($0.project))
                && ($0.section != "实习/正职" || experiences == nil || experiences!.contains($0.experience))
        }
    }
    private func rotate(_ groups: [[InterviewQuestion]], limit: Int) -> [InterviewQuestion] {
        var buckets = groups; var result: [InterviewQuestion] = []
        while result.count < limit {
            var progress = false
            for i in buckets.indices where !buckets[i].isEmpty && result.count < limit {
                result.append(buckets[i].removeFirst()); progress = true
            }
            if !progress { break }
        }
        return result
    }
    func makePlan(role: String, projects: [String], experiences: [String]? = nil, sections: [String], date: Date = Date(), total: Int = 24, reviews: Int = 8, newCount: Int? = nil, ratio: Double? = nil, avoid: Set<String> = [], includeAlgorithms: Bool = false, allowRecycle: Bool = false) -> InterviewPlan {
        let pool = eligible(projects: projects, experiences: experiences, sections: sections, includeAlgorithms: includeAlgorithms)
        let allowed = Set(pool.map(\.id)); let h = history
        let reviewIDs = Array(due(on: date).filter { allowed.contains($0.id) }.prefix(max(0, reviews))).map(\.id)
        let reviewSet = Set(reviewIDs)
        let count = max(0, newCount ?? (total - reviewIDs.count))
        let hasPractical = sections.contains("项目") || sections.contains("实习/正职")
        let practicalCount: Int
        if !hasPractical || count == 0 {
            practicalCount = 0
        } else if let ratio, ratio <= 0 {
            practicalCount = 0
        } else {
            practicalCount = min(count, max(1, Int((Double(count) * (ratio ?? 0.5)).rounded(.toNearestOrEven))))
        }
        var fresh = pool.filter { h[$0.id]?.records.isEmpty != false && !reviewSet.contains($0.id) }
        // Direct memorization enables pool recycling when every eligible question has already been practiced.
        if allowRecycle && fresh.count < count {
            let freshSet = Set(fresh.map(\.id))
            let recycled = pool.filter { !reviewSet.contains($0.id) && !freshSet.contains($0.id) }.sorted { a, b in
                let la = h[a.id]?.records.last
                let lb = h[b.id]?.records.last
                let da = la?.date ?? .distantPast
                let db = lb?.date ?? .distantPast
                if da != db { return da < db }
                return (la?.reviewScore ?? 0) < (lb?.reviewScore ?? 0)
            }
            fresh.append(contentsOf: recycled)
        }
        // Direct-memorize runs don't feed the practice history, so earlier sittings
        // are pushed behind unseen questions while still allowing fallback if the pool is small.
        if !avoid.isEmpty {
            let rotated = fresh.filter { !avoid.contains($0.id) }
            if rotated.count >= count { fresh = rotated }
            else { fresh = rotated + fresh.filter { avoid.contains($0.id) } }
        }
        func starred(_ rows: [InterviewQuestion]) -> [InterviewQuestion] {
            rows.enumerated().sorted { a, b in
                let aAvoid = avoid.contains(a.element.id)
                let bAvoid = avoid.contains(b.element.id)
                if aAvoid != bAvoid { return !aAvoid }
                if a.element.personalSeen != b.element.personalSeen { return a.element.personalSeen > b.element.personalSeen }
                if a.element.priority != b.element.priority { return a.element.priority }
                if a.element.seen != b.element.seen { return a.element.seen > b.element.seen }
                return a.offset < b.offset
            }.map(\.element)
        }
        let expIDs = experiences ?? Array(Set(fresh.filter(\.isExperience).map(\.experience))).sorted()
        let expBuckets = expIDs.map { eid in starred(fresh.filter { $0.isExperience && $0.experience == eid }) }.filter { !$0.isEmpty }
        let projBuckets = projects.map { pid in starred(fresh.filter { $0.section == "项目" && $0.project == pid }) }.filter { !$0.isEmpty }
        let misc = fresh.filter { !$0.isScopedEntity }
        let practicalRows = rotate(expBuckets + projBuckets, limit: max(practicalCount, count - misc.count))
        let expRows = practicalRows.filter(\.isExperience)
        let projectRows = practicalRows.filter { $0.section == "项目" }
        func byTopic(_ rows: [InterviewQuestion], limit: Int) -> [InterviewQuestion] {
            var topics: [String] = []
            for q in rows where !topics.contains(q.topic) { topics.append(q.topic) }
            return rotate(topics.map { topic in starred(rows.filter { $0.topic == topic }) }, limit: limit)
        }
        let miscCount = max(0, count - practicalRows.count)
        let miscRows = byTopic(misc, limit: miscCount)
        let byID = Dictionary(pool.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let reviewQuestions = reviewIDs.compactMap { byID[$0] }
        let items = Self.arrangeRealisticOrder(
            experienceFresh: expRows,
            projectFresh: projectRows,
            miscFresh: miscRows,
            reviews: reviewQuestions
        ).map(\.id)
        let practicalSummary = expRows.isEmpty ? "\(projectRows.count) 项目" : "\(expRows.count) 实习/正职 + \(projectRows.count) 项目"
        let title = "\(InterviewClock.day(date)) \(role)·\(items.count) 题（\(practicalSummary) + \(miscRows.count) 其他 + \(reviewIDs.count) 复述）"
        return InterviewPlan(id: InterviewClock.identifier() + "-plan", raw: ["title": .string(title), "items": .strings(items), "reviews": .strings(reviewIDs)])
    }

    /// Orders selected questions into realistic interview phases:
    /// 1) Internship / full-time experience deep-dive
    /// 2) Personal project deep-dive
    /// 3) Core fundamentals (lightly grouped by topic)
    /// 4) Business / scenario questions
    /// 5) Algorithms (when included in direct memorization)
    private static func arrangeRealisticOrder(
        experienceFresh: [InterviewQuestion],
        projectFresh: [InterviewQuestion],
        miscFresh: [InterviewQuestion],
        reviews: [InterviewQuestion]
    ) -> [InterviewQuestion] {
        let experienceStage = experienceFresh + reviews.filter(\.isExperience)
        let projectStage = projectFresh + reviews.filter { $0.section == "项目" }
        let fundamentalReviews = reviews.filter { $0.section == "八股" }
        let fundamentalFresh = miscFresh.filter { $0.section == "八股" }
        let fundamentalStage = clusterTopicsInPairs(fundamentalReviews + fundamentalFresh)
        let businessStage = reviews.filter { $0.section == "业务" } + miscFresh.filter { $0.section == "业务" }
        let algorithmStage = reviews.filter { $0.isAlgorithm } + miscFresh.filter { $0.isAlgorithm }
        let otherStage = (reviews + miscFresh).filter {
            !$0.isScopedEntity && $0.section != "八股" && $0.section != "业务" && !$0.isAlgorithm
        }
        return experienceStage + projectStage + fundamentalStage + businessStage + otherStage + algorithmStage
    }

    /// Groups up to 2 questions per topic consecutively so fundamentals feel like
    /// natural follow-up clusters rather than random topic-hopping.
    private static func clusterTopicsInPairs(_ rows: [InterviewQuestion]) -> [InterviewQuestion] {
        var topicOrder: [String] = []
        var buckets: [String: [InterviewQuestion]] = [:]
        for q in rows {
            if buckets[q.topic] == nil { topicOrder.append(q.topic) }
            buckets[q.topic, default: []].append(q)
        }
        var result: [InterviewQuestion] = []
        var progress = true
        while progress {
            progress = false
            for topic in topicOrder {
                guard var list = buckets[topic], !list.isEmpty else { continue }
                let take = min(2, list.count)
                result.append(contentsOf: list.prefix(take))
                list.removeFirst(take)
                buckets[topic] = list
                progress = true
            }
        }
        return result
    }
    func validate(_ plan: InterviewPlan, projects: [String], experiences: [String]? = nil, sections: [String], includeAlgorithms: Bool = false) throws {
        guard !plan.items.isEmpty, Set(plan.items).count == plan.items.count else { throw InterviewError.message("试卷为空或包含重复题目。") }
        let allowed = Set(eligible(projects: projects, experiences: experiences, sections: sections, includeAlgorithms: includeAlgorithms).map(\.id))
        let invalid = plan.items.filter { !allowed.contains($0) }
        guard invalid.isEmpty else { throw InterviewError.message("试卷有未备好答案或不在所选范围的题目：" + invalid.joined(separator: "、")) }
    }
    func next(_ session: InterviewSession, extra: Bool = false) throws -> InterviewQuestion {
        guard session.active, session.pending == nil else { throw InterviewError.message("请先提交回答，或标记「熟练」「不会」。") }
        let asked = Set(session.events.map(\.questionID)); let byID = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        if let plan = session.plan {
            if let id = plan.items.first(where: { !asked.contains($0) }) {
                guard let q = byID[id], q.prepared else { throw InterviewError.message("计划题目已缺失或答案未备好：\(id)") }; return q
            }
            if !extra { throw InterviewError.message("固定卷已问完，可以结束评分；继续练习请点击「追加一题」。") }
        }
        let cap = max(config.integer("questions_per_session", 24), session.plan?.items.count ?? 0)
        if !extra && session.events.filter({ !$0.isFollowup }).count >= cap { throw InterviewError.message("已达到本场题量，可以结束评分或追加一题。") }
        let expFilter: [String]? = session.raw["experience_ids"] != nil ? session.raw.strings("experience_ids") : nil
        var pool = eligible(projects: session.raw.strings("project_ids"), experiences: expFilter, sections: session.raw.strings("sections")).filter { !asked.contains($0.id) }
        let previous = sessions.filter { $0.id != session.id }.sorted { $0.raw.text("created_at") < $1.raw.text("created_at") }.suffix(max(0, config.integer("avoid_last_sessions", 1)))
        let avoid = Set(previous.flatMap { $0.events.map(\.questionID) })
        let remaining = pool.filter { !avoid.contains($0.id) }; if !remaining.isEmpty { pool = remaining }
        if session.raw.strings("sections").count > 1 {
            let pc = session.events.filter { $0.raw.text("section") == "项目" }.count
            let bc = session.events.filter { $0.raw.text("section") == "八股" }.count
            let preferred = pc < max(1, config.integer("project_share", 2)) * max(1, bc) ? "项目" : "八股"
            let group = pool.filter { $0.section == preferred }; if !group.isEmpty { pool = group }
        }
        let h = history
        func rank(_ q: InterviewQuestion) -> [Double] {
            let p = h[q.id] ?? InterviewPractice(); let attempts = Double(p.records.count)
            let personalBucket: Double = q.personalSeen > 0 ? 0 : 1
            let personalNeg = -Double(q.personalSeen)
            let star: Double = q.priority ? 0 : 1
            return [attempts == 0 ? 0 : 1, personalBucket, personalNeg, star, p.average ?? 101, attempts]
        }
        guard let q = pool.enumerated().sorted(by: { a, b in let ar = rank(a.element), br = rank(b.element); return ar == br ? a.offset < b.offset : ar.lexicographicallyPrecedes(br) }).first?.element else { throw InterviewError.message("当前范围没有可问的新题，请调整范围或结束本场。") }
        return q
    }
}
