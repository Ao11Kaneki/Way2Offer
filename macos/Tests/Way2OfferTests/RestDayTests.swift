import Foundation
import Testing
@testable import Way2Offer

struct RestDayTests {
    private func makeWorkspace(startDay: Date, daysToSimulate: Int, perDayCompleted: [Int]) -> WorkspaceData {
        let calendar = Calendar.current
        var data = WorkspaceData()
        data.currentDay = calendar.startOfDay(for: startDay)
        data.tasks = [LearningTask(title: "Algorithm", unit: .count, target: 2, createdAt: data.currentDay)]
        for offset in 0..<daysToSimulate {
            data.tasks[0].completed = perDayCompleted[offset]
            let nextDay = calendar.date(byAdding: .day, value: 1, to: data.currentDay)!
            data.advanceDay(to: nextDay)
        }
        return data
    }

    @Test func fiveConsecutiveMetDaysOfferRestOnDaySix() {
        let start = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
        var data = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 2])
        #expect(data.consecutiveQualifyingStudyDaysBeforeToday == 5)
        #expect(data.shouldOfferRestToday)

        data.tasks[0].completed = 2
        #expect(!data.shouldOfferRestToday)
    }

    @Test func anyMissedDayBreaksRestStreakEvenWithStudyActivity() {
        let start = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
        let partialMissed = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 1, 3, 2, 2])
        let day2 = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: start))!
        #expect(partialMissed.status(on: day2) == .missed)
        #expect(!partialMissed.shouldOfferRestToday)
        #expect(partialMissed.consecutiveQualifyingStudyDaysBeforeToday == 3)

        let yesterdayMissed = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 1])
        #expect(!yesterdayMissed.shouldOfferRestToday)
        #expect(yesterdayMissed.consecutiveQualifyingStudyDaysBeforeToday == 0)

        let zeroDayData = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 0, 4, 2, 2])
        #expect(!zeroDayData.shouldOfferRestToday)
        #expect(zeroDayData.consecutiveQualifyingStudyDaysBeforeToday == 3)
    }

    @Test func mixedCompleteAndExcellentDaysTriggerRestPrompt() {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -5, to: Date())!
        var data = WorkspaceData()
        data.currentDay = calendar.startOfDay(for: start)
        data.tasks = [LearningTask(title: "Algorithm", unit: .count, target: 2, goalTarget: 4, createdAt: data.currentDay)]
        for completed in [2, 4, 2, 4, 2] {
            data.tasks[0].completed = completed
            data.advanceDay(to: calendar.date(byAdding: .day, value: 1, to: data.currentDay)!)
        }
        let day2 = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start))!
        #expect(data.status(on: day2) == .excellent)
        #expect(data.consecutiveQualifyingStudyDaysBeforeToday == 5)
        #expect(data.shouldOfferRestToday)
    }

    @Test func leaveOrPriorRestBreaksFiveDayStreak() {
        let start = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
        let calendar = Calendar.current
        var leaveData = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 2])
        let day3 = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: start))!
        let addedLeave = leaveData.addLeave(start: day3, days: 1, reason: "Errand", carryForward: false)
        #expect(addedLeave)
        #expect(!leaveData.shouldOfferRestToday)

        var restData = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 2])
        let tookPastRest = restData.takeRest(on: day3)
        #expect(tookPastRest)
        #expect(!restData.shouldOfferRestToday)
    }

    @Test func restDaySkipsFreshQuotaAndCountsStudyActivityWhenWorked() {
        let start = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
        let calendar = Calendar.current
        var data = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 2])
        data.tasks[0].carryOver = 1
        let day6 = data.currentDay

        let tookRest = data.takeRest(on: day6)
        #expect(tookRest)
        #expect(data.status(on: day6) == .rest)
        #expect(!data.shouldOfferRestToday)
        #expect(data.studiedDayCount == 5)
        #expect(data.statusCounts().rest == 1)

        // Studying on a rest day still counts toward total study days.
        data.tasks[0].completed = 1
        #expect(data.studiedDayCount == 6)

        var snapshot = WidgetWorkspace.displaySnapshot(data)
        #expect(snapshot.status(on: day6) == .rest)
        #expect(snapshot.studiedDayCount == 6)

        // Advancing past day 6 preserves only older carryover (1 - 1 = 0), skipping fresh target (2).
        let day7 = calendar.date(byAdding: .day, value: 1, to: day6)!
        data.advanceDay(to: day7)
        snapshot.advanceDay(to: day7, recordDetails: false)
        #expect(data.status(on: day6) == .rest)
        #expect(data.tasks[0].carryOver == 0)
        #expect(data.studiedDayCount == 6)
        #expect(!data.shouldOfferRestToday)

        // Rest day without study activity does not increment studiedDayCount.
        var idleRest = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 2])
        let idleDay6 = idleRest.currentDay
        let tookIdleRest = idleRest.takeRest(on: idleDay6)
        #expect(tookIdleRest)
        idleRest.advanceDay(to: calendar.date(byAdding: .day, value: 1, to: idleDay6)!)
        #expect(idleRest.studiedDayCount == 5)
    }

    @Test func dismissAndCancelRestBehaveCorrectlyAndDecodeLegacyJSON() throws {
        let start = Calendar.current.date(byAdding: .day, value: -5, to: Date())!
        let calendar = Calendar.current
        var data = makeWorkspace(startDay: start, daysToSimulate: 5, perDayCompleted: [2, 2, 2, 2, 2])
        let day6 = data.currentDay

        data.dismissRestPromptToday()
        #expect(!data.shouldOfferRestToday)

        let tookRest = data.takeRest(on: day6)
        #expect(tookRest)
        #expect(data.status(on: day6) == .rest)
        let cancelledToday = data.cancelRest(on: day6)
        #expect(cancelledToday)
        #expect(data.status(on: day6) == .missed)
        #expect(!data.shouldOfferRestToday)

        // Past rest cancellation restores original carryover and status.
        let day7 = calendar.date(byAdding: .day, value: 1, to: day6)!
        let tookAgain = data.takeRest(on: day6)
        #expect(tookAgain)
        data.advanceDay(to: day7)
        #expect(data.status(on: day6) == .rest)
        #expect(data.tasks[0].carryOver == 0)
        let cancelledPast = data.cancelRest(on: day6)
        #expect(cancelledPast)
        #expect(data.status(on: day6) == .missed)
        #expect(data.tasks[0].carryOver == 2)

        // Backward-compatible decoding when new optional fields are absent.
        let legacyJSON = """
        {"version":2,"language":"zh","categories":[],"tasks":[],"leaves":[],"history":{},"currentDay":0}
        """
        let decoded = try JSONDecoder().decode(WorkspaceData.self, from: Data(legacyJSON.utf8))
        #expect(decoded.restDays == nil)
        #expect(decoded.restPromptDismissedDay == nil)
    }

    @Test func customMultiDayRestSchedulesAndRejectsOverlap() {
        let calendar = Calendar.current
        let day1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let day2 = calendar.date(byAdding: .day, value: 1, to: day1)!
        let day3 = calendar.date(byAdding: .day, value: 2, to: day1)!
        let day4 = calendar.date(byAdding: .day, value: 3, to: day1)!
        var data = WorkspaceData()
        data.currentDay = day1
        data.tasks = [LearningTask(title: "刷题", unit: .count, target: 3, createdAt: day1)]

        let added = data.addRest(start: day1, days: 3)
        #expect(added)
        #expect(data.isRestDay(on: day1))
        #expect(data.isRestDay(on: day2))
        #expect(data.isRestDay(on: day3))
        #expect(!data.isRestDay(on: day4))

        // Overlapping rest range is rejected atomically.
        let overlapped = data.addRest(start: day3, days: 2)
        #expect(!overlapped)
        #expect(!data.isRestDay(on: day4))

        data.advanceDay(to: day4)
        #expect(data.status(on: day1) == .rest)
        #expect(data.status(on: day2) == .rest)
        #expect(data.status(on: day3) == .rest)
        #expect(data.tasks[0].carryOver == 0)
    }
}
