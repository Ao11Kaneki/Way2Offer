import SwiftUI
import WidgetKit

enum WidgetSchedulePalette {
    static func colors(
        for raw: String,
        colorScheme: ColorScheme,
        renderingMode: WidgetRenderingMode
    ) -> (fg: Color, bg: Color) {
        guard renderingMode == .fullColor else {
            return (.primary, Color.primary.opacity(0.11))
        }
        let dark = colorScheme == .dark
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "teal":
            return (hex(dark ? 0x5AD6CC : 0x0A7E78), hex(dark ? 0x13383B : 0xE4F7F5))
        case "green":
            return (hex(dark ? 0x5ED389 : 0x1F7A3E), hex(dark ? 0x143828 : 0xE7F8EE))
        case "amber":
            return (hex(dark ? 0xF0C05A : 0x9C6500), hex(dark ? 0x3B2F13 : 0xFDF4DC))
        case "orange":
            return (hex(dark ? 0xFF9D5C : 0xC2510A), hex(dark ? 0x402414 : 0xFFEDE0))
        case "red":
            return (hex(dark ? 0xFF7D85 : 0xC9353F), hex(dark ? 0x421C24 : 0xFDE9EB))
        case "pink":
            return (hex(dark ? 0xFF82BE : 0xC22D74), hex(dark ? 0x401B32 : 0xFDEAF3))
        case "purple":
            return (hex(dark ? 0xB692FF : 0x6E38D5), hex(dark ? 0x2B1F4D : 0xF1ECFD))
        case "indigo":
            return (hex(dark ? 0x8E9EFF : 0x3A4CD1), hex(dark ? 0x1E2652 : 0xECEFFE))
        case "gray":
            return (hex(dark ? 0x9AA8BC : 0x4E5969), hex(dark ? 0x1F2B3F : 0xEDF0F5))
        default:
            return (hex(dark ? 0x73A8FF : 0x1456F0), hex(dark ? 0x172D52 : 0xE8F1FF))
        }
    }

    static func urgentOrange(colorScheme: ColorScheme, renderingMode: WidgetRenderingMode) -> Color {
        guard renderingMode == .fullColor else { return .primary }
        return colorScheme == .dark ? hex(0xFF8A4C) : hex(0xD94E14)
    }

    static func awaitingAmber(colorScheme: ColorScheme, renderingMode: WidgetRenderingMode) -> Color {
        guard renderingMode == .fullColor else { return .primary }
        return colorScheme == .dark ? hex(0xF0C05A) : hex(0xA66A00)
    }

    static func primaryAccent(colorScheme: ColorScheme, renderingMode: WidgetRenderingMode) -> Color {
        guard renderingMode == .fullColor else { return .primary }
        return colorScheme == .dark ? Color(red: 0.37, green: 0.72, blue: 0.95) : Color(red: 0.09, green: 0.35, blue: 0.62)
    }

    static func offerGreen(renderingMode: WidgetRenderingMode) -> Color {
        renderingMode == .fullColor ? DayStatus.excellent.color : .primary
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }
}

enum WidgetScheduleFormatter {
    static func applicationsURL(sheetID: String?, recordID: String?) -> URL {
        var comps = URLComponents()
        comps.scheme = "way2offer"
        comps.host = "interview"
        comps.path = "/applications"
        var query: [URLQueryItem] = []
        if let sid = sheetID, !sid.isEmpty, sid != WidgetJobSheetEntity.allID {
            query.append(URLQueryItem(name: "sheet", value: sid))
        }
        if let rid = recordID, !rid.isEmpty {
            query.append(URLQueryItem(name: "record", value: rid))
        }
        if !query.isEmpty { comps.queryItems = query }
        return comps.url ?? URL(string: "way2offer://interview/applications")!
    }

    static func relativeDateInfo(
        for item: WidgetScheduleItem,
        status: WidgetScheduleItem.Status,
        at now: Date,
        isChinese: Bool,
        calendar: Calendar = .current
    ) -> (label: String, isToday: Bool, isTomorrow: Bool) {
        let dayPrefix = item.dateDayPrefix
        guard !dayPrefix.isEmpty else {
            return (isChinese ? "待定" : "TBD", false, false)
        }
        let timePart = status == .upcoming ? item.timeSuffix : nil
        if let start = item.parsedStartDate(calendar: calendar) {
            let todayStart = calendar.startOfDay(for: now)
            let targetStart = calendar.startOfDay(for: start)
            let diff = calendar.dateComponents([.day], from: todayStart, to: targetStart).day ?? 99
            if diff == 0 {
                let base = isChinese ? "今天" : "Today"
                return (timePart.map { "\(base) \($0)" } ?? base, true, false)
            }
            if diff == 1 {
                let base = isChinese ? "明天" : "Tmrw"
                return (timePart.map { "\(base) \($0)" } ?? base, false, true)
            }
            if diff == -1 && (status == .awaitingResult || status == .inProgress) {
                return (isChinese ? "昨天" : "Yest", false, false)
            }
        }
        let shortDay: String = {
            let nowYear = calendar.component(.year, from: now)
            let prefix = "\(nowYear)-"
            if dayPrefix.hasPrefix(prefix), dayPrefix.count >= 10 {
                return String(dayPrefix.dropFirst(5))
            }
            return dayPrefix
        }()
        return (timePart.map { "\(shortDay) \($0)" } ?? shortDay, false, false)
    }

    static func headerDateString(at now: Date, isChinese: Bool, calendar: Calendar = .current) -> String {
        let m = calendar.component(.month, from: now)
        let d = calendar.component(.day, from: now)
        if isChinese {
            let weekdays = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            let wd = calendar.component(.weekday, from: now)
            let wdStr = (1...7).contains(wd) ? weekdays[wd] : ""
            return "\(m)月\(d)日 \(wdStr)"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, EEE"
        return formatter.string(from: now)
    }
}

struct WidgetScheduleRowView: View {
    let item: WidgetScheduleItem
    let status: WidgetScheduleItem.Status
    let entryDate: Date
    let destinationURL: URL
    var compact: Bool = true
    var showNote: Bool = false
    var dateColumnWidth: CGFloat = 60
    let isChinese: Bool
    let colorScheme: ColorScheme
    let renderingMode: WidgetRenderingMode

    var body: some View {
        let dateInfo = WidgetScheduleFormatter.relativeDateInfo(
            for: item, status: status, at: entryDate, isChinese: isChinese
        )
        let urgentColor = WidgetSchedulePalette.urgentOrange(colorScheme: colorScheme, renderingMode: renderingMode)
        let accentColor = WidgetSchedulePalette.primaryAccent(colorScheme: colorScheme, renderingMode: renderingMode)
        let amberColor = WidgetSchedulePalette.awaitingAmber(colorScheme: colorScheme, renderingMode: renderingMode)
        let barColor: Color = {
            switch status {
            case .inProgress: return Color.primary.opacity(0.22)
            case .awaitingResult: return amberColor
            case .upcoming: return dateInfo.isToday ? urgentColor : accentColor
            }
        }()
        let timeColor: Color = {
            switch status {
            case .inProgress, .awaitingResult: return .secondary
            case .upcoming: return dateInfo.isToday ? urgentColor : (dateInfo.isTomorrow ? accentColor : .primary)
            }
        }()

        Link(destination: destinationURL) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(barColor)
                        .frame(width: 2.5, height: compact ? 15 : 17)
                        .widgetAccentable(status == .upcoming && dateInfo.isToday)

                    Text(dateInfo.label)
                        .font(.system(size: compact ? 10 : 10.5, weight: (status == .upcoming && dateInfo.isToday) ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(timeColor)
                        .lineLimit(1)
                        .frame(width: dateColumnWidth, alignment: .leading)

                    HStack(spacing: 3) {
                        Text(item.company)
                            .font(.system(size: compact ? 11 : 12, weight: status == .inProgress ? .medium : .semibold))
                            .foregroundStyle(status == .inProgress ? Color.primary.opacity(0.86) : Color.primary)
                            .lineLimit(1)
                            .layoutPriority(2)
                        if !item.role.isEmpty {
                            Text("· \(item.role)")
                                .font(.system(size: compact ? 10 : 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .layoutPriority(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    WidgetStyleBStagePill(
                        item: item,
                        status: status,
                        compact: compact,
                        isChinese: isChinese,
                        colorScheme: colorScheme,
                        renderingMode: renderingMode
                    )
                }

                if showNote, let note = item.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.leading, 9)
                }
            }
            .padding(.vertical, compact ? 1.5 : 4)
            .padding(.horizontal, compact ? 2 : 8)
            .background(
                compact ? Color.clear : Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Unified Style-B single capsule matching the in-app table (e.g. `[ 一面 ]`, `[ ● 一面·待结果 ]`, `[ ● 评估通过 ]`).
struct WidgetStyleBStagePill: View {
    let item: WidgetScheduleItem
    let status: WidgetScheduleItem.Status
    var compact: Bool = true
    let isChinese: Bool
    let colorScheme: ColorScheme
    let renderingMode: WidgetRenderingMode

    var body: some View {
        let stageColors = WidgetSchedulePalette.colors(
            for: item.stageColor, colorScheme: colorScheme, renderingMode: renderingMode
        )
        let dotColor: Color? = {
            if status == .awaitingResult {
                return WidgetSchedulePalette.awaitingAmber(colorScheme: colorScheme, renderingMode: renderingMode)
            }
            if let dotName = item.stageDotColor, !dotName.isEmpty {
                return WidgetSchedulePalette.colors(
                    for: dotName, colorScheme: colorScheme, renderingMode: renderingMode
                ).fg
            }
            return nil
        }()
        let label: String = {
            if status == .awaitingResult {
                let suffix = isChinese ? "待结果" : "Pending"
                return item.stageLabel.contains("待结果") ? item.stageLabel : "\(item.stageLabel)·\(suffix)"
            }
            return item.stageLabel
        }()

        HStack(spacing: 3.5) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: compact ? 4.5 : 5, height: compact ? 4.5 : 5)
            }
            Text(label)
                .font(.system(size: compact ? 9 : 9.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(stageColors.fg)
        .padding(.horizontal, compact ? 6 : 6.5).padding(.vertical, 1.5)
        .background(stageColors.bg, in: Capsule())
        .fixedSize()
    }
}
