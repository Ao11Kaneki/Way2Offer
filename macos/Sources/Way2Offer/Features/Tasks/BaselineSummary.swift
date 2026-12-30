import SwiftUI

struct StudyDaysSummary: View {
    @EnvironmentObject private var store: QuotaStore

    var body: some View {
        let period = store.data.learningPeriod
        let startDate = period.start.formatted(.dateTime.year().month(.abbreviated).day().locale(store.language.locale))
        let countsData = store.cachedStatusCounts()
        let days = countsData.studied
        let met = countsData.met
        let excellent = countsData.excellent
        let missed = countsData.missed
        let leave = countsData.leave
        let rest = countsData.rest

        let elapsed = periodLabel(startDate: startDate, days: period.days)
        let counts = DQFlowLayout(spacing: 12, lineSpacing: 4) {
            count(store.text("已学习", "Studied"), days, color: DQStyle.ink, size: 19)
            count(store.text("达标", "Met"), met, color: DayStatus.complete.color)
            count(store.text("优秀", "Excellent"), excellent, color: DayStatus.excellent.color)
            count(store.text("未达标", "Missed"), missed, color: DayStatus.missed.color)
            count(store.text("请假", "Leave"), leave, color: DayStatus.leave.color)
            count(store.text("休息", "Rest"), rest, color: DayStatus.rest.color)
        }

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                elapsed
                Rectangle().fill(DQStyle.line).frame(width: 1, height: 22)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    count(store.text("已学习", "Studied"), days, color: DQStyle.ink, size: 19)
                    count(store.text("达标", "Met"), met, color: DayStatus.complete.color)
                    count(store.text("优秀", "Excellent"), excellent, color: DayStatus.excellent.color)
                    count(store.text("未达标", "Missed"), missed, color: DayStatus.missed.color)
                    count(store.text("请假", "Leave"), leave, color: DayStatus.leave.color)
                    count(store.text("休息", "Rest"), rest, color: DayStatus.rest.color)
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 4) {
                elapsed
                counts
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 44)
        .background(DQStyle.soft.opacity(0.58), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.text("从 \(startDate) 起，至今 \(period.days) 天。已学习 \(days) 天，达标 \(met) 天，优秀 \(excellent) 天，未达标 \(missed) 天，请假 \(leave) 天，休息 \(rest) 天。",
                                       "Started \(startDate), day \(period.days). Study days: \(days), met: \(met), excellent: \(excellent), missed: \(missed), leave: \(leave), rest: \(rest)."))
        .help(store.text("至今包含开始当天和今天。已学习按有实际完成量的日期计数。",
                         "Elapsed days include the start date and today. Study days count dates with recorded progress."))
    }

    private func periodLabel(startDate: String, days: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(store.text("从 \(startDate) 起", "Started \(startDate)"))
                .padding(.trailing, 8)
            Text(store.text("至今", "Day"))
            Text(String(days))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit().contentTransition(.numericText())
            if store.language == .chinese { Text("天") }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(DQStyle.secondary)
        .fixedSize()
    }

    private func count(_ title: String, _ value: Int, color: Color, size: CGFloat = 14) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            Text(String(value)).font(.system(size: size, weight: .semibold)).monospacedDigit()
                .foregroundStyle(color).contentTransition(.numericText())
        }
        .fixedSize()
    }
}

struct BaselineSummary: View {
    @EnvironmentObject private var store: QuotaStore
    var dayRecord: LearningHistoryDay? = nil
    var backfillDraft: InlineBackfillDraft? = nil

    private struct SummaryState {
        let done: Int
        let total: Int
        let progress: Double
        let tint: Color
        let showCheckmark: Bool
        let showLeaveIcon: Bool
        let showRestIcon: Bool
        let subtitle: String
    }

    private var summary: SummaryState {
        guard let dayRecord else {
            let tasks = store.baseline()
            let done = tasks.filter(\.isDone).count
            let progress = store.progress()
            if store.leave(on: store.data.currentDay) != nil {
                return SummaryState(done: done, total: tasks.count, progress: progress, tint: DayStatus.leave.color,
                                    showCheckmark: false, showLeaveIcon: true, showRestIcon: false,
                                    subtitle: store.text("今日请假", "On leave"))
            }
            if store.isRestDay(on: store.data.currentDay) {
                return SummaryState(done: done, total: tasks.count, progress: progress, tint: DayStatus.rest.color,
                                    showCheckmark: false, showLeaveIcon: false, showRestIcon: true,
                                    subtitle: store.text("今日休息", "Rest day"))
            }
            let todayStatus = store.data.currentLearningRecord().status
            let isExcellent = todayStatus == .excellent
            let allDone = !tasks.isEmpty && done == tasks.count
            let tint = isExcellent ? DayStatus.excellent.color : DQStyle.accent
            let subtitle = tasks.isEmpty ? store.text("今日按需安排", "Work as needed today")
                : isExcellent ? store.text("今日优秀", "Excellent today")
                : allDone ? store.text("今日达标", "Goal met today")
                : store.text("今日基本量", "Today's baseline")
            return SummaryState(done: done, total: tasks.count, progress: progress, tint: tint,
                                showCheckmark: isExcellent || allDone, showLeaveIcon: false, showRestIcon: false, subtitle: subtitle)
        }
        let record = backfillDraft?.record ?? dayRecord.record
        let required = record?.tasks.filter { $0.isRequired && ($0.baseline > 0 || $0.totalTarget > 0) } ?? []
        let completedFor: (DayTaskRecord) -> Int? = { row in
            if let backfillDraft {
                return backfillDraft.currentCompleted(for: row)
            }
            guard let record, record.hasProgress(for: row) else { return nil }
            return row.completed
        }
        let done = required.filter { row in
            guard let c = completedFor(row) else { return false }
            return c >= row.totalTarget
        }.count
        let progress: Double = if required.isEmpty {
            0
        } else {
            required.reduce(0.0) { sum, row in
                guard let c = completedFor(row) else { return sum }
                return sum + min(1.0, Double(c) / Double(max(1, row.totalTarget)))
            } / Double(required.count)
        }
        let status: DayStatus = {
            guard backfillDraft != nil else { return dayRecord.status }
            if dayRecord.status == .leave || dayRecord.status == .rest {
                return dayRecord.status
            }
            if required.isEmpty { return .neutral }
            if done == required.count {
                let goalRows = required.filter { $0.totalGoal != nil }
                let allGoalsMet = !goalRows.isEmpty && goalRows.allSatisfy { row in
                    (completedFor(row) ?? 0) >= (row.totalGoal ?? Int.max)
                }
                return allGoalsMet ? .excellent : .complete
            }
            return .missed
        }()
        let tint: Color = switch status {
        case .excellent: DayStatus.excellent.color
        case .complete: DQStyle.accent
        case .missed: DayStatus.missed.color
        case .leave: DayStatus.leave.color
        case .rest: DayStatus.rest.color
        case .neutral: DQStyle.secondary
        }
        let subtitle: String = switch status {
        case .leave: store.text("当日请假", "On leave")
        case .rest: store.text("当日休息", "Rest day")
        case .neutral where required.isEmpty: store.text("当日按需安排", "As needed")
        case .excellent: store.text("当日优秀", "Excellent")
        case .complete: store.text("当日达标", "Goal met")
        case .missed: store.text("当日未达标", "Missed")
        case .neutral: store.text("历史记录", "History")
        }
        return SummaryState(done: done, total: required.count, progress: progress, tint: tint,
                            showCheckmark: status == .complete || status == .excellent,
                            showLeaveIcon: status == .leave, showRestIcon: status == .rest, subtitle: subtitle)
    }

    var body: some View {
        let state = summary
        let percent = Int(state.progress * 100)
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(state.tint.opacity(0.12), lineWidth: 4)
                Circle().trim(from: 0, to: state.progress)
                    .stroke(state.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if state.showCheckmark {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(state.tint)
                        .transition(.scale.combined(with: .opacity))
                } else if state.showLeaveIcon {
                    Image(systemName: "cup.and.saucer").font(.system(size: 11, weight: .semibold)).foregroundStyle(state.tint)
                } else if state.showRestIcon {
                    Image(systemName: "moon.stars").font(.system(size: 11, weight: .semibold)).foregroundStyle(state.tint)
                } else {
                    Text("\(percent)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(state.tint).contentTransition(.numericText())
                }
            }.frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(state.done) / \(state.total)")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                Text(state.subtitle)
                    .font(.system(size: 11)).foregroundStyle(state.showCheckmark || state.showLeaveIcon || state.showRestIcon || dayRecord?.status == .missed ? state.tint : DQStyle.secondary)
            }
        }.padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 5)
            .dqCard(radius: 22)
            .animation(DQStyle.spring, value: state.progress)
            .animation(DQStyle.spring, value: state.showCheckmark)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(store.text("达标任务完成 \(state.done) / \(state.total)，进度 \(percent)%", "Daily achievement: \(state.done) of \(state.total) tasks complete, \(percent)% progress"))
    }
}
