import SwiftUI

struct PersonalInterviewListColumn: View {
    let interviews: [PersonalInterview]
    let questionsByID: [String: InterviewQuestion]
    @Binding var selectedID: String?
    @Binding var search: String
    var openImport: () -> Void
    var onCollapse: (() -> Void)? = nil

    private var filtered: [PersonalInterview] {
        guard !search.isEmpty else { return interviews }
        return interviews.filter { item in
            let fields = [item.company, item.role, item.round, item.date, item.result, item.notes, item.sourceName]
                + item.items.flatMap { [$0.rawQuestion, questionsByID[$0.questionID]?.title ?? ""] }
            return fields.joined(separator: " ").localizedCaseInsensitiveContains(search)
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
            Divider().overlay(DQStyle.line)

            if filtered.isEmpty {
                VStack(spacing: 12) {
                    InterviewEmptyState(
                        icon: "person.text.rectangle",
                        title: interviews.isEmpty ? "还没有个人面经" : "没有匹配的场次",
                        detail: interviews.isEmpty
                            ? "导入个人真实面经后，全部问题独立保留，仅关联知识库已有题并置顶高频考点。"
                            : "换个关键词试试。"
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
        return Button {
            selectedID = item.id
        } label: {
            VStack(alignment: .leading, spacing: 5) {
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
                    Text(item.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(item.items.count) 题")
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? DQStyle.soft : DQStyle.surface.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? DQStyle.accent.opacity(0.28) : DQStyle.line.opacity(0.6)))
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
    @State private var result = "待结果"
    @State private var jdID = ""
    @State private var previousInterviewID = ""
    @State private var notes = ""
    @State private var collapsedItems = Set<String>()
    @State private var confirmingDelete = false
    @State private var linkingItemIndex: Int?
    @State private var promotingItemIndex: Int?
    @State private var editingItems = false
    @State private var draftItems: [PersonalInterviewItem] = []
    @State private var editingNoteIndex: Int?
    @State private var noteDraft = ""
    @State private var generatingNoteAI = false
    @State private var noteAINotice: String?
    @State private var noteAIError: String?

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
                Group {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(interview)
                        let series = PersonalInterview.chain(containing: interview.id, in: store.personalInterviews)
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
                        }
                        Divider().overlay(DQStyle.line)
                        questionsSection(interview)
                        if !interview.rawText.isEmpty {
                            Divider().overlay(DQStyle.line)
                            DisclosureGroup("查看原始面经原文") {
                                Text(interview.rawText)
                                    .font(.system(size: 12.5))
                                    .lineSpacing(5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                                    .padding(.top, 6)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DQStyle.secondary)
                        }
                    }
                    .padding(24)
                    .textSelection(.enabled)
                }
                .id(interview.id)
                }
                .onChange(of: interview.id) { _, _ in
                    editing = false
                    editingItems = false
                    draftItems = []
                    collapsedItems = []
                    linkingItemIndex = nil
                    promotingItemIndex = nil
                    editingNoteIndex = nil
                    noteDraft = ""
                    generatingNoteAI = false
                    noteAINotice = nil
                    noteAIError = nil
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

    private func header(_ item: PersonalInterview) -> some View {
        let nonAlgIDs = Set(item.items.flatMap(\.linkedQuestionIDs).compactMap { qid -> String? in
            guard let q = questionsByID[qid], !q.isAlgorithm else { return nil }
            return q.id
        })
        let allInMem = !nonAlgIDs.isEmpty && nonAlgIDs.isSubset(of: store.memorizationBankIDs)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.displayTitle).font(.system(size: 20, weight: .semibold)).lineLimit(2)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !item.company.isEmpty { metaChip(item.company) }
                            if !item.role.isEmpty { metaChip(item.role) }
                            if !item.round.isEmpty { metaChip(item.round) }
                            if !item.date.isEmpty { metaChip(item.date) }
                            if !item.result.isEmpty { metaChip(item.result, accent: true) }
                            if !store.jobDescriptions.isEmpty {
                                let linkedJD = store.jobDescriptions.first { $0.id == item.jdID }
                                Menu {
                                    Button {
                                        store.perform { try store.updatePersonalInterviewJD(item, jdID: "") }
                                    } label: {
                                        if linkedJD == nil {
                                            Label("不关联岗位 JD", systemImage: "checkmark")
                                        } else {
                                            Text("不关联岗位 JD")
                                        }
                                    }
                                    Divider()
                                    ForEach(store.jobDescriptions) { jd in
                                        Button {
                                            store.perform { try store.updatePersonalInterviewJD(item, jdID: jd.id) }
                                        } label: {
                                            if linkedJD?.id == jd.id {
                                                Label(jd.displayTitle, systemImage: "checkmark")
                                            } else {
                                                Text(jd.displayTitle)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "briefcase").font(.system(size: 10))
                                        Text(linkedJD.map { "JD · \($0.displayTitle)" } ?? "关联 JD")
                                            .lineLimit(1)
                                        Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .fixedSize()
                                    .foregroundStyle(linkedJD != nil ? DQStyle.accent : DQStyle.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(linkedJD != nil ? DQStyle.soft : DQStyle.track, in: Capsule())
                                }
                                .menuStyle(.borderlessButton)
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
                                        if linkedPrev == nil {
                                            Label("不串联上一轮", systemImage: "checkmark")
                                        } else {
                                            Text("不串联上一轮")
                                        }
                                    }
                                    Divider()
                                    ForEach(prevCandidates) { cand in
                                        let label = cand.date.isEmpty ? cand.displayTitle : "\(cand.displayTitle) (\(cand.date))"
                                        Button {
                                            store.perform { try store.updatePersonalInterviewLink(item, previousInterviewID: cand.id) }
                                        } label: {
                                            if linkedPrev?.id == cand.id {
                                                Label(label, systemImage: "checkmark")
                                            } else {
                                                Text(label)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "link").font(.system(size: 10))
                                        Text(linkedPrev.map { "上一轮 · \($0.round.isEmpty ? $0.displayTitle : $0.round)" } ?? "串联上一轮")
                                            .lineLimit(1)
                                        Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .fixedSize()
                                    .foregroundStyle(linkedPrev != nil ? DQStyle.accent : DQStyle.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(linkedPrev != nil ? DQStyle.soft : DQStyle.track, in: Capsule())
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .disabled(store.busy || store.syncing)
                                .help(linkedPrev.map { "已串联上一轮：\($0.displayTitle)（点击切换或取消）" } ?? "关联上一轮面试，串联 1→2→3 面流程")
                            }
                            if let onCreateNextRound,
                               PersonalInterview.chain(containing: item.id, in: store.personalInterviews).count <= 1 {
                                Button {
                                    onCreateNextRound(item)
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "plus").font(.system(size: 9.5, weight: .semibold))
                                        Text("续录下一轮")
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .fixedSize()
                                    .foregroundStyle(DQStyle.accent)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(DQStyle.soft.opacity(0.75), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("以本场为上一轮导入下一轮个人面经")
                            }
                            Text("共 \(item.items.count) 题")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DQStyle.secondary)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.leading, 2)
                        }
                    }
                }
                Spacer()
                if !nonAlgIDs.isEmpty {
                    Button(allInMem ? "整场已在背诵库" : "整场加入背诵库") {
                        store.perform { try store.setMemorizationBank(nonAlgIDs, included: !allInMem) }
                    }
                    .buttonStyle(DQButtonStyle(prominent: !allInMem))
                    .disabled(store.busy || store.syncing)
                }
                Button(editing ? "取消编辑" : "编辑复盘") {
                    if editing {
                        editing = false
                    } else {
                        company = item.company
                        role = item.role
                        round = item.round
                        date = item.date
                        result = item.result.isEmpty ? "待结果" : item.result
                        jdID = store.jobDescriptions.contains(where: { $0.id == item.jdID }) ? item.jdID : ""
                        previousInterviewID = store.personalInterviews.contains(where: { $0.id == item.previousInterviewID }) ? item.previousInterviewID : ""
                        notes = item.notes
                        editing = true
                    }
                }
                .buttonStyle(DQButtonStyle())
                Button { confirmingDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(DQIconButtonStyle())
                    .help("删除本场个人面经")
                    .disabled(store.busy || store.syncing)
            }
        }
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
                Text("整体复盘笔记").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                TextEditor(text: $notes)
                    .font(.system(size: 13))
                    .frame(height: 96)
                    .padding(6)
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
                            jdID: jdID,
                            previousInterviewID: previousInterviewID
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
            }
        }
        .padding(12)
        .background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line.opacity(0.8)))
    }

    private func notesCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("整体复盘笔记").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.accent)
            Text(InterviewDocuments.styledAnswer(text))
                .font(.system(size: 13.5)).lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(DQStyle.soft.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.accent.opacity(0.18)))
    }

    private func questionsSection(_ item: PersonalInterview) -> some View {
        let items = activeItems(for: item)
        let projNames = Dictionary(uniqueKeysWithValues: store.projects.map { ($0.text("id"), $0.text("name")) })
        let expNames = Dictionary(uniqueKeysWithValues: store.experiences.map { ($0.text("id"), $0.text("name")) })
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("本场题目复盘").font(.system(size: 13, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                Spacer()
                if editingItems {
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
                        store.perform {
                            try store.updatePersonalInterviewItems(item, items: draftItems, projectReviewStatus: "confirmed")
                            editingItems = false
                            draftItems = []
                        }
                    }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(store.busy || store.syncing)
                } else {
                    Button("标记项目与关联") {
                        draftItems = item.items
                        editingItems = true
                    }
                    .buttonStyle(DQButtonStyle())
                    .disabled(store.busy || store.syncing)
                }
            }
            ForEach(Array(items.enumerated()), id: \.offset) { idx, entry in
                personalItemCard(interview: item, idx: idx, entry: entry, projNames: projNames, expNames: expNames)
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
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%02d", idx + 1))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(DQStyle.soft, in: Capsule())
                Text(entry.rawQuestion.isEmpty ? (linkedQuestions.first?.title ?? "未命名问题") : entry.rawQuestion)
                    .font(.system(size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button(editingNoteIndex == idx ? "收起编辑" : (entry.note.isEmpty ? "写回答" : "编辑回答")) {
                        if editingNoteIndex == idx {
                            editingNoteIndex = nil
                            noteAINotice = nil
                            noteAIError = nil
                        } else {
                            editingNoteIndex = idx
                            noteDraft = entry.note
                            noteAINotice = nil
                            noteAIError = nil
                        }
                    }
                    .disabled(generatingNoteAI)
                    Button("转为题库题") {
                        promotingItemIndex = idx
                    }
                    Button(linkedQuestions.isEmpty ? "关联题库题" : "修改关联") {
                        linkingItemIndex = idx
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.busy || store.syncing)
                .help("更多操作")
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
            } else if !entry.projectIDs.isEmpty || !entry.experienceIDs.isEmpty {
                DQFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(entry.projectIDs, id: \.self) { pid in
                        metaChip("项目 · \(projNames[pid] ?? pid)", accent: true)
                    }
                    ForEach(entry.experienceIDs, id: \.self) { eid in
                        metaChip("经历 · \(expNames[eid] ?? eid)", accent: true)
                    }
                }
            }

            if editingNoteIndex == idx {
                personalNoteEditorCard(interview: interview, idx: idx, entry: entry)
            } else if !entry.note.isEmpty {
                let noteKey = "note:\(idx)"
                let noteExpanded = !collapsedItems.contains(noteKey)
                VStack(alignment: .leading, spacing: 6) {
                    DisclosureGroup(noteExpanded ? "收起个人回答 / 复盘笔记" : "展开个人回答 / 复盘笔记", isExpanded: Binding(
                        get: { noteExpanded },
                        set: { open in
                            if open { collapsedItems.remove(noteKey) } else { collapsedItems.insert(noteKey) }
                        }
                    )) {
                        InterviewMarkdownView(text: entry.note, fontSize: 13.5)
                            .padding(.top, 6)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DQStyle.accent)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.accent.opacity(0.2)))
            }

            ForEach(linkedQuestions, id: \.id) { q in
                let expandKey = "\(idx):\(q.id)"
                let isExpanded = !collapsedItems.contains(expandKey)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("\(q.displayID) · \(q.section) · \(q.topic)")
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(DQStyle.accent)
                        Text(q.title)
                            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(DQStyle.ink)
                            .lineLimit(1)
                        Spacer()
                        if !q.isAlgorithm {
                            let inMem = store.memorizationBankIDs.contains(q.id)
                            Button(inMem ? "移出背诵" : "加入背诵") {
                                store.perform { try store.setMemorizationBank([q.id], included: !inMem) }
                            }
                            .buttonStyle(DQButtonStyle())
                            .disabled(store.busy || store.syncing)
                        }
                        Button("定位题库") { onJumpToQuestion(q.id) }
                            .buttonStyle(DQButtonStyle())
                    }
                    DisclosureGroup(isExpanded ? "收起标准答案" : "展开标准答案", isExpanded: Binding(
                        get: { isExpanded },
                        set: { open in
                            if open { collapsedItems.remove(expandKey) } else { collapsedItems.insert(expandKey) }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 8) {
                            if q.isAlgorithm {
                                InterviewAlgorithmNotesSection(question: q, store: nil)
                            } else {
                                InterviewMarkdownView(text: q.answer.isEmpty ? "答案待补充。" : q.answer, fontSize: 13.5)
                                ForEach(Array(q.followups.enumerated()), id: \.offset) { n, f in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("追问 \(n + 1) · \(f.question)").font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                                        InterviewMarkdownView(text: f.answer, fontSize: 13.5)
                                    }.padding(.top, 4)
                                }
                            }
                        }.padding(.top, 8)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DQStyle.secondary)
                }
                .padding(10)
                .background(DQStyle.canvas.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line.opacity(0.7)))
            }
        }
        .padding(14)
        .background(DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line.opacity(0.7)))
    }

    private func personalNoteEditorCard(interview: PersonalInterview, idx: Int, entry: PersonalInterviewItem) -> some View {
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
                        Text(generatingNoteAI ? "正在生成…" : "AI 帮写参考回答")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(generatingNoteAI || entry.rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button {
                    let prompt = InterviewQuestionAnswerGenerator.externalPersonalAnswerPrompt(
                        rawQuestion: entry.rawQuestion,
                        company: interview.company,
                        role: interview.role,
                        round: interview.round,
                        libraryRoot: store.root
                    )
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prompt, forType: .string)
                    noteAINotice = "已复制写回答提示词，可直接粘贴给外部 Agent。"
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
            HStack {
                if !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("清空") { noteDraft = "" }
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
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.accent.opacity(0.35)))
    }

    private func generatePersonalNoteWithAI(interview: PersonalInterview, entry: PersonalInterviewItem) {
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
        let settings = client.settings
        let apiKey = client.key
        let root = store.root
        let projects = store.projects
        let projectDocs = store.projectDocs.documents
        let experiences = store.experiences
        let experienceDocs = store.experienceDocs.documents
        let resumes = store.resumes
        let existing = noteDraft
        Task {
            do {
                let generated = try await InterviewQuestionAnswerGenerator.generatePersonalAnswer(
                    rawQuestion: entry.rawQuestion,
                    existingDraft: existing,
                    company: interview.company,
                    role: interview.role,
                    round: interview.round,
                    projectIDs: entry.projectIDs,
                    experienceIDs: entry.experienceIDs,
                    settings: settings,
                    apiKey: apiKey,
                    libraryRoot: root,
                    projects: projects,
                    projectDocs: projectDocs,
                    experiences: experiences,
                    experienceDocs: experienceDocs,
                    resumes: resumes
                )
                await MainActor.run {
                    noteDraft = generated
                    noteAINotice = "已结合你的简历与项目背景生成初稿，可修改后保存。"
                    generatingNoteAI = false
                }
            } catch {
                await MainActor.run {
                    noteAIError = error.localizedDescription
                    generatingNoteAI = false
                }
            }
        }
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
        let selectedSet = Set(selected)
        return filtered.sorted { a, b in
            let sa = selectedSet.contains(a.id), sb = selectedSet.contains(b.id)
            if sa != sb { return sa }
            let ma = PersonalInterviewExtractor.matchScore(rawQuestion: rawQuestion, question: a, tokens: tokens)
            let mb = PersonalInterviewExtractor.matchScore(rawQuestion: rawQuestion, question: b, tokens: tokens)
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
            } else if role.isEmpty {
                role = store.role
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
                    ForEach(items.indices, id: \.self) { idx in
                        step2ItemCard(idx)
                    }
                }.padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6))
            }
        }
    }

    private func step2ItemCard(_ idx: Int) -> some View {
        let entry = items[idx]
        let linked = entry.linkedQuestionIDs.compactMap { questionsByID[$0] }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(String(format: "%02d", idx + 1))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(DQStyle.soft, in: Capsule())
                TextField("面试官原问", text: Binding(
                    get: { idx < items.count ? items[idx].rawQuestion : "" },
                    set: { if idx < items.count { items[idx].rawQuestion = $0 } }
                )).dqInput()
                Button {
                    items.remove(at: idx)
                } label: { Image(systemName: "trash").font(.system(size: 11)) }
                .buttonStyle(DQIconButtonStyle())
                .help("移除本题")
            }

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
                                if on { items[idx].projectIDs.removeAll { $0 == pid } }
                                else { items[idx].projectIDs.append(pid) }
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
                                if on { items[idx].experienceIDs.removeAll { $0 == eid } }
                                else { items[idx].experienceIDs.append(eid) }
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
                    linkingIndex = idx
                }
                .buttonStyle(DQButtonStyle())
            }
            TextField("可选备注 / 追问记录…", text: Binding(
                get: { idx < items.count ? items[idx].note : "" },
                set: { if idx < items.count { items[idx].note = $0 } }
            )).dqInput()
        }
        .padding(12)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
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
                .disabled(items.allSatisfy { $0.rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
        }
    }

    private func extractLocally() {
        errorMessage = nil
        let extracted = PersonalInterviewExtractor.extractLocally(rawText: rawText, questions: store.questions)
        guard !extracted.isEmpty else {
            errorMessage = "未从原文中提取到问题，请检查每行问题内容。"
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

    private func saveInterview() {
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
                items: items,
                projectReviewStatus: "confirmed",
                jdID: jdID,
                previousInterviewID: previousInterviewID
            )
            onCreated(created)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
