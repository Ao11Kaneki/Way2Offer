import Foundation

enum InterviewWidgetSnapshotFactory {
    static func make(sessions: [InterviewSession], questions: [InterviewQuestion], dueReviews: Int,
                     now: Date = Date()) -> InterviewWidgetSnapshot {
        let finished = sessions.filter { !$0.active }
        let monthStart = InterviewClock.calendar.dateInterval(of: .month, for: now)?.start ?? now
        let scores = finished.flatMap(\.events).filter(\.countsTowardScore).compactMap(\.score)
        let latest = finished.first
        return InterviewWidgetSnapshot(
            finishedSessions: finished.count,
            monthSessions: finished.filter {
                guard let date = InterviewClock.parse($0.raw.text("created_at")) else { return false }
                return InterviewClock.calendar.startOfDay(for: date) >= monthStart
            }.count,
            scoredAnswers: scores.count,
            averageScore: scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count),
            activeRole: sessions.first(where: \.active)?.role,
            latestRole: latest?.role,
            latestAverage: latest?.average,
            latestDate: latest.flatMap { InterviewClock.parse($0.raw.text("finished_at")) ?? InterviewClock.parse($0.raw.text("created_at")) },
            dueReviews: dueReviews,
            questionCount: questions.count,
            updatedAt: now
        )
    }
}
