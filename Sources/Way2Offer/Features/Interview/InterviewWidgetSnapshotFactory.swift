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
        now: Date = Date()
    ) -> InterviewWidgetSnapshot {
        let finished = sessions.filter { !$0.active }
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

        return InterviewWidgetSnapshot(
            finishedSessions: finished.count,
            monthSessions: monthBank,
            scoredAnswers: scores.count,
            averageScore: scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count),
            activeRole: sessions.first(where: \.active)?.role,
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
            updatedAt: now
        )
    }
}
