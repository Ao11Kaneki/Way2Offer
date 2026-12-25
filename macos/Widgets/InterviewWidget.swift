import AppIntents
import SwiftUI
import WidgetKit

struct InterviewWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: InterviewWidgetSnapshot?
    var selectedSheetID: String? = nil
    var selectedSheetFallbackName: String? = nil
}

#if DEBUG
enum InterviewWidgetEntryPreview {
    static func make(at now: Date = .now) -> InterviewWidgetEntry {
        InterviewWidgetEntry(
            date: now,
            snapshot: InterviewWidgetSnapshot.sampleSchedule(at: now),
            selectedSheetID: nil
        )
    }
}
#endif

private extension InterviewWidgetSnapshot {
    static func sampleSchedule(at now: Date) -> InterviewWidgetSnapshot {
        let cal = Calendar.current
        let fmt: (Date, String?) -> String = { d, time in
            let c = cal.dateComponents([.year, .month, .day], from: d)
            let day = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
            return time.map { "\(day) \($0)" } ?? day
        }
        let today = now
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now
        let yesterday = cal.date(byAdding: .day, value: -1, to: now) ?? now
        let sheets = [
            WidgetJobSheetSummary(id: "sheet-daily", name: "日常实习", color: "teal"),
            WidgetJobSheetSummary(id: "sheet-summer", name: "暑期实习", color: "blue"),
            WidgetJobSheetSummary(id: "sheet-autumn", name: "秋招", color: "purple")
        ]
        let stats = [
            WidgetSheetFunnelStats(sheetID: "", totalCount: 24, inProgressCount: 4, interviewCount: 3, offerCount: 1),
            WidgetSheetFunnelStats(sheetID: "sheet-daily", totalCount: 14, inProgressCount: 2, interviewCount: 2, offerCount: 1),
            WidgetSheetFunnelStats(sheetID: "sheet-summer", totalCount: 10, inProgressCount: 2, interviewCount: 1, offerCount: 0)
        ]
        let items = [
            WidgetScheduleItem(
                id: "p1:t1", recordID: "p1", sheetID: "sheet-daily", sheetName: "日常实习",
                company: "字节跳动", role: "多模态大模型后端", stageLabel: "一面", stageColor: "purple",
                dateText: fmt(today, "14:00"), hasTime: true, isInterviewStage: true, note: "准备项目架构与高并发追问"
            ),
            WidgetScheduleItem(
                id: "p2:t1", recordID: "p2", sheetID: "sheet-daily", sheetName: "日常实习",
                company: "小红书", role: "全栈开发实习生", stageLabel: "笔试测评", stageColor: "indigo",
                dateText: fmt(tomorrow, "19:00"), hasTime: true, isInterviewStage: false, isWrittenTest: true
            ),
            WidgetScheduleItem(
                id: "p3:t1", recordID: "p3", sheetID: "sheet-summer", sheetName: "暑期实习",
                company: "美团", role: "后端研发实习生", stageLabel: "二面", stageColor: "pink",
                dateText: fmt(yesterday, nil), hasTime: false, isInterviewStage: true
            )
        ]
        return InterviewWidgetSnapshot(
            sheets: sheets,
            sheetStats: stats,
            scheduleItems: items,
            updatedAt: now
        )
    }
}

private struct InterviewWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> InterviewWidgetEntry {
        let now = Date()
        return InterviewWidgetEntry(date: now, snapshot: .sampleSchedule(at: now))
    }

    func snapshot(for configuration: InterviewScheduleWidgetConfiguration, in context: Context) async -> InterviewWidgetEntry {
        let now = Date()
        if context.isPreview {
            return InterviewWidgetEntry(
                date: now,
                snapshot: .sampleSchedule(at: now),
                selectedSheetID: resolvedSheetID(from: configuration),
                selectedSheetFallbackName: configuration.sheet?.name
            )
        }
        return InterviewWidgetEntry(
            date: now,
            snapshot: load(),
            selectedSheetID: resolvedSheetID(from: configuration),
            selectedSheetFallbackName: configuration.sheet?.name
        )
    }

    func timeline(for configuration: InterviewScheduleWidgetConfiguration, in context: Context) async -> Timeline<InterviewWidgetEntry> {
        let now = Date()
        let snapshot = load()
        let sheetID = resolvedSheetID(from: configuration)
        let fallbackName = configuration.sheet?.name

        guard let snapshot else {
            let entry = InterviewWidgetEntry(date: now, snapshot: nil, selectedSheetID: sheetID, selectedSheetFallbackName: fallbackName)
            return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60)))
        }

        let cal = Calendar.current
        var refreshDates: [Date] = [now]
        let todayStart = cal.startOfDay(for: now)
        for offset in 1...3 {
            if let midnight = cal.date(byAdding: .day, value: offset, to: todayStart) {
                refreshDates.append(midnight.addingTimeInterval(1))
            }
        }
        let horizon = now.addingTimeInterval(48 * 3600)
        for item in snapshot.scheduleItems where item.hasTime {
            if let start = item.parsedStartDate(calendar: cal) {
                let flip = start.addingTimeInterval(60)
                if flip > now && flip < horizon {
                    refreshDates.append(flip)
                }
            }
        }

        let uniqueSorted = Array(Set(refreshDates.map { Int($0.timeIntervalSince1970) }))
            .sorted()
            .map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let entries = uniqueSorted.map { dt in
            InterviewWidgetEntry(date: dt, snapshot: snapshot, selectedSheetID: sheetID, selectedSheetFallbackName: fallbackName)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func resolvedSheetID(from configuration: InterviewScheduleWidgetConfiguration) -> String? {
        guard let raw = configuration.sheet?.id, !raw.isEmpty, raw != WidgetJobSheetEntity.allID else {
            return nil
        }
        return raw
    }

    private func load() -> InterviewWidgetSnapshot? {
        guard let folder = WidgetWorkspace.containerURL() else { return nil }
        return InterviewWidgetSnapshot.load(from: folder)
    }
}

struct InterviewWidget: Widget {
    let kind = "Way2OfferInterview"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: InterviewScheduleWidgetConfiguration.self, provider: InterviewWidgetProvider()) { entry in
            InterviewScheduleWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Interview schedule / 面试日程")
        .description("Upcoming interviews, awaiting results, and application overview by sheet. / 查看待面试日程、已面试待结果与分表投递情况。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct InterviewScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: InterviewWidgetEntry

    private var isChinese: Bool { Locale.current.language.languageCode?.identifier == "zh" }
    private func text(_ zh: String, _ en: String) -> String { isChinese ? zh : en }

    private var schedule: ResolvedWidgetSchedule {
        entry.snapshot?.resolvedSchedule(sheetID: entry.selectedSheetID, at: entry.date)
            ?? ResolvedWidgetSchedule(
                sheet: nil, stats: .empty, upcoming: [], awaitingResult: [], inProgressFallback: [], todayUpcomingCount: 0
            )
    }

    private var activeSheetName: String? {
        schedule.sheet?.name ?? (entry.selectedSheetID != nil ? entry.selectedSheetFallbackName : nil)
    }

    private var activeSheetColor: String {
        schedule.sheet?.color ?? "blue"
    }

    private var boardURL: URL {
        WidgetScheduleFormatter.applicationsURL(sheetID: entry.selectedSheetID, recordID: nil)
    }

    private func itemURL(_ item: WidgetScheduleItem) -> URL {
        WidgetScheduleFormatter.applicationsURL(sheetID: entry.selectedSheetID, recordID: item.recordID)
    }

    private var accent: Color {
        WidgetSchedulePalette.primaryAccent(colorScheme: colorScheme, renderingMode: renderingMode)
    }

    private var urgentOrange: Color {
        WidgetSchedulePalette.urgentOrange(colorScheme: colorScheme, renderingMode: renderingMode)
    }

    private var awaitingAmber: Color {
        WidgetSchedulePalette.awaitingAmber(colorScheme: colorScheme, renderingMode: renderingMode)
    }

    private var offerGreen: Color {
        WidgetSchedulePalette.offerGreen(renderingMode: renderingMode)
    }

    private var line: Color { Color.primary.opacity(0.09) }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: smallLayout
            case .systemLarge: largeLayout
            default: mediumLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Color.primary)
        .widgetURL(boardURL)
    }

    // MARK: - Small

    private var smallLayout: some View {
        let topPair = schedule.displayRows(limit: 1).first
        let remaining = max(0, schedule.orderedItems.count - (topPair?.status == .inProgress ? 0 : 1))

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                iconBadge(size: 20, iconSize: 9.5)
                Text(activeSheetName ?? text("面试日程", "Schedule"))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if schedule.todayUpcomingCount > 0 {
                    Circle().fill(urgentOrange).frame(width: 6.5, height: 6.5)
                } else if !schedule.upcoming.isEmpty {
                    Circle().fill(accent).frame(width: 6, height: 6)
                } else if !schedule.awaitingResult.isEmpty {
                    Circle().fill(awaitingAmber).frame(width: 6, height: 6)
                }
            }

            if let pair = topPair {
                let item = pair.item
                let topStatus = pair.status
                let dateInfo = WidgetScheduleFormatter.relativeDateInfo(
                    for: item, status: topStatus, at: entry.date, isChinese: isChinese
                )
                let dateColor: Color = {
                    switch topStatus {
                    case .upcoming: return dateInfo.isToday ? urgentOrange : accent
                    case .awaitingResult: return awaitingAmber
                    case .inProgress: return .secondary
                    }
                }()

                Link(destination: itemURL(item)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(dateInfo.label)
                            .font(.system(size: 11, weight: topStatus == .inProgress ? .medium : .bold))
                            .monospacedDigit()
                            .foregroundStyle(dateColor)
                            .lineLimit(1)

                        Text(item.company)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)

                        WidgetStyleBStagePill(
                            item: item,
                            status: topStatus,
                            compact: true,
                            isChinese: isChinese,
                            colorScheme: colorScheme,
                            renderingMode: renderingMode
                        )

                        if !item.role.isEmpty {
                            Text(item.role)
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        if remaining > 0 {
                            Text(text("另有 \(remaining) 场待跟进", "+\(remaining) more"))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            } else {
                Spacer(minLength: 2)
                HStack(alignment: .lastTextBaseline, spacing: 0) {
                    metric(value: "\(schedule.stats.totalCount)", label: text("总投递", "Applied"), valueSize: 20, labelSize: 9)
                    Spacer(minLength: 8)
                    metric(value: "\(schedule.stats.interviewCount)", label: text("累计面试", "Interview"), valueSize: 20, labelSize: 9)
                }
                Text(text("暂无待面或推进记录", "No active interviews"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Rectangle().fill(line).frame(height: 0.7)

            HStack(spacing: 6) {
                Text(text("投递 \(schedule.stats.totalCount)", "All \(schedule.stats.totalCount)"))
                Text("·").opacity(0.5)
                Text(text("面 \(schedule.stats.interviewCount)", "Iv \(schedule.stats.interviewCount)"))
                if schedule.stats.offerCount > 0 {
                    Text("·").opacity(0.5)
                    Text("Offer \(schedule.stats.offerCount)")
                        .foregroundStyle(offerGreen)
                        .fontWeight(.semibold)
                }
            }
            .font(.system(size: 9.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    // MARK: - Medium (Plan A: Schedule List + Funnel Footer)

    private var mediumLayout: some View {
        let visiblePairs = schedule.displayRows(limit: 3)
        let shownInterviewCount = visiblePairs.filter { $0.status != .inProgress }.count
        let overflowCount = max(0, schedule.orderedItems.count - shownInterviewCount)
        let hasTimedRow = visiblePairs.contains { $0.status == .upcoming && $0.item.timeSuffix != nil }
        let dateWidth: CGFloat = hasTimedRow ? 60 : 36

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                iconBadge(size: 21, iconSize: 10)
                Text(text("面试日程", "Interview Schedule"))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let sheetName = activeSheetName {
                    sheetPill(name: sheetName, colorName: activeSheetColor)
                }
                Spacer(minLength: 4)
                headerStatusPill
            }

            if visiblePairs.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(text("近期暂无待面试或推进中记录", "No upcoming or active applications"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                GeometryReader { geo in
                    let count = visiblePairs.count
                    let spacing: CGFloat = count >= 3 ? 3 : 5
                    let rowH = min(28, max(20, (geo.size.height - spacing * CGFloat(max(0, count - 1))) / CGFloat(max(1, count))))
                    VStack(alignment: .leading, spacing: spacing) {
                        ForEach(visiblePairs, id: \.item.id) { pair in
                            WidgetScheduleRowView(
                                item: pair.item,
                                status: pair.status,
                                entryDate: entry.date,
                                destinationURL: itemURL(pair.item),
                                compact: true,
                                showNote: false,
                                dateColumnWidth: dateWidth,
                                isChinese: isChinese,
                                colorScheme: colorScheme,
                                renderingMode: renderingMode
                            )
                            .frame(height: rowH)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }

            Rectangle().fill(line).frame(height: 0.7)

            funnelFooterBar(overflowCount: overflowCount)
        }
    }

    // MARK: - Large

    private var largeLayout: some View {
        let visiblePairs = schedule.displayRows(limit: 5)
        let visibleUpcoming = visiblePairs.filter { $0.status == .upcoming }.map(\.item)
        let visibleAwaiting = visiblePairs.filter { $0.status == .awaitingResult }.map(\.item)
        let visibleFallback = visiblePairs.filter { $0.status == .inProgress }.map(\.item)
        let shownCount = visiblePairs.count
        let shownInterviewCount = visibleUpcoming.count + visibleAwaiting.count
        let overflowCount = max(0, schedule.orderedItems.count - shownInterviewCount)
        let showNotes = shownCount <= 3
        let hasTimedRow = visiblePairs.contains { $0.status == .upcoming && $0.item.timeSuffix != nil }
        let dateWidth: CGFloat = hasTimedRow ? 70 : 42

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                iconBadge(size: 24, iconSize: 11)
                Text(text("面试日程", "Interview Schedule"))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if let sheetName = activeSheetName {
                    sheetPill(name: sheetName, colorName: activeSheetColor)
                }
                Spacer(minLength: 4)
                Text(WidgetScheduleFormatter.headerDateString(at: entry.date, isChinese: isChinese))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // Compact secondary funnel overview strip
            Link(destination: boardURL) {
                HStack(spacing: 0) {
                    metric(value: "\(schedule.stats.totalCount)", label: text("总投递", "Applied"), valueSize: 18, labelSize: 9.5)
                    Spacer(minLength: 6)
                    metric(value: "\(schedule.stats.inProgressCount)", label: text("流程中", "Active"), valueSize: 18, labelSize: 9.5)
                    Spacer(minLength: 6)
                    metric(value: "\(schedule.stats.interviewCount)", label: text("累计面试", "Interviews"), valueSize: 18, labelSize: 9.5)
                    Spacer(minLength: 6)
                    metric(
                        value: "\(schedule.stats.offerCount)",
                        label: "Offer",
                        valueSize: 18,
                        labelSize: 9.5,
                        valueColor: schedule.stats.offerCount > 0 ? offerGreen : .primary
                    )
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(.plain)

            if shownCount == 0 {
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(.secondary)
                    Text(text("暂无待面试或推进中记录", "No upcoming or active applications"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(text("在投递进度表添加面试时间后自动同步", "Add interview dates in the tracker to sync here"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if !visibleUpcoming.isEmpty {
                        sectionHeader(
                            title: text("待面试", "Upcoming"),
                            count: schedule.upcoming.count,
                            tint: schedule.todayUpcomingCount > 0 ? urgentOrange : accent
                        )
                        VStack(spacing: 4) {
                            ForEach(visibleUpcoming) { item in
                                WidgetScheduleRowView(
                                    item: item,
                                    status: .upcoming,
                                    entryDate: entry.date,
                                    destinationURL: itemURL(item),
                                    compact: false,
                                    showNote: showNotes,
                                    dateColumnWidth: dateWidth,
                                    isChinese: isChinese,
                                    colorScheme: colorScheme,
                                    renderingMode: renderingMode
                                )
                            }
                        }
                    }

                    if !visibleAwaiting.isEmpty {
                        sectionHeader(
                            title: text("已面试 · 待结果", "Awaiting Result"),
                            count: schedule.awaitingResult.count,
                            tint: awaitingAmber
                        )
                        .padding(.top, visibleUpcoming.isEmpty ? 0 : 2)
                        VStack(spacing: 4) {
                            ForEach(visibleAwaiting) { item in
                                WidgetScheduleRowView(
                                    item: item,
                                    status: .awaitingResult,
                                    entryDate: entry.date,
                                    destinationURL: itemURL(item),
                                    compact: false,
                                    showNote: showNotes,
                                    dateColumnWidth: dateWidth,
                                    isChinese: isChinese,
                                    colorScheme: colorScheme,
                                    renderingMode: renderingMode
                                )
                            }
                        }
                    }

                    if !visibleFallback.isEmpty {
                        sectionHeader(
                            title: text("推进中", "In Progress"),
                            count: schedule.inProgressFallback.count,
                            tint: .secondary
                        )
                        .padding(.top, shownInterviewCount == 0 ? 0 : 2)
                        VStack(spacing: 4) {
                            ForEach(visibleFallback) { item in
                                WidgetScheduleRowView(
                                    item: item,
                                    status: .inProgress,
                                    entryDate: entry.date,
                                    destinationURL: itemURL(item),
                                    compact: false,
                                    showNote: false,
                                    dateColumnWidth: dateWidth,
                                    isChinese: isChinese,
                                    colorScheme: colorScheme,
                                    renderingMode: renderingMode
                                )
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                if overflowCount > 0 {
                    Text(text("另有 \(overflowCount) 场待跟进", "+\(overflowCount) more"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Link(destination: boardURL) {
                    HStack(spacing: 3) {
                        Text(text("打开投递进度表", "Open Tracker"))
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Shared UI

    private func iconBadge(size: CGFloat, iconSize: CGFloat) -> some View {
        Image(systemName: "calendar.badge.clock")
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(accent)
            .frame(width: size, height: size)
            .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 6.5))
            .widgetAccentable()
    }

    private func sheetPill(name: String, colorName: String) -> some View {
        let c = WidgetSchedulePalette.colors(for: colorName, colorScheme: colorScheme, renderingMode: renderingMode)
        return HStack(spacing: 3.5) {
            Circle().fill(c.fg).frame(width: 5, height: 5)
            Text(name).font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(c.fg)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(c.bg, in: Capsule())
    }

    private var headerStatusPill: some View {
        let (title, tint, highlighted): (String, Color, Bool) = {
            if schedule.todayUpcomingCount > 0 {
                return (text("今日 \(schedule.todayUpcomingCount) 场", "\(schedule.todayUpcomingCount) today"), urgentOrange, true)
            }
            if !schedule.upcoming.isEmpty {
                return (text("待面 \(schedule.upcoming.count) 场", "\(schedule.upcoming.count) upcoming"), accent, true)
            }
            if !schedule.awaitingResult.isEmpty {
                return (text("待结果 \(schedule.awaitingResult.count)", "\(schedule.awaitingResult.count) pending"), awaitingAmber, true)
            }
            return (text("投递进度", "Tracker"), .secondary, false)
        }()

        return Link(destination: boardURL) {
            HStack(spacing: 3) {
                Text(title).font(.system(size: 9.5, weight: .semibold)).monospacedDigit().lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 7.5, weight: .bold)).opacity(0.75)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(highlighted ? tint.opacity(0.13) : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func funnelFooterBar(overflowCount: Int) -> some View {
        Link(destination: boardURL) {
            HStack(spacing: 8) {
                footerStat(dot: accent, label: text("投递", "All"), value: schedule.stats.totalCount)
                footerStat(
                    dot: WidgetSchedulePalette.colors(for: "indigo", colorScheme: colorScheme, renderingMode: renderingMode).fg,
                    label: text("流程中", "Active"),
                    value: schedule.stats.inProgressCount
                )
                footerStat(
                    dot: WidgetSchedulePalette.colors(for: "purple", colorScheme: colorScheme, renderingMode: renderingMode).fg,
                    label: text("面试", "Iv"),
                    value: schedule.stats.interviewCount
                )
                footerStat(dot: offerGreen, label: "Offer", value: schedule.stats.offerCount)
                Spacer(minLength: 2)
                if overflowCount > 0 {
                    Text("+\(overflowCount)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary.opacity(0.75))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func footerStat(dot: Color, label: String, value: Int) -> some View {
        HStack(spacing: 3) {
            Circle().fill(dot).frame(width: 4.5, height: 4.5)
            Text(label).font(.system(size: 9.5)).foregroundStyle(.secondary)
            Text("\(value)")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func sectionHeader(title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 5.5, height: 5.5)
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("\(count)")
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .padding(.horizontal, 5).padding(.vertical, 0.5)
                .background(tint.opacity(0.13), in: Capsule())
            Spacer(minLength: 0)
        }
    }

    private func metric(value: String, label: String, valueSize: CGFloat, labelSize: CGFloat, valueColor: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(value)
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: labelSize))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
