import SwiftUI
import WidgetKit

struct InterviewWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: InterviewWidgetSnapshot?
}

#if DEBUG
enum InterviewWidgetEntryPreview {
    static func make() -> InterviewWidgetEntry {
        InterviewWidgetEntry(date: .now, snapshot: InterviewWidgetSnapshot(
            finishedSessions: 12,
            monthSessions: 4,
            scoredAnswers: 86,
            averageScore: 84,
            latestRole: "AI Agent 后端",
            latestAverage: 86,
            latestDate: .now,
            dueReviews: 6,
            questionCount: 168,
            freeSessionsCount: 5,
            monthFreeSessions: 3,
            memorizationDays: 9,
            latestKind: "free",
            memorizationBankCount: 120,
            projectDocCount: 4
        ))
    }
}
#endif

private struct InterviewWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> InterviewWidgetEntry {
        InterviewWidgetEntry(date: .now, snapshot: .init(
            finishedSessions: 12,
            monthSessions: 4,
            scoredAnswers: 86,
            averageScore: 84,
            latestRole: "后端工程师",
            latestAverage: 86,
            latestDate: .now,
            dueReviews: 6,
            questionCount: 168,
            freeSessionsCount: 5,
            monthFreeSessions: 3,
            memorizationDays: 9,
            latestKind: "bank",
            memorizationBankCount: 120,
            projectDocCount: 4
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (InterviewWidgetEntry) -> Void) {
        completion(InterviewWidgetEntry(date: .now, snapshot: load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<InterviewWidgetEntry>) -> Void) {
        let now = Date()
        let entry = InterviewWidgetEntry(date: now, snapshot: load())
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60))))
    }

    private func load() -> InterviewWidgetSnapshot? {
        guard let folder = WidgetWorkspace.containerURL() else { return nil }
        return InterviewWidgetSnapshot.load(from: folder)
    }
}

struct InterviewWidget: Widget {
    let kind = "Way2OfferInterview"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: InterviewWidgetProvider()) { entry in
            InterviewWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Mock interview / 模拟面试")
        .description("Launch free AI interview, bank practice, memorization, or review. / 一键进入自由 AI 面试、知识库面试、直接背诵与复盘。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct InterviewWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: InterviewWidgetEntry

    private var snapshot: InterviewWidgetSnapshot? { entry.snapshot }
    private var activeFreeRole: String? { snapshot?.activeFreeRole }
    private var activeBankRole: String? { snapshot?.activeRole }
    private var activeLabel: String? {
        if let role = activeFreeRole { return text("自由 AI · \(role)", "Free AI · \(role)") }
        if let role = activeBankRole { return text("知识库 · \(role)", "Bank · \(role)") }
        return nil
    }
    private var hasActive: Bool { activeFreeRole != nil || activeBankRole != nil }
    private var totalSessions: Int { snapshot?.totalFinishedPracticeSessions ?? 0 }
    private var monthSessions: Int { snapshot?.totalMonthPracticeSessions ?? 0 }
    private var memorizationDays: Int { snapshot?.memorizationDays ?? 0 }
    private var dueReviews: Int { snapshot?.dueReviews ?? 0 }
    private var questionCount: Int { snapshot?.questionCount ?? 0 }
    private var score: String { snapshot?.averageScore.map { "\(Int($0.rounded()))" } ?? "—" }

    private var isChinese: Bool { Locale.current.language.languageCode?.identifier == "zh" }
    private func text(_ zh: String, _ en: String) -> String { isChinese ? zh : en }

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
        .widgetURL(URL(string: "way2offer://interview"))
    }

    // MARK: - Small

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                iconBadge(size: 22, iconSize: 10.5)
                Text(text("模拟面试", "Interview"))
                    .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 2)
                if hasActive {
                    Circle().fill(successColor).frame(width: 6.5, height: 6.5)
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: 0) {
                metric(value: "\(totalSessions)", label: text("总场次", "Sessions"), valueSize: 20, labelSize: 9)
                Spacer(minLength: 6)
                metric(value: score, label: text("平均分", "Avg"), valueSize: 20, labelSize: 9)
            }
            .padding(.horizontal, 1)

            smallStatusLine

            Spacer(minLength: 0)

            HStack(spacing: 5) {
                if hasActive {
                    actionChip(
                        url: "way2offer://interview/continue",
                        icon: "arrow.forward",
                        title: text("继续", "Resume"),
                        prominent: true,
                        height: 27
                    )
                    iconActionChip(url: "way2offer://interview/memorize", icon: "text.book.closed.fill", label: text("直接背诵", "Memorize"), height: 27)
                } else {
                    actionChip(
                        url: "way2offer://interview/free",
                        icon: "sparkles",
                        title: text("自由 AI", "Free AI"),
                        prominent: true,
                        height: 27
                    )
                    iconActionChip(url: "way2offer://interview/bank", icon: "bubble.left.and.bubble.right.fill", label: text("知识库面试", "Bank interview"), height: 27)
                    iconActionChip(url: "way2offer://interview/memorize", icon: "text.book.closed.fill", label: text("直接背诵", "Memorize"), height: 27)
                }
            }
        }
    }

    @ViewBuilder
    private var smallStatusLine: some View {
        if let activeLabel {
            HStack(spacing: 4) {
                Circle().fill(successColor).frame(width: 5, height: 5)
                Text(activeLabel).lineLimit(1)
            }
            .font(.system(size: 9.5, weight: .medium)).foregroundStyle(successColor)
        } else if dueReviews > 0 {
            Link(destination: URL(string: "way2offer://interview/review")!) {
                Label(text("\(dueReviews) 题待复述", "\(dueReviews) due"), systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 9.5, weight: .medium)).foregroundStyle(accent)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
        } else {
            Text(text("题库 \(questionCount) 题 · 背诵 \(memorizationDays) 次", "\(questionCount) Qs · \(memorizationDays) memo"))
                .font(.system(size: 9.5)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    // MARK: - Medium

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                iconBadge(size: 22, iconSize: 10.5)
                Text(text("模拟面试", "Mock Interview"))
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                if dueReviews > 0 {
                    headerLinkPill(
                        url: "way2offer://interview/review",
                        icon: "clock.arrow.circlepath",
                        title: text("\(dueReviews) 题待复述", "\(dueReviews) due"),
                        highlighted: true
                    )
                } else {
                    headerLinkPill(
                        url: "way2offer://library",
                        icon: "books.vertical",
                        title: text("知识库 \(questionCount)", "Bank \(questionCount)"),
                        highlighted: false
                    )
                }
            }

            HStack(spacing: 0) {
                metric(value: "\(totalSessions)", label: text("累计面试", "Total"), valueSize: 19, labelSize: 9.5)
                Spacer(minLength: 4)
                metric(value: "\(monthSessions)", label: text("本月", "Month"), valueSize: 19, labelSize: 9.5)
                Spacer(minLength: 4)
                metric(value: score, label: text("平均分", "Avg"), valueSize: 19, labelSize: 9.5)
                Spacer(minLength: 4)
                metric(value: "\(memorizationDays)", label: text("直接背诵", "Memo"), valueSize: 19, labelSize: 9.5)
            }

            Rectangle().fill(line).frame(height: 0.7)

            latestSummaryRow(fontSize: 10)

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                if hasActive {
                    actionChip(url: "way2offer://interview/continue", icon: "arrow.forward", title: text("继续面试", "Continue"), prominent: true, height: 27)
                    actionChip(url: "way2offer://interview/free", icon: "sparkles", title: text("自由 AI", "Free AI"), prominent: false, height: 27)
                    actionChip(url: "way2offer://interview/memorize", icon: "text.book.closed.fill", title: text("直接背诵", "Memorize"), prominent: false, height: 27)
                } else {
                    actionChip(url: "way2offer://interview/free", icon: "sparkles", title: text("自由 AI", "Free AI"), prominent: true, height: 27)
                    actionChip(url: "way2offer://interview/bank", icon: "bubble.left.and.bubble.right.fill", title: text("知识库面试", "Bank"), prominent: false, height: 27)
                    actionChip(url: "way2offer://interview/memorize", icon: "text.book.closed.fill", title: text("直接背诵", "Memorize"), prominent: false, height: 27)
                }
            }
        }
    }

    // MARK: - Large

    private var largeLayout: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                iconBadge(size: 26, iconSize: 12)
                Text(text("模拟面试", "Mock Interview"))
                    .font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                headerLinkPill(
                    url: "way2offer://library",
                    icon: "books.vertical",
                    title: text("知识库 · \(questionCount) 题", "Library · \(questionCount)"),
                    highlighted: false
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    metric(value: "\(totalSessions)", label: text("累计面试", "Sessions"), valueSize: 22, labelSize: 10)
                    Spacer(minLength: 6)
                    metric(value: "\(monthSessions)", label: text("本月练习", "Month"), valueSize: 22, labelSize: 10)
                    Spacer(minLength: 6)
                    metric(value: score, label: text("平均分", "Avg Score"), valueSize: 22, labelSize: 10)
                    Spacer(minLength: 6)
                    metric(value: "\(memorizationDays)", label: text("直接背诵", "Memo"), valueSize: 22, labelSize: 10)
                }
                Rectangle().fill(line).frame(height: 0.7)
                HStack(spacing: 8) {
                    Text(breakdownLine)
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 7) {
                if let activeLabel {
                    Link(destination: URL(string: "way2offer://interview/continue")!) {
                        HStack(spacing: 7) {
                            Circle().fill(successColor).frame(width: 7, height: 7)
                            Text(text("进行中：\(activeLabel)", "In progress: \(activeLabel)"))
                                .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(text("继续", "Resume"))
                                .font(.system(size: 10.5, weight: .semibold))
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(successColor)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(successColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                } else {
                    latestSummaryRow(fontSize: 11)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
                }

                if dueReviews > 0 {
                    Link(destination: URL(string: "way2offer://interview/review")!) {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 10.5, weight: .semibold))
                            Text(text("\(dueReviews) 道到期与薄弱题待复述", "\(dueReviews) due & weak questions"))
                                .font(.system(size: 11, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).opacity(0.75)
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)

            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    modeTile(
                        url: "way2offer://interview/free",
                        icon: "sparkles",
                        title: text("自由 AI 面试", "Free AI Interview"),
                        subtitle: text("按简历流式模拟", "Resume streaming"),
                        prominent: true
                    )
                    modeTile(
                        url: "way2offer://interview/bank",
                        icon: "bubble.left.and.bubble.right.fill",
                        title: text("知识库面试", "Bank Interview"),
                        subtitle: text("抽题问答与评分", "Scored bank Q&A"),
                        prominent: false
                    )
                }
                GridRow {
                    modeTile(
                        url: "way2offer://interview/memorize",
                        icon: "text.book.closed.fill",
                        title: text("直接背诵", "Memorize"),
                        subtitle: text("生成每日背诵清单", "Daily review list"),
                        prominent: false
                    )
                    if dueReviews > 0 {
                        modeTile(
                            url: "way2offer://interview/review",
                            icon: "arrow.triangle.2.circlepath",
                            title: text("到期复盘", "Due Review"),
                            subtitle: text("\(dueReviews) 题待巩固", "\(dueReviews) due now"),
                            prominent: false
                        )
                    } else {
                        modeTile(
                            url: "way2offer://library",
                            icon: "square.grid.2x2.fill",
                            title: text("知识库", "Library"),
                            subtitle: text("题库与全景文档", "Bank & docs"),
                            prominent: false
                        )
                    }
                }
            }
        }
    }

    // MARK: - Shared Components

    private var breakdownLine: String {
        let bank = snapshot?.finishedSessions ?? 0
        let free = snapshot?.freeSessionsCount ?? 0
        let docs = snapshot?.projectDocCount ?? 0
        if docs > 0 {
            return text("知识库 \(bank) 场 · 自由 AI \(free) 场 · 全景文档 \(docs) 篇", "Bank \(bank) · Free AI \(free) · \(docs) docs")
        }
        return text("知识库 \(bank) 场 · 自由 AI \(free) 场", "Bank \(bank) · Free AI \(free)")
    }

    private func latestSummaryRow(fontSize: CGFloat) -> some View {
        HStack(spacing: 5) {
            if let activeLabel {
                Circle().fill(successColor).frame(width: 6, height: 6)
                Text(text("进行中：\(activeLabel)", "Active: \(activeLabel)"))
                    .foregroundStyle(successColor).fontWeight(.medium).lineLimit(1)
            } else if let latestRole = snapshot?.latestRole {
                let kindTag: String = switch snapshot?.latestKind {
                case "external": text("外部 AI", "External AI")
                case "free": text("自由 AI", "Free AI")
                default: text("知识库", "Bank")
                }
                let kindIcon = (snapshot?.latestKind == "free" || snapshot?.latestKind == "external")
                    ? "sparkles"
                    : "arrow.uturn.forward.circle.fill"
                Image(systemName: kindIcon)
                    .foregroundStyle(accent)
                Text(kindTag)
                    .font(.system(size: fontSize - 1, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 4.5).padding(.vertical, 1)
                    .background(accent.opacity(0.11), in: Capsule())
                Text(latestRole).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 3)
                if let latestAverage = snapshot?.latestAverage {
                    Text(text("\(Int(latestAverage.rounded())) 分", "\(Int(latestAverage.rounded()))"))
                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(.primary)
                }
            } else {
                Image(systemName: "sparkles").foregroundStyle(accent)
                Text(text("还没有面试记录，挑一种模式开始吧", "No sessions yet — pick a mode to start"))
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: fontSize))
    }

    private func iconBadge(size: CGFloat, iconSize: CGFloat) -> some View {
        Image(systemName: "quote.bubble.fill")
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(accent)
            .frame(width: size, height: size)
            .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
            .widgetAccentable()
    }

    private func headerLinkPill(url: String, icon: String, title: String, highlighted: Bool) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 3.5) {
                Image(systemName: icon).font(.system(size: 9, weight: .semibold))
                Text(title).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 7.5, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(highlighted ? accent : Color.secondary)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background((highlighted ? accent.opacity(0.11) : Color.primary.opacity(0.06)), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func metric(value: String, label: String, valueSize: CGFloat, labelSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(value)
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: labelSize))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var prominentForeground: Color {
        renderingMode == .fullColor ? Color.white : Color.primary
    }

    private func actionChip(url: String, icon: String, title: String, prominent: Bool, height: CGFloat) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 9.5, weight: .semibold))
                Text(title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(prominent ? prominentForeground : Color.primary)
            .frame(maxWidth: .infinity).frame(height: height)
            .padding(.horizontal, 6)
            .background(prominent ? accentFill : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            .widgetAccentable(prominent)
        }
        .buttonStyle(.plain)
    }

    private func iconActionChip(url: String, icon: String, label: String, height: CGFloat) -> some View {
        Link(destination: URL(string: url)!) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 28, height: height)
                .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func modeTile(url: String, icon: String, title: String, subtitle: String, prominent: Bool) -> some View {
        Link(destination: URL(string: url)!) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(prominent ? prominentForeground : accent)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(prominent ? prominentForeground : Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(prominent ? prominentForeground.opacity(0.8) : Color.secondary.opacity(0.75))
                }
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(prominent ? prominentForeground.opacity(0.82) : Color.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(prominent ? accentFill : Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(prominent ? Color.clear : line, lineWidth: 0.7))
            .widgetAccentable(prominent)
        }
        .buttonStyle(.plain)
    }

    private var accent: Color {
        if renderingMode != .fullColor { return .primary }
        return colorScheme == .dark ? Color(red: 0.37, green: 0.72, blue: 0.95) : Color(red: 0.09, green: 0.35, blue: 0.62)
    }

    private var accentFill: Color {
        if renderingMode != .fullColor { return Color.primary.opacity(0.22) }
        return colorScheme == .dark ? Color(red: 0.14, green: 0.43, blue: 0.72) : Color(red: 0.09, green: 0.35, blue: 0.62)
    }

    private var successColor: Color {
        if renderingMode != .fullColor { return .primary }
        return DayStatus.excellent.color
    }

    private var line: Color { Color.primary.opacity(0.09) }
}
