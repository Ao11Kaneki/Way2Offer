import AppKit
import SwiftUI

struct ExternalAIInterviewSheet: View {
    @ObservedObject var store: InterviewStore
    var initialJobDescriptionID: String? = nil
    var initialPreviousSessionID: String? = nil
    var initialExternalInterview: ExternalInterview? = nil
    var openSettings: (() -> Void)? = nil
    var openImportReceipt: (() -> Void)? = nil
    var openAgentWorkspace: (() -> Void)? = nil
    var openManageJDs: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var selectedProfileID = ""
    @State private var modelOverride = ""
    @State private var companyName = ""
    @State private var role = ""
    @State private var selectedPreviousSessionID = ""
    @State private var useCompanyHints = true
    @State private var previousHandoff = ExternalAIInterviewPrompt.PreviousRoundHandoff()
    @State private var companyHints = ExternalAIInterviewPrompt.CompanyHintsPayload()
    @State private var selectedJDSelection = "" // "" = none, "__new__" = paste new, else saved JD id
    @State private var jobDescription = ""
    @State private var round: ExternalInterviewRound = .firstRound
    @State private var questionCount = 8
    @State private var topics: Set<ExternalInterviewTopic> = [.project, .fundamentals]
    @State private var followUp: ExternalInterviewFollowUp = .standard
    @State private var feedbackMode: ExternalInterviewFeedbackMode = .endSummary
    @State private var resumeSource: ExternalInterviewResumeSource = .inApp
    @State private var selectedResumeID = ""
    @State private var selectedProjectIDs = Set<String>()
    @State private var projectContextPayload: (text: String, groundedCount: Int) = ("", 0)
    @State private var selectedExperienceIDs = Set<String>()
    @State private var pressureVerify = false
    @State private var extraFocus = ""
    @State private var activeExternalInterview: ExternalInterview? = nil
    @State private var activeExternalRawText = ""
    @State private var countedExternalExamIDs = Set<String>()

    @State private var extractedPayload: ExternalInterviewResumePayload = .requiresUpload(title: nil, reason: "")
    @State private var importingResume = false
    @State private var copied = false
    @State private var localError: String?
    @State private var testingConnection = false
    @State private var connectionResult: String?
    @State private var connectionOK = false

    private var selectedProfile: InterviewAIProfile? {
        store.aiProfiles.first { $0.id == selectedProfileID } ?? store.activeAIProfile
    }

    private var effectiveModelName: String {
        let override = modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return override }
        return selectedProfile?.model.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var modelReadyForInApp: Bool {
        guard let profile = selectedProfile else { return false }
        return InterviewAIClient.requestURL(for: profile.asSettings) != nil && !effectiveModelName.isEmpty
    }

    private var resumeReadyForInApp: Bool {
        switch activeResumePayload {
        case .embedded, .omitted: return true
        case .requiresUpload: return false
        }
    }

    private var canStartInApp: Bool {
        modelReadyForInApp && resumeReadyForInApp
    }

    private var selectedResume: InterviewResume? {
        store.resumes.first { $0.id == selectedResumeID } ?? store.resumes.first
    }

    private var selectedResumeURL: URL? {
        guard let resume = selectedResume, let root = store.root else { return nil }
        return InterviewResumes.resolvedFileURL(for: resume, libraryRoot: root)
    }

    private var orderedTopics: [ExternalInterviewTopic] {
        ExternalInterviewTopic.allCases.filter { topics.contains($0) }
    }

    private var experienceContextText: String {
        guard !selectedExperienceIDs.isEmpty else { return "" }
        let selected = store.experiences.filter { selectedExperienceIDs.contains($0.text("id")) }
        let blocks = selected.map { exp -> String in
            let eid = exp.text("id")
            let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
            let confidentiality = InterviewExperienceConfidentiality(rawValue: exp.text("confidentiality")) ?? .sanitized
            var lines = ["## [\(kind)] \(exp.text("name"))"]
            let metaParts: [String] = confidentiality == .open
                ? [exp.text("company"), exp.text("team"), exp.text("role"), exp.text("period")]
                : [exp.text("role"), exp.text("period")]
            let meta = metaParts.filter { !$0.isEmpty }.joined(separator: " · ")
            if !meta.isEmpty { lines.append("背景：\(meta)") }
            if confidentiality == .strict {
                lines.append("保密要求：严格脱敏（已自动隐去真实公司/团队名与文档原文，请仅围绕通用架构与个人职责追问）。")
            }
            let stack = exp.strings("tech_stack").joined(separator: "、")
            if !stack.isEmpty { lines.append("技术栈：\(stack)") }
            if !exp.text("ownership").isEmpty { lines.append("个人职责：\(exp.text("ownership"))") }
            if confidentiality != .strict,
               let root = store.root, let firstDoc = store.experienceDocs(for: eid).first,
               let url = InterviewExperienceDocs.resolvedSourceURL(for: firstDoc, libraryRoot: root),
               let content = try? String(contentsOf: url, encoding: .utf8) {
                lines.append("复盘文档摘录（\(firstDoc.title)）：\n" + String(content.prefix(2000)))
            }
            return lines.joined(separator: "\n")
        }
        return String(blocks.joined(separator: "\n\n").prefix(6000))
    }

    private var selectedSavedJD: InterviewJobDescription? {
        guard !selectedJDSelection.isEmpty, selectedJDSelection != "__new__" else { return nil }
        return store.jobDescriptions.first { $0.id == selectedJDSelection }
    }

    private var completedFreeSessions: [FreeAIInterviewSession] {
        store.freeSessions.filter { !$0.active }
    }

    private var config: ExternalInterviewConfig {
        let builtScript = activeExternalInterview?.buildExamScript(rawText: activeExternalRawText)
        return ExternalInterviewConfig(
            companyName: companyName,
            role: role,
            round: round,
            questionCount: questionCount,
            topics: orderedTopics,
            followUp: followUp,
            feedbackMode: feedbackMode,
            extraFocus: extraFocus,
            jobDescription: selectedJDSelection.isEmpty ? "" : jobDescription,
            projectContext: projectContextPayload.text,
            experienceContext: experienceContextText,
            pressureVerify: pressureVerify,
            previousRoundContext: previousHandoff.text,
            companyHintsContext: (activeExternalInterview == nil && useCompanyHints) ? companyHints.text : "",
            realInterviewTitle: activeExternalInterview?.displayTitle ?? "",
            realInterviewScript: builtScript?.script ?? ""
        )
    }

    private var activeResumePayload: ExternalInterviewResumePayload {
        switch resumeSource {
        case .none:
            return .omitted
        case .manualUpload:
            return .requiresUpload(title: nil, reason: "将在外部 AI 对话中自行上传或粘贴简历。")
        case .inApp:
            return extractedPayload
        }
    }

    private var generatedPrompt: String {
        ExternalAIInterviewPrompt.build(config: config, resume: activeResumePayload)
    }

    private var allocationPreview: String {
        ExternalAIInterviewPrompt.allocateQuestionCounts(total: config.clampedQuestionCount, topics: config.effectiveTopics)
            .map { "\($0.topic.title) \($0.count) 题" }
            .joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "自由 AI 模拟面试")
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }

            HStack(alignment: .top, spacing: 16) {
                configColumn.frame(width: 372)
                previewColumn.frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)

            if let localError { FieldError(message: localError) }
            footerBar
        }
        .padding(22)
        .frame(width: 920, height: 670)
        .background(DQStyle.canvas)
        .onAppear {
            role = store.role
            selectedProfileID = store.activeAIProfileID
            modelOverride = store.activeAIProfile.model
            if let initialID = initialJobDescriptionID,
               let jd = store.jobDescriptions.first(where: { $0.id == initialID }) {
                selectedJDSelection = jd.id
                jobDescription = jd.content
                if !jd.company.isEmpty { companyName = jd.company }
                if !jd.role.isEmpty { role = jd.role }
            }
            if let first = store.resumes.first {
                selectedResumeID = first.id
                resumeSource = .inApp
            } else {
                resumeSource = .none
            }
            if let initialPrev = initialPreviousSessionID,
               completedFreeSessions.contains(where: { $0.id == initialPrev }) {
                selectedPreviousSessionID = initialPrev
                applyPreviousSessionDefaults(initialPrev)
            }
            if let ext = initialExternalInterview {
                activeExternalInterview = ext
                activeExternalRawText = store.root.map { ExternalInterviewLoader.loadRawText(for: ext, libraryRoot: $0) } ?? ""
                if !ext.company.isEmpty && ext.company != "未知" { companyName = ext.company }
                if !ext.role.isEmpty { role = ext.role }
                if ext.round.contains("三面") || ext.round.contains("终面") || ext.round.contains("主管") || ext.round.contains("总监") {
                    round = .thirdRound
                } else if ext.round.contains("二面") {
                    round = .secondRound
                } else {
                    round = .firstRound
                }
                questionCount = ext.buildExamScript(rawText: activeExternalRawText).suggestedCount
                topics = [.project, .fundamentals]
                useCompanyHints = false
            }
            selectedProjectIDs = Set(store.projects.compactMap { project in
                let pid = project.text("id")
                return projectGroundingBadge(for: pid).hasSource ? pid : nil
            })
            selectedExperienceIDs = Set(store.experiences.map { $0.text("id") })
            reloadProjectContext()
            reloadHandoffAndCompanyHints()
        }
        .task(id: "\(resumeSource.rawValue)|\(selectedResumeID)|\(store.resumes.count)") {
            reloadResumePayload()
        }
        .task(id: "\(selectedProjectIDs.sorted().joined(separator: ","))|\(store.projects.count)|\(store.projectDocs.documents.count)") {
            reloadProjectContext()
        }
        .task(id: "\(selectedPreviousSessionID)|\(companyName)|\(store.questions.count)|\(store.personalInterviews.count)|\(store.freeSessions.count)") {
            reloadHandoffAndCompanyHints()
        }
        .fileImporter(
            isPresented: $importingResume,
            allowedContentTypes: InterviewResumes.allowedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                store.perform {
                    let added = try store.importResumes(urls: urls)
                    if let first = added.first {
                        selectedResumeID = first.id
                        resumeSource = .inApp
                        reloadResumePayload()
                    }
                }
            }
        }
    }
}

private extension ExternalAIInterviewSheet {
    var configColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let ext = activeExternalInterview {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(DQStyle.accent)
                            Text("真实面经整场开考")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DQStyle.accent)
                            Spacer()
                            Button("取消挂载") {
                                activeExternalInterview = nil
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                        }
                        Text(ext.displayTitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(2)
                        Text("已载入本场完整脱敏原文作为面试剧本：AI 将自动忽略背景与时间线、把对方项目段替换为拷打你的简历与项目，并按真实提问顺序逐题考察。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DQStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DQStyle.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.accent.opacity(0.3)))
                }

                modelPickerSection

                if !completedFreeSessions.isEmpty {
                    previousRoundSection
                }

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "目标公司")
                        TextField("如：字节跳动", text: $companyName).dqInput()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "目标岗位")
                        TextField("如：后端工程师", text: $role).dqInput()
                    }
                }

                if activeExternalInterview == nil && companyHints.questionCount > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("参考「\(companyHints.displayName)」题单高频考点", isOn: $useCompanyHints)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12, weight: .medium))
                        Text(
                            companyHints.includedCount > 0
                                ? "命中 \(companyHints.sourceCount) 场面经 · \(companyHints.questionCount) 题，精选 Top \(companyHints.includedCount) 考点作选题参考（已避开前序已问）"
                                : "命中 \(companyHints.sourceCount) 场面经 · \(companyHints.questionCount) 题（当前均与前序已问重合）"
                        )
                        .font(.system(size: 10.5))
                        .foregroundStyle(DQStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dqCard(radius: 10)
                }

                jobDescriptionSection

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "面试风格")
                    DQSegmented(selection: $round, options: ExternalInterviewRound.allCases.map { ($0, $0.title) }, fill: true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        FieldLabel(title: "题目数量")
                        Spacer()
                        DQNumberInput(value: $questionCount, in: 3...30, suffix: "题")
                    }
                    HStack(spacing: 6) {
                        ForEach([5, 8, 12, 15], id: \.self) { count in
                            Button("\(count) 题") { questionCount = count }
                                .font(.system(size: 11.5, weight: questionCount == count ? .semibold : .regular))
                                .foregroundStyle(questionCount == count ? DQStyle.accent : DQStyle.secondary)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(questionCount == count ? DQStyle.soft : DQStyle.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(questionCount == count ? DQStyle.accent.opacity(0.4) : DQStyle.line))
                                .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }
                .padding(12).dqCard(radius: 10)

                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(title: "面试内容")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(ExternalInterviewTopic.allCases) { topic in
                            Toggle(topic.title, isOn: Binding(
                                get: { topics.contains(topic) },
                                set: { enabled in
                                    if enabled {
                                        topics.insert(topic)
                                    } else if topics.count > 1 {
                                        topics.remove(topic)
                                    }
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12.5))
                        }
                    }
                    Text("自动配比：\(allocationPreview)")
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).dqCard(radius: 10)

                resumeSection

                projectGroundingSection

                if !store.experiences.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "附加实习/正职上下文")
                        ForEach(store.experiences.indices, id: \.self) { idx in
                            let exp = store.experiences[idx]
                            let eid = exp.text("id")
                            let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                            Toggle("[\(kind)] \(exp.text("name"))", isOn: Binding(
                                get: { selectedExperienceIDs.contains(eid) },
                                set: { if $0 { selectedExperienceIDs.insert(eid) } else { selectedExperienceIDs.remove(eid) } }
                            )).toggleStyle(.checkbox).font(.system(size: 12))
                        }
                        Toggle("开启压力验真追问", isOn: $pressureVerify)
                            .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                    }
                    .padding(12).dqCard(radius: 10)
                }

                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(title: "追问深度")
                    DQSegmented(selection: $followUp, options: ExternalInterviewFollowUp.allCases.map { ($0, $0.title) }, fill: true)
                    FieldLabel(title: "点评节奏")
                    DQSegmented(selection: $feedbackMode, options: ExternalInterviewFeedbackMode.allCases.map { ($0, $0.title) }, fill: true)
                }
                .padding(12).dqCard(radius: 10)

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "补充考察重点")
                    TextField("例如：重点拷打 Redis、MySQL 锁与高并发", text: $extraFocus).dqInput()
                }
            }
            .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6))
        }
    }
}

private extension ExternalAIInterviewSheet {
    var jobDescriptionSection: some View {
        let normalizedJD = ExternalAIInterviewPrompt.normalizeJobDescription(jobDescription)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                FieldLabel(title: "岗位 JD")
                Spacer()
                if let openManageJDs {
                    Button("管理 JD…") {
                        dismiss()
                        openManageJDs()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(DQStyle.accent)
                }
                if let saved = selectedSavedJD {
                    Button {
                        store.perform {
                            try store.deleteJobDescription(saved)
                            selectedJDSelection = ""
                            jobDescription = ""
                        }
                    } label: {
                        Image(systemName: "trash").font(.system(size: 11))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("删除这条已保存的岗位 JD")
                }
            }
            Picker("选择岗位 JD", selection: $selectedJDSelection) {
                Text("不附加 JD").tag("")
                Text("粘贴新 JD（使用后自动保存）").tag("__new__")
                if !store.jobDescriptions.isEmpty {
                    Divider()
                    ForEach(store.jobDescriptions) { jd in
                        Text(jd.pickerLabel).tag(jd.id)
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .onChange(of: selectedJDSelection) { _, newValue in
                if newValue.isEmpty {
                    jobDescription = ""
                } else if newValue == "__new__" {
                    if selectedSavedJD != nil || store.jobDescriptions.contains(where: { $0.content == jobDescription }) {
                        jobDescription = ""
                    }
                } else if let jd = store.jobDescriptions.first(where: { $0.id == newValue }) {
                    jobDescription = jd.content
                    if !jd.company.isEmpty { companyName = jd.company }
                    if !jd.role.isEmpty { role = jd.role }
                }
            }

            if !selectedJDSelection.isEmpty {
                TextEditor(text: $jobDescription)
                    .font(.system(size: 12)).lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .frame(height: 108)
                    .padding(6)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                    .overlay(alignment: .topLeading) {
                        if jobDescription.isEmpty {
                            Text("粘贴岗位职责与任职要求，开始面试或复制提示词后自动保存，后续可直接选用…")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 11).padding(.top, 12)
                                .allowsHitTesting(false)
                        }
                    }
                if !normalizedJD.text.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DQStyle.success).font(.system(size: 11))
                        Text(normalizedJD.truncated
                             ? "已载入 JD（截断至 \(normalizedJD.text.count) 字）"
                             : "已载入 JD（\(normalizedJD.text.count) 字）")
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                }
            }
        }
        .padding(12).dqCard(radius: 10)
    }

    var resumeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(title: "简历来源")
            DQSegmented(selection: $resumeSource, options: ExternalInterviewResumeSource.allCases.map { ($0, $0.title) }, fill: true)

            if resumeSource == .inApp {
                if store.resumes.isEmpty {
                    HStack(spacing: 8) {
                        Text("软件内暂无简历").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                        Spacer()
                        Button("导入简历…") { importingResume = true }
                            .buttonStyle(DQButtonStyle())
                    }
                } else {
                    HStack(spacing: 8) {
                        Picker("选择简历", selection: $selectedResumeID) {
                            ForEach(store.resumes) { resume in
                                Text("\(resume.title)（\(resume.formatLabel)）").tag(resume.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button { importingResume = true } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .help("导入新简历")
                    }
                    resumeStatusBadge
                }
            }
        }
        .padding(12).dqCard(radius: 10)
    }

    @ViewBuilder
    var resumeStatusBadge: some View {
        switch extractedPayload {
        case .embedded(_, let text, let truncated):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(DQStyle.success).font(.system(size: 11))
                Text(truncated
                     ? "已提取简历正文（截断至 \(text.count) 字）"
                     : "已提取简历正文（\(text.count) 字）")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .omitted:
            HStack(spacing: 6) {
                Image(systemName: "info.circle").foregroundStyle(DQStyle.secondary).font(.system(size: 11))
                Text("本次不附带简历，将仅围绕岗位、JD 与已选项目/经历展开提问")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .requiresUpload(_, let reason):
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange).font(.system(size: 11))
                    Text(reason)
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let url = selectedResumeURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Label("在 Finder 中显示简历", systemImage: "folder")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(DQButtonStyle())
                }
            }
        }
    }

    var projectGroundingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                FieldLabel(title: "项目实现依据")
                Spacer()
                if let openAgentWorkspace {
                    Button(store.projects.isEmpty ? "去登记项目…" : "补充文档…") {
                        dismiss()
                        openAgentWorkspace()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(DQStyle.accent)
                }
            }
            if store.projects.isEmpty {
                Text("暂未登记项目或全景学习文档")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            } else {
                ForEach(store.projects.indices, id: \.self) { idx in
                    let project = store.projects[idx]
                    let pid = project.text("id")
                    let badge = projectGroundingBadge(for: pid)
                    HStack(spacing: 6) {
                        Toggle(project.text("name").isEmpty ? pid : project.text("name"), isOn: Binding(
                            get: { selectedProjectIDs.contains(pid) },
                            set: { if $0 { selectedProjectIDs.insert(pid) } else { selectedProjectIDs.remove(pid) } }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                        Spacer(minLength: 4)
                        Text(badge.label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(badge.color)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(badge.color.opacity(0.10), in: Capsule())
                    }
                }
                if projectContextPayload.groundedCount > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DQStyle.success).font(.system(size: 11))
                        Text("已挂载 \(projectContextPayload.groundedCount) 个项目依据（\(projectContextPayload.text.count) 字）")
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                }
            }
        }
        .padding(12).dqCard(radius: 10)
    }

    func projectGroundingBadge(for projectID: String) -> (label: String, color: Color, hasSource: Bool) {
        if let root = store.root,
           store.projectDocs(for: projectID).contains(where: {
               InterviewProjectDocs.resolvedSourceURL(for: $0, libraryRoot: root) != nil
           }) {
            return ("全景文档", DQStyle.success, true)
        }
        let qCount = store.questions.filter { $0.section == "项目" && $0.project == projectID && $0.prepared }.count
        if qCount > 0 {
            return ("题库 \(qCount) 题", DQStyle.accent, true)
        }
        return ("无文档/题卡", Color.orange, false)
    }

    func reloadProjectContext() {
        projectContextPayload = ExternalAIInterviewPrompt.buildProjectContext(
            selectedIDs: selectedProjectIDs,
            projects: store.projects,
            projectDocs: store.projectDocs.documents,
            questions: store.questions,
            libraryRoot: store.root
        )
    }
}

private extension ExternalAIInterviewSheet {
    var previewColumn: some View {
        let prompt = generatedPrompt
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实时提示词预览").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(prompt.count) 字")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
            }
            ScrollView {
                Text(prompt)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(DQStyle.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
        }
    }

    var footerBar: some View {
        HStack(spacing: 10) {
            Button("关闭") { dismiss() }
                .buttonStyle(DQButtonStyle())
                .keyboardShortcut(.cancelAction)
            Spacer()
            if case .requiresUpload = activeResumePayload,
               resumeSource == .inApp,
               let url = selectedResumeURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("显示简历文件", systemImage: "folder")
                }
                .buttonStyle(DQButtonStyle())
            }
            if let openImportReceipt {
                Button {
                    dismiss()
                    openImportReceipt()
                } label: {
                    Label("导入外部回执", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(DQButtonStyle())
            }
            Button {
                copyPrompt()
            } label: {
                Label(copied ? "已复制提示词" : "复制给外部 AI", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(DQButtonStyle())
            Button {
                startInAppInterview()
            } label: {
                Label("在软件内开始面试", systemImage: "play.fill")
            }
            .buttonStyle(DQButtonStyle(prominent: true))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canStartInApp)
            .help(resumeReadyForInApp
                  ? "使用上方直连模型在软件内开始面试"
                  : "当前简历无法直接提取文本；可切换为「不附带简历」开考，或点「复制给外部 AI」手动上传")
        }
    }

    var modelPickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                FieldLabel(title: "软件内直连模型")
                Spacer()
                if let openSettings {
                    Button("管理模型配置…") {
                        dismiss()
                        openSettings()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.plain)
                    .foregroundStyle(DQStyle.accent)
                }
            }
            if !store.aiProfiles.isEmpty {
                Picker("服务商配置", selection: $selectedProfileID) {
                    ForEach(store.aiProfiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .onChange(of: selectedProfileID) { _, newID in
                    if let p = store.aiProfiles.first(where: { $0.id == newID }) {
                        modelOverride = p.model
                    }
                }
            }
            HStack(spacing: 6) {
                TextField("模型名称", text: $modelOverride).dqInput()
                    .onChange(of: modelOverride) { _, _ in connectionResult = nil }
                if let models = selectedProfile?.cachedModels, !models.isEmpty {
                    Menu {
                        ForEach(models, id: \.self) { id in
                            Button(id) { modelOverride = id }
                        }
                    } label: {
                        Image(systemName: "chevron.down.circle").font(.system(size: 13))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("从已拉取的模型列表选择")
                }
                Button(testingConnection ? "测试中…" : "测试连接") {
                    Task { await runConnectionTest() }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(testingConnection || !modelReadyForInApp)
            }
            if let connectionResult {
                HStack(spacing: 6) {
                    Image(systemName: connectionOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(connectionOK ? DQStyle.success : Color.orange)
                        .font(.system(size: 11))
                    Text(connectionResult)
                        .font(.system(size: 11))
                        .foregroundStyle(connectionOK ? DQStyle.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !modelReadyForInApp {
                Text("尚未配置有效 API 接口或模型名；请先在设置中配置，或直接点击「复制给外部 AI」。")
                    .font(.system(size: 11)).foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !resumeReadyForInApp {
                Text("当前所选简历模式需手动上传，不支持软件内直连；可切换为「不附带简历」直接开考，或点「复制给外部 AI」。")
                    .font(.system(size: 11)).foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).dqCard(radius: 10)
    }

    func runConnectionTest() async {
        guard !testingConnection else { return }
        testingConnection = true
        connectionResult = nil
        defer { testingConnection = false }
        switch await store.testAIConnection(profileID: selectedProfile?.id, modelOverride: effectiveModelName) {
        case .success(let ms):
            connectionOK = true
            connectionResult = "连接成功（\(ms) ms），可直接开考。"
        case .failure(let err):
            connectionOK = false
            connectionResult = err.localizedDescription
        }
    }

    var previousRoundSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                FieldLabel(title: "衔接上一轮面评")
                Spacer()
                if previousHandoff.roundCount > 0 {
                    Text("已载入前 \(previousHandoff.roundCount) 轮")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                }
            }
            Picker("衔接上一轮面评", selection: $selectedPreviousSessionID) {
                Text("不衔接（新开一轮）").tag("")
                ForEach(completedFreeSessions.prefix(20)) { session in
                    let scoreText = session.resultSummary?.overallScore.map { " · \($0)分" } ?? ""
                    Text("\(session.displayTitle) · \(session.roundTitle)\(scoreText)")
                        .tag(session.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .onChange(of: selectedPreviousSessionID) { _, newID in
                if !newID.isEmpty {
                    applyPreviousSessionDefaults(newID)
                }
                reloadHandoffAndCompanyHints()
            }
            if previousHandoff.roundCount > 0 {
                Text("将自动带入前序面评交接单：已通过考点不原题重复，薄弱点换场景复核。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).dqCard(radius: 10)
    }

    func applyPreviousSessionDefaults(_ sessionID: String) {
        guard let prev = completedFreeSessions.first(where: { $0.id == sessionID }) else { return }
        if let comp = prev.companyName, !comp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            companyName = comp
        }
        if !prev.role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            role = prev.role
        }
        let next = ExternalInterviewRound.nextRound(after: prev.roundTitle)
        round = next
        topics = Set(next.recommendedTopics)
        if let jdID = prev.jobDescriptionID, store.jobDescriptions.contains(where: { $0.id == jdID }) {
            selectedJDSelection = jdID
            jobDescription = store.jobDescriptions.first(where: { $0.id == jdID })?.content ?? (prev.jobDescription ?? "")
        } else if let jdText = prev.jobDescription, !jdText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            selectedJDSelection = "__new__"
            jobDescription = jdText
        }
        if let rTitle = prev.resumeTitle,
           let matchedResume = store.resumes.first(where: { $0.title == rTitle }) {
            selectedResumeID = matchedResume.id
            resumeSource = .inApp
        }
    }

    func reloadHandoffAndCompanyHints() {
        let passScore = store.config.integer("pass_score", 60)
        if selectedPreviousSessionID.isEmpty {
            previousHandoff = .init()
        } else {
            let chain = store.previousFreeSessionChain(from: selectedPreviousSessionID, maxDepth: 2)
            previousHandoff = ExternalAIInterviewPrompt.buildPreviousRoundContext(chain: chain, passScore: passScore)
        }
        companyHints = ExternalAIInterviewPrompt.buildCompanyHighFreqHints(
            companyName: companyName,
            questions: store.questions,
            personalInterviews: store.personalInterviews,
            excludeTitles: previousHandoff.askedTitles
        )
    }

    private func recordExternalInterviewPracticeIfNeeded() {
        guard let ext = activeExternalInterview, !countedExternalExamIDs.contains(ext.id) else { return }
        countedExternalExamIDs.insert(ext.id)
        _ = try? store.adjustExternalInterviewPracticeCount(id: ext.id, delta: 1)
    }

    func startInAppInterview() {
        guard resumeReadyForInApp else {
            localError = "软件内直连需要可提取文本的软件内简历；当前为手动上传或扫描件，请点「复制给外部 AI」。"
            return
        }
        do {
            localError = nil
            try store.startFreeInterview(
                config: config,
                resume: activeResumePayload,
                profileID: selectedProfile?.id,
                modelOverride: effectiveModelName,
                jobDescriptionID: selectedSavedJD?.id,
                previousSessionID: selectedPreviousSessionID.isEmpty ? nil : selectedPreviousSessionID
            )
            recordExternalInterviewPracticeIfNeeded()
            dismiss()
        } catch {
            localError = error.localizedDescription
        }
    }

    func reloadResumePayload() {
        guard resumeSource == .inApp else { return }
        guard let resume = selectedResume, let url = selectedResumeURL else {
            extractedPayload = .requiresUpload(title: nil, reason: "未找到可用简历，请导入简历或切换为「自行上传」。")
            return
        }
        if let extracted = ExternalAIInterviewPrompt.extractResumeText(from: url, fileExtension: resume.fileExtension) {
            extractedPayload = .embedded(title: resume.title, text: extracted.text, truncated: extracted.truncated)
        } else {
            let reason = ["png", "jpg", "jpeg", "webp"].contains(resume.fileExtension.lowercased())
                ? "当前所选为图片简历，无法直接嵌入文字；提示词已自动切换为等待上传模式，请将图片一并发给外部 AI。"
                : "当前 PDF 未检测到可复制正文（可能是扫描件），提示词已自动切换为等待上传模式，请将 PDF 一并发给外部 AI。"
            extractedPayload = .requiresUpload(title: resume.title, reason: reason)
        }
    }

    func copyPrompt() {
        var savedJDID = selectedSavedJD?.id
        if config.hasJobDescription,
           let saved = store.saveJobDescription(
               existingID: selectedSavedJD?.id,
               company: config.normalizedCompanyName,
               role: config.normalizedRole,
               content: config.jobDescription
           ) {
            selectedJDSelection = saved.id
            savedJDID = saved.id
        }
        let resumeTitle: String? = switch activeResumePayload {
        case .embedded(let title, _, _): title
        case .omitted: nil
        case .requiresUpload(let title, _): title
        }
        store.rememberExternalInterviewDraft(
            config: config,
            resumeTitle: resumeTitle,
            jobDescriptionID: savedJDID,
            previousSessionID: selectedPreviousSessionID.isEmpty ? nil : selectedPreviousSessionID
        )
        NSPasteboard.general.clearContents()
        let ok = NSPasteboard.general.setString(generatedPrompt, forType: .string)
        copied = ok
        if ok {
            recordExternalInterviewPracticeIfNeeded()
            store.notice = config.hasJobDescription
                ? "已复制提示词并保存 JD，面试结束后可点「导入外部回执」归档复盘"
                : "已复制外部 AI 提示词，面试结束后可点「导入外部回执」归档复盘"
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        }
    }
}
