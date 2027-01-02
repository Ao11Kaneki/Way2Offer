import Foundation

extension QuotaStore {
    var dailyQuizTask: LearningTask? {
        data.tasks.first { $0.isDailyQuiz && $0.isLearningActive }
    }

    var pausedDailyQuizTask: LearningTask? {
        data.tasks.first { $0.isDailyQuiz && !$0.isLearningActive }
    }

    private func buildDailyQuizOptions(existing: [TaskOption]?) -> [TaskOption] {
        var byTitle: [String: UUID] = [:]
        for opt in existing ?? [] { byTitle[opt.title] = opt.id }
        return DailyQuizSpec.sectionOrder.map { sec in
            TaskOption(id: byTitle[sec] ?? UUID(), title: sec, action: .none)
        }
    }

    @discardableResult
    func configureDailyQuiz(
        spec: DailyQuizSpec,
        enabled: Bool,
        completionRequired: Bool,
        now: Date = Date()
    ) -> Bool {
        guard data.goals == nil || activeGoal?.isComplete == false else { return false }
        let total = spec.totalQuota
        guard (1...100).contains(total) else { return false }
        var normalized = spec
        normalized.reviewRatioCap = min(1.0, max(0.0, (spec.reviewRatioCap * 100).rounded() / 100))
        normalized.projectIDs = Array(Set((spec.projectIDs ?? []).filter { !$0.isEmpty })).sorted()
        normalized.experienceIDs = Array(Set((spec.experienceIDs ?? []).filter { !$0.isEmpty })).sorted()

        advanceDay(to: now)
        let titleText = text("每日小测", "Daily Quiz")
        let unitText = text("题", "questions")

        if let existing = data.tasks.first(where: \.isDailyQuiz) {
            if !enabled && existing.isLearningActive {
                _ = stopLearning(existing.id, as: .paused, now: now)
            } else if enabled && !existing.isLearningActive {
                _ = resumeLearning(existing.id, now: now)
            }
        }

        return updateWorkspace { data in
            if let curIdx = data.tasks.firstIndex(where: \.isDailyQuiz) {
                let opts = self.buildDailyQuizOptions(existing: data.tasks[curIdx].options)
                data.tasks[curIdx].dailyQuiz = normalized
                data.tasks[curIdx].unit = .count
                data.tasks[curIdx].countUnit = unitText
                data.tasks[curIdx].daily = true
                data.tasks[curIdx].target = total
                data.tasks[curIdx].activeTarget = total
                data.tasks[curIdx].carryOver = 0
                data.tasks[curIdx].options = opts
                if data.tasks[curIdx].selectedOptionID == nil {
                    data.tasks[curIdx].selectedOptionID = opts.first?.id
                }
                data.tasks[curIdx].completionRequired = completionRequired
                data.tasks[curIdx].reconcilePendingAdvance(on: data.currentDay)
                if curIdx > 0 {
                    let moved = data.tasks.remove(at: curIdx)
                    data.tasks.insert(moved, at: 0)
                }
            } else {
                let opts = self.buildDailyQuizOptions(existing: nil)
                var task = LearningTask(
                    title: titleText,
                    unit: .count,
                    target: total,
                    daily: true,
                    scheduledDate: now,
                    createdAt: now,
                    activeTarget: total,
                    learningState: enabled ? nil : .paused,
                    stateChangedAt: enabled ? nil : now,
                    countUnit: unitText,
                    options: opts,
                    selectedOptionID: opts.first?.id,
                    completionRequired: completionRequired,
                    dailyQuiz: normalized
                )
                task.carryOver = 0
                data.tasks.insert(task, at: 0)
            }
            return true
        }
    }

    func syncDailyQuizProgress(_ countsBySection: [String: Int]) {
        guard let task = dailyQuizTask else { return }
        let opts = buildDailyQuizOptions(existing: task.options)
        if task.options != opts {
            _ = updateWorkspace { data in
                guard let idx = data.tasks.firstIndex(where: { $0.id == task.id }) else { return false }
                data.tasks[idx].options = opts
                return true
            }
        }
        var optValues: [UUID: Int] = [:]
        for opt in opts {
            if let c = countsBySection[opt.title], c > 0 {
                optValues[opt.id] = c
            }
        }
        setOptionProgress(task.id, optionValues: optValues)
    }
}

extension InterviewStore {
    func eligibleDailyQuizPools(spec: DailyQuizSpec, exclude: Set<String> = []) -> (pools: [String: [InterviewQuestion]], usedFallback: Bool) {
        let restrictMemo = spec.onlyMemorizationBank && !memorizationBankIDs.isEmpty
        let usedFallback = spec.onlyMemorizationBank && memorizationBankIDs.isEmpty
        let projSet = Set(spec.projectIDs ?? [])
        let expSet = Set(spec.experienceIDs ?? [])
        var pools: [String: [InterviewQuestion]] = ["项目": [], "八股": [], "算法": [], "实习/正职": []]
        for q in questions where q.prepared && !exclude.contains(q.id) {
            if restrictMemo && !memorizationBankIDs.contains(q.id) { continue }
            guard pools[q.section] != nil else { continue }
            if q.section == "项目" && !projSet.isEmpty && !projSet.contains(q.project) { continue }
            if q.section == "实习/正职" && !expSet.isEmpty && !expSet.contains(q.experience) { continue }
            pools[q.section, default: []].append(q)
        }
        return (pools, usedFallback)
    }

    func todayDailyQuizCounts(dayKey: String) -> [String: Int] {
        var counts: [String: Int] = ["项目": 0, "八股": 0, "算法": 0, "实习/正职": 0]
        for sess in sessions where sess.isDailyQuiz && sess.quizDay == dayKey {
            for ev in sess.events where !ev.isFollowup && !ev.disposition.isEmpty && ev.disposition != "skipped" {
                let sec = ev.raw.text("section")
                if counts[sec] != nil { counts[sec, default: 0] += 1 }
            }
        }
        return counts
    }

    func todayPrimaryDailyQuizSession(dayKey: String) -> InterviewSession? {
        let primaryID = "quiz-" + dayKey
        return sessions.first(where: { $0.id == primaryID })
            ?? sessions.first(where: { $0.mode == "daily_quiz" && $0.quizDay == dayKey })
    }

    func resetDailyQuizIfNeeded(dayKey: String, force: Bool) {
        let primaryID = "quiz-" + dayKey
        guard let sess = sessions.first(where: { $0.id == primaryID }) else { return }
        let answered = sess.events.filter { !$0.disposition.isEmpty }.count
        if answered == 0 || force {
            try? deleteSession(sess)
        }
    }

    func makeDailyQuizPlan(spec: DailyQuizSpec, on date: Date = Date(), exclude: Set<String> = []) -> InterviewPlan {
        let (pools, _) = eligibleDailyQuizPools(spec: spec, exclude: exclude)
        let requested: [String: Int] = [
            "项目": spec.projectQuota, "八股": spec.knowledgeQuota,
            "算法": spec.algorithmQuota, "实习/正职": spec.experienceQuota
        ]
        var alloc: [String: Int] = [:]
        var desired = 0
        var direct = 0
        for sec in DailyQuizSpec.sectionOrder {
            let req = max(0, requested[sec] ?? 0)
            desired += req
            let take = min(req, pools[sec]?.count ?? 0)
            alloc[sec] = take
            direct += take
        }
        var deficit = desired - direct
        func topUp(onlyEnabled: Bool) {
            while deficit > 0 {
                var progressed = false
                let ordered = DailyQuizSpec.sectionOrder.sorted { a, b in
                    let wa = requested[a] ?? 0, wb = requested[b] ?? 0
                    if wa != wb { return wa > wb }
                    return ((pools[a]?.count ?? 0) - (alloc[a] ?? 0)) > ((pools[b]?.count ?? 0) - (alloc[b] ?? 0))
                }
                for sec in ordered where deficit > 0 {
                    if onlyEnabled && (requested[sec] ?? 0) <= 0 { continue }
                    if (pools[sec]?.count ?? 0) > (alloc[sec] ?? 0) {
                        alloc[sec, default: 0] += 1
                        deficit -= 1
                        progressed = true
                    }
                }
                if !progressed { break }
            }
        }
        topUp(onlyEnabled: true)
        topUp(onlyEnabled: false)

        let hist = engine.history
        let cal = InterviewClock.calendar
        let today = cal.startOfDay(for: date)
        let recentCutoff = cal.date(byAdding: .day, value: -3, to: today) ?? today
        var chosen: [InterviewQuestion] = []
        var reviewIDs: [String] = []

        for sec in DailyQuizSpec.sectionOrder {
            let want = alloc[sec] ?? 0
            guard want > 0, let secPool = pools[sec], !secPool.isEmpty else { continue }
            var attention: [(q: InterviewQuestion, sc: Int, due: Date)] = []
            var fresh: [InterviewQuestion] = []
            var recycle: [(q: InterviewQuestion, sc: Int, last: Date)] = []
            for q in secPool {
                guard let records = hist[q.id]?.records, let last = records.last else {
                    fresh.append(q); continue
                }
                let sc = last.reviewScore ?? 0
                let iv = InterviewEngine.interval(records)
                let due = cal.date(byAdding: .day, value: iv, to: cal.startOfDay(for: last.date)) ?? today
                if due <= today || sc < 75 {
                    attention.append((q, sc, due))
                } else {
                    recycle.append((q, sc, last.date))
                }
            }
            attention.sort { a, b in a.sc != b.sc ? a.sc < b.sc : (a.due != b.due ? a.due < b.due : a.q.id < b.q.id) }
            fresh.sort { a, b in
                if a.isAlgorithm && b.isAlgorithm {
                    let ca = a.codetopRank ?? Int.max, cb = b.codetopRank ?? Int.max
                    return ca != cb ? ca < cb : a.id < b.id
                }
                if a.personalSeen != b.personalSeen { return a.personalSeen > b.personalSeen }
                if a.priority != b.priority { return a.priority }
                if a.seen != b.seen { return a.seen > b.seen }
                return a.id < b.id
            }
            recycle.sort { a, b in
                let ra = a.last >= recentCutoff && a.sc >= 80
                let rb = b.last >= recentCutoff && b.sc >= 80
                if ra != rb { return !ra }
                return a.last != b.last ? a.last < b.last : (a.sc != b.sc ? a.sc < b.sc : a.q.id < b.q.id)
            }
            var revCap = Int((Double(want) * min(1, max(0, spec.reviewRatioCap))).rounded())
            if spec.reviewRatioCap > 0 && revCap == 0 { revCap = 1 }
            let takeRev = min(revCap, min(want, attention.count))
            for i in 0..<takeRev { chosen.append(attention[i].q); reviewIDs.append(attention[i].q.id) }
            var rem = want - takeRev
            let takeFresh = min(rem, fresh.count)
            chosen.append(contentsOf: fresh.prefix(takeFresh)); rem -= takeFresh
            if rem > 0 && takeRev < attention.count {
                let extra = min(rem, attention.count - takeRev)
                for i in takeRev..<(takeRev + extra) { chosen.append(attention[i].q); reviewIDs.append(attention[i].q.id) }
                rem -= extra
            }
            if rem > 0 { chosen.append(contentsOf: recycle.prefix(min(rem, recycle.count)).map(\.q)) }
        }
        let ordered = chosen.sorted { a, b in
            let order = ["实习/正职": 0, "项目": 1, "八股": 2, "算法": 3]
            let oa = order[a.section] ?? 2, ob = order[b.section] ?? 2
            return oa != ob ? oa < ob : a.topic < b.topic
        }
        let day = InterviewClock.day(date)
        return InterviewPlan(
            id: "quiz-\(day)-plan",
            raw: ["title": .string("\(day) 每日小测 · \(ordered.count) 题"), "items": .strings(ordered.map(\.id)), "reviews": .strings(reviewIDs)]
        )
    }
}
