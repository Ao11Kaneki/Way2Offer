import Foundation

enum InterviewWidgetSnapshotFactory {
    static func make(
        sessions: [InterviewSession],
        questions: [InterviewQuestion],
        dueReviews: Int,
        freeSessions: [FreeAIInterviewSession] = [],
        memorizationLists: [InterviewMemorization] = [],
        memorizationBankCount: Int = 0,
        projectDocCount: Int = 0,
        jobBoard: JobBoardSchema? = nil,
        now: Date = Date()
    ) -> InterviewWidgetSnapshot {
        let mockSessions = sessions.filter { !$0.isDailyQuiz }
        let finished = mockSessions.filter { !$0.active }
        let finishedFree = freeSessions.filter { !$0.active }
        let activeFree = freeSessions.first(where: \.active)
        let monthStart = InterviewClock.calendar.dateInterval(of: .month, for: now)?.start ?? now
        let scores = finished.flatMap(\.events).filter(\.countsTowardScore).compactMap(\.score)

        let latestBank = finished.first
        let latestBankDate = latestBank.flatMap {
            InterviewClock.parse($0.raw.text("finished_at")) ?? InterviewClock.parse($0.raw.text("created_at"))
        }
        let latestFree = finishedFree.first
        let latestFreeDate = latestFree.flatMap {
            ($0.finishedAt.flatMap(InterviewClock.parse)) ?? InterviewClock.parse($0.createdAt)
        }

        let pickFreeAsLatest: Bool = {
            guard latestFree != nil else { return false }
            guard let bDate = latestBankDate else { return true }
            guard let fDate = latestFreeDate else { return false }
            return fDate > bDate
        }()

        let latestRole: String? = pickFreeAsLatest ? latestFree?.displayTitle : latestBank?.role
        let latestAverage: Double? = pickFreeAsLatest ? latestFree?.resultSummary?.overallScore.map(Double.init) : latestBank?.average
        let latestDate: Date? = pickFreeAsLatest ? latestFreeDate : latestBankDate
        let latestKind: String? = pickFreeAsLatest
            ? (latestFree?.isExternalReceipt == true ? "external" : "free")
            : (latestBank != nil ? "bank" : nil)

        let monthBank = finished.filter {
            guard let date = InterviewClock.parse($0.raw.text("created_at")) else { return false }
            return InterviewClock.calendar.startOfDay(for: date) >= monthStart
        }.count
        let monthFree = finishedFree.filter {
            guard let date = InterviewClock.parse($0.createdAt) else { return false }
            return InterviewClock.calendar.startOfDay(for: date) >= monthStart
        }.count

        let boardPack = jobBoard.map { buildBoardSchedule(from: $0, now: now) }

        return InterviewWidgetSnapshot(
            finishedSessions: finished.count,
            monthSessions: monthBank,
            scoredAnswers: scores.count,
            averageScore: scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count),
            activeRole: mockSessions.first(where: \.active)?.role,
            latestRole: latestRole,
            latestAverage: latestAverage,
            latestDate: latestDate,
            dueReviews: dueReviews,
            questionCount: questions.count,
            freeSessionsCount: finishedFree.count,
            monthFreeSessions: monthFree,
            activeFreeRole: activeFree?.role,
            activeFreeSessionID: activeFree?.id,
            memorizationDays: memorizationLists.count,
            latestKind: latestKind,
            memorizationBankCount: memorizationBankCount,
            projectDocCount: projectDocCount,
            sheets: boardPack?.sheets ?? [],
            sheetStats: boardPack?.stats ?? [],
            scheduleItems: boardPack?.items ?? [],
            updatedAt: now
        )
    }

    private static func buildBoardSchedule(
        from board: JobBoardSchema,
        now: Date
    ) -> (sheets: [WidgetJobSheetSummary], stats: [WidgetSheetFunnelStats], items: [WidgetScheduleItem]) {
        let sheets = board.sheets.map { WidgetJobSheetSummary(id: $0.id, name: $0.name, color: $0.color) }
        var statsBySheet: [String: WidgetSheetFunnelStats] = [
            "": WidgetSheetFunnelStats(sheetID: "", totalCount: 0, inProgressCount: 0, interviewCount: 0, offerCount: 0)
        ]
        for s in sheets {
            statsBySheet[s.id] = WidgetSheetFunnelStats(sheetID: s.id, totalCount: 0, inProgressCount: 0, interviewCount: 0, offerCount: 0)
        }

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let todayKey = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
        let nowFull = String(format: "%@ %02d:%02d", todayKey, comps.hour ?? 0, comps.minute ?? 0)

        var items: [WidgetScheduleItem] = []

        func bumpStat(_ key: String, stage: JobBoardStage, reachedInterview: Bool) {
            var st = statsBySheet[key] ?? WidgetSheetFunnelStats(sheetID: key, totalCount: 0, inProgressCount: 0, interviewCount: 0, offerCount: 0)
            st.totalCount += 1
            if stage == .inProgress { st.inProgressCount += 1 }
            if reachedInterview { st.interviewCount += 1 }
            if stage == .offer { st.offerCount += 1 }
            statsBySheet[key] = st
        }

        func isWrittenTest(_ label: String, opt: JobBoardOption?) -> Bool {
            if opt?.id == "written_test" { return true }
            return label.contains("笔试") || label.contains("测评") || label.contains("机试")
        }

        for record in board.allRecords {
            let sid = board.resolveSheetID(for: record)
            let sheetName = board.sheet(for: sid)?.name ?? ""
            let statusOpt = board.resolveStatusOption(for: record.status)
            let stage = statusOpt.resolvedStage
            let tl = board.sortTimeline(record.timeline ?? [])
            // Count cumulative records that have reached any interview round (including rejected/offered after interview).
            let reachedInterview = stage == .interview || tl.contains { entry in
                board.statusOption(for: entry)?.resolvedStage == .interview
            }
            bumpStat("", stage: stage, reachedInterview: reachedInterview)
            if !sid.isEmpty { bumpStat(sid, stage: stage, reachedInterview: reachedInterview) }

            guard stage != .closed && stage != .offer && stage != .planned else { continue }

            let company = record.company.trimmingCharacters(in: .whitespacesAndNewlines)
            let role = record.role.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayCompany = company.isEmpty ? (role.isEmpty ? "未命名投递" : role) : company
            let displayRole = company.isEmpty ? "" : role
            var emittedPrimaryForRecord = false

            if !tl.isEmpty {
                var addedEntryIDs: Set<String> = []

                // Collect unsettled upcoming/today interviews & scheduled tests
                for entry in tl where entry.outcome == nil {
                    let opt = board.statusOption(for: entry)
                    let entryStage = opt?.resolvedStage
                    guard entryStage == .interview || entryStage == .inProgress else { continue }
                    let d = entry.date.trimmingCharacters(in: .whitespacesAndNewlines)
                    let hasTime = d.count > 10
                    let written = isWrittenTest(entry.label, opt: opt)
                    let isFutureOrTodayInterview =
                        (entryStage == .interview && (hasTime ? d >= nowFull : d >= todayKey))
                        || (entryStage == .inProgress && (hasTime ? d >= nowFull : (written ? d >= todayKey : d > todayKey)))
                    guard isFutureOrTodayInterview else { continue }
                    if addedEntryIDs.insert(entry.id).inserted {
                        emittedPrimaryForRecord = true
                        items.append(WidgetScheduleItem(
                            id: "\(record.id):\(entry.id)",
                            recordID: record.id,
                            sheetID: sid,
                            sheetName: sheetName,
                            company: displayCompany,
                            role: displayRole,
                            stageLabel: entry.label.isEmpty ? (opt?.label ?? statusOpt.label) : entry.label,
                            stageColor: board.paletteForTimelineEntry(entry).rawValue,
                            dateText: d,
                            hasTime: hasTime,
                            isInterviewStage: entryStage == .interview,
                            isWrittenTest: written,
                            note: entry.note
                        ))
                    }
                }

                // Collect latest unsettled interview or written test (covers past completed or explicitly pending -> awaiting result)
                if let last = tl.last, (last.outcome == nil || last.isPending), !addedEntryIDs.contains(last.id) {
                    let opt = board.statusOption(for: last)
                    let entryStage = opt?.resolvedStage
                    let written = isWrittenTest(last.label, opt: opt)
                    if entryStage == .interview || (entryStage == .inProgress && written) {
                        emittedPrimaryForRecord = true
                        let d = last.date.trimmingCharacters(in: .whitespacesAndNewlines)
                        items.append(WidgetScheduleItem(
                            id: "\(record.id):\(last.id)",
                            recordID: record.id,
                            sheetID: sid,
                            sheetName: sheetName,
                            company: displayCompany,
                            role: displayRole,
                            stageLabel: last.label.isEmpty ? (opt?.label ?? statusOpt.label) : last.label,
                            stageColor: board.paletteForTimelineEntry(last).rawValue,
                            dateText: d,
                            hasTime: d.count > 10,
                            isInterviewStage: entryStage == .interview,
                            isWrittenTest: written,
                            isExplicitPending: last.isPending,
                            note: last.note
                        ))
                    }
                }
            } else {
                // Legacy / timeline-less record fallback
                let nextRaw = (record.nextInterviewDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let written = isWrittenTest(statusOpt.label, opt: statusOpt)
                if !nextRaw.isEmpty {
                    emittedPrimaryForRecord = true
                    let norm = JobBoardSchema.normalizeTimelineDate(nextRaw, referenceDay: todayKey)
                    items.append(WidgetScheduleItem(
                        id: "\(record.id):next",
                        recordID: record.id,
                        sheetID: sid,
                        sheetName: sheetName,
                        company: displayCompany,
                        role: displayRole,
                        stageLabel: statusOpt.label,
                        stageColor: statusOpt.color,
                        dateText: norm,
                        hasTime: norm.count > 10,
                        isInterviewStage: stage == .interview || !written,
                        isWrittenTest: written,
                        note: record.notes
                    ))
                } else if stage == .interview || (stage == .inProgress && written) {
                    emittedPrimaryForRecord = true
                    let fallbackDate = (record.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let dateText = fallbackDate.isEmpty ? String(record.updatedAt.prefix(10)) : fallbackDate
                    items.append(WidgetScheduleItem(
                        id: "\(record.id):status",
                        recordID: record.id,
                        sheetID: sid,
                        sheetName: sheetName,
                        company: displayCompany,
                        role: displayRole,
                        stageLabel: statusOpt.label,
                        stageColor: statusOpt.color,
                        dateText: dateText,
                        hasTime: dateText.count > 10,
                        isInterviewStage: stage == .interview,
                        isWrittenTest: written,
                        note: record.notes
                    ))
                }
            }

            // Third-priority fallback: active in-progress records (初筛/评估/笔试 etc.) fill empty widget slots when interviews are few.
            if !emittedPrimaryForRecord && stage == .inProgress {
                let display = board.resolvedDisplayStatus(for: record, now: now)
                let fallbackDate: String = {
                    if let lastDate = tl.last?.date.trimmingCharacters(in: .whitespacesAndNewlines), !lastDate.isEmpty {
                        return lastDate
                    }
                    let app = (record.appliedDate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return app.isEmpty ? String(record.updatedAt.prefix(10)) : app
                }()
                items.append(WidgetScheduleItem(
                    id: "\(record.id):progress",
                    recordID: record.id,
                    sheetID: sid,
                    sheetName: sheetName,
                    company: displayCompany,
                    role: displayRole,
                    stageLabel: display.option.label,
                    stageColor: display.option.color,
                    dateText: fallbackDate,
                    hasTime: false,
                    isInterviewStage: false,
                    isWrittenTest: isWrittenTest(display.option.label, opt: display.option),
                    isFallbackProgress: true,
                    stageDotColor: display.dotPalette?.rawValue,
                    note: tl.last?.note ?? record.notes
                ))
            }
        }

        var orderedStats: [WidgetSheetFunnelStats] = []
        if let all = statsBySheet[""] { orderedStats.append(all) }
        for s in sheets {
            if let st = statsBySheet[s.id] { orderedStats.append(st) }
        }
        return (sheets, orderedStats, items)
    }
}
