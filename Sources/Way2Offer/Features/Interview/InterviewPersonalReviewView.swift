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
                            ? "点击「导入面经」并开启「个人真实面经」，即可归档整场面试并单独统计个人出现次数。"
                            : "试试换一个公司、岗位或题目关键词。"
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
    var onDeleted: () -> Void
    var onCollapse: (() -> Void)? = nil

    @State private var editing = false
    @State private var company = ""
    @State private var role = ""
    @State private var round = ""
    @State private var date = ""
    @State private var result = "待结果"
    @State private var notes = ""
    @State private var collapsedItems = Set<Int>()
    @State private var confirmingDelete = false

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
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(interview)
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
                .onChange(of: interview.id) { _, _ in
                    editing = false
                    collapsedItems = []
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
                    title: "选择一场个人面经开始复盘",
                    detail: "右侧会按提问顺序展示本场面试官原问、对应标准答案与整场复盘笔记。"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        }
        .frame(minWidth: 250, maxWidth: .infinity, maxHeight: .infinity)
    }

    private func header(_ item: PersonalInterview) -> some View {
        let nonAlgIDs = Set(item.items.compactMap { entry -> String? in
            guard let q = questionsByID[entry.questionID], !q.isAlgorithm else { return nil }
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
                        try store.updatePersonalInterview(item, company: company, role: role, round: round, date: date, result: result, notes: notes)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("本场题目复盘").font(.system(size: 13, weight: .semibold)).foregroundStyle(DQStyle.secondary)
            ForEach(Array(item.items.enumerated()), id: \.offset) { idx, entry in
                let q = questionsByID[entry.questionID]
                let isExpanded = !collapsedItems.contains(idx)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(String(format: "%02d", idx + 1))
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(DQStyle.soft, in: Capsule())
                        if let q {
                            Text("\(q.displayID) · \(q.section) · \(q.topic)")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                        } else {
                            Text(entry.questionID).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                        }
                        Spacer()
                        if let q, !q.isAlgorithm {
                            let inMem = store.memorizationBankIDs.contains(q.id)
                            Button(inMem ? "移出背诵" : "加入背诵") {
                                store.perform { try store.setMemorizationBank([q.id], included: !inMem) }
                            }
                            .buttonStyle(DQButtonStyle())
                            .disabled(store.busy || store.syncing)
                        }
                        if let q {
                            Button("定位题库") { onJumpToQuestion(q.id) }
                                .buttonStyle(DQButtonStyle())
                        }
                    }

                    Text(q?.title ?? entry.rawQuestion)
                        .font(.system(size: 15, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)

                    if let q, !entry.rawQuestion.isEmpty, entry.rawQuestion != q.title {
                        Text("面试官原问：\(entry.rawQuestion)")
                            .font(.system(size: 12))
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(DQStyle.soft.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    }

                    if let q {
                        DisclosureGroup(isExpanded ? "收起标准答案" : "展开标准答案", isExpanded: Binding(
                            get: { isExpanded },
                            set: { open in
                                if open { collapsedItems.remove(idx) } else { collapsedItems.insert(idx) }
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
                }
                .padding(14)
                .background(DQStyle.surface.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line.opacity(0.7)))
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
