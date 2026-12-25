import AppKit
import SwiftUI

struct InterviewJobDescriptionsSheet: View {
    @ObservedObject var store: InterviewStore
    var initialSelectedID: String? = nil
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
        VStack(spacing: 0) {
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
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .background(DQStyle.surface)

            Rectangle().fill(DQStyle.line).frame(height: 1)

            HStack(spacing: 0) {
                listColumn
                    .frame(width: 288)
                    .background(DQStyle.surface.opacity(0.55))
                Rectangle().fill(DQStyle.line).frame(width: 1)
                detailColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DQStyle.canvas)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 920, height: 640)
        .background(DQStyle.canvas)
        .onAppear {
            if let initID = initialSelectedID, store.jobDescriptions.contains(where: { $0.id == initID }) {
                selectedID = initID
            } else if selectedID == nil {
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
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DQStyle.secondary)
                    TextField("搜索公司、岗位或正文", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DQStyle.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))

                Button {
                    beginCreate()
                } label: {
                    Label("新建", systemImage: "plus")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .fixedSize()
            }
            .padding(12)

            Rectangle().fill(DQStyle.line.opacity(0.75)).frame(height: 1)

            if filteredJDs.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "briefcase")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(DQStyle.secondary.opacity(0.75))
                    Text(store.jobDescriptions.isEmpty ? "还没有保存的岗位 JD" : "没有匹配的岗位 JD")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                    if store.jobDescriptions.isEmpty {
                        Button("新建第一条 JD") { beginCreate() }
                            .buttonStyle(DQButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredJDs) { jd in
                            let isSelected = editorMode != .create && selectedID == jd.id
                            let linkedTotal = linkedSessions(for: jd).count + linkedPersonalInterviews(for: jd).count
                            JDListRow(jd: jd, isSelected: isSelected, linkedCount: linkedTotal) {
                                selectedID = jd.id
                                editorMode = nil
                                localError = nil
                            }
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
                    }
                    .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private extension InterviewJobDescriptionsSheet {
    func viewerPane(_ jd: InterviewJobDescription) -> some View {
        let linked = linkedSessions(for: jd)
        let linkedPersonal = linkedPersonalInterviews(for: jd)
        let hasSplitMeta = !jd.company.isEmpty && !jd.role.isEmpty
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            if hasSplitMeta {
                                Text(jd.company)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent)
                                    .padding(.horizontal, 8).padding(.vertical, 2.5)
                                    .background(DQStyle.soft, in: Capsule())
                                    .lineLimit(1)
                            }
                            Text("\(jd.content.count) 字 · 更新于 \(jd.updatedAt.prefix(16).replacingOccurrences(of: "T", with: " "))")
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundStyle(DQStyle.secondary)
                                .lineLimit(1)
                        }
                        Text(hasSplitMeta ? jd.role : jd.displayTitle)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(DQStyle.ink)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Button { copyJD(jd) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(DQIconButtonStyle()).help("复制 JD 正文")
                        Button { deleting = jd } label: { Image(systemName: "trash") }
                            .buttonStyle(DQIconButtonStyle()).help("删除这条 JD")
                    }
                }

                HStack(spacing: 8) {
                    Button { launchInterview(with: jd) } label: {
                        Label("用此 JD 开始自由面试", systemImage: "play.fill")
                    }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .fixedSize()

                    if startJDMemorization != nil {
                        Button { launchJDMemorization(with: jd) } label: {
                            Label("背诵试卷", systemImage: "text.book.closed")
                        }
                        .buttonStyle(DQButtonStyle())
                        .fixedSize()
                    }

                    Button { beginEdit(jd) } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()

                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 14)
            .background(DQStyle.surface)

            Rectangle().fill(DQStyle.line).frame(height: 1)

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

                    VStack(alignment: .leading, spacing: 10) {
                        Text("岗位职责与要求")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                        Text(jd.content)
                            .font(.system(size: 13.5)).lineSpacing(6)
                            .foregroundStyle(DQStyle.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dqCard(radius: 10)
                }
                .padding(20)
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
        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(isCreating ? "新建岗位 JD" : "编辑岗位 JD")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(DQStyle.ink)
                Spacer()
                if trimmedCount > 0 {
                    Text("\(trimmedCount) 字")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(DQStyle.surface)

            Rectangle().fill(DQStyle.line).frame(height: 1)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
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
                        .font(.system(size: 13)).lineSpacing(5)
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
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(DQStyle.line).frame(height: 1)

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
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(DQStyle.surface)
        }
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

private struct JDListRow: View {
    let jd: InterviewJobDescription
    let isSelected: Bool
    let linkedCount: Int
    let onSelect: () -> Void

    @State private var hovering = false

    private var hasSplitMeta: Bool { !jd.company.isEmpty && !jd.role.isEmpty }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 5) {
                if hasSplitMeta {
                    HStack(spacing: 6) {
                        Text(jd.company)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(String(jd.updatedAt.prefix(10)))
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.secondary)
                    }
                    Text(jd.role)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.ink)
                        .lineLimit(1)
                } else {
                    HStack(spacing: 6) {
                        Text(jd.displayTitle)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(String(jd.updatedAt.prefix(10)))
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.secondary)
                    }
                }

                HStack(spacing: 6) {
                    Text("\(jd.content.count) 字")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(DQStyle.secondary)
                    if linkedCount > 0 {
                        Text("·")
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                        Text("\(linkedCount) 场关联面试")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DQStyle.accent)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(isSelected ? DQStyle.soft : (hovering ? DQStyle.hover : DQStyle.surface))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(isSelected ? DQStyle.accent.opacity(0.45) : DQStyle.line.opacity(0.85), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
