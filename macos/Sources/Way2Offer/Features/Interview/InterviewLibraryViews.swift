import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let way2offerFindInDoc = Notification.Name("way2offer.findInDoc")
}

struct InterviewQuestionDetail: View {
    let question: InterviewQuestion
    let tag: String
    var relatedQuestions: [InterviewQuestion] = []
    var positionLabel: String? = nil
    var companySources: (name: String, sources: [String])? = nil
    var store: InterviewStore? = nil
    var onOpenRelated: ((String) -> Void)? = nil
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
                        .dqHorizontalMouseScroll()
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
                        .dqHorizontalMouseScroll()
                    }
                }
            }
            Text(question.title).font(.system(size: 17, weight: .semibold)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if question.isAlgorithm {
                Divider().overlay(DQStyle.line)
                InterviewAlgorithmDescriptionSection(question: question, store: store)
                InterviewAlgorithmNotesSection(question: question, store: store)
            } else {
                if let info = companySources, !info.sources.isEmpty {
                    Text("\(info.name) 面经来源（\(info.sources.count) 场）：" + info.sources.joined(separator: "、"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DQStyle.soft.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                }
                Divider().overlay(DQStyle.line)
                let practiceLinks = question.practiceLinks
                let oralHooks = practiceLinks.filter { !$0.oralHook.isEmpty }
                if question.hasOralAnswer {
                    VStack(alignment: .leading, spacing: 8) {
                        passage("口述速答", question.memorizationAnswer, highlighted: true)
                        if !oralHooks.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(oralHooks.enumerated()), id: \.offset) { _, link in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("实战收口 · \(link.displayName(projects: store?.projects ?? [], experiences: store?.experiences ?? []))")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(DQStyle.accent)
                                        InterviewMarkdownView(text: link.oralHook)
                                    }
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    passage("详细解析", question.answer.isEmpty ? "待补充" : question.answer)
                    if question.hasLegacyBoundaries {
                        passage("边界与取舍", question.boundaries.map { "· " + $0 }.joined(separator: "\n"))
                    }
                } else if question.hasLegacyBoundaries {
                    passage("总结 · 核心要点", question.memorizationAnswer.isEmpty ? "待补充" : question.memorizationAnswer, highlighted: true)
                    passage("详细解析", question.answer.isEmpty ? "待补充" : question.answer)
                    passage("边界与取舍", question.boundaries.map { "· " + $0 }.joined(separator: "\n"))
                } else {
                    InterviewMarkdownView(text: question.answer.isEmpty ? "待补充" : question.answer)
                }
                if !practiceLinks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("实战联动（\(practiceLinks.count)）")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                        ForEach(Array(practiceLinks.enumerated()), id: \.offset) { _, link in
                            let name = link.displayName(projects: store?.projects ?? [], experiences: store?.experiences ?? [])
                            let activeQIDs = link.questionIDs.filter { id in
                                relatedQuestions.isEmpty || relatedQuestions.contains(where: { ($0.id == id || $0.displayID == id) && !$0.isDeprecated })
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    badge(link.isExperience ? "实习/正职实战联动" : "项目实战联动", prominent: true)
                                    Text(name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(DQStyle.ink)
                                    ForEach(activeQIDs, id: \.self) { qid in
                                        if let onOpenRelated {
                                            Button(qid) { onOpenRelated(qid) }
                                                .buttonStyle(.plain)
                                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(DQStyle.accent)
                                                .padding(.horizontal, 7).padding(.vertical, 2)
                                                .background(DQStyle.surface, in: Capsule())
                                                .overlay(Capsule().strokeBorder(DQStyle.accent.opacity(0.28)))
                                        } else {
                                            badge(qid)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                InterviewMarkdownView(text: link.content)
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(DQStyle.accent.opacity(0.2)))
                        }
                    }
                    .padding(.top, 2)
                }
                ForEach(Array(question.followups.enumerated()), id: \.offset) { n, f in
                    Divider().overlay(DQStyle.line)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("追问 \(n + 1) · \(f.question)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                            if !f.frequencyLabel.isEmpty {
                                badge(f.frequencyLabel, prominent: f.personalSeen > 0)
                                    .help(f.seenIn.joined(separator: "、"))
                            }
                        }
                        InterviewMarkdownView(text: f.answer.isEmpty ? "待补充" : f.answer)
                    }
                }
                let relatedIDs = question.raw.strings("related_ids").filter { id in
                    relatedQuestions.isEmpty || relatedQuestions.contains(where: { $0.id == id && !$0.isDeprecated })
                }
                if !relatedIDs.isEmpty {
                    let labels = relatedIDs.map { id in relatedQuestions.first { $0.id == id }?.displayID ?? id }
                    if let onOpenRelated {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("关联题：").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                            DQFlowLayout(spacing: 6, lineSpacing: 5) {
                                ForEach(labels, id: \.self) { label in
                                    Button(label) { onOpenRelated(label) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(DQStyle.accent)
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(DQStyle.soft, in: Capsule())
                                        .overlay(Capsule().strokeBorder(DQStyle.accent.opacity(0.28)))
                                        .help("在新标签页打开 \(label)")
                                }
                            }
                        }
                    } else {
                        Text("关联题：" + labels.joined(separator: "、"))
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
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

struct InterviewQuestionDetailPane: View {
    let question: InterviewQuestion
    @ObservedObject var store: InterviewStore
    var positionLabel: String? = nil
    var companySources: (name: String, sources: [String])? = nil
    @Binding var focusDetail: Bool
    var showFocusToggle: Bool = true
    var showEditActions: Bool = false
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onOpenRelated: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    store.perform { try store.setMemorizationBank([question.id], included: !store.memorizationBankIDs.contains(question.id)) }
                } label: {
                    Label(store.memorizationBankIDs.contains(question.id) ? "移出背诵" : "加入背诵",
                          systemImage: store.memorizationBankIDs.contains(question.id) ? "bookmark.fill" : "bookmark")
                        .lineLimit(1).fixedSize()
                }.buttonStyle(DQButtonStyle()).fixedSize().disabled(store.syncing)
                let isPinned = store.pinnedQuestionIDSet.contains(question.id)
                Button {
                    store.perform { try store.togglePinned(question) }
                } label: {
                    Label(isPinned ? "取消置顶" : "置顶",
                          systemImage: isPinned ? "pin.fill" : "pin")
                        .lineLimit(1).fixedSize()
                }.buttonStyle(DQButtonStyle()).fixedSize().disabled(store.syncing || store.busy)
                let isStarred = store.starredQuestionIDs.contains(question.id)
                Button {
                    store.perform { try store.toggleStarred(question) }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isStarred ? "star.fill" : "star")
                            .foregroundStyle(isStarred ? Color(red: 0.96, green: 0.66, blue: 0.12) : DQStyle.ink)
                        Text(isStarred ? "已标记" : "标记")
                    }
                    .lineLimit(1).fixedSize()
                }.buttonStyle(DQButtonStyle()).fixedSize().disabled(store.syncing || store.busy)
                if question.isAlgorithm,
                   let url = URL(string: question.leetcodeURL),
                   let scheme = url.scheme?.lowercased(),
                   ["http", "https"].contains(scheme),
                   !question.leetcodeURL.isEmpty {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("力扣原题", systemImage: "arrow.up.right.square")
                            .lineLimit(1).fixedSize()
                    }.buttonStyle(DQButtonStyle()).fixedSize()
                }
                Spacer(minLength: 4)
                if showEditActions {
                    if let onEdit {
                        Button("编辑此题", action: onEdit).buttonStyle(DQButtonStyle(prominent: true)).fixedSize().disabled(store.syncing)
                    }
                    if let onDelete {
                        Button(action: onDelete) { Image(systemName: "trash") }.buttonStyle(DQIconButtonStyle()).help("删除题目").disabled(store.syncing)
                    }
                }
                if showFocusToggle {
                    Button {
                        focusDetail.toggle()
                    } label: {
                        Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help(focusDetail ? "还原三栏视图" : "宽屏专注查看（支持上下键切题）")
                }
            }
            ScrollView {
                InterviewQuestionDetail(
                    question: question,
                    tag: store.tag,
                    relatedQuestions: store.questions,
                    positionLabel: positionLabel,
                    companySources: companySources,
                    store: store,
                    onOpenRelated: onOpenRelated
                )
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 14).padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(question.id)
    }
}

struct InterviewLibraryRootView: View {
    @ObservedObject var interview: InterviewStore
    let quota: QuotaStore
    var isVisible: Bool = true
    var body: some View {
        VStack(spacing: 0) {
            if interview.root == nil {
                InterviewEmptyState(icon: "books.vertical", title: "资料库暂不可用", detail: "请在设置中检查资料目录，或刷新重试。")
            } else {
                InterviewBankView(
                    store: interview,
                    quota: quota,
                    isVisible: isVisible,
                    openSettings: { quota.route = .settings },
                    onStartExternalInterviewExam: { ext in
                        interview.pendingExternalInterviewExam = ext
                        quota.route = .interview
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    case company
    case personalInterviews
    case externalInterviews
    case resumes
    case algorithms
    case hot100
    case group(String)
}

struct InterviewBankView: View {
    @ObservedObject var store: InterviewStore
    let quota: QuotaStore
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var noteWindows: QuickNoteWindowManager
    @EnvironmentObject private var detailWindows: InterviewDetailWindowManager
    var isVisible: Bool = true
    var openSettings: (() -> Void)? = nil
    var onStartExternalInterviewExam: ((ExternalInterview) -> Void)? = nil
    @State private var search = ""
    @State private var companyQuery = ""
    @State private var companyGroupFilter: String? = nil
    @State private var cachedCompanyResult: InterviewCompanyQueryResult? = nil
    @State private var cachedCompanyMatchesByID: [String: InterviewCompanyQuestionMatch] = [:]
    @State private var cachedCompanySections: [(group: InterviewBankGroup, items: [InterviewQuestion])] = []
    @State private var cachedParentCompanyCount = 0
    @State private var scope: LibraryScope
    @State private var selectedSubtopic: String? = nil
    @State private var expandedKnowledgeFamilies = Set<String>()
    @State private var memorizationOnly: Bool
    @State private var starredOnly = false
    @State private var algoSolvedFilter = "all"
    @State private var memorizationSection = "全部"
    @FocusState private var searchFocused: Bool

    init(
        store: InterviewStore,
        quota: QuotaStore,
        isVisible: Bool = true,
        openSettings: (() -> Void)? = nil,
        onStartExternalInterviewExam: ((ExternalInterview) -> Void)? = nil
    ) {
        self.store = store
        self.quota = quota
        self.isVisible = isVisible
        self.openSettings = openSettings
        self.onStartExternalInterviewExam = onStartExternalInterviewExam
        let defaultMemo = store.defaultLibraryMemorization
        _scope = State(initialValue: defaultMemo ? .memorization : .all)
        _memorizationOnly = State(initialValue: defaultMemo)
    }
    @State private var selected: String?
    @State private var selectedPersonalInterviewID: String?
    @State private var selectedExternalInterviewID: String?
    @State private var showPersonalImport = false
    @State private var personalImportPreviousID: String? = nil
    @State private var selectedResumeID: String?
    @State private var collapsedGroups = Set<String>()
    @State private var guide = false
    @State private var agentWorkspace = false
    @State private var agentWorkspaceTab: AgentBootstrapTab = .project
    @State private var registeringExperience = false
    @State private var registeringProject = false
    @State private var editing = false
    @State private var managingTopics = false
    @State private var showCodeTopPicker = false
    @State private var focusDetail = false
    @State private var categoryWidth: CGFloat? = nil
    @State private var listWidth: CGFloat? = nil
    @State private var categoryCollapsed = false
    @State private var listCollapsed = false
    @State private var detailCollapsed = false
    private typealias QuestionDraftDefaults = (section: String, project: String, experience: String, family: String?, topic: String)
    @State private var creatingQuestion = false
    @State private var createQuestionSeed: QuestionDraftDefaults? = nil
    @State private var editor: InterviewQuestion?
    @State private var deleting: InterviewQuestion?
    @State private var openTabs: [InterviewDetailTab] = []
    @State private var activeTab: InterviewDetailTab?
    @State private var docScrollPositions: [String: Double] = [:]
    @State private var lastReplacedTab: (index: Int, oldTab: InterviewDetailTab, newTab: InterviewDetailTab, at: Date)?
    @State private var keyboardNavScrollToken = 0
    @StateObject private var dockBridge = DetailTabDockBridge()
    @State private var draggingNavID: String?
    @State private var draggingNavSection: String?
    @State private var dropTargetNavID: String?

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
            let sorted = store.questions
                .filter { q in
                    guard q.isAlgorithm, let info = ranks[q.id] else { return false }
                    return limit == 0 || info.rank <= limit
                }
                .sorted { a, b in
                    let la = ranks[a.id]?.rank ?? Int.max
                    let lb = ranks[b.id]?.rank ?? Int.max
                    return la == lb ? a.id.localizedStandardCompare(b.id) == .orderedAscending : la < lb
                }
            return InterviewBankCatalog.applyingPinnedOrder(sorted, pinnedIDs: store.pinnedQuestionIDs)
        }
        return store.questions.filter { $0.isAlgorithm && ($0.codetopRank != nil || $0.hot100Rank == nil) }
    }
    private var hot100Questions: [InterviewQuestion] {
        store.questions.filter { $0.isAlgorithm && $0.hot100Rank != nil }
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
        return order.map { ($0, InterviewBankCatalog.applyingPinnedOrder(grouped[$0] ?? [], pinnedIDs: store.pinnedQuestionIDs)) }
    }
    private var groupCounts: [String: Int] {
        memorizationOnly ? store.cachedMemorizationGroupCounts : store.cachedGroupCounts
    }

    private var activeGroup: InterviewBankGroup? {
        if case .group(let id) = scope { return allGroups.first { $0.id == id } }
        return nil
    }

    private func subcategories(for group: InterviewBankGroup) -> [(name: String, count: Int, ids: Set<String>)] {
        guard group.section == "八股" else { return [] }
        let pool = baseQuestions.filter { self.group($0).id == group.id }
        var groupedIDs: [String: Set<String>] = [:]
        var canonicalByKey: [String: String] = [:]
        for q in pool {
            let sub = InterviewDocuments.topicSubcategory(q.topic, catalog: store.topicCatalog)
            let key = InterviewBankCatalog.topicKey(sub)
            let name = canonicalByKey[key] ?? sub
            canonicalByKey[key] = name
            groupedIDs[key, default: []].insert(q.id)
        }
        var result: [(name: String, count: Int, ids: Set<String>)] = []
        var seenKeys = Set<String>()
        for configured in store.topicCatalog[group.title] ?? [] {
            let key = InterviewBankCatalog.topicKey(configured)
            guard seenKeys.insert(key).inserted else { continue }
            let ids = groupedIDs[key] ?? []
            if !ids.isEmpty || (!memorizationOnly && editing) {
                result.append((name: configured, count: ids.count, ids: ids))
            }
        }
        for (key, ids) in groupedIDs where !seenKeys.contains(key) {
            result.append((name: canonicalByKey[key] ?? key, count: ids.count, ids: ids))
        }
        return result
    }

    private func allBankQuestionIDs(in group: InterviewBankGroup, subtopic: String) -> Set<String> {
        let targetKey = InterviewBankCatalog.topicKey(subtopic)
        return Set(
            store.bankQuestions(in: group)
                .filter { InterviewBankCatalog.topicKey(InterviewDocuments.topicSubcategory($0.topic, catalog: store.topicCatalog)) == targetKey }
                .map(\.id)
        )
    }

    private var companyResult: InterviewCompanyQueryResult? { cachedCompanyResult }
    private var companyMatchesByID: [String: InterviewCompanyQuestionMatch] { cachedCompanyMatchesByID }

    private var visibleCompanySections: [(group: InterviewBankGroup, items: [InterviewQuestion])] {
        let base = companyGroupFilter.map { gid in
            cachedCompanySections.filter { $0.group.id == gid }
        } ?? cachedCompanySections
        guard !search.isEmpty || starredOnly else { return base }
        return base.compactMap { sec in
            let filtered = sec.items.filter { matchesQuickFilters($0) && matchesSearch($0) }
            return filtered.isEmpty ? nil : (group: sec.group, items: filtered)
        }
    }

    private func recomputeCompanyState(for query: String? = nil) {
        let target = query ?? companyQuery
        let res = InterviewCompanyCatalog.query(target, questions: store.questions, personalInterviews: store.personalInterviews)
        cachedCompanyResult = res
        cachedCompanyMatchesByID = Dictionary(uniqueKeysWithValues: (res?.matches ?? []).map { ($0.question.id, $0) })
        if let res {
            let qs = res.matches.map(\.question)
            let grouped = Dictionary(grouping: qs, by: group)
            let ordered = InterviewBankCatalog.groups(qs, projects: store.projects, experiences: store.experiences, catalog: store.topicCatalog, groupOrder: store.groupOrder)
            cachedCompanySections = ordered.compactMap { g in
                guard let items = grouped[g], !items.isEmpty else { return nil }
                return (group: g, items: InterviewBankCatalog.applyingPinnedOrder(items, pinnedIDs: store.pinnedQuestionIDs))
            }
            if let f = companyGroupFilter, !cachedCompanySections.contains(where: { $0.group.id == f }) {
                companyGroupFilter = nil
            }
        } else {
            cachedCompanySections = []
            companyGroupFilter = nil
        }
        if let parent = res?.resolution.parentFamily {
            cachedParentCompanyCount = InterviewCompanyCatalog.query(parent.name, questions: store.questions, personalInterviews: store.personalInterviews)?.matches.count ?? 0
        } else {
            cachedParentCompanyCount = 0
        }
    }

    private func selectCompany(_ name: String) {
        companyQuery = name
        companyGroupFilter = nil
        selected = nil
        recomputeCompanyState(for: name)
    }

    private var scopedPool: [InterviewQuestion] {
        switch scope {
        case .all:
            return store.questions
        case .memorization:
            return store.memorizationBank.filter { memorizationSection == "全部" || $0.section == memorizationSection }
        case .company:
            if let gid = companyGroupFilter {
                return cachedCompanySections.first(where: { $0.group.id == gid })?.items ?? []
            }
            return cachedCompanyResult?.matches.map(\.question) ?? []
        case .personalInterviews, .externalInterviews, .resumes:
            return []
        case .algorithms:
            return codetopQuestions
        case .hot100:
            return hot100Questions
        case .group(let id):
            let inGroup = baseQuestions.filter { group($0).id == id }
            if let sub = selectedSubtopic, id.hasPrefix("八股:") {
                let targetKey = InterviewBankCatalog.topicKey(sub)
                return inGroup.filter {
                    InterviewBankCatalog.topicKey(InterviewDocuments.topicSubcategory($0.topic, catalog: store.topicCatalog)) == targetKey
                }
            }
            return inGroup
        }
    }

    private func matchesSearch(_ q: InterviewQuestion) -> Bool {
        guard !search.isEmpty else { return true }
        if q.displayID.localizedCaseInsensitiveContains(search)
            || q.title.localizedCaseInsensitiveContains(search)
            || q.topic.localizedCaseInsensitiveContains(search)
            || q.algorithmSet.localizedCaseInsensitiveContains(search)
            || q.codetopLabel.localizedCaseInsensitiveContains(search)
            || q.hot100Label.localizedCaseInsensitiveContains(search)
            || q.hot100Group.localizedCaseInsensitiveContains(search)
            || q.leetcodeID.localizedCaseInsensitiveContains(search)
            || q.difficulty.localizedCaseInsensitiveContains(search)
            || q.memorizationAnswer.localizedCaseInsensitiveContains(search)
            || q.answer.localizedCaseInsensitiveContains(search) {
            return true
        }
        if q.raw.strings("aliases").contains(where: { $0.localizedCaseInsensitiveContains(search) }) { return true }
        if q.solutions.contains(where: { $0.name.localizedCaseInsensitiveContains(search) || $0.note.localizedCaseInsensitiveContains(search) }) { return true }
        if q.practiceLinks.contains(where: {
            $0.entityName.localizedCaseInsensitiveContains(search)
                || $0.content.localizedCaseInsensitiveContains(search)
                || $0.oralHook.localizedCaseInsensitiveContains(search)
                || $0.questionIDs.contains(where: { $0.localizedCaseInsensitiveContains(search) })
        }) { return true }
        return q.followups.contains(where: { $0.question.localizedCaseInsensitiveContains(search) || $0.answer.localizedCaseInsensitiveContains(search) })
    }

    private func matchesQuickFilters(_ q: InterviewQuestion) -> Bool {
        if starredOnly && !store.starredQuestionIDs.contains(q.id) { return false }
        if (scope == .algorithms || scope == .hot100) && algoSolvedFilter != "all" {
            let solved = !q.solutions.isEmpty
            if algoSolvedFilter == "solved" && !solved { return false }
            if algoSolvedFilter == "unsolved" && solved { return false }
        }
        return true
    }

    private var rows: [InterviewQuestion] {
        scopedPool.filter { matchesQuickFilters($0) && matchesSearch($0) }
    }

    private var globalSearchMatchCount: Int {
        guard !search.isEmpty, scope != .all, scope != .personalInterviews, scope != .externalInterviews, scope != .resumes else { return 0 }
        return store.questions.filter(matchesSearch).count
    }

    private var groupPositions: [String: (index: Int, total: Int)] {
        if scope == .company {
            var result: [String: (index: Int, total: Int)] = [:]
            for sec in visibleCompanySections {
                for (offset, q) in sec.items.enumerated() {
                    result[q.id] = (offset + 1, sec.items.count)
                }
            }
            return result
        }
        if !memorizationOnly && selectedSubtopic == nil {
            if case .all = scope { return store.cachedGroupPositions }
            if case .group = scope { return store.cachedGroupPositions }
        }
        var result: [String: (index: Int, total: Int)] = [:]
        for (g, items) in Dictionary(grouping: scopedPool, by: group) {
            let ranked = InterviewBankCatalog.ranked(items, customOrder: store.questionOrder[g.id] ?? [], pinnedIDs: store.pinnedQuestionIDs)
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
        case .company:
            if let r = companyResult {
                "\(r.resolution.displayName) · 公司题单"
            } else {
                "公司题单"
            }
        case .personalInterviews: "个人面经"
        case .externalInterviews: "外部面经"
        case .resumes: "个人简历"
        case .algorithms:
            if let company = store.selectedCodeTopCompany {
                "CodeTop · \(company.name)"
            } else {
                "CodeTop 算法"
            }
        case .hot100: "LeetCode Hot 100"
        case .group(let id):
            (memorizationOnly ? "背诵 · " : "")
                + (allGroups.first(where: { $0.id == id })?.title ?? "题库")
                + (id.hasPrefix("八股:") ? (selectedSubtopic.map { " · \($0)" } ?? "") : "")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeader
            Rectangle().fill(DQStyle.line).frame(height: 1).padding(.horizontal, 22)
            statusBanner
            if store.questions.isEmpty && scope != .algorithms && scope != .hot100 && scope != .personalInterviews && scope != .externalInterviews && scope != .resumes {
                VStack(spacing: 16) {
                    InterviewEmptyState(icon: "books.vertical", title: "从你的第一篇面经开始", detail: "导入面经，或从左侧引入 CodeTop / Hot 100 算法题。")
                    HStack(spacing: 10) {
                        Button("导入第一场面经") { guide = true }.buttonStyle(DQButtonStyle(prominent: true))
                        Button("引入 CodeTop") { scope = .algorithms }.buttonStyle(DQButtonStyle())
                        Button("引入 Hot 100") { scope = .hot100 }.buttonStyle(DQButtonStyle())
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ThreePaneSplitView(
                    leftWidth: $categoryWidth,
                    middleWidth: $listWidth,
                    leftCollapsed: $categoryCollapsed,
                    middleCollapsed: $listCollapsed,
                    rightCollapsed: $detailCollapsed,
                    fullRight: focusDetail,
                    leftTitle: "分类",
                    middleTitle: (scope == .personalInterviews || scope == .externalInterviews) ? "面经" : (scope == .resumes ? "简历" : "题目"),
                    rightTitle: {
                        if case .resume = activeTab { return "预览" }
                        return "详情"
                    }()
                ) {
                    categoryNavigator
                } middle: {
                    if scope == .personalInterviews {
                        PersonalInterviewListColumn(
                            interviews: store.personalInterviews,
                            categories: store.personalInterviewCategories,
                            questionsByID: store.cachedQuestionsByID,
                            selectedID: Binding(
                                get: {
                                    if case .personalInterview(let pid) = activeTab { return pid }
                                    return nil
                                },
                                set: { selectPersonalInterviewFromList($0) }
                            ),
                            search: $search,
                            openImport: {
                                personalImportPreviousID = nil
                                showPersonalImport = true
                            },
                            onOpenInNewTab: { id in
                                openTabInNewTab(.personalInterview(id))
                            },
                            onAddCategory: { name in
                                store.perform { try store.addPersonalInterviewCategory(name) }
                            },
                            onRenameCategory: { oldName, newName in
                                store.perform { try store.renamePersonalInterviewCategory(from: oldName, to: newName) }
                            },
                            onDeleteCategory: { name in
                                store.perform { try store.deletePersonalInterviewCategory(name) }
                            },
                            onMoveCategory: { interview, cat in
                                store.perform { try store.updatePersonalInterviewCategory(interview, category: cat) }
                            },
                            onCollapse: canCollapseMiddle ? { listCollapsed = true } : nil
                        )
                    } else if scope == .externalInterviews {
                        ExternalInterviewListColumn(
                            interviews: store.externalInterviews,
                            questionsByID: store.cachedQuestionsByID,
                            selectedID: Binding(
                                get: {
                                    if case .externalInterview(let eid) = activeTab { return eid }
                                    return nil
                                },
                                set: { selectExternalInterviewFromList($0) }
                            ),
                            search: $search,
                            onOpenInNewTab: { id in
                                openTabInNewTab(.externalInterview(id))
                            },
                            onAdjustPracticeCount: { id, delta in
                                store.perform { _ = try store.adjustExternalInterviewPracticeCount(id: id, delta: delta) }
                            },
                            onCollapse: canCollapseMiddle ? { listCollapsed = true } : nil
                        )
                    } else if scope == .resumes {
                        InterviewResumeListColumn(
                            store: store,
                            selectedID: Binding(
                                get: {
                                    if case .resume(let rid) = activeTab { return rid }
                                    return nil
                                },
                                set: { selectResumeFromList($0) }
                            ),
                            search: $search,
                            onOpenInNewTab: { id in
                                openTabInNewTab(.resume(id))
                            },
                            onCollapse: canCollapseMiddle ? { listCollapsed = true } : nil
                        )
                    } else {
                        questionColumn
                    }
                } right: {
                    detailColumn
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            FocusModeKeyMonitor(
                active: isVisible,
                enabled: canNavigateQuestionsByKeyboard,
                onMove: moveQuestionInFocusMode,
                onEscape: focusDetail ? { focusDetail = false } : nil,
                onFind: {
                    if case .projectDoc(let id) = activeTab {
                        NotificationCenter.default.post(name: .way2offerFindInDoc, object: id)
                    } else if case .experienceDoc(let id) = activeTab {
                        NotificationCenter.default.post(name: .way2offerFindInDoc, object: "exp:" + id)
                    } else {
                        searchFocused = true
                    }
                },
                onCloseTab: activeTab.map { tab in { closeTab(tab) } },
                onNewQuestion: {
                    guard !store.syncing && !store.busy else { return }
                    creatingQuestion = true
                },
                onRefresh: { store.refresh() }
            )
            .frame(width: 0, height: 0)
        )
        .sheet(isPresented: $guide) {
            InterviewImportGuide(store: store, openPersonalImport: {
                personalImportPreviousID = nil
                showPersonalImport = true
            })
        }
        .sheet(isPresented: $showPersonalImport, onDismiss: { personalImportPreviousID = nil }) {
            PersonalInterviewImportSheet(store: store, initialPreviousInterviewID: personalImportPreviousID) { created in
                scope = .personalInterviews
                selectedPersonalInterviewID = created.id
                openInNewTab(.personalInterview(created.id))
            }
        }
        .sheet(isPresented: $agentWorkspace) {
            InterviewAgentWorkspaceSheet(store: store, initialTab: agentWorkspaceTab)
        }
        .sheet(isPresented: $registeringExperience) {
            InterviewExperienceRegistrationSheet(store: store)
        }
        .sheet(isPresented: $registeringProject) {
            InterviewProjectRegistrationSheet(store: store)
        }
        .sheet(isPresented: $managingTopics) { InterviewTopicManager(store: store) }
        .sheet(isPresented: $creatingQuestion, onDismiss: { createQuestionSeed = nil }) {
            let defaults = createQuestionSeed ?? newQuestionDefaults
            InterviewQuestionEditor(
                store: store,
                initialSection: defaults.section,
                initialProject: defaults.project,
                initialExperience: defaults.experience,
                initialFamily: defaults.family,
                initialTopic: defaults.topic,
                initialAddToMemorization: memorizationOnly && scope != .algorithms && scope != .hot100,
                onCreated: { newID in
                    openInNewTab(.question(newID))
                },
                onOpenExisting: { existingID in
                    openInNewTab(.question(existingID))
                }
            )
        }
        .sheet(item: $editor) { question in InterviewQuestionEditor(store: store, question: question) }
        .confirmationDialog("删除这道题？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            if let q = deleting { Button("删除题目", role: .destructive) { store.perform { try store.deleteQuestion(q) }; deleting = nil } }
        } message: { Text("删除前会备份题库，同时从背诵库和同步目录移除。正在面试中使用的题目不能删除，历史快照仍保留。") }
        .onChange(of: store.reloadRevision) { _, _ in
            if case .group(let id) = scope, !allGroups.contains(where: { $0.id == id }) {
                scope = memorizationOnly ? .memorization : .all
                selectedSubtopic = nil
            } else if let g = activeGroup, let sub = selectedSubtopic,
                      !subcategories(for: g).contains(where: { InterviewBankCatalog.topicKey($0.name) == InterviewBankCatalog.topicKey(sub) }) {
                selectedSubtopic = nil
            }
            pruneInvalidTabs()
            recomputeCompanyState()
        }
        .onChange(of: store.projectDocs.documents.map(\.id)) { _, _ in
            pruneInvalidTabs()
        }
        .onChange(of: store.experienceDocs.documents.map(\.id)) { _, _ in
            pruneInvalidTabs()
        }
        .onChange(of: store.personalInterviews.map(\.id)) { _, _ in
            pruneInvalidTabs()
        }
        .onChange(of: store.externalInterviews.map(\.id)) { _, _ in
            pruneInvalidTabs()
        }
        .onChange(of: store.resumes.map(\.id)) { _, _ in
            pruneInvalidTabs()
        }
        .onChange(of: search) { _, _ in collapsedGroups.removeAll() }
        .onChange(of: companyQuery) { _, newValue in
            companyGroupFilter = nil
            recomputeCompanyState(for: newValue)
        }
        .onChange(of: store.pendingPersonalInterviewID) { _, _ in
            consumePendingPersonalInterview()
        }
        .onChange(of: store.defaultLibraryMemorization) { _, enabled in
            if !isVisible {
                scope = enabled ? .memorization : .all
                memorizationOnly = enabled
                selected = nil
            }
        }
        .onChange(of: isVisible) { _, visible in
            dockBridge.isLibraryVisible = visible
        }
        .onChange(of: detailCollapsed) { _, collapsed in
            dockBridge.isDetailCollapsed = collapsed
        }
        .onChange(of: openTabs) { _, tabs in
            dockBridge.openTabsSnapshot = tabs
        }
        .onAppear {
            dockBridge.isLibraryVisible = isVisible
            dockBridge.isDetailCollapsed = detailCollapsed
            dockBridge.openTabsSnapshot = openTabs
            let bridge = dockBridge
            detailWindows.dockTarget = InterviewDetailDockTarget(
                dockZoneScreenRect: { [weak bridge] in bridge?.dockZoneScreenRect() },
                insertionIndex: { [weak bridge] point in bridge?.insertionIndex(for: point) ?? 0 },
                onDock: { tab, idx, scrollY in
                    dockBackTab(tab, insertIndex: idx, scrollY: scrollY)
                }
            )
            if !companyQuery.isEmpty { recomputeCompanyState() }
            consumePendingPersonalInterview()
        }
    }

    private func consumePendingPersonalInterview() {
        guard let pending = store.pendingPersonalInterviewID else { return }
        scope = .personalInterviews
        selectedPersonalInterviewID = pending
        openInNewTab(.personalInterview(pending))
        listCollapsed = false
        detailCollapsed = false
        store.pendingPersonalInterviewID = nil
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
            .help(
                store.externalInterviews.isEmpty
                    ? "按题库中的唯一面经来源统计，同一场重复导入不重复计数。"
                    : "包含个人面经（\(store.personalInterviews.count) 场）与外部面经（\(store.externalInterviews.count) 场）。"
            )
        }
        let searchBox = HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            TextField("搜索题号、题干、别名或解法", text: $search)
                .textFieldStyle(.plain).font(.system(size: 12.5))
                .focused($searchFocused)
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
            Button {
                agentWorkspaceTab = .project
                agentWorkspace = true
            } label: {
                Label("建库与 Skill", systemImage: "sparkles")
            }
            .buttonStyle(DQButtonStyle())
            .fixedSize()
            .help("项目建库、实习/正职建库、八股建库与优化、内置 Skill 管理")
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
                        .dqHorizontalMouseScroll()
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

    @ViewBuilder
    private func draggableGroupNavRows(_ list: [InterviewBankGroup], sectionKey: String, icon: String) -> some View {
        let ids = list.map(\.id)
        let canDrag = editing && list.count > 1 && !store.syncing && !store.busy
        let showControls = editing && list.count > 1
        ForEach(Array(list.enumerated()), id: \.element.id) { idx, g in
            HStack(spacing: 2) {
                navRow(
                    title: g.title,
                    icon: icon,
                    count: groupCounts[g.id] ?? 0,
                    target: .group(g.id),
                    groupForMenu: g,
                    useTapGesture: canDrag,
                    showDragGrip: showControls
                )
                if showControls {
                    groupReorderControls(g, index: idx, in: list)
                }
            }
            .dragReorderable(
                enabled: canDrag,
                id: g.id,
                section: sectionKey,
                orderedIDs: ids,
                draggingID: $draggingNavID,
                draggingSection: $draggingNavSection,
                dropTargetID: $dropTargetNavID
            ) { nextIDs in
                guard !store.syncing, !store.busy else { return }
                store.perform { try store.saveGroupOrder(nextIDs) }
            }
        }
    }

    @ViewBuilder
    private func draggableKnowledgeGroupNavRows(_ list: [InterviewBankGroup]) -> some View {
        let ids = list.map(\.id)
        let canDrag = editing && list.count > 1 && !store.syncing && !store.busy
        let showControls = editing && list.count > 1
        ForEach(Array(list.enumerated()), id: \.element.id) { idx, g in
            let subs = subcategories(for: g)
            let isExpanded = expandedKnowledgeFamilies.contains(g.id)
            let isFamilyActive = scope == .group(g.id)
            let isFamilyExactSelected = isFamilyActive && selectedSubtopic == nil
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 2) {
                    if !subs.isEmpty {
                        Button {
                            if isExpanded {
                                expandedKnowledgeFamilies.remove(g.id)
                            } else {
                                expandedKnowledgeFamilies.insert(g.id)
                            }
                        } label: {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                                .frame(width: 14, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(isExpanded ? "收起小类" : "展开小类")
                    } else {
                        Color.clear.frame(width: 14, height: 1)
                    }
                    navRow(
                        title: g.title,
                        icon: "folder",
                        count: groupCounts[g.id] ?? 0,
                        target: .group(g.id),
                        groupForMenu: g,
                        activeTint: isFamilyActive && selectedSubtopic != nil,
                        isSelectedOverride: isFamilyExactSelected,
                        useTapGesture: canDrag,
                        showDragGrip: showControls
                    )
                    if showControls {
                        groupReorderControls(g, index: idx, in: list)
                    }
                }
                if isExpanded && !subs.isEmpty {
                    ForEach(subs, id: \.name) { sub in
                        let isSubSelected = isFamilyActive && selectedSubtopic.map { InterviewBankCatalog.topicKey($0) == InterviewBankCatalog.topicKey(sub.name) } == true
                        let subBankIDs = allBankQuestionIDs(in: g, subtopic: sub.name)
                        Button {
                            scope = .group(g.id)
                            selectedSubtopic = sub.name
                            selected = nil
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(isSubSelected ? DQStyle.accent : DQStyle.secondary.opacity(0.45))
                                    .frame(width: 4.5, height: 4.5)
                                Text(sub.name)
                                    .font(.system(size: 12, weight: isSubSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 2)
                                Text("\(sub.count)")
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(isSubSelected ? DQStyle.accent : DQStyle.secondary)
                            }
                            .padding(.leading, 26).padding(.trailing, 8).padding(.vertical, 5.5)
                            .foregroundStyle(isSubSelected ? DQStyle.accent : DQStyle.ink.opacity(0.9))
                            .background(RoundedRectangle(cornerRadius: 6).fill(isSubSelected ? DQStyle.soft : .clear))
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !subBankIDs.isEmpty {
                                Button("将本小类全部加入背诵题库") {
                                    store.perform { try store.setMemorizationBank(subBankIDs, included: true) }
                                }
                                Button("移出本小类所有背诵题目") {
                                    store.perform { try store.setMemorizationBank(subBankIDs, included: false) }
                                }
                            }
                        }
                    }
                }
            }
            .dragReorderable(
                enabled: canDrag,
                id: g.id,
                section: "nav-bg",
                orderedIDs: ids,
                draggingID: $draggingNavID,
                draggingSection: $draggingNavSection,
                dropTargetID: $dropTargetNavID
            ) { nextIDs in
                guard !store.syncing, !store.busy else { return }
                store.perform { try store.saveGroupOrder(nextIDs) }
            }
        }
    }

    private var categoryNavigator: some View {
        let expDocs = store.experienceDocs.documents
        let expDocIDs = expDocs.map(\.id)
        let canDragExpDocs = editing && expDocs.count > 1 && !store.syncing && !store.busy
        let projDocs = store.projectDocs.documents
        let projDocIDs = projDocs.map(\.id)
        let canDragProjDocs = editing && projDocs.count > 1 && !store.syncing && !store.busy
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
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    navRow(title: "全部题目", icon: "books.vertical", count: store.questions.count, target: .all)
                    navRow(title: "背诵题库", icon: memorizationOnly ? "bookmark.fill" : "bookmark", count: store.memorizationBank.count, target: .memorization, activeTint: memorizationOnly)
                    let companyTitle = companyResult.map { "公司题单 · \($0.resolution.displayName)" } ?? "公司题单"
                    let companyCount = companyResult?.matches.count ?? store.cachedAvailableCompanies.count
                    let companyBookmarkIDs = companyResult.map { Set($0.matches.map(\.question.id)) }
                    navRow(
                        title: companyTitle,
                        icon: "building.2",
                        count: companyCount,
                        target: .company,
                        bookmarkIDsForMenu: (companyBookmarkIDs?.isEmpty == false) ? companyBookmarkIDs : nil
                    )
                    navRow(title: "个人面经", icon: "person.text.rectangle", count: store.personalInterviews.count, target: .personalInterviews)
                    navRow(title: "外部面经", icon: "doc.text.magnifyingglass", count: store.externalInterviews.count, target: .externalInterviews)
                    navRow(title: "个人简历", icon: "doc.text", count: store.resumes.count, target: .resumes)

                    HStack(spacing: 4) {
                        navSectionHeader(memorizationOnly ? "背诵 · 实习/正职" : "实习/正职", count: experienceGroups.count)
                        Spacer()
                        Button {
                            registeringExperience = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("登记实习/正职并初始化素材工作区")
                        Button {
                            agentWorkspaceTab = .experience
                            agentWorkspace = true
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("打开实习/正职建库与复盘 Skill")
                        .padding(.trailing, 6)
                    }
                    .padding(.top, 10)
                    if !experienceGroups.isEmpty {
                        draggableGroupNavRows(experienceGroups, sectionKey: "nav-exp", icon: "briefcase")
                    } else if !memorizationOnly {
                        Button {
                            if store.experiences.isEmpty {
                                registeringExperience = true
                            } else {
                                agentWorkspaceTab = .experience
                                agentWorkspace = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.experiences.isEmpty ? "plus.circle" : "sparkles")
                                    .font(.system(size: 11.5))
                                Text(store.experiences.isEmpty ? "登记 / 初始化实习正职…" : "AI 生成实习复盘与题库…")
                                    .font(.system(size: 11.5))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if !expDocs.isEmpty || !store.experiences.isEmpty {
                        HStack(spacing: 4) {
                            navSectionHeader("实习/正职文档", count: expDocs.count)
                            Spacer()
                            Button {
                                agentWorkspaceTab = .experience
                                agentWorkspace = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(DQStyle.secondary)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("添加或生成实习/正职全景复盘文档")
                            .padding(.trailing, 6)
                        }
                        .padding(.top, 10)
                        ForEach(expDocs) { doc in
                            experienceDocNavRow(doc, showDragGrip: editing && expDocs.count > 1)
                                .dragReorderable(
                                    enabled: canDragExpDocs,
                                    id: doc.id,
                                    section: "nav-exp-docs",
                                    orderedIDs: expDocIDs,
                                    draggingID: $draggingNavID,
                                    draggingSection: $draggingNavSection,
                                    dropTargetID: $dropTargetNavID
                                ) { nextIDs in
                                    store.perform { try store.reorderExperienceDocs(nextIDs) }
                                }
                        }
                    }

                    HStack(spacing: 4) {
                        navSectionHeader(memorizationOnly ? "背诵 · 项目" : "项目", count: projectGroups.count)
                        Spacer()
                        Button {
                            registeringProject = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("登记项目源码目录")
                        Button {
                            agentWorkspaceTab = .project
                            agentWorkspace = true
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("打开项目源码建库 Skill")
                        .padding(.trailing, 6)
                    }
                    .padding(.top, 10)
                    if !projectGroups.isEmpty {
                        draggableGroupNavRows(projectGroups, sectionKey: "nav-proj", icon: "cube")
                    } else if !memorizationOnly {
                        Button {
                            if store.projects.isEmpty {
                                registeringProject = true
                            } else {
                                agentWorkspaceTab = .project
                                agentWorkspace = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.projects.isEmpty ? "plus.circle" : "sparkles")
                                    .font(.system(size: 11.5))
                                Text(store.projects.isEmpty ? "登记项目…" : "AI 生成项目文档与题库…")
                                    .font(.system(size: 11.5))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if !projDocs.isEmpty || !store.projects.isEmpty {
                        HStack(spacing: 4) {
                            navSectionHeader("项目文档", count: projDocs.count)
                            Spacer()
                            Button {
                                agentWorkspaceTab = .project
                                agentWorkspace = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(DQStyle.secondary)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("添加或生成项目全景学习文档")
                            .padding(.trailing, 6)
                        }
                        .padding(.top, 10)
                        ForEach(projDocs) { doc in
                            projectDocNavRow(doc, showDragGrip: editing && projDocs.count > 1)
                                .dragReorderable(
                                    enabled: canDragProjDocs,
                                    id: doc.id,
                                    section: "nav-proj-docs",
                                    orderedIDs: projDocIDs,
                                    draggingID: $draggingNavID,
                                    draggingSection: $draggingNavSection,
                                    dropTargetID: $dropTargetNavID
                                ) { nextIDs in
                                    store.perform { try store.reorderProjectDocs(nextIDs) }
                                }
                        }
                    }

                    if !knowledgeGroups.isEmpty {
                        HStack {
                            navSectionHeader(memorizationOnly ? "背诵 · 八股" : "八股", count: knowledgeGroups.count)
                            Spacer()
                            if editing {
                                Button("管理") { managingTopics = true }
                                    .buttonStyle(.plain).font(.system(size: 10.5)).foregroundStyle(DQStyle.accent)
                                    .padding(.trailing, 8)
                            }
                        }
                        .padding(.top, 10)
                        draggableKnowledgeGroupNavRows(knowledgeGroups)
                    }

                    navSectionHeader("算法", count: nil)
                        .padding(.top, 10)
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
                    let allHot100IDs = Set(hot100Questions.map(\.id))
                    navRow(
                        title: "LeetCode Hot 100",
                        icon: "flame",
                        count: hot100Questions.count,
                        target: .hot100,
                        bookmarkIDsForMenu: allHot100IDs.isEmpty ? nil : allHot100IDs
                    )
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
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

    private func selectNavTarget(_ target: LibraryScope) {
        switch target {
        case .all:
            memorizationOnly = false
        case .memorization:
            memorizationOnly = true
        case .personalInterviews:
            if case .personalInterview = activeTab {
                break
            } else if let targetID = selectedPersonalInterviewID ?? store.personalInterviews.first?.id {
                selectedPersonalInterviewID = targetID
                openInNewTab(.personalInterview(targetID))
            }
        case .externalInterviews:
            if case .externalInterview = activeTab {
                break
            } else if let targetID = selectedExternalInterviewID ?? store.externalInterviews.first?.id {
                selectedExternalInterviewID = targetID
                openInNewTab(.externalInterview(targetID))
            }
        case .resumes:
            if case .resume = activeTab {
                break
            } else if let targetID = selectedResumeID ?? store.resumes.first?.id {
                selectedResumeID = targetID
                openInNewTab(.resume(targetID))
            }
        case .company, .algorithms, .hot100, .group:
            break
        }
        scope = target
        selectedSubtopic = nil
        selected = nil
    }

    private func navRow(
        title: String,
        icon: String,
        count: Int,
        target: LibraryScope,
        groupForMenu: InterviewBankGroup? = nil,
        bookmarkIDsForMenu: Set<String>? = nil,
        activeTint: Bool = false,
        isSelectedOverride: Bool? = nil,
        useTapGesture: Bool = false,
        showDragGrip: Bool = false
    ) -> some View {
        let isSelected = isSelectedOverride ?? (scope == target)
        let rowContent = HStack(spacing: 6) {
            if showDragGrip {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(DQStyle.secondary.opacity(0.6))
                    .frame(width: 11)
                    .help("拖动调整分类顺序")
            }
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

        return Group {
            if useTapGesture {
                rowContent
                    .onTapGesture { selectNavTarget(target) }
                    .accessibilityAddTraits(.isButton)
            } else {
                Button { selectNavTarget(target) } label: { rowContent }
                    .buttonStyle(.plain)
            }
        }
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
            if scope == .algorithms && codetopQuestions.isEmpty {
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
            } else if scope == .hot100 && hot100Questions.isEmpty {
                VStack(spacing: 14) {
                    InterviewEmptyState(icon: "flame", title: "LeetCode Hot 100", detail: "力扣热题 100，按 17 个专题分组。")
                    Button("一键引入 Hot 100") { store.perform { try store.setHot100Enabled(true) } }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .disabled(store.syncing || store.busy || store.updatingHot100)
                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if scope == .memorization && store.memorizationBank.isEmpty {
                InterviewEmptyState(icon: "bookmark", title: "背诵题库还是空的", detail: "在题目详情加入，或右键左侧分类整类加入。")
            } else if scope == .company && companyQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                companyOverviewList
            } else if scope == .company && rows.isEmpty {
                VStack(spacing: 12) {
                    InterviewEmptyState(
                        icon: "building.2",
                        title: search.isEmpty ? "未找到「\(companyQuery.trimmingCharacters(in: .whitespacesAndNewlines))」的关联题" : "当前公司题单无匹配搜索结果",
                        detail: search.isEmpty ? "可尝试输入简称（如 腾讯、字节、美团），或从上方下拉菜单选择已有公司。" : ""
                    )
                    if let parent = companyResult?.resolution.parentFamily, cachedParentCompanyCount > 0 {
                        Button("查看所属「\(parent.name)」系（\(cachedParentCompanyCount) 题）") {
                            selectCompany(parent.name)
                        }
                        .buttonStyle(DQButtonStyle(prominent: true))
                    }
                    if globalSearchMatchCount > 0 {
                        Button("在全部题库中查看（\(globalSearchMatchCount) 题）") {
                            memorizationOnly = false
                            scope = .all
                        }
                        .buttonStyle(DQButtonStyle())
                    }
                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var companyOverviewList: some View {
        Group {
            if store.cachedAvailableCompanies.isEmpty {
                InterviewEmptyState(
                    icon: "building.2",
                    title: "暂无可按公司汇总的面经来源",
                    detail: "导入带公司名称的面经后，即可在此按公司查看专属关联题单。"
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        Text("点击公司进入专属题单，或在上方输入任意公司名查询（自动汇总关联子公司与事业群）")
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 4).padding(.bottom, 2)
                        ForEach(store.cachedAvailableCompanies) { item in
                            Button {
                                selectCompany(item.name)
                            } label: {
                                HStack(alignment: .center, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(DQStyle.ink)
                                        if !item.relatedSummary.isEmpty {
                                            Text("含 \(item.relatedSummary)")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(DQStyle.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("\(item.questionCount) 题")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(DQStyle.accent)
                                            .monospacedDigit()
                                        Text("\(item.sourceCount) 场面经")
                                            .font(.system(size: 10))
                                            .foregroundStyle(DQStyle.secondary)
                                            .monospacedDigit()
                                    }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                }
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
                        if scope == .company, companyResult == nil {
                            Text("\(store.cachedAvailableCompanies.count) 家公司").font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit().lineLimit(1).fixedSize()
                        } else {
                            Text("\(rows.count) 题").font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit().lineLimit(1).fixedSize()
                        }
                    }
                    if scope == .company, let res = companyResult {
                        let summary = res.resolution.family.flatMap { $0.relatedSummary.isEmpty ? nil : "含 \($0.relatedSummary) · " } ?? ""
                        Text("\(summary)命中 \(res.uniqueSourceCount) 场面经")
                            .font(.system(size: 10))
                            .foregroundStyle(DQStyle.secondary)
                            .lineLimit(1)
                    } else if scope == .algorithms {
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
            let customOrderGroup: InterviewBankGroup? = {
                if let g = activeGroup, !(store.questionOrder[g.id] ?? []).isEmpty { return g }
                if scope == .algorithms, store.selectedCodeTopCompany == nil,
                   let algoGroup = store.cachedBankGroups.first(where: { $0.section == "算法" }),
                   !(store.questionOrder[algoGroup.id] ?? []).isEmpty {
                    return algoGroup
                }
                return nil
            }()
            if !store.starredQuestionIDs.isEmpty || starredOnly || (memorizationOnly && activeGroup != nil) || customOrderGroup != nil || scope == .algorithms || scope == .hot100 {
                DQFlowLayout(spacing: 6, lineSpacing: 5) {
                    if memorizationOnly && activeGroup != nil {
                        Button {
                            memorizationOnly = false
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "bookmark.fill").font(.system(size: 9.5))
                                Text("仅看背诵库")
                                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                            }
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.soft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("点击切回全部题库范围")
                    }
                    if let g = customOrderGroup {
                        Button {
                            store.perform { try store.resetQuestionOrder(in: g) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.arrow.down").font(.system(size: 9))
                                Text("手动排序")
                                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                            }
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.soft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.syncing || store.busy)
                        .help("本组当前使用手动题序，点击恢复默认排序")
                    }
                    if !store.starredQuestionIDs.isEmpty || starredOnly {
                        Button {
                            starredOnly.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: starredOnly ? "star.fill" : "star").font(.system(size: 9.5))
                                Text("已标记")
                            }
                            .font(.system(size: 10.5, weight: starredOnly ? .semibold : .medium))
                            .foregroundStyle(starredOnly ? Color.orange : DQStyle.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(starredOnly ? Color.orange.opacity(0.14) : DQStyle.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(starredOnly ? Color.orange.opacity(0.35) : DQStyle.line))
                        }
                        .buttonStyle(.plain)
                        .help("仅显示已标星题目")
                    }
                    if scope == .algorithms || scope == .hot100 {
                        HStack(spacing: 2) {
                            ForEach([("all", "全部"), ("solved", "已有解法"), ("unsolved", "未做")], id: \.0) { key, label in
                                let on = algoSolvedFilter == key
                                Button(label) { algoSolvedFilter = key }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                                    .foregroundStyle(on ? DQStyle.accent : DQStyle.secondary)
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(on ? DQStyle.soft : Color.clear, in: Capsule())
                            }
                        }
                        .padding(2)
                        .background(DQStyle.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(DQStyle.line))
                    }
                }
            }
            if scope == .company {
                companyFilterBar
            } else if scope == .algorithms {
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
                    } else {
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
                    let activeSub = g.section == "八股" ? selectedSubtopic : nil
                    let ids: Set<String> = if let sub = activeSub {
                        allBankQuestionIDs(in: g, subtopic: sub)
                    } else {
                        Set(store.bankQuestions(in: g).map(\.id))
                    }
                    let allBookmarked = !ids.isEmpty && ids.isSubset(of: store.memorizationBankIDs)
                    Button {
                        store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
                    } label: {
                        Label(
                            allBookmarked ? "移出背诵" : (activeSub != nil ? "本小类背诵" : "全类背诵"),
                            systemImage: allBookmarked ? "bookmark.slash" : "bookmark.fill"
                        )
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1).fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .disabled(store.syncing)
                    Spacer(minLength: 0)
                }
                if g.section == "八股" {
                    let subs = subcategories(for: g)
                    if !subs.isEmpty {
                        DQFlowLayout(spacing: 5, lineSpacing: 5) {
                            let allOn = selectedSubtopic == nil
                            Button {
                                selectedSubtopic = nil
                                selected = nil
                            } label: {
                                Text("全部 \(groupCounts[g.id] ?? 0)")
                                    .font(.system(size: 10.5, weight: allOn ? .semibold : .regular))
                                    .monospacedDigit()
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .foregroundStyle(allOn ? DQStyle.accent : DQStyle.secondary)
                                    .background(Capsule().fill(allOn ? DQStyle.soft : DQStyle.track))
                            }
                            .buttonStyle(.plain)
                            ForEach(subs, id: \.name) { sub in
                                let on = selectedSubtopic.map { InterviewBankCatalog.topicKey($0) == InterviewBankCatalog.topicKey(sub.name) } == true
                                Button {
                                    selectedSubtopic = on ? nil : sub.name
                                    expandedKnowledgeFamilies.insert(g.id)
                                    selected = nil
                                } label: {
                                    Text("\(sub.name) \(sub.count)")
                                        .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                                        .monospacedDigit()
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .foregroundStyle(on ? DQStyle.accent : DQStyle.secondary)
                                        .background(Capsule().fill(on ? DQStyle.soft : DQStyle.track))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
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

    private var companyFilterBar: some View {
        let activeCategoryTitle = companyGroupFilter.flatMap { gid in
            cachedCompanySections.first(where: { $0.group.id == gid })?.group.title
        }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Menu {
                    Button {
                        selectCompany("")
                    } label: {
                        if companyQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Label("全部公司总览", systemImage: "checkmark")
                        } else {
                            Text("全部公司总览")
                        }
                    }
                    if !store.cachedAvailableCompanies.isEmpty {
                        Divider()
                        ForEach(store.cachedAvailableCompanies) { item in
                            Button {
                                selectCompany(item.name)
                            } label: {
                                let label = "\(item.name)（\(item.questionCount)题 · \(item.sourceCount)场）"
                                if companyResult?.resolution.displayName == item.name {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "building.2").font(.system(size: 10.5))
                        Text(companyResult?.resolution.displayName ?? "选择公司")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(companyResult != nil ? DQStyle.accent : DQStyle.ink)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(companyResult != nil ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(companyResult != nil ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("从题库已识别公司中选择")

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                    TextField("输入公司名，如 腾讯、腾娱…", text: $companyQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                    if !companyQuery.isEmpty {
                        Button { selectCompany("") } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DQStyle.secondary)
                        .accessibilityLabel("清除公司筛选")
                    }
                }
                .padding(.horizontal, 8).frame(height: 26)
                .dqCard(radius: 7)
            }

            if let res = companyResult, !rows.isEmpty || res.resolution.parentFamily != nil || cachedCompanySections.count > 1 {
                DQFlowLayout(spacing: 6, lineSpacing: 6) {
                    if cachedCompanySections.count > 1 {
                        Menu {
                            Button {
                                companyGroupFilter = nil
                                selected = nil
                            } label: {
                                if companyGroupFilter == nil {
                                    Label("全部分类（\(res.matches.count) 题）", systemImage: "checkmark")
                                } else {
                                    Text("全部分类（\(res.matches.count) 题）")
                                }
                            }
                            Divider()
                            ForEach(cachedCompanySections, id: \.group.id) { sec in
                                Button {
                                    companyGroupFilter = sec.group.id
                                    selected = nil
                                } label: {
                                    let label = "\(sec.group.title)（\(sec.items.count) 题）"
                                    if companyGroupFilter == sec.group.id {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "folder").font(.system(size: 10.5))
                                Text(activeCategoryTitle ?? "全部分类")
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                            }
                            .foregroundStyle(companyGroupFilter != nil ? DQStyle.accent : DQStyle.ink)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(companyGroupFilter != nil ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(companyGroupFilter != nil ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1))
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("按八股/项目分类筛选本公司题单")
                    }
                    if let parent = res.resolution.parentFamily {
                        Button {
                            selectCompany(parent.name)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right.circle").font(.system(size: 10.5))
                                Text("查看全部「\(parent.name)」系").font(.system(size: 11, weight: .medium))
                            }
                            .lineLimit(1).fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                    }
                    if !rows.isEmpty {
                        let ids = Set(rows.map(\.id))
                        let allBookmarked = ids.isSubset(of: store.memorizationBankIDs)
                        Button {
                            store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: allBookmarked ? "bookmark.slash" : "bookmark.fill").font(.system(size: 10.5))
                                Text(allBookmarked ? "移出背诵" : "全单背诵").font(.system(size: 11, weight: .medium))
                            }
                            .lineLimit(1).fixedSize()
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(store.syncing || store.busy)
                    }
                }
            }
        }
    }

    private struct QuestionReorderContext {
        let index: Int
        let orderedIDs: [String]
        let showArrows: Bool
        let onMoveIDs: ([String]) -> Void
    }

    @ViewBuilder
    private func questionSectionRows(
        _ items: [InterviewQuestion],
        unpinnedGroup: InterviewBankGroup? = nil,
        allowUnpinnedReorder: Bool = false,
        positionFor: @escaping (InterviewQuestion, Int) -> Int? = { _, offset in offset + 1 }
    ) -> some View {
        let pinned = items.filter { store.pinnedQuestionIDSet.contains($0.id) }
        let unpinned = items.filter { !store.pinnedQuestionIDSet.contains($0.id) }
        let pinnedIDs = pinned.map(\.id)
        let unpinnedIDs = unpinned.map(\.id)
        let canReorderPinned = search.isEmpty && pinned.count > 1 && !store.syncing && !store.busy
        let canReorderUnpinned = allowUnpinnedReorder && editing && search.isEmpty && unpinnedGroup != nil && unpinned.count > 1 && !store.syncing && !store.busy

        ForEach(Array(pinned.enumerated()), id: \.element.id) { offset, q in
            questionRow(
                q,
                position: positionFor(q, offset),
                isPinned: true,
                reorderContext: canReorderPinned ? QuestionReorderContext(
                    index: offset,
                    orderedIDs: pinnedIDs,
                    showArrows: editing,
                    onMoveIDs: { ids in
                        store.perform { try store.reorderPinnedQuestions(ids) }
                    }
                ) : nil
            )
        }
        .onMove(perform: canReorderPinned ? { source, dest in
            var ids = pinnedIDs
            ids.move(fromOffsets: source, toOffset: dest)
            guard ids != pinnedIDs else { return }
            store.perform { try store.reorderPinnedQuestions(ids) }
        } : nil)

        ForEach(Array(unpinned.enumerated()), id: \.element.id) { offset, q in
            let totalOffset = pinned.count + offset
            questionRow(
                q,
                position: positionFor(q, totalOffset),
                isPinned: false,
                reorderContext: canReorderUnpinned ? QuestionReorderContext(
                    index: offset,
                    orderedIDs: unpinnedIDs,
                    showArrows: true,
                    onMoveIDs: { ids in
                        guard let g = unpinnedGroup else { return }
                        let existing = store.questionOrder[g.id] ?? []
                        let baseline = existing.isEmpty ? store.bankQuestions(in: g).map(\.id) : existing
                        let merged = InterviewBankCatalog.reorderSubset(ids, in: baseline)
                        store.perform { try store.saveQuestionOrder(merged, in: g) }
                    }
                ) : nil
            )
        }
        .onMove(perform: canReorderUnpinned ? { source, dest in
            guard let g = unpinnedGroup else { return }
            var ids = unpinnedIDs
            ids.move(fromOffsets: source, toOffset: dest)
            guard ids != unpinnedIDs else { return }
            let existing = store.questionOrder[g.id] ?? []
            let baseline = existing.isEmpty ? store.bankQuestions(in: g).map(\.id) : existing
            let merged = InterviewBankCatalog.reorderSubset(ids, in: baseline)
            store.perform { try store.saveQuestionOrder(merged, in: g) }
        } : nil)
    }

    private var questionList: some View {
        let isSingleScope: Bool = switch scope {
        case .algorithms, .group: true
        case .all, .memorization, .company, .hot100, .personalInterviews, .externalInterviews, .resumes: false
        }
        let rankedLookup = memorizationOnly ? store.cachedMemorizationRankedByGroup : store.cachedRankedByGroup
        let hasQuickFilter = starredOnly || ((scope == .algorithms || scope == .hot100) && algoSolvedFilter != "all")
        let listKey = "\(scope)-\(selectedSubtopic ?? "")-\(memorizationOnly)-\(memorizationSection)-\(search.isEmpty)-\(starredOnly)-\(algoSolvedFilter)-\(store.selectedCodeTopCompany?.id ?? 0)-\(store.codetopCompanyTopN)-\(companyQuery)-\(companyGroupFilter ?? "")"
        let singleGroup: InterviewBankGroup? = switch scope {
        case .group(let gid): allGroups.first(where: { $0.id == gid })
        case .algorithms: store.cachedBankGroups.first(where: { $0.section == "算法" })
        default: nil
        }
        let isCompanyAlgorithmScope = scope == .algorithms && store.selectedCodeTopCompany != nil
        return ScrollViewReader { scrollProxy in
        List(selection: Binding(get: { selected }, set: selectQuestionFromList)) {
            if scope == .company {
                ForEach(visibleCompanySections, id: \.group.id) { sec in
                    let key = "company:\(sec.group.id)"
                    let collapsed = collapsedGroups.contains(key)
                    Section {
                        if !collapsed {
                            questionSectionRows(sec.items)
                        }
                    } header: {
                        hot100GroupHeader(sec.group.title, items: sec.items, collapsed: collapsed, key: key)
                    }
                }
            } else if scope == .hot100 {
                ForEach(hot100Sections, id: \.group) { sec in
                    let key = "hot100:\(sec.group)"
                    let collapsed = collapsedGroups.contains(key)
                    Section {
                        if !collapsed {
                            questionSectionRows(sec.items, positionFor: { q, _ in q.hot100Rank })
                        }
                    } header: {
                        hot100GroupHeader(sec.group, items: sec.items, collapsed: collapsed, key: key)
                    }
                }
            } else if isSingleScope {
                let ranked: [InterviewQuestion] = if isCompanyAlgorithmScope {
                    rows
                } else if search.isEmpty && !hasQuickFilter && selectedSubtopic == nil, case .group(let gid) = scope {
                    rankedLookup[gid] ?? []
                } else {
                    InterviewBankCatalog.ranked(
                        rows,
                        customOrder: singleGroup.flatMap { store.questionOrder[$0.id] } ?? [],
                        pinnedIDs: store.pinnedQuestionIDs
                    )
                }
                questionSectionRows(
                    ranked,
                    unpinnedGroup: singleGroup,
                    allowUnpinnedReorder: !isCompanyAlgorithmScope && !hasQuickFilter,
                    positionFor: { q, offset in
                        isCompanyAlgorithmScope
                            ? (store.codetopCompanyRankByID[q.id]?.rank ?? (offset + 1))
                            : (offset + 1)
                    }
                )
            } else if search.isEmpty && !hasQuickFilter && (scope == .all || (scope == .memorization && memorizationSection == "全部")) {
                ForEach(allGroups) { g in
                    let ranked = rankedLookup[g.id] ?? []
                    Section {
                        if !collapsedGroups.contains(g.id) {
                            questionSectionRows(ranked, unpinnedGroup: g, allowUnpinnedReorder: true)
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
                            let ranked = InterviewBankCatalog.ranked(
                                grouped[g] ?? [],
                                customOrder: store.questionOrder[g.id] ?? [],
                                pinnedIDs: store.pinnedQuestionIDs
                            )
                            questionSectionRows(ranked)
                        }
                    } header: {
                        groupHeader(g, count: grouped[g]?.count ?? 0)
                    }
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { _ in } primaryAction: { ids in
            if let id = ids.first {
                openTabInNewTab(.question(id))
            }
        }
        .id(listKey)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(
            QuestionListTableBridge(
                isVisible: isVisible,
                makeMenu: buildQuestionContextMenu(for:)
            )
            .frame(width: 0, height: 0)
        )
        .transaction { $0.animation = nil }
        .onChange(of: keyboardNavScrollToken) { _, _ in
            if let id = selected {
                scrollProxy.scrollTo(id)
            }
        }
        }
    }

    private func orderedTopicFamilies() -> [(family: String, topics: [String])] {
        let rankMap = Dictionary(store.groupOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return store.topicCatalog
            .filter { !$0.value.isEmpty }
            .sorted { a, b in
                let la = rankMap["八股:" + a.key] ?? Int.max
                let lb = rankMap["八股:" + b.key] ?? Int.max
                return la != lb ? la < lb : a.key < b.key
            }
            .map { (family: $0.key, topics: $0.value) }
    }

    private func questionDefaults(from q: InterviewQuestion) -> QuestionDraftDefaults {
        if q.section == "八股" {
            let family = InterviewDocuments.topicFamily(q.topic, catalog: store.topicCatalog)
            let baseTopic = q.topic.components(separatedBy: "/")[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedFamily = store.topicCatalog[family] != nil ? family : nil
            return ("八股", "", "", resolvedFamily, baseTopic)
        }
        if q.section == "项目" {
            return ("项目", q.project, "", nil, q.topic)
        }
        if q.section == "实习/正职" {
            return ("实习/正职", "", q.experience, nil, q.topic)
        }
        return ("算法", "", "", nil, q.topic)
    }

    private func reorderTargetForMenu(of q: InterviewQuestion) -> (ids: [String], index: Int, isPinned: Bool, group: InterviewBankGroup?, onMove: ([String]) -> Void)? {
        let hasQuickFilter = starredOnly || ((scope == .algorithms || scope == .hot100) && algoSolvedFilter != "all")
        guard search.isEmpty, !hasQuickFilter else { return nil }
        let rankedLookup = memorizationOnly ? store.cachedMemorizationRankedByGroup : store.cachedRankedByGroup
        let targetGroup: InterviewBankGroup?
        let ranked: [InterviewQuestion]
        switch scope {
        case .company, .hot100, .personalInterviews, .externalInterviews, .resumes:
            return nil
        case .algorithms:
            guard store.selectedCodeTopCompany == nil,
                  let algoGroup = store.cachedBankGroups.first(where: { $0.section == "算法" }) else { return nil }
            targetGroup = algoGroup
            ranked = InterviewBankCatalog.ranked(rows, customOrder: store.questionOrder[algoGroup.id] ?? [], pinnedIDs: store.pinnedQuestionIDs)
        case .group(let gid):
            guard let g = allGroups.first(where: { $0.id == gid }) else { return nil }
            targetGroup = g
            if selectedSubtopic != nil {
                ranked = InterviewBankCatalog.ranked(rows, customOrder: store.questionOrder[gid] ?? [], pinnedIDs: store.pinnedQuestionIDs)
            } else {
                ranked = rankedLookup[gid] ?? []
            }
        case .all:
            let g = group(q)
            targetGroup = g
            ranked = rankedLookup[g.id] ?? []
        case .memorization:
            guard memorizationSection == "全部" else { return nil }
            let g = group(q)
            targetGroup = g
            ranked = rankedLookup[g.id] ?? []
        }
        let isPinned = store.pinnedQuestionIDSet.contains(q.id)
        let slice = ranked.filter { store.pinnedQuestionIDSet.contains($0.id) == isPinned }.map(\.id)
        guard slice.count > 1, let idx = slice.firstIndex(of: q.id) else { return nil }
        if isPinned {
            return (slice, idx, true, targetGroup, { next in
                store.perform { try store.reorderPinnedQuestions(next) }
            })
        }
        guard let g = targetGroup else { return nil }
        return (slice, idx, false, g, { next in
            let existing = store.questionOrder[g.id] ?? []
            let baseline = existing.isEmpty ? store.bankQuestions(in: g).map(\.id) : existing
            let merged = InterviewBankCatalog.reorderSubset(next, in: baseline)
            store.perform { try store.saveQuestionOrder(merged, in: g) }
        })
    }

    private func buildQuestionContextMenu(for id: String) -> QuestionListBuiltMenu? {
        guard let q = store.questions.first(where: { $0.id == id }) else { return nil }
        let canMutate = !store.syncing && !store.busy
        var entries: [QuestionListMenuEntry] = [
            .item("在新标签页中打开") { openInNewTab(.question(q.id)) },
            .item(store.pinnedQuestionIDSet.contains(q.id) ? "取消置顶" : "置顶此题", enabled: canMutate) {
                store.perform { try store.togglePinned(q) }
            },
            .item(store.starredQuestionIDs.contains(q.id) ? "取消标记" : "标记此题", enabled: canMutate) {
                store.perform { try store.toggleStarred(q) }
            },
            .item(store.memorizationBankIDs.contains(q.id) ? "移出背诵题库" : "加入背诵题库", enabled: !store.syncing) {
                toggle(q)
            }
        ]
        if editing {
            entries.append(.separator)
            entries.append(.item("编辑此题…", enabled: !store.syncing) { editor = q })
            if q.section == "八股" {
                let currentFamily = InterviewDocuments.topicFamily(q.topic, catalog: store.topicCatalog)
                let currentBaseKey = InterviewBankCatalog.topicKey(q.topic.components(separatedBy: "/")[0])
                var familyEntries: [QuestionListMenuEntry] = orderedTopicFamilies().map { item in
                    let topicItems: [QuestionListMenuEntry] = item.topics.map { topic in
                        let isCurrent = InterviewBankCatalog.topicKey(topic) == currentBaseKey
                        return .item(topic, checked: isCurrent, enabled: canMutate && !isCurrent) {
                            store.perform { try store.moveQuestionClassification(q, toTopic: topic) }
                        }
                    }
                    return .submenu(item.family, topicItems, checked: item.family == currentFamily)
                }
                if !familyEntries.isEmpty { familyEntries.append(.separator) }
                familyEntries.append(.item("管理八股分类…", enabled: canMutate) { managingTopics = true })
                entries.append(.submenu("移动分类", familyEntries))
            } else if q.section == "项目", store.projects.count > 1 {
                let projectEntries: [QuestionListMenuEntry] = store.projects.map { proj in
                    let pid = proj.text("id")
                    let isCurrent = pid == q.project
                    return .item(proj.text("name", pid), checked: isCurrent, enabled: canMutate && !isCurrent) {
                        store.perform { try store.moveQuestionClassification(q, toProject: pid) }
                    }
                }
                entries.append(.submenu("移动到项目", projectEntries))
            } else if q.section == "实习/正职", store.experiences.count > 1 {
                let expEntries: [QuestionListMenuEntry] = store.experiences.map { exp in
                    let eid = exp.text("id")
                    let isCurrent = eid == q.experience
                    let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                    return .item("[\(kind)] \(exp.text("name", eid))", checked: isCurrent, enabled: canMutate && !isCurrent) {
                        store.perform { try store.moveQuestionClassification(q, toExperience: eid) }
                    }
                }
                entries.append(.submenu("移动到实习/正职", expEntries))
            }
            if let reorder = reorderTargetForMenu(of: q) {
                var orderEntries: [QuestionListMenuEntry] = [
                    .item("移到顶部", enabled: canMutate && reorder.index > 0) {
                        var next = reorder.ids
                        let moved = next.remove(at: reorder.index)
                        next.insert(moved, at: 0)
                        reorder.onMove(next)
                    },
                    .item("上移一位", enabled: canMutate && reorder.index > 0) {
                        var next = reorder.ids
                        next.swapAt(reorder.index, reorder.index - 1)
                        reorder.onMove(next)
                    },
                    .item("下移一位", enabled: canMutate && reorder.index < reorder.ids.count - 1) {
                        var next = reorder.ids
                        next.swapAt(reorder.index, reorder.index + 1)
                        reorder.onMove(next)
                    },
                    .item("移到底部", enabled: canMutate && reorder.index < reorder.ids.count - 1) {
                        var next = reorder.ids
                        let moved = next.remove(at: reorder.index)
                        next.append(moved)
                        reorder.onMove(next)
                    }
                ]
                if !reorder.isPinned, let g = reorder.group, store.questionOrder[g.id] != nil {
                    orderEntries.append(.separator)
                    orderEntries.append(.item("恢复本组默认顺序", enabled: canMutate) {
                        store.perform { try store.resetQuestionOrder(in: g) }
                    })
                }
                entries.append(.submenu("调整顺序", orderEntries))
            }
            entries.append(.item("在此分类新建题目…", enabled: canMutate) {
                createQuestionSeed = questionDefaults(from: q)
                creatingQuestion = true
            })
            entries.append(.item("复制题干") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(q.title, forType: .string)
                store.notice = "已复制题干。"
            })
            entries.append(.separator)
            entries.append(.item("删除题目…", enabled: !store.syncing) { deleting = q })
        }
        return QuestionListBuiltMenu.build(entries)
    }

    private func questionRow(
        _ q: InterviewQuestion,
        position: Int?,
        isPinned: Bool = false,
        reorderContext: QuestionReorderContext? = nil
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
        let subtitle: String = if q.isAlgorithm {
            [algoRankLabel, q.leetcodeID.isEmpty ? "" : "LC \(q.leetcodeID)", q.difficulty, q.solutions.isEmpty ? "" : "\(q.solutions.count) 种解法"].filter { !$0.isEmpty }.joined(separator: " · ")
        } else if scope == .company, let match = companyMatchesByID[q.id], let companyName = companyResult?.resolution.displayName {
            [
                q.displayID,
                match.matchedPersonalCount > 0
                    ? "\(companyName) \(match.companySeenCount) 次（含个人 \(match.matchedPersonalCount) 次）"
                    : "\(companyName) \(match.companySeenCount) 次",
                "总 \(q.seen) 次",
                q.topic
            ].filter { !$0.isEmpty }.joined(separator: " · ")
        } else if q.section == "八股" {
            [q.displayID, InterviewDocuments.topicSubcategory(q.topic, catalog: store.topicCatalog), q.frequencyLabel]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        } else {
            "\(q.displayID) · \(q.frequencyLabel)"
        }
        return HStack(alignment: .top, spacing: 8) {
            if reorderContext != nil {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DQStyle.secondary.opacity(0.55))
                    .padding(.top, 3)
                    .help(isPinned ? "拖动调整置顶顺序" : "拖动或点击右侧箭头调整顺序")
            }
            if let position {
                Text("\(position)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.accent)
                    .frame(minWidth: 22, alignment: .trailing)
                    .padding(.top, 1)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(q.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(DQStyle.ink)
                    .lineLimit(2)
                Text(subtitle).font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if isPinned {
                    Button {
                        store.perform { try store.setQuestionPinned(q, pinned: false) }
                    } label: {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .frame(width: 16, height: 18)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DQStyle.accent)
                    .disabled(store.syncing || store.busy)
                    .help("已置顶（点击取消置顶）")
                }
                let isStarred = store.starredQuestionIDs.contains(q.id)
                let isBookmarked = store.memorizationBankIDs.contains(q.id)
                if isStarred || (isBookmarked && !(reorderContext?.showArrows ?? false)) {
                    QuestionMarkBadge(isBookmarked: isBookmarked, isStarred: isStarred, isSelected: false)
                }
                if let ctx = reorderContext, ctx.showArrows {
                    HStack(spacing: 2) {
                        Button {
                            var ids = ctx.orderedIDs
                            ids.swapAt(ctx.index, ctx.index - 1)
                            ctx.onMoveIDs(ids)
                        } label: {
                            Image(systemName: "chevron.up").font(.system(size: 9.5, weight: .semibold)).frame(width: 16, height: 18)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DQStyle.secondary)
                        .disabled(ctx.index == 0 || store.syncing || store.busy)
                        .opacity(ctx.index == 0 ? 0.25 : 1)
                        .help(isPinned ? "置顶上移" : "上移一题")

                        Button {
                            var ids = ctx.orderedIDs
                            ids.swapAt(ctx.index, ctx.index + 1)
                            ctx.onMoveIDs(ids)
                        } label: {
                            Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold)).frame(width: 16, height: 18)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DQStyle.secondary)
                        .disabled(ctx.index >= ctx.orderedIDs.count - 1 || store.syncing || store.busy)
                        .opacity(ctx.index >= ctx.orderedIDs.count - 1 ? 0.25 : 1)
                        .help(isPinned ? "置顶下移" : "下移一题")
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? DQStyle.soft : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? DQStyle.accent.opacity(0.4) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 1, leading: 4, bottom: 1, trailing: 4))
        .background(QuestionRowIdentityAnchor(questionID: q.id).frame(width: 0, height: 0))
        .tag(q.id)
    }

    private var detailColumn: some View {
        let positions = groupPositions
        let questionsByID = store.cachedQuestionsByID
        let docsByID = Dictionary(uniqueKeysWithValues: store.projectDocs.documents.map { ($0.id, $0) })
        let expDocsByID = Dictionary(uniqueKeysWithValues: store.experienceDocs.documents.map { ($0.id, $0) })
        let personalByID = Dictionary(store.personalInterviews.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let externalByID = Dictionary(store.externalInterviews.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let resumesByID = Dictionary(store.resumes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let currentTab: InterviewDetailTab? = activeTab ?? selected.map { .question($0) }
        let liveTabs = InterviewDetailTab.liveTabs(
            openTabs: openTabs,
            currentTab: currentTab,
            replacedOldTab: lastReplacedTab?.oldTab
        )

        let isDockHovering = detailWindows.dockHoverTab != nil
        return VStack(spacing: 0) {
            if !openTabs.isEmpty || (!focusDetail && canCollapseDetail) || isDockHovering {
                HStack(spacing: 0) {
                    if !openTabs.isEmpty {
                        InterviewDetailTabBar(
                            tabs: openTabs,
                            activeTab: activeTab,
                            isVisible: isVisible,
                            questionsByID: questionsByID,
                            docsByID: docsByID,
                            experienceDocsByID: expDocsByID,
                            personalInterviewsByID: personalByID,
                            externalInterviewsByID: externalByID,
                            resumesByID: resumesByID,
                            onSelect: selectTab,
                            onClose: closeTab,
                            onCloseOthers: closeOtherTabs,
                            onCloseRight: closeRightTabs,
                            onCloseAll: closeAllTabs,
                            onMove: { from, to in
                                openTabs.move(fromOffsets: IndexSet(integer: from), toOffset: to)
                            },
                            onDetach: detachTab,
                            dockInsertionIndex: detailWindows.dockHoverInsertIndex,
                            onDockStripUpdate: { stripView, frames in
                                dockBridge.tabStripView = stripView
                                dockBridge.tabFrames = frames
                            }
                        )
                    } else if let hoverTab = detailWindows.dockHoverTab {
                        let meta = hoverTab.metadata(
                            questionsByID: questionsByID,
                            docsByID: docsByID,
                            experienceDocsByID: expDocsByID,
                            personalInterviewsByID: personalByID,
                            externalInterviewsByID: externalByID,
                            resumesByID: resumesByID
                        )
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 10.5, weight: .semibold))
                            Image(systemName: meta.icon)
                                .font(.system(size: 10.5, weight: .medium))
                            Text("松开放回标签栏 · \(meta.title)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(DQStyle.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 2]))
                        )
                        .padding(.leading, 10)
                        Spacer(minLength: 0)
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
                .background(isDockHovering && openTabs.isEmpty ? DQStyle.accent.opacity(0.08) : DQStyle.surface.opacity(0.55))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(isDockHovering && openTabs.isEmpty ? DQStyle.accent.opacity(0.65) : DQStyle.line)
                        .frame(height: isDockHovering && openTabs.isEmpty ? 1.5 : 1)
                }
            }
            ZStack {
                ForEach(liveTabs, id: \.self) { tab in
                    let isCurrent = currentTab == tab
                    let tabVisible = isVisible && isCurrent
                    detailTabPane(
                        for: tab,
                        questionsByID: questionsByID,
                        positions: positions,
                        docsByID: docsByID,
                        expDocsByID: expDocsByID,
                        personalByID: personalByID,
                        externalByID: externalByID,
                        resumesByID: resumesByID
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DQStyle.canvas)
                    .opacity(isCurrent ? 1 : 0)
                    .allowsHitTesting(tabVisible)
                    .accessibilityHidden(!tabVisible)
                    .environment(\.isPaneVisible, tabVisible)
                    .zIndex(isCurrent ? 1 : 0)
                }
                if currentTab == nil {
                    InterviewEmptyState(icon: "text.book.closed", title: "选择一道题、文档、个人面经或简历", detail: "")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(DQStyle.canvas)
                        .zIndex(2)
                }
            }
            .animation(nil, value: currentTab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TabBarViewAnchor { dockBridge.detailColumnView = $0 })
    }

    @ViewBuilder
    private func detailTabPane(
        for tab: InterviewDetailTab,
        questionsByID: [String: InterviewQuestion],
        positions: [String: (index: Int, total: Int)],
        docsByID: [String: InterviewProjectDoc],
        expDocsByID: [String: InterviewExperienceDoc],
        personalByID: [String: PersonalInterview],
        externalByID: [String: ExternalInterview],
        resumesByID: [String: InterviewResume]
    ) -> some View {
        switch tab {
        case .projectDoc(let docID):
            if let doc = docsByID[docID] {
                InterviewProjectDocView(
                    doc: doc,
                    store: store,
                    focusDetail: $focusDetail,
                    initialScrollY: docScrollPositions[doc.id] ?? 0,
                    onScrollYChange: { docScrollPositions[doc.id] = $0 },
                    onOpenQuestionByDisplayID: openQuestionByDisplayID
                )
                .id("doc-\(doc.id)")
            } else {
                InterviewEmptyState(icon: "doc.questionmark", title: "文档不存在", detail: "")
            }
        case .experienceDoc(let docID):
            if let doc = expDocsByID[docID] {
                InterviewExperienceDocView(
                    doc: doc,
                    store: store,
                    focusDetail: $focusDetail,
                    initialScrollY: docScrollPositions["exp:" + doc.id] ?? 0,
                    onScrollYChange: { docScrollPositions["exp:" + doc.id] = $0 },
                    onOpenQuestionByDisplayID: openQuestionByDisplayID
                )
                .id("expdoc-\(doc.id)")
            } else {
                InterviewEmptyState(icon: "doc.questionmark", title: "文档不存在", detail: "")
            }
        case .personalInterview(let pid):
            PersonalInterviewDetailColumn(
                store: store,
                interview: personalByID[pid],
                questionsByID: questionsByID,
                focusDetail: $focusDetail,
                onJumpToQuestion: { qid in
                    openInNewTab(.question(qid))
                },
                onSelectInterview: { id in
                    selectedPersonalInterviewID = id
                    openInNewTab(.personalInterview(id))
                },
                onCreateNextRound: { prev in
                    personalImportPreviousID = prev.id
                    showPersonalImport = true
                },
                onDeleted: {
                    closeTab(.personalInterview(pid))
                    selectedPersonalInterviewID = store.personalInterviews.first?.id
                }
            )
        case .externalInterview(let eid):
            ExternalInterviewDetailColumn(
                store: store,
                interview: externalByID[eid],
                questionsByID: questionsByID,
                focusDetail: $focusDetail,
                onJumpToQuestion: { qid in
                    openInNewTab(.question(qid))
                },
                onStartExam: { ext in
                    onStartExternalInterviewExam?(ext)
                }
            )
        case .resume(let rid):
            InterviewResumeDetailColumn(
                store: store,
                resume: resumesByID[rid],
                focusDetail: $focusDetail
            )
        case .question(let qid):
            if let q = questionsByID[qid] {
                questionDetailBody(q, positions: positions)
            } else {
                InterviewEmptyState(icon: "text.book.closed", title: rows.isEmpty ? "没有找到题目" : "选择一道题", detail: "")
            }
        }
    }

    private func questionDetailBody(_ q: InterviewQuestion, positions: [String: (index: Int, total: Int)]) -> some View {
        InterviewQuestionDetailPane(
            question: q,
            store: store,
            positionLabel: positions[q.id].map { "第 \($0.index) / \($0.total) 题" },
            companySources: scope == .company
                ? companyMatchesByID[q.id].map { (companyResult?.resolution.displayName ?? companyQuery, $0.matchedSources) }
                : nil,
            focusDetail: $focusDetail,
            showFocusToggle: true,
            showEditActions: editing,
            onEdit: { editor = q },
            onDelete: { deleting = q },
            onOpenRelated: openQuestionByDisplayID
        )
    }

    private func groupHeader(_ group: InterviewBankGroup, count: Int) -> some View {
        let collapsed = collapsedGroups.contains(group.id)
        let ids = Set(store.bankQuestions(in: group).map(\.id))
        let allBookmarked = !ids.isEmpty && ids.isSubset(of: store.memorizationBankIDs)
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
                store.perform { try store.setMemorizationBank(ids, included: !allBookmarked) }
            } label: {
                Image(systemName: allBookmarked ? "bookmark.slash" : "plus.circle")
                    .foregroundStyle(allBookmarked ? DQStyle.accent : DQStyle.secondary)
            }
                .buttonStyle(.plain).help(allBookmarked ? "移出本类所有背诵题目" : "将整个大类加入背诵题库").disabled(store.syncing || ids.isEmpty)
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
                .help(allBookmarked ? "移出本类背诵" : "将本类加入背诵题库")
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
                    return ("八股", "", "", g.title, selectedSubtopic ?? store.topicCatalog[g.title]?.first ?? "")
                }
            }
            return ("八股", "", "", nil, "")
        case .all, .memorization, .company, .personalInterviews, .externalInterviews, .resumes:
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

    private func projectDocNavRow(_ doc: InterviewProjectDoc, showDragGrip: Bool = false) -> some View {
        let tab = InterviewDetailTab.projectDoc(doc.id)
        let isActive = activeTab == tab
        return HStack(spacing: 7) {
            if showDragGrip {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(DQStyle.secondary.opacity(0.6))
                    .frame(width: 11)
            }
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
        .onTapGesture {
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount >= 2 {
                openTabInNewTab(tab)
            } else {
                replaceActiveTab(with: tab)
            }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                openTabInNewTab(tab)
            }
        )
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("在新标签页打开") { openInNewTab(tab) }
        }
        .help("\(doc.title)（单击切换 · 双击在新标签页打开）")
    }

    private func experienceDocNavRow(_ doc: InterviewExperienceDoc, showDragGrip: Bool = false) -> some View {
        let tab = InterviewDetailTab.experienceDoc(doc.id)
        let isActive = activeTab == tab
        return HStack(spacing: 7) {
            if showDragGrip {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(DQStyle.secondary.opacity(0.6))
                    .frame(width: 11)
            }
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
        .onTapGesture {
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount >= 2 {
                openTabInNewTab(tab)
            } else {
                replaceActiveTab(with: tab)
            }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                openTabInNewTab(tab)
            }
        )
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            Button("在新标签页打开") { openInNewTab(tab) }
        }
        .help("\(doc.title)（单击切换 · 双击在新标签页打开）")
    }

    private var isActiveTabQuestion: Bool {
        if case .question = activeTab { return true }
        return false
    }

    private var isQuestionScope: Bool {
        switch scope {
        case .personalInterviews, .externalInterviews, .resumes:
            return false
        case .company:
            return !companyQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .all, .memorization, .algorithms, .hot100, .group:
            return true
        }
    }

    private var canNavigateQuestionsByKeyboard: Bool {
        if focusDetail { return isActiveTabQuestion }
        return isQuestionScope && (activeTab == nil || isActiveTabQuestion)
    }

    private func selectQuestionFromList(_ id: String?) {
        guard isVisible, selected != id else { return }
        selected = id
        if let id { replaceActiveTab(with: .question(id)) }
    }

    private func selectPersonalInterviewFromList(_ id: String?) {
        guard isVisible else { return }
        selectedPersonalInterviewID = id
        if let id { replaceActiveTab(with: .personalInterview(id)) }
    }

    private func selectExternalInterviewFromList(_ id: String?) {
        guard isVisible else { return }
        selectedExternalInterviewID = id
        if let id { replaceActiveTab(with: .externalInterview(id)) }
    }

    private func selectResumeFromList(_ id: String?) {
        guard isVisible else { return }
        selectedResumeID = id
        if let id { replaceActiveTab(with: .resume(id)) }
    }

    private func replaceActiveTab(with tab: InterviewDetailTab) {
        if activeTab == tab {
            detailCollapsed = false
            return
        }
        if openTabs.contains(tab) {
            selectTab(tab)
            return
        }
        if let current = activeTab, let idx = openTabs.firstIndex(of: current) {
            openTabs[idx] = tab
            selectTab(tab)
            lastReplacedTab = (idx, current, tab, Date())
            if case .projectDoc = current {
                // Keep doc scroll position & WKWebView alive through the double-click window
            } else if case .experienceDoc = current {
                // Keep doc scroll position & WKWebView alive through the double-click window
            } else {
                pruneClosedDocScrollPositions()
            }
        } else {
            openTabs.append(tab)
            selectTab(tab)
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

    private func openTabInNewTab(_ tab: InterviewDetailTab) {
        if let replaced = lastReplacedTab,
           replaced.newTab == tab,
           Date().timeIntervalSince(replaced.at) < max(0.65, NSEvent.doubleClickInterval + 0.15),
           replaced.index < openTabs.count,
           openTabs[replaced.index] == tab {
            openTabs[replaced.index] = replaced.oldTab
            openTabs.insert(tab, at: replaced.index + 1)
            selectTab(tab)
            return
        }
        openInNewTab(tab)
    }

    private func openQuestionByDisplayID(_ displayID: String) {
        guard let q = store.questions.first(where: { $0.displayID == displayID }) else { return }
        openInNewTab(.question(q.id))
    }

    private func selectTab(_ tab: InterviewDetailTab?) {
        lastReplacedTab = nil
        activeTab = tab
        if tab != nil { detailCollapsed = false }
        switch tab {
        case .question(let qid):
            selected = qid
        case .personalInterview(let pid):
            selected = nil
            selectedPersonalInterviewID = pid
        case .externalInterview(let eid):
            selected = nil
            selectedExternalInterviewID = eid
        case .resume(let rid):
            selected = nil
            selectedResumeID = rid
        case .projectDoc, .experienceDoc, nil:
            selected = nil
        }
    }

    private func pruneClosedDocScrollPositions() {
        var liveKeys = Set<String>()
        for tab in openTabs {
            switch tab {
            case .projectDoc(let id): liveKeys.insert(id)
            case .experienceDoc(let id): liveKeys.insert("exp:" + id)
            case .question, .personalInterview, .externalInterview, .resume: break
            }
        }
        docScrollPositions = docScrollPositions.filter { liveKeys.contains($0.key) }
    }

    private func closeTab(_ tab: InterviewDetailTab) {
        guard let idx = openTabs.firstIndex(of: tab) else { return }
        openTabs.remove(at: idx)
        pruneClosedDocScrollPositions()
        if activeTab == tab {
            let next: InterviewDetailTab? = openTabs.isEmpty ? nil : openTabs[min(idx, openTabs.count - 1)]
            selectTab(next)
            if next == nil { focusDetail = false }
        }
    }

    private func detachTab(_ tab: InterviewDetailTab, at dropScreenPoint: NSPoint?) {
        let initialScrollY: Double = switch tab {
        case .projectDoc(let id): docScrollPositions[id] ?? 0
        case .experienceDoc(let id): docScrollPositions["exp:" + id] ?? 0
        default: 0
        }
        closeTab(tab)
        detailWindows.openWindow(
            for: tab,
            dropScreenPoint: dropScreenPoint,
            initialScrollY: initialScrollY,
            store: store,
            quota: quota,
            noteStore: noteStore,
            noteWindows: noteWindows
        )
    }

    private func dockBackTab(_ tab: InterviewDetailTab, insertIndex: Int?, scrollY: Double) {
        quota.route = .library
        detailCollapsed = false
        if scrollY > 0 {
            switch tab {
            case .projectDoc(let id): docScrollPositions[id] = scrollY
            case .experienceDoc(let id): docScrollPositions["exp:" + id] = scrollY
            default: break
            }
        }
        if let existingIdx = openTabs.firstIndex(of: tab) {
            if let insertIndex {
                let clamped = min(max(0, insertIndex), openTabs.count)
                if clamped != existingIdx && clamped != existingIdx + 1 {
                    openTabs.move(fromOffsets: IndexSet(integer: existingIdx), toOffset: clamped)
                }
            }
        } else if let insertIndex {
            openTabs.insert(tab, at: min(max(0, insertIndex), openTabs.count))
        } else {
            openTabs.append(tab)
        }
        selectTab(tab)
    }

    private func closeOtherTabs(_ keep: InterviewDetailTab) {
        openTabs = [keep]
        pruneClosedDocScrollPositions()
        selectTab(keep)
    }

    private func closeRightTabs(_ anchor: InterviewDetailTab) {
        guard let idx = openTabs.firstIndex(of: anchor) else { return }
        openTabs = Array(openTabs.prefix(idx + 1))
        pruneClosedDocScrollPositions()
        if let active = activeTab, !openTabs.contains(active) {
            selectTab(anchor)
        }
    }

    private func closeAllTabs() {
        openTabs.removeAll()
        pruneClosedDocScrollPositions()
        selectTab(nil)
        focusDetail = false
    }

    private func pruneInvalidTabs() {
        let validQ = Set(store.questions.map(\.id))
        let validDocs = Set(store.projectDocs.documents.map(\.id))
        let validExpDocs = Set(store.experienceDocs.documents.map(\.id))
        let validPIs = Set(store.personalInterviews.map(\.id))
        let validExts = Set(store.externalInterviews.map(\.id))
        let validResumes = Set(store.resumes.map(\.id))
        openTabs.removeAll { tab in
            switch tab {
            case .question(let id): !validQ.contains(id)
            case .projectDoc(let id): !validDocs.contains(id)
            case .experienceDoc(let id): !validExpDocs.contains(id)
            case .personalInterview(let id): !validPIs.contains(id)
            case .externalInterview(let id): !validExts.isEmpty && !validExts.contains(id)
            case .resume(let id): !validResumes.contains(id)
            }
        }
        if let active = activeTab, !openTabs.contains(active) {
            selectTab(openTabs.first)
        }
        if openTabs.isEmpty {
            focusDetail = false
        }
    }

    private var orderedVisibleQuestions: [InterviewQuestion] {
        if scope == .company {
            return visibleCompanySections.flatMap { sec in
                collapsedGroups.contains("company:\(sec.group.id)") ? [] : sec.items
            }
        }
        if scope == .hot100 {
            return hot100Sections.flatMap { sec in
                collapsedGroups.contains("hot100:\(sec.group)") ? [] : sec.items
            }
        }
        let isSingleScope: Bool = switch scope {
        case .algorithms, .group: true
        case .all, .memorization, .company, .hot100, .personalInterviews, .externalInterviews, .resumes: false
        }
        let rankedLookup = memorizationOnly ? store.cachedMemorizationRankedByGroup : store.cachedRankedByGroup
        let hasQuickFilter = starredOnly || ((scope == .algorithms || scope == .hot100) && algoSolvedFilter != "all")
        if isSingleScope {
            if search.isEmpty && !hasQuickFilter && selectedSubtopic == nil, case .group(let gid) = scope {
                return rankedLookup[gid] ?? []
            }
            if scope == .algorithms && store.selectedCodeTopCompany != nil {
                return rows
            }
            let singleGroup: InterviewBankGroup? = switch scope {
            case .group(let gid): allGroups.first(where: { $0.id == gid })
            case .algorithms: store.cachedBankGroups.first(where: { $0.section == "算法" })
            default: nil
            }
            return InterviewBankCatalog.ranked(
                rows,
                customOrder: singleGroup.flatMap { store.questionOrder[$0.id] } ?? [],
                pinnedIDs: store.pinnedQuestionIDs
            )
        }
        if search.isEmpty && !hasQuickFilter && (scope == .all || (scope == .memorization && memorizationSection == "全部")) {
            return allGroups.flatMap { g in
                collapsedGroups.contains(g.id) ? [] : (rankedLookup[g.id] ?? [])
            }
        }
        let grouped = Dictionary(grouping: rows, by: group)
        let visibleGroups = InterviewBankCatalog.groups(rows, projects: store.projects, experiences: store.experiences, catalog: store.topicCatalog, groupOrder: store.groupOrder)
        return visibleGroups.flatMap { g in
            collapsedGroups.contains(g.id) ? [] : InterviewBankCatalog.ranked(grouped[g] ?? [], customOrder: store.questionOrder[g.id] ?? [], pinnedIDs: store.pinnedQuestionIDs)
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
            keyboardNavScrollToken &+= 1
        } else {
            selectQuestionFromList(delta >= 0 ? list.first?.id : list.last?.id)
            keyboardNavScrollToken &+= 1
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
        case .memorization(let list): list.modeBadge
        }
    }
    var title: String {
        switch self {
        case .session(let session): session.displayTitle
        case .freeSession(let session): session.displayTitle
        case .memorization(let list): list.isTargetedPaper ? list.jdTitle : "直接背诵"
        }
    }
    var filterKind: String {
        switch self {
        case .session: "bank"
        case .freeSession: "free"
        case .memorization: "mem"
        }
    }
    var subtitle: String {
        switch self {
        case .session(let session):
            if session.isDailyQuiz { return session.dailyQuizMasterySummary }
            if session.active { return "进行中 · \(session.events.count) 题" }
            let avg = session.average.map { "\(Int($0.rounded()))分" } ?? "未评分"
            return "\(session.events.count) 题 · \(avg)"
        case .freeSession(let session):
            let metrics = session.compactMetricsSubtitle
            return session.isExternalReceipt ? "外部回执 · \(metrics)" : metrics
        case .memorization(let list):
            return list.modeDetailSuffix.isEmpty ? "\(list.questions.count) 题" : "\(list.questions.count) 题 · \(list.modeDetailSuffix)"
        }
    }
}

struct InterviewHistoryView: View {
    @ObservedObject var store: InterviewStore
    var resume: () -> Void
    var startNextRound: ((FreeAIInterviewSession) -> Void)? = nil
    @State private var selected: String?
    @State private var searchText = ""
    @State private var kindFilter = "all"
    @State private var deleting: InterviewSession?
    @State private var deletingFree: FreeAIInterviewSession?
    @State private var deletingMemorization: InterviewMemorization?
    @State private var expandedReferences = Set<String>()
    private var items: [InterviewHistoryItem] {
        (store.sessions.filter { !$0.isDailyQuiz || $0.isDailyQuizCompleted }.map(InterviewHistoryItem.session)
         + store.freeSessions.map(InterviewHistoryItem.freeSession)
         + store.memorizationLists.map(InterviewHistoryItem.memorization))
            .sorted { $0.createdAt == $1.createdAt ? $0.id > $1.id : $0.createdAt > $1.createdAt }
    }
    private var filteredItems: [InterviewHistoryItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if kindFilter != "all" && item.filterKind != kindFilter { return false }
            if query.isEmpty { return true }
            return item.title.lowercased().contains(query)
                || item.subtitle.lowercased().contains(query)
                || item.sourceTag.lowercased().contains(query)
                || item.createdAt.lowercased().contains(query)
        }
    }
    private var effectiveSelected: String? {
        if let selected, filteredItems.contains(where: { $0.id == selected }) { return selected }
        return filteredItems.first?.id
    }
    var body: some View {
        let visibleItems = filteredItems
        let activeID = effectiveSelected
        VStack(alignment: .leading, spacing: 20) {
            if items.isEmpty { InterviewEmptyState(icon: "clock", title: "还没有练习记录", detail: "") }
            else { HSplitView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        TextField("搜索公司、岗位或日期…", text: $searchText)
                            .textFieldStyle(.plain).font(.system(size: 12))
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))

                    HStack(spacing: 4) {
                        ForEach([("all", "全部"), ("bank", "知识库"), ("free", "AI 面试"), ("mem", "背诵")], id: \.0) { key, label in
                            let on = kindFilter == key
                            Button(label) { kindFilter = key }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? DQStyle.accent : DQStyle.secondary)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(on ? DQStyle.soft : Color.clear, in: Capsule())
                        }
                    }

                    if visibleItems.isEmpty {
                        Text("无匹配记录")
                            .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(visibleItems) { item in
                                    let isSelected = activeID == item.id
                                    Button { selected = item.id } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(spacing: 6) {
                                                Text(item.sourceTag)
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(DQStyle.accent)
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(isSelected ? DQStyle.surface : DQStyle.soft, in: Capsule())
                                                Spacer(minLength: 4)
                                                Text(item.createdAt.prefix(16).replacingOccurrences(of: "T", with: " "))
                                                    .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                                            }
                                            Text(item.title).font(.system(size: 13, weight: isSelected ? .semibold : .medium)).foregroundStyle(DQStyle.ink).lineLimit(1)
                                            Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 9)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(isSelected ? DQStyle.soft : DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
                                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isSelected ? DQStyle.accent.opacity(0.45) : DQStyle.line.opacity(0.6)))
                                        .contentShape(RoundedRectangle(cornerRadius: 9))
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        switch item {
                                        case .session(let session): Button("删除记录…", role: .destructive) { deleting = session }
                                        case .freeSession(let session): Button("删除记录…", role: .destructive) { deletingFree = session }
                                        case .memorization(let list): Button("删除记录…", role: .destructive) { deletingMemorization = list }
                                        }
                                    }
                                }
                            }.padding(.trailing, 6)
                        }
                    }
                }.frame(minWidth: 215, idealWidth: 245, maxWidth: 295)
                ScrollView {
                    if let list = store.memorizationLists.first(where: { "memorization:" + $0.id == activeID }) {
                        InterviewMemorizationReview(store: store, list: list, delete: { deletingMemorization = list })
                            .padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8)
                    } else if let free = store.freeSessions.first(where: { "free:" + $0.id == activeID }) {
                        freeSessionDetail(free).padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8)
                    } else if let s = store.sessions.first(where: { $0.id == activeID }) {
                        detail(s).padding(.leading, 20).padding(.trailing, 18).padding(.vertical, 8)
                    } else { InterviewEmptyState(icon: "clock", title: "选择一条练习记录", detail: "") }
                }
                .id(activeID ?? "empty")
                .frame(minWidth: 230, maxWidth: .infinity)
            }
            }
        }.onAppear {
            if let pending = store.pendingHistoryItemID, items.contains(where: { $0.id == pending }) {
                kindFilter = "all"; searchText = ""
                selected = pending
                store.pendingHistoryItemID = nil
            } else if let day = store.selectedMemorizationDay, store.memorizationLists.contains(where: { $0.id == day }) {
                kindFilter = "all"; searchText = ""
                selected = "memorization:" + day
                store.selectedMemorizationDay = nil
            } else if selected == nil {
                selected = items.first?.id
            }
        }
            .onChange(of: store.pendingHistoryItemID) { _, pending in
                if let pending, items.contains(where: { $0.id == pending }) {
                    kindFilter = "all"; searchText = ""
                    selected = pending
                    store.pendingHistoryItemID = nil
                }
            }
            .onChange(of: store.selectedMemorizationDay) { _, day in
                if let day {
                    kindFilter = "all"; searchText = ""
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
                        if let prevID = free.previousSessionID,
                           let prev = store.freeSessions.first(where: { $0.id == prevID }) {
                            Button {
                                selected = "free:" + prev.id
                            } label: {
                                Text("续面自 · \(prev.roundTitle)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(DQStyle.accent)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(DQStyle.soft.opacity(0.75), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("查看上一轮复盘")
                        }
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
                } else if let startNextRound {
                    Button {
                        startNextRound(free)
                    } label: {
                        Label(ExternalInterviewRound.nextRoundButtonTitle(after: free.roundTitle), systemImage: "arrow.right.circle")
                    }.buttonStyle(DQButtonStyle())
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
        let weakCount = structuredQuestions.filter { ($0.score ?? 100) < passScore && !$0.isMastered }.count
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
        ForEach(Array(structuredQuestions.enumerated()), id: \.element.id) { idx, q in
            FreeAIQuestionReviewBlock(
                index: idx + 1,
                question: q,
                passScore: passScore,
                onCopyAnswer: { text in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    store.notice = "已复制标准答案。"
                },
                onToggleMastered: { mastered in
                    store.setFreeQuestionMastered(sessionID: free.id, questionID: q.id, mastered: mastered)
                }
            )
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
                        Text(s.isDailyQuiz ? "每日小测" : "知识库面试").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(DQStyle.soft, in: Capsule())
                        Text(s.active ? "进行中" : "已完成").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                    Text(s.displayTitle).font(.system(size: 22, weight: .medium))
                    Text(s.isDailyQuiz
                         ? s.dailyQuizMasterySummary
                         : (s.active ? "进行中 · \(s.events.count) 次提问" : "\(s.events.count) 次提问 · 均分 \(s.average.map { String(format: "%.1f", $0) } ?? "未评分")"))
                        .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                Spacer()
                Button { deleting = s } label: { Image(systemName: "trash") }.buttonStyle(DQIconButtonStyle()).help("删除记录")
                Button {
                    let md = InterviewDocuments.report(s, questions: store.allQuestions, pass: passScore)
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
            if !s.active && s.isDailyQuiz {
                let c = s.dailyQuizMasteryCounts
                let pct = c.total > 0 ? Int((Double(c.known) * 100.0 / Double(c.total)).rounded()) : 0
                HStack(spacing: 18) {
                    summaryMetric("熟练率", value: "\(pct)%", color: DQStyle.accent)
                    summaryMetric("总题数", value: "\(c.total) 题")
                    summaryMetric("熟练", value: "\(c.known) 题", color: DQStyle.success)
                    summaryMetric("模糊", value: "\(c.vague) 题", color: Color.orange)
                    summaryMetric("不会", value: "\(c.unknown) 题", color: c.unknown > 0 ? Color.red : DQStyle.secondary)
                    Spacer(minLength: 0)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 10).textSelection(.enabled)
            } else if !s.active && (s.average != nil || !summaryText.isEmpty) {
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
                    let q = reference.flatMap { $0.isEmpty ? nil : InterviewQuestion(raw: $0) } ?? store.allQuestions.first { $0.id == e.questionID }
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
struct InterviewAnswerEvaluationBlock: View {
    let coveredPoints: [String]
    let missed: [String]
    var emptyPlaceholder: String? = nil

    var body: some View {
        if !coveredPoints.isEmpty || !missed.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if !coveredPoints.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("答到的点")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.success)
                        ForEach(Array(coveredPoints.enumerated()), id: \.offset) { _, point in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("✓")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(DQStyle.success)
                                Text(InterviewDocuments.styledAnswer(point))
                                    .font(.system(size: 12.5)).lineSpacing(4.5).foregroundStyle(DQStyle.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                if !missed.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("答错与遗漏")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.orange)
                        ForEach(Array(missed.enumerated()), id: \.offset) { _, point in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("×")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.orange)
                                Text(InterviewDocuments.styledAnswer(point))
                                    .font(.system(size: 12.5)).lineSpacing(4.5).foregroundStyle(DQStyle.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let emptyPlaceholder, !emptyPlaceholder.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("原回答解析")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                Text(emptyPlaceholder)
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FreeAIQuestionReviewBlock: View {
    var index: Int? = nil
    let question: FreeAIInterviewQuestionReview
    let passScore: Int
    var onCopyAnswer: ((String) -> Void)? = nil
    var onToggleMastered: ((Bool) -> Void)? = nil

    var body: some View {
        let canToggleMastered = onToggleMastered != nil && (question.isMastered || (question.score ?? passScore) < passScore)
        let fupItems = question.effectiveFollowUpItems
        let covered = question.coveredPoints ?? []
        let missed = question.missed ?? []
        let asked = question.askedQuestion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedTitle = question.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasEvalBlock = !covered.isEmpty || !missed.isEmpty || (question.answerSummary?.isEmpty == false) || (question.feedback?.isEmpty == false)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                if let index {
                    Text(String(format: "%02d", index))
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(DQStyle.soft, in: Capsule())
                }
                if let topic = question.topic, !topic.isEmpty {
                    Text(topic)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(DQStyle.canvas, in: Capsule())
                        .overlay(Capsule().stroke(DQStyle.line, lineWidth: 0.8))
                }
                Spacer(minLength: 4)
                if canToggleMastered, let onToggleMastered {
                    Button { onToggleMastered(!question.isMastered) } label: {
                        Label(question.isMastered ? "已掌握" : "标记已掌握", systemImage: question.isMastered ? "checkmark.circle.fill" : "checkmark.circle")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(question.isMastered ? DQStyle.success : DQStyle.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                            .background(question.isMastered ? DQStyle.success.opacity(0.12) : DQStyle.canvas, in: Capsule())
                            .overlay(Capsule().strokeBorder(question.isMastered ? DQStyle.success.opacity(0.35) : DQStyle.line))
                    }
                    .buttonStyle(.plain)
                    .help(question.isMastered ? "点击恢复到薄弱题列表" : "标记为已掌握并移出薄弱题列表")
                }
                if let score = question.score {
                    Text("\(score) 分")
                        .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(score < passScore && !question.isMastered ? Color.orange : DQStyle.accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background((score < passScore && !question.isMastered ? Color.orange : DQStyle.accent).opacity(0.12), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(question.title)
                    .font(.system(size: 16.5, weight: .semibold)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !asked.isEmpty && asked != trimmedTitle {
                    Text(asked)
                        .font(.system(size: 13.5)).lineSpacing(4.5).foregroundStyle(DQStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if hasEvalBlock {
                Divider().overlay(DQStyle.line.opacity(0.7))
                if !covered.isEmpty || !missed.isEmpty {
                    InterviewAnswerEvaluationBlock(coveredPoints: covered, missed: missed)
                } else if let ans = question.answerSummary, !ans.isEmpty {
                    Text(InterviewDocuments.styledAnswer(ans))
                        .font(.system(size: 13.5)).lineSpacing(5.5).foregroundStyle(DQStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let fb = question.feedback, !fb.isEmpty {
                    Text(fb)
                        .font(.system(size: 12.5)).lineSpacing(4.5).foregroundStyle(DQStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let ref = question.effectiveReferenceAnswer {
                Divider().overlay(DQStyle.line.opacity(0.7))
                VStack(alignment: .leading, spacing: 8) {
                    if let onCopyAnswer {
                        HStack {
                            Text(fupItems.isEmpty ? "参考回答" : "主问题参考回答")
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                            Spacer()
                            Button { onCopyAnswer(ref) } label: {
                                Image(systemName: "doc.on.doc").font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(DQIconButtonStyle())
                            .help("复制参考回答")
                        }
                    }
                    InterviewMarkdownView(text: ref, fontSize: 14)
                }
            }

            if !fupItems.isEmpty {
                ForEach(Array(fupItems.enumerated()), id: \.offset) { fIdx, fu in
                    Divider().overlay(DQStyle.line.opacity(0.75))
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 6) {
                            Text("追问 \(fIdx + 1)")
                                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(DQStyle.accent)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(DQStyle.soft, in: Capsule())
                            Spacer(minLength: 4)
                            if let onCopyAnswer, !fu.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button { onCopyAnswer(fu.answer) } label: {
                                    Image(systemName: "doc.on.doc").font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(DQIconButtonStyle())
                                .help("复制追问参考回答")
                            }
                        }
                        Text(fu.question)
                            .font(.system(size: 16.5, weight: .semibold)).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !fu.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            InterviewMarkdownView(text: fu.answer, fontSize: 14)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line.opacity(0.75)))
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
                    .buttonStyle(DQButtonStyle())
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
        let activeID = rows.first(where: { $0.id == selected })?.id ?? rows.first?.id
        return ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(rows) { q in
                    let isSelected = activeID == q.id
                    Button { selected = q.id } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(q.displayID)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(isSelected ? DQStyle.surface : DQStyle.soft, in: Capsule())
                                Text(q.title)
                                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(DQStyle.ink)
                                    .lineLimit(2)
                                Text(q.topic).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if let score = history[q.id]?.average {
                                Text(String(format: "%.0f", score))
                                    .font(.system(size: 17, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(score < Double(passScore) ? DQStyle.warning : DQStyle.accent)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? DQStyle.soft : DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isSelected ? DQStyle.accent.opacity(0.45) : DQStyle.line.opacity(0.6)))
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
            }.padding(.trailing, 6)
        }.frame(minWidth: 205, idealWidth: 250, maxWidth: 300)
    }

    @ViewBuilder
    private func dueDetail(
        _ rows: [InterviewQuestion],
        due: [(id: String, date: Date, score: Int)],
        history: [String: InterviewPractice]
    ) -> some View {
        if let q = rows.first(where: { $0.id == selected }) ?? rows.first {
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
        let activeID = items.first(where: { $0.id == selected })?.id ?? items.first?.id
        return ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(items) { item in
                    let isSelected = activeID == item.id
                    Button { selected = item.id } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.sourceBadge)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent)
                                    .lineLimit(1)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(isSelected ? DQStyle.surface : DQStyle.soft, in: Capsule())
                                Text(item.title)
                                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(DQStyle.ink)
                                    .lineLimit(2)
                                if !item.subtitle.isEmpty {
                                    Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Text(String(format: "%.0f", item.scoreValue))
                                .font(.system(size: 17, weight: .medium)).monospacedDigit()
                                .foregroundStyle(item.scoreValue < Double(passScore) ? DQStyle.warning : DQStyle.accent)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? DQStyle.soft : DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isSelected ? DQStyle.accent.opacity(0.45) : DQStyle.line.opacity(0.6)))
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
            }.padding(.trailing, 6)
        }.frame(minWidth: 205, idealWidth: 250, maxWidth: 300)
    }

    @ViewBuilder
    private func weakDetail(
        _ items: [ReviewWeakItem],
        due: [(id: String, date: Date, score: Int)],
        history: [String: InterviewPractice],
        passScore: Int
    ) -> some View {
        if let item = items.first(where: { $0.id == selected }) ?? items.first {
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
                            .buttonStyle(DQButtonStyle())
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

enum QuestionListMenuEntry {
    case item(String, checked: Bool = false, enabled: Bool = true, action: @MainActor () -> Void)
    case submenu(String, [QuestionListMenuEntry], checked: Bool = false)
    case separator
}

@MainActor
final class QuestionListMenuTarget: NSObject {
    private let action: @MainActor () -> Void
    init(_ action: @escaping @MainActor () -> Void) { self.action = action }
    @objc func invoke(_ sender: Any?) { action() }
}

@MainActor
struct QuestionListBuiltMenu {
    let menu: NSMenu
    let targets: [QuestionListMenuTarget]

    static func build(_ entries: [QuestionListMenuEntry]) -> QuestionListBuiltMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        var targets: [QuestionListMenuTarget] = []
        populate(menu, with: entries, targets: &targets)
        return QuestionListBuiltMenu(menu: menu, targets: targets)
    }

    private static func populate(_ menu: NSMenu, with entries: [QuestionListMenuEntry], targets: inout [QuestionListMenuTarget]) {
        for entry in entries {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .item(let title, let checked, let enabled, let action):
                let item = NSMenuItem(
                    title: title,
                    action: enabled ? #selector(QuestionListMenuTarget.invoke(_:)) : nil,
                    keyEquivalent: ""
                )
                item.state = checked ? .on : .off
                item.isEnabled = enabled
                if enabled {
                    let target = QuestionListMenuTarget(action)
                    item.target = target
                    targets.append(target)
                }
                menu.addItem(item)
            case .submenu(let title, let children, let checked):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.state = checked ? .on : .off
                if children.isEmpty {
                    item.isEnabled = false
                } else {
                    let sub = NSMenu(title: title)
                    sub.autoenablesItems = false
                    populate(sub, with: children, targets: &targets)
                    item.submenu = sub
                }
                menu.addItem(item)
            }
        }
    }
}

final class QuestionRowIdentityView: NSView {
    var questionID: String
    init(questionID: String) {
        self.questionID = questionID
        super.init(frame: .zero)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

struct QuestionRowIdentityAnchor: NSViewRepresentable {
    let questionID: String
    func makeNSView(context: Context) -> QuestionRowIdentityView { QuestionRowIdentityView(questionID: questionID) }
    func updateNSView(_ nsView: QuestionRowIdentityView, context: Context) { nsView.questionID = questionID }
}

/// Disables NSTableView type-select and pops row context menus at explicit screen coordinates
/// so scrolled Lists on secondary displays never anchor menus at a shifted window origin.
struct QuestionListTableBridge: NSViewRepresentable {
    let isVisible: Bool
    let makeMenu: @MainActor (String) -> QuestionListBuiltMenu?

    func makeCoordinator() -> Coordinator { Coordinator(isVisible: isVisible, makeMenu: makeMenu) }

    func makeNSView(context: Context) -> BridgeView {
        let view = BridgeView()
        let coordinator = context.coordinator
        view.onAttach = { [weak coordinator] bridge in
            coordinator?.attach(near: bridge)
            DispatchQueue.main.async { [weak coordinator, weak bridge] in
                if let bridge { coordinator?.attach(near: bridge) }
            }
        }
        view.onDetach = { [weak coordinator] in coordinator?.stop() }
        DispatchQueue.main.async { [weak coordinator, weak view] in
            if let view { coordinator?.attach(near: view) }
        }
        return view
    }

    func updateNSView(_ nsView: BridgeView, context: Context) {
        let coordinator = context.coordinator
        coordinator.isVisible = isVisible
        coordinator.makeMenu = makeMenu
        coordinator.attach(near: nsView)
        DispatchQueue.main.async { [weak coordinator, weak nsView] in
            if let nsView { coordinator?.attach(near: nsView) }
        }
    }

    static func dismantleNSView(_ nsView: BridgeView, coordinator: Coordinator) {
        nsView.onAttach = nil
        nsView.onDetach = nil
        coordinator.stop()
    }

    final class BridgeView: NSView {
        var onAttach: ((NSView) -> Void)?
        var onDetach: (() -> Void)?
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            if superview != nil { onAttach?(self) }
        }
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { onDetach?() }
            super.viewWillMove(toWindow: newWindow)
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { onAttach?(self) }
        }
    }

    @MainActor
    final class Coordinator {
        var isVisible: Bool
        var makeMenu: @MainActor (String) -> QuestionListBuiltMenu?
        private weak var bridgeView: NSView?
        private weak var tableView: NSTableView?
        private var monitor: Any?
        private var activeTargets: [QuestionListMenuTarget] = []

        init(isVisible: Bool, makeMenu: @escaping @MainActor (String) -> QuestionListBuiltMenu?) {
            self.isVisible = isVisible
            self.makeMenu = makeMenu
        }

        func attach(near view: NSView) {
            bridgeView = view
            if let table = Self.findNearestTableView(from: view) {
                if table.allowsTypeSelect { table.allowsTypeSelect = false }
                if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
                tableView = table
                startMonitorIfNeeded()
            } else if view.window != nil {
                startMonitorIfNeeded()
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            bridgeView = nil
            tableView = nil
            activeTargets = []
        }

        private func startMonitorIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    self.map { $0.handle(event) == nil } ?? false
                }
                return consumed ? nil : event
            }
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            let isRightClick = event.type == .rightMouseDown
            let isControlClick = event.type == .leftMouseDown
                && event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .control
            guard isRightClick || isControlClick else { return event }
            if tableView == nil, let bridgeView {
                attach(near: bridgeView)
            }
            guard isVisible,
                  let tableView,
                  !tableView.isHiddenOrHasHiddenAncestor,
                  let window = tableView.window,
                  event.window === window,
                  window.attachedSheet == nil,
                  let hit = window.contentView?.hitTest(event.locationInWindow),
                  hit === tableView || hit.isDescendant(of: tableView) else { return event }
            let localPoint = tableView.convert(event.locationInWindow, from: nil)
            guard tableView.visibleRect.contains(localPoint) else { return event }
            let row = tableView.row(at: localPoint)
            guard row >= 0,
                  let rowView = tableView.rowView(atRow: row, makeIfNecessary: false),
                  let questionID = Self.questionID(in: rowView),
                  let built = makeMenu(questionID) else { return event }
            let screenPoint = Self.popupScreenPoint(for: event.locationInWindow, in: window)
            DispatchQueue.main.async { [weak self, weak rowView] in
                self?.present(built, at: screenPoint, highlightRowView: rowView)
            }
            return nil
        }

        private func present(_ built: QuestionListBuiltMenu, at screenPoint: NSPoint, highlightRowView: NSView?) {
            activeTargets = built.targets
            var ring: CALayer?
            if let rowView = highlightRowView {
                rowView.wantsLayer = true
                let overlay = CALayer()
                overlay.frame = rowView.bounds.insetBy(dx: 2, dy: 1)
                overlay.cornerRadius = 6
                overlay.borderWidth = 1.5
                overlay.borderColor = NSColor.controlAccentColor.cgColor
                rowView.layer?.addSublayer(overlay)
                ring = overlay
            }
            defer { ring?.removeFromSuperlayer() }
            built.menu.popUp(positioning: nil, at: screenPoint, in: nil)
        }

        static func popupScreenPoint(for locationInWindow: NSPoint, in window: NSWindow) -> NSPoint {
            window.convertPoint(toScreen: locationInWindow)
        }

        static func questionID(in view: NSView) -> String? {
            if let anchor = view as? QuestionRowIdentityView { return anchor.questionID }
            for sub in view.subviews {
                if let found = questionID(in: sub) { return found }
            }
            return nil
        }

        private static func findNearestTableView(from view: NSView) -> NSTableView? {
            // SwiftUI places `.background(Bridge)` immediately before the target List's host view.
            if let host = view.superview,
               let container = host.superview,
               let idx = container.subviews.firstIndex(where: { $0 === host }) {
                if idx + 1 < container.subviews.count,
                   let siblingTable = findTableView(in: container.subviews[idx + 1]) {
                    return siblingTable
                }
                if idx > 0,
                   let prevTable = findTableView(in: container.subviews[idx - 1]) {
                    return prevTable
                }
            }
            let bridgePoint = view.convert(NSPoint.zero, to: nil)
            var root: NSView? = view.superview
            for _ in 0..<6 {
                guard let current = root else { break }
                let tables = collectTableViews(in: current)
                if let anchored = tables.first(where: { questionID(in: $0) != nil }) {
                    return anchored
                }
                if let containing = tables.first(where: {
                    let target = $0.enclosingScrollView ?? $0
                    return target.convert(target.bounds, to: nil).insetBy(dx: -2, dy: -2).contains(bridgePoint)
                }) {
                    return containing
                }
                if let first = tables.first { return first }
                root = current.superview
            }
            return nil
        }

        private static func findTableView(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for sub in view.subviews {
                if let found = findTableView(in: sub) { return found }
            }
            return nil
        }

        private static func collectTableViews(in view: NSView) -> [NSTableView] {
            var result: [NSTableView] = []
            if let table = view as? NSTableView { result.append(table) }
            for sub in view.subviews { result.append(contentsOf: collectTableViews(in: sub)) }
            return result
        }
    }
}

/// Lightweight native Markdown block renderer matching Obsidian's visual rhythm:
/// unordered bullets (`•` / `◦`), ordered numbers (`1.` `2.` `3.`) with hanging indent,
/// and inline bold + code pills via cached `InterviewDocuments.styledAnswer`.
struct InterviewMarkdownView: View {
    let text: String
    var fontSize: CGFloat = 14
    var libraryRoot: URL? = nil
    @Environment(\.interviewLibraryRoot) private var envLibraryRoot

    enum Block: Equatable {
        case spacer
        case heading(level: Int, body: String)
        case divider
        case blockquote(String)
        case table(headers: [String], rows: [[String]])
        case bullet(level: Int, body: String)
        case ordered(number: String, level: Int, body: String)
        case paragraph(String)
        case codeBlock(language: String, code: String)
        case image(alt: String, source: String)
    }

    private static let imageTokenRegex = try? NSRegularExpression(pattern: #"!\[([^\]]*)\]\(([^)\n]+)\)"#)

    private static func parseImageDestination(_ rawTarget: String) -> String {
        let trimmed = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("<"), let close = trimmed.firstIndex(of: ">") {
            return String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
        }
        // Strip optional trailing Markdown title like `path.png "title"` or `path.png 'title'`
        if let quoteRange = trimmed.range(of: #"\s+["'][^"']*["']$"#, options: .regularExpression) {
            return String(trimmed[..<quoteRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    private static func splitTextAndImages(_ line: String) -> (remainingText: String, images: [(alt: String, source: String)]) {
        guard line.contains("!["), let regex = imageTokenRegex else { return (line, []) }
        // Collect inline backtick spans so `![alt](path)` inside inline code is preserved verbatim.
        var codeSpans: [NSRange] = []
        let ns = line as NSString
        var scan = 0
        while scan < ns.length {
            let start = ns.range(of: "`", range: NSRange(location: scan, length: ns.length - scan))
            if start.location == NSNotFound { break }
            let end = ns.range(of: "`", range: NSRange(location: start.location + 1, length: ns.length - start.location - 1))
            if end.location == NSNotFound { break }
            codeSpans.append(NSRange(location: start.location, length: end.location - start.location + 1))
            scan = end.location + 1
        }

        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            .filter { m in !codeSpans.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) }
        guard !matches.isEmpty else { return (line, []) }

        var images: [(String, String)] = []
        var mutable = line
        for m in matches {
            let alt = ns.substring(with: m.range(at: 1))
            let src = parseImageDestination(ns.substring(with: m.range(at: 2)))
            if !src.isEmpty { images.append((alt, src)) }
        }
        for m in matches.reversed() {
            if let r = Range(m.range, in: mutable) {
                mutable.replaceSubrange(r, with: "")
            }
        }
        return (mutable.trimmingCharacters(in: .whitespaces), images)
    }

    private final class ParsedBlocksBox: NSObject {
        let value: [Block]
        init(_ value: [Block]) { self.value = value }
    }

    nonisolated(unsafe) private static let blocksCache: NSCache<NSString, ParsedBlocksBox> = {
        let cache = NSCache<NSString, ParsedBlocksBox>()
        cache.countLimit = 512
        return cache
    }()

    static func parseBlocks(_ text: String) -> [Block] {
        let cacheKey = text as NSString
        if let hit = blocksCache.object(forKey: cacheKey) { return hit.value }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")
        var blocks: [Block] = []
        var idx = 0

        while idx < rawLines.count {
            let raw = rawLines[idx]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            if let fence = parseOpeningFence(raw: raw, trimmed: trimmed) {
                var codeLines: [String] = []
                idx += 1
                while idx < rawLines.count {
                    let candidate = rawLines[idx]
                    let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                    if isClosingFence(candidateTrimmed, char: fence.char, minLength: fence.length) {
                        idx += 1
                        break
                    }
                    codeLines.append(stripIndent(candidate, maxSpaces: fence.indent))
                    idx += 1
                }
                blocks.append(.codeBlock(language: fence.language, code: codeLines.joined(separator: "\n")))
                continue
            }

            if trimmed.isEmpty {
                blocks.append(.spacer)
            } else if isDividerLine(trimmed) {
                blocks.append(.divider)
            } else if let heading = parseHeadingLine(trimmed) {
                blocks.append(.heading(level: heading.level, body: heading.body))
            } else if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while idx < rawLines.count {
                    let qTrim = rawLines[idx].trimmingCharacters(in: .whitespaces)
                    guard qTrim.hasPrefix(">") else { break }
                    var content = String(qTrim.dropFirst())
                    if content.hasPrefix(" ") { content = String(content.dropFirst()) }
                    quoteLines.append(content)
                    idx += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            } else if idx + 1 < rawLines.count,
                      let headers = parseTableRow(trimmed),
                      isTableSeparator(rawLines[idx + 1].trimmingCharacters(in: .whitespaces), expectedCount: headers.count) {
                var tableRows: [[String]] = []
                idx += 2
                while idx < rawLines.count {
                    let rTrim = rawLines[idx].trimmingCharacters(in: .whitespaces)
                    guard !rTrim.isEmpty, rTrim.contains("|"), let cells = parseTableRow(rTrim) else { break }
                    tableRows.append(cells)
                    idx += 1
                }
                blocks.append(.table(headers: headers, rows: tableRows))
                continue
            } else {
                let leadingSpaces = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
                let level = min(2, leadingSpaces / 2)
                if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                    let (bodyText, imgs) = splitTextAndImages(String(trimmed.dropFirst(2)))
                    if !bodyText.isEmpty { blocks.append(.bullet(level: level, body: bodyText)) }
                    for img in imgs { blocks.append(.image(alt: img.alt, source: img.source)) }
                } else if let dot = trimmed.firstIndex(of: "."), dot > trimmed.startIndex,
                          trimmed[..<dot].allSatisfy(\.isNumber),
                          trimmed.index(after: dot) < trimmed.endIndex,
                          trimmed[trimmed.index(after: dot)] == " " {
                    let bodyStart = trimmed.index(dot, offsetBy: 2)
                    let (bodyText, imgs) = splitTextAndImages(String(trimmed[bodyStart...]))
                    if !bodyText.isEmpty {
                        blocks.append(.ordered(number: String(trimmed[..<dot]) + ".", level: level, body: bodyText))
                    }
                    for img in imgs { blocks.append(.image(alt: img.alt, source: img.source)) }
                } else {
                    let (bodyText, imgs) = splitTextAndImages(trimmed)
                    if !bodyText.isEmpty { blocks.append(.paragraph(bodyText)) }
                    for img in imgs { blocks.append(.image(alt: img.alt, source: img.source)) }
                }
            }
            idx += 1
        }
        blocksCache.setObject(ParsedBlocksBox(blocks), forKey: cacheKey)
        return blocks
    }

    private static func isDividerLine(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3, let first = stripped.first, first == "-" || first == "*" || first == "_" else { return false }
        return stripped.allSatisfy { $0 == first }
    }

    private static func parseHeadingLine(_ trimmed: String) -> (level: Int, body: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        let body = rest.trimmingCharacters(in: .whitespaces)
        return body.isEmpty ? nil : (hashes, body)
    }

    private static func parseTableRow(_ trimmed: String) -> [String]? {
        guard trimmed.contains("|") else { return nil }
        var inner = trimmed
        if inner.hasPrefix("|") { inner = String(inner.dropFirst()) }
        if inner.hasSuffix("|") { inner = String(inner.dropLast()) }
        let cells = inner.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count >= 2 ? cells : nil
    }

    private static func isTableSeparator(_ trimmed: String, expectedCount: Int) -> Bool {
        guard let cells = parseTableRow(trimmed), cells.count >= 2 else { return false }
        return cells.allSatisfy { cell in
            let s = cell.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            return s.count >= 1 && s.allSatisfy { $0 == "-" }
        } && abs(cells.count - expectedCount) <= 1
    }

    private static func parseOpeningFence(raw: String, trimmed: String) -> (char: Character, length: Int, indent: Int, language: String)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let fenceLen = trimmed.prefix(while: { $0 == first }).count
        guard fenceLen >= 3 else { return nil }
        let rest = String(trimmed.dropFirst(fenceLen)).trimmingCharacters(in: .whitespaces)
        if first == "`" && rest.contains("`") { return nil }
        let indent = raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
        return (first, fenceLen, indent, rest)
    }

    private static func isClosingFence(_ trimmed: String, char: Character, minLength: Int) -> Bool {
        trimmed.count >= minLength && trimmed.allSatisfy { $0 == char }
    }

    private static func stripIndent(_ line: String, maxSpaces: Int) -> String {
        guard maxSpaces > 0 else { return line }
        var removed = 0
        var i = line.startIndex
        while i < line.endIndex && removed < maxSpaces {
            if line[i] == " " {
                removed += 1
                i = line.index(after: i)
            } else if line[i] == "\t" {
                removed += 2
                i = line.index(after: i)
            } else {
                break
            }
        }
        return String(line[i...])
    }

    var body: some View {
        let blocks = Self.parseBlocks(text)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, kind in
                switch kind {
                case .spacer:
                    Color.clear.frame(height: 4)
                case .heading(let level, let body):
                    let size: CGFloat = switch level {
                    case 1: fontSize + 5
                    case 2: fontSize + 3
                    case 3: fontSize + 1.5
                    default: fontSize + 0.5
                    }
                    Text(InterviewDocuments.styledAnswer(body))
                        .font(.system(size: size, weight: .semibold))
                        .foregroundStyle(DQStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, level <= 2 ? 8 : 5)
                        .padding(.bottom, 2)
                case .divider:
                    Rectangle().fill(DQStyle.line).frame(height: 1).padding(.vertical, 6)
                case .blockquote(let body):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5).fill(DQStyle.accent.opacity(0.6)).frame(width: 3)
                        Text(InterviewDocuments.styledAnswer(body))
                            .font(.system(size: fontSize - 0.5)).lineSpacing(5)
                            .foregroundStyle(DQStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.vertical, 2)
                case .table(let headers, let rows):
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 0) {
                                ForEach(Array(headers.enumerated()), id: \.offset) { cIdx, h in
                                    Text(InterviewDocuments.styledAnswer(h))
                                        .font(.system(size: fontSize - 1.5, weight: .semibold))
                                        .foregroundStyle(DQStyle.ink)
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .frame(minWidth: 110, maxWidth: 260, alignment: .leading)
                                    if cIdx < headers.count - 1 {
                                        Rectangle().fill(DQStyle.line).frame(width: 1)
                                    }
                                }
                            }
                            .background(DQStyle.soft.opacity(0.45))
                            ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                                Rectangle().fill(DQStyle.line).frame(height: 1)
                                HStack(spacing: 0) {
                                    ForEach(0..<headers.count, id: \.self) { cIdx in
                                        let cell = cIdx < row.count ? row[cIdx] : ""
                                        Text(InterviewDocuments.styledAnswer(cell))
                                            .font(.system(size: fontSize - 1.5))
                                            .foregroundStyle(DQStyle.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.horizontal, 10).padding(.vertical, 6)
                                            .frame(minWidth: 110, maxWidth: 260, alignment: .leading)
                                        if cIdx < headers.count - 1 {
                                            Rectangle().fill(DQStyle.line).frame(width: 1)
                                        }
                                    }
                                }
                                .background(rIdx % 2 == 1 ? DQStyle.canvas.opacity(0.5) : Color.clear)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                        .dqHorizontalMouseScroll()
                    }
                    .padding(.vertical, 4)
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
                case .codeBlock(let language, let code):
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            if !language.isEmpty {
                                Text(language)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DQStyle.secondary)
                                    .padding(.leading, 2)
                            }
                            Spacer()
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(code, forType: .string)
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(DQStyle.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("复制代码")
                        }
                        HighlightedCodeBlock(code: code)
                    }
                    .padding(.vertical, 4)
                case .image(let alt, let source):
                    InterviewMarkdownImageBlock(alt: alt, source: source, libraryRoot: libraryRoot ?? envLibraryRoot)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Renders the question-row trailing indicator:
/// - Starred + Bookmarked: golden rounded 5-point star with an embedded deep-blue bookmark silhouette
/// - Starred only: golden 5-point star
/// - Bookmarked only: classic accent bookmark
private struct QuestionMarkBadge: View {
    let isBookmarked: Bool
    let isStarred: Bool
    let isSelected: Bool

    private var starColor: Color {
        isSelected
            ? Color(red: 0.99, green: 0.88, blue: 0.28)
            : Color(red: 0.96, green: 0.66, blue: 0.12)
    }

    private var innerBookmarkColor: Color {
        Color(red: 0.11, green: 0.30, blue: 0.85)
    }

    var body: some View {
        if isStarred && isBookmarked {
            Canvas { ctx, size in
                let sx = size.width / 16.0
                let sy = size.height / 16.0
                let star = Self.roundedStarPath(sx: sx, sy: sy)
                ctx.fill(star, with: .color(starColor))
                ctx.stroke(star, with: .color(starColor), style: StrokeStyle(lineWidth: 0.9 * sx, lineJoin: .round))

                let bm = Self.innerBookmarkPath(sx: sx, sy: sy)
                ctx.fill(bm, with: .color(innerBookmarkColor))
            }
            .frame(width: 16, height: 16)
            .help("已标记 · 已加入背诵题库")
        } else if isStarred {
            Image(systemName: "star.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(starColor)
                .frame(width: 16, height: 16)
                .help("已标记题目")
        } else if isBookmarked {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 10))
                .foregroundStyle(isSelected ? .white.opacity(0.9) : DQStyle.accent)
                .help("已加入背诵题库")
        }
    }

    private static func roundedStarPath(sx: CGFloat, sy: CGFloat) -> Path {
        let pts: [(CGFloat, CGFloat)] = [
            (8.00, 0.70), (10.44, 4.94), (15.32, 5.92), (11.95, 9.58), (12.53, 14.53),
            (8.00, 12.45), (3.47, 14.53), (4.05, 9.58), (0.68, 5.92), (5.56, 4.94)
        ]
        var p = Path()
        for (i, pt) in pts.enumerated() {
            let point = CGPoint(x: pt.0 * sx, y: pt.1 * sy)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }

    private static func innerBookmarkPath(sx: CGFloat, sy: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 6.10 * sx, y: 5.55 * sy))
        p.addLine(to: CGPoint(x: 9.90 * sx, y: 5.55 * sy))
        p.addLine(to: CGPoint(x: 9.90 * sx, y: 11.15 * sy))
        p.addLine(to: CGPoint(x: 8.00 * sx, y: 9.75 * sy))
        p.addLine(to: CGPoint(x: 6.10 * sx, y: 11.15 * sy))
        p.closeSubpath()
        return p
    }
}
