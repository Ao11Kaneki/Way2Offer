import SwiftUI
import WidgetKit

struct LearningCalendarWidgetView: View {
    let entry: WorkspaceEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var calendar: Calendar { Calendar.current }
    private var firstDay: Date { calendar.date(from: calendar.dateComponents([.year, .month], from: entry.date)) ?? entry.date }
    private var offset: Int { (calendar.component(.weekday, from: firstDay) + 5) % 7 }
    private var weekCount: Int { (offset + days.count + 6) / 7 }
    private var spacing: CGFloat { family == .systemLarge ? 5 : 2 }
    private var days: [Date] {
        (calendar.range(of: .day, in: .month, for: entry.date) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: firstDay)
        }
    }

    private struct TodayBadgeInfo {
        let label: String
        let shortLabel: String
        let icon: String
        let status: DayStatus
    }

    private struct MonthStatusCounts {
        var excellent = 0
        var complete = 0
        var missed = 0
        var leave = 0
        var rest = 0
    }

    private struct PhaseDisplayRow: Identifiable {
        let id: String
        let name: String
        let note: String?
        let days: Int
        let isActive: Bool
        let isEnded: Bool
    }

    private var phaseRows: [PhaseDisplayRow] {
        if !entry.phaseSummaries.isEmpty {
            return entry.phaseSummaries.map { summary in
                PhaseDisplayRow(
                    id: summary.id.uuidString,
                    name: summary.name,
                    note: summary.trimmedNote,
                    days: summary.studiedDays(in: entry.workspace),
                    isActive: summary.isActive,
                    isEnded: summary.isEnded
                )
            }
        }
        return [
            PhaseDisplayRow(
                id: "total",
                name: entry.language.text("累计学习", "Study days"),
                note: nil,
                days: entry.workspace?.studiedDayCount ?? 0,
                isActive: true,
                isEnded: false
            )
        ]
    }

    private var todayInfo: TodayBadgeInfo {
        if entry.isCompletedGoal {
            return TodayBadgeInfo(
                label: entry.language.text("目标已完成", "Completed"),
                shortLabel: entry.language.text("已完成", "Done"),
                icon: "checkmark.seal.fill",
                status: .excellent
            )
        }
        let raw = entry.workspace?.status(on: entry.date) ?? .neutral
        switch raw {
        case .excellent:
            return TodayBadgeInfo(
                label: entry.language.text("今日优秀", "Excellent"),
                shortLabel: entry.language.text("优秀", "Great"),
                icon: "sparkles",
                status: .excellent
            )
        case .complete:
            return TodayBadgeInfo(
                label: entry.language.text("今日达标", "Met today"),
                shortLabel: entry.language.text("达标", "Met"),
                icon: "checkmark.circle.fill",
                status: .complete
            )
        case .leave:
            return TodayBadgeInfo(
                label: entry.language.text("今日请假", "On leave"),
                shortLabel: entry.language.text("请假", "Leave"),
                icon: "calendar.badge.clock",
                status: .leave
            )
        case .rest:
            return TodayBadgeInfo(
                label: entry.language.text("今日休息", "Rest day"),
                shortLabel: entry.language.text("休息", "Rest"),
                icon: "moon.zzz.fill",
                status: .rest
            )
        case .missed, .neutral:
            let pct = Int((entry.progress * 100).rounded())
            if pct > 0 {
                return TodayBadgeInfo(
                    label: entry.language.text("进行中 \(pct)%", "In progress \(pct)%"),
                    shortLabel: "\(pct)%",
                    icon: "circle.lefthalf.filled",
                    status: .complete
                )
            }
            return TodayBadgeInfo(
                label: entry.language.text("今日待开始", "Not started"),
                shortLabel: entry.language.text("待开始", "Pending"),
                icon: "circle",
                status: .neutral
            )
        }
    }

    private var monthCounts: MonthStatusCounts {
        guard entry.workspace != nil else { return MonthStatusCounts() }
        var counts = MonthStatusCounts()
        let todayStart = calendar.startOfDay(for: entry.date)
        for day in days {
            if calendar.startOfDay(for: day) > todayStart { continue }
            switch status(day) {
            case .excellent: counts.excellent += 1
            case .complete: counts.complete += 1
            case .missed: counts.missed += 1
            case .leave: counts.leave += 1
            case .rest: counts.rest += 1
            case .neutral: break
            }
        }
        return counts
    }

    private var accentColor: Color {
        renderingMode == .fullColor ? DayStatus.complete.color : .primary
    }

    private func dayCountLabel(_ count: Int) -> String {
        entry.language == .chinese ? "\(count)天" : "\(count)d"
    }

    private func elapsedFooterText() -> String {
        let total = entry.workspace?.studiedDayCount ?? 0
        if let elapsed = entry.elapsedDays {
            return entry.language.text("共 \(total) 天 · 至今 \(elapsed) 天", "\(total)d · Day \(elapsed)")
        }
        return entry.language.text("共学习 \(total) 天", "\(total) study days")
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: family == .systemLarge ? 9 : 6) {
                if family == .systemSmall {
                    smallHeader
                } else {
                    wideHeader
                }

                if entry.workspace == nil {
                    Text(entry.language.text("打开 Way2Offer 或重新选择目标", "Open Way2Offer or choose a goal"))
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if family == .systemSmall {
                    calendarGrid(height: max(48, geometry.size.height - 46 - 6))
                } else if family == .systemLarge {
                    let cardHeight = largePhaseCardHeight
                    largePhaseListCard
                        .frame(height: cardHeight)
                    largeLegendBar
                    calendarGrid(height: max(96, geometry.size.height - 20 - cardHeight - 18 - 27))
                } else {
                    HStack(alignment: .top, spacing: 9) {
                        mediumPhaseListColumn
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 0.7)
                            .padding(.vertical, 2)
                        calendarGrid(height: max(60, geometry.size.height - 24))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: - Small

    private var smallHeader: some View {
        let rows = phaseRows
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(entry.goalTitle ?? entry.language.text("学习目标", "Learning goal"))
                    .font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if entry.workspace != nil {
                    Text(entry.date.formatted(.dateTime.month(.abbreviated).locale(entry.language.locale)))
                        .font(.system(size: 8.5, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            if entry.workspace != nil {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(rows.prefix(2)) { row in
                        HStack(spacing: 3.5) {
                            phaseDot(row, size: 4.5)
                            Text(row.name)
                                .font(.system(size: 9.5, weight: row.isActive ? .semibold : .regular))
                                .foregroundStyle(row.isEnded ? Color.secondary : Color.primary)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(dayCountLabel(row.days))
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(row.isActive ? accentColor : Color.secondary)
                        }
                    }
                    if rows.count == 1 {
                        HStack(spacing: 4) {
                            statusPill(text: todayInfo.shortLabel, status: todayInfo.status, compact: true)
                            Spacer(minLength: 2)
                            if let elapsed = entry.elapsedDays {
                                Text(entry.language.text("至今 \(elapsed) 天", "Day \(elapsed)"))
                                    .font(.system(size: 8.5)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .frame(height: 46, alignment: .topLeading)
    }

    // MARK: - Medium & Large Header

    private var wideHeader: some View {
        HStack(spacing: 6) {
            Text(entry.goalTitle ?? entry.language.text("学习目标", "Learning goal"))
                .font(.system(size: family == .systemLarge ? 15 : 13.5, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
            if entry.workspace != nil {
                statusPill(
                    text: todayInfo.label,
                    status: todayInfo.status,
                    icon: family == .systemLarge ? todayInfo.icon : nil,
                    compact: family != .systemLarge
                )
            }
            Spacer(minLength: 4)
            Text(entry.date.formatted(.dateTime.year().month(.twoDigits).locale(entry.language.locale)))
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(height: family == .systemLarge ? 20 : 18)
    }

    // MARK: - Medium Phase List Column

    private var mediumPhaseListColumn: some View {
        let rows = phaseRows
        let maxVisible = 4
        let shown = Array(rows.prefix(maxVisible))
        let overflow = max(0, rows.count - shown.count)
        let showActiveNote = rows.count <= 2

        return VStack(alignment: .leading, spacing: 4) {
            ForEach(shown) { row in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4.5) {
                        phaseDot(row, size: 5)
                        Text(row.name)
                            .font(.system(size: 10.5, weight: row.isActive ? .semibold : .medium))
                            .foregroundStyle(row.isEnded ? Color.secondary : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 3)
                        Text(dayCountLabel(row.days))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(row.isActive ? accentColor : Color.secondary)
                    }
                    if showActiveNote, row.isActive, let note = row.note {
                        Text(note)
                            .font(.system(size: 8.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.leading, 9.5)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, row.isActive ? 3.5 : 2)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(row.isActive ? accentColor.opacity(0.10) : Color.clear)
                )
            }
            if overflow > 0 {
                Text(entry.language.text("另有 \(overflow) 个状态", "+\(overflow) more"))
                    .font(.system(size: 8.5)).foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
            Spacer(minLength: 0)
            Text(elapsedFooterText())
                .font(.system(size: 8.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 4)
        }
        .frame(width: 122, alignment: .topLeading)
    }

    // MARK: - Large Phase List Card

    private var largePhaseCardHeight: CGFloat {
        let count = phaseRows.count
        if count <= 1 { return 58 }
        if count == 2 { return 78 }
        if count == 3 { return 98 }
        if count == 4 { return 114 }
        return 102 // 2-column grid for 5+ phases
    }

    private var largePhaseListCard: some View {
        let rows = phaseRows
        let useTwoColumns = rows.count > 4
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(entry.language.text("学习状态", "Phases"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(elapsedFooterText())
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 0.7)

            if useTwoColumns {
                let shown = Array(rows.prefix(6))
                let pairCount = (shown.count + 1) / 2
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(0..<pairCount, id: \.self) { pair in
                        HStack(spacing: 8) {
                            largeCompactPhaseCell(shown[pair * 2])
                            if pair * 2 + 1 < shown.count {
                                largeCompactPhaseCell(shown[pair * 2 + 1])
                            } else {
                                Spacer(minLength: 0).frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(rows) { row in
                        HStack(spacing: 6) {
                            phaseDot(row, size: 6)
                            Text(row.name)
                                .font(.system(size: 11.5, weight: row.isActive ? .semibold : .medium))
                                .foregroundStyle(row.isEnded ? Color.secondary : Color.primary)
                                .lineLimit(1)
                            if let note = row.note {
                                Text(note)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if row.isEnded {
                                Text(entry.language.text("已结束", "Ended"))
                                    .font(.system(size: 8.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4.5).padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                            Spacer(minLength: 4)
                            Text(dayCountLabel(row.days))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(row.isActive ? accentColor : Color.primary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, row.isActive ? 2.5 : 1)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(row.isActive ? accentColor.opacity(0.09) : Color.clear)
                        )
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
    }

    private func largeCompactPhaseCell(_ row: PhaseDisplayRow) -> some View {
        HStack(spacing: 4.5) {
            phaseDot(row, size: 5)
            Text(row.name)
                .font(.system(size: 10.5, weight: row.isActive ? .semibold : .medium))
                .foregroundStyle(row.isEnded ? Color.secondary : Color.primary)
                .lineLimit(1)
            Spacer(minLength: 3)
            Text(dayCountLabel(row.days))
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(row.isActive ? accentColor : Color.secondary)
        }
        .padding(.horizontal, 6).padding(.vertical, 2.5)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(row.isActive ? accentColor.opacity(0.10) : Color.primary.opacity(0.03))
        )
    }

    @ViewBuilder
    private func phaseDot(_ row: PhaseDisplayRow, size: CGFloat) -> some View {
        if row.isEnded {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: size + 2.5))
                .foregroundStyle(Color.secondary.opacity(0.7))
        } else if row.isActive {
            Circle()
                .fill(accentColor)
                .frame(width: size, height: size)
                .widgetAccentable()
        } else {
            Circle()
                .strokeBorder(Color.secondary.opacity(0.65), lineWidth: 1)
                .frame(width: size, height: size)
        }
    }

    // MARK: - Legend & Calendar Grid

    private var largeLegendBar: some View {
        let counts = monthCounts
        let items: [(DayStatus, String, Int)] = [
            (.excellent, entry.language.text("优秀", "Great"), counts.excellent),
            (.complete, entry.language.text("达标", "Met"), counts.complete),
            (.missed, entry.language.text("未达标", "Miss"), counts.missed),
            (.leave, entry.language.text("请假", "Leave"), counts.leave),
            (.rest, entry.language.text("休息", "Rest"), counts.rest)
        ]
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                if idx > 0 { Spacer(minLength: 4) }
                HStack(spacing: 3.5) {
                    if item.0 == .leave {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(color(.leave).opacity(0.18))
                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(color(.leave).opacity(0.7), style: StrokeStyle(lineWidth: 0.7, dash: [1.5, 1.5])))
                            .frame(width: 7, height: 7)
                    } else {
                        Circle().fill(color(item.0)).frame(width: 6.5, height: 6.5)
                    }
                    Text(item.1).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
                    Text("\(item.2)")
                        .font(.system(size: 9.5, weight: item.2 > 0 ? .semibold : .regular, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(item.2 > 0 ? Color.primary : Color.secondary.opacity(0.45))
                }
            }
        }
        .frame(height: 18)
        .lineLimit(1)
    }

    private func statusPill(text: String, status: DayStatus, icon: String? = nil, compact: Bool) -> some View {
        let tint = color(status)
        let isNeutral = status == .neutral
        return HStack(spacing: compact ? 3 : 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: compact ? 8 : 9.5, weight: .semibold))
            } else {
                Circle()
                    .fill(tint)
                    .frame(width: compact ? 5 : 6, height: compact ? 5 : 6)
            }
            Text(text)
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(isNeutral ? Color.secondary : tint)
        .padding(.horizontal, compact ? 5.5 : 7.5)
        .padding(.vertical, compact ? 1.5 : 2.5)
        .background((isNeutral ? Color.primary.opacity(0.06) : tint.opacity(0.13)), in: Capsule())
        .widgetAccentable(status == .complete || status == .excellent)
    }

    private func calendarGrid(height: CGFloat) -> some View {
        let weekdayHeight: CGFloat = family == .systemLarge ? 12 : 10
        let cellHeight = max(1, (height - weekdayHeight - spacing * CGFloat(weekCount)) / CGFloat(weekCount))
        // Eager rows are fully archived by WidgetKit, including 6-week months.
        return Grid(horizontalSpacing: family == .systemSmall ? 2 : (family == .systemLarge ? 4 : 3), verticalSpacing: spacing) {
            GridRow {
                ForEach(0..<7, id: \.self) { index in
                    Text(entry.language == .chinese ? ["一", "二", "三", "四", "五", "六", "日"][index] : ["M", "T", "W", "T", "F", "S", "S"][index])
                        .font(.system(size: family == .systemSmall ? 7 : (family == .systemLarge ? 9.5 : 8), weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).frame(height: weekdayHeight)
                }
            }
            ForEach(0..<weekCount, id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { column in
                        let index = row * 7 + column - offset
                        if days.indices.contains(index) { cell(days[index], height: cellHeight) }
                        else { Color.clear.frame(maxWidth: .infinity).frame(height: cellHeight) }
                    }
                }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func status(_ date: Date) -> DayStatus {
        let status = entry.workspace?.status(on: date) ?? .neutral
        return calendar.isDate(date, inSameDayAs: entry.date) && status == .missed ? .neutral : status
    }

    private func cell(_ date: Date, height: CGFloat) -> some View {
        let status = status(date)
        let today = calendar.isDate(date, inSameDayAs: entry.date)
        let corner: CGFloat = family == .systemLarge ? 5 : 3
        return Text("\(calendar.component(.day, from: date))")
            .font(.system(size: family == .systemSmall ? 7 : family == .systemMedium ? 9.5 : 12, weight: today ? .bold : .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(status == .neutral ? Color.primary : color(status))
            .frame(maxWidth: .infinity).frame(height: height)
            .background(color(status).opacity(status.fillOpacity), in: RoundedRectangle(cornerRadius: corner))
            .overlay(RoundedRectangle(cornerRadius: corner)
                .stroke(status == .leave ? color(.leave).opacity(0.42) : .clear,
                        style: StrokeStyle(lineWidth: 0.7, dash: [2, 2])))
            .overlay(RoundedRectangle(cornerRadius: corner).stroke(today ? Color.primary.opacity(0.55) : .clear, lineWidth: today ? 1 : 0))
            .widgetAccentable(status == .complete || status == .excellent)
            .accessibilityLabel("\(date.formatted(.dateTime.month().day().locale(entry.language.locale))), \(status.label(language: entry.language))")
    }

    private func color(_ status: DayStatus) -> Color {
        // macOS vibrant/monochrome desktop styles are rendered by WidgetKit.
        // Use semantic colors there instead of fighting the system tint.
        if renderingMode != .fullColor { return status == .neutral ? .secondary : .primary }
        return status.color
    }
}
