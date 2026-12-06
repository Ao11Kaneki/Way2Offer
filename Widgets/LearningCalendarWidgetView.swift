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
    private var badgeSize: CGFloat { family == .systemSmall ? 48 : family == .systemMedium ? 60 : 76 }
    private var days: [Date] {
        (calendar.range(of: .day, in: .month, for: entry.date) ?? 1..<1).compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: firstDay)
        }
    }
    private func elapsedText(labelSize: CGFloat, numberSize: CGFloat, numberWeight: Font.Weight = .semibold) -> Text? {
        guard let days = entry.elapsedDays else { return nil }
        let number = Text(String(days)).font(.system(size: numberSize, weight: numberWeight, design: .rounded))
        if entry.language == .chinese {
            return Text("至今 ") + number + Text(" 天")
        }
        return Text("Day ") + number
    }
    private func monthWithElapsedText(labelSize: CGFloat, numberSize: CGFloat) -> Text {
        let month = Text(entry.date.formatted(.dateTime.month(family == .systemSmall ? .abbreviated : .wide).locale(entry.language.locale)))
        guard let elapsed = elapsedText(labelSize: labelSize, numberSize: numberSize) else { return month }
        return month + Text(" · ") + elapsed
    }
    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 8) {
                if family != .systemSmall {
                HStack(spacing: 8) {
                    Text(entry.goalTitle ?? entry.language.text("学习目标", "Learning goal"))
                        .font(.system(size: family == .systemSmall ? 12 : 14, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if family != .systemSmall {
                        Text(entry.date.formatted(.dateTime.year().month(.twoDigits).locale(entry.language.locale)))
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                    }
                }.frame(height: 18)
                } else {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.goalTitle ?? entry.language.text("学习目标", "Learning goal"))
                                .font(.system(size: 11, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                            monthWithElapsedText(labelSize: 9.5, numberSize: 10.5)
                                .font(.system(size: 9.5, weight: .regular)).monospacedDigit()
                                .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if entry.workspace != nil { studyDaysBadge }
                    }.frame(height: badgeSize)
                }
                if entry.workspace == nil {
                    Text(entry.language.text("打开 Way2Offer 或重新选择目标", "Open Way2Offer or choose a goal"))
                        .font(.caption).foregroundStyle(.secondary)
                } else if family == .systemSmall {
                    calendarGrid(height: geometry.size.height - badgeSize - 8)
                } else if family == .systemLarge {
                    HStack(spacing: 14) {
                        studyDaysBadge
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.language.text("已学习", "Study days")).font(.system(size: 15, weight: .medium))
                            monthWithElapsedText(labelSize: 12, numberSize: 13.5)
                                .font(.system(size: 12, weight: .regular)).monospacedDigit()
                                .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 0)
                    }
                    calendarGrid(height: geometry.size.height - 18 - badgeSize - 16)
                } else {
                    HStack(alignment: .center, spacing: family == .systemSmall ? 7 : 12) {
                        VStack(spacing: 4) {
                            studyDaysBadge
                            Text(entry.language.text("已学习", "Study days"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                            if let elapsed = elapsedText(labelSize: 9.5, numberSize: 11.5) {
                                elapsed
                                    .font(.system(size: 9.5, weight: .regular)).monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                        }.frame(width: badgeSize + 6)
                        calendarGrid(height: geometry.size.height - 26)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func calendarGrid(height: CGFloat) -> some View {
        let weekdayHeight: CGFloat = 10
        let cellHeight = max(1, (height - weekdayHeight - spacing * CGFloat(weekCount)) / CGFloat(weekCount))
        // Eager rows are fully archived by WidgetKit, including 6-week months.
        return Grid(horizontalSpacing: family == .systemSmall ? 2 : 3, verticalSpacing: spacing) {
            GridRow {
                ForEach(0..<7, id: \.self) { index in
                    Text(entry.language == .chinese ? ["一", "二", "三", "四", "五", "六", "日"][index] : ["M", "T", "W", "T", "F", "S", "S"][index])
                        .font(.system(size: family == .systemSmall ? 7 : 8)).foregroundStyle(.secondary)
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
    private var studyDaysBadge: some View {
        let count = entry.workspace?.studiedDayCount ?? 0
        return VStack(spacing: 0) {
            Text(String(count))
                .font(.system(size: family == .systemLarge ? 28 : family == .systemMedium ? 24 : 20, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).allowsTightening(true)
            Text(entry.language.text("天", "days"))
                .font(.system(size: family == .systemLarge ? 11 : 10, weight: .medium))
        }
        .padding(5).frame(width: badgeSize, height: badgeSize)
        .foregroundStyle(renderingMode == .fullColor ? DayStatus.complete.color : .primary)
        .background((renderingMode == .fullColor ? DayStatus.complete.color : Color.primary).opacity(0.10), in: Circle())
        .overlay(Circle().strokeBorder((renderingMode == .fullColor ? DayStatus.complete.color : Color.primary).opacity(0.2), lineWidth: 0.7))
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.language.text("已学习 \(count) 天", "Studied on \(count) days"))
    }
    private func status(_ date: Date) -> DayStatus {
        let status = entry.workspace?.status(on: date) ?? .neutral
        return calendar.isDate(date, inSameDayAs: entry.date) && status == .missed ? .neutral : status
    }
    private func cell(_ date: Date, height: CGFloat) -> some View {
        let status = status(date)
        let today = calendar.isDate(date, inSameDayAs: entry.date)
        return Text("\(calendar.component(.day, from: date))")
            .font(.system(size: family == .systemSmall ? 7 : family == .systemMedium ? 10 : 12, weight: today ? .bold : .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(status == .neutral ? Color.primary : color(status))
            .frame(maxWidth: .infinity).frame(height: height)
            .background(color(status).opacity(status.fillOpacity), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3)
                .stroke(status == .leave ? color(.leave).opacity(0.42) : .clear,
                        style: StrokeStyle(lineWidth: 0.7, dash: [2, 2])))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(today ? Color.primary.opacity(0.5) : .clear))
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
