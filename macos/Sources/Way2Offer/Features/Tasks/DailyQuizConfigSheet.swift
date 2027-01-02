import SwiftUI

struct DailyQuizConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore

    @State private var enabled = true
    @State private var completionRequired = true
    @State private var regenerateToday = false
    @State private var spec = DailyQuizSpec()

    var body: some View {
        let dayKey = WorkspaceData.dayKey(store.data.currentDay)
        let analytics = interview.buildDailyQuizAnalytics(spec: spec, on: store.data.currentDay)
        let avail = analytics.availableBySection
        let total = spec.totalQuota
        let todayStarted = interview.todayPrimaryDailyQuizSession(dayKey: dayKey)?.events.contains(where: { !$0.disposition.isEmpty }) == true

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("每日小测配比设置", "Daily Quiz Configuration"))
                Spacer()
                DQSheetCloseButton(action: { dismiss() }, label: store.text("关闭", "Close"))
            }

            HStack {
                Text(store.text("在每日任务中固定每日小测", "Pin Daily Quiz in Daily Tasks"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Toggle("", isOn: $enabled).toggleStyle(.switch).labelsHidden()
            }
            .padding(11)
            .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(store.text("各分区每日抽题数", "Questions per Section"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Text(store.text("每日共 \(total) 题", "Total \(total) Qs"))
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DQStyle.accent).monospacedDigit()
                }
                quotaRow(title: "项目", color: DQOptionPalette.color(at: 0), value: $spec.projectQuota, avail: avail["项目"] ?? 0, total: total)
                quotaRow(title: "八股", color: DQOptionPalette.color(at: 1), value: $spec.knowledgeQuota, avail: avail["八股"] ?? 0, total: total)
                quotaRow(title: "算法", color: DQOptionPalette.color(at: 3), value: $spec.algorithmQuota, avail: avail["算法"] ?? 0, total: total)
                quotaRow(title: "实习/正职", color: DQOptionPalette.color(at: 4), value: $spec.experienceQuota, avail: avail["实习/正职"] ?? 0, total: total)
            }
            .padding(11)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(store.text("仅从背诵题库抽题", "Draw from Memorization Bank only"))
                    Spacer()
                    Toggle("", isOn: $spec.onlyMemorizationBank).toggleStyle(.switch).labelsHidden()
                }
                HStack {
                    Text(store.text("计入每日达标底线", "Count toward daily baseline"))
                    Spacer()
                    Toggle("", isOn: $completionRequired).toggleStyle(.switch).labelsHidden()
                }
                HStack {
                    Text(store.text("复习题上限", "Review cap"))
                    Spacer()
                    ForEach([0.2, 0.4, 0.6], id: \.self) { r in
                        let sel = abs(spec.reviewRatioCap - r) < 0.05
                        Button("\(Int(r * 100))%") { spec.reviewRatioCap = r }
                            .buttonStyle(DQButtonStyle(prominent: sel))
                    }
                }
            }
            .font(.system(size: 12.5))
            .padding(11)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))

            if todayStarted {
                Toggle(store.text("重置今日小测卷", "Regenerate today's quiz"), isOn: $regenerateToday)
                    .toggleStyle(.checkbox).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            }

            HStack {
                Spacer()
                Button {
                    if store.configureDailyQuiz(spec: spec, enabled: enabled, completionRequired: completionRequired) {
                        interview.resetDailyQuizIfNeeded(dayKey: dayKey, force: regenerateToday)
                        store.syncDailyQuizProgress(interview.todayDailyQuizCounts(dayKey: dayKey))
                        store.postToast(enabled ? store.text("已保存每日小测配比", "Saved Daily Quiz quotas") : store.text("已暂停每日小测", "Paused Daily Quiz"))
                        dismiss()
                    }
                } label: {
                    Label(store.text("保存配比", "Save"), systemImage: "checkmark")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(total < 1 || total > 100)
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(DQStyle.canvas)
        .onAppear {
            if let existing = store.dailyQuizTask ?? store.pausedDailyQuizTask {
                if let dq = existing.dailyQuiz { spec = dq }
                enabled = existing.isLearningActive
                completionRequired = existing.isRequired
            }
        }
    }

    private func quotaRow(title: String, color: Color, value: Binding<Int>, avail: Int, total: Int) -> some View {
        let pct = total > 0 ? Int((Double(value.wrappedValue) * 100.0 / Double(total)).rounded()) : 0
        return HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).font(.system(size: 13, weight: .medium))
            Text(store.text("可用 \(avail) 题 · \(pct)%", "\(avail) avail · \(pct)%"))
                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
            Spacer()
            Button { value.wrappedValue = max(0, value.wrappedValue - 1) } label: {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
            }.buttonStyle(DQIconButtonStyle()).disabled(value.wrappedValue <= 0)
            Text("\(value.wrappedValue)")
                .font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 28)
            Button { value.wrappedValue = min(100, value.wrappedValue + 1) } label: {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold)).frame(width: 18, height: 18)
            }.buttonStyle(DQIconButtonStyle()).disabled(value.wrappedValue >= 100)
        }
    }
}
