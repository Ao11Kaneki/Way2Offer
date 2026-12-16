import SwiftUI
import AppKit

struct InterviewQuestionDetail: View {
    let question: InterviewQuestion
    let tag: String
    var relatedQuestions: [InterviewQuestion] = []
    var positionLabel: String? = nil
    var store: InterviewStore? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                if question.isAlgorithm {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !question.codetopLabel.isEmpty {
                                badge(question.codetopLabel, prominent: true).monospacedDigit()
                            }
                            if !question.hot100Label.isEmpty {
                                badge(question.hot100Label, prominent: question.codetopLabel.isEmpty).monospacedDigit()
                            }
                            if question.codetopLabel.isEmpty && question.hot100Label.isEmpty, let positionLabel, !positionLabel.isEmpty {
                                badge(positionLabel, prominent: true).monospacedDigit()
                            }
                            if !question.leetcodeID.isEmpty {
                                badge("LC " + question.leetcodeID)
                            } else {
                                badge(question.displayID)
                            }
                            if !question.difficulty.isEmpty {
                                difficultyBadge(question.difficulty)
                            }
                            badge(question.hot100Group.isEmpty ? question.topic : question.hot100Group)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if let positionLabel, !positionLabel.isEmpty {
                                badge(positionLabel, prominent: true).monospacedDigit()
                                badge(question.displayID)
                            } else {
                                badge(question.displayID, prominent: true)
                            }
                            badge(question.section)
                            badge(question.topic)
                            if question.isAnswerOptimized {
                                Text("已优化")
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .foregroundStyle(DQStyle.success)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(DQStyle.success.opacity(0.14), in: Capsule())
                                    .help(question.answerOptimizedAt.isEmpty
                                          ? "已按规范完成答案优化；全局优化时默认跳过，除非单独指定重写"
                                          : "已于 \(question.answerOptimizedAt) 完成答案优化；全局优化时默认跳过，除非单独指定重写")
                            }
                            if !question.frequencyLabel.isEmpty {
                                Text(question.frequencyLabel).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                    .lineLimit(1).fixedSize()
                                    .padding(.leading, 4)
                            }
                        }
                    }
                }
            }
            Text(question.title).font(.system(size: 17, weight: .semibold)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if question.isAlgorithm {
                Divider().overlay(DQStyle.line)
                InterviewAlgorithmDescriptionSection(question: question, store: store)
                InterviewAlgorithmNotesSection(question: question, store: store)
            } else {
                if !question.personalSeenSources.isEmpty {
                    Text("个人面经问过：" + question.personalSeenSources.joined(separator: "、"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                }
                Divider().overlay(DQStyle.line)
                if question.hasLegacySections {
                    passage("总结 · 核心要点", question.memorizationAnswer.isEmpty ? "待补充" : question.memorizationAnswer, highlighted: true)
                    passage("详细解析", question.answer.isEmpty ? "待补充" : question.answer)
                    if !question.boundaries.isEmpty {
                        passage("边界与取舍", question.boundaries.map { "· " + $0 }.joined(separator: "\n"))
                    }
                } else {
                    InterviewMarkdownView(text: question.answer.isEmpty ? "待补充" : question.answer)
                }
                ForEach(Array(question.followups.enumerated()), id: \.offset) { n, f in
                    Divider().overlay(DQStyle.line)
                    passage("追问 \(n + 1) · \(f.question)", f.answer.isEmpty ? "待补充" : f.answer)
                }
                if !question.raw.strings("related_ids").isEmpty {
                    Text("关联题：" + question.raw.strings("related_ids").map { id in relatedQuestions.first { $0.id == id }?.displayID ?? id }.joined(separator: "、"))
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                }
            }
        }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func badge(_ text: String, prominent: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11, weight: prominent ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(prominent ? DQStyle.accent : DQStyle.secondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(prominent ? DQStyle.soft : DQStyle.track, in: Capsule())
    }
    private func difficultyBadge(_ level: String) -> some View {
        let tint: Color = switch level {
        case "简单": Color(nsColor: .systemGreen)
        case "困难": Color(nsColor: .systemRed)
        default: Color(nsColor: .systemOrange)
        }
        return Text(level)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(tint)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }
    private func passage(_ title: String, _ text: String, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(highlighted ? DQStyle.accent : DQStyle.secondary)
            InterviewMarkdownView(text: text)
        }
        .padding(highlighted ? 14 : 0)
        .background(
            Group {
                if highlighted {
                    RoundedRectangle(cornerRadius: 11).fill(DQStyle.soft.opacity(0.65))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(DQStyle.accent.opacity(0.18)))
                }
            }
        )
    }
}
struct InterviewLibraryRootView: View {
    @ObservedObject var interview: InterviewStore
    @EnvironmentObject private var quota: QuotaStore
    var body: some View {
        VStack(spacing: 0) {
            if interview.root == nil {
                InterviewEmptyState(icon: "books.vertical", title: "资料库暂不可用", detail: "请在设置中检查资料目录，或刷新重试。")
            } else {
                InterviewBankView(store: interview, isVisible: quota.route == .library, openSettings: { quota.route = .settings })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(interview.busy)
        .alert("知识库", isPresented: Binding(get: { interview.error != nil }, set: { if !$0 { interview.error = nil } })) {
            Button("好") { interview.error = nil }
        } message: { Text(interview.error ?? "") }
        .onAppear {
            // Avoid blocking the main thread on every tab switch; data is already loaded at launch
            // and stays in sync on every edit/import (users can click the toolbar refresh button anytime).
            if interview.questions.isEmpty && interview.root != nil {
                interview.perform { try interview.reload() }
            }
        }
    }
}

private enum LibraryScope: Hashable {
    case all
    case memorization
    case personalInterviews
    case resumes
    case algorithms
    case hot100
    case group(String)
}

struct InterviewBankView: View {
    @ObservedObject var store: InterviewStore
    var isVisible: Bool = true
    var openSettings: (() -> Void)? = nil
    @State private var search = ""
    @State private var scope: LibraryScope = .all
    @State private var memorizationOnly = false
    @State private var memorizationSection = "全部"
    @State private var selected: String?
    @State private var selectedPersonalInterviewID: String?
    @State private var showPersonalImport = false
    @State private var selectedResumeID: String?
    @State private var collapsedGroups = Set<String>()
    @State private var guide = false
    @State private var agentWorkspace = false
    @State private var editing = false
    @State private var managingTopics = false
    @State private var showCodeTopPicker = false
    @State private var focusDetail = false
    @State private var categoryWidth: CGFloat? = nil
    @State private var listWidth: CGFloat? = nil
    @State private var categoryCollapsed = false
    @State private var listCollapsed = false
    @State private var detailCollapsed = false
    @State private var creatingQuestion = false
    @State private var editor: InterviewQuestion?
    @State private var deleting: InterviewQuestion?
    @State private var openTabs: [InterviewDetailTab] = []
    @State private var activeTab: InterviewDetailTab?
    @State private var docScrollPositions: [String: Double] = [:]
    @State private var lastReplacedTab: (index: Int, oldTab: InterviewDetailTab, newTab: InterviewDetailTab, at: Date)?

    private var baseQuestions: [InterviewQuestion] {
        memorizationOnly ? store.memorizationBank : store.questions
    }
    private func group(_ q: InterviewQuestion) -> InterviewBankGroup {
        InterviewBankCatalog.group(q, projects: store.projects, experiences: store.experiences, catalog: store.topicCatalog)
    }
    private var allGroups: [InterviewBankGroup] {
        memorizationOnly ? store.cachedMemorizationGroups : store.cachedBankGroups
    }
    private var experienceGroups: [InterviewBankGroup] { allGroups.filter { $0.section == "实习/正职" } }
    private var projectGroups: [InterviewBankGroup] { allGroups.filter { $0.section == "项目" } }
    private var knowledgeGroups: [InterviewBankGroup] { allGroups.filter { $0.section == "八股" } }
    private var codetopQuestions: [InterviewQuestion] {
        if store.selectedCodeTopCompany != nil {
            let ranks = store.codetopCompanyRankByID
            let limit = store.codetopCompanyTopN
            return baseQuestions
                .filter { q in
                    guard q.isAlgorithm, let info = ranks[q.id] else { return false }
                    return limit == 0 || info.rank <= limit
                }
                .sorted { a, b in
                    let la = ranks[a.id]?.rank ?? Int.max
                    let lb = ranks[b.id]?.rank ?? Int.max
                    return la == lb ? a.id.localizedStandardCompare(b.id) == .orderedAscending : la < lb
                }
        }
        return baseQuestions.filter { $0.isAlgorithm && ($0.codetopRank != nil || $0.hot100Rank == nil) }
    }
    private var hot100Questions: [InterviewQuestion] {
        baseQuestions.filter { $0.isAlgorithm && $0.hot100Rank != nil }
    }
    private var hot100Sections: [(group: String, items: [InterviewQuestion])] {
        let sorted = rows.sorted {
            let l = $0.hot100Rank ?? Int.max, r = $1.hot100Rank ?? Int.max
            return l == r ? $0.id.localizedStandardCompare($1.id) == .orderedAscending : l < r
        }
        var order: [String] = []
        var grouped: [String: [InterviewQuestion]] = [:]
        for q in sorted {
            let name = q.hot100Group.isEmpty ? (q.topic.isEmpty ? "其他" : q.topic) : q.hot100Group
            if grouped[name] == nil { order.append(name) }
            grouped[name, default: []].append(q)
        }
        return order.map { ($0, grouped[$0] ?? []) }
    }
    private var groupCounts: [String: Int] {
        memorizationOnly ? store.cachedMemorizationGroupCounts : store.cachedGroupCounts
    }

    private var activeGroup: InterviewBankGroup? {
        if case .group(let id) = scope { return allGroups.first { $0.id == id } }
        return nil
    }

    private var scopedPool: [InterviewQuestion] {
        switch scope {
        case .all:
            return store.questions
        case .memorization:
            return store.memorizationBank.filter { memorizationSection == "全部" || $0.section == memorizationSection }
        case .personalInterviews, .resumes:
            return []
        case .algorithms:
            return codetopQuestions
        case .hot100:
            return hot100Questions
        case .group(let id):
            return baseQuestions.filter { group($0).id == id }
        }
    }

    private func matchesSearch(_ q: InterviewQuestion) -> Bool {
        guard !search.isEmpty else { return true }
        let fields = [q.displayID, q.title, q.topic, q.algorithmSet, q.codetopLabel, q.hot100Label, q.hot100Group, q.leetcodeID, q.difficulty, q.answer, q.memorizationAnswer]
            + q.solutions.flatMap { [$0.name, $0.note] }
            + q.raw.strings("aliases")
            + q.followups.flatMap { [$0.question, $0.answer] }
        return fields.joined(separator: " ").localizedCaseInsensitiveContains(search)
    }

    private var rows: [InterviewQuestion] {
        scopedPool.filter(matchesSearch)
    }

    private var globalSearchMatchCount: Int {
        guard !search.isEmpty, scope != .all, scope != .personalInterviews, scope != .resumes else { return 0 }
        return store.questions.filter(matchesSearch).count
    }

    private var groupPositions: [String: (index: Int, total: Int)] {
        if !memorizationOnly {
            if case .all = scope { return store.cachedGroupPositions }
            if case .group = scope { return store.cachedGroupPositions }
        }
        var result: [String: (index: Int, total: Int)] = [:]
        for items in Dictionary(grouping: scopedPool, by: group).values {
            let ranked = InterviewBankCatalog.ranked(items)
            for (offset, q) in ranked.enumerated() {
                result[q.id] = (offset + 1, ranked.count)
            }
        }
        return result
    }

    private var scopeTitle: String {
        switch scope {
        case .all: "全部题目"
        case .memorization: "背诵题库"
        case .personalInterviews: "个人面经"
        case .resumes: "个人简历"
        case .algorithms:
            if let company = store.selectedCodeTopCompany {
                memorizationOnly ? "背诵 · \(company.name)" : "CodeTop · \(company.name)"
            } else {
                memorizationOnly ? "背诵 · CodeTop" : "CodeTop 算法"
            }
        case .hot100: memorizationOnly ? "背诵 · Hot 100" : "LeetCode Hot 100"
        case .group(let id):
            (memorizationOnly ? "背诵 · " : "") + (allGroups.first(where: { $0.id == id })?.title ?? "题库")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeader
            Rectangle().fill(DQStyle.line).frame(height: 1).padding(.horizontal, 22)
            statusBanner
            if store.questions.isEmpty && scope != .algorithms && scope != .hot100 && scope != .personalInterviews && scope != .resumes {
                VStack(spacing: 16) {
                    InterviewEmptyState(icon: "books.vertical", title: "从你的第一篇面经开始", detail: "导入面经，或从左侧引入 CodeTop / Hot 100 算法题。")
                    HStack(spacing: 10) {
                        Button("导入第一场面经") { guide = true }.buttonStyle(DQButtonStyle(prominent: true))
                        Button("引入 CodeTop") { scope = .algorithms }.buttonStyle(DQButtonStyle())
                        Button("引入 Hot 100") { scope = .hot100 }.buttonStyle(DQButtonStyle())
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Group {
                    if scope == .personalInterviews {
                        let lookup = Dictionary(uniqueKeysWithValues: store.questions.map { ($0.id, $0) })
                        if focusDetail {
                            PersonalInterviewDetailColumn(
                                store: store,
                                interview: store.personalInterviews.first { $0.id == selectedPersonalInterviewID } ?? store.personalInterviews.first,
                                questionsByID: lookup,
                                onJumpToQuestion: { qid in
                                    scope = .all
                                    openInNewTab(.question(qid))
                                },
                                onDeleted: {
                                    selectedPersonalInterviewID = store.personalInterviews.first?.id
                                }
                            )
                        } else {
                            ThreePaneSplitView(
                                leftWidth: $categoryWidth,
                                middleWidth: $listWidth,
                                leftCollapsed: $categoryCollapsed,
                                middleCollapsed: $listCollapsed,
                                rightCollapsed: $detailCollapsed,
                                leftTitle: "分类",
                                middleTitle: "面经",
                                rightTitle: "详情"
                            ) {
                                categoryNavigator
                            } middle: {
                                PersonalInterviewListColumn(
                                    interviews: store.personalInterviews,
                                    questionsByID: lookup,
                                    selectedID: $selectedPersonalInterviewID,
                                    search: $search,
                                    openImport: { showPersonalImport = true },
                                    onCollapse: canCollapseMiddle ? { listCollapsed = true } : nil
                                )
                            } right: {
                                PersonalInterviewDetailColumn(
                                    store: store,
                                    interview: store.personalInterviews.first { $0.id == selectedPersonalInterviewID } ?? store.personalInterviews.first,
                                    questionsByID: lookup,
                                    onJumpToQuestion: { qid in
                                        scope = .all
                                        openInNewTab(.question(qid))
                                    },
                                    onDeleted: {
                                        selectedPersonalInterviewID = store.personalInterviews.first?.id
                                    },
                                    onCollapse: canCollapseDetail ? { detailCollapsed = true } : nil
                                )
                            }
                        }
                    } else if scope == .resumes {
                        let currentResume = store.resumes.first { $0.id == selectedResumeID } ?? store.resumes.first
                        ThreePaneSplitView(
                            leftWidth: $categoryWidth,
                            middleWidth: $listWidth,
                            leftCollapsed: $categoryCollapsed,
                            middleCollapsed: $listCollapsed,
                            rightCollapsed: $detailCollapsed,
                            fullRight: focusDetail,
                            leftTitle: "分类",
                            middleTitle: "简历",
                            rightTitle: "预览"
                        ) {
                            categoryNavigator
                        } middle: {
                            InterviewResumeListColumn(
                                store: store,
                                selectedID: $selectedResumeID,
                                onCollapse: canCollapseMiddle ? { listCollapsed = true } : nil
                            )
                        } right: {
                            InterviewResumeDetailColumn(
                                store: store,
                                resume: currentResume,
                                focusDetail: $focusDetail,
                                onCollapse: canCollapseDetail ? { detailCollapsed = true } : nil
                            )
                        }
                    } else {
                        ThreePaneSplitView(
                            leftWidth: $categoryWidth,
                            middleWidth: $listWidth,
                            leftCollapsed: $categoryCollapsed,
                            middleCollapsed: $listCollapsed,
                            rightCollapsed: $detailCollapsed,
                            fullRight: focusDetail,
                            leftTitle: "分类",
                            middleTitle: "题目",
                            rightTitle: "详情"
                        ) {
                            categoryNavigator
                        } middle: {
                            questionColumn
                        } right: {
                            detailColumn
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            FocusModeKeyMonitor(
                enabled: isVisible && focusDetail && scope != .personalInterviews && scope != .resumes && isActiveTabQuestion,
                onMove: moveQuestionInFocusMode
            )
            .frame(width: 0, height: 0)
        )
        .sheet(isPresented: $guide) {
            InterviewImportGuide(store: store, openPersonalImport: { showPersonalImport = true })
        }
        .sheet(isPresented: $showPersonalImport) {
            PersonalInterviewImportSheet(store: store) { created in
                scope = .personalInterviews
                selectedPersonalInterviewID = created.id
            }
        }
        .sheet(isPresented: $agentWorkspace) { InterviewAgentWorkspaceSheet(store: store) }
        .sheet(isPresented: $managingTopics) { InterviewTopicManager(store: store) }
        .sheet(isPresented: $creatingQuestion) {
            let defaults = newQuestionDefaults
            InterviewQuestionEditor(
                store: store,
                initialSection: defaults.section,
                initialProject: defaults.project,
                initialExperience: defaults.experience,
                initialFamily: defaults.family,
                initialTopic: defaults.topic,
                initialAddToMemorization: memorizationOnly,
                onCreated: { newID in
                    if scope == .personalInterviews || scope == .resumes { scope = .all }
                    openInNewTab(.question(newID))
                },
                onOpenExisting: { existingID in
                    if scope == .personalInterviews || scope == .resumes { scope = .all }
                    openInNewTab(.question(existingID))
                }
            )
        }
        .sheet(item: $editor) { question in InterviewQuestionEditor(store: store, question: question) }
        .confirmationDialog("删除这道题？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            if let q = deleting { Button("删除题目", role: .destructive) { store.perform { try store.deleteQuestion(q) }; deleting = nil } }
        } message: { Text("删除前会备份题库，同时从背诵库和同步目录移除。正在面试中使用的题目不能删除，历史快照仍保留。") }
        .onChange(of: store.questions.map { $0.id + $0.topic + $0.project + $0.section }) { _, _ in
            if case .group(let id) = scope, !allGroups.contains(where: { $0.id == id }) {
                memorizationOnly = false
                scope = .all
            }
            pruneInvalidTabs()
        }
        .onChange(of: search) { _, _ in collapsedGroups.removeAll() }
    }

    private var canCollapseCategory: Bool { !(listCollapsed && detailCollapsed) }
    private var canCollapseMiddle: Bool { !(categoryCollapsed && detailCollapsed) }
    private var canCollapseDetail: Bool { !(categoryCollapsed && listCollapsed) }

    private var topHeader: some View {
        let countBlue = DQStyle.accent
        let countFrame = RoundedRectangle(cornerRadius: 6)
        let titleGroup = HStack(spacing: 8) {
            Text("知识库").font(.system(size: 16, weight: .semibold)).fixedSize()
            HStack(spacing: 5) {
                Text("已导入")
                Text("\(store.sourceCount)")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(countBlue)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(DQStyle.soft, in: countFrame)
                    .overlay { countFrame.strokeBorder(countBlue.opacity(0.6), lineWidth: 1) }
                Text("场面经")
            }
            .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            .fixedSize()
            .help("按题库中的唯一面经来源统计，同一场重复导入不重复计数。")
        }
        let searchBox = HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            TextField("搜索题号、题干、别名或解法", text: $search)
                .textFieldStyle(.plain).font(.system(size: 12.5))
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)) }
                    .buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                    .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .dqCard(radius: 8)
        let utilityButtons = HStack(spacing: 6) {
            QuickNoteEntryButton()
            Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .help("刷新资料库").buttonStyle(DQIconButtonStyle())
            if let openSettings {
                Button(action: openSettings) { Image(systemName: "slider.horizontal.3") }
                    .help("资料与同步设置").buttonStyle(DQIconButtonStyle())
            }
        }
        let primaryActions = HStack(spacing: 8) {
            Button { creatingQuestion = true } label: {
                Label("新建题目", systemImage: "plus")
            }
            .buttonStyle(DQButtonStyle())
            .fixedSize()
            .disabled(store.syncing || store.busy)
            Button { editing.toggle() } label: {
                Label(editing ? "完成编辑" : "编辑题库", systemImage: editing ? "checkmark" : "pencil")
            }
            .buttonStyle(DQButtonStyle(prominent: editing))
            .fixedSize()
            .disabled(store.syncing)
            Button { agentWorkspace = true } label: {
                Label("Agent 优化", systemImage: "sparkles")
            }
            .buttonStyle(DQButtonStyle())
            .fixedSize()
            .help("用外部 Agent 批量优化答案、给八股补充项目实战联动、建库或查看软件个性化拓展提示")
            InterviewImportActions(store: store) { guide = true }
        }
        let actionsGroup = HStack(spacing: 8) {
            primaryActions
            utilityButtons
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                titleGroup
                searchBox.frame(minWidth: 140, maxWidth: 320)
                Spacer(minLength: 4)
                actionsGroup
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    titleGroup
                    Spacer(minLength: 4)
                    actionsGroup
                }
                searchBox.frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    titleGroup
                    Spacer(minLength: 4)
                    utilityButtons
                }
                searchBox.frame(maxWidth: .infinity)
                ScrollView(.horizontal, showsIndicators: false) {
                    primaryActions
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 12)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if editing || store.syncing || store.syncError != nil {
            VStack(spacing: 6) {
                if editing {
                    HStack(spacing: 10) {
                        Text("编辑模式").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.accent)
                        Spacer()
                        if !store.groupOrder.isEmpty {
                            Button("恢复默认分类顺序") {
                                store.perform { try store.resetGroupOrder() }
                            }.font(.system(size: 11.5)).disabled(store.syncing || store.busy)
                        }
                        if let g = activeGroup, store.questionOrder[g.id] != nil {
                            Button("恢复本类默认题序") {
                                store.perform { try store.resetQuestionOrder(in: g) }
                            }.font(.system(size: 11.5)).disabled(store.syncing || store.busy)
                        }
                        Button("管理八股分类…") { managingTopics = true }.font(.system(size: 11.5)).disabled(store.syncing || store.busy)
                    }
                }
                if store.syncing {
                    HStack { ProgressView().controlSize(.small); Text("正在同步题库…").font(.system(size: 11)).foregroundStyle(DQStyle.secondary); Spacer() }
                } else if let error = store.syncError {
                    HStack {
                        Text("修改已保存在本地，文档更新未完成：" + error).font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(2)
                        Spacer()
                        Button("重试更新") { if store.outputFolder != nil { Task { await store.synchronize() } } else { store.perform { try store.exportBank() } } }.font(.system(size: 11))
                    }
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 8)
            .background(DQStyle.surface.opacity(0.6))
            .overlay(alignment: .bottom) { Rectangle().fill(DQStyle.line).frame(height: 1) }
        }
    }

    private var categoryNavigator: some View {
        let rowInsets = EdgeInsets(top: 1, leading: 2, bottom: 1, trailing: 2)
        let canReorderExperiences = editing && experienceGroups.count > 1
        let canReorderProjects = editing && projectGroups.count > 1
        let canReorderKnowledge = editing && knowledgeGroups.count > 1
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("分类").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                Spacer(minLength: 4)
                if canCollapseCategory {
                    Button { categoryCollapsed = true } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("收起分类栏")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            Rectangle().fill(DQStyle.line).frame(height: 1)
            List {
            Section {
                navRow(title: "全部题目", icon: "books.vertical", count: store.questions.count, target: .all)
                    .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                navRow(title: "背诵题库", icon: memorizationOnly ? "bookmark.fill" : "bookmark", count: store.memorizationBank.count, target: .memorization, activeTint: memorizationOnly)
                    .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                navRow(title: "个人面经", icon: "person.text.rectangle", count: store.personalInterviews.count, target: .personalInterviews)
                    .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                navRow(title: "个人简历", icon: "doc.text", count: store.resumes.count, target: .resumes)
                    .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
            }

            if !experienceGroups.isEmpty {
                Section {
                    ForEach(Array(experienceGroups.enumerated()), id: \.element.id) { idx, g in
                        HStack(spacing: 2) {
                            navRow(title: g.title, icon: "briefcase", count: groupCounts[g.id] ?? 0, target: .group(g.id), groupForMenu: g)
                            if canReorderExperiences {
                                groupReorderControls(g, index: idx, in: experienceGroups)
                            }
                        }
                        .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                    .onMove(perform: canReorderExperiences ? { source, dest in
                        guard !store.syncing, !store.busy else { return }
                        let original = experienceGroups.map(\.id)
                        var ids = original
                        ids.move(fromOffsets: source, toOffset: dest)
                        guard ids != original else { return }
                        store.perform { try store.saveGroupOrder(ids) }
                    } : nil)
                } header: {
                    navSectionHeader(memorizationOnly ? "背诵 · 实习/正职" : "实习/正职", count: experienceGroups.count)
                        .padding(.top, 8)
                }
            }

            if !store.experienceDocs.documents.isEmpty {
                Section {
                    ForEach(store.experienceDocs.documents) { doc in
                        experienceDocNavRow(doc)
                            .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                } header: {
                    navSectionHeader("实习/正职文档", count: store.experienceDocs.documents.count)
                        .padding(.top, 8)
                }
            }

            if !projectGroups.isEmpty {
                Section {
                    ForEach(Array(projectGroups.enumerated()), id: \.element.id) { idx, g in
                        HStack(spacing: 2) {
                            navRow(title: g.title, icon: "cube", count: groupCounts[g.id] ?? 0, target: .group(g.id), groupForMenu: g)
                            if canReorderProjects {
                                groupReorderControls(g, index: idx, in: projectGroups)
                            }
                        }
                        .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                    .onMove(perform: canReorderProjects ? { source, dest in
                        guard !store.syncing, !store.busy else { return }
                        let original = projectGroups.map(\.id)
                        var ids = original
                        ids.move(fromOffsets: source, toOffset: dest)
                        guard ids != original else { return }
                        store.perform { try store.saveGroupOrder(ids) }
                    } : nil)
                } header: {
                    navSectionHeader(memorizationOnly ? "背诵 · 项目" : "项目", count: projectGroups.count)
                        .padding(.top, 8)
                }
            }

            if !store.projectDocs.documents.isEmpty {
                Section {
                    ForEach(store.projectDocs.documents) { doc in
                        projectDocNavRow(doc)
                            .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                } header: {
                    navSectionHeader("项目文档", count: store.projectDocs.documents.count)
                        .padding(.top, 8)
                }
            }

            if !knowledgeGroups.isEmpty {
                Section {
                    ForEach(Array(knowledgeGroups.enumerated()), id: \.element.id) { idx, g in
                        HStack(spacing: 2) {
                            navRow(title: g.title, icon: "folder", count: groupCounts[g.id] ?? 0, target: .group(g.id), groupForMenu: g)
                            if canReorderKnowledge {
                                groupReorderControls(g, index: idx, in: knowledgeGroups)
                            }
                        }
                        .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                    .onMove(perform: canReorderKnowledge ? { source, dest in
                        guard !store.syncing, !store.busy else { return }
                        let original = knowledgeGroups.map(\.id)
                        var ids = original
                        ids.move(fromOffsets: source, toOffset: dest)
                        guard ids != original else { return }
                        store.perform { try store.saveGroupOrder(ids) }
                    } : nil)
                } header: {
                    HStack {
                        navSectionHeader(memorizationOnly ? "背诵 · 八股" : "八股", count: knowledgeGroups.count)
                        Spacer()
                        if editing {
                            Button("管理") { managingTopics = true }
                                .buttonStyle(.plain).font(.system(size: 10.5)).foregroundStyle(DQStyle.accent)
                                .padding(.trailing, 8)
                        }
                    }
                    .padding(.top, 8)
                }
            }

            if !memorizationOnly || !codetopQuestions.isEmpty || !hot100Questions.isEmpty || store.selectedCodeTopCompany != nil {
                Section {
                    if !memorizationOnly || !codetopQuestions.isEmpty || store.selectedCodeTopCompany != nil {
                        let allCodeTopIDs = Set(codetopQuestions.map(\.id))
                        let navTitle: String = if let company = store.selectedCodeTopCompany {
                            store.codetopCompanyTopN > 0 ? "CodeTop · \(company.name) 前\(store.codetopCompanyTopN)" : "CodeTop · \(company.name)"
                        } else {
                            store.codetopTopN > 0 ? "CodeTop 前 \(store.codetopTopN) 名" : "CodeTop 算法"
                        }
                        navRow(
                            title: navTitle,
                            icon: "list.number",
                            count: codetopQuestions.count,
                            target: .algorithms,
                            bookmarkIDsForMenu: allCodeTopIDs.isEmpty ? nil : allCodeTopIDs
                        )
                        .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                    if !memorizationOnly || !hot100Questions.isEmpty {
                        let allHot100IDs = Set(store.questions.filter { $0.isAlgorithm && $0.hot100Rank != nil }.map(\.id))
                        navRow(
                            title: "LeetCode Hot 100",
                            icon: "flame",
                            count: hot100Questions.count,
                            target: .hot100,
                            bookmarkIDsForMenu: allHot100IDs.isEmpty ? nil : allHot100IDs
                        )
                        .listRowInsets(rowInsets).listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                } header: {
                    navSectionHeader(memorizationOnly ? "背诵 · 算法" : "算法", count: nil)
                        .padding(.top, 8)
                }
            }
        }
            .id("nav-\(editing)")
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 10)
            .transaction { $0.animation = nil }
        }
        .padding(.vertical, 6)
        .background(DQStyle.surface.opacity(0.45))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func navSectionHeader(_ title: String, count: Int?) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
            if let count {
                Text("\(count)").font(.system(size: 10)).foregroundStyle(DQStyle.secondary.opacity(0.75)).monospacedDigit()
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 3)
    }

    private func navRow(title: String, icon: String, count: Int, target: LibraryScope, groupForMenu: InterviewBankGroup? = nil, bookmarkIDsForMenu: Set<String>? = nil, activeTint: Bool = false) -> some View {
        let isSelected = scope == target
        return Button {
            switch target {
            case .all:
                memorizationOnly = false
            case .memorization:
                memorizationOnly = true
            case .personalInterviews, .resumes:
                memorizationOnly = false
            case .algorithms, .hot100, .group:
                break
            }
            scope = target
            selected = nil
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle((isSelected || activeTint) ? DQStyle.accent : DQStyle.secondary)
                    .frame(width: 15)
                Text(title)
                    .font(.system(size: 12.5, weight: (isSelected || activeTint) ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                Text("\(count)")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.ink)
            .background(RoundedRectangle(cornerRadius: 7).fill(isSelected ? DQStyle.soft : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let g = groupForMenu {
                Button("将本类全部加入背诵题库") {
                    store.perform { try store.setMemorizationBank(Set(store.bankQuestions(in: g).map(\.id)), included: true) }
                }
                Button("移出本类所有背诵题目") {
                    store.perform { try store.setMemorizationBank(Set(store.bankQuestions(in: g).map(\.id)), included: false) }
                }
            } else if let ids = bookmarkIDsForMenu, !ids.isEmpty {
                Button("将本类全部加入背诵题库") {
                    store.perform { try store.setMemorizationBank(ids, included: true) }
                }
                Button("移出本类所有背诵题目") {
                    store.perform { try store.setMemorizationBank(ids, included: false) }
                }
            }
        }
    }

    private var questionColumn: some View {
        VStack(spacing: 0) {
            listHeader
            Rectangle().fill(DQStyle.line).frame(height: 1)
            if scope == .algorithms && !memorizationOnly && codetopQuestions.isEmpty {
                if let company = store.selectedCodeTopCompany {
                    VStack(spacing: 14) {
                        if store.updatingCodeTop {
                            ProgressView()
                            Text("正在从 CodeTop 拉取 \(company.name) 排名…")
                                .font(.system(size: 12))
                                .foregroundStyle(DQStyle.secondary)
                        } else {
                            InterviewEmptyState(
                                icon: "building.2",
                                title: "引入 \(company.name) 常考算法题",
                                detail: "按 \(company.name) 考察频次引入，已有解题笔记与收藏自动复用。"
                            )
                            DQFlowLayout(spacing: 6, lineSpacing: 6) {
                                ForEach([50, 100, 200], id: \.self) { n in
                                    Button("前 \(n) 名") {
                                        Task {
                                            do { try await store.setCodeTopCompanyTopN(n, for: company) }
                                            catch { store.error = error.localizedDescription }
                                        }
                                    }
                                    .buttonStyle(DQButtonStyle(prominent: n == 100))
                                    .disabled(store.syncing || store.busy || store.updatingCodeTop)
                                }
                                Button("自定义…") { showCodeTopPicker = true }
                                    .buttonStyle(DQButtonStyle())
                                    .disabled(store.syncing || store.busy || store.updatingCodeTop)
                            }
                        }
                    }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 14) {
                        InterviewEmptyState(icon: "list.number", title: "引入 CodeTop 算法题", detail: "按出现频次引入企业常考算法题。")
                        DQFlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach([50, 100, 200], id: \.self) { n in
                                Button("前 \(n) 名") { store.perform { try store.setCodeTopTopN(n) } }
                                    .buttonStyle(DQButtonStyle(prominent: n == 100))
                                    .disabled(store.syncing || store.busy)
                            }
                            Button("自定义…") { showCodeTopPicker = true }
                                .buttonStyle(DQButtonStyle())
                                .disabled(store.syncing || store.busy)
                        }
                    }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if scope == .hot100 && !memorizationOnly && hot100Questions.isEmpty {
                VStack(spacing: 14) {
                    InterviewEmptyState(icon: "flame", title: "LeetCode Hot 100", detail: "力扣热题 100，按 17 个专题分组。")
                    Button("一键引入 Hot 100") { store.perform { try store.setHot100Enabled(true) } }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .disabled(store.syncing || store.busy || store.updatingHot100)
                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if scope == .memorization && store.memorizationBank.isEmpty {
                InterviewEmptyState(icon: "bookmark", title: "背诵题库还是空的", detail: "在题目详情加入，或右键左侧分类整类加入。")
            } else if rows.isEmpty {
                VStack(spacing: 12) {
                    InterviewEmptyState(icon: "magnifyingglass", title: "没有找到匹配题目", detail: "")
                    if globalSearchMatchCount > 0 {
                        Button("在全部题库中查看（\(globalSearchMatchCount) 题）") {
                            memorizationOnly = false
                            scope = .all
                        }
                            .buttonStyle(DQButtonStyle())
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                questionList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var listHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(scopeTitle).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                        Text("\(rows.count) 题").font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit().lineLimit(1).fixedSize()
                    }
                    if scope == .algorithms {
                        if store.updatingCodeTop {
                            Text("正在从 CodeTop 拉取排名…")
                                .font(.system(size: 10))
                                .foregroundStyle(DQStyle.accent)
                                .lineLimit(1)
                        } else if !store.activeCodeTopUpdatedAt.isEmpty {
                            Text("更新于 \(store.activeCodeTopUpdatedAt)")
                                .font(.system(size: 10))
                                .foregroundStyle(DQStyle.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    } else if scope == .hot100, !store.hot100UpdatedAt.isEmpty {
                        Text("更新于 \(store.hot100UpdatedAt)")
                            .font(.system(size: 10))
                            .foregroundStyle(DQStyle.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if canCollapseMiddle {
                    Button { listCollapsed = true } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("收起题目列表")
                }
            }
            if scope == .algorithms {
                DQFlowLayout(spacing: 6, lineSpacing: 6) {
                    Menu {
                        Button {
                            Task { await store.selectCodeTopCompany(nil) }
                        } label: {
                            if store.selectedCodeTopCompany == nil {
                                Label("全部企业", systemImage: "checkmark")
                            } else {
                                Text("全部企业")
                            }
                        }
                        Divider()
                        ForEach(store.codetopCompanies) { company in
                            Button {
                                Task { await store.selectCodeTopCompany(company) }
                            } label: {
                                if store.selectedCodeTopCompany?.id == company.id {
                                    Label(company.name, systemImage: "checkmark")
                                } else {
                                    Text(company.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if store.updatingCodeTop {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "building.2").font(.system(size: 10.5))
                            }
                            Text(store.selectedCodeTopCompany?.name ?? "全部企业")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(store.selectedCodeTopCompany != nil ? DQStyle.accent : DQStyle.ink)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(
                            store.selectedCodeTopCompany != nil ? DQStyle.soft : DQStyle.surface,
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(store.selectedCodeTopCompany != nil ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1)
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(store.syncing || store.busy || store.updatingCodeTop)
                    .help("按公司切换 CodeTop 高频题排名")

                    let activeTopN = store.selectedCodeTopCompany == nil ? store.codetopTopN : store.codetopCompanyTopN
                    Button {
                        showCodeTopPicker = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 10.5))
                            Text(activeTopN > 0 ? "前 \(activeTopN) 名" : "引入…")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                        .fixedSize()
                    }
                    .buttonStyle(DQButtonStyle(prominent: store.selectedCodeTopCompany == nil ? store.codetopTopN == 0 : codetopQuestions.isEmpty))
                    .disabled(store.syncing || store.busy || store.updatingCodeTop)
                    .popover(isPresented: $showCodeTopPicker, arrowEdge: .bottom) {
                        InterviewCodeTopPickerView(store: store, company: store.selectedCodeTopCompany)
                    }

                    if !codetopQuestions.isEmpty {
                        let ids = Set(codetopQuestions.map(\.id))
                        let allBookmarked = ids.isSubset(of: store.memorizationBankIDs)
                        Button {
                            store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: allBookmarked ? "bookmark.slash" : "bookmark.fill").font(.system(size: 10.5))
                                Text(allBookmarked ? "移出背诵" : "全类背诵").font(.system(size: 11, weight: .medium))
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(store.syncing || store.busy)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if scope == .hot100 {
                HStack(spacing: 6) {
                    if !hot100Questions.isEmpty {
                        let ids = Set(hot100Questions.map(\.id))
                        let allBookmarked = ids.isSubset(of: store.memorizationBankIDs)
                        Button {
                            store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: allBookmarked ? "bookmark.slash" : "bookmark.fill").font(.system(size: 10.5))
                                Text(allBookmarked ? "移出背诵" : "全类背诵").font(.system(size: 11, weight: .medium))
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(store.syncing || store.busy)
                        Button {
                            Task { await store.refreshHot100FromLeetCode() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise").font(.system(size: 10.5))
                                Text(store.updatingHot100 ? "更新中…" : "更新").font(.system(size: 11, weight: .medium))
                            }
                            .lineLimit(1)
                            .fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(store.syncing || store.busy || store.updatingHot100)
                        Menu {
                            Button("在力扣官网查看 ↗") { NSWorkspace.shared.open(InterviewLibrary.hot100WebsiteURL) }
                            Divider()
                            Button("移除 Hot 100", role: .destructive) {
                                store.perform { try store.setHot100Enabled(false) }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(store.syncing || store.busy || store.updatingHot100)
                    } else if !memorizationOnly {
                        Button("引入 Hot 100") {
                            store.perform { try store.setHot100Enabled(true) }
                        }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .disabled(store.syncing || store.busy || store.updatingHot100)
                        Button("官网 ↗") { NSWorkspace.shared.open(InterviewLibrary.hot100WebsiteURL) }
                            .buttonStyle(DQButtonStyle())
                    }
                    Spacer(minLength: 0)
                }
            } else if let g = activeGroup {
                HStack(spacing: 6) {
                    if g.section == "实习/正职",
                       let exp = store.experiences.first(where: { $0.text("name") == g.title || $0.text("id") == g.title }),
                       let firstDoc = store.experienceDocs(for: exp.text("id")).first {
                        Button {
                            openInNewTab(.experienceDoc(firstDoc.id))
                        } label: {
                            Label("文档", systemImage: "doc.richtext")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1).fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                        .help("打开「\(firstDoc.title)」")
                    }
                    if g.section == "项目",
                       let project = store.projects.first(where: { $0.text("name") == g.title || $0.text("id") == g.title }),
                       let firstDoc = store.projectDocs(for: project.text("id")).first {
                        Button {
                            openInNewTab(.projectDoc(firstDoc.id))
                        } label: {
                            Label("文档", systemImage: "doc.richtext")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1).fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                        .help("打开「\(firstDoc.title)」")
                    }
                    let ids = Set(store.bankQuestions(in: g).map(\.id))
                    let allBookmarked = !ids.isEmpty && ids.isSubset(of: store.memorizationBankIDs)
                    Button {
                        store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
                    } label: {
                        Label(allBookmarked ? "移出背诵" : "全类背诵", systemImage: allBookmarked ? "bookmark.slash" : "bookmark.fill")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1).fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .disabled(store.syncing)
                    Spacer(minLength: 0)
                }
            }
            if scope == .memorization && !store.memorizationBank.isEmpty {
                HStack(spacing: 4) {
                    ForEach(["全部"] + InterviewBankCatalog.sections, id: \.self) { sec in
                        Button { memorizationSection = sec; selected = nil } label: {
                            Text(sec)
                                .font(.system(size: 11, weight: memorizationSection == sec ? .semibold : .regular))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(memorizationSection == sec ? DQStyle.accent : DQStyle.secondary)
                                .background(Capsule().fill(memorizationSection == sec ? DQStyle.soft : DQStyle.track))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private var questionList: some View {
        let isSingleScope: Bool = switch scope {
        case .algorithms, .group: true
        case .all, .memorization, .hot100, .personalInterviews, .resumes: false
        }
        let rankedLookup = memorizationOnly ? store.cachedMemorizationRankedByGroup : store.cachedRankedByGroup
        let listKey = "\(scope)-\(memorizationOnly)-\(memorizationSection)-\(search.isEmpty)-\(editing)-\(store.selectedCodeTopCompany?.id ?? 0)-\(store.codetopCompanyTopN)"
        let singleGroup: InterviewBankGroup? = switch scope {
        case .group(let gid): allGroups.first(where: { $0.id == gid })
        case .algorithms: allGroups.first(where: { $0.section == "算法" })
        default: nil
        }
        let isCompanyAlgorithmScope = scope == .algorithms && store.selectedCodeTopCompany != nil
        return List(selection: Binding(get: { selected }, set: selectQuestionFromList)) {
            if scope == .hot100 {
                ForEach(hot100Sections, id: \.group) { sec in
                    let key = "hot100:\(sec.group)"
                    let collapsed = collapsedGroups.contains(key)
                    Section {
                        if !collapsed {
                            ForEach(sec.items) { q in
                                questionRow(q, position: q.hot100Rank)
                            }
                        }
                    } header: {
                        hot100GroupHeader(sec.group, items: sec.items, collapsed: collapsed, key: key)
                    }
                }
            } else if isSingleScope {
                let ranked: [InterviewQuestion] = if isCompanyAlgorithmScope {
                    rows
                } else if search.isEmpty, case .group(let gid) = scope {
                    rankedLookup[gid] ?? []
                } else {
                    InterviewBankCatalog.ranked(rows, customOrder: singleGroup.flatMap { store.questionOrder[$0.id] } ?? [])
                }
                let orderedIDs = ranked.map(\.id)
                let canReorder = editing && !isCompanyAlgorithmScope && search.isEmpty && singleGroup != nil && ranked.count > 1
                ForEach(Array(ranked.enumerated()), id: \.element.id) { offset, q in
                    let rowPosition = isCompanyAlgorithmScope
                        ? (store.codetopCompanyRankByID[q.id]?.rank ?? (offset + 1))
                        : (offset + 1)
                    questionRow(
                        q,
                        position: rowPosition,
                        reorderContext: canReorder ? (singleGroup!, offset, orderedIDs) : nil
                    )
                }
                .onMove(perform: canReorder ? { source, dest in
                    guard let g = singleGroup else { return }
                    var ids = orderedIDs
                    ids.move(fromOffsets: source, toOffset: dest)
                    guard ids != orderedIDs else { return }
                    store.perform { try store.saveQuestionOrder(ids, in: g) }
                } : nil)
            } else if search.isEmpty && (scope == .all || (scope == .memorization && memorizationSection == "全部")) {
                ForEach(allGroups) { g in
                    let ranked = rankedLookup[g.id] ?? []
                    let orderedIDs = ranked.map(\.id)
                    let canReorder = editing && ranked.count > 1
                    Section {
                        if !collapsedGroups.contains(g.id) {
                            ForEach(Array(ranked.enumerated()), id: \.element.id) { offset, q in
                                questionRow(
                                    q,
                                    position: offset + 1,
                                    reorderContext: canReorder ? (g, offset, orderedIDs) : nil
                                )
                            }
                            .onMove(perform: canReorder ? { source, dest in
                                var ids = orderedIDs
                                ids.move(fromOffsets: source, toOffset: dest)
                                guard ids != orderedIDs else { return }
                                store.perform { try store.saveQuestionOrder(ids, in: g) }
                            } : nil)
                        }
                    } header: {
                        groupHeader(g, count: ranked.count)
                    }
                }
            } else {
                let grouped = Dictionary(grouping: rows, by: group)
                let visibleGroups = InterviewBankCatalog.groups(rows, projects: store.projects, experiences: store.experiences, catalog: store.topicCatalog, groupOrder: store.groupOrder)
                ForEach(visibleGroups) { g in
                    Section {
                        if !collapsedGroups.contains(g.id) {
                            let ranked = InterviewBankCatalog.ranked(grouped[g] ?? [], customOrder: store.questionOrder[g.id] ?? [])
                            ForEach(Array(ranked.enumerated()), id: \.element.id) { offset, q in
                                questionRow(q, position: offset + 1)
                            }
                        }
                    } header: {
                        groupHeader(g, count: grouped[g]?.count ?? 0)
                    }
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, let q = store.questions.first(where: { $0.id == id }) {
                Button("在新标签页中打开") { openInNewTab(.question(q.id)) }
                Button(store.memorizationBankIDs.contains(q.id) ? "移出背诵题库" : "加入背诵题库") { toggle(q) }
                if editing {
                    Divider()
                    Button("编辑此题…") { editor = q }
                    Button("删除题目…", role: .destructive) { deleting = q }
                }
            }
        } primaryAction: { ids in
            if let id = ids.first {
                openQuestionInNewTab(id)
            }
        }
        .id(listKey)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DisableTableViewTypeSelect().frame(width: 0, height: 0))
        .transaction { $0.animation = nil }
    }

    private func questionRow(
        _ q: InterviewQuestion,
        position: Int?,
        reorderContext: (group: InterviewBankGroup, index: Int, orderedIDs: [String])? = nil
    ) -> some View {
        let isSelected = selected == q.id
        let algoRankLabel: String = if scope == .hot100 {
            q.hot100Label.isEmpty ? q.displayID : q.hot100Label
        } else if scope == .algorithms, let company = store.selectedCodeTopCompany, let info = store.codetopCompanyRankByID[q.id] {
            info.frequency.map { "\(company.name) #\(info.rank) · 考 \($0) 次" } ?? "\(company.name) #\(info.rank)"
        } else if !q.codetopLabel.isEmpty {
            q.codetopLabel
        } else if !q.hot100Label.isEmpty {
            q.hot100Label
        } else {
            q.displayID
        }
        let subtitle = q.isAlgorithm
            ? [algoRankLabel, q.leetcodeID.isEmpty ? "" : "LC \(q.leetcodeID)", q.difficulty, q.solutions.isEmpty ? "" : "\(q.solutions.count) 种解法"].filter { !$0.isEmpty }.joined(separator: " · ")
            : "\(q.displayID) · \(q.frequencyLabel)"
        return HStack(alignment: .top, spacing: 8) {
            if let position {
                Text("\(position)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : DQStyle.accent)
                    .frame(minWidth: 22, alignment: .trailing)
                    .padding(.top, 1)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(q.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                Text(subtitle).font(.system(size: 11))
                    .foregroundStyle(isSelected ? .white.opacity(0.82) : DQStyle.secondary)
            }
            Spacer(minLength: 0)
            if let ctx = reorderContext {
                HStack(spacing: 2) {
                    Button {
                        var ids = ctx.orderedIDs
                        ids.swapAt(ctx.index, ctx.index - 1)
                        store.perform { try store.saveQuestionOrder(ids, in: ctx.group) }
                    } label: {
                        Image(systemName: "chevron.up").font(.system(size: 9.5, weight: .semibold)).frame(width: 16, height: 18)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : DQStyle.secondary)
                    .disabled(ctx.index == 0 || store.syncing || store.busy)
                    .opacity(ctx.index == 0 ? 0.25 : 1)
                    .help("上移一题")

                    Button {
                        var ids = ctx.orderedIDs
                        ids.swapAt(ctx.index, ctx.index + 1)
                        store.perform { try store.saveQuestionOrder(ids, in: ctx.group) }
                    } label: {
                        Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold)).frame(width: 16, height: 18)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : DQStyle.secondary)
                    .disabled(ctx.index >= ctx.orderedIDs.count - 1 || store.syncing || store.busy)
                    .opacity(ctx.index >= ctx.orderedIDs.count - 1 ? 0.25 : 1)
                    .help("下移一题")
                }
            } else if store.memorizationBankIDs.contains(q.id) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : DQStyle.accent)
                    .help("已加入背诵题库")
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .tag(q.id)
    }

    private var detailColumn: some View {
        let positions = groupPositions
        let questionsByID = Dictionary(uniqueKeysWithValues: store.questions.map { ($0.id, $0) })
        let docsByID = Dictionary(uniqueKeysWithValues: store.projectDocs.documents.map { ($0.id, $0) })
        let expDocsByID = Dictionary(uniqueKeysWithValues: store.experienceDocs.documents.map { ($0.id, $0) })
        let currentTab: InterviewDetailTab? = activeTab ?? selected.map { .question($0) }

        var liveDocIDs = openTabs.compactMap { tab -> String? in
            if case .projectDoc(let id) = tab { return id }
            return nil
        }
        if case .projectDoc(let currentID) = currentTab, !liveDocIDs.contains(currentID) {
            liveDocIDs.append(currentID)
        }
        var liveExpDocIDs = openTabs.compactMap { tab -> String? in
            if case .experienceDoc(let id) = tab { return id }
            return nil
        }
        if case .experienceDoc(let currentID) = currentTab, !liveExpDocIDs.contains(currentID) {
            liveExpDocIDs.append(currentID)
        }

        return VStack(spacing: 0) {
            if !openTabs.isEmpty || (!focusDetail && canCollapseDetail) {
                HStack(spacing: 0) {
                    if !openTabs.isEmpty {
                        InterviewDetailTabBar(
                            tabs: openTabs,
                            activeTab: activeTab,
                            isVisible: isVisible,
                            questionsByID: questionsByID,
                            docsByID: docsByID,
                            experienceDocsByID: expDocsByID,
                            onSelect: selectTab,
                            onClose: closeTab,
                            onCloseOthers: closeOtherTabs,
                            onCloseRight: closeRightTabs,
                            onCloseAll: closeAllTabs,
                            onMove: { from, to in
                                openTabs.move(fromOffsets: IndexSet(integer: from), toOffset: to)
                            }
                        )
                    } else {
                        Spacer(minLength: 0)
                    }
                    if !focusDetail && canCollapseDetail {
                        Button { detailCollapsed = true } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .padding(.horizontal, 8)
                        .help("收起详情栏")
                    }
                }
                .frame(height: 36)
                .background(DQStyle.surface.opacity(0.55))
                .overlay(alignment: .bottom) { Rectangle().fill(DQStyle.line).frame(height: 1) }
            }
            ZStack {
                ForEach(liveDocIDs, id: \.self) { docID in
                    if let doc = docsByID[docID] {
                        let isCurrent = currentTab == .projectDoc(docID)
                        let docVisible = isVisible && isCurrent
                        InterviewProjectDocView(
                            doc: doc,
                            store: store,
                            focusDetail: $focusDetail,
                            initialScrollY: docScrollPositions[doc.id] ?? 0,
                            onScrollYChange: { docScrollPositions[doc.id] = $0 },
                            onOpenQuestionByDisplayID: openQuestionByDisplayID
                        )
                        .id("doc-\(doc.id)")
                        .opacity(isCurrent ? 1 : 0)
                        .allowsHitTesting(docVisible)
                        .accessibilityHidden(!docVisible)
                        .environment(\.isPaneVisible, docVisible)
                        .zIndex(isCurrent ? 1 : 0)
                    }
                }
                ForEach(liveExpDocIDs, id: \.self) { docID in
                    if let doc = expDocsByID[docID] {
                        let isCurrent = currentTab == .experienceDoc(docID)
                        let docVisible = isVisible && isCurrent
                        InterviewExperienceDocView(
                            doc: doc,
                            store: store,
                            focusDetail: $focusDetail,
                            initialScrollY: docScrollPositions["exp:" + doc.id] ?? 0,
                            onScrollYChange: { docScrollPositions["exp:" + doc.id] = $0 },
                            onOpenQuestionByDisplayID: openQuestionByDisplayID
                        )
                        .id("expdoc-\(doc.id)")
                        .opacity(isCurrent ? 1 : 0)
                        .allowsHitTesting(docVisible)
                        .accessibilityHidden(!docVisible)
                        .environment(\.isPaneVisible, docVisible)
                        .zIndex(isCurrent ? 1 : 0)
                    }
                }
                switch currentTab {
                case .projectDoc(let docID):
                    if docsByID[docID] == nil {
                        InterviewEmptyState(icon: "doc.questionmark", title: "文档不存在", detail: "")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(DQStyle.canvas)
                            .zIndex(2)
                    }
                case .experienceDoc(let docID):
                    if expDocsByID[docID] == nil {
                        InterviewEmptyState(icon: "doc.questionmark", title: "文档不存在", detail: "")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(DQStyle.canvas)
                            .zIndex(2)
                    }
                case .question(let qid):
                    Group {
                        if let q = questionsByID[qid] {
                            questionDetailBody(q, positions: positions)
                        } else {
                            InterviewEmptyState(icon: "text.book.closed", title: rows.isEmpty ? "没有找到题目" : "选择一道题", detail: "")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .background(DQStyle.canvas)
                    .zIndex(2)
                case nil:
                    InterviewEmptyState(icon: "text.book.closed", title: rows.isEmpty ? "没有找到题目" : "选择一道题或文档", detail: "")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .zIndex(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func questionDetailBody(_ q: InterviewQuestion, positions: [String: (index: Int, total: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { toggle(q) } label: {
                    Label(store.memorizationBankIDs.contains(q.id) ? "移出背诵" : "加入背诵",
                          systemImage: store.memorizationBankIDs.contains(q.id) ? "bookmark.fill" : "bookmark")
                        .lineLimit(1).fixedSize()
                }.buttonStyle(DQButtonStyle()).fixedSize().disabled(store.syncing)
                if q.isAlgorithm,
                   let url = URL(string: q.leetcodeURL),
                   let scheme = url.scheme?.lowercased(),
                   ["http", "https"].contains(scheme),
                   !q.leetcodeURL.isEmpty {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("力扣原题", systemImage: "arrow.up.right.square")
                            .lineLimit(1).fixedSize()
                    }.buttonStyle(DQButtonStyle()).fixedSize()
                }
                Spacer(minLength: 4)
                if editing {
                    Button("编辑此题") { editor = q }.buttonStyle(DQButtonStyle(prominent: true)).fixedSize().disabled(store.syncing)
                    Button { deleting = q } label: { Image(systemName: "trash") }.buttonStyle(DQIconButtonStyle()).help("删除题目").disabled(store.syncing)
                }
                Button {
                    focusDetail.toggle()
                } label: {
                    Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(DQIconButtonStyle())
                .help(focusDetail ? "还原三栏视图" : "宽屏专注查看（支持上下键切题）")
            }
            ScrollView {
                InterviewQuestionDetail(
                    question: q,
                    tag: store.tag,
                    relatedQuestions: store.questions,
                    positionLabel: positions[q.id].map { "第 \($0.index) / \($0.total) 题" },
                    store: store
                )
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 14).padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(q.id)
    }

    private func groupHeader(_ group: InterviewBankGroup, count: Int) -> some View {
        let collapsed = collapsedGroups.contains(group.id)
        return HStack(spacing: 10) {
            Button {
                if collapsed { collapsedGroups.remove(group.id) }
                else { collapsedGroups.insert(group.id) }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 11)
                    Text(group.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text("\(count) 题").font(.system(size: 10)).monospacedDigit()
                    Spacer(minLength: 0)
                }.foregroundStyle(DQStyle.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(group.title)
                .accessibilityValue(collapsed ? "已折叠" : "已展开")
                .help(collapsed ? "展开本类题目" : "折叠本类题目")
            Button {
                store.perform { try store.setMemorizationBank(Set(store.bankQuestions(in: group).map(\.id)), included: scope != .memorization) }
            } label: { Image(systemName: scope == .memorization ? "bookmark.slash" : "plus.circle") }
                .buttonStyle(.plain).help(scope == .memorization ? "移出本类所有背诵题目" : "将整个大类加入背诵题库").disabled(store.syncing)
        }
    }

    private func hot100GroupHeader(_ title: String, items: [InterviewQuestion], collapsed: Bool, key: String) -> some View {
        let ids = Set(items.map(\.id))
        let allBookmarked = !ids.isEmpty && ids.isSubset(of: store.memorizationBankIDs)
        return HStack {
            Button {
                if collapsed { collapsedGroups.remove(key) }
                else { collapsedGroups.insert(key) }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 11)
                    Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text("\(items.count) 题").font(.system(size: 10)).monospacedDigit()
                    Spacer(minLength: 0)
                }.foregroundStyle(DQStyle.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button {
                store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
            } label: { Image(systemName: allBookmarked ? "bookmark.slash" : "plus.circle") }
                .buttonStyle(.plain)
                .help(allBookmarked ? "移出本专题背诵" : "将本专题加入背诵题库")
                .disabled(store.syncing)
        }
    }

    private var newQuestionDefaults: (section: String, project: String, experience: String, family: String?, topic: String) {
        switch scope {
        case .algorithms, .hot100:
            return ("算法", "", "", nil, "")
        case .group:
            if let g = activeGroup {
                if g.section == "实习/正职" {
                    let eid = store.experiences.first(where: { $0.text("name") == g.title || $0.text("id") == g.title })?.text("id") ?? ""
                    return ("实习/正职", "", eid, nil, "")
                }
                if g.section == "项目" {
                    let pid = store.projects.first(where: { $0.text("name") == g.title || $0.text("id") == g.title })?.text("id") ?? ""
                    return ("项目", pid, "", nil, "")
                }
                if g.section == "八股" {
                    return ("八股", "", "", g.title, store.topicCatalog[g.title]?.first ?? "")
                }
            }
            return ("八股", "", "", nil, "")
        case .all, .memorization, .personalInterviews, .resumes:
            return ("八股", "", "", nil, "")
        }
    }

    private func groupReorderControls(_ group: InterviewBankGroup, index: Int, in list: [InterviewBankGroup]) -> some View {
        HStack(spacing: 1) {
            Button {
                store.perform { try store.moveGroup(group, direction: -1, within: list) }
            } label: {
                Image(systemName: "chevron.up").font(.system(size: 8.5, weight: .semibold)).frame(width: 14, height: 16)
            }
            .buttonStyle(.plain)
            .foregroundStyle(DQStyle.secondary)
            .disabled(index == 0 || store.syncing || store.busy)
            .opacity(index == 0 ? 0.25 : 1)
            .help("上移分类")

            Button {
                store.perform { try store.moveGroup(group, direction: 1, within: list) }
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold)).frame(width: 14, height: 16)
            }
            .buttonStyle(.plain)
            .foregroundStyle(DQStyle.secondary)
            .disabled(index >= list.count - 1 || store.syncing || store.busy)
            .opacity(index >= list.count - 1 ? 0.25 : 1)
            .help("下移分类")
        }
    }

    private func toggle(_ q: InterviewQuestion) {
        store.perform { try store.setMemorizationBank([q.id], included: !store.memorizationBankIDs.contains(q.id)) }
    }

    private func projectDocNavRow(_ doc: InterviewProjectDoc) -> some View {
        let isActive = activeTab == .projectDoc(doc.id) && scope != .personalInterviews && scope != .resumes
        return Button {
            if scope == .personalInterviews || scope == .resumes { scope = .all }
            openInNewTab(.projectDoc(doc.id))
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 12))
                    .foregroundStyle(isActive ? DQStyle.accent : DQStyle.secondary)
                    .frame(width: 15)
                Text(doc.title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? DQStyle.accent : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(isActive ? DQStyle.soft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(doc.title)
    }

    private func experienceDocNavRow(_ doc: InterviewExperienceDoc) -> some View {
        let isActive = activeTab == .experienceDoc(doc.id) && scope != .personalInterviews && scope != .resumes
        return Button {
            if scope == .personalInterviews || scope == .resumes { scope = .all }
            openInNewTab(.experienceDoc(doc.id))
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "briefcase")
                    .font(.system(size: 12))
                    .foregroundStyle(isActive ? DQStyle.accent : DQStyle.secondary)
                    .frame(width: 15)
                Text(doc.title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? DQStyle.accent : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(isActive ? DQStyle.soft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(doc.title)
    }

    private var isActiveTabQuestion: Bool {
        if case .projectDoc = activeTab { return false }
        if case .experienceDoc = activeTab { return false }
        return true
    }

    private func selectQuestionFromList(_ id: String?) {
        guard isVisible, selected != id else { return }
        selected = id
        if let id { replaceActiveTab(with: .question(id)) }
    }

    private func replaceActiveTab(with tab: InterviewDetailTab) {
        if openTabs.contains(tab) {
            activeTab = tab
            lastReplacedTab = nil
            return
        }
        if let current = activeTab, let idx = openTabs.firstIndex(of: current) {
            lastReplacedTab = (idx, current, tab, Date())
            openTabs[idx] = tab
            activeTab = tab
        } else {
            openTabs.append(tab)
            activeTab = tab
            lastReplacedTab = nil
        }
    }

    private func openInNewTab(_ tab: InterviewDetailTab) {
        if !openTabs.contains(tab) {
            if let current = activeTab, let idx = openTabs.firstIndex(of: current) {
                openTabs.insert(tab, at: idx + 1)
            } else {
                openTabs.append(tab)
            }
        }
        selectTab(tab)
    }

    private func openQuestionInNewTab(_ qid: String) {
        let target = InterviewDetailTab.question(qid)
        if let replaced = lastReplacedTab,
           replaced.newTab == target,
           Date().timeIntervalSince(replaced.at) < max(0.65, NSEvent.doubleClickInterval + 0.15),
           replaced.index < openTabs.count,
           openTabs[replaced.index] == target {
            openTabs[replaced.index] = replaced.oldTab
            openTabs.insert(target, at: replaced.index + 1)
            activeTab = target
            lastReplacedTab = nil
            return
        }
        openInNewTab(target)
    }

    private func openQuestionByDisplayID(_ displayID: String) {
        guard let q = store.questions.first(where: { $0.displayID == displayID }) else { return }
        if scope == .personalInterviews || scope == .resumes { scope = .all }
        openInNewTab(.question(q.id))
    }

    private func selectTab(_ tab: InterviewDetailTab?) {
        lastReplacedTab = nil
        activeTab = tab
        if case .question(let qid) = tab { selected = qid }
        else { selected = nil }
    }

    private func closeTab(_ tab: InterviewDetailTab) {
        guard let idx = openTabs.firstIndex(of: tab) else { return }
        openTabs.remove(at: idx)
        if activeTab == tab {
            let next: InterviewDetailTab? = openTabs.isEmpty ? nil : openTabs[min(idx, openTabs.count - 1)]
            selectTab(next)
            if next == nil { focusDetail = false }
        }
    }

    private func closeOtherTabs(_ keep: InterviewDetailTab) {
        openTabs = [keep]
        selectTab(keep)
    }

    private func closeRightTabs(_ anchor: InterviewDetailTab) {
        guard let idx = openTabs.firstIndex(of: anchor) else { return }
        openTabs = Array(openTabs.prefix(idx + 1))
        if let active = activeTab, !openTabs.contains(active) {
            selectTab(anchor)
        }
    }

    private func closeAllTabs() {
        openTabs.removeAll()
        selectTab(nil)
        focusDetail = false
    }

    private func pruneInvalidTabs() {
        let validQ = Set(store.questions.map(\.id))
        let validDocs = Set(store.projectDocs.documents.map(\.id))
        let validExpDocs = Set(store.experienceDocs.documents.map(\.id))
        openTabs.removeAll { tab in
            switch tab {
            case .question(let id): !validQ.contains(id)
            case .projectDoc(let id): !validDocs.contains(id)
            case .experienceDoc(let id): !validExpDocs.contains(id)
            }
        }
        if let active = activeTab, !openTabs.contains(active) {
            selectTab(openTabs.first)
        }
    }

    private var orderedVisibleQuestions: [InterviewQuestion] {
        if scope == .hot100 {
            return hot100Sections.flatMap { sec in
                collapsedGroups.contains("hot100:\(sec.group)") ? [] : sec.items
            }
        }
        let isSingleScope: Bool = switch scope {
        case .algorithms, .group: true
        case .all, .memorization, .hot100, .personalInterviews, .resumes: false
        }
        let rankedLookup = memorizationOnly ? store.cachedMemorizationRankedByGroup : store.cachedRankedByGroup
        if isSingleScope {
            if search.isEmpty, case .group(let gid) = scope {
                return rankedLookup[gid] ?? []
            }
            return InterviewBankCatalog.ranked(rows)
        }
        if search.isEmpty && (scope == .all || (scope == .memorization && memorizationSection == "全部")) {
            return allGroups.flatMap { g in
                collapsedGroups.contains(g.id) ? [] : (rankedLookup[g.id] ?? [])
            }
        }
        let grouped = Dictionary(grouping: rows, by: group)
        let visibleGroups = InterviewBankCatalog.groups(rows, projects: store.projects, experiences: store.experiences, catalog: store.topicCatalog)
        return visibleGroups.flatMap { g in
            collapsedGroups.contains(g.id) ? [] : InterviewBankCatalog.ranked(grouped[g] ?? [])
        }
    }

    private func moveQuestionInFocusMode(_ delta: Int) {
        let list = orderedVisibleQuestions
        guard !list.isEmpty else { return }
        let currentID: String? = if case .question(let qid) = activeTab { qid } else { selected }
        if let currentID, let idx = list.firstIndex(where: { $0.id == currentID }) {
            let nextIdx = max(0, min(list.count - 1, idx + delta))
            guard nextIdx != idx else { return }
            selectQuestionFromList(list[nextIdx].id)
        } else {
            selectQuestionFromList(delta >= 0 ? list.first?.id : list.last?.id)
        }
    }
}
private enum InterviewHistoryItem: Identifiable {
    case session(InterviewSession)
    case freeSession(FreeAIInterviewSession)
    case memorization(InterviewMemorization)
    var id: String {
        switch self {
        case .session(let session): session.id
        case .freeSession(let session): "free:" + session.id
        case .memorization(let list): "memorization:" + list.id
        }
    }
    var createdAt: String {
        switch self {
        case .session(let session): session.raw.text("created_at")
        case .freeSession(let session): session.createdAt
        case .memorization(let list): list.createdAt
        }
    }
    var sourceTag: String {
        switch self {
        case .session: "知识库"
        case .freeSession(let session): session.effectiveSource.shortTag
        case .memorization(let list): list.isJDTargeted ? "JD 背诵" : "背诵"
        }
    }
    var title: String {
        switch self {
        case .session(let session): session.role
        case .freeSession(let session): session.displayTitle
        case .memorization(let list): list.isJDTargeted ? list.jdTitle : "直接背诵"
        }
    }
    var subtitle: String {
        switch self {
        case .session(let session):
            if session.active { return "进行中 · \(session.events.count) 题" }
            let avg = session.average.map { "\(Int($0.rounded()))分" } ?? "未评分"
            return "\(session.events.count) 题 · \(avg)"
        case .freeSession(let session):
            return session.compactMetricsSubtitle
        case .memorization(let list):
            return list.isJDTargeted ? "\(list.questions.count) 题 · JD 专项" : "\(list.questions.count) 题"
        }
    }
}

struct InterviewHistoryView: View {
    @ObservedObject var store: InterviewStore
    var resume: () -> Void
    @State private var selected: String?
    @State private var deleting: InterviewSession?
    @State private var deletingFree: FreeAIInterviewSession?
    @State private var deletingMemorization: InterviewMemorization?
    @State private var expandedReferences = Set<String>()
    private var items: [InterviewHistoryItem] {
        (store.sessions.map(InterviewHistoryItem.session)
         + store.freeSessions.map(InterviewHistoryItem.freeSession)
         + store.memorizationLists.map(InterviewHistoryItem.memorization))
            .sorted { $0.createdAt == $1.createdAt ? $0.id > $1.id : $0.createdAt > $1.createdAt }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if store.sessions.isEmpty && store.freeSessions.isEmpty && store.memorizationLists.isEmpty { InterviewEmptyState(icon: "clock", title: "还没有练习记录", detail: "") }
            else { HSplitView {
                List(selection: $selected) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(item.sourceTag)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(DQStyle.soft, in: Capsule())
                                Text(item.createdAt.prefix(16).replacingOccurrences(of: "T", with: " "))
                                    .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                            }
                            Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                        }.padding(.vertical, 9).tag(item.id)
                            .contextMenu {
                                switch item {
                                case .session(let session): Button("删除记录…", role: .destructive) { deleting = session }
                                case .freeSession(let session): Button("删除记录…", role: .destructive) { deletingFree = session }
                                case .memorization(let list): Button("删除记录…", role: .destructive) { deletingMemorization = list }
                                }
                            }
                    }
                }.listStyle(.plain).scrollContentBackground(.hidden).frame(minWidth: 145, idealWidth: 170, maxWidth: 210)
                ScrollView {
                    if let list = store.memorizationLists.first(where: { "memorization:" + $0.id == selected }) {
                        InterviewMemorizationReview(store: store, list: list, delete: { deletingMemorization = list })
                            .padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8).id(list.id)
                    } else if let free = store.freeSessions.first(where: { "free:" + $0.id == selected }) {
                        freeSessionDetail(free).padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8).id(free.id)
                    } else if let s = store.sessions.first(where: { $0.id == selected }) {
                        detail(s).padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8).id(s.id)
                    } else { InterviewEmptyState(icon: "clock", title: "选择一条练习记录", detail: "") }
                }.frame(minWidth: 230, maxWidth: .infinity)
            }
            }
        }.onAppear {
            if let pending = store.pendingHistoryItemID, items.contains(where: { $0.id == pending }) {
                selected = pending
                store.pendingHistoryItemID = nil
            } else if let day = store.selectedMemorizationDay, store.memorizationLists.contains(where: { $0.id == day }) {
                selected = "memorization:" + day
                store.selectedMemorizationDay = nil
            } else {
                selected = items.first?.id
            }
        }
            .onChange(of: store.pendingHistoryItemID) { _, pending in
                if let pending, items.contains(where: { $0.id == pending }) {
                    selected = pending
                    store.pendingHistoryItemID = nil
                }
            }
            .onChange(of: store.selectedMemorizationDay) { _, day in
                if let day {
                    selected = "memorization:" + day
                    store.selectedMemorizationDay = nil
                }
            }
            .confirmationDialog("删除这份背诵记录？", isPresented: Binding(get: { deletingMemorization != nil }, set: { if !$0 { deletingMemorization = nil } }), titleVisibility: .visible) {
                if let list = deletingMemorization {
                    Button("删除背诵记录", role: .destructive) {
                        store.perform { try store.deleteMemorization(list); selected = nil }
                        deletingMemorization = nil
                    }
                }
            } message: { Text("原文件会归档；当天的面试记录保留，每日背诵会按剩余记录更新。") }
            .confirmationDialog(
                deletingFree?.isExternalReceipt == true ? "删除这场外部 AI 面试？" : "删除这场自由 AI 面试？",
                isPresented: Binding(get: { deletingFree != nil }, set: { if !$0 { deletingFree = nil } }),
                titleVisibility: .visible
            ) {
                if let free = deletingFree {
                    Button("删除记录", role: .destructive) {
                        store.perform { try store.deleteFreeSession(free) }
                        selected = nil
                        deletingFree = nil
                    }
                }
            } message: { Text("将移除本场模拟面试的本地记录与复盘内容。") }
            .confirmationDialog("删除这场面试？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                if let s = deleting { Button("删除记录", role: .destructive) { store.perform { try store.deleteSession(s) }; selected = nil; deleting = nil } }
            } message: { Text("同时移除本场复盘和同步副本，更新当日背诵及复习统计；原文件会归档保留。") }
    }
    private func summaryMetric(_ label: String, value: String, color: Color = DQStyle.ink, large: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            Text(value)
                .font(.system(size: large ? 20 : 14, weight: .semibold, design: large ? .rounded : .default))
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
    private func freeSessionDetail(_ free: FreeAIInterviewSession) -> some View {
        let providerLabel = free.modelName.isEmpty ? free.providerName : "\(free.providerName) · \(free.modelName)"
        let metaParts = [
            providerLabel,
            free.effectiveQuestionCount > 0 ? "\(free.effectiveQuestionCount) 题" : nil,
            free.topicsSummary.isEmpty ? nil : free.topicsSummary,
            free.resumeTitle.map { "简历：\($0)" }
        ].compactMap { $0 }
        let structuredQuestions = free.resultSummary?.questions ?? []
        let passScore = store.config.integer("pass_score", 60)
        let cleanedTurns = free.messages.compactMap { turn -> (id: String, isAssistant: Bool, text: String)? in
            let text = turn.isAssistant
                ? FreeAIInterviewReceiptParser.stripReceiptBlock(from: turn.content)
                : turn.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (turn.id, turn.isAssistant, text)
        }
        return LazyVStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(free.effectiveSource.badgeTitle).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.soft, in: Capsule())
                        if free.hasJobDescription {
                            Text("JD 针对面").font(.system(size: 11, weight: .medium))
                                .foregroundStyle(DQStyle.success)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(DQStyle.success.opacity(0.12), in: Capsule())
                        }
                        Text(free.roundTitle).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                    Text(free.displayTitle).font(.system(size: 22, weight: .medium))
                    Text(metaParts.joined(separator: " · "))
                        .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                Spacer()
                Button { deletingFree = free } label: { Image(systemName: "trash") }.buttonStyle(DQIconButtonStyle()).help("删除记录")
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(free.transcriptMarkdown, forType: .string)
                    store.notice = "已复制本场面试复盘记录。"
                } label: { Image(systemName: "doc.on.doc") }.buttonStyle(DQIconButtonStyle()).help("复制复盘记录")
                Menu {
                    Button("导出复盘") { store.perform { _ = try store.exportFreeReport(free) } }
                    if let weakMD = free.weakNotesMarkdown {
                        Button("复制薄弱题清单") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(weakMD, forType: .string)
                            store.notice = "已复制薄弱题背诵清单。"
                        }
                    }
                } label: { Image(systemName: "square.and.arrow.up") }.fixedSize().help("导出本场资料").disabled(free.active)
                Button {
                    store.perform {
                        let file = try store.exportFreeReport(free)
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
                } label: { Image(systemName: "folder") }.buttonStyle(DQIconButtonStyle()).help("查看复盘文件").disabled(free.active)
                if free.active {
                    Button("继续") {
                        store.activeFreeSessionID = free.id
                        resume()
                    }.buttonStyle(DQButtonStyle(prominent: true))
                }
            }
            freeSessionBody(free: free, structuredQuestions: structuredQuestions, passScore: passScore, cleanedTurns: cleanedTurns)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder
    private func freeSessionBody(
        free: FreeAIInterviewSession,
        structuredQuestions: [FreeAIInterviewQuestionReview],
        passScore: Int,
        cleanedTurns: [(id: String, isAssistant: Bool, text: String)]
    ) -> some View {
        let weakCount = structuredQuestions.filter { ($0.score ?? 100) < passScore }.count
        if let summary = free.resultSummary {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 18) {
                    if let score = summary.overallScore { summaryMetric("综合得分", value: "\(score)", color: DQStyle.accent) }
                    if let match = summary.jdMatchScore { summaryMetric("JD 匹配度", value: "\(match)%", color: DQStyle.success) }
                    if let rec = summary.hireRecommendation { summaryMetric("录用倾向", value: rec, large: false) }
                    if !structuredQuestions.isEmpty { summaryMetric("逐题复盘", value: "\(structuredQuestions.count) 题") }
                    if weakCount > 0 { summaryMetric("薄弱题", value: "\(weakCount) 题", color: Color.orange) }
                    Spacer(minLength: 0)
                }
                if let overview = summary.summary, !overview.isEmpty {
                    Text(overview).font(.system(size: 13.5)).lineSpacing(5).foregroundStyle(DQStyle.ink)
                }
                if let highlights = summary.jdMatchedHighlights, !highlights.isEmpty {
                    Text("JD 契合亮点：\(highlights.joined(separator: "、"))")
                        .font(.system(size: 12.5)).foregroundStyle(DQStyle.ink)
                }
                if let gaps = summary.jdGapItems, !gaps.isEmpty {
                    Text("JD 能力缺口：\(gaps.joined(separator: "、"))")
                        .font(.system(size: 12.5)).foregroundStyle(Color.orange)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dqCard(radius: 10)
            .textSelection(.enabled)
        }
        if let jd = free.jobDescription, free.hasJobDescription {
            DisclosureGroup("本场岗位 JD（\(jd.count) 字）") {
                Text(jd)
                    .font(.system(size: 12.5)).lineSpacing(4).foregroundStyle(DQStyle.secondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
            .font(.system(size: 12.5, weight: .medium)).padding(12).dqCard(radius: 10)
        }
        ForEach(structuredQuestions) { q in
            Divider()
            FreeAIQuestionReviewBlock(question: q, passScore: passScore) { text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                store.notice = "已复制标准答案。"
            }
        }
        if !cleanedTurns.isEmpty {
            if structuredQuestions.isEmpty {
                rawTurnsSection(free: free, turns: cleanedTurns)
            } else {
                DisclosureGroup(free.isExternalReceipt ? "查看原始回执全文" : "完整对话记录（\(cleanedTurns.count) 条）") {
                    VStack(alignment: .leading, spacing: 14) {
                        rawTurnsSection(free: free, turns: cleanedTurns)
                    }.padding(.top, 8)
                }
                .font(.system(size: 12.5, weight: .medium)).padding(12).dqCard(radius: 10)
            }
        }
    }
    @ViewBuilder
    private func rawTurnsSection(free: FreeAIInterviewSession, turns: [(id: String, isAssistant: Bool, text: String)]) -> some View {
        ForEach(turns, id: \.id) { turn in
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                if !free.isExternalReceipt || turns.count > 1 {
                    Text(turn.isAssistant ? "面试官" : "候选人")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(turn.isAssistant ? DQStyle.accent : DQStyle.secondary)
                }
                if turn.isAssistant {
                    InterviewMarkdownView(text: turn.text).textSelection(.enabled)
                } else {
                    Text(turn.text).font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                }
            }
        }
    }
    private func detail(_ s: InterviewSession) -> some View {
        let passScore = store.config.integer("pass_score", 60)
        let weakCount = s.events.filter { $0.countsTowardScore && ($0.score ?? 100) < passScore }.count
        let summaryText = s.raw.text("summary")
        return LazyVStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("知识库面试").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.soft, in: Capsule())
                        Text(s.active ? "进行中" : "已完成").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                    Text(s.role).font(.system(size: 22, weight: .medium))
                    Text(s.active ? "进行中 · \(s.events.count) 次提问" : "\(s.events.count) 次提问 · 均分 \(s.average.map { String(format: "%.1f", $0) } ?? "未评分")")
                        .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                Spacer()
                Button { deleting = s } label: { Image(systemName: "trash") }.buttonStyle(DQIconButtonStyle()).help("删除记录")
                Button {
                    let md = InterviewDocuments.report(s, questions: store.questions, pass: passScore)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(md, forType: .string)
                    store.notice = "已复制本场面试复盘记录。"
                } label: { Image(systemName: "doc.on.doc") }.buttonStyle(DQIconButtonStyle()).help("复制复盘记录").disabled(s.active)
                Menu {
                    if !s.active {
                        Button("导出复盘") { store.perform { try store.exportReport(s) } }
                        Button("导出背诵清单") { store.perform { try store.exportMemorize(session: s) } }
                    }
                } label: { Image(systemName: "square.and.arrow.up") }.fixedSize().help("导出本场资料").disabled(s.active)
                Button {
                    let file = store.root?.appendingPathComponent("练习记录/\(s.id)-面试复盘.md")
                    if let file { store.perform { try store.exportReport(s); NSWorkspace.shared.activateFileViewerSelecting([file]) } }
                } label: { Image(systemName: "folder") }.buttonStyle(DQIconButtonStyle()).help("查看复盘文件").disabled(s.active)
                if s.active { Button("继续") { store.resumeActiveSession(s.id); resume() }.buttonStyle(DQButtonStyle(prominent: true)) }
            }
            if !s.active && (s.average != nil || !summaryText.isEmpty) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 18) {
                        if let avg = s.average { summaryMetric("综合得分", value: "\(Int(avg.rounded()))", color: DQStyle.accent) }
                        summaryMetric("总提问数", value: "\(s.events.count) 题")
                        if weakCount > 0 { summaryMetric("薄弱题", value: "\(weakCount) 题", color: Color.orange) }
                        Spacer(minLength: 0)
                    }
                    if !summaryText.isEmpty {
                        Text(summaryText).font(.system(size: 13.5)).lineSpacing(5).foregroundStyle(DQStyle.ink)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 10).textSelection(.enabled)
            }
            ForEach(s.events) { e in
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    let reference = e.raw["reference_snapshot"]?.object
                    let q = reference.flatMap { $0.isEmpty ? nil : InterviewQuestion(raw: $0) } ?? store.questions.first { $0.id == e.questionID }
                    if e.disposition == "known" && !s.active {
                        if !e.isFollowup, let q {
                            InterviewQuestionDetail(question: q, tag: store.tag)
                        } else {
                            Text(e.title).font(.system(size: 16, weight: .medium))
                            if !e.raw.text("reference_answer").isEmpty { Text(InterviewDocuments.styledAnswer(e.raw.text("reference_answer"))).font(.system(size: 14)).lineSpacing(6) }
                        }
                    } else {
                        HStack(alignment: .top) {
                            Text(e.title).font(.system(size: 16, weight: .medium))
                            Spacer(minLength: 8)
                            if let score = e.score { Text("\(score)").font(.system(size: 20, weight: .light)).foregroundStyle(DQStyle.accent).monospacedDigit() }
                        }
                        Text(InterviewDocuments.styledAnswer(e.responseText)).font(.system(size: 14)).lineSpacing(6).foregroundStyle(DQStyle.secondary)
                        if !s.active {
                            if !e.raw.text("feedback").isEmpty { Text(e.raw.text("feedback")).font(.system(size: 12)).lineSpacing(4) }
                            ForEach(e.raw.strings("missed"), id: \.self) { Text("· " + $0).font(.system(size: 12)).foregroundStyle(DQStyle.secondary) }
                            if !e.raw.text("improved").isEmpty { Text("可以这样说\n" + e.raw.text("improved")).font(.system(size: 12)).lineSpacing(5) }
                            let followupRef = e.isFollowup ? e.raw.text("reference_answer").trimmingCharacters(in: .whitespacesAndNewlines) : ""
                            if !followupRef.isEmpty {
                                let key = s.id + "." + e.id
                                DisclosureGroup("追问参考答案", isExpanded: Binding(get: { expandedReferences.contains(key) }, set: { if $0 { expandedReferences.insert(key) } else { expandedReferences.remove(key) } })) {
                                    if expandedReferences.contains(key) {
                                        InterviewMarkdownView(text: followupRef, fontSize: 13.5).padding(.top, 8)
                                    }
                                }.font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            } else if let q {
                                let key = s.id + "." + e.id
                                DisclosureGroup("参考答案与边界", isExpanded: Binding(get: { expandedReferences.contains(key) }, set: { if $0 { expandedReferences.insert(key) } else { expandedReferences.remove(key) } })) {
                                    if expandedReferences.contains(key) { InterviewQuestionDetail(question: q, tag: store.tag).padding(.top, 12) }
                                }.font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            }
                        }
                    }
                }.textSelection(.enabled)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct FreeAIQuestionReviewBlock: View {
    let question: FreeAIInterviewQuestionReview
    let passScore: Int
    var onCopyAnswer: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    if let topic = question.topic, !topic.isEmpty {
                        Text(topic)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(DQStyle.soft, in: Capsule())
                    }
                    Text(question.title)
                        .font(.system(size: 16, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if let score = question.score {
                    Text("\(score)")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(score < passScore ? DQStyle.warning : DQStyle.accent)
                        .monospacedDigit()
                        .fixedSize()
                }
            }

            let fupItems = question.effectiveFollowUpItems
            if (question.askedQuestion?.isEmpty == false) || !fupItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let asked = question.askedQuestion, !asked.isEmpty {
                        Text("面试官提问")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                        Text(asked)
                            .font(.system(size: 13.5)).lineSpacing(5)
                            .foregroundStyle(DQStyle.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !fupItems.isEmpty {
                        Text("追问")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.top, question.askedQuestion?.isEmpty == false ? 2 : 0)
                        ForEach(Array(fupItems.enumerated()), id: \.offset) { idx, item in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(idx + 1).").font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                                Text(item.question).font(.system(size: 12.5)).lineSpacing(4).foregroundStyle(DQStyle.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
            }

            if let covered = question.coveredPoints, !covered.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("答到的点").font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.success)
                    ForEach(covered, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("✓").font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.success)
                            Text(InterviewDocuments.styledAnswer(point))
                                .font(.system(size: 12.5)).lineSpacing(4.5).foregroundStyle(DQStyle.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else if let ans = question.answerSummary, !ans.isEmpty {
                Text(InterviewDocuments.styledAnswer(ans))
                    .font(.system(size: 13.5)).lineSpacing(5.5).foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let missed = question.missed, !missed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("答错与遗漏").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.orange)
                    ForEach(missed, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("×").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.orange)
                            Text(InterviewDocuments.styledAnswer(point))
                                .font(.system(size: 12.5)).lineSpacing(4.5).foregroundStyle(DQStyle.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if let fb = question.feedback, !fb.isEmpty {
                Text(fb)
                    .font(.system(size: 12)).lineSpacing(4.5)
                    .foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let answeredFollowUps = fupItems.enumerated().filter { !$0.element.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            if question.effectiveReferenceAnswer != nil || !answeredFollowUps.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    if let ref = question.effectiveReferenceAnswer {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(answeredFollowUps.isEmpty ? "标准答案" : "主问题标准答案")
                                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                Spacer()
                                if let onCopyAnswer {
                                    Button("复制") { onCopyAnswer(ref) }
                                        .font(.system(size: 11))
                                        .buttonStyle(.plain)
                                        .foregroundStyle(DQStyle.accent)
                                }
                            }
                            InterviewMarkdownView(text: ref, fontSize: 13.5)
                        }
                    }
                    if !answeredFollowUps.isEmpty {
                        if question.effectiveReferenceAnswer != nil {
                            Divider().overlay(DQStyle.line)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("追问标准答案")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(DQStyle.accent)
                            ForEach(answeredFollowUps, id: \.offset) { idx, fu in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("追问 \(idx + 1) · \(fu.question)")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(DQStyle.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 6)
                                        if let onCopyAnswer {
                                            Button("复制") { onCopyAnswer(fu.answer) }
                                                .font(.system(size: 10.5))
                                                .buttonStyle(.plain)
                                                .foregroundStyle(DQStyle.accent)
                                        }
                                    }
                                    InterviewMarkdownView(text: fu.answer, fontSize: 13)
                                }
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(DQStyle.canvas.opacity(0.85), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(DQStyle.line.opacity(0.75)))
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .dqCard(radius: 8)
            }
        }
        .textSelection(.enabled)
    }
}

private enum ReviewWeakItem: Identifiable {
    case bank(question: InterviewQuestion, average: Double)
    case free(session: FreeAIInterviewSession, question: FreeAIInterviewQuestionReview)

    var id: String {
        switch self {
        case .bank(let q, _): return "bank:" + q.id
        case .free(let s, let q): return "free:\(s.id):\(q.id)"
        }
    }
    var title: String {
        switch self {
        case .bank(let q, _): return q.title
        case .free(_, let q): return q.title
        }
    }
    var sourceBadge: String {
        switch self {
        case .bank(let q, _): return q.displayID
        case .free(let s, _): return "\(s.effectiveSource.shortTag) · \(s.displayTitle)"
        }
    }
    var subtitle: String {
        switch self {
        case .bank(let q, _): return q.topic
        case .free(let s, let q):
            return [q.topic, String(s.createdAt.prefix(10))].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }
    var scoreValue: Double {
        switch self {
        case .bank(_, let avg): return avg
        case .free(_, let q): return Double(q.score ?? 0)
        }
    }
}

struct InterviewStatsView: View {
    @ObservedObject var store: InterviewStore
    var openFreeSession: ((String) -> Void)? = nil
    @State private var scope = "due"
    @State private var selected: String?
    private var history: [String: InterviewPractice] { store.engine.history }
    private var due: [(id: String, date: Date, score: Int)] { store.engine.due() }

    var body: some View {
        let history = history
        let due = due
        let passScore = store.config.integer("pass_score", 60)
        let lookup = Dictionary(uniqueKeysWithValues: store.questions.map { ($0.id, $0) })
        let allowed = store.memorizationBankIDs
        let dueQuestions = due.compactMap { lookup[$0.id] }
        let bankWeak: [ReviewWeakItem] = store.questions.compactMap { q in
            guard !q.isDeprecated, q.prepared, !q.isAlgorithm else { return nil }
            if !allowed.isEmpty, !allowed.contains(q.id) { return nil }
            guard let score = history[q.id]?.average, score < Double(passScore) else { return nil }
            return .bank(question: q, average: score)
        }
        let freeWeak: [ReviewWeakItem] = store.freeWeakQuestions(passScore: passScore).map {
            .free(session: $0.session, question: $0.question)
        }
        let weakItems = (bankWeak + freeWeak).sorted {
            $0.scoreValue == $1.scoreValue ? $0.id < $1.id : $0.scoreValue < $1.scoreValue
        }
        let bankWeakQuestions: [InterviewQuestion] = bankWeak.compactMap {
            if case .bank(let q, _) = $0 { return q }
            return nil
        }
        let reviewableBankQuestions = scope == "due" ? dueQuestions : bankWeakQuestions
        let hasRows = scope == "due" ? !dueQuestions.isEmpty : !weakItems.isEmpty

        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                metric("到期复述", "\(due.count)", accent: true)
                metric("需要巩固", "\(weakItems.count)")
                metric("已练题目", "\(history.values.filter { !$0.records.isEmpty }.count)")
            }
            HStack {
                DQSegmented(
                    selection: $scope,
                    options: [
                        ("due", due.isEmpty ? "到期复述" : "到期复述 (\(due.count))"),
                        ("weak", weakItems.isEmpty ? "薄弱题" : "薄弱题 (\(weakItems.count))")
                    ]
                ).accessibilityLabel("复习范围")
                Spacer()
                Button("开始复习") { begin(reviewableBankQuestions) }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(reviewableBankQuestions.isEmpty)
                    .help(reviewableBankQuestions.isEmpty && scope == "weak" && !weakItems.isEmpty
                          ? "仅知识库薄弱题支持抽题复述；自由/外部 AI 薄弱题可直接对照右侧标准答案复习并标记已掌握"
                          : "开始知识库复述练习")
            }
            if !hasRows {
                InterviewEmptyState(
                    icon: "checkmark.circle",
                    title: (store.sessions.isEmpty && store.freeSessions.isEmpty) ? "暂无复习安排" : "暂时没有需要复习的题目",
                    detail: ""
                )
            } else {
                HSplitView {
                    if scope == "due" {
                        dueList(dueQuestions, history: history, passScore: passScore)
                        dueDetail(dueQuestions, due: due, history: history)
                    } else {
                        weakList(weakItems, passScore: passScore)
                        weakDetail(weakItems, due: due, history: history, passScore: passScore)
                    }
                }
            }
        }
        .onAppear {
            if due.isEmpty && !weakItems.isEmpty {
                scope = "weak"
                selected = weakItems.first?.id
            } else if selected == nil {
                selected = scope == "due" ? dueQuestions.first?.id : weakItems.first?.id
            }
        }
        .onChange(of: scope) { _, newScope in
            selected = newScope == "due" ? dueQuestions.first?.id : weakItems.first?.id
        }
    }

    private func dueList(_ rows: [InterviewQuestion], history: [String: InterviewPractice], passScore: Int) -> some View {
        List(rows, selection: $selected) { q in
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(q.displayID)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                    Text(q.title).font(.system(size: 13.5, weight: .medium)).lineLimit(2)
                    Text(q.topic).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                }
                Spacer(minLength: 0)
                if let score = history[q.id]?.average {
                    Text(String(format: "%.0f", score))
                        .font(.system(size: 17, weight: .medium)).monospacedDigit()
                        .foregroundStyle(score < Double(passScore) ? DQStyle.warning : DQStyle.accent)
                }
            }.padding(.vertical, 10).tag(q.id)
        }.listStyle(.plain).scrollContentBackground(.hidden).frame(minWidth: 195, idealWidth: 245, maxWidth: 300)
    }

    @ViewBuilder
    private func dueDetail(
        _ rows: [InterviewQuestion],
        due: [(id: String, date: Date, score: Int)],
        history: [String: InterviewPractice]
    ) -> some View {
        if let q = rows.first(where: { $0.id == selected }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text(q.displayID).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(DQStyle.soft, in: Capsule())
                        Text("练习 \(history[q.id]?.records.count ?? 0) 次").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        if let entry = due.first(where: { $0.id == q.id }) {
                            Text("到期 " + InterviewClock.day(entry.date)).font(.system(size: 12)).foregroundStyle(DQStyle.accent)
                        }
                        Spacer()
                        Button("复述这题") { begin([q]) }.buttonStyle(DQButtonStyle())
                    }
                    InterviewQuestionDetail(question: q, tag: store.tag)
                }.padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 6)
            }.frame(minWidth: 210, maxWidth: .infinity).id(q.id)
        } else {
            InterviewEmptyState(icon: "text.bubble", title: "选择一道题", detail: "")
        }
    }

    private func weakList(_ items: [ReviewWeakItem], passScore: Int) -> some View {
        List(items, selection: $selected) { item in
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.sourceBadge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                        .lineLimit(1)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                    Text(item.title).font(.system(size: 13.5, weight: .medium)).lineLimit(2)
                    if !item.subtitle.isEmpty {
                        Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Text(String(format: "%.0f", item.scoreValue))
                    .font(.system(size: 17, weight: .medium)).monospacedDigit()
                    .foregroundStyle(item.scoreValue < Double(passScore) ? DQStyle.warning : DQStyle.accent)
            }.padding(.vertical, 10).tag(item.id)
        }.listStyle(.plain).scrollContentBackground(.hidden).frame(minWidth: 195, idealWidth: 245, maxWidth: 300)
    }

    @ViewBuilder
    private func weakDetail(
        _ items: [ReviewWeakItem],
        due: [(id: String, date: Date, score: Int)],
        history: [String: InterviewPractice],
        passScore: Int
    ) -> some View {
        if let item = items.first(where: { $0.id == selected }) {
            switch item {
            case .bank(let q, _):
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Text(q.displayID).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                .padding(.horizontal, 7).padding(.vertical, 2).background(DQStyle.soft, in: Capsule())
                            Text("练习 \(history[q.id]?.records.count ?? 0) 次").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            if let entry = due.first(where: { $0.id == q.id }) {
                                Text("到期 " + InterviewClock.day(entry.date)).font(.system(size: 12)).foregroundStyle(DQStyle.accent)
                            }
                            Spacer()
                            Button("复述这题") { begin([q]) }.buttonStyle(DQButtonStyle())
                        }
                        InterviewQuestionDetail(question: q, tag: store.tag)
                    }.padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 6)
                }.frame(minWidth: 210, maxWidth: .infinity).id(item.id)
            case .free(let session, let question):
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 8) {
                            Text(session.effectiveSource.badgeTitle)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DQStyle.accent)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(DQStyle.soft, in: Capsule())
                            Text("\(session.displayTitle) · \(session.createdAt.prefix(10))")
                                .font(.system(size: 12)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                            Spacer()
                            if let openFreeSession {
                                Button("查看原场复盘") { openFreeSession(session.id) }
                                    .buttonStyle(DQButtonStyle())
                            }
                            Button("标记已掌握") {
                                store.setFreeQuestionMastered(sessionID: session.id, questionID: question.id, mastered: true)
                                selected = nil
                            }
                            .buttonStyle(DQButtonStyle(prominent: true))
                        }
                        FreeAIQuestionReviewBlock(question: question, passScore: passScore) { text in
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            store.notice = "已复制标准答案。"
                        }
                    }.padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8)
                }.frame(minWidth: 210, maxWidth: .infinity).id(item.id)
            }
        } else {
            InterviewEmptyState(icon: "text.bubble", title: "选择一道题", detail: "")
        }
    }

    private func begin(_ questions: [InterviewQuestion]) {
        let ids = questions.filter(\.prepared).map(\.id)
        let plan = InterviewPlan(id: "review", raw: ["title": .string("复述练习"), "items": .strings(ids), "reviews": .strings(ids)])
        store.perform { try store.start(role: store.role, projects: store.projects.map { $0.text("id") }, experiences: store.experiences.map { $0.text("id") }, sections: InterviewBankCatalog.sections, mode: "plan", plan: plan); store.showPractice = true }
    }
    private func metric(_ title: String, _ value: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(value).font(.system(size: 28, weight: .medium)).monospacedDigit().foregroundStyle(accent ? DQStyle.accent : DQStyle.ink); Text(title).font(.system(size: 13)).foregroundStyle(DQStyle.secondary) }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 12)
    }
}

private struct DisableTableViewTypeSelect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { disable(near: view) }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { disable(near: nsView) }
    }
    private func disable(near view: NSView) {
        var root: NSView? = view.superview
        for _ in 0..<6 {
            guard let current = root else { break }
            if let table = findTableView(in: current) {
                if table.allowsTypeSelect { table.allowsTypeSelect = false }
                return
            }
            root = current.superview
        }
    }
    private func findTableView(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for sub in view.subviews {
            if let found = findTableView(in: sub) { return found }
        }
        return nil
    }
}

/// Lightweight native Markdown block renderer matching Obsidian's visual rhythm:
/// unordered bullets (`•` / `◦`), ordered numbers (`1.` `2.` `3.`) with hanging indent,
/// and inline bold + code pills via cached `InterviewDocuments.styledAnswer`.
struct InterviewMarkdownView: View {
    let text: String
    var fontSize: CGFloat = 14

    private enum LineKind {
        case spacer
        case bullet(level: Int, body: String)
        case ordered(number: String, level: Int, body: String)
        case paragraph(String)
    }

    private var lines: [LineKind] {
        text.components(separatedBy: .newlines).map { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return .spacer }
            let leadingSpaces = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
            let level = min(2, leadingSpaces / 2)
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                return .bullet(level: level, body: String(trimmed.dropFirst(2)))
            }
            if let dot = trimmed.firstIndex(of: "."), dot > trimmed.startIndex {
                let prefix = trimmed[..<dot]
                let after = trimmed.index(after: dot)
                if prefix.allSatisfy(\.isNumber), after < trimmed.endIndex, trimmed[after] == " " {
                    let bodyStart = trimmed.index(after: after)
                    return .ordered(number: String(prefix) + ".", level: level, body: String(trimmed[bodyStart...]))
                }
            }
            return .paragraph(trimmed)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, kind in
                switch kind {
                case .spacer:
                    Color.clear.frame(height: 4)
                case .bullet(let level, let body):
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(level == 0 ? "•" : "◦")
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .frame(width: 12, alignment: .center)
                        Text(InterviewDocuments.styledAnswer(body))
                            .font(.system(size: fontSize)).lineSpacing(5.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(level) * 16 + 4)
                case .ordered(let number, let level, let body):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(number)
                            .font(.system(size: fontSize - 0.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.secondary)
                            .frame(minWidth: 20, alignment: .trailing)
                        Text(InterviewDocuments.styledAnswer(body))
                            .font(.system(size: fontSize)).lineSpacing(5.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(level) * 16 + 2)
                case .paragraph(let body):
                    Text(InterviewDocuments.styledAnswer(body))
                        .font(.system(size: fontSize)).lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
