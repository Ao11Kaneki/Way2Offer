import SwiftUI

struct DailyQuizAnalyticsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    let onOpenConfig: () -> Void
    let onDrillTopic: (_ questionIDs: [String], _ title: String) -> Void

    var body: some View {
        let spec = (store.dailyQuizTask ?? store.pausedDailyQuizTask)?.dailyQuiz ?? DailyQuizSpec()
        let analytics = interview.buildDailyQuizAnalytics(spec: spec, on: store.data.currentDay)
        let totalQs = analytics.sections.reduce(0) { $0 + $1.total }
        let unseenQs = analytics.sections.reduce(0) { $0 + $1.unseen }
        let attentionQs = analytics.sections.reduce(0) { $0 + $1.attention }
        let coveredQs = totalQs - unseenQs
        let coveredPct = totalQs > 0 ? Int((Double(coveredQs) * 100.0 / Double(totalQs)).rounded()) : 0
        let maxDay = max(1, analytics.recentDays.map(\.answered).max() ?? 1)

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("每日小测掌握度看板", "Daily Quiz Mastery Dashboard"))
                Spacer()
                Button(store.text("调整配比", "Quotas")) {
                    dismiss()
                    onOpenConfig()
                }.buttonStyle(DQButtonStyle())
                DQSheetCloseButton(action: { dismiss() }, label: store.text("关闭", "Close"))
            }

            HStack(spacing: 10) {
                kpiBox(title: store.text("连续小测", "Streak"), value: "\(analytics.streakDays) \(store.text("天", "d"))", color: .orange)
                kpiBox(title: store.text("累计抽考", "Total Tested"), value: "\(analytics.totalAnswered) \(store.text("题次", "Qs"))", color: DQStyle.ink)
                kpiBox(title: analytics.usingMemorizationBank ? store.text("背诵库覆盖率", "Memo Coverage") : store.text("题库覆盖率", "Coverage"),
                       value: "\(coveredPct)% (\(coveredQs)/\(totalQs))", color: DQStyle.accent)
                kpiBox(title: store.text("待复测 / 薄弱", "Due & Weak"), value: "\(attentionQs) \(store.text("题", "Qs"))", color: .orange)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(store.text("各分区掌握度分布", "Section Mastery Breakdown"))
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            legendDot(DQStyle.success, store.text("已稳固(≥7d)", "Mastered"))
                            legendDot(DQStyle.accent, store.text("熟悉中", "Learning"))
                            legendDot(.orange, store.text("待复测/薄弱", "Due/Weak"))
                            legendDot(DQStyle.line, store.text("未覆盖", "Unseen"))
                        }
                        ForEach(analytics.sections.filter { $0.total > 0 || $0.section != "实习/正职" }) { s in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(s.section).font(.system(size: 12.5, weight: .medium))
                                    Spacer()
                                    Text(store.text("稳固 \(s.mastered) · 熟悉 \(s.learning) · 待巩固 \(s.attention) / 共 \(s.total) 题",
                                                    "\(s.mastered) mastered · \(s.learning) learning · \(s.attention) due / \(s.total)"))
                                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                                }
                                GeometryReader { geo in
                                    let denom = CGFloat(max(1, s.total))
                                    HStack(spacing: 0) {
                                        if s.mastered > 0 { Rectangle().fill(DQStyle.success).frame(width: geo.size.width * CGFloat(s.mastered) / denom) }
                                        if s.learning > 0 { Rectangle().fill(DQStyle.accent).frame(width: geo.size.width * CGFloat(s.learning) / denom) }
                                        if s.attention > 0 { Rectangle().fill(Color.orange).frame(width: geo.size.width * CGFloat(s.attention) / denom) }
                                        Spacer(minLength: 0)
                                    }
                                    .background(DQStyle.canvas)
                                    .clipShape(Capsule())
                                }.frame(height: 9)
                            }
                        }
                    }
                    .padding(14).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(DQStyle.line))

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(store.text("近 14 天小测趋势", "14-Day Activity"))
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            legendDot(DQStyle.success, store.text("熟练", "Mastered"))
                            legendDot(.orange, store.text("模糊", "Fuzzy"))
                            legendDot(.red.opacity(0.85), store.text("不会", "Unknown"))
                        }
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(analytics.recentDays) { d in
                                let barH = d.answered > 0 ? max(12.0, CGFloat(d.answered) / CGFloat(maxDay) * 68.0) : 4.0
                                VStack(spacing: 4) {
                                    VStack(spacing: 0) {
                                        if d.answered > 0 {
                                            let ans = CGFloat(max(1, d.answered))
                                            if d.unknown > 0 { Rectangle().fill(Color.red.opacity(0.85)).frame(height: barH * CGFloat(d.unknown) / ans) }
                                            if d.vague > 0 { Rectangle().fill(Color.orange).frame(height: barH * CGFloat(d.vague) / ans) }
                                            if d.known > 0 { Rectangle().fill(DQStyle.success).frame(height: barH * CGFloat(d.known) / ans) }
                                        } else {
                                            Rectangle().fill(DQStyle.line.opacity(0.6)).frame(height: 4)
                                        }
                                    }
                                    .frame(width: 18, height: barH)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .help("\(d.day): \(d.answered) 题（熟练率 \(d.masteryRate)%）")
                                    Text(String(d.day.suffix(2))).font(.system(size: 10)).monospacedDigit().foregroundStyle(DQStyle.secondary)
                                }.frame(maxWidth: .infinity)
                            }
                        }.frame(height: 92)
                    }
                    .padding(14).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(DQStyle.line))

                    if !analytics.weakTopics.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.text("薄弱主题", "Weak Topics"))
                                .font(.system(size: 13, weight: .semibold))
                            ForEach(analytics.weakTopics) { wt in
                                HStack {
                                    Text("[\(wt.section)] \(wt.topic)").font(.system(size: 12.5, weight: .medium))
                                    Text(store.text("薄弱 \(wt.weakCount)/\(wt.totalCount) 题", "\(wt.weakCount)/\(wt.totalCount) weak"))
                                        .font(.system(size: 11.5)).foregroundStyle(.orange).monospacedDigit()
                                    Spacer()
                                    Button {
                                        dismiss()
                                        onDrillTopic(wt.questionIDs, "\(wt.topic) · 薄弱专项加练")
                                    } label: {
                                        Label(store.text("突击", "Drill"), systemImage: "play.fill")
                                    }.buttonStyle(DQButtonStyle())
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                        .padding(14).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DQStyle.line))
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 660, height: 560)
        .background(DQStyle.canvas)
    }

    private func kpiBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            Text(value).font(.system(size: 16, weight: .semibold)).foregroundStyle(color).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
        }
    }
}
