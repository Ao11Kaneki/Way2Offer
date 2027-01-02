import SwiftUI
import AppKit

struct PersonalInterviewListColumn: View {
    let interviews: [PersonalInterview]
    var categories: [String] = PersonalInterview.defaultCategories
    let questionsByID: [String: InterviewQuestion]
    @Binding var selectedID: String?
    @Binding var search: String
    var openImport: () -> Void
    var onOpenInNewTab: ((String) -> Void)? = nil
    var onAddCategory: ((String) -> Void)? = nil
    var onRenameCategory: ((String, String) -> Void)? = nil
    var onDeleteCategory: ((String) -> Void)? = nil
    var onMoveCategory: ((PersonalInterview, String) -> Void)? = nil
    var onCollapse: (() -> Void)? = nil

    @State private var categoryFilter = ""
    @State private var companyFilter = ""
    @State private var resultFilter = ""
    @State private var showAddCategory = false
    @State private var newCategoryDraft = ""
    @State private var renamingCategory: String?
    @State private var renameCategoryDraft = ""

    private static let uncategorizedToken = "__uncategorized__"

    private var uncategorizedCount: Int {
        interviews.filter { $0.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private func categoryCount(_ name: String) -> Int {
        interviews.filter { $0.category.trimmingCharacters(in: .whitespacesAndNewlines) == name }.count
    }

    private var companies: [String] {
        let base = interviews.filter { matchesCategory($0) }
        return Array(Set(base.map { $0.company.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }

    private func matchesCategory(_ item: PersonalInterview) -> Bool {
        if categoryFilter.isEmpty { return true }
        let cat = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if categoryFilter == Self.uncategorizedToken { return cat.isEmpty }
        return cat == categoryFilter
    }

    private var filtered: [PersonalInterview] {
        interviews.filter { item in
            if !matchesCategory(item) { return false }
            if !companyFilter.isEmpty && item.company != companyFilter { return false }
            if !resultFilter.isEmpty && item.result != resultFilter { return false }
            guard !search.isEmpty else { return true }
            if item.company.localizedCaseInsensitiveContains(search)
                || item.category.localizedCaseInsensitiveContains(search)
                || item.role.localizedCaseInsensitiveContains(search)
                || item.round.localizedCaseInsensitiveContains(search)
                || item.date.localizedCaseInsensitiveContains(search)
                || item.result.localizedCaseInsensitiveContains(search)
                || item.notes.localizedCaseInsensitiveContains(search)
                || item.sourceName.localizedCaseInsensitiveContains(search) {
                return true
            }
            return item.items.contains { entry in
                entry.rawQuestion.localizedCaseInsensitiveContains(search)
                    || entry.followups.contains { $0.q.localizedCaseInsensitiveContains(search) || $0.a.localizedCaseInsensitiveContains(search) }
                    || entry.note.localizedCaseInsensitiveContains(search)
                    || entry.linkedQuestionIDs.contains { qid in
                        qid.localizedCaseInsensitiveContains(search)
                            || (questionsByID[qid]?.displayID.localizedCaseInsensitiveContains(search) == true)
                            || (questionsByID[qid]?.title.localizedCaseInsensitiveContains(search) == true)
                    }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("个人面经").font(.system(size: 13, weight: .semibold))
                Text("\(filtered.count) 场").font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                Spacer()
                Button {
                    openImport()
                } label: {
                    Label("导入", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(DQButtonStyle())
                .help("导入个人真实面经（提取题目、标记项目并关联知识库）")
                if let onCollapse {
                    Button(action: onCollapse) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("收起面经列表")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            categoryStrip
            if !interviews.isEmpty {
                HStack(spacing: 6) {
                    Menu {
                        Button("全部公司") { companyFilter = "" }
                        if !companies.isEmpty {
                            Divider()
                            ForEach(companies, id: \.self) { c in
                                Button(c) { companyFilter = c }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(companyFilter.isEmpty ? "全部公司" : companyFilter)
                                .font(.system(size: 11, weight: .medium)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(!companyFilter.isEmpty ? DQStyle.accent : DQStyle.ink)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(!companyFilter.isEmpty ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(!companyFilter.isEmpty ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()

                    Menu {
                        Button("全部结果") { resultFilter = "" }
                        Divider()
                        ForEach(["通过", "未通过", "待结果"], id: \.self) { r in
                            Button(r) { resultFilter = r }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(resultFilter.isEmpty ? "全部结果" : resultFilter)
                                .font(.system(size: 11, weight: .medium)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                        }
                        .foregroundStyle(!resultFilter.isEmpty ? DQStyle.accent : DQStyle.ink)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(!resultFilter.isEmpty ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(!resultFilter.isEmpty ? DQStyle.accent.opacity(0.4) : DQStyle.line, lineWidth: 1))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()

                    Spacer(minLength: 0)
                    if !categoryFilter.isEmpty || !companyFilter.isEmpty || !resultFilter.isEmpty {
                        Button("重置") { categoryFilter = ""; companyFilter = ""; resultFilter = "" }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            Divider().overlay(DQStyle.line)

            if filtered.isEmpty {
                VStack(spacing: 12) {
                    InterviewEmptyState(
                        icon: "person.text.rectangle",
                        title: interviews.isEmpty ? "还没有个人面经" : "没有匹配的场次",
                        detail: interviews.isEmpty
                            ? "导入个人真实面经后，全部问题独立保留，仅关联知识库已有题并置顶高频考点。"
                            : "调整筛选条件或换个关键词试试。"
                    )
                    if interviews.isEmpty {
                        Button("导入个人面经") { openImport() }
                            .buttonStyle(DQButtonStyle(prominent: true))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filtered) { item in
                            row(item)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ item: PersonalInterview) -> some View {
        let active = selectedID == item.id
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.displayTitle)
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? DQStyle.accent : DQStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if item.needsProjectReview {
                    Text("待标项目")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DQStyle.warning)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.warning.opacity(0.14), in: Capsule())
                }
                if !item.result.isEmpty {
                    resultPill(item.result)
                }
            }
            HStack(spacing: 6) {
                let rowSub: String = {
                    if categoryFilter.isEmpty && !item.category.isEmpty {
                        return item.subtitle.isEmpty ? item.category : "\(item.category) · \(item.subtitle)"
                    }
                    return item.subtitle
                }()
                Text(rowSub)
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(item.items.isEmpty ? "仅记录" : "\(item.items.count) 题")
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(active ? DQStyle.soft : DQStyle.surface.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? DQStyle.accent.opacity(0.28) : DQStyle.line.opacity(0.6)))
        .contentShape(Rectangle())
        .onTapGesture {
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount >= 2, let onOpenInNewTab {
                onOpenInNewTab(item.id)
            } else {
                selectedID = item.id
            }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onOpenInNewTab?(item.id)
            }
        )
        .accessibilityAddTraits(.isButton)
        .help("单击切换 · 双击在新标签页打开")
        .contextMenu {
            if let onOpenInNewTab {
                Button("在新标签页打开") { onOpenInNewTab(item.id) }
            }
            if let onMoveCategory {
                Menu("移动到分类") {
                    ForEach(categories, id: \.self) { cat in
                        Button {
                            onMoveCategory(item, cat)
                        } label: {
                            if item.category == cat {
                                Label(cat, systemImage: "checkmark")
                            } else {
                                Text(cat)
                            }
                        }
                    }
                    if !item.category.isEmpty {
                        Divider()
                        Button("移出分类（未分类）") { onMoveCategory(item, "") }
                    }
                }
            }
        }
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                categoryChip(title: "全部", count: interviews.count, active: categoryFilter.isEmpty) {
                    categoryFilter = ""
                }
                ForEach(categories, id: \.self) { cat in
                    let count = categoryCount(cat)
                    categoryChip(title: cat, count: count > 0 ? count : nil, active: categoryFilter == cat) {
                        categoryFilter = (categoryFilter == cat) ? "" : cat
                    }
                    .contextMenu {
                        if onRenameCategory != nil {
                            Button("重命名分类…") {
                                renamingCategory = cat
                                renameCategoryDraft = cat
                            }
                        }
                        if let onDeleteCategory {
                            Button("删除分类", role: .destructive) {
                                if categoryFilter == cat { categoryFilter = "" }
                                onDeleteCategory(cat)
                            }
                        }
                    }
                }
                if uncategorizedCount > 0 {
                    categoryChip(title: "未分类", count: uncategorizedCount, active: categoryFilter == Self.uncategorizedToken) {
                        categoryFilter = (categoryFilter == Self.uncategorizedToken) ? "" : Self.uncategorizedToken
                    }
                }
                if let onAddCategory {
                    Button {
                        newCategoryDraft = ""
                        showAddCategory = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .frame(width: 24, height: 22)
                            .background(DQStyle.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(DQStyle.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("新建分类（如：日常实习、暑期实习、秋招；右键分类可重命名或删除）")
                    .popover(isPresented: $showAddCategory, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("新建个人面经分类")
                                .font(.system(size: 12, weight: .semibold))
                            TextField("如：秋招提前批、大厂专项", text: $newCategoryDraft)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 200)
                                .onSubmit { commitAddCategory(onAddCategory) }
                            HStack {
                                Spacer()
                                Button("取消") { showAddCategory = false }.buttonStyle(DQButtonStyle())
                                Button("创建") { commitAddCategory(onAddCategory) }
                                    .buttonStyle(DQButtonStyle(prominent: true))
                                    .disabled(newCategoryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .alert("重命名分类", isPresented: Binding(get: { renamingCategory != nil }, set: { if !$0 { renamingCategory = nil } })) {
            TextField("新分类名称", text: $renameCategoryDraft)
            Button("取消", role: .cancel) { renamingCategory = nil }
            Button("保存") {
                if let oldName = renamingCategory {
                    let clean = renameCategoryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        if categoryFilter == oldName { categoryFilter = clean }
                        onRenameCategory?(oldName, clean)
                    }
                }
                renamingCategory = nil
            }
        }
    }

    private func commitAddCategory(_ handler: (String) -> Void) {
        let clean = newCategoryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        handler(clean)
        categoryFilter = clean
        newCategoryDraft = ""
        showAddCategory = false
    }

    private func categoryChip(title: String, count: Int?, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11, weight: active ? .semibold : .medium)).lineLimit(1)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .medium)).monospacedDigit()
                        .foregroundStyle(active ? DQStyle.accent : DQStyle.secondary)
                }
            }
            .foregroundStyle(active ? DQStyle.accent : DQStyle.ink.opacity(0.85))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(active ? DQStyle.soft : DQStyle.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? DQStyle.accent.opacity(0.42) : DQStyle.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func resultPill(_ value: String) -> some View {
        let color: Color = switch value {
        case "通过": Color(nsColor: .systemGreen)
        case "未通过": Color(nsColor: .systemRed)
        default: Color(nsColor: .systemOrange)
        }
        return Text(value)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct PersonalInterviewDetailColumn: View {
    @ObservedObject var store: InterviewStore
    let interview: PersonalInterview?
    let questionsByID: [String: InterviewQuestion]
    @Binding var focusDetail: Bool
    var showFocusToggle: Bool = true
    var onJumpToQuestion: (String) -> Void
    var onSelectInterview: ((String) -> Void)? = nil
    var onCreateNextRound: ((PersonalInterview) -> Void)? = nil
    var onDeleted: () -> Void
    var onCollapse: (() -> Void)? = nil

    @State private var editing = false
    @State private var company = ""
    @State private var role = ""
    @State private var round = ""
    @State private var date = ""
    @State private var category = ""
    @State private var result = "待结果"
    @State private var showQuickNewCategory = false
    @State private var quickNewCategoryDraft = ""
    @State private var jdID = ""
    @State private var previousInterviewID = ""
    @State private var notes = ""
    @State private var rawTextDraft = ""
    @State private var expandedLinked = Set<String>()
    @State private var confirmingDelete = false
    @State private var linkingItemIndex: Int?
    @State private var promotingItemIndex: Int?
    @State private var editingItems = false
    @State private var draftItems: [PersonalInterviewItem] = []
    @State private var editingNoteIndex: Int?
    @State private var noteDraft = ""
    @State private var coveredDraft = ""
    @State private var missedDraft = ""
    @State private var editingFollowupKey: String?
    @State private var followupAnswerDraft = ""
    @State private var generatingNoteAI = false
    @State private var aiNoteTask: Task<Void, Never>?
    @State private var noteAINotice: String?
    @State private var noteAIError: String?
    @State private var headerNotice: String?
    @State private var showRawText = false

    var body: some View {
        VStack(spacing: 0) {
            if let onCollapse {
                HStack {
                    Spacer()
                    Button(action: onCollapse) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("收起详情栏")
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                Rectangle().fill(DQStyle.line).frame(height: 1)
            }
            Group {
            if let interview {
                let items = activeItems(for: interview)
                let series = PersonalInterview.chain(containing: interview.id, in: store.personalInterviews)
                let projNames = Dictionary(store.projects.map { ($0.text("id"), $0.text("name")) }, uniquingKeysWith: { first, _ in first })
                let expNames = Dictionary(store.experiences.map { ($0.text("id"), $0.text("name")) }, uniquingKeysWith: { first, _ in first })
                Group {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        header(interview, series: series)
                            .textSelection(.enabled)
                        if series.count > 1 {
                            roundChainCard(current: interview, chain: series)
                        }
                        if interview.needsProjectReview {
                            pendingProjectReviewBanner(interview)
                        }
                        if editing {
                            editorCard(interview)
                        } else if !interview.notes.isEmpty {
                            notesCard(interview.notes)
                                .textSelection(.enabled)
                        }
                        if !items.isEmpty || editingItems {
                            Divider().overlay(DQStyle.line)
                            questionsHeader(interview)
                            ForEach(Array(items.enumerated()), id: \.offset) { idx, entry in
                                personalItemCard(interview: interview, idx: idx, entry: entry, projNames: projNames, expNames: expNames)
                                    .textSelection(.enabled)
                            }
                            if !interview.rawText.isEmpty {
                                Divider().overlay(DQStyle.line)
                                DisclosureGroup("查看原始面经原文", isExpanded: $showRawText) {
                                    if showRawText {
                                        Text(interview.rawText)
                                            .font(.system(size: 12.5))
                                            .lineSpacing(5)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(12)
                                            .background(DQStyle.canvas.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line.opacity(0.7)))
                                            .padding(.top, 6)
                                            .textSelection(.enabled)
                                    }
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DQStyle.secondary)
                            }
                        } else if !interview.rawText.isEmpty {
                            Divider().overlay(DQStyle.line)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("面试记录")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(DQStyle.secondary)
                                InterviewMarkdownView(text: interview.rawText, fontSize: 13.5, libraryRoot: store.root)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(14)
                                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
                            }
                        } else if interview.notes.isEmpty {
                            Divider().overlay(DQStyle.line)
                            Text("仅记录场次信息，未拆分具体题目（可在右上角「操作」中补充题目或编辑原文）。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(DQStyle.secondary)
                        }
                    }
                    .padding(24)
                }
                .id(interview.id)
                }
                .onChange(of: interview.id) { _, _ in
                    aiNoteTask?.cancel()
                    aiNoteTask = nil
                    editing = false
                    editingItems = false
                    draftItems = []
                    expandedLinked = []
                    showRawText = false
                    linkingItemIndex = nil
                    promotingItemIndex = nil
                    editingNoteIndex = nil
                    noteDraft = ""
                    generatingNoteAI = false
                    noteAINotice = nil
                    noteAIError = nil
                    headerNotice = nil
                }
                .onDisappear {
                    aiNoteTask?.cancel()
                    aiNoteTask = nil
                }
                .sheet(isPresented: Binding(
                    get: { linkingItemIndex != nil },
                    set: { if !$0 { linkingItemIndex = nil } }
                )) {
                    if let idx = linkingItemIndex, idx < activeItems(for: interview).count {
                        let targetItem = activeItems(for: interview)[idx]
                        PersonalQuestionLinkPickerSheet(
                            questions: store.questions,
                            projects: store.projects,
                            experiences: store.experiences,
                            rawQuestion: targetItem.rawQuestion,
                            projectIDs: targetItem.projectIDs,
                            experienceIDs: targetItem.experienceIDs,
                            selectedIDs: targetItem.linkedQuestionIDs
                        ) { pickedIDs in
                            var items = activeItems(for: interview)
                            guard idx < items.count else { return }
                            items[idx].linkedQuestionIDs = pickedIDs
                            items[idx].linkedFollowups = items[idx].linkedFollowups.filter { pickedIDs.contains($0.questionID) }
                            items[idx].questionID = pickedIDs.first ?? ""
                            for qid in pickedIDs {
                                if let q = questionsByID[qid] {
                                    if q.section == "项目" && !q.project.isEmpty && !items[idx].projectIDs.contains(q.project) {
                                        items[idx].projectIDs.append(q.project)
                                    }
                                    if q.section == "实习/正职" && !q.experience.isEmpty && !items[idx].experienceIDs.contains(q.experience) {
                                        items[idx].experienceIDs.append(q.experience)
                                    }
                                }
                            }
                            if editingItems {
                                draftItems = items
                            } else {
                                store.perform {
                                    try store.updatePersonalInterviewItems(interview, items: items)
                                }
                            }
                        }
                    }
                }
                .sheet(isPresented: Binding(
                    get: { promotingItemIndex != nil },
                    set: { if !$0 { promotingItemIndex = nil } }
                )) {
                    if let idx = promotingItemIndex, idx < activeItems(for: interview).count {
                        let targetItem = activeItems(for: interview)[idx]
                        let initialSection: String = {
                            if targetItem.projectIDs.count == 1 && targetItem.experienceIDs.isEmpty { return "项目" }
                            if targetItem.experienceIDs.count == 1 && targetItem.projectIDs.isEmpty { return "实习/正职" }
                            return "八股"
                        }()
                        InterviewQuestionEditor(
                            store: store,
                            initialSection: initialSection,
                            initialProject: initialSection == "项目" ? (targetItem.projectIDs.first ?? "") : "",
                            initialExperience: initialSection == "实习/正职" ? (targetItem.experienceIDs.first ?? "") : "",
                            initialTitle: targetItem.rawQuestion,
                            initialAnswer: targetItem.note,
                            onCreated: { newID in
                                var items = activeItems(for: interview)
                                guard idx < items.count else { return }
                                if !items[idx].linkedQuestionIDs.contains(newID) {
                                    items[idx].linkedQuestionIDs.append(newID)
                                }
                                if items[idx].questionID.isEmpty { items[idx].questionID = newID }
                                if editingItems {
                                    draftItems = items
                                } else {
                                    store.perform {
                                        try store.updatePersonalInterviewItems(interview, items: items)
                                    }
                                }
                            },
                            onOpenExisting: { existingID in
                                promotingItemIndex = nil
                                onJumpToQuestion(existingID)
                            }
                        )
                    }
                }
                .confirmationDialog("删除这场个人面经？", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("删除场次并回退相关题目个人计数", role: .destructive) {
                        store.perform {
                            try store.deletePersonalInterview(interview)
                            onDeleted()
                        }
                    }
                } message: {
                    Text("将移除「\(interview.displayTitle)」并从相关题目的个人面经计数中扣除本场记录，原题卡仍会保留。")
                }
            } else {
                InterviewEmptyState(
                    icon: "doc.text.magnifyingglass",
                    title: "选择一场个人面经",
                    detail: ""
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        }
        .frame(minWidth: 250, maxWidth: .infinity, maxHeight: .infinity)
    }

    private func activeItems(for interview: PersonalInterview) -> [PersonalInterviewItem] {
        editingItems ? draftItems : interview.items
    }

    private func pendingProjectReviewBanner(_ item: PersonalInterview) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "tag.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(DQStyle.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("待标记项目关联")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DQStyle.ink)
                Text("请为下方每道提取出的题目标记关联的项目/经历并核对知识库关联，确认后点击右侧按钮完成。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
            }
            Spacer(minLength: 8)
            Button("确认完成标记") {
                let itemsToSave = editingItems ? draftItems : item.items
                store.perform {
                    try store.updatePersonalInterviewItems(item, items: itemsToSave, projectReviewStatus: "confirmed")
                    editingItems = false
                }
            }
            .buttonStyle(DQButtonStyle(prominent: true))
            .disabled(store.busy || store.syncing)
        }
        .padding(12)
        .background(DQStyle.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.warning.opacity(0.4)))
    }

    private func header(_ item: PersonalInterview, series: [PersonalInterview]) -> some View {
        let nonAlgIDs = Set(item.items.flatMap(\.linkedQuestionIDs).compactMap { qid -> String? in
            guard let q = questionsByID[qid], !q.isAlgorithm else { return nil }
            return q.id
        })
        let allInMem = !nonAlgIDs.isEmpty && nonAlgIDs.isSubset(of: store.memorizationBankIDs)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(item.displayTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if showFocusToggle {
                    Button {
                        focusDetail.toggle()
                    } label: {
                        Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help(focusDetail ? "还原三栏视图" : "宽屏专注查看")
                }
                Menu {
                    if !nonAlgIDs.isEmpty {
                        Button {
                            store.perform { try store.setMemorizationBank(nonAlgIDs, included: !allInMem) }
                        } label: {
                            Label(allInMem ? "整场移出背诵库" : "整场加入背诵库", systemImage: allInMem ? "bookmark.slash" : "bookmark")
                        }
                    }
                    Button {
                        if editingItems {
                            editingItems = false
                            draftItems = []
                        } else {
                            draftItems = item.items
                            editingItems = true
                        }
                    } label: {
                        Label(editingItems ? "退出标记项目与关联" : "标记项目与关联", systemImage: "tag")
                    }
                    Button {
                        if editing {
                            editing = false
                        } else {
                            company = item.company
                            role = item.role
                            round = item.round
                            date = item.date
                            category = item.category
                            result = item.result.isEmpty ? "待结果" : item.result
                            jdID = store.jobDescriptions.contains(where: { $0.id == item.jdID }) ? item.jdID : ""
                            previousInterviewID = store.personalInterviews.contains(where: { $0.id == item.previousInterviewID }) ? item.previousInterviewID : ""
                            notes = item.notes
                            rawTextDraft = item.rawText
                            editing = true
                        }
                    } label: {
                        Label(editing ? "取消编辑场次" : "编辑场次与复盘", systemImage: "pencil")
                    }
                    if !item.items.isEmpty {
                        Button {
                            if let prompt = store.externalPersonalBatchAnswerPrompt(for: item) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(prompt, forType: .string)
                                headerNotice = "已复制整场口述回答指令，粘贴给外部 Agent 即可批量重写并覆盖入库。"
                            }
                        } label: {
                            Label("复制 Agent 写整场口述回答指令", systemImage: "sparkles")
                        }
                    }
                    if let onCreateNextRound, series.count <= 1 {
                        Button {
                            onCreateNextRound(item)
                        } label: {
                            Label("续录下一轮", systemImage: "plus.circle")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Label("删除本场个人面经", systemImage: "trash")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .semibold))
                        Text("操作")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(DQStyle.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(DQStyle.line, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.busy || store.syncing)
                .help("更多操作：整场背诵库、标记项目与关联、编辑复盘、外部 Agent 写口述回答、删除")
            }

            // Row 1: compact status badge + quiet inline metadata (no duplicate gray pill soup)
            let metaSegments: [String] = [
                item.role.isEmpty ? nil : item.role,
                item.date.isEmpty ? nil : item.date,
                item.items.isEmpty ? nil : "共 \(item.items.count) 题",
                nonAlgIDs.isEmpty ? nil : (allInMem ? "已全在背诵库（\(nonAlgIDs.count) 题）" : "关联 \(nonAlgIDs.count) 道题库卡")
            ].compactMap { $0 }
            if !item.result.isEmpty || !metaSegments.isEmpty {
                HStack(spacing: 8) {
                    if !item.result.isEmpty { resultStatusChip(item.result) }
                    if !metaSegments.isEmpty {
                        Text(metaSegments.joined(separator: " · "))
                            .font(.system(size: 12))
                            .foregroundStyle(DQStyle.secondary)
                            .monospacedDigit()
                            .lineLimit(2)
                    }
                }
            }

            // Row 2: uniform interactive dropdown pills (using .menuStyle(.button) + .buttonStyle(.plain) so macOS preserves pill styling)
            DQFlowLayout(spacing: 6, lineSpacing: 6) {
                Menu {
                    Button {
                        store.perform { try store.updatePersonalInterviewCategory(item, category: "") }
                    } label: {
                        if item.category.isEmpty { Label("不分类（未分类）", systemImage: "checkmark") }
                        else { Text("不分类（未分类）") }
                    }
                    Divider()
                    ForEach(store.personalInterviewCategories, id: \.self) { cat in
                        Button {
                            store.perform { try store.updatePersonalInterviewCategory(item, category: cat) }
                        } label: {
                            if item.category == cat { Label(cat, systemImage: "checkmark") }
                            else { Text(cat) }
                        }
                    }
                    Divider()
                    Button {
                        quickNewCategoryDraft = ""
                        showQuickNewCategory = true
                    } label: {
                        Label("新建分类并归入…", systemImage: "plus")
                    }
                } label: {
                    interactiveMetaPill(
                        icon: "folder",
                        text: item.category.isEmpty ? "设置分类" : item.category,
                        active: !item.category.isEmpty
                    )
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.busy || store.syncing)
                .help(item.category.isEmpty ? "点击设置个人面经分类" : "当前分类：\(item.category)（点击切换或新建）")
                .alert("新建分类并归入当前面经", isPresented: $showQuickNewCategory) {
                    TextField("如：日常实习、暑期实习、秋招", text: $quickNewCategoryDraft)
                    Button("取消", role: .cancel) {}
                    Button("确定") {
                        let clean = quickNewCategoryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        store.perform { try store.updatePersonalInterviewCategory(item, category: clean) }
                    }
                }
                if !store.jobDescriptions.isEmpty {
                    let linkedJD = store.jobDescriptions.first { $0.id == item.jdID }
                    Menu {
                        Button {
                            store.perform { try store.updatePersonalInterviewJD(item, jdID: "") }
                        } label: {
                            if linkedJD == nil { Label("不关联岗位 JD", systemImage: "checkmark") }
                            else { Text("不关联岗位 JD") }
                        }
                        Divider()
                        ForEach(store.jobDescriptions) { jd in
                            Button {
                                store.perform { try store.updatePersonalInterviewJD(item, jdID: jd.id) }
                            } label: {
                                if linkedJD?.id == jd.id { Label(jd.displayTitle, systemImage: "checkmark") }
                                else { Text(jd.displayTitle) }
                            }
                        }
                    } label: {
                        interactiveMetaPill(
                            icon: "briefcase",
                            text: linkedJD.map { "JD · \($0.displayTitle)" } ?? "关联 JD",
                            active: linkedJD != nil,
                            maxWidth: 230
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(store.busy || store.syncing)
                    .help(linkedJD.map { "已关联岗位 JD：\($0.displayTitle)（点击切换或取消）" } ?? "关联已有的岗位 JD")
                }
                let prevCandidates = PersonalInterview.eligiblePreviousCandidates(for: item, in: store.personalInterviews)
                if !prevCandidates.isEmpty {
                    let linkedPrev = store.personalInterviews.first { $0.id == item.previousInterviewID }
                    Menu {
                        Button {
                            store.perform { try store.updatePersonalInterviewLink(item, previousInterviewID: "") }
                        } label: {
                            if linkedPrev == nil { Label("不串联上一轮", systemImage: "checkmark") }
                            else { Text("不串联上一轮") }
                        }
                        Divider()
                        ForEach(prevCandidates) { cand in
                            let label = cand.date.isEmpty ? cand.displayTitle : "\(cand.displayTitle) (\(cand.date))"
                            Button {
                                store.perform { try store.updatePersonalInterviewLink(item, previousInterviewID: cand.id) }
                            } label: {
                                if linkedPrev?.id == cand.id { Label(label, systemImage: "checkmark") }
                                else { Text(label) }
                            }
                        }
                    } label: {
                        interactiveMetaPill(
                            icon: "link",
                            text: linkedPrev.map { "上一轮 · \($0.round.isEmpty ? $0.displayTitle : $0.round)" } ?? "串联上一轮",
                            active: linkedPrev != nil,
                            maxWidth: 190
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(store.busy || store.syncing)
                    .help(linkedPrev.map { "已串联上一轮：\($0.displayTitle)（点击切换或取消）" } ?? "关联上一轮面试，串联 1→2→3 面流程")
                }
            }

            if let headerNotice {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                    Text(headerNotice).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Button { self.headerNotice = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 9.5)).foregroundStyle(DQStyle.secondary)
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(DQStyle.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(DQStyle.line.opacity(0.8)))
            }
        }
    }

    private func interactiveMetaPill(icon: String, text: String, active: Bool, maxWidth: CGFloat? = nil) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: maxWidth, alignment: .leading)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
        }
        .foregroundStyle(active ? DQStyle.accent : DQStyle.secondary)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(active ? DQStyle.soft : DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(active ? DQStyle.accent.opacity(0.32) : DQStyle.line, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
    }

    private func resultStatusChip(_ value: String) -> some View {
        let color: Color = switch value {
        case "通过": Color(nsColor: .systemGreen)
        case "未通过": Color(nsColor: .systemRed)
        default: Color(nsColor: .systemOrange)
        }
        return Text(value)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1).fixedSize()
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func editorCard(_ item: PersonalInterview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                labeledField("企业名称", text: $company)
                labeledField("面试岗位", text: $role)
                labeledField("轮次", text: $round)
            }
            HStack(spacing: 10) {
                labeledField("面试时间 (YYYY-MM-DD)", text: $date)
                VStack(alignment: .leading, spacing: 4) {
                    Text("分类").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Picker("", selection: $category) {
                        Text("未分类").tag("")
                        ForEach(store.personalInterviewCategories, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 116)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("面试结果").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Picker("", selection: $result) {
                        ForEach(PersonalInterview.resultOptions, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("关联岗位 JD").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Picker("", selection: $jdID) {
                        Text(store.jobDescriptions.isEmpty ? "暂无已保存 JD" : "不关联").tag("")
                        ForEach(store.jobDescriptions) { jd in
                            Text(jd.displayTitle).tag(jd.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(store.jobDescriptions.isEmpty)
                }
                let prevCandidates = PersonalInterview.eligiblePreviousCandidates(for: item, in: store.personalInterviews)
                VStack(alignment: .leading, spacing: 4) {
                    Text("上一轮面试").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Picker("", selection: $previousInterviewID) {
                        Text(prevCandidates.isEmpty ? "暂无可串联场次" : "不串联").tag("")
                        ForEach(prevCandidates) { cand in
                            Text(cand.date.isEmpty ? cand.displayTitle : "\(cand.displayTitle) (\(cand.date))").tag(cand.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .disabled(prevCandidates.isEmpty)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("原始面经原文").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                MarkdownImageTextEditor(text: $rawTextDraft, libraryRoot: store.root, fontSize: 13)
                    .frame(height: 112)
                    .padding(4)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("整体复盘笔记").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                MarkdownImageTextEditor(text: $notes, libraryRoot: store.root, fontSize: 13)
                    .frame(height: 96)
                    .padding(4)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            }
            HStack {
                Spacer()
                Button("保存修改") {
                    store.perform {
                        try store.updatePersonalInterview(
                            item,
                            company: company,
                            role: role,
                            round: round,
                            date: date,
                            result: result,
                            notes: notes,
                            rawText: rawTextDraft,
                            jdID: jdID,
                            previousInterviewID: previousInterviewID,
                            category: category
                        )
                        editing = false
                    }
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(store.busy || store.syncing)
            }
        }
        .padding(14)
        .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .textFieldStyle(.roundedBorder)
    }

    private func roundChainCard(current: PersonalInterview, chain: [PersonalInterview]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label("面试流程串联（\(chain.count) 轮）", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                if let onCreateNextRound, let tail = chain.last {
                    Button {
                        onCreateNextRound(tail)
                    } label: {
                        Label("续录下一轮", systemImage: "plus")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(DQButtonStyle())
                    .help("基于「\(tail.displayTitle)」录入下一轮面经")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(chain.enumerated()), id: \.element.id) { idx, node in
                        if idx > 0 {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary.opacity(0.75))
                        }
                        let isCurrent = node.id == current.id
                        let label = node.round.isEmpty ? node.displayTitle : node.round
                        let detailBits = [node.result.isEmpty ? nil : node.result, "\(node.items.count) 题"].compactMap { $0 }.joined(separator: " · ")
                        Button {
                            if !isCurrent {
                                onSelectInterview?(node.id)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(label)
                                    .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                                    .foregroundStyle(isCurrent ? Color.white : DQStyle.ink)
                                if !detailBits.isEmpty {
                                    Text(detailBits)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(isCurrent ? Color.white.opacity(0.85) : DQStyle.secondary)
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(isCurrent ? DQStyle.accent : DQStyle.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isCurrent ? DQStyle.accent : DQStyle.line)
                            )
                        }
                        .buttonStyle(.plain)
                        .help(node.date.isEmpty ? node.displayTitle : "\(node.displayTitle) · \(node.date)")
                    }
                }
                .padding(.vertical, 1)
                .dqHorizontalMouseScroll()
            }
        }
        .padding(12)
        .background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line.opacity(0.8)))
    }

    private func notesCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("整体复盘笔记").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.secondary)
            InterviewMarkdownView(text: text, fontSize: 13.5, libraryRoot: store.root)
                .textSelection(.enabled)
        }
        .padding(14)
        .background(DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line.opacity(0.8)))
    }

    private func questionsHeader(_ item: PersonalInterview) -> some View {
        HStack(spacing: 8) {
            Text("本场题目（\(activeItems(for: item).count)）")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DQStyle.secondary)
            Spacer()
            if editingItems {
                Button {
                    draftItems.append(PersonalInterviewItem(rawQuestion: ""))
                } label: {
                    Label("补录遗漏题", systemImage: "plus")
                }
                .buttonStyle(DQButtonStyle())
                Button("按已标项目重新匹配") {
                    draftItems = PersonalInterviewExtractor.rematchLocally(items: draftItems, questions: store.questions)
                }
                .buttonStyle(DQButtonStyle())
                Button("取消") {
                    editingItems = false
                    draftItems = []
                }
                .buttonStyle(DQButtonStyle())
                Button("保存标记与关联") {
                    let cleaned = draftItems.filter {
                        !$0.rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.linkedQuestionIDs.isEmpty
                    }
                    store.perform {
                        try store.updatePersonalInterviewItems(item, items: cleaned, projectReviewStatus: "confirmed")
                        editingItems = false
                        draftItems = []
                    }
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(store.busy || store.syncing)
            }
        }
    }

    private func personalItemCard(
        interview: PersonalInterview,
        idx: Int,
        entry: PersonalInterviewItem,
        projNames: [String: String],
        expNames: [String: String]
    ) -> some View {
        let linkedQuestions = entry.linkedQuestionIDs.compactMap { questionsByID[$0] }
        let expandedInCard = linkedQuestions.filter { expandedLinked.contains("\(idx):\($0.id)") }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                Text(String(format: "%02d", idx + 1))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(DQStyle.soft, in: Capsule())
                if !editingItems && (!entry.projectIDs.isEmpty || !entry.experienceIDs.isEmpty) {
                    ForEach(entry.projectIDs, id: \.self) { pid in
                        metaChip("项目 · \(projNames[pid] ?? pid)")
                    }
                    ForEach(entry.experienceIDs, id: \.self) { eid in
                        metaChip("经历 · \(expNames[eid] ?? eid)")
                    }
                }
                Spacer(minLength: 4)
                if editingItems {
                    Button {
                        if idx < draftItems.count { draftItems.remove(at: idx) }
                    } label: {
                        Image(systemName: "trash").font(.system(size: 11))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("删除本题")
                }
                Menu {
                    Button {
                        if editingNoteIndex == idx {
                            editingNoteIndex = nil
                            noteAINotice = nil
                            noteAIError = nil
                        } else {
                            editingNoteIndex = idx
                            noteDraft = entry.note
                            coveredDraft = entry.coveredPoints.joined(separator: "\n")
                            missedDraft = entry.missed.joined(separator: "\n")
                            noteAINotice = nil
                            noteAIError = nil
                        }
                    } label: {
                        Label(editingNoteIndex == idx ? "收起编辑" : (entry.note.isEmpty ? "写口述回答" : "编辑口述回答"), systemImage: "pencil")
                    }
                    .disabled(generatingNoteAI)
                    Button {
                        editingNoteIndex = idx
                        noteDraft = entry.note
                        coveredDraft = entry.coveredPoints.joined(separator: "\n")
                        missedDraft = entry.missed.joined(separator: "\n")
                        generatePersonalNoteWithAI(interview: interview, entry: entry, existingDraft: entry.note)
                    } label: {
                        Label("AI 帮写口述回答", systemImage: "sparkles")
                    }
                    .disabled(generatingNoteAI || entry.rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button {
                        let prompt = InterviewQuestionAnswerGenerator.externalPersonalAnswerPrompt(
                            rawQuestion: entry.rawQuestion,
                            followups: entry.followups.map(\.q),
                            company: interview.company,
                            role: interview.role,
                            round: interview.round,
                            libraryRoot: store.root,
                            projectNames: entry.projectIDs.map { projNames[$0] ?? $0 },
                            experienceNames: entry.experienceIDs.map { expNames[$0] ?? $0 },
                            linkedQuestionSummaries: linkedQuestions.map { "\($0.displayID)（\($0.title)）" },
                            existingDraft: entry.note
                        )
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(prompt, forType: .string)
                        headerNotice = "已复制第 \(idx + 1) 题外部 Agent 口述回答提示词。"
                    } label: {
                        Label("复制给外部 Agent 写本题", systemImage: "doc.on.doc")
                    }
                    Divider()
                    Button {
                        linkingItemIndex = idx
                    } label: {
                        Label(linkedQuestions.isEmpty ? "关联题库题" : "修改关联题库", systemImage: "link")
                    }
                    Button {
                        promotingItemIndex = idx
                    } label: {
                        Label("转为题库题", systemImage: "plus.square")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DQStyle.ink.opacity(0.85))
                        .frame(width: 28, height: 24)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line, lineWidth: 1))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.busy || store.syncing)
                .help("本题操作：编辑回答、AI/外部 Agent 写回答、关联题库、转为题库题")
            }

            if editingItems {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("输入面试官主问（问题点）…", text: Binding(
                        get: { idx < draftItems.count ? draftItems[idx].rawQuestion : "" },
                        set: { if idx < draftItems.count { draftItems[idx].rawQuestion = $0 } }
                    ))
                    .dqInput()
                    personalFollowupsEditor(
                        followups: Binding(
                            get: { idx < draftItems.count ? draftItems[idx].followups : [] },
                            set: { if idx < draftItems.count { draftItems[idx].followups = $0 } }
                        )
                    )
                }
            } else {
                Text(entry.rawQuestion.isEmpty ? (linkedQuestions.first?.title ?? "未命名问题") : entry.rawQuestion)
                    .font(.system(size: 16.5, weight: .semibold))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if editingItems {
                personalItemEntityPicker(
                    projectIDs: Binding(
                        get: { idx < draftItems.count ? draftItems[idx].projectIDs : [] },
                        set: { if idx < draftItems.count { draftItems[idx].projectIDs = $0 } }
                    ),
                    experienceIDs: Binding(
                        get: { idx < draftItems.count ? draftItems[idx].experienceIDs : [] },
                        set: { if idx < draftItems.count { draftItems[idx].experienceIDs = $0 } }
                    )
                )
            }

            if editingNoteIndex == idx {
                Divider().overlay(DQStyle.line.opacity(0.7))
                personalNoteEditorCard(interview: interview, idx: idx, entry: entry, projNames: projNames, expNames: expNames, linkedQuestions: linkedQuestions)
            } else {
                if !editingItems && (!entry.coveredPoints.isEmpty || !entry.missed.isEmpty || !entry.isNonTechnicalQuestion) {
                    Divider().overlay(DQStyle.line.opacity(0.7))
                    InterviewAnswerEvaluationBlock(
                        coveredPoints: entry.coveredPoints,
                        missed: entry.missed,
                        emptyPlaceholder: entry.isNonTechnicalQuestion ? nil : "无原文"
                    )
                }
                if !entry.note.isEmpty {
                    Divider().overlay(DQStyle.line.opacity(0.7))
                    InterviewMarkdownView(text: entry.note, fontSize: 14)
                }
            }

            if !editingItems && !entry.followups.isEmpty {
                ForEach(Array(entry.followups.enumerated()), id: \.offset) { fIdx, fu in
                    let fKey = "\(idx):\(fIdx)"
                    Divider().overlay(DQStyle.line.opacity(0.75))
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 6) {
                            Text("追问 \(fIdx + 1)")
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(DQStyle.accent)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(DQStyle.soft, in: Capsule())
                            Spacer(minLength: 4)
                            Button {
                                if editingFollowupKey == fKey {
                                    editingFollowupKey = nil
                                    noteAINotice = nil
                                    noteAIError = nil
                                } else {
                                    editingNoteIndex = nil
                                    editingFollowupKey = fKey
                                    followupAnswerDraft = fu.a
                                    noteAINotice = nil
                                    noteAIError = nil
                                }
                            } label: {
                                Image(systemName: editingFollowupKey == fKey ? "xmark" : "pencil")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(DQIconButtonStyle())
                            .disabled(generatingNoteAI)
                            .help(editingFollowupKey == fKey ? "收起编辑" : (fu.a.isEmpty ? "写追问回答" : "编辑追问回答"))
                        }
                        Text(fu.q)
                            .font(.system(size: 16.5, weight: .semibold))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if editingFollowupKey == fKey {
                            personalFollowupAnswerEditor(interview: interview, idx: idx, fIdx: fIdx, entry: entry, fu: fu)
                        } else if !fu.a.isEmpty {
                            InterviewMarkdownView(text: fu.a, fontSize: 14)
                        }
                    }
                }
            }

            if !linkedQuestions.isEmpty {
                if !entry.note.isEmpty || editingNoteIndex == idx {
                    Divider().overlay(DQStyle.line.opacity(0.55))
                }
                DQFlowLayout(spacing: 6, lineSpacing: 6) {
                    Text("关联题库")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.vertical, 4)
                    ForEach(linkedQuestions, id: \.id) { q in
                        let expandKey = "\(idx):\(q.id)"
                        let isExpanded = expandedLinked.contains(expandKey)
                        let inMem = store.memorizationBankIDs.contains(q.id)
                        Button {
                            onJumpToQuestion(q.id)
                        } label: {
                            HStack(spacing: 5) {
                                Text(q.displayID)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(DQStyle.accent)
                                Text(q.title.count > 20 ? String(q.title.prefix(20)) + "…" : q.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(DQStyle.ink.opacity(0.88))
                                    .lineLimit(1)
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent.opacity(0.8))
                            }
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(DQStyle.soft.opacity(0.7), in: Capsule())
                            .overlay(Capsule().stroke(DQStyle.accent.opacity(0.26), lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                        .help("\(q.displayID) · \(q.section) · \(q.topic)\n\(q.title)\n点击在新标签页打开，右键可就地预览标准答案或加入背诵库")
                        .contextMenu {
                            Button("在新标签页打开") { onJumpToQuestion(q.id) }
                            Button(isExpanded ? "收起就地预览" : "就地展开标准答案") {
                                if isExpanded { expandedLinked.remove(expandKey) } else { expandedLinked.insert(expandKey) }
                            }
                            if !q.isAlgorithm {
                                Divider()
                                Button(inMem ? "移出背诵库" : "加入背诵库") {
                                    store.perform { try store.setMemorizationBank([q.id], included: !inMem) }
                                }
                            }
                        }
                    }
                }

                ForEach(expandedInCard, id: \.id) { q in
                    let expandKey = "\(idx):\(q.id)"
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("\(q.displayID) · \(q.section) · \(q.topic)")
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.accent)
                            Text(q.title)
                                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(DQStyle.ink)
                                .lineLimit(1)
                            Spacer()
                            Button("新标签页打开") { onJumpToQuestion(q.id) }
                                .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                            Button { expandedLinked.remove(expandKey) } label: {
                                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                            }.buttonStyle(.plain)
                        }
                        if q.isAlgorithm {
                            InterviewAlgorithmNotesSection(question: q, store: nil)
                        } else {
                            InterviewMarkdownView(text: q.answer.isEmpty ? "答案待补充。" : q.answer, fontSize: 13.5)
                            ForEach(Array(q.followups.enumerated()), id: \.offset) { n, f in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("追问 \(n + 1) · \(f.question)")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                        if !f.frequencyLabel.isEmpty {
                                            Text(f.frequencyLabel)
                                                .font(.system(size: 10.5, weight: f.personalSeen > 0 ? .semibold : .medium))
                                                .foregroundStyle(f.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                                .padding(.horizontal, 7).padding(.vertical, 2)
                                                .background(f.personalSeen > 0 ? DQStyle.soft : DQStyle.track, in: Capsule())
                                        }
                                    }
                                    InterviewMarkdownView(text: f.answer, fontSize: 13.5)
                                }.padding(.top, 4)
                            }
                        }
                    }
                    .padding(12)
                    .background(DQStyle.canvas.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line.opacity(0.75)))
                }
            }
        }
        .padding(18)
        .background(DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line.opacity(0.75)))
    }

    private func personalNoteEditorCard(
        interview: PersonalInterview,
        idx: Int,
        entry: PersonalInterviewItem,
        projNames: [String: String],
        expNames: [String: String],
        linkedQuestions: [InterviewQuestion]
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("个人回答 / 复盘笔记")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Button {
                    generatePersonalNoteWithAI(interview: interview, entry: entry)
                } label: {
                    HStack(spacing: 5) {
                        if generatingNoteAI {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "sparkles").font(.system(size: 11))
                        }
                        Text(generatingNoteAI ? "正在生成…" : "AI 帮写口述回答")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(generatingNoteAI || entry.rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button {
                    let prompt = InterviewQuestionAnswerGenerator.externalPersonalAnswerPrompt(
                        rawQuestion: entry.rawQuestion,
                        followups: entry.followups.map(\.q),
                        company: interview.company,
                        role: interview.role,
                        round: interview.round,
                        libraryRoot: store.root,
                        projectNames: entry.projectIDs.map { projNames[$0] ?? $0 },
                        experienceNames: entry.experienceIDs.map { expNames[$0] ?? $0 },
                        linkedQuestionSummaries: linkedQuestions.map { "\($0.displayID)（\($0.title)）" },
                        existingDraft: noteDraft
                    )
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                    noteAINotice = "已复制写回答提示词（含涉及项目与关联题号），可直接粘贴给外部 Agent。"
                    noteAIError = nil
                } label: {
                    Image(systemName: "doc.on.doc").font(.system(size: 11))
                }
                .buttonStyle(DQIconButtonStyle())
                .help("复制给外部 Agent 写回答的提示词")
            }
            if let noteAINotice {
                Text(noteAINotice).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
            }
            if let noteAIError {
                FieldError(message: noteAIError)
            }
            MarkdownImageTextEditor(
                text: $noteDraft,
                libraryRoot: store.root,
                fontSize: 13,
                onImageInserted: { count in
                    noteAINotice = "已粘贴 \(count) 张图片并保存至题库。"
                    noteAIError = nil
                },
                onImageError: { msg in noteAIError = msg }
            )
            .frame(minHeight: 150, maxHeight: 260)
            .padding(6)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            VStack(alignment: .leading, spacing: 6) {
                Text("原回答解析（可选，每行一条；均留空时显示“无原文”）")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("答到的点").font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.success)
                        TextEditor(text: $coveredDraft)
                            .font(.system(size: 12))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 54, maxHeight: 110)
                            .padding(5)
                            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("答错与遗漏").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.orange)
                        TextEditor(text: $missedDraft)
                            .font(.system(size: 12))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 54, maxHeight: 110)
                            .padding(5)
                            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
                    }
                }
            }
            HStack {
                if !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !coveredDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !missedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("清空") {
                        noteDraft = ""
                        coveredDraft = ""
                        missedDraft = ""
                    }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.danger)
                }
                Spacer()
                Button("取消") {
                    editingNoteIndex = nil
                    noteAINotice = nil
                    noteAIError = nil
                }
                .buttonStyle(DQButtonStyle())
                .disabled(generatingNoteAI)
                Button("保存回答") {
                    var items = activeItems(for: interview)
                    guard idx < items.count else { return }
                    items[idx].note = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    items[idx].coveredPoints = coveredDraft
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    items[idx].missed = missedDraft
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if editingItems {
                        draftItems = items
                        editingNoteIndex = nil
                    } else {
                        store.perform {
                            try store.updatePersonalInterviewItems(interview, items: items)
                            editingNoteIndex = nil
                        }
                    }
                    noteAINotice = nil
                    noteAIError = nil
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(store.busy || store.syncing || generatingNoteAI)
            }
        }
        .padding(12)
        .background(DQStyle.canvas.opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line))
    }

    private func generatePersonalNoteWithAI(interview: PersonalInterview, entry: PersonalInterviewItem, existingDraft: String? = nil) {
        aiNoteTask?.cancel()
        noteAINotice = nil
        noteAIError = nil
        let client: InterviewAIClient
        do {
            client = try store.aiClient()
        } catch {
            noteAIError = error.localizedDescription
            return
        }
        generatingNoteAI = true
        let targetInterviewID = interview.id
        let settings = client.settings
        let apiKey = client.key
        let root = store.root
        let projects = store.projects
        let projectDocs = store.projectDocs.documents
        let experiences = store.experiences
        let experienceDocs = store.experienceDocs.documents
        let resumes = store.resumes
        let questions = store.questions
        let existing = existingDraft ?? noteDraft
        aiNoteTask = Task {
            do {
                let generated = try await InterviewQuestionAnswerGenerator.generatePersonalAnswer(
                    rawQuestion: entry.rawQuestion,
                    followups: entry.followups.map(\.q),
                    existingDraft: existing,
                    company: interview.company,
                    role: interview.role,
                    round: interview.round,
                    projectIDs: entry.projectIDs,
                    experienceIDs: entry.experienceIDs,
                    linkedQuestionIDs: entry.linkedQuestionIDs,
                    questions: questions,
                    settings: settings,
                    apiKey: apiKey,
                    libraryRoot: root,
                    projects: projects,
                    projectDocs: projectDocs,
                    experiences: experiences,
                    experienceDocs: experienceDocs,
                    resumes: resumes
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.interview?.id == targetInterviewID else { return }
                    noteDraft = generated
                    noteAINotice = "已结合问题、涉及项目与相关八股生成口述初稿，可修改后保存。"
                    generatingNoteAI = false
                    aiNoteTask = nil
                }
            } catch is CancellationError {
                await MainActor.run {
                    if self.interview?.id == targetInterviewID {
                        generatingNoteAI = false
                        aiNoteTask = nil
                    }
                }
            } catch {
                await MainActor.run {
                    guard self.interview?.id == targetInterviewID else { return }
                    noteAIError = error.localizedDescription
                    generatingNoteAI = false
                    aiNoteTask = nil
                }
            }
        }
    }

    private func personalFollowupAnswerEditor(
        interview: PersonalInterview,
        idx: Int,
        fIdx: Int,
        entry: PersonalInterviewItem,
        fu: PersonalInterviewFollowup
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("追问 \(fIdx + 1) 回答")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Button {
                    generatePersonalFollowupWithAI(interview: interview, entry: entry, fu: fu)
                } label: {
                    HStack(spacing: 5) {
                        if generatingNoteAI { ProgressView().controlSize(.mini) }
                        else { Image(systemName: "sparkles").font(.system(size: 11)) }
                        Text(generatingNoteAI ? "正在生成…" : "AI 帮写追问回答")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(generatingNoteAI || fu.q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let noteAINotice { Text(noteAINotice).font(.system(size: 11)).foregroundStyle(DQStyle.accent) }
            if let noteAIError { FieldError(message: noteAIError) }
            MarkdownImageTextEditor(
                text: $followupAnswerDraft,
                libraryRoot: store.root,
                fontSize: 13,
                onImageInserted: { count in
                    noteAINotice = "已粘贴 \(count) 张图片并保存至题库。"
                    noteAIError = nil
                },
                onImageError: { msg in noteAIError = msg }
            )
            .frame(minHeight: 110, maxHeight: 220)
            .padding(6)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            HStack {
                if !followupAnswerDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("清空") { followupAnswerDraft = "" }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.danger)
                }
                Spacer()
                Button("取消") {
                    editingFollowupKey = nil
                    noteAINotice = nil
                    noteAIError = nil
                }
                .buttonStyle(DQButtonStyle())
                .disabled(generatingNoteAI)
                Button("保存回答") {
                    var items = activeItems(for: interview)
                    guard idx < items.count, fIdx < items[idx].followups.count else { return }
                    items[idx].followups[fIdx].a = followupAnswerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.perform {
                        try store.updatePersonalInterviewItems(interview, items: items)
                        editingFollowupKey = nil
                    }
                    noteAINotice = nil
                    noteAIError = nil
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(store.busy || store.syncing || generatingNoteAI)
            }
        }
        .padding(12)
        .background(DQStyle.canvas.opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line))
    }

    private func generatePersonalFollowupWithAI(interview: PersonalInterview, entry: PersonalInterviewItem, fu: PersonalInterviewFollowup) {
        aiNoteTask?.cancel()
        noteAINotice = nil
        noteAIError = nil
        let client: InterviewAIClient
        do { client = try store.aiClient() } catch { noteAIError = error.localizedDescription; return }
        generatingNoteAI = true
        let targetInterviewID = interview.id
        let settings = client.settings, apiKey = client.key, root = store.root
        let projects = store.projects, projectDocs = store.projectDocs.documents
        let experiences = store.experiences, experienceDocs = store.experienceDocs.documents
        let resumes = store.resumes, questions = store.questions
        let existing = followupAnswerDraft
        let combinedQ = "【主问背景：\(entry.rawQuestion)】\n请重点直接回答这条追问：\(fu.q)"
        aiNoteTask = Task {
            do {
                let generated = try await InterviewQuestionAnswerGenerator.generatePersonalAnswer(
                    rawQuestion: combinedQ,
                    existingDraft: existing,
                    company: interview.company,
                    role: interview.role,
                    round: interview.round,
                    projectIDs: entry.projectIDs,
                    experienceIDs: entry.experienceIDs,
                    linkedQuestionIDs: entry.linkedQuestionIDs,
                    questions: questions,
                    settings: settings,
                    apiKey: apiKey,
                    libraryRoot: root,
                    projects: projects,
                    projectDocs: projectDocs,
                    experiences: experiences,
                    experienceDocs: experienceDocs,
                    resumes: resumes
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.interview?.id == targetInterviewID else { return }
                    followupAnswerDraft = generated
                    noteAINotice = "已生成追问口述初稿，可修改后保存。"
                    generatingNoteAI = false
                    aiNoteTask = nil
                }
            } catch is CancellationError {
                await MainActor.run { if self.interview?.id == targetInterviewID { generatingNoteAI = false; aiNoteTask = nil } }
            } catch {
                await MainActor.run {
                    guard self.interview?.id == targetInterviewID else { return }
                    noteAIError = error.localizedDescription
                    generatingNoteAI = false
                    aiNoteTask = nil
                }
            }
        }
    }

    private func personalFollowupsEditor(followups: Binding<[PersonalInterviewFollowup]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(followups.wrappedValue.indices), id: \.self) { fIdx in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("追问 \(fIdx + 1)")
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.secondary)
                            .frame(width: 42, alignment: .leading)
                        TextField("输入现场追问…", text: Binding(
                            get: { fIdx < followups.wrappedValue.count ? followups.wrappedValue[fIdx].q : "" },
                            set: { val in
                                var copy = followups.wrappedValue
                                if fIdx < copy.count { copy[fIdx].q = val; followups.wrappedValue = copy }
                            }
                        )).dqInput()
                        Button {
                            var copy = followups.wrappedValue
                            if fIdx < copy.count { copy.remove(at: fIdx); followups.wrappedValue = copy }
                        } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                        .buttonStyle(DQIconButtonStyle())
                        .help("删除该条追问")
                    }
                    TextField("追问回答（可选，支持详情页展开编辑）…", text: Binding(
                        get: { fIdx < followups.wrappedValue.count ? followups.wrappedValue[fIdx].a : "" },
                        set: { val in
                            var copy = followups.wrappedValue
                            if fIdx < copy.count { copy[fIdx].a = val; followups.wrappedValue = copy }
                        }
                    )).dqInput()
                    .padding(.leading, 48)
                }
            }
            Button {
                var copy = followups.wrappedValue
                copy.append(PersonalInterviewFollowup(q: ""))
                followups.wrappedValue = copy
            } label: {
                Label("添加现场追问", systemImage: "plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.accent)
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
        }
        .padding(.leading, 8)
    }

    @ViewBuilder
    private func personalItemEntityPicker(projectIDs: Binding<[String]>, experienceIDs: Binding<[String]>) -> some View {
        if !store.projects.isEmpty || !store.experiences.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("关联项目 / 实习正职")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                DQFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(store.projects.indices, id: \.self) { pIdx in
                        let proj = store.projects[pIdx]
                        let pid = proj.text("id")
                        let selected = projectIDs.wrappedValue.contains(pid)
                        Button {
                            if selected { projectIDs.wrappedValue.removeAll { $0 == pid } }
                            else { projectIDs.wrappedValue.append(pid) }
                        } label: {
                            Text("项目 · \(proj.text("name"))")
                                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink.opacity(0.85))
                                .padding(.horizontal, 8).padding(.vertical, 3.5)
                                .background(selected ? DQStyle.accent.opacity(0.14) : DQStyle.canvas, in: Capsule())
                                .overlay(Capsule().stroke(selected ? DQStyle.accent.opacity(0.55) : DQStyle.line))
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(store.experiences.indices, id: \.self) { eIdx in
                        let exp = store.experiences[eIdx]
                        let eid = exp.text("id")
                        let selected = experienceIDs.wrappedValue.contains(eid)
                        Button {
                            if selected { experienceIDs.wrappedValue.removeAll { $0 == eid } }
                            else { experienceIDs.wrappedValue.append(eid) }
                        } label: {
                            Text("经历 · \(exp.text("name"))")
                                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink.opacity(0.85))
                                .padding(.horizontal, 8).padding(.vertical, 3.5)
                                .background(selected ? DQStyle.accent.opacity(0.14) : DQStyle.canvas, in: Capsule())
                                .overlay(Capsule().stroke(selected ? DQStyle.accent.opacity(0.55) : DQStyle.line))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            TextField(title, text: text)
        }
    }

    private func metaChip(_ text: String, accent: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(accent ? DQStyle.accent : DQStyle.secondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(accent ? DQStyle.soft : DQStyle.track, in: Capsule())
    }
}

struct PersonalQuestionLinkPickerSheet: View {
    let questions: [InterviewQuestion]
    let projects: [InterviewRecord]
    let experiences: [InterviewRecord]
    let rawQuestion: String
    let projectIDs: [String]
    let experienceIDs: [String]
    let initialSelectedIDs: [String]
    let onSave: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selected: [String] = []
    @State private var showAllPool = false

    init(
        questions: [InterviewQuestion],
        projects: [InterviewRecord],
        experiences: [InterviewRecord],
        rawQuestion: String,
        projectIDs: [String],
        experienceIDs: [String],
        selectedIDs: [String],
        onSave: @escaping ([String]) -> Void
    ) {
        self.questions = questions
        self.projects = projects
        self.experiences = experiences
        self.rawQuestion = rawQuestion
        self.projectIDs = projectIDs
        self.experienceIDs = experienceIDs
        self.initialSelectedIDs = selectedIDs
        self.onSave = onSave
        _selected = State(initialValue: selectedIDs)
    }

    private var candidates: [InterviewQuestion] {
        let base = showAllPool
            ? questions.filter { !$0.isDeprecated }
            : PersonalInterviewExtractor.eligiblePool(projectIDs: projectIDs, experienceIDs: experienceIDs, questions: questions)
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = needle.isEmpty ? base : base.filter { q in
            [q.id, q.displayID, q.title, q.topic, q.section]
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(needle)
        }
        let tokens = PersonalInterviewExtractor.tokenize(rawQuestion)
        let initialSet = Set(initialSelectedIDs)
        let scoreByID = Dictionary(uniqueKeysWithValues: filtered.map { q in
            (q.id, PersonalInterviewExtractor.matchScore(rawQuestion: rawQuestion, question: q, tokens: tokens))
        })
        return filtered.sorted { a, b in
            let sa = initialSet.contains(a.id), sb = initialSet.contains(b.id)
            if sa != sb { return sa }
            let ma = scoreByID[a.id] ?? 0, mb = scoreByID[b.id] ?? 0
            if ma != mb { return ma > mb }
            if a.personalSeen != b.personalSeen { return a.personalSeen > b.personalSeen }
            return a.id.localizedStandardCompare(b.id) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("关联知识库已有题目").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            Text(rawQuestion)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(2)
            HStack(spacing: 8) {
                TextField("搜索题号、题干、主题…", text: $search).dqInput()
                Toggle("显示全库", isOn: $showAllPool).toggleStyle(.checkbox).font(.system(size: 12))
            }
            List {
                ForEach(Array(candidates.prefix(120)), id: \.id) { q in
                    let isPicked = selected.contains(q.id)
                    Button {
                        if isPicked { selected.removeAll { $0 == q.id } }
                        else { selected.append(q.id) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isPicked ? DQStyle.accent : DQStyle.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(q.displayID) · \(q.section) · \(q.topic)")
                                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                Text(q.title)
                                    .font(.system(size: 13, weight: isPicked ? .semibold : .regular))
                                    .foregroundStyle(DQStyle.ink)
                                    .lineLimit(2)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 300)
            HStack {
                Button("清空关联（仅个人面经保留）") { selected = [] }
                    .buttonStyle(DQButtonStyle())
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle())
                Button("确认关联（\(selected.count) 题）") {
                    onSave(selected)
                    dismiss()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
            }
        }
        .padding(20)
        .frame(width: 580, height: 540)
    }
}

struct PersonalInterviewImportSheet: View {
    @ObservedObject var store: InterviewStore
    var initialPreviousInterviewID: String? = nil
    var onCreated: (PersonalInterview) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var step = 1
    @State private var company = ""
    @State private var role = ""
    @State private var round = "一面"
    @State private var date = InterviewClock.day()
    @State private var category = ""
    @State private var result = "待结果"
    @State private var jdID = ""
    @State private var previousInterviewID = ""
    @State private var notes = ""
    @State private var rawText = ""
    @State private var items: [PersonalInterviewItem] = []
    @State private var extracting = false
    @State private var errorMessage: String?
    @State private var linkingIndex: Int?

    private var modelReady: Bool {
        let profile = store.activeAIProfile
        return !profile.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && InterviewAIClient.requestURL(for: profile.asSettings) != nil
    }
    private var questionsByID: [String: InterviewQuestion] {
        Dictionary(uniqueKeysWithValues: store.questions.map { ($0.id, $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(step == 1 ? "导入个人面经（1/2 · 录入与提取）" : "导入个人面经（2/2 · 标记项目并关联知识库）")
                        .font(.system(size: 19, weight: .semibold))
                    Text("所有问题全部独立保留在个人面经模块，仅关联知识库已有题（不新建题库题），被关联题累计个人面经次数并最高优先级置顶。")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            if step == 1 {
                step1Body
            } else {
                step2Body
            }
            if let errorMessage {
                FieldError(message: errorMessage).textSelection(.enabled)
            }
            footerBar
        }
        .padding(22)
        .frame(width: 720, height: 700)
        .background(DQStyle.canvas)
        .onAppear {
            if let initPrev = initialPreviousInterviewID,
               let prev = store.personalInterviews.first(where: { $0.id == initPrev }) {
                previousInterviewID = prev.id
                if company.isEmpty { company = prev.company }
                if role.isEmpty { role = prev.role.isEmpty ? store.role : prev.role }
                round = PersonalInterview.nextRoundLabel(after: prev.round)
                if jdID.isEmpty, store.jobDescriptions.contains(where: { $0.id == prev.jdID }) {
                    jdID = prev.jdID
                }
                if category.isEmpty {
                    category = prev.category.isEmpty ? (store.personalInterviewCategories.first ?? "日常实习") : prev.category
                }
            } else {
                if role.isEmpty { role = store.role }
                if category.isEmpty { category = store.personalInterviewCategories.first ?? "日常实习" }
            }
        }
        .sheet(isPresented: Binding(get: { linkingIndex != nil }, set: { if !$0 { linkingIndex = nil } })) {
            if let idx = linkingIndex, idx < items.count {
                let target = items[idx]
                PersonalQuestionLinkPickerSheet(
                    questions: store.questions,
                    projects: store.projects,
                    experiences: store.experiences,
                    rawQuestion: target.rawQuestion,
                    projectIDs: target.projectIDs,
                    experienceIDs: target.experienceIDs,
                    selectedIDs: target.linkedQuestionIDs
                ) { picked in
                    guard idx < items.count else { return }
                    items[idx].linkedQuestionIDs = picked
                    items[idx].questionID = picked.first ?? ""
                    for qid in picked {
                        if let q = questionsByID[qid] {
                            if q.section == "项目" && !q.project.isEmpty && !items[idx].projectIDs.contains(q.project) {
                                items[idx].projectIDs.append(q.project)
                            }
                            if q.section == "实习/正职" && !q.experience.isEmpty && !items[idx].experienceIDs.contains(q.experience) {
                                items[idx].experienceIDs.append(q.experience)
                            }
                        }
                    }
                }
            }
        }
    }

    private var step1Body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "企业名称")
                        TextField("例如：字节跳动", text: $company).dqInput()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "面试岗位")
                        TextField("例如：后端开发", text: $role).dqInput()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "轮次")
                        TextField("一面 / 二面", text: $round).dqInput()
                    }
                }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "面试日期")
                        TextField("YYYY-MM-DD", text: $date).dqInput()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "分类")
                        Picker("分类", selection: $category) {
                            Text("未分类").tag("")
                            ForEach(store.personalInterviewCategories, id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().pickerStyle(.menu).frame(width: 118)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "面试结果")
                        Picker("面试结果", selection: $result) {
                            ForEach(PersonalInterview.resultOptions, id: \.self) { Text($0).tag($0) }
                        }.labelsHidden().frame(width: 120)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "关联岗位 JD（可选）")
                        Picker("关联岗位 JD", selection: $jdID) {
                            Text(store.jobDescriptions.isEmpty ? "暂无已保存 JD" : "不关联").tag("")
                            ForEach(store.jobDescriptions) { jd in
                                Text(jd.displayTitle).tag(jd.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(store.jobDescriptions.isEmpty)
                        .onChange(of: jdID) { _, newValue in
                            guard let jd = store.jobDescriptions.first(where: { $0.id == newValue }) else { return }
                            if company.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !jd.company.isEmpty {
                                company = jd.company
                            }
                            if (role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || role == store.role), !jd.role.isEmpty {
                                role = jd.role
                            }
                        }
                    }
                    Spacer()
                }
                if !store.personalInterviews.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "衔接上一轮面试（可选）")
                        Picker("衔接上一轮面试", selection: $previousInterviewID) {
                            Text("不串联（新面试流程）").tag("")
                            ForEach(store.personalInterviews) { prev in
                                Text(prev.date.isEmpty ? prev.displayTitle : "\(prev.displayTitle) (\(prev.date))").tag(prev.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .onChange(of: previousInterviewID) { _, newValue in
                            guard let prev = store.personalInterviews.first(where: { $0.id == newValue }) else { return }
                            if company.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !prev.company.isEmpty {
                                company = prev.company
                            }
                            if (role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || role == store.role), !prev.role.isEmpty {
                                role = prev.role
                            }
                            if round == "一面" || round.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                round = PersonalInterview.nextRoundLabel(after: prev.round)
                            }
                            if jdID.isEmpty, store.jobDescriptions.contains(where: { $0.id == prev.jdID }) {
                                jdID = prev.jdID
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    FieldLabel(title: "原始面经原文")
                    TextEditor(text: $rawText)
                        .font(.system(size: 13)).lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 240)
                        .padding(8)
                        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                }
                VStack(alignment: .leading, spacing: 4) {
                    FieldLabel(title: "整体复盘笔记")
                    TextField("面试氛围、自我反思或待加强方向…", text: $notes).dqInput()
                }
            }.padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6))
        }
    }

    private var step2Body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "tag.circle.fill").foregroundStyle(DQStyle.accent)
                Text("已提取 \(items.count) 道题：请逐题标记哪些题关联了你的项目/经历，再核对关联的知识库题（未关联题也会完整保留）。")
                    .font(.system(size: 12)).foregroundStyle(DQStyle.ink)
                Spacer()
                Button("按已标项目重新匹配题库") {
                    items = PersonalInterviewExtractor.rematchLocally(items: items, questions: store.questions)
                }
                .buttonStyle(DQButtonStyle())
            }
            .padding(10)
            .background(DQStyle.soft.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(items) { item in
                        step2ItemCard(itemID: item.id)
                    }
                }.padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6))
            }
        }
    }

    @ViewBuilder
    private func step2ItemCard(itemID: String) -> some View {
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            let entry = items[idx]
            let linked = entry.linkedQuestionIDs.compactMap { questionsByID[$0] }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(String(format: "%02d", idx + 1))
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                    TextField("面试官主问（问题点）", text: Binding(
                        get: { items.first(where: { $0.id == itemID })?.rawQuestion ?? "" },
                        set: { val in
                            if let i = items.firstIndex(where: { $0.id == itemID }) { items[i].rawQuestion = val }
                        }
                    )).dqInput()
                    Button {
                        if let i = items.firstIndex(where: { $0.id == itemID }) {
                            items.remove(at: i)
                            if linkingIndex == i { linkingIndex = nil }
                        }
                    } label: { Image(systemName: "trash").font(.system(size: 11)) }
                    .buttonStyle(DQIconButtonStyle())
                    .help("移除本题")
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(entry.followups.indices), id: \.self) { fIdx in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("追问 \(fIdx + 1)")
                                    .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(DQStyle.secondary)
                                    .frame(width: 42, alignment: .leading)
                                TextField("输入现场追问…", text: Binding(
                                    get: {
                                        guard let i = items.firstIndex(where: { $0.id == itemID }), fIdx < items[i].followups.count else { return "" }
                                        return items[i].followups[fIdx].q
                                    },
                                    set: { val in
                                        if let i = items.firstIndex(where: { $0.id == itemID }), fIdx < items[i].followups.count {
                                            items[i].followups[fIdx].q = val
                                        }
                                    }
                                )).dqInput()
                                Button {
                                    if let i = items.firstIndex(where: { $0.id == itemID }), fIdx < items[i].followups.count {
                                        items[i].followups.remove(at: fIdx)
                                    }
                                } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                                .buttonStyle(DQIconButtonStyle())
                                .help("删除该条追问")
                            }
                            TextField("追问回答（可选）…", text: Binding(
                                get: {
                                    guard let i = items.firstIndex(where: { $0.id == itemID }), fIdx < items[i].followups.count else { return "" }
                                    return items[i].followups[fIdx].a
                                },
                                set: { val in
                                    if let i = items.firstIndex(where: { $0.id == itemID }), fIdx < items[i].followups.count {
                                        items[i].followups[fIdx].a = val
                                    }
                                }
                            )).dqInput()
                            .padding(.leading, 48)
                        }
                    }
                    Button {
                        if let i = items.firstIndex(where: { $0.id == itemID }) {
                            items[i].followups.append(PersonalInterviewFollowup(q: ""))
                        }
                    } label: {
                        Label("添加现场追问", systemImage: "plus")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DQStyle.accent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 8)

                if !store.projects.isEmpty || !store.experiences.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("关联项目 / 实习正职")
                            .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                        DQFlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(store.projects.indices, id: \.self) { pIdx in
                                let proj = store.projects[pIdx]
                                let pid = proj.text("id")
                                let on = entry.projectIDs.contains(pid)
                                Button {
                                    guard let i = items.firstIndex(where: { $0.id == itemID }) else { return }
                                    if items[i].projectIDs.contains(pid) { items[i].projectIDs.removeAll { $0 == pid } }
                                    else { items[i].projectIDs.append(pid) }
                                } label: {
                                    Text("项目 · \(proj.text("name"))")
                                        .font(.system(size: 11, weight: on ? .semibold : .regular))
                                        .foregroundStyle(on ? DQStyle.accent : DQStyle.ink.opacity(0.85))
                                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                                        .background(on ? DQStyle.accent.opacity(0.14) : DQStyle.canvas, in: Capsule())
                                        .overlay(Capsule().stroke(on ? DQStyle.accent.opacity(0.55) : DQStyle.line))
                                }.buttonStyle(.plain)
                            }
                            ForEach(store.experiences.indices, id: \.self) { eIdx in
                                let exp = store.experiences[eIdx]
                                let eid = exp.text("id")
                                let on = entry.experienceIDs.contains(eid)
                                Button {
                                    guard let i = items.firstIndex(where: { $0.id == itemID }) else { return }
                                    if items[i].experienceIDs.contains(eid) { items[i].experienceIDs.removeAll { $0 == eid } }
                                    else { items[i].experienceIDs.append(eid) }
                                } label: {
                                    Text("经历 · \(exp.text("name"))")
                                        .font(.system(size: 11, weight: on ? .semibold : .regular))
                                        .foregroundStyle(on ? DQStyle.accent : DQStyle.ink.opacity(0.85))
                                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                                        .background(on ? DQStyle.accent.opacity(0.14) : DQStyle.canvas, in: Capsule())
                                        .overlay(Capsule().stroke(on ? DQStyle.accent.opacity(0.55) : DQStyle.line))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    if linked.isEmpty {
                        Text("知识库关联：无（仅个人面经单独保留）")
                            .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                    } else {
                        Text("已关联：" + linked.map { "\($0.displayID) \($0.title)" }.joined(separator: "；"))
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(DQStyle.accent)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(linked.isEmpty ? "关联知识库题" : "修改关联") {
                        if let i = items.firstIndex(where: { $0.id == itemID }) { linkingIndex = i }
                    }
                    .buttonStyle(DQButtonStyle())
                }
                TextField("可选备注 / 追问记录…", text: Binding(
                    get: { items.first(where: { $0.id == itemID })?.note ?? "" },
                    set: { val in
                        if let i = items.firstIndex(where: { $0.id == itemID }) { items[i].note = val }
                    }
                )).dqInput()
            }
            .padding(12)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
        }
    }

    private var canSaveDirectly: Bool {
        let hasHeader = !company.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !round.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasBody = !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasHeader && hasBody
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            if step == 1 {
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle()).disabled(extracting)
                Spacer()
                if extracting {
                    ProgressView().controlSize(.small)
                    Text("正在用 AI 提取题目…").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                }
                Button("直接保存记录") {
                    saveInterview(overrideItems: [])
                }
                .buttonStyle(DQButtonStyle())
                .disabled(extracting || !canSaveDirectly)
                .help("不提取题目，直接保存原始面经原文与复盘笔记")
                Button("快速本地提取") {
                    extractLocally()
                }
                .buttonStyle(DQButtonStyle(prominent: !modelReady))
                .disabled(extracting || rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if modelReady {
                    Button("AI 智能提取题目") {
                        extractWithAI()
                    }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(extracting || rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                Button("上一步") { step = 1; errorMessage = nil }.buttonStyle(DQButtonStyle())
                Button("+ 手动加一题") {
                    items.append(PersonalInterviewItem(rawQuestion: ""))
                }.buttonStyle(DQButtonStyle())
                Spacer()
                Button("确认项目标记并保存") {
                    saveInterview()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(
                    items.allSatisfy { $0.rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    && !canSaveDirectly
                )
            }
        }
    }

    private func extractLocally() {
        errorMessage = nil
        let extracted = PersonalInterviewExtractor.extractLocally(rawText: rawText, questions: store.questions)
        guard !extracted.isEmpty else {
            errorMessage = "未从原文中提取到问题，可直接点「直接保存记录」保留原文，或检查每行问题内容。"
            return
        }
        items = extracted
        step = 2
    }

    private func extractWithAI() {
        errorMessage = nil
        extracting = true
        let text = rawText
        let qs = store.questions
        Task {
            defer { extracting = false }
            do {
                let client = try store.aiClient()
                let extracted = try await PersonalInterviewExtractor.extractWithAI(rawText: text, client: client, questions: qs)
                items = extracted
                step = 2
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func saveInterview(overrideItems: [PersonalInterviewItem]? = nil) {
        errorMessage = nil
        do {
            let created = try store.createPersonalInterview(
                company: company,
                role: role,
                round: round,
                date: date,
                result: result,
                notes: notes,
                rawText: rawText,
                items: overrideItems ?? items,
                projectReviewStatus: "confirmed",
                jdID: jdID,
                previousInterviewID: previousInterviewID,
                category: category
            )
            onCreated(created)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
