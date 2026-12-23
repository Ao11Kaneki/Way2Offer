import AppKit
import SwiftUI

struct InterviewJobDescriptionsSheet: View {
    @ObservedObject var store: InterviewStore
    var startFreeInterview: (String) -> Void
    var startJDMemorization: ((String) -> Void)? = nil
    var openFreeSession: (String) -> Void
    var openPersonalInterview: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    fileprivate enum EditorMode: Equatable {
        case create
        case edit(String)
    }

    @State private var searchText = ""
    @State private var selectedID: String?
    @State private var editorMode: EditorMode?
    @State private var draftCompany = ""
    @State private var draftRole = ""
    @State private var draftContent = ""
    @State private var localError: String?
    @State private var deleting: InterviewJobDescription?

    private var filteredJDs: [InterviewJobDescription] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.jobDescriptions }
        return store.jobDescriptions.filter { jd in
            jd.company.localizedCaseInsensitiveContains(q)
                || jd.role.localizedCaseInsensitiveContains(q)
                || jd.content.localizedCaseInsensitiveContains(q)
        }
    }

    private var selectedJD: InterviewJobDescription? {
        guard let selectedID else { return nil }
        return store.jobDescriptions.first { $0.id == selectedID }
    }

    private func linkedSessions(for jd: InterviewJobDescription) -> [FreeAIInterviewSession] {
        store.freeSessions.filter { session in
            session.jobDescriptionID == jd.id
                || (session.jobDescriptionID == nil
                    && session.hasJobDescription
                    && (session.companyName ?? "") == jd.company
                    && session.role == jd.role)
        }
    }

    private func linkedPersonalInterviews(for jd: InterviewJobDescription) -> [PersonalInterview] {
        store.personalInterviews.filter { !$0.jdID.isEmpty && $0.jdID == jd.id }
    }

    private func personalInterviewSummary(_ interview: PersonalInterview, jd: InterviewJobDescription) -> String {
        var parts: [String] = []
        if !interview.company.isEmpty && interview.company != jd.company {
            parts.append(interview.company)
        }
        if !interview.round.isEmpty {
            parts.append(interview.round)
        }
        parts.append("\(interview.items.count) 题")
        if !interview.result.isEmpty {
            parts.append(interview.result)
        }
        return parts.isEmpty ? interview.displayTitle : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "岗位 JD 管理")
                if !store.jobDescriptions.isEmpty {
                    Text("\(store.jobDescriptions.count) 条")
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(DQStyle.soft, in: Capsule())
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }

            HStack(alignment: .top, spacing: 16) {
                listColumn.frame(width: 270)
                detailColumn.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(22)
        .frame(width: 900, height: 620)
        .background(DQStyle.canvas)
        .onAppear {
            if selectedID == nil {
                selectedID = store.jobDescriptions.first?.id
            }
            if store.jobDescriptions.isEmpty {
                beginCreate()
            }
        }
        .confirmationDialog(
            "删除这条岗位 JD？",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            if let jd = deleting {
                Button("删除", role: .destructive) {
                    store.perform { try store.deleteJobDescription(jd) }
                    if selectedID == jd.id { selectedID = store.jobDescriptions.first?.id }
                    if case .edit(let id) = editorMode, id == jd.id { editorMode = nil }
                    deleting = nil
                }
            }
        } message: {
            Text("仅移除已保存的岗位 JD，已归档的历史模拟面试记录会保留当时的 JD 快照。")
        }
    }
}

private extension InterviewJobDescriptionsSheet {
    var listColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField("搜索公司、岗位或正文", text: $searchText).dqInput()
                Button {
                    beginCreate()
                } label: {
                    Label("新建", systemImage: "plus")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
            }

            if filteredJDs.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "briefcase")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(DQStyle.secondary)
                    Text(store.jobDescriptions.isEmpty ? "还没有保存的岗位 JD" : "没有匹配的岗位 JD")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                    if store.jobDescriptions.isEmpty {
                        Button("新建第一条 JD") { beginCreate() }
                            .buttonStyle(DQButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dqCard(radius: 10)
            } else {
                List(filteredJDs, selection: Binding(
                    get: { editorMode == .create ? nil : selectedID },
                    set: { newID in
                        if let newID {
                            selectedID = newID
                            editorMode = nil
                            localError = nil
                        }
                    }
                )) { jd in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(jd.displayTitle)
                            .font(.system(size: 13.5, weight: .medium))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text("\(jd.content.count) 字")
                            Text("·")
                            Text(String(jd.updatedAt.prefix(10)))
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                    }
                    .padding(.vertical, 6)
                    .tag(jd.id)
                    .contextMenu {
                        Button("用此 JD 开始自由面试") { launchInterview(with: jd) }
                        if startJDMemorization != nil {
                            Button("用此 JD 生成背诵试卷") { launchJDMemorization(with: jd) }
                        }
                        Button("编辑") { beginEdit(jd) }
                        Button("复制正文") { copyJD(jd) }
                        Divider()
                        Button("删除…", role: .destructive) { deleting = jd }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
            }
        }
    }

    @ViewBuilder
    var detailColumn: some View {
        if let mode = editorMode {
            editorPane(mode)
        } else if let jd = selectedJD {
            viewerPane(jd)
        } else {
            InterviewEmptyState(icon: "briefcase", title: "选择一条岗位 JD", detail: "或点击左侧「新建」录入目标岗位职责与要求")
                .dqCard(radius: 10)
        }
    }
}

private extension InterviewJobDescriptionsSheet {
    func viewerPane(_ jd: InterviewJobDescription) -> some View {
        let linked = linkedSessions(for: jd)
        let linkedPersonal = linkedPersonalInterviews(for: jd)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(jd.displayTitle)
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(2)
                    Text("\(jd.content.count) 字 · 更新于 \(jd.updatedAt.prefix(16).replacingOccurrences(of: "T", with: " "))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DQStyle.secondary)
                }
                Spacer(minLength: 8)
                Button { deleting = jd } label: { Image(systemName: "trash") }
                    .buttonStyle(DQIconButtonStyle()).help("删除这条 JD")
                Button { copyJD(jd) } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(DQIconButtonStyle()).help("复制 JD 正文")
                Button { beginEdit(jd) } label: { Label("编辑", systemImage: "pencil") }
                    .buttonStyle(DQButtonStyle())
                if startJDMemorization != nil {
                    Button { launchJDMemorization(with: jd) } label: {
                        Label("背诵试卷", systemImage: "text.book.closed")
                    }
                    .buttonStyle(DQButtonStyle())
                }
                Button { launchInterview(with: jd) } label: {
                    Label("用此 JD 开始自由面试", systemImage: "play.fill")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !linkedPersonal.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("关联个人面试（\(linkedPersonal.count) 场）")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                            ForEach(linkedPersonal) { interview in
                                Button {
                                    dismiss()
                                    openPersonalInterview?(interview.id)
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("个人面试")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(DQStyle.accent)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(DQStyle.soft, in: Capsule())
                                        if !interview.date.isEmpty {
                                            Text(interview.date)
                                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                                        }
                                        Text(personalInterviewSummary(interview, jd: jd))
                                            .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(DQStyle.secondary)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .dqCard(radius: 8)
                                    .contentShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !linked.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("关联模拟面试（\(linked.count) 场）")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                            ForEach(linked) { session in
                                Button {
                                    dismiss()
                                    openFreeSession(session.id)
                                } label: {
                                    HStack(spacing: 8) {
                                        Text(session.effectiveSource.shortTag)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(DQStyle.accent)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(DQStyle.soft, in: Capsule())
                                        Text(String(session.createdAt.prefix(10)))
                                            .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                                        Text(session.compactMetricsSubtitle)
                                            .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(DQStyle.secondary)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .dqCard(radius: 8)
                                    .contentShape(RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(jd.content)
                        .font(.system(size: 13.5)).lineSpacing(5.5)
                        .foregroundStyle(DQStyle.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .dqCard(radius: 10)
                }
                .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 8))
            }
            .id(jd.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private extension InterviewJobDescriptionsSheet {
    func editorPane(_ mode: EditorMode) -> some View {
        let isCreating = mode == .create
        let trimmedCount = ExternalAIInterviewPrompt.normalizeJobDescription(draftContent, maxCharacters: 20_000).text.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isCreating ? "新建岗位 JD" : "编辑岗位 JD")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                if trimmedCount > 0 {
                    Text("\(trimmedCount) 字")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                }
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "目标公司")
                    TextField("如：字节跳动 / 腾讯", text: $draftCompany).dqInput()
                }
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "目标岗位")
                    TextField("如：AI应用开发 / 后端工程师", text: $draftRole).dqInput()
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    FieldLabel(title: "岗位 JD 正文")
                    Spacer()
                    if !draftContent.isEmpty {
                        Button("清空") { draftContent = "" }.buttonStyle(DQButtonStyle())
                    }
                    Button {
                        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                            draftContent = text
                        }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(DQButtonStyle())
                }
                TextEditor(text: $draftContent)
                    .font(.system(size: 13)).lineSpacing(4.5)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
                    .overlay(alignment: .topLeading) {
                        if draftContent.isEmpty {
                            Text("粘贴目标岗位的职位职责与任职要求…")
                                .font(.system(size: 12.5)).lineSpacing(5)
                                .foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 15).padding(.vertical, 16)
                                .allowsHitTesting(false)
                        }
                    }
            }
            .frame(maxHeight: .infinity)

            if let localError { FieldError(message: localError) }

            HStack(spacing: 10) {
                Button("取消") {
                    localError = nil
                    editorMode = nil
                    if selectedID == nil { selectedID = store.jobDescriptions.first?.id }
                }
                .buttonStyle(DQButtonStyle())
                Spacer()
                Button {
                    saveDraft(mode: mode)
                } label: {
                    Label("保存 JD", systemImage: "checkmark")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(trimmedCount == 0)
            }
        }
        .padding(16)
        .dqCard(radius: 10)
    }

    func beginCreate() {
        localError = nil
        draftCompany = ""
        draftRole = store.role
        draftContent = ""
        editorMode = .create
    }

    func beginEdit(_ jd: InterviewJobDescription) {
        localError = nil
        draftCompany = jd.company
        draftRole = jd.role
        draftContent = jd.content
        editorMode = .edit(jd.id)
    }

    func saveDraft(mode: EditorMode) {
        let existingID: String? = switch mode {
        case .create: nil
        case .edit(let id): id
        }
        guard let saved = store.saveJobDescription(
            existingID: existingID,
            company: draftCompany,
            role: draftRole,
            content: draftContent
        ) else {
            localError = "请填写岗位 JD 正文内容。"
            return
        }
        localError = nil
        selectedID = saved.id
        editorMode = nil
        store.notice = existingID == nil ? "已新建岗位 JD：\(saved.displayTitle)" : "已更新岗位 JD：\(saved.displayTitle)"
    }

    func copyJD(_ jd: InterviewJobDescription) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(jd.content, forType: .string)
        store.notice = "已复制岗位 JD：\(jd.displayTitle)"
    }

    func launchInterview(with jd: InterviewJobDescription) {
        dismiss()
        startFreeInterview(jd.id)
    }

    func launchJDMemorization(with jd: InterviewJobDescription) {
        dismiss()
        startJDMemorization?(jd.id)
    }
}
