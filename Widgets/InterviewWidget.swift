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
            finishedSessions: 12, monthSessions: 4, scoredAnswers: 86, averageScore: 82,
            latestRole: "后端工程师", latestAverage: 85, latestDate: .now, dueReviews: 6, questionCount: 120
        ))
    }
}
#endif

private struct InterviewWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> InterviewWidgetEntry {
        InterviewWidgetEntry(date: .now, snapshot: .init(finishedSessions: 12, monthSessions: 4, scoredAnswers: 86,
                                                          averageScore: 82, latestRole: "后端工程师", latestAverage: 85,
                                                          latestDate: .now, dueReviews: 6, questionCount: 120))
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
        .description("Start or resume an interview and see your practice record. / 开始或继续面试，查看练习记录。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct InterviewWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: InterviewWidgetEntry

    private var active: Bool { entry.snapshot?.activeRole != nil }
    private var score: String { entry.snapshot?.averageScore.map { "\(Int($0.rounded()))" } ?? "—" }
    private var compactMedium: Bool { family == .systemMedium }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : (compactMedium ? 5 : 12)) {
            header
            if family == .systemSmall {
                smallMetrics
            } else {
                expandedMetrics
            }
            Spacer(minLength: 0)
            startButton
        }
        .padding(family == .systemSmall ? 13 : (compactMedium ? 11 : 16))
        .foregroundStyle(ink)
        .widgetURL(URL(string: "way2offer://interview"))
    }

    private var isChinese: Bool {
        Locale.current.language.languageCode?.identifier == "zh"
    }
    private func text(_ zh: String, _ en: String) -> String { isChinese ? zh : en }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "quote.bubble.fill")
                .font(.system(size: compactMedium ? 11 : 13, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: compactMedium ? 22 : 28, height: compactMedium ? 22 : 28)
                .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
            Text(text("模拟面试", "Mock Interview")).font(.system(size: compactMedium ? 12 : 13, weight: .semibold))
            Spacer(minLength: 0)
        }
    }

    private var smallMetrics: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            metric(value: "\(entry.snapshot?.finishedSessions ?? 0)", label: text("场面试", "Sessions"))
            Spacer(minLength: 4)
            metric(value: score, label: text("平均分", "Average"))
        }
        .padding(.horizontal, 2)
    }

    private var expandedMetrics: some View {
        VStack(alignment: .leading, spacing: compactMedium ? 4 : 11) {
            HStack(spacing: 0) {
                metric(value: "\(entry.snapshot?.finishedSessions ?? 0)", label: text("累计场次", "Total"))
                Spacer()
                metric(value: "\(entry.snapshot?.monthSessions ?? 0)", label: text("本月", "Month"))
                Spacer()
                metric(value: score, label: text("平均分", "Average"))
            }
            Rectangle().fill(line).frame(height: 1)
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.forward.circle.fill").foregroundStyle(accent)
                Text(entry.snapshot?.latestRole.map { text("最近：\($0)", "Latest: \($0)") } ?? text("尚无面试记录", "No sessions yet"))
                    .lineLimit(1)
                Spacer(minLength: 3)
                if let latestAverage = entry.snapshot?.latestAverage {
                    Text(text("\(Int(latestAverage.rounded())) 分", "\(Int(latestAverage.rounded()))")).fontWeight(.semibold).monospacedDigit()
                }
            }
            .font(.system(size: compactMedium ? 10 : 11)).foregroundStyle(secondary)
            if let snapshot = entry.snapshot, snapshot.dueReviews > 0 {
                Label(text("\(snapshot.dueReviews) 道题待复述", "\(snapshot.dueReviews) due for review"), systemImage: "clock.arrow.circlepath")
                    .font(.system(size: compactMedium ? 9 : 10, weight: .medium)).foregroundStyle(accent)
            }
        }
    }

    private func metric(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: compactMedium ? 18 : 22, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
            Text(label).font(.system(size: compactMedium ? 9 : 10)).foregroundStyle(secondary).lineLimit(1)
        }
    }

    private var startButton: some View {
        Link(destination: URL(string: active ? "way2offer://interview/continue" : "way2offer://interview/start")!) {
            HStack(spacing: 6) {
                Image(systemName: active ? "arrow.forward" : "play.fill").font(.system(size: 10, weight: .bold))
                Text(active ? text("继续面试", "Continue") : text("开始面试", "Start")).font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold)).opacity(0.75)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11).frame(height: compactMedium ? 26 : 31)
            .background(accentFill, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(active ? text("继续模拟面试", "Continue mock interview") : text("开始模拟面试", "Start mock interview"))
    }

    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.37, green: 0.72, blue: 0.95) : Color(red: 0.09, green: 0.35, blue: 0.62)
    }
    private var accentFill: Color {
        colorScheme == .dark ? Color(red: 0.14, green: 0.43, blue: 0.72) : Color(red: 0.09, green: 0.35, blue: 0.62)
    }
    private var ink: Color { Color.primary }
    private var secondary: Color { Color.secondary }
    private var line: Color { Color.primary.opacity(0.09) }
}
