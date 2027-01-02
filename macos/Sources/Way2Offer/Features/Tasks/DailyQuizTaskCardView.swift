import SwiftUI

struct DailyQuizTaskCardView: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    let task: LearningTask?
    var alignWithReorderHandle: Bool = false
    let onOpenConfig: () -> Void
    let onOpenAnalytics: () -> Void
    let onStartQuiz: (_ extra: Bool, _ reviewSession: InterviewSession?) -> Void
    let onDismissInvite: () -> Void

    @State private var hovering = false
    @State private var hoveringTitle = false
    @State private var hoveringTotal = false

    private static let sectionPaletteIndex: [String: Int] = [
        "项目": 0,
        "八股": 1,
        "算法": 3,
        "实习/正职": 4
    ]

    var body: some View {
        let dayKey = WorkspaceData.dayKey(store.data.currentDay)
        if let task {
            activeRow(task: task, dayKey: dayKey)
        } else {
            inviteRow
        }
    }

    private var inviteRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
            Text(store.text("每日小测", "Daily Quiz"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DQStyle.ink)
            Text(store.text("按自定义配比从背诵题库抽题", "Custom daily recall from your memorization bank"))
                .font(.system(size: 11.5))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(store.text("开启", "Enable"), action: onOpenConfig)
                .buttonStyle(DQButtonStyle())
            Button(action: onDismissInvite) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(DQIconButtonStyle())
            .help(store.text("关闭", "Dismiss"))
            .accessibilityLabel(store.text("关闭每日小测提示", "Dismiss Daily Quiz prompt"))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(DQStyle.surface.opacity(0.65)))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .foregroundStyle(DQStyle.line)
        )
    }

    private func activeRow(task: LearningTask, dayKey: String) -> some View {
        let spec = task.dailyQuiz ?? DailyQuizSpec()
        let counts = interview.todayDailyQuizCounts(dayKey: dayKey)
        let todaySess = interview.todayPrimaryDailyQuizSession(dayKey: dayKey)
        let analytics = interview.buildDailyQuizAnalytics(spec: spec, on: store.data.currentDay)
        let quotas: [(sec: String, want: Int, got: Int)] = [
            ("项目", spec.projectQuota, counts["项目"] ?? 0),
            ("八股", spec.knowledgeQuota, counts["八股"] ?? 0),
            ("算法", spec.algorithmQuota, counts["算法"] ?? 0),
            ("实习/正职", spec.experienceQuota, counts["实习/正职"] ?? 0)
        ].filter { $0.want > 0 || $0.got > 0 }

        let evs = todaySess?.events.filter { !$0.isFollowup } ?? []
        let answeredInSess = evs.filter { !$0.disposition.isEmpty }.count
        let dueCount = todaySess?.plan?.reviews.count ?? 0
        let isFinishedToday = todaySess.map { !$0.active } ?? false
        let barTint = task.isDone ? DQStyle.success : DQStyle.accent
        let unitText = store.text("题", "Q")
        let ctaTitle = isFinishedToday
            ? store.text("再加练", "Extra")
            : (todaySess != nil && answeredInSess > 0 ? store.text("继续小测", "Resume") : store.text("开始小测", "Start"))

        return HStack(spacing: 10) {
            if alignWithReorderHandle {
                Color.clear.frame(width: 10, height: 10).accessibilityHidden(true)
            }

            // 20x20 circular progress ring matching TaskRow checkbox
            Button {
                if isFinishedToday, let todaySess {
                    onStartQuiz(false, todaySess)
                } else {
                    onStartQuiz(false, nil)
                }
            } label: {
                ZStack {
                    Circle().stroke(task.isDone ? barTint : DQStyle.secondary.opacity(hovering ? 0.7 : 0.45), lineWidth: 1.5)
                    if task.isDone {
                        Circle().fill(barTint)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                    } else if task.progress > 0 {
                        Circle().trim(from: 0, to: min(1, max(0, task.progress)))
                            .stroke(DQStyle.accent.opacity(0.7), lineWidth: 2)
                            .rotationEffect(.degrees(-90)).padding(3)
                    }
                }.frame(width: 20, height: 20).frame(width: 28, height: 28).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(isFinishedToday ? store.text("查看今日复盘", "Review today") : store.text("开始今日小测", "Start Daily Quiz"))

            // Left title & metadata column (aligned identically to TaskRow)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(hoveringTitle ? DQStyle.accent : (task.isDone ? DQStyle.secondary : DQStyle.ink))
                        .underline(hoveringTitle)
                        .strikethrough(task.isDone, color: DQStyle.secondary.opacity(0.5))
                        .lineLimit(1)
                        .contentShape(Rectangle())
                        .onHover { hoveringTitle = $0 }
                        .onTapGesture { onOpenConfig() }
                        .help(store.text("配比设置", "Configure Daily Quiz"))
                }

                HStack(spacing: 6) {
                    Label(spec.onlyMemorizationBank ? store.text("背诵题库", "Memorization") : store.text("总题库", "All Bank"),
                          systemImage: "sparkles").lineLimit(1)
                    Text("·")
                    Label(store.text("每天", "Daily"), systemImage: "repeat")
                    if !task.isRequired {
                        Text(store.text("按需完成", "Optional"))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(DQStyle.canvas))
                            .overlay(Capsule().stroke(DQStyle.line))
                    }
                    if dueCount > 0 && !task.isDone {
                        Text(store.text("含复测 \(dueCount) 题", "\(dueCount) due"))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(DQStyle.soft))
                    }
                }
                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1).labelStyle(CompactLabelStyle())
            }
            .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)

            // Middle-right section pills (exact TaskOptionAccumulatedStrip style)
            if !quotas.isEmpty {
                VStack(alignment: .trailing, spacing: 4) {
                    if analytics.streakDays > 0 {
                        Button(action: onOpenAnalytics) {
                            Text(store.text("连续 \(analytics.streakDays) 天", "\(analytics.streakDays)d streak"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DQStyle.secondary)
                                .monospacedDigit()
                        }
                        .buttonStyle(DQIconButtonStyle())
                    }
                    HStack(spacing: 5) {
                        ForEach(quotas, id: \.sec) { q in
                            let col = DQOptionPalette.color(at: Self.sectionPaletteIndex[q.sec] ?? 0)
                            let met = q.want > 0 && q.got >= q.want
                            Button(action: onOpenConfig) {
                                HStack(spacing: 3.5) {
                                    Circle().fill(col).frame(width: 4.5, height: 4.5)
                                    Text(q.sec).foregroundStyle(DQStyle.secondary)
                                    Text(q.want > 0 ? "\(q.got)/\(q.want)" : "+\(q.got)")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(met ? DQStyle.success : DQStyle.ink.opacity(0.9))
                                        .monospacedDigit()
                                }
                                .font(.system(size: 10))
                                .padding(.horizontal, 6).padding(.vertical, 2.5)
                                .background(Capsule().fill(DQStyle.canvas.opacity(0.75)))
                                .overlay(Capsule().stroke(DQStyle.line.opacity(0.85)))
                            }
                            .buttonStyle(.plain)
                            .help(store.text("调整配比", "Adjust quotas"))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

            // Progress column (exact 110pt width matching TaskRow)
            VStack(alignment: .trailing, spacing: 2) {
                Button {
                    if isFinishedToday, let todaySess {
                        onStartQuiz(false, todaySess)
                    } else {
                        onStartQuiz(false, nil)
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(task.completed)").font(.system(size: 13, weight: .semibold)).contentTransition(.numericText())
                        Text("/ \(task.totalTarget) \(unitText)").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                }
                .buttonStyle(DQIconButtonStyle()).padding(.trailing, -7)

                ProgressBar(value: task.progress, tint: barTint).frame(width: 110)

                Button(action: onOpenAnalytics) {
                    Text(store.text("累计 \(analytics.totalAnswered) 题", "Total \(analytics.totalAnswered)"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(hoveringTotal ? DQStyle.ink : DQStyle.secondary)
                        .underline(hoveringTotal)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: 110, alignment: .trailing)
                        .contentShape(Rectangle())
                        .onHover { hoveringTotal = $0 }
                }
                .buttonStyle(.plain)
                .help(store.text("查看掌握度看板", "View mastery dashboard"))
            }
            .frame(width: 110, alignment: .trailing)

            // Quick action button (exact slot & style matching TaskRow's +1 QuickAddButton)
            HStack(spacing: 4) {
                Color.clear.frame(width: 22, height: 28).accessibilityHidden(true)
                QuickAddButton(title: ctaTitle) {
                    if isFinishedToday {
                        onStartQuiz(true, nil)
                    } else {
                        onStartQuiz(false, nil)
                    }
                }
            }

            // Right icons (exact alignment with TaskRow's note + ellipsis buttons)
            HStack(spacing: 0) {
                Button(action: onOpenAnalytics) {
                    Image(systemName: "chart.bar.xaxis").font(.system(size: 12))
                        .frame(width: 16, height: 22)
                }
                .buttonStyle(DQIconButtonStyle())
                .help(store.text("掌握度看板", "Mastery dashboard"))
                .accessibilityLabel(store.text("掌握度看板", "Mastery dashboard"))

                Menu {
                    Button(action: onOpenConfig) {
                        Label(store.text("配比设置…", "Quotas…"), systemImage: "slider.horizontal.3")
                    }
                    Button(action: onOpenAnalytics) {
                        Label(store.text("掌握度看板…", "Mastery stats…"), systemImage: "chart.bar.xaxis")
                    }
                    if let todaySess {
                        Button { onStartQuiz(false, todaySess) } label: {
                            Label(store.text("查看今日题目", "View today"), systemImage: "arrow.counterclockwise")
                        }
                    }
                    Button { onStartQuiz(true, nil) } label: {
                        Label(store.text("加练一组", "Extra round"), systemImage: "plus")
                    }
                    Divider()
                    Button {
                        _ = store.configureDailyQuiz(spec: spec, enabled: false, completionRequired: task.isRequired)
                        store.postToast(store.text("已暂停每日小测", "Paused Daily Quiz"))
                    } label: {
                        Label(store.text("暂停每日小测", "Pause Daily Quiz"), systemImage: "pause.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium)).frame(width: 26, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? DQStyle.hover.opacity(0.6) : .clear))
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(hovering ? DQStyle.ink : DQStyle.secondary)
                .help(store.text("更多操作", "More actions"))
                .accessibilityLabel(store.text("更多操作", "More actions"))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 62)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(task.isDone && !hovering ? DQStyle.surface.opacity(0.76) : DQStyle.surface)
                .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
        )
        .overlay(alignment: .leading) {
            if task.isDone {
                Capsule().fill(barTint).frame(width: 3).padding(.vertical, 14).padding(.leading, 1)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(hovering ? DQStyle.accent.opacity(0.45) : DQStyle.line)
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovering = $0 }
        .animation(DQStyle.fast, value: task.isDone)
    }
}
