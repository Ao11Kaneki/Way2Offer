import Foundation

struct DailyQuizSectionMastery: Identifiable, Equatable {
    var id: String { section }
    let section: String
    var total: Int = 0
    var mastered: Int = 0
    var learning: Int = 0
    var attention: Int = 0
    var unseen: Int = 0
}

struct DailyQuizDayStat: Identifiable, Equatable {
    var id: String { day }
    let day: String
    var answered: Int = 0
    var known: Int = 0
    var vague: Int = 0
    var unknown: Int = 0
    var masteryRate: Int { answered > 0 ? Int((Double(known) * 100.0 / Double(answered)).rounded()) : 0 }
}

struct DailyQuizWeakTopic: Identifiable, Equatable {
    var id: String { "\(section):\(topic)" }
    let section: String
    let topic: String
    let weakCount: Int
    let totalCount: Int
    let questionIDs: [String]
}

struct DailyQuizAnalytics: Equatable {
    let usingMemorizationBank: Bool
    let availableBySection: [String: Int]
    let streakDays: Int
    let totalQuizDays: Int
    let totalAnswered: Int
    let sections: [DailyQuizSectionMastery]
    let recentDays: [DailyQuizDayStat]
    let weakTopics: [DailyQuizWeakTopic]
}

extension InterviewStore {
    func startOrResumeDailyQuiz(
        spec: DailyQuizSpec,
        dayKey: String,
        extra: Bool = false,
        questionIDs: [String] = [],
        customTitle: String? = nil,
        now: Date = Date()
    ) throws -> InterviewSession {
        try reload()
        if !extra && questionIDs.isEmpty, let existing = todayPrimaryDailyQuizSession(dayKey: dayKey), !existing.events.isEmpty {
            return existing
        }
        // Clean up untouched empty extra quiz stubs from today before creating a new extra round.
        if extra || !questionIDs.isEmpty {
            let stale = sessions.filter { s in
                s.mode == "daily_quiz_extra" && s.active && s.quizDay == dayKey
                    && s.events.filter { !$0.isFollowup }.allSatisfy { $0.disposition.isEmpty }
            }
            for s in stale { try? deleteSession(s) }
        }
        let byID = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let plan: InterviewPlan
        let mode: String
        let sessionID: String

        if !questionIDs.isEmpty {
            mode = "daily_quiz_extra"
            sessionID = "quiz-" + InterviewClock.identifier()
            let valid = Array(questionIDs.filter { byID[$0] != nil }.prefix(15))
            let t = (customTitle?.isEmpty == false) ? customTitle! : "\(dayKey) 薄弱专项小测 · \(valid.count) 题"
            plan = InterviewPlan(id: sessionID + "-plan", raw: ["title": .string(t), "items": .strings(valid), "reviews": .strings(valid)])
        } else {
            var exclude = Set<String>()
            if extra {
                mode = "daily_quiz_extra"
                sessionID = "quiz-" + InterviewClock.identifier()
                for s in sessions where s.isDailyQuiz && s.quizDay == dayKey {
                    for e in s.events where !e.questionID.isEmpty { exclude.insert(e.questionID) }
                }
            } else {
                mode = "daily_quiz"
                sessionID = "quiz-" + dayKey
            }
            var built = makeDailyQuizPlan(spec: spec, on: now, exclude: exclude)
            if extra && built.items.isEmpty && !exclude.isEmpty {
                built = makeDailyQuizPlan(spec: spec, on: now, exclude: [])
            }
            if extra {
                built.raw["title"] = .string("\(dayKey) 每日小测加练 · \(built.items.count) 题")
            }
            plan = built
        }

        guard !plan.items.isEmpty else {
            throw InterviewError.message("题库中暂无已准备好答案的可测题目，请先向知识库/背诵题库添加题目。")
        }
        let nowTS = InterviewClock.timestamp(now)
        let events: [InterviewValue] = plan.items.enumerated().compactMap { idx, qid in
            guard let q = byID[qid] else { return nil }
            return .object([
                "event_id": .string(String(format: "Q%03d", idx + 1)),
                "question_id": .string(q.id),
                "title": .string(q.title),
                "section": .string(q.section),
                "topic": .string(q.topic),
                "project_id": .string(q.project),
                "asked_at": .string(nowTS),
                "reference_snapshot": .object(q.raw),
                "disposition": .string(""),
                "answer_text": .string("")
            ])
        }
        let raw: InterviewRecord = [
            "record_version": .number(1),
            "session_id": .string(sessionID),
            "status": .string("active"),
            "created_at": .string(nowTS),
            "role": .string(role),
            "quiz_day": .string(dayKey),
            "project_ids": .strings(spec.projectIDs ?? []),
            "experience_ids": .strings(spec.experienceIDs ?? []),
            "sections": .strings(DailyQuizSpec.sectionOrder),
            "mode": .string(mode),
            "plan": .object(plan.raw),
            "events": .array(events)
        ]
        let sess = InterviewSession(raw: raw)
        let isNew = !sessions.contains(where: { $0.id == sessionID })
        try saveSessionRecord(sess, create: isNew, selectForMock: false)
        return sess
    }

    func assessDailyQuizEvent(
        sessionID: String,
        eventID: String,
        disposition: String,
        answerText: String = "",
        now: Date = Date()
    ) throws -> InterviewSession {
        guard var sess = sessions.first(where: { $0.id == sessionID && $0.isDailyQuiz }) else {
            throw InterviewError.message("小测场次不存在。")
        }
        var evs = sess.events
        guard let idx = evs.firstIndex(where: { $0.id == eventID }) else {
            throw InterviewError.message("未找到对应题目。")
        }
        let nowTS = InterviewClock.timestamp(now)
        evs[idx].raw["disposition"] = .string(disposition)
        evs[idx].raw["assessed_at"] = .string(nowTS)
        evs[idx].raw.removeValue(forKey: "score")
        if disposition == "answered" {
            evs[idx].raw["answer_text"] = .string(answerText.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            evs[idx].raw["answer_text"] = .string("")
            evs[idx].raw["grading_source"] = .string("self_assessment")
            if disposition == "unknown" { evs[idx].raw["score"] = .number(0) }
        }
        sess.events = evs
        let allDone = !evs.isEmpty && evs.allSatisfy { $0.isFollowup || !$0.disposition.isEmpty }
        sess.raw["status"] = .string(allDone ? "finished" : "active")
        if allDone && sess.raw.text("finished_at").isEmpty {
            sess.raw["finished_at"] = .string(nowTS)
        }
        try saveSessionRecord(sess, create: false, selectForMock: false)
        return sess
    }

    func buildDailyQuizAnalytics(spec: DailyQuizSpec, on date: Date = Date()) -> DailyQuizAnalytics {
        let (pools, usedFallback) = eligibleDailyQuizPools(spec: spec)
        let hist = engine.history
        let cal = InterviewClock.calendar
        let today = cal.startOfDay(for: date)
        let todayKey = InterviewClock.day(today)

        var avail: [String: Int] = [:]
        var secRows: [DailyQuizSectionMastery] = []
        struct TopicAgg { var sec: String; var topic: String; var weak = 0; var total = 0; var qids: [String] = [] }
        var topicMap: [String: TopicAgg] = [:]

        for sec in DailyQuizSpec.sectionOrder {
            let qs = pools[sec] ?? []
            avail[sec] = qs.count
            var row = DailyQuizSectionMastery(section: sec, total: qs.count)
            for q in qs {
                let rawTopic = q.topic.split(separator: "/").first.map(String.init) ?? q.topic
                let tLabel = rawTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未分类" : rawTopic.trimmingCharacters(in: .whitespacesAndNewlines)
                let tKey = "\(sec)|\(tLabel)"
                if topicMap[tKey] == nil { topicMap[tKey] = TopicAgg(sec: sec, topic: tLabel) }
                topicMap[tKey]!.total += 1

                guard let records = hist[q.id]?.records, let last = records.last else {
                    row.unseen += 1
                    continue
                }
                let sc = last.reviewScore ?? 0
                let iv = InterviewEngine.interval(records)
                let due = cal.date(byAdding: .day, value: iv, to: cal.startOfDay(for: last.date)) ?? today
                if sc < 75 || due <= today {
                    row.attention += 1
                    if sc < 75 {
                        topicMap[tKey]!.weak += 1
                        topicMap[tKey]!.qids.append(q.id)
                    }
                } else if iv >= 7 {
                    row.mastered += 1
                } else {
                    row.learning += 1
                }
            }
            secRows.append(row)
        }

        var dayStats: [String: DailyQuizDayStat] = [:]
        var quizDays = Set<String>()
        var totalAns = 0
        for sess in sessions where sess.isDailyQuiz {
            let dk = sess.quizDay
            guard dk.count == 10 else { continue }
            var st = dayStats[dk] ?? DailyQuizDayStat(day: dk)
            for ev in sess.events where !ev.isFollowup && !ev.disposition.isEmpty && ev.disposition != "skipped" {
                st.answered += 1
                totalAns += 1
                quizDays.insert(dk)
                switch ev.disposition {
                case "known": st.known += 1
                case "vague": st.vague += 1
                case "unknown": st.unknown += 1
                case "answered":
                    if let sc = ev.score {
                        if sc >= 80 { st.known += 1 } else if sc >= 60 { st.vague += 1 } else { st.unknown += 1 }
                    } else { st.known += 1 }
                default: break
                }
            }
            dayStats[dk] = st
        }

        let recent: [DailyQuizDayStat] = (-13...0).map { offset in
            let d = cal.date(byAdding: .day, value: offset, to: today) ?? today
            let dk = InterviewClock.day(d)
            return dayStats[dk] ?? DailyQuizDayStat(day: dk)
        }

        var streak = 0
        var cursor = quizDays.contains(todayKey) ? today : (cal.date(byAdding: .day, value: -1, to: today) ?? today)
        while quizDays.contains(InterviewClock.day(cursor)) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }

        let weakTopics = topicMap.values
            .filter { $0.weak > 0 }
            .sorted { a, b in a.weak != b.weak ? a.weak > b.weak : a.topic < b.topic }
            .prefix(8)
            .map { DailyQuizWeakTopic(section: $0.sec, topic: $0.topic, weakCount: $0.weak, totalCount: $0.total, questionIDs: $0.qids) }

        return DailyQuizAnalytics(
            usingMemorizationBank: spec.onlyMemorizationBank && !usedFallback,
            availableBySection: avail,
            streakDays: streak,
            totalQuizDays: quizDays.count,
            totalAnswered: totalAns,
            sections: secRows,
            recentDays: recent,
            weakTopics: weakTopics
        )
    }
}
