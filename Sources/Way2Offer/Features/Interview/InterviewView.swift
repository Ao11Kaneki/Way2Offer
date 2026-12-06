import SwiftUI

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
    @EnvironmentObject private var quota: QuotaStore
    @State private var tab = "practice"
    @State private var reviewMode = "records"
    @State private var setup: InterviewPracticeKind?
    @State private var reviewRequest = 0
    @State private var plans = false
    @State private var externalAI = false
    @State private var guide = false
    @State private var agentWorkspace = false
    @State private var handledWidgetStartID: UUID?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                DQSegmented(selection: Binding(get: { tab }, set: { tab = $0; interview.notice = nil }),
                            options: [("practice", "练习"), ("history", "复盘")], animateSelection: false)
                Spacer(minLength: 8)
                QuickNoteEntryButton()
                if tab == "practice" {
                    Button { plans = true } label: {
                        Label("已存试卷", systemImage: "doc.text")
                    }.buttonStyle(DQIconButtonStyle()).help("管理已保存试卷")
                    Button { setup = .interview } label: {
                        Label("新练习", systemImage: "plus")
                    }.buttonStyle(DQButtonStyle(prominent: true))
                }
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
        .sheet(item: $setup, onDismiss: showMemorizationReview) { kind in
            InterviewSetupView(store: interview, initialKind: kind)
        }
        .sheet(isPresented: $plans) { InterviewPlansView(store: interview) }
        .sheet(isPresented: $externalAI) {
            ExternalAIInterviewSheet(store: interview) {
                interview.scrollToAIModelSettings = true
                quota.route = .settings
            }
        }
        .sheet(isPresented: $guide) { InterviewImportGuide(store: interview) }
        .sheet(isPresented: $agentWorkspace) { InterviewAgentWorkspaceSheet(store: interview) }
        .alert("模拟面试", isPresented: Binding(get: { interview.error != nil }, set: { if !$0 { interview.error = nil } })) { Button("好") { interview.error = nil } } message: { Text(interview.error ?? "") }
        .onAppear {
            interview.perform { try interview.reloadIfBankChanged() }
            handleWidgetStart(quota.interviewWidgetStartID)
        }
        .onChange(of: quota.interviewWidgetStartID) { _, requestID in
            handleWidgetStart(requestID)
        }
        .onChange(of: interview.showPractice) { _, value in if value { tab = "practice"; interview.showPractice = false } }
    }
    private func showMemorizationReview() {
        guard interview.showDailyMemorization else { return }
        interview.showDailyMemorization = false
        reviewRequest += 1
        reviewMode = "records"
        tab = "history"
    }
    private var reviewHub: some View {
        let dueCount = interview.engine.due().count
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                DQSegmented(
                    selection: $reviewMode,
                    options: [
                        ("records", "历史场次"),
                        ("review", dueCount > 0 ? "到期与薄弱 (\(dueCount))" : "到期与薄弱")
                    ],
                    animateSelection: false
                )
                Spacer()
            }
            if reviewMode == "review" {
                InterviewStatsView(store: interview)
            } else {
                InterviewHistoryView(store: interview) { tab = "practice" }.id(reviewRequest)
            }
        }
    }
    private func handleWidgetStart(_ requestID: UUID?) {
        guard let requestID, handledWidgetStartID != requestID else { return }
        handledWidgetStartID = requestID
        quota.consumeInterviewWidgetStartRequest(requestID)
        tab = "practice"
        if !interview.continueFromWidgetIfPossible() { setup = .interview }
    }
    private var practice: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let freeSession = interview.activeFreeSession {
                FreeAIInterviewSessionView(store: interview, session: freeSession) {
                    reviewMode = "records"
                    tab = "history"
                }
                .id(freeSession.id)
            } else if let session = interview.current, session.active, !interview.viewingWelcome {
                InterviewSessionView(store: interview, session: session).id(session.id)
            } else {
                let dueCount = interview.engine.due().count
                GeometryReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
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
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(alignment: .top) {
                                Image(systemName: "quote.bubble").font(.system(size: 28, weight: .light))
                                    .foregroundStyle(DQStyle.accent)
                                    .frame(width: 48, height: 48)
                                    .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 14))
                                Spacer()
                                HStack(spacing: 8) {
                                    statPill("\(interview.questions.count) 道题库", icon: "books.vertical")
                                    statPill("\(dueCount) 道到期复述", icon: "clock.arrow.circlepath",
                                             highlight: dueCount > 0)
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("把学过的，讲清楚。").font(.system(size: 24, weight: .semibold)).tracking(-0.6)
                            }
                            InterviewImportActions(store: interview) { guide = true }
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .dqCard(radius: 14)
                        if interview.questions.isEmpty {
                            InterviewZeroBankOnboardingCard(
                                store: interview,
                                openImportGuide: { guide = true },
                                openAgentWorkspace: { agentWorkspace = true }
                            )
                        }

                        InterviewWelcomeCards(
                            canPractice: !interview.questions.isEmpty,
                            dueCount: dueCount,
                            choose: { kind in
                                if kind == .memorize {
                                    interview.perform {
                                        try interview.reload()
                                        setup = kind
                                    }
                                } else {
                                    setup = kind
                                }
                            },
                            browseBank: {
                                interview.notice = nil
                                quota.route = .library
                            },
                            openReview: {
                                interview.notice = nil
                                reviewMode = "review"
                                tab = "history"
                            },
                            openAgentWorkspace: {
                                agentWorkspace = true
                            },
                            openExternalAI: {
                                externalAI = true
                            }
                        )

                        InterviewOverviewPanel(
                            interview: interview,
                            openLibrary: {
                                interview.notice = nil
                                quota.route = .library
                            },
                            openReview: {
                                interview.notice = nil
                                reviewMode = "review"
                                tab = "history"
                            },
                            openSession: { sessionID in
                                interview.notice = nil
                                interview.selectedSessionID = sessionID
                                reviewMode = "records"
                                tab = "history"
                            },
                            openMemorization: { day in
                                interview.notice = nil
                                interview.selectedMemorizationDay = day
                                reviewMode = "records"
                                tab = "history"
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        case .interview: "仅从背诵题库按岗位抽题问答，依据参考答案统一生成 AI 评分与遗忘曲线复盘。"
        case .memorize: "仅从背诵题库按每日配比或指定试卷生成结构化背诵清单，快速过一遍核心结论与边界。"
        }
    }
    var icon: String { self == .interview ? "bubble.left.and.bubble.right.fill" : "text.book.closed.fill" }
    var actionTitle: String { self == .interview ? "配置并开始面试" : "生成背诵清单" }
}

private struct InterviewWelcomeCards: View {
    let canPractice: Bool
    let dueCount: Int
    let choose: (InterviewPracticeKind) -> Void
    let browseBank: () -> Void
    let openReview: () -> Void
    let openAgentWorkspace: () -> Void
    let openExternalAI: () -> Void

    var body: some View {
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
                    subtitle: "依据简历与参数直连已配 API 实时流式面试并归档复盘，也支持复制提示词给外部 AI。",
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
            HStack(spacing: 12) {
                Button(action: browseBank) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2").foregroundStyle(DQStyle.accent)
                        Text("浏览与管理题库").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .dqCard(radius: 12)
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)

                Button(action: openAgentWorkspace) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles").foregroundStyle(DQStyle.accent)
                        Text("建库内置 Skill").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .dqCard(radius: 12)
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)

                if dueCount > 0 {
                    Button(action: openReview) {
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(DQStyle.accent)
                            Text("查看 \(dueCount) 道到期复述题").font(.system(size: 13, weight: .medium))
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .dqCard(radius: 12, fill: DQStyle.soft.opacity(0.55))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                Text("Way2Offer 专注本地知识库与练习；后续批量优化答案、八股联动项目实战及软件个性化拓展，均建议在外部 Coding Agent 中完成。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("去优化与联动") { openAgentWorkspace() }
                    .font(.system(size: 11.5, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(DQStyle.accent)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(DQStyle.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
        }
    }
}

private struct InterviewOverviewPanel: View {
    @ObservedObject var interview: InterviewStore
    let openLibrary: () -> Void
    let openReview: () -> Void
    let openSession: (String) -> Void
    let openMemorization: (String) -> Void

    private struct RecentItem: Identifiable {
        enum Kind { case session(String), memorization(String), free }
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
        for s in interview.sessions where !s.active && !s.events.isEmpty {
            let created = s.raw.text("finished_at", s.raw.text("created_at"))
            let count = s.events.filter { !$0.isFollowup }.count
            let scorePart = s.average.map { " · 均分 \(Int($0.rounded()))" } ?? ""
            items.append(RecentItem(
                id: "s-\(s.id)",
                tag: "面试",
                title: s.role,
                detail: "\(count) 题\(scorePart)",
                dateText: shortDate(created),
                sortKey: created,
                kind: .session(s.id)
            ))
        }
        for m in interview.memorizationLists where !m.questions.isEmpty {
            let key = m.createdAt.isEmpty ? m.day : m.createdAt
            items.append(RecentItem(
                id: "m-\(m.id)",
                tag: "背诵",
                title: m.raw.text("role", "每日背诵清单"),
                detail: "\(m.questions.count) 题",
                dateText: shortDate(m.day.isEmpty ? m.createdAt : m.day),
                sortKey: key,
                kind: .memorization(m.id)
            ))
        }
        for f in interview.freeSessions where !f.active {
            let key = f.finishedAt ?? f.createdAt
            items.append(RecentItem(
                id: "f-\(f.id)",
                tag: "自由 AI",
                title: f.role,
                detail: "\(f.userTurnCount) 轮对话",
                dateText: shortDate(key),
                sortKey: key,
                kind: .free
            ))
        }
        return Array(items.sorted { $0.sortKey > $1.sortKey }.prefix(6))
    }

    private func shortDate(_ text: String) -> String {
        guard text.count >= 10 else { return text }
        let start = text.index(text.startIndex, offsetBy: 5)
        let end = text.index(text.startIndex, offsetBy: 10)
        return String(text[start..<end])
    }

    var body: some View {
        let memQuestions = interview.memorizationBank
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
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("背诵题库进度").font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Button(action: openLibrary) {
                        HStack(spacing: 3) {
                            Text("查看题库")
                            Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                    }.buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("已练 \(practiced) / \(total) 题")
                            .font(.system(size: 12.5, weight: .medium))
                            .monospacedDigit()
                        Spacer()
                        Text("\(Int((coverage * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.accent)
                    }
                    ProgressBar(value: coverage, tint: DQStyle.accent, height: 6)
                }

                HStack(spacing: 8) {
                    if experienceCount > 0 {
                        metricCell(title: "实习/正职", count: experienceCount)
                    }
                    metricCell(title: "项目题", count: projectCount)
                    metricCell(title: "八股题", count: knowledgeCount)
                    metricCell(title: "算法题", count: algoCount)
                    metricCell(title: "到期复述", count: dueCount)
                }

                VStack(spacing: 8) {
                    if experienceCount > 0 {
                        sectionProgressRow(title: "实习/正职", practiced: experiencePracticed, total: experienceCount)
                    }
                    sectionProgressRow(title: "项目题", practiced: projectPracticed, total: projectCount)
                    sectionProgressRow(title: "八股题", practiced: knowledgePracticed, total: knowledgeCount)
                    sectionProgressRow(title: "算法题", practiced: algoPracticed, total: algoCount)
                }
                .padding(10)
                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))

                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity, alignment: .topLeading)
            .dqCard(radius: 12)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("最近练习记录").font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Button(action: openReview) {
                        HStack(spacing: 3) {
                            Text("全部复盘")
                            Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11.5, weight: .medium))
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
                        Text("从上方选择一种练习方式，完成后会自动归档到这里。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(DQStyle.secondary.opacity(0.85))
                            .multilineTextAlignment(.center)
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
                                case .free: openReview()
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
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity, alignment: .topLeading)
            .dqCard(radius: 12)
        }
    }

    private func sectionProgressRow(title: String, practiced: Int, total: Int) -> some View {
        let ratio = total > 0 ? Double(practiced) / Double(total) : 0
        return HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
                .frame(width: 40, alignment: .leading)
            ProgressBar(value: ratio, tint: DQStyle.accent, height: 4)
            Text("\(practiced)/\(total)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
                .monospacedDigit()
                .frame(width: 50, alignment: .trailing)
        }
    }

    private func metricCell(title: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(count)")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DQStyle.ink)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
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
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                        .frame(width: 36, height: 36)
                        .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 10))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(hovering && enabled ? DQStyle.accent : DQStyle.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(DQStyle.ink)
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text(actionTitle).font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(DQStyle.accent)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(hovering && enabled ? DQStyle.soft.opacity(0.35) : DQStyle.surface)
                    .shadow(color: Color.black.opacity(hovering && enabled ? 0.07 : 0.03), radius: hovering ? 6 : 3, y: 1)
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
        .animation(.easeOut(duration: 0.14), value: hovering)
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
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(Array(session.events.enumerated()), id: \.element.id) { index, event in
                            InterviewConversationTurn(event: event, number: index + 1, review: session.plan?.reviews.contains(event.questionID) == true)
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
                    if let last = session.events.last(where: { !$0.isFollowup }), let q = store.questions.first(where: { $0.id == last.questionID }), !q.followups.isEmpty {
                        Menu("题卡追问") {
                            ForEach(Array(q.followups.enumerated()), id: \.offset) { _, f in
                                Button(f.question) { store.perform { try store.addFollowup(f.question, reference: f.answer, parentID: q.id) } }
                            }
                        }.fixedSize()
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
            Button("结束并保存未评分复盘") { store.perform { try store.finish(allowUngraded: true, dropPending: true) } }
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
private struct InterviewSetupView: View {
    @ObservedObject var store: InterviewStore
    @State private var kind: InterviewPracticeKind
    @Environment(\.dismiss) private var dismiss
    @State private var role = ""
    @State private var projects = Set<String>()
    @State private var experiences = Set<String>()
    @State private var sections: Set<String> = ["项目", "八股"]
    @State private var mode = "daily"
    @State private var planID = ""
    @State private var total = 24
    @State private var reviews = 8
    @State private var sprint = false
    @State private var newCount = 16
    @State private var ratio = 0.5
    @State private var day = 1
    @State private var localError: String?
    private var memorizationOnly: Bool { kind == .memorize }
    var selectedProjects: [String] { store.projects.map { $0.text("id") }.filter { projects.contains($0) } }
    var selectedExperiences: [String] { store.experiences.map { $0.text("id") }.filter { experiences.contains($0) } }
    private var availableSections: [String] {
        var list = ["项目", "八股"]
        if !store.experiences.isEmpty || store.questions.contains(where: \.isExperience) { list.insert("实习/正职", at: 0) }
        if memorizationOnly { list.append("算法") }
        return list
    }
    var selectedSections: [String] { availableSections.filter { sections.contains($0) } }
    var selectedPlan: InterviewPlan? { store.plans.first { $0.id == planID } }
    private var existingMemorization: InterviewMemorization? { store.memorizationLists.first { $0.day == InterviewClock.day() } }

    init(store: InterviewStore, initialKind: InterviewPracticeKind) {
        self.store = store
        _kind = State(initialValue: initialKind)
    }

    func action(_ work: () throws -> Void) { do { try work() } catch { localError = error.localizedDescription } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FormHeading(title: "新练习")
            DQSegmented(selection: $kind, options: InterviewPracticeKind.allCases.map { ($0, $0.title) }, fill: true)
                .onChange(of: kind) { _, _ in
                    localError = nil
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Image(systemName: store.memorizationBankIDs.isEmpty ? "exclamationmark.triangle.fill" : "bookmark.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(store.memorizationBankIDs.isEmpty ? DQStyle.warning : DQStyle.accent)
                        Text(store.memorizationBankIDs.isEmpty
                             ? "背诵题库暂无题目，\(memorizationOnly ? "直接背诵" : "知识库面试")仅从背诵题库出题，请先在知识库加入题目。"
                             : (memorizationOnly
                                ? "仅从背诵题库出题（已选 \(store.memorizationBankIDs.count) 题），按场次顺序轮转生成结构化背诵清单。"
                                : "仅从背诵题库出题（已选 \(store.memorizationBankIDs.count) 题），按所选分区出题。"))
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
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "出题方式")
                        let modeOptions: [(String, String)] = [("daily", "每日出卷"), ("plan", "已有试卷")]
                        DQSegmented(selection: $mode, options: modeOptions, fill: true)
                    }
                    if mode == "plan" {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                FieldLabel(title: "选择试卷")
                                Spacer()
                                Picker("选择试卷", selection: $planID) {
                                    Text("请选择").tag("")
                                    ForEach(store.plans) { Text($0.title).tag($0.id) }
                                }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 260)
                            }
                            if let plan = selectedPlan {
                                Text("\(plan.items.count) 题，其中复述 \(plan.reviews.count) 题")
                                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            }
                        }.padding(12).dqCard(radius: 10)
                    }
                    if mode == "daily" {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("默认 8 道新项目题 + 8 道新八股题 + 8 道到期复述。复述不足时以新题补齐，按背诵题库内主题轮转出题。")
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Divider().overlay(DQStyle.line)
                            HStack {
                                Text("冲刺配比").font(.system(size: 13, weight: .medium))
                                Spacer()
                                Toggle("冲刺配比", isOn: $sprint).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }.help("指定新题数、到期复述上限及项目占比。")
                            if sprint {
                                HStack {
                                    Text("新题数量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                                    Spacer()
                                    Stepper("\(newCount) 题", value: $newCount, in: 0...100).font(.system(size: 13, weight: .medium)).monospacedDigit()
                                }
                                HStack {
                                    Text("到期复述上限").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                                    Spacer()
                                    Stepper("最多 \(reviews) 题", value: $reviews, in: 0...200).font(.system(size: 13, weight: .medium)).monospacedDigit()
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
                                    Stepper("\(total) 题", value: $total, in: 1...100).font(.system(size: 13, weight: .medium)).monospacedDigit()
                                }
                                HStack {
                                    Text("到期复述上限").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                                    Spacer()
                                    Stepper("最多 \(reviews) 题", value: $reviews, in: 0...100).font(.system(size: 13, weight: .medium)).monospacedDigit()
                                }
                            }
                        }.padding(14).dqCard(radius: 10)
                    }
                    if !memorizationOnly {
                        HStack {
                            Text("背诵日程").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            Spacer()
                            Stepper("D\(day)", value: $day, in: 1...365).font(.system(size: 13, weight: .medium)).monospacedDigit()
                        }.padding(12).dqCard(radius: 10)
                    }
                }.padding(1)
            }
            if let error = localError { FieldError(message: error).textSelection(.enabled) }
            HStack {
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                if memorizationOnly, let list = existingMemorization {
                    Button("查看已有清单") {
                        store.selectedMemorizationDay = list.id
                        store.showDailyMemorization = true
                        dismiss()
                    }.buttonStyle(DQButtonStyle())
                }
                Button(memorizationOnly ? "生成清单" : "开始面试") {
                if memorizationOnly { generateMemorization(); return }
                action {
                    guard !store.memorizationBankIDs.isEmpty else {
                        throw InterviewError.message("背诵题库暂无题目，请先在知识库把题目加入背诵题库。")
                    }
                    var plan = selectedPlan
                    if mode == "daily" { plan = try makePlan() }
                    if mode == "plan" && plan == nil { throw InterviewError.message("请选择试卷。") }
                    try store.start(role: role, projects: selectedProjects, experiences: selectedExperiences, sections: selectedSections, mode: mode, plan: plan)
                    dismiss()
                    if let plan { store.perform { try store.exportPlan(plan, day: day) } }
                }
            }.buttonStyle(DQButtonStyle(prominent: true)).keyboardShortcut(.defaultAction) }
        }.padding(22).frame(width: 560, height: 600).background(DQStyle.canvas)
            .onAppear {
                role = store.role
                projects = Set(store.projects.map { $0.text("id") })
                experiences = Set(store.experiences.map { $0.text("id") })
                if store.questions.contains(where: \.isExperience) { sections.insert("实习/正职") }
                total = store.config.integer("questions_per_session", 24)
                planID = store.plans.first?.id ?? ""
                if memorizationOnly, let raw = existingMemorization?.raw {
                    role = raw.text("role", store.role)
                    if raw["projects"] != nil { projects = Set(raw.strings("projects")) }
                    if raw["experiences"] != nil { experiences = Set(raw.strings("experiences")) }
                    if raw["sections"] != nil { sections = Set(raw.strings("sections")) }
                    total = raw.integer("total", total)
                    reviews = raw.integer("review_limit", reviews)
                    if let count = raw["fresh"]?.number {
                        sprint = true; newCount = Int(count); ratio = raw["ratio"]?.number ?? 0.5
                    }
                    let savedPlan = raw.text("plan_id")
                    if store.plans.contains(where: { $0.id == savedPlan }) { mode = "plan"; planID = savedPlan }
                }
            }
    }
    private func generateMemorization() {
        action {
            guard !store.memorizationBankIDs.isEmpty else {
                throw InterviewError.message("背诵题库暂无题目，请先在知识库把题目加入背诵题库。")
            }
            if mode == "plan" && selectedPlan == nil { throw InterviewError.message("请选择试卷。") }
            try store.generateDailyMemorization(role: role.isEmpty ? store.role : role, projects: selectedProjects,
                experiences: selectedExperiences, sections: selectedSections, total: total, reviews: reviews, fresh: sprint ? newCount : nil,
                ratio: sprint ? ratio : nil, plan: mode == "plan" ? selectedPlan : nil)
            store.showDailyMemorization = true
            dismiss()
        }
    }
    func makePlan() throws -> InterviewPlan {
        try store.generatePlan(role: role.isEmpty ? store.role : role, projects: selectedProjects, experiences: selectedExperiences, sections: selectedSections, total: total, reviews: reviews, fresh: sprint ? newCount : nil, ratio: sprint ? ratio : nil)
    }
}

