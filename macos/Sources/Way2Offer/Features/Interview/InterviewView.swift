import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct InterviewEmptyState: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 28, weight: .light)).foregroundStyle(DQStyle.secondary)
            Text(title).font(.system(size: 17, weight: .medium))
            if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(DQStyle.secondary).multilineTextAlignment(.center) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(24)
    }
}
struct InterviewView: View {
    @ObservedObject var interview: InterviewStore
    let quota: QuotaStore
    var widgetRequest: InterviewWidgetRequest? = nil
    @State private var tab = "practice"
    @State private var reviewMode = "records"
    @State private var bankInterviewSheet = false
    @State private var memorizationSheet = false
    @State private var setupInitialMode = "daily"
    @State private var setupPreselectedJDID: String? = nil
    @State private var reviewRequest = 0
    @State private var externalAI = false
    @State private var preselectedJDID: String? = nil
    @State private var preselectedPreviousSessionID: String? = nil
    @State private var preselectedExternalInterview: ExternalInterview? = nil
    @State private var jobDescriptionsSheet = false
    @State private var initialJDManagementID: String? = nil
    @State private var openExternalAIAfterJDSheet = false
    @State private var openSetupAfterJDSheet = false
    @State private var openJDSheetAfterExternalAI = false
    @State private var externalReceiptImport = false
    @State private var guide = false
    @State private var agentWorkspace = false
    @State private var handledWidgetStartID: UUID?
    private var reviewAttentionBreakdown: (due: Int, weak: Int, passScore: Int) {
        let passScore = interview.config.integer("pass_score", 60)
        let dueIDs = Set(interview.engine.due().map(\.id))
        let allowed = interview.memorizationBankIDs
        let extraBankWeak = interview.questions.filter { q in
            guard !q.isDeprecated, q.prepared, !q.isAlgorithm else { return false }
            if !allowed.isEmpty, !allowed.contains(q.id) { return false }
            guard !dueIDs.contains(q.id), let avg = interview.engine.history[q.id]?.average else { return false }
            return avg < Double(passScore)
        }.count
        let weakCount = extraBankWeak + interview.freeWeakQuestions(passScore: passScore).count
        return (dueIDs.count, weakCount, passScore)
    }
    private var reviewAttentionCount: Int {
        let b = reviewAttentionBreakdown
        return b.due + b.weak
    }
    private var recentScorePoints: [InterviewScorePoint] {
        var rows: [(sortKey: String, score: Double)] = []
        for s in interview.sessions where !s.active && !s.isDailyQuiz {
            if let avg = s.average {
                let ts = s.raw.text("finished_at", s.raw.text("created_at"))
                rows.append((ts, min(max(avg, 0), 100)))
            }
        }
        for f in interview.freeSessions where !f.active {
            if let score = f.resultSummary?.overallScore {
                let ts = f.finishedAt ?? f.createdAt
                rows.append((ts, min(max(Double(score), 0), 100)))
            }
        }
        return rows.sorted { $0.sortKey < $1.sortKey }.suffix(10).enumerated().map {
            InterviewScorePoint(id: $0.offset, score: $0.element.score)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                DQSegmented(selection: Binding(get: { tab }, set: { tab = $0; interview.notice = nil }),
                            options: [("practice", "练习"), ("history", "复盘")], animateSelection: false)
                Spacer(minLength: 8)
                QuickNoteEntryButton()
                Button { interview.refresh() } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }.help("刷新资料库").buttonStyle(DQIconButtonStyle())
            }.padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 12)
            Rectangle().fill(DQStyle.line).frame(height: 1).padding(.horizontal, 22)
            Group {
                if interview.root == nil {
                    InterviewEmptyState(icon: "books.vertical", title: "资料库暂不可用", detail: "请在设置中检查资料目录，或刷新重试。")
                } else {
                    switch tab {
                    case "history": reviewHub
                    default: practice
                    }
                }
            }.padding(.horizontal, 22).padding(.vertical, 18).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .disabled(interview.busy)
        .overlay {
            if interview.busy {
                VStack(spacing: 14) { ProgressView(); Text("正在整理本场评分").font(.system(size: 14, weight: .medium)) }
                    .padding(30).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .sheet(isPresented: $bankInterviewSheet) {
            BankInterviewSetupSheet(store: interview)
        }
        .sheet(isPresented: $memorizationSheet, onDismiss: {
            setupInitialMode = "daily"
            setupPreselectedJDID = nil
            showMemorizationReview()
        }) {
            MemorizationSetupSheet(
                store: interview,
                initialMode: setupInitialMode,
                initialJDID: setupPreselectedJDID
            )
        }
        .sheet(isPresented: $externalAI, onDismiss: {
            preselectedJDID = nil
            preselectedPreviousSessionID = nil
            preselectedExternalInterview = nil
            if openJDSheetAfterExternalAI {
                openJDSheetAfterExternalAI = false
                jobDescriptionsSheet = true
            }
        }) {
            ExternalAIInterviewSheet(
                store: interview,
                initialJobDescriptionID: preselectedJDID,
                initialPreviousSessionID: preselectedPreviousSessionID,
                initialExternalInterview: preselectedExternalInterview,
                openSettings: {
                    interview.scrollToAIModelSettings = true
                    quota.route = .settings
                },
                openImportReceipt: {
                    externalReceiptImport = true
                },
                openAgentWorkspace: {
                    agentWorkspace = true
                },
                openManageJDs: {
                    openJDSheetAfterExternalAI = true
                }
            )
        }
        .sheet(isPresented: $jobDescriptionsSheet, onDismiss: {
            initialJDManagementID = nil
            if openExternalAIAfterJDSheet {
                openExternalAIAfterJDSheet = false
                externalAI = true
            } else if openSetupAfterJDSheet {
                openSetupAfterJDSheet = false
                openMemorizationSetup(mode: "jd", jdID: setupPreselectedJDID)
            }
        }) {
            InterviewJobDescriptionsSheet(
                store: interview,
                initialSelectedID: initialJDManagementID,
                startFreeInterview: { jdID in
                    preselectedJDID = jdID
                    openExternalAIAfterJDSheet = true
                },
                startJDMemorization: { jdID in
                    setupPreselectedJDID = jdID
                    openSetupAfterJDSheet = true
                },
                openFreeSession: { freeID in
                    interview.pendingHistoryItemID = "free:" + freeID
                    reviewMode = "records"
                    tab = "history"
                },
                openPersonalInterview: { personalID in
                    interview.pendingPersonalInterviewID = personalID
                    quota.route = .library
                }
            )
        }
        .sheet(isPresented: $externalReceiptImport) {
            ExternalAIReceiptImportSheet(store: interview) {
                reviewMode = "records"
                tab = "history"
            }
        }
        .sheet(isPresented: $guide) { InterviewImportGuide(store: interview) }
        .sheet(isPresented: $agentWorkspace) { InterviewAgentWorkspaceSheet(store: interview) }
        .alert("模拟面试", isPresented: Binding(get: { interview.error != nil }, set: { if !$0 { interview.error = nil } })) { Button("好") { interview.error = nil } } message: { Text(interview.error ?? "") }
        .onAppear {
            interview.perform { try interview.reloadIfBankChanged() }
            handleWidgetRequest(widgetRequest)
            consumePendingInterviewHandoffs()
        }
        .onChange(of: widgetRequest) { _, request in
            handleWidgetRequest(request)
        }
        .onChange(of: interview.pendingFreeInterviewJDID) { _, _ in consumePendingInterviewHandoffs() }
        .onChange(of: interview.pendingExternalInterviewExam) { _, _ in consumePendingInterviewHandoffs() }
        .onChange(of: interview.pendingJDMemorizationID) { _, _ in consumePendingInterviewHandoffs() }
        .onChange(of: interview.pendingHistoryItemID) { _, newVal in
            if newVal != nil {
                reviewMode = "records"
                tab = "history"
            }
        }
        .onChange(of: interview.showPractice) { _, value in if value { tab = "practice"; interview.showPractice = false } }
    }
    private func consumePendingInterviewHandoffs() {
        if let ext = interview.pendingExternalInterviewExam {
            interview.pendingExternalInterviewExam = nil
            tab = "practice"
            preselectedExternalInterview = ext
            externalAI = true
        } else if let jdID = interview.pendingFreeInterviewJDID {
            interview.pendingFreeInterviewJDID = nil
            tab = "practice"
            preselectedJDID = jdID
            externalAI = true
        } else if let jdID = interview.pendingJDMemorizationID {
            interview.pendingJDMemorizationID = nil
            tab = "practice"
            openMemorizationSetup(mode: "jd", jdID: jdID)
        } else if interview.pendingHistoryItemID != nil {
            reviewMode = "records"
            tab = "history"
        }
    }
    private func openMemorizationSetup(mode: String = "daily", jdID: String? = nil) {
        setupInitialMode = mode
        setupPreselectedJDID = jdID
        interview.perform {
            try interview.reload()
            memorizationSheet = true
        }
    }
    private func showMemorizationReview() {
        guard interview.showDailyMemorization else { return }
        interview.showDailyMemorization = false
        reviewRequest += 1
        reviewMode = "records"
        tab = "history"
    }
    private var reviewHub: some View {
        let reviewBadgeCount = reviewAttentionCount
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                DQSegmented(
                    selection: $reviewMode,
                    options: [
                        ("records", "历史场次"),
                        ("review", reviewBadgeCount > 0 ? "到期与薄弱 (\(reviewBadgeCount))" : "到期与薄弱")
                    ],
                    animateSelection: false
                )
                Spacer()
                if reviewMode == "records" {
                    Button {
                        externalReceiptImport = true
                    } label: {
                        Label("导入外部回执", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(DQButtonStyle())
                }
            }
            if reviewMode == "review" {
                InterviewStatsView(store: interview) { freeID in
                    interview.pendingHistoryItemID = "free:" + freeID
                    reviewMode = "records"
                }
            } else {
                InterviewHistoryView(
                    store: interview,
                    resume: { tab = "practice" },
                    startNextRound: { startNextRound(from: $0) }
                ).id(reviewRequest)
            }
        }
    }
    private func startNextRound(from session: FreeAIInterviewSession) {
        interview.activeFreeSessionID = nil
        preselectedJDID = nil
        preselectedPreviousSessionID = session.id
        externalAI = true
    }
    private func handleWidgetRequest(_ request: InterviewWidgetRequest?) {
        guard let request, handledWidgetStartID != request.id else { return }
        handledWidgetStartID = request.id
        quota.consumeInterviewWidgetRequest(request.id)
        interview.notice = nil
        switch request.action {
        case .continueOrBank:
            tab = "practice"
            if !interview.continueFromWidgetIfPossible() { bankInterviewSheet = true }
        case .bank:
            tab = "practice"
            bankInterviewSheet = true
        case .free:
            tab = "practice"
            if !interview.continueFreeInterviewFromWidgetIfPossible() { externalAI = true }
        case .memorize:
            tab = "practice"
            openMemorizationSetup()
        case .review:
            reviewMode = "review"
            tab = "history"
        case .applications:
            interview.pendingJobApplicationTarget = PendingJobApplicationTarget(
                sheetID: request.sheetID,
                recordID: request.recordID
            )
            quota.route = .applications
        }
    }
    private var practice: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let freeSession = interview.activeFreeSession {
                FreeAIInterviewSessionView(
                    store: interview,
                    session: freeSession,
                    openHistory: {
                        reviewMode = "records"
                        tab = "history"
                    },
                    startNextRound: { startNextRound(from: $0) }
                )
                .id(freeSession.id)
            } else if let session = interview.current, session.active, !interview.viewingWelcome {
                InterviewSessionView(store: interview, session: session).id(session.id)
            } else {
                let attentionCount = reviewAttentionCount
                GeometryReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                        if let active = interview.current, active.active {
                            HStack(spacing: 12) {
                                Circle().fill(DQStyle.success).frame(width: 7, height: 7)
                                Text("有一场进行中的知识库面试：\(active.role)（第 \(active.events.filter { !$0.isFollowup }.count) 题）")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Button("继续面试") { interview.resumeActiveSession(active.id) }
                                    .buttonStyle(DQButtonStyle(prominent: true))
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .dqCard(radius: 12, fill: DQStyle.soft.opacity(0.6))
                        }
                        if let pausedFree = interview.pausedFreeSession {
                            HStack(spacing: 12) {
                                Circle().fill(DQStyle.accent).frame(width: 7, height: 7)
                                Text("有一场暂存的自由 AI 面试：\(pausedFree.role)（已对话 \(pausedFree.userTurnCount) 轮）")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Button("继续面试") { interview.resumeFreeSession(pausedFree.id) }
                                    .buttonStyle(DQButtonStyle(prominent: true))
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .dqCard(radius: 12, fill: DQStyle.soft.opacity(0.6))
                        }
                        HStack(alignment: .center, spacing: 14) {
                            Image(systemName: "quote.bubble").font(.system(size: 20, weight: .light))
                                .foregroundStyle(DQStyle.accent)
                                .frame(width: 38, height: 38)
                                .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 11))
                            Text("把学过的，讲清楚。").font(.system(size: 19, weight: .semibold)).tracking(-0.4)
                            Spacer(minLength: 8)
                            HStack(spacing: 8) {
                                Button {
                                    interview.notice = nil
                                    quota.route = .library
                                } label: {
                                    statPill("\(interview.questions.count) 道题库", icon: "books.vertical")
                                }.buttonStyle(.plain)
                                Button {
                                    interview.notice = nil
                                    reviewMode = "review"
                                    tab = "history"
                                } label: {
                                    statPill(
                                        attentionCount > 0 ? "\(attentionCount) 道待巩固" : "0 道到期复述",
                                        icon: "clock.arrow.circlepath",
                                        highlight: attentionCount > 0
                                    )
                                }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18).padding(.vertical, 13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .dqCard(radius: 13)
                        if interview.questions.isEmpty {
                            InterviewZeroBankOnboardingCard(
                                store: interview,
                                openImportGuide: { guide = true },
                                openAgentWorkspace: { agentWorkspace = true }
                            )
                        }

                        let breakdown = reviewAttentionBreakdown
                        InterviewWelcomeCards(
                            canPractice: !interview.questions.isEmpty,
                            jobDescriptions: interview.jobDescriptions,
                            dueCount: breakdown.due,
                            weakCount: breakdown.weak,
                            passScore: breakdown.passScore,
                            scorePoints: recentScorePoints,
                            choose: { kind in
                                if kind == .memorize {
                                    openMemorizationSetup()
                                } else {
                                    bankInterviewSheet = true
                                }
                            },
                            openJobDescriptions: { jdID in
                                interview.notice = nil
                                initialJDManagementID = jdID
                                jobDescriptionsSheet = true
                            },
                            openConsolidation: {
                                interview.notice = nil
                                reviewMode = "review"
                                tab = "history"
                            },
                            openHistory: {
                                interview.notice = nil
                                reviewMode = "records"
                                tab = "history"
                            },
                            openExternalAI: {
                                preselectedJDID = nil
                                externalAI = true
                            }
                        )

                        Spacer(minLength: 0)

                        InterviewOverviewPanel(
                            interview: interview,
                            openLibrary: {
                                interview.notice = nil
                                quota.route = .library
                            },
                            openHistory: {
                                interview.notice = nil
                                reviewMode = "records"
                                tab = "history"
                            },
                            openSession: { sessionID in
                                interview.notice = nil
                                interview.pendingHistoryItemID = sessionID
                                reviewMode = "records"
                                tab = "history"
                            },
                            openMemorization: { day in
                                interview.notice = nil
                                interview.pendingHistoryItemID = "memorization:" + day
                                reviewMode = "records"
                                tab = "history"
                            },
                            openFreeSession: { freeID in
                                interview.notice = nil
                                interview.pendingHistoryItemID = "free:" + freeID
                                reviewMode = "records"
                                tab = "history"
                            }
                        )
                        }
                        .padding(2)
                        .frame(minHeight: max(0, proxy.size.height - 2), alignment: .topLeading)
                    }
                }
            }
        }
    }

    private func statPill(_ text: String, icon: String, highlight: Bool = false) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(highlight ? DQStyle.accent : DQStyle.secondary)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(highlight ? DQStyle.soft : DQStyle.canvas, in: Capsule())
            .overlay(Capsule().strokeBorder(highlight ? DQStyle.accent.opacity(0.25) : DQStyle.line))
    }
}

private enum InterviewPracticeKind: String, Identifiable, CaseIterable {
    case interview, memorize

    var id: Self { self }
    var title: String { self == .interview ? "知识库面试" : "直接背诵" }
    var subtitle: String {
        switch self {
        case .interview: "从背诵题库抽题问答，生成 AI 评分与复盘"
        case .memorize: "按每日配比或岗位 JD 生成背诵清单"
        }
    }
    var icon: String { self == .interview ? "bubble.left.and.bubble.right.fill" : "text.book.closed.fill" }
    var actionTitle: String { self == .interview ? "配置并开始面试" : "生成背诵清单" }
}

private struct InterviewScorePoint: Identifiable {
    let id: Int
    let score: Double
}

private struct InterviewWelcomeCards: View {
    let canPractice: Bool
    let jobDescriptions: [InterviewJobDescription]
    let dueCount: Int
    let weakCount: Int
    let passScore: Int
    let scorePoints: [InterviewScorePoint]
    let choose: (InterviewPracticeKind) -> Void
    let openJobDescriptions: (String?) -> Void
    let openConsolidation: () -> Void
    let openHistory: () -> Void
    let openExternalAI: () -> Void

    private var topJDs: [InterviewJobDescription] {
        jobDescriptions.sorted {
            if $0.hasJDContent != $1.hasJDContent { return $0.hasJDContent }
            return $0.updatedAt > $1.updatedAt
        }
    }

    var body: some View {
        let attentionTotal = dueCount + weakCount
        let avgScore: Int? = scorePoints.isEmpty ? nil : Int((scorePoints.map(\.score).reduce(0, +) / Double(scorePoints.count)).rounded())
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                InterviewModeCard(
                    icon: InterviewPracticeKind.interview.icon,
                    title: InterviewPracticeKind.interview.title,
                    subtitle: InterviewPracticeKind.interview.subtitle,
                    actionTitle: InterviewPracticeKind.interview.actionTitle,
                    enabled: canPractice
                ) { choose(.interview) }
                InterviewModeCard(
                    icon: "sparkles.rectangle.stack",
                    title: "自由 AI 面试",
                    subtitle: "结合简历、JD 与项目依据直连或外部 AI 面试",
                    actionTitle: "配置并开始自由面试",
                    enabled: true,
                    action: openExternalAI
                )
                InterviewModeCard(
                    icon: InterviewPracticeKind.memorize.icon,
                    title: InterviewPracticeKind.memorize.title,
                    subtitle: InterviewPracticeKind.memorize.subtitle,
                    actionTitle: InterviewPracticeKind.memorize.actionTitle,
                    enabled: canPractice
                ) { choose(.memorize) }
            }
            HStack(spacing: 14) {
                jdCard
                consolidationCard(attentionTotal: attentionTotal)
                trendCard(avgScore: avgScore)
            }
        }
    }

    private var jdCard: some View {
        InterviewSecondaryCardShell(
            icon: "briefcase",
            title: "岗位 JD 管理",
            meta: jobDescriptions.isEmpty ? "新建" : "\(jobDescriptions.count) 份",
            action: { openJobDescriptions(nil) }
        ) {
            if topJDs.isEmpty {
                HStack(spacing: 8) {
                    metricBox(value: "0", label: "目标岗位", accent: false)
                    metricBox(value: "—", label: "定向题单", accent: false)
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(topJDs.prefix(2))) { jd in
                        Button { openJobDescriptions(jd.id) } label: {
                            HStack(spacing: 8) {
                                Text(jd.displayTitle)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(DQStyle.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(DQStyle.secondary.opacity(0.65))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .help("打开「\(jd.displayTitle)」")
                    }
                    if topJDs.count == 1 {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func consolidationCard(attentionTotal: Int) -> some View {
        InterviewSecondaryCardShell(
            icon: "clock.arrow.circlepath",
            title: "待巩固复盘",
            meta: "\(attentionTotal) 题",
            action: openConsolidation
        ) {
            HStack(spacing: 8) {
                metricBox(value: "\(dueCount)", label: "到期复述", accent: dueCount > 0)
                metricBox(value: "\(weakCount)", label: "低分薄弱", accent: weakCount > 0)
            }
        }
    }

    private func trendCard(avgScore: Int?) -> some View {
        let passCount = scorePoints.filter { $0.score >= Double(passScore) }.count
        let metaText: String = scorePoints.isEmpty ? "暂无" : "\(scorePoints.count) 场"
        return InterviewSecondaryCardShell(
            icon: "chart.xyaxis.line",
            title: "近期面试表现",
            meta: metaText,
            action: openHistory
        ) {
            if scorePoints.isEmpty {
                HStack(spacing: 8) {
                    metricBox(value: "—", label: "最新得分", accent: false)
                    metricBox(value: "0/0", label: "达标场次", accent: false)
                }
            } else if scorePoints.count == 1 {
                let score = Int(scorePoints[0].score.rounded())
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        metricBox(value: "\(score) 分", label: "最新得分", accent: true)
                        metricBox(value: "\(passCount)/1", label: "达标场次", accent: false)
                    }
                    ProgressBar(value: min(max(scorePoints[0].score / 100.0, 0), 1), tint: DQStyle.accent, height: 4)
                }
            } else {
                let latest = Int((scorePoints.last?.score ?? 0).rounded())
                HStack(spacing: 8) {
                    metricBox(value: "\(latest) 分", label: "均分 \(avgScore ?? latest)", accent: true)
                        .frame(width: 96)
                    InterviewScoreSparkline(points: scorePoints, passScore: passScore)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func metricBox(value: String, label: String, accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(accent ? DQStyle.accent : DQStyle.ink)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 11).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct InterviewSecondaryCardShell<Content: View>: View {
    let icon: String
    let title: String
    let meta: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DQStyle.accent)
                    .frame(width: 32, height: 32)
                    .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 9))
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(DQStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(hovering ? DQStyle.accent : DQStyle.secondary.opacity(0.75))
            }
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 134, maxHeight: 134, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 13).fill(hovering ? DQStyle.soft.opacity(0.24) : DQStyle.surface))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(hovering ? DQStyle.accent.opacity(0.32) : DQStyle.line, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 13))
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
    }
}

private struct InterviewScoreSparkline: View {
    let points: [InterviewScorePoint]
    let passScore: Int

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 8, size.height > 8, points.count > 1 else { return }
            let padX: CGFloat = 5, padY: CGFloat = 5
            let w = size.width - padX * 2, h = size.height - padY * 2
            let minVal = points.map(\.score).min() ?? Double(passScore)
            let yMin = max(0, min(Double(passScore) - 15, minVal - 10))
            let span = max(100.0 - yMin, 20.0)
            func yFor(_ val: Double) -> CGFloat { padY + h * (1 - CGFloat(min(max((val - yMin) / span, 0), 1))) }
            let passY = yFor(Double(passScore))
            var guide = Path()
            guide.move(to: CGPoint(x: padX, y: passY))
            guide.addLine(to: CGPoint(x: size.width - padX, y: passY))
            ctx.stroke(guide, with: .color(DQStyle.line), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            let coords = points.enumerated().map { idx, pt in
                CGPoint(x: padX + w * CGFloat(idx) / CGFloat(points.count - 1), y: yFor(pt.score))
            }
            var area = Path()
            area.move(to: CGPoint(x: coords[0].x, y: size.height - padY))
            for p in coords { area.addLine(to: p) }
            area.addLine(to: CGPoint(x: coords[coords.count - 1].x, y: size.height - padY))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(
                Gradient(colors: [DQStyle.accent.opacity(0.16), DQStyle.accent.opacity(0.0)]),
                startPoint: CGPoint(x: 0, y: padY), endPoint: CGPoint(x: 0, y: size.height - padY)
            ))
            var line = Path()
            line.move(to: coords[0])
            for p in coords.dropFirst() { line.addLine(to: p) }
            ctx.stroke(line, with: .color(DQStyle.accent), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
            if let last = coords.last {
                ctx.fill(Path(ellipseIn: CGRect(x: last.x - 4.5, y: last.y - 4.5, width: 9, height: 9)), with: .color(DQStyle.surface))
                ctx.fill(Path(ellipseIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)), with: .color(DQStyle.accent))
            }
        }
    }
}

private struct InterviewOverviewPanel: View {
    @ObservedObject var interview: InterviewStore
    let openLibrary: () -> Void
    let openHistory: () -> Void
    let openSession: (String) -> Void
    let openMemorization: (String) -> Void
    let openFreeSession: (String) -> Void

    private struct RecentItem: Identifiable {
        enum Kind { case session(String), memorization(String), free(String) }
        let id: String
        let tag: String
        let title: String
        let detail: String
        let dateText: String
        let sortKey: String
        let kind: Kind
    }

    private var recentItems: [RecentItem] {
        var items: [RecentItem] = []
        for s in interview.sessions where !s.active && !s.events.isEmpty && (!s.isDailyQuiz || s.isDailyQuizCompleted) {
            let created = s.raw.text("finished_at", s.raw.text("created_at"))
            let count = s.events.filter { !$0.isFollowup }.count
            let scorePart = s.average.map { " · \(Int($0.rounded()))分" } ?? ""
            items.append(RecentItem(
                id: "s-\(s.id)",
                tag: "知识库",
                title: s.displayTitle,
                detail: s.isDailyQuiz ? s.dailyQuizMasterySummary : "\(count) 题\(scorePart)",
                dateText: shortDate(created),
                sortKey: created,
                kind: .session(s.id)
            ))
        }
        for m in interview.memorizationLists where !m.questions.isEmpty {
            let key = m.createdAt.isEmpty ? m.day : m.createdAt
            items.append(RecentItem(
                id: "m-\(m.id)",
                tag: m.modeBadge,
                title: m.isTargetedPaper ? m.jdTitle : m.raw.text("role", "每日背诵清单"),
                detail: m.modeDetailSuffix.isEmpty ? "\(m.questions.count) 题" : "\(m.questions.count) 题 · \(m.modeDetailSuffix)",
                dateText: shortDate(m.day.isEmpty ? m.createdAt : m.day),
                sortKey: key,
                kind: .memorization(m.id)
            ))
        }
        for f in interview.freeSessions where !f.active {
            let key = f.finishedAt ?? f.createdAt
            let metrics = f.compactMetricsSubtitle
            items.append(RecentItem(
                id: "f-\(f.id)",
                tag: f.effectiveSource.shortTag,
                title: f.displayTitle,
                detail: f.isExternalReceipt ? "外部回执 · \(metrics)" : metrics,
                dateText: shortDate(key),
                sortKey: key,
                kind: .free(f.id)
            ))
        }
        return Array(items.sorted { $0.sortKey > $1.sortKey }.prefix(5))
    }

    private func shortDate(_ text: String) -> String {
        guard text.count >= 10 else { return text }
        let start = text.index(text.startIndex, offsetBy: 5)
        let end = text.index(text.startIndex, offsetBy: 10)
        return String(text[start..<end])
    }

    var body: some View {
        let usingMemBank = !interview.memorizationBank.isEmpty
        let memQuestions = usingMemBank ? interview.memorizationBank : interview.questions.filter { !$0.isDeprecated }
        let total = memQuestions.count
        let validIDs = Set(memQuestions.map(\.id))
        let practicedIDs = Set(interview.engine.history.keys)
            .union(interview.memorizationLists.flatMap { $0.questions.map(\.id) })
            .intersection(validIDs)
        let practiced = practicedIDs.count
        let coverage = total > 0 ? Double(practiced) / Double(total) : 0
        let experienceQuestions = memQuestions.filter(\.isExperience)
        let projectQuestions = memQuestions.filter { $0.section == "项目" }
        let knowledgeQuestions = memQuestions.filter { $0.section == "八股" }
        let algoQuestions = memQuestions.filter { $0.section == "算法" }
        let experienceCount = experienceQuestions.count
        let projectCount = projectQuestions.count
        let knowledgeCount = knowledgeQuestions.count
        let algoCount = algoQuestions.count
        let experiencePracticed = experienceQuestions.filter { practicedIDs.contains($0.id) }.count
        let projectPracticed = projectQuestions.filter { practicedIDs.contains($0.id) }.count
        let knowledgePracticed = knowledgeQuestions.filter { practicedIDs.contains($0.id) }.count
        let algoPracticed = algoQuestions.filter { practicedIDs.contains($0.id) }.count
        let dueCount = interview.engine.due().filter { validIDs.contains($0.id) }.count

        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(usingMemBank ? "背诵题库进度" : "总题库练习进度").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Button(action: openLibrary) {
                        HStack(spacing: 3) {
                            Text("查看题库")
                            Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                    }.buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("已练 \(practiced) / \(total) 题")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                        Spacer()
                        Text("\(Int((coverage * 100).rounded()))%")
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.accent)
                    }
                    ProgressBar(value: coverage, tint: DQStyle.accent, height: 5)
                }

                HStack(spacing: 6) {
                    if experienceCount > 0 {
                        metricCell(title: "实习/正职", count: experienceCount)
                    }
                    metricCell(title: "项目题", count: projectCount)
                    metricCell(title: "八股题", count: knowledgeCount)
                    metricCell(title: "算法题", count: algoCount)
                    metricCell(title: "到期复述", count: dueCount)
                }

                VStack(spacing: 6) {
                    if experienceCount > 0 {
                        sectionProgressRow(title: "实习/正职", practiced: experiencePracticed, total: experienceCount)
                    }
                    sectionProgressRow(title: "项目题", practiced: projectPracticed, total: projectCount)
                    sectionProgressRow(title: "八股题", practiced: knowledgePracticed, total: knowledgeCount)
                    sectionProgressRow(title: "算法题", practiced: algoPracticed, total: algoCount)
                }
                .padding(8)
                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dqCard(radius: 11)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("最近练习记录").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    Button(action: openHistory) {
                        HStack(spacing: 3) {
                            Text("全部复盘")
                            Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                    }.buttonStyle(.plain)
                }

                if recentItems.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(DQStyle.secondary.opacity(0.75))
                            .padding(.bottom, 2)
                        Text("暂无练习记录")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DQStyle.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 14)
                } else {
                    VStack(spacing: 6) {
                        ForEach(recentItems) { item in
                            Button {
                                switch item.kind {
                                case .session(let id): openSession(id)
                                case .memorization(let day): openMemorization(day)
                                case .free(let id): openFreeSession(id)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(item.tag)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(DQStyle.accent)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(DQStyle.soft, in: Capsule())
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(DQStyle.ink)
                                        .lineLimit(1)
                                    Text(item.detail)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(DQStyle.secondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(item.dateText)
                                        .font(.system(size: 11))
                                        .monospacedDigit()
                                        .foregroundStyle(DQStyle.secondary)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dqCard(radius: 11)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func sectionProgressRow(title: String, practiced: Int, total: Int) -> some View {
        let ratio = total > 0 ? Double(practiced) / Double(total) : 0
        return HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
                .frame(width: 56, alignment: .leading)
            ProgressBar(value: ratio, tint: DQStyle.accent, height: 4)
            Text("\(practiced)/\(total)")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
    }

    private func metricCell(title: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(count)")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DQStyle.ink)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct InterviewModeCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let actionTitle: String
    let enabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                        .frame(width: 40, height: 40)
                        .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 11))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(hovering && enabled ? DQStyle.accent : DQStyle.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(DQStyle.ink)
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(DQStyle.secondary)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text(actionTitle).font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(DQStyle.accent)
            }
            .padding(22)
            .frame(maxWidth: .infinity, minHeight: 184, maxHeight: 184, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(hovering && enabled ? DQStyle.soft.opacity(0.35) : DQStyle.surface)
                    .shadow(color: Color.black.opacity(0.03), radius: 3, y: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(hovering && enabled ? DQStyle.accent.opacity(0.35) : DQStyle.line, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .onHover { hovering = $0 }
    }
}

private struct InterviewSessionView: View {
    @ObservedObject var store: InterviewStore
    let session: InterviewSession
    @State private var endUngraded = false
    @State private var discardSession = false
    private var canContinue: Bool { (try? store.engine.next(session)) != nil }
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Circle().fill(DQStyle.success).frame(width: 5, height: 5)
                Text(session.role).font(.system(size: 13, weight: .semibold))
                let count = session.events.filter { !$0.isFollowup }.count
                Text(session.plan.map { "\(count) / \($0.items.count)" } ?? "\(count) 题").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Button("暂存退出") { store.leaveActiveSession() }
                    .buttonStyle(DQButtonStyle())
                    .help("保留当前答题进度并返回练习首页，随时可继续")
                Button("结束并评分") { Task { await store.gradeAndFinish() } }.buttonStyle(DQButtonStyle()).disabled(session.pending != nil)
                Menu {
                    Button("追加一题") { store.perform { try store.next(extra: true) } }.disabled(session.pending != nil)
                    Button("导出背诵清单") { store.perform { try store.exportMemorize(session: session) } }
                    Divider()
                    Button("不评分，结束并保存…") { endUngraded = true }
                    Button("放弃并删除本场…", role: .destructive) { discardSession = true }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("本场更多操作")
            }
            ScrollViewReader { proxy in
                ScrollView {
                    let mainNumbers: [String: Int] = {
                        var map: [String: Int] = [:]
                        var n = 0
                        for ev in session.events where !ev.isFollowup {
                            n += 1
                            map[ev.id] = n
                        }
                        return map
                    }()
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(session.events) { event in
                            InterviewConversationTurn(
                                event: event,
                                number: mainNumbers[event.id] ?? 0,
                                review: session.plan?.reviews.contains(event.questionID) == true
                            )
                        }
                        Color.clear.frame(height: 1).id("conversation-bottom")
                    }.padding(.vertical, 12).padding(.horizontal, 2)
                }
                .defaultScrollAnchor(.bottom)
                .task(id: session.events.map { $0.id + $0.disposition }) {
                    // The editor changes the viewport height when a new question arrives.
                    // Wait for that layout pass before positioning the newest turn.
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo("conversation-bottom", anchor: .bottom)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if let event = session.pending {
                InterviewAnswerEditor(store: store, session: session, event: event).id(session.id + event.id)
            } else {
                HStack(spacing: 12) {
                    if let last = session.events.last(where: { !$0.isFollowup }),
                       let q = store.questions.first(where: { $0.id == last.questionID }) {
                        let askedFollowups = Set(
                            session.events
                                .filter { $0.isFollowup && $0.raw.text("parent_question_id") == last.questionID }
                                .map(\.title)
                        )
                        let remainingFollowups = q.followups.filter { !askedFollowups.contains($0.question) }
                        if !remainingFollowups.isEmpty {
                            Menu("题卡追问（\(remainingFollowups.count)）") {
                                ForEach(Array(remainingFollowups.enumerated()), id: \.offset) { _, f in
                                    Button(f.question) { store.perform { try store.addFollowup(f.question, reference: f.answer, parentID: q.id) } }
                                }
                            }.fixedSize()
                        }
                    }
                    Spacer()
                    if canContinue {
                        Button("下一题") { store.perform { try store.next() } }.buttonStyle(DQButtonStyle(prominent: true))
                    } else {
                        Button("结束并评分") { Task { await store.gradeAndFinish() } }.buttonStyle(DQButtonStyle(prominent: true))
                    }
                }.padding(.vertical, 10)
            }
        }
        .confirmationDialog("不评分直接结束？", isPresented: $endUngraded, titleVisibility: .visible) {
            Button("结束并保存未评分复盘") {
                let sid = session.id
                store.perform { try store.finish(allowUngraded: true, dropPending: true) }
                if store.sessions.contains(where: { $0.id == sid && !$0.active }) {
                    store.pendingHistoryItemID = sid
                }
            }
        } message: { Text(session.pending != nil ? "当前未作答的题目将被忽略；若整场尚未作答，将直接退出并移除空场次。" : "若准备稍后评分，点「暂存退出」保留进行中状态即可。") }
        .confirmationDialog("放弃并删除这场面试？", isPresented: $discardSession, titleVisibility: .visible) {
            Button("删除本场面试", role: .destructive) {
                store.perform { try store.deleteSession(session) }
                store.leaveActiveSession()
            }
        } message: { Text("将直接退出并归档移除本场记录。") }
    }
}
private struct InterviewConversationTurn: View {
    let event: InterviewEvent
    let number: Int
    let review: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "quote.bubble").font(.system(size: 14)).foregroundStyle(DQStyle.accent)
                    .frame(width: 28, height: 28).background(DQStyle.accent.opacity(0.08), in: Circle()).accessibilityLabel("面试官")
                VStack(alignment: .leading, spacing: 8) {
                    Text(event.isFollowup ? "题卡追问" : "问题 \(number)" + (review ? " · 复述" : ""))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                    Text(event.title).font(.system(size: 15)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                }.padding(14).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(DQStyle.line))
                    .help(review ? "30—45 秒：一句结论、一个关键名词、一个边界。" : (event.raw["reference_snapshot"].map { InterviewQuestion(raw: $0.object).displayID } ?? event.questionID))
                Spacer(minLength: 32)
            }
            if !event.disposition.isEmpty {
                HStack {
                    Spacer(minLength: 64)
                    Text(event.responseText)
                        .font(.system(size: 14)).lineSpacing(5).fixedSize(horizontal: false, vertical: true).padding(14)
                        .background(DQStyle.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
private struct InterviewAnswerEditor: View {
    @ObservedObject var store: InterviewStore
    let session: InterviewSession
    let event: InterviewEvent
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 6) {
            TextEditor(text: $text)
                .font(.system(size: 14)).lineSpacing(4)
                .scrollContentBackground(.hidden).focused($focused)
                .accessibilityLabel("回答原话")
                .overlay(alignment: .topLeading) {
                    if text.isEmpty && !focused {
                        Text("输入你的回答…").font(.system(size: 14)).foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 5).padding(.top, 8).allowsHitTesting(false)
                    }
                }.frame(height: 88)
            HStack {
                Button { store.perform { try store.assess(.known) } } label: {
                    Text("熟练").padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle())
                }
                    .buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                    .help("自评熟练，不计入均分，延后复习")
                Button { store.perform { try store.assess(.unknown) } } label: {
                    Text("不会").padding(.horizontal, 8).padding(.vertical, 6).contentShape(Rectangle())
                }
                    .buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                    .help("记 0 分，计入均分，次日复习")
                Spacer()
                Button { store.perform { try store.answer(text) } } label: {
                    Image(systemName: "arrow.up").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(DQStyle.accent, in: Circle())
                }.buttonStyle(.plain).keyboardShortcut(.return, modifiers: .command)
                    .accessibilityLabel("发送回答").help("发送回答（⌘↩），草稿自动保存")
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
            }.font(.system(size: 12))
        }.padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(DQStyle.line))
            .onAppear { text = store.draft(session: session.id, event: event.id) }
            .onChange(of: text) { _, value in if store.current?.pending?.id == event.id { store.saveDraft(value, session: session.id, event: event.id) } }
    }
}
private struct PracticeScopeSection: View {
    @ObservedObject var store: InterviewStore
    @Binding var projects: Set<String>
    @Binding var experiences: Set<String>
    @Binding var sections: Set<String>
    let availableSections: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !store.experiences.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(title: "实习/正职")
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.experiences.indices, id: \.self) { index in
                            let exp = store.experiences[index]
                            let id = exp.text("id")
                            let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                            Toggle("[\(kind)] \(exp.text("name"))", isOn: Binding(
                                get: { experiences.contains(id) },
                                set: { if $0 { experiences.insert(id) } else { experiences.remove(id) } }
                            )).toggleStyle(.checkbox).font(.system(size: 13))
                        }
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 10)
                }.frame(maxWidth: .infinity)
            }
            if !store.projects.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(title: "项目")
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.projects.indices, id: \.self) { index in
                            let p = store.projects[index]
                            let id = p.text("id")
                            Toggle(p.text("name"), isOn: Binding(
                                get: { projects.contains(id) },
                                set: { if $0 { projects.insert(id) } else { projects.remove(id) } }
                            )).toggleStyle(.checkbox).font(.system(size: 13))
                        }
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 10)
                }.frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(title: "分区")
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(availableSections, id: \.self) { section in
                        Toggle(section, isOn: Binding(
                            get: { sections.contains(section) },
                            set: { if $0 { sections.insert(section) } else { sections.remove(section) } }
                        )).toggleStyle(.checkbox).font(.system(size: 13))
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 10)
            }.frame(maxWidth: .infinity)
        }
    }
}

private struct PracticeQuotaCard: View {
    @Binding var sprint: Bool
    @Binding var total: Int
    @Binding var reviews: Int
    @Binding var newCount: Int
    @Binding var ratio: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("冲刺配比").font(.system(size: 13, weight: .medium))
                Spacer()
                Toggle("冲刺配比", isOn: $sprint).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if sprint {
                HStack {
                    Text("新题数量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    DQNumberInput(value: $newCount, in: 0...100, suffix: "题")
                }
                HStack {
                    Text("到期复述上限").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    DQNumberInput(value: $reviews, in: 0...200, prefix: "最多", suffix: "题")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("新题项目占比").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        Spacer()
                        Text("\(Int(ratio * 100))%").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    }
                    Slider(value: $ratio, in: 0...1, step: 0.05)
                }
            } else {
                HStack {
                    Text("目标题量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    DQNumberInput(value: $total, in: 1...100, suffix: "题")
                }
                HStack {
                    Text("到期复述上限").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    DQNumberInput(value: $reviews, in: 0...100, prefix: "最多", suffix: "题")
                }
            }
        }.padding(14).dqCard(radius: 10)
    }
}

private struct BankInterviewSetupSheet: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var role = ""
    @State private var projects = Set<String>()
    @State private var experiences = Set<String>()
    @State private var sections: Set<String> = ["项目", "八股"]
    @State private var total = 24
    @State private var reviews = 8
    @State private var sprint = false
    @State private var newCount = 16
    @State private var ratio = 0.5
    @State private var day = 1
    @State private var localError: String?

    private var selectedProjects: [String] { store.projects.map { $0.text("id") }.filter { projects.contains($0) } }
    private var selectedExperiences: [String] { store.experiences.map { $0.text("id") }.filter { experiences.contains($0) } }
    private var availableSections: [String] {
        var list = ["项目", "八股"]
        if !store.experiences.isEmpty || store.questions.contains(where: \.isExperience) { list.insert("实习/正职", at: 0) }
        return list
    }
    private var selectedSections: [String] { availableSections.filter { sections.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "知识库面试")
                Spacer()
                DQSheetCloseButton(action: { dismiss() })
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: store.memorizationBankIDs.isEmpty ? "exclamationmark.triangle.fill" : "bookmark.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(store.memorizationBankIDs.isEmpty ? DQStyle.warning : DQStyle.accent)
                        Text(store.memorizationBankIDs.isEmpty
                             ? "背诵题库为空，请先在知识库加入题目"
                             : "背诵题库已选 \(store.memorizationBankIDs.count) 题")
                            .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "岗位")
                        TextField("例如：后端工程师", text: $role).dqInput()
                    }
                    PracticeScopeSection(
                        store: store,
                        projects: $projects,
                        experiences: $experiences,
                        sections: $sections,
                        availableSections: availableSections
                    )
                    PracticeQuotaCard(sprint: $sprint, total: $total, reviews: $reviews, newCount: $newCount, ratio: $ratio)
                    HStack {
                        Text("背诵日程").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        Spacer()
                        DQNumberInput(value: $day, in: 1...365, prefix: "D")
                    }.padding(12).dqCard(radius: 10)
                }.padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6))
            }
            if let error = localError { FieldError(message: error).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("开始面试") {
                    do {
                        guard !store.memorizationBankIDs.isEmpty else {
                            throw InterviewError.message("背诵题库暂无题目，请先在知识库把题目加入背诵题库。")
                        }
                        let plan = try store.generatePlan(
                            role: role.isEmpty ? store.role : role,
                            projects: selectedProjects,
                            experiences: selectedExperiences,
                            sections: selectedSections,
                            total: total,
                            reviews: reviews,
                            fresh: sprint ? newCount : nil,
                            ratio: sprint ? ratio : nil
                        )
                        try store.start(role: role, projects: selectedProjects, experiences: selectedExperiences, sections: selectedSections, mode: "daily", plan: plan)
                        dismiss()
                        store.perform { try store.exportPlan(plan, day: day) }
                    } catch {
                        localError = error.localizedDescription
                    }
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560, height: 560)
        .background(DQStyle.canvas)
        .onAppear {
            role = store.role
            projects = Set(store.projects.map { $0.text("id") })
            experiences = Set(store.experiences.map { $0.text("id") })
            if store.questions.contains(where: \.isExperience) { sections.insert("实习/正职") }
            total = store.config.integer("questions_per_session", 24)
        }
    }
}

private struct MemorizationSetupSheet: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var role = ""
    @State private var projects = Set<String>()
    @State private var experiences = Set<String>()
    @State private var sections: Set<String> = ["项目", "八股"]
    @State private var mode = "daily"
    @State private var total = 24
    @State private var reviews = 8
    @State private var sprint = false
    @State private var newCount = 16
    @State private var ratio = 0.5
    @State private var localError: String?
    @State private var selectedJDSelection = "__none__"
    @State private var jdCompany = ""
    @State private var jobDescription = ""
    @State private var jdExecutionMode = "direct"
    @State private var jdExternalResponse = ""
    @State private var importedJSONFileName: String? = nil
    @State private var jdCopiedPromptInfo: String?
    @State private var generatingJD = false
    @State private var generationMode: InterviewTargetedGenerationMode = .bankSelect
    @State private var customTitle = ""
    @State private var customRequirement = ""
    @State private var customPool: InterviewMemorizationCandidatePool = .all
    @State private var aiTargetCount = 20
    @State private var touchedTargetCount = false
    private let initialJDID: String?
    private let explicitAIMode: Bool
    private var isTargetedMode: Bool { mode == "ai" }
    private var isJDExternalMode: Bool { isTargetedMode && jdExecutionMode == "external" }
    private var activeJDText: String {
        selectedJDSelection == "__none__" ? "" : jobDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var selectedProjects: [String] { store.projects.map { $0.text("id") }.filter { projects.contains($0) } }
    var selectedExperiences: [String] { store.experiences.map { $0.text("id") }.filter { experiences.contains($0) } }
    private var availableSections: [String] {
        var list = ["项目", "八股", "算法"]
        if !store.experiences.isEmpty || store.questions.contains(where: \.isExperience) { list.insert("实习/正职", at: 0) }
        return list
    }
    var selectedSections: [String] { availableSections.filter { sections.contains($0) } }
    private var existingMemorization: InterviewMemorization? { store.memorizationLists.first { $0.day == InterviewClock.day() } }
    private var existingDailyMemorization: InterviewMemorization? {
        store.memorizationLists.first { $0.day == InterviewClock.day() && !$0.isTargetedPaper }
    }
    private var targetedEligibleCount: Int {
        InterviewJDMemorizationSelector.eligibleCandidates(
            questions: store.questions,
            projects: selectedProjects,
            experiences: selectedExperiences,
            sections: selectedSections,
            allowedIDs: store.allowedQuestionIDs(for: customPool)
        ).count
    }

    init(store: InterviewStore, initialMode: String = "daily", initialJDID: String? = nil) {
        self.store = store
        self.initialJDID = initialJDID
        let wantsAI = initialMode == "ai" || initialMode == "jd" || initialMode == "custom" || initialJDID != nil
        self.explicitAIMode = wantsAI
        _mode = State(initialValue: wantsAI ? "ai" : "daily")
    }

    func action(_ work: () throws -> Void) { do { try work() } catch { localError = error.localizedDescription } }
    var body: some View {
        let skipCatalog = generationMode == .aiGenerate && customPool == .none
        let eligibleCount = isTargetedMode ? targetedEligibleCount : 0
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "直接背诵")
                Spacer()
                DQSheetCloseButton(action: { dismiss() }).disabled(generatingJD)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        if isTargetedMode {
                            let noCandidate = !skipCatalog && eligibleCount == 0
                            Image(systemName: noCandidate ? "exclamationmark.triangle.fill" : "sparkles")
                                .font(.system(size: 11))
                                .foregroundStyle(noCandidate ? DQStyle.warning : DQStyle.accent)
                            Text(skipCatalog
                                 ? "仅带岗位与已选项目背景，不附题库目录"
                                 : (eligibleCount == 0 ? "当前范围暂无可用题目" : "当前参考范围 \(eligibleCount) 题"))
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                        } else {
                            Image(systemName: store.memorizationBankIDs.isEmpty ? "exclamationmark.triangle.fill" : "bookmark.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(store.memorizationBankIDs.isEmpty ? DQStyle.warning : DQStyle.accent)
                            Text(store.memorizationBankIDs.isEmpty
                                 ? "背诵题库为空，请先在知识库加入题目"
                                 : "背诵题库已选 \(store.memorizationBankIDs.count) 题")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "岗位")
                        TextField("例如：后端工程师", text: $role).dqInput()
                    }
                    PracticeScopeSection(
                        store: store,
                        projects: $projects,
                        experiences: $experiences,
                        sections: $sections,
                        availableSections: availableSections
                    )
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "出题方式")
                        DQSegmented(selection: $mode, options: [("daily", "每日出卷"), ("ai", "AI 专项出卷")], fill: true)
                            .onChange(of: mode) { _, _ in
                                localError = nil
                                jdCopiedPromptInfo = nil
                            }
                    }
                    if isTargetedMode {
                        aiTargetedConfigSection(eligibleCount: eligibleCount)
                    }
                    if !isTargetedMode {
                        PracticeQuotaCard(sprint: $sprint, total: $total, reviews: $reviews, newCount: $newCount, ratio: $ratio)
                    }
                }.padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6)).disabled(generatingJD)
            }
            if let error = localError { FieldError(message: error).textSelection(.enabled) }
            HStack {
                Spacer()
                if generatingJD {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(generationMode == .aiGenerate ? "出题中…" : "组卷中…").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                    }
                } else if let list = existingMemorization {
                    Button("查看已有清单") {
                        store.selectedMemorizationDay = list.id
                        store.showDailyMemorization = true
                        dismiss()
                    }.buttonStyle(DQButtonStyle())
                }
                Button(primaryActionTitle) {
                    if isTargetedMode {
                        if isJDExternalMode { importExternalTargetedMemorization() } else { generateTargetedMemorization() }
                        return
                    }
                    generateMemorization()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(generatingJD || (isJDExternalMode && jdExternalResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }.padding(22).frame(width: 560, height: isTargetedMode ? (isJDExternalMode ? 760 : 690) : 560).background(DQStyle.canvas)
            .onAppear(perform: loadInitialState)
            .onDisappear {
                if mode == "ai" { saveTargetedDraft() }
            }
    }

    private func loadInitialState() {
        role = store.role
        projects = Set(store.projects.map { $0.text("id") })
        experiences = Set(store.experiences.map { $0.text("id") })
        if store.questions.contains(where: \.isExperience) { sections.insert("实习/正职") }
        total = store.config.integer("questions_per_session", 24)
        let activeProfile = store.activeAIProfile
        let modelReady = !activeProfile.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && InterviewAIClient.requestURL(for: activeProfile.asSettings) != nil
        if !modelReady { jdExecutionMode = "external" }

        if let initialJDID, let jd = store.jobDescriptions.first(where: { $0.id == initialJDID }) {
            selectedJDSelection = jd.id
            jdCompany = jd.company
            jobDescription = jd.content
            if !jd.role.isEmpty { role = jd.role }
            mode = "ai"
            return
        }
        if let draft = store.lastTargetedMemorizationDraft {
            role = draft.role
            projects = draft.projects
            experiences = draft.experiences
            sections = draft.sections
            mode = explicitAIMode ? "ai" : draft.mode
            generationMode = draft.generationMode
            customPool = draft.customPool
            selectedJDSelection = draft.selectedJDSelection
            jdCompany = draft.jdCompany
            jobDescription = draft.jobDescription
            customRequirement = draft.customRequirement
            customTitle = draft.customTitle
            aiTargetCount = draft.aiTargetCount
            touchedTargetCount = draft.touchedTargetCount
            jdExecutionMode = draft.jdExecutionMode
            jdCopiedPromptInfo = draft.copiedPromptInfo
            return
        }
        if !isTargetedMode, let raw = existingDailyMemorization?.raw {
            role = raw.text("role", store.role)
            if raw["projects"] != nil { projects = Set(raw.strings("projects")) }
            if raw["experiences"] != nil { experiences = Set(raw.strings("experiences")) }
            if raw["sections"] != nil { sections = Set(raw.strings("sections")) }
            total = raw.integer("total", total)
            reviews = raw.integer("review_limit", reviews)
            if let count = raw["fresh"]?.number {
                sprint = true; newCount = Int(count); ratio = raw["ratio"]?.number ?? 0.5
            }
        }
    }

    private func saveTargetedDraft(clearCopiedInfo: Bool = false) {
        store.lastTargetedMemorizationDraft = InterviewTargetedDraft(
            role: role,
            projects: projects,
            experiences: experiences,
            sections: sections,
            mode: mode,
            generationMode: generationMode,
            customPool: customPool,
            selectedJDSelection: selectedJDSelection,
            jdCompany: jdCompany,
            jobDescription: jobDescription,
            customRequirement: customRequirement,
            customTitle: customTitle,
            aiTargetCount: aiTargetCount,
            touchedTargetCount: touchedTargetCount,
            jdExecutionMode: jdExecutionMode,
            copiedPromptInfo: clearCopiedInfo ? nil : jdCopiedPromptInfo
        )
    }

    private func generateMemorization() {
        action {
            guard !store.memorizationBankIDs.isEmpty else {
                throw InterviewError.message("背诵题库暂无题目，请先在知识库把题目加入背诵题库。")
            }
            try store.generateDailyMemorization(role: role.isEmpty ? store.role : role, projects: selectedProjects,
                experiences: selectedExperiences, sections: selectedSections, total: total, reviews: reviews, fresh: sprint ? newCount : nil,
                ratio: sprint ? ratio : nil, plan: nil)
            store.showDailyMemorization = true
            dismiss()
        }
    }
    private var primaryActionTitle: String {
        if isTargetedMode {
            if isJDExternalMode { return "解析并生成试卷" }
            if generatingJD { return generationMode == .aiGenerate ? "出题中…" : "组卷中…" }
            return generationMode == .aiGenerate ? "AI 生成联动试卷" : "生成专项试卷"
        }
        return "生成清单"
    }

    private static let customRequirementPresets: [(label: String, text: String)] = [
        ("八股拷打项目", "结合底层八股原理，围绕已选项目出连环深挖题，每题优先联动项目实现与相关底层考点。"),
        ("高频原理深挖", "聚焦高频核心考点与底层实现机制，重点考察边界条件、性能权衡与故障兜底。"),
        ("标星变式追问", "围绕已标记重点题进行变式延伸与连环追问，强化薄弱环节。"),
        ("岗位业务扩充", "围绕目标岗位核心职责与业务场景，结合我已选项目的技术栈，系统扩充核心技术方案、架构设计与面试应对思路，不重复基础八股。"),
    ]

    @ViewBuilder
    private func aiTargetedConfigSection(eligibleCount: Int) -> some View {
        let hasInput = !activeJDText.isEmpty || !customRequirement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let skipCatalog = generationMode == .aiGenerate && customPool == .none
        let maxRange = generationMode == .aiGenerate ? 1...30 : 1...100
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(title: "出题模式")
                DQSegmented(
                    selection: $generationMode,
                    options: InterviewTargetedGenerationMode.allCases.map { ($0, $0.title) },
                    fill: true
                )
                .onChange(of: generationMode) { _, next in
                    localError = nil
                    jdCopiedPromptInfo = nil
                    if next == .bankSelect && customPool == .none {
                        customPool = .all
                    }
                    if !touchedTargetCount {
                        aiTargetCount = next == .aiGenerate ? 8 : 20
                    } else if next == .aiGenerate && aiTargetCount > 30 {
                        aiTargetCount = 30
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(title: generationMode == .aiGenerate ? "参考题库" : "题库范围")
                DQSegmented(
                    selection: $customPool,
                    options: InterviewMemorizationCandidatePool.options(for: generationMode).map { ($0, $0.title) },
                    fill: true
                )
                .onChange(of: customPool) { _, _ in
                    localError = nil
                    jdCopiedPromptInfo = nil
                }
            }
            Divider()
            HStack {
                FieldLabel(title: "目标岗位 JD")
                Spacer()
                Picker("选择岗位 JD", selection: $selectedJDSelection) {
                    Text("不限定 JD").tag("__none__")
                    Text("粘贴新 JD").tag("__new__")
                    if !store.jobDescriptions.isEmpty {
                        Divider()
                        ForEach(store.jobDescriptions) { jd in
                            Text(jd.pickerLabel).tag(jd.id)
                        }
                    }
                }
                .labelsHidden().pickerStyle(.menu).frame(maxWidth: 260)
                .onChange(of: selectedJDSelection) { _, newValue in
                    localError = nil
                    jdCopiedPromptInfo = nil
                    if newValue == "__none__" || newValue == "__new__" {
                        jdCompany = ""
                        jobDescription = ""
                    } else if let jd = store.jobDescriptions.first(where: { $0.id == newValue }) {
                        jdCompany = jd.company
                        if !jd.role.isEmpty { role = jd.role }
                        jobDescription = jd.content
                    }
                }
            }
            if selectedJDSelection != "__none__" {
                TextField("公司名称（选填）", text: $jdCompany).dqInput()
                TextEditor(text: $jobDescription)
                    .font(.system(size: 12)).lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .frame(height: 92)
                    .padding(6)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                    .overlay(alignment: .topLeading) {
                        if jobDescription.isEmpty {
                            Text("粘贴目标岗位职责与任职要求")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 11).padding(.top, 12)
                                .allowsHitTesting(false)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    FieldLabel(title: "个性化需求")
                    Spacer()
                    ForEach(Self.customRequirementPresets, id: \.label) { preset in
                        Button(preset.label) {
                            customRequirement = preset.text
                            if preset.label == "标星变式追问", !store.starredQuestionIDs.isEmpty {
                                customPool = .starred
                            } else if preset.label == "岗位业务扩充" {
                                generationMode = .aiGenerate
                            }
                        }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(DQStyle.soft, in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
                TextEditor(text: $customRequirement)
                    .font(.system(size: 12)).lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .frame(height: 84)
                    .padding(6)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                    .overlay(alignment: .topLeading) {
                        if customRequirement.isEmpty {
                            Text("选填，如：侧重高并发场景与底层原理深挖")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 11).padding(.top, 12)
                                .allowsHitTesting(false)
                        }
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(title: "试卷标题")
                TextField("选填，留空自动生成", text: $customTitle).dqInput()
            }
            Divider()
            HStack {
                Text("目标题量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                Spacer()
                DQNumberInput(
                    value: Binding(
                        get: { aiTargetCount },
                        set: { aiTargetCount = $0; touchedTargetCount = true }
                    ),
                    in: maxRange,
                    suffix: "题"
                )
            }
            Divider()
            executionModeSection(canCopy: hasInput && (eligibleCount > 0 || skipCatalog), onCopy: copyExternalTargetedPrompt)
        }.padding(12).dqCard(radius: 10)
    }

    @ViewBuilder
    private func executionModeSection(canCopy: Bool, onCopy: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(title: "执行方式")
            DQSegmented(
                selection: $jdExecutionMode,
                options: [("direct", "软件内直连 AI"), ("external", "外部 AI 执行")],
                fill: true
            )
            .onChange(of: jdExecutionMode) { _, _ in localError = nil }
            if jdExecutionMode == "external" {
                HStack(spacing: 8) {
                    Button(action: onCopy) {
                        Label("1. 复制出卷提示词", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(!canCopy)
                    Button {
                        importExternalJSONFile()
                    } label: {
                        Label("导入 JSON 文件", systemImage: "folder")
                    }
                    .buttonStyle(DQButtonStyle())
                    if !jdExternalResponse.isEmpty {
                        Button("清空") {
                            jdExternalResponse = ""
                            importedJSONFileName = nil
                            localError = nil
                        }.buttonStyle(DQButtonStyle())
                    }
                    Spacer()
                }
                if let info = jdCopiedPromptInfo {
                    Text(info)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DQStyle.success)
                        .lineLimit(1)
                }
                if let fileName = importedJSONFileName {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.text.fill").font(.system(size: 10.5)).foregroundStyle(DQStyle.accent)
                        Text("已读取：\(fileName)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DQStyle.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                TextEditor(text: $jdExternalResponse)
                    .font(.system(size: 11.5, design: .monospaced)).lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .frame(height: 92)
                    .padding(6)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                    .overlay(alignment: .topLeading) {
                        if jdExternalResponse.isEmpty {
                            Text("2. 粘贴外部 AI 返回的 JSON，或点击上方「导入 JSON 文件」读取")
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 11).padding(.top, 11)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: jdExternalResponse) { _, newValue in
                        let detected = InterviewJDMemorizationSelector.detectExternalGenerationMode(
                            from: newValue,
                            fallback: generationMode
                        )
                        if detected != generationMode { generationMode = detected }
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { localError = nil }
                    }
            }
        }
    }

    private func importExternalJSONFile() {
        let panel = NSOpenPanel()
        panel.title = "选择外部 AI 生成的试卷 JSON 文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.json, .plainText]
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
                .replacingOccurrences(of: "\u{FEFF}", with: "")
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                localError = "所选文件内容为空。"
                return
            }
            jdExternalResponse = content
            importedJSONFileName = url.lastPathComponent
            generationMode = InterviewJDMemorizationSelector.detectExternalGenerationMode(
                from: content,
                fallback: generationMode
            )
            localError = nil
        } catch {
            localError = "读取 JSON 文件失败：\(error.localizedDescription)"
        }
    }

    private func copyExternalTargetedPrompt() {
        localError = nil
        let cleanJD = activeJDText
        let cleanReq = customRequirement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanJD.isEmpty || !cleanReq.isEmpty else {
            localError = "请至少选择岗位 JD 或填写个性化需求。"
            return
        }
        let targetRole = role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? store.role : role
        let skipCatalog = generationMode == .aiGenerate && customPool == .none
        let input = InterviewJDSelectionInput(
            company: selectedJDSelection == "__none__" ? "" : jdCompany,
            role: targetRole,
            jobDescription: cleanJD,
            customRequirement: cleanReq,
            projects: store.projects,
            experiences: store.experiences,
            questions: store.questions,
            selectedProjects: selectedProjects,
            selectedExperiences: selectedExperiences,
            selectedSections: selectedSections,
            maxCount: aiTargetCount,
            selectionKind: cleanReq.isEmpty ? .jd : .custom,
            generationMode: generationMode,
            customTitle: customTitle,
            allowedQuestionIDs: store.allowedQuestionIDs(for: customPool),
            skipQuestionCatalog: skipCatalog
        )
        do {
            let built = try InterviewJDMemorizationSelector.buildExternalPrompt(input: input)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(built.prompt, forType: .string)
            if built.candidateCount == 0 {
                jdCopiedPromptInfo = "已复制（仅带项目背景，\(built.charCount) 字）"
            } else if built.matchedCount > 0 {
                jdCopiedPromptInfo = "已复制（参考 \(built.candidateCount) 题，高相关 \(built.matchedCount) 题，\(built.charCount) 字）"
            } else {
                jdCopiedPromptInfo = "已复制（参考 \(built.candidateCount) 题，\(built.charCount) 字）"
            }
            saveTargetedDraft()
        } catch {
            localError = error.localizedDescription
        }
    }

    private func importExternalTargetedMemorization() {
        guard !jdExternalResponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            localError = "请先粘贴外部 AI 返回的 JSON，或导入 JSON 文件。"
            return
        }
        localError = nil
        let cleanJD = activeJDText
        let cleanReq = customRequirement.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingID = (selectedJDSelection == "__none__" || selectedJDSelection == "__new__") ? nil : selectedJDSelection
        let targetRole = role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? store.role : role
        action {
            _ = try store.importExternalTargetedMemorization(
                generationMode: generationMode,
                rawResponse: jdExternalResponse,
                title: customTitle,
                existingJDID: existingID,
                company: selectedJDSelection == "__none__" ? "" : jdCompany,
                role: targetRole,
                jobDescription: cleanJD,
                requirement: cleanReq,
                pool: customPool,
                projects: selectedProjects,
                experiences: selectedExperiences,
                sections: selectedSections,
                maxCount: aiTargetCount
            )
            saveTargetedDraft(clearCopiedInfo: true)
            store.showDailyMemorization = true
            dismiss()
        }
    }

    private func generateTargetedMemorization() {
        let cleanJD = activeJDText
        let cleanReq = customRequirement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanJD.isEmpty || !cleanReq.isEmpty else {
            localError = "请至少选择岗位 JD 或填写个性化需求。"
            return
        }
        localError = nil
        generatingJD = true
        let gMode = generationMode
        let targetTitle = customTitle
        let existingID = (selectedJDSelection == "__none__" || selectedJDSelection == "__new__") ? nil : selectedJDSelection
        let targetCompany = selectedJDSelection == "__none__" ? "" : jdCompany
        let targetRole = role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? store.role : role
        let pool = customPool
        let chosenProjects = selectedProjects
        let chosenExperiences = selectedExperiences
        let chosenSections = selectedSections
        let maxCount = aiTargetCount
        Task {
            defer { generatingJD = false }
            do {
                _ = try await store.generateTargetedMemorization(
                    generationMode: gMode,
                    title: targetTitle,
                    existingJDID: existingID,
                    company: targetCompany,
                    role: targetRole,
                    jobDescription: cleanJD,
                    requirement: cleanReq,
                    pool: pool,
                    projects: chosenProjects,
                    experiences: chosenExperiences,
                    sections: chosenSections,
                    maxCount: maxCount
                )
                saveTargetedDraft(clearCopiedInfo: true)
                store.showDailyMemorization = true
                dismiss()
            } catch {
                localError = error.localizedDescription
            }
        }
    }
}

