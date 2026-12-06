import AppKit
import SwiftUI

struct ExternalAIInterviewSheet: View {
    @ObservedObject var store: InterviewStore
    var openSettings: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var selectedProfileID = ""
    @State private var modelOverride = ""
    @State private var role = ""
    @State private var round: ExternalInterviewRound = .firstRound
    @State private var questionCount = 8
    @State private var topics: Set<ExternalInterviewTopic> = [.project, .fundamentals]
    @State private var followUp: ExternalInterviewFollowUp = .standard
    @State private var feedbackMode: ExternalInterviewFeedbackMode = .endSummary
    @State private var resumeSource: ExternalInterviewResumeSource = .inApp
    @State private var selectedResumeID = ""
    @State private var selectedExperienceIDs = Set<String>()
    @State private var pressureVerify = false
    @State private var extraFocus = ""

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

    private var canStartInApp: Bool {
        guard let profile = selectedProfile else { return false }
        return InterviewAIClient.requestURL(for: profile.asSettings) != nil && !effectiveModelName.isEmpty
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

    private var config: ExternalInterviewConfig {
        ExternalInterviewConfig(
            role: role,
            round: round,
            questionCount: questionCount,
            topics: orderedTopics,
            followUp: followUp,
            feedbackMode: feedbackMode,
            extraFocus: extraFocus,
            experienceContext: experienceContextText,
            pressureVerify: pressureVerify
        )
    }

    private var activeResumePayload: ExternalInterviewResumePayload {
        switch resumeSource {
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
                Text("软件内直连 / 外部 AI 通用")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(DQStyle.soft, in: Capsule())
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            Text("可直接调用已配置的 API 在软件内实时面试并归档复盘，也可一键复制提示词粘给任意外部 AI。")
                .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)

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
            if let first = store.resumes.first {
                selectedResumeID = first.id
                resumeSource = .inApp
            } else {
                resumeSource = .manualUpload
            }
        }
        .task(id: "\(resumeSource.rawValue)|\(selectedResumeID)|\(store.resumes.count)") {
            reloadResumePayload()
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
                modelPickerSection

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "目标岗位")
                    TextField("例如：后端工程师 / Go 开发", text: $role).dqInput()
                }

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "面试风格")
                    DQSegmented(selection: $round, options: ExternalInterviewRound.allCases.map { ($0, $0.title) }, fill: true)
                    Text(round.shortHint).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        FieldLabel(title: "题目数量")
                        Spacer()
                        Stepper("\(questionCount) 题", value: $questionCount, in: 3...30)
                            .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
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
                    FieldLabel(title: "面试内容（至少 1 项）")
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

                if !store.experiences.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "附加实习/正职上下文（可选）")
                        ForEach(store.experiences.indices, id: \.self) { idx in
                            let exp = store.experiences[idx]
                            let eid = exp.text("id")
                            let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                            Toggle("[\(kind)] \(exp.text("name"))", isOn: Binding(
                                get: { selectedExperienceIDs.contains(eid) },
                                set: { if $0 { selectedExperienceIDs.insert(eid) } else { selectedExperienceIDs.remove(eid) } }
                            )).toggleStyle(.checkbox).font(.system(size: 12))
                        }
                        Toggle("开启压力验真追问（深挖数据口径与真实贡献）", isOn: $pressureVerify)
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
                    FieldLabel(title: "补充考察重点（可选）")
                    TextField("例如：重点拷打 Redis、MySQL 锁与高并发", text: $extraFocus).dqInput()
                }
            }
            .padding(2)
        }
    }
}

private extension ExternalAIInterviewSheet {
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
            } else {
                Text("提示词已内置防幻觉门控：把提示词与简历一起发给外部 AI；若未附简历，AI 会先提醒你上传再出第 1 题。")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                     ? "已提取简历正文（截断至 \(text.count) 字），将自动嵌入提示词。"
                     : "已提取简历正文（\(text.count) 字），将自动嵌入提示词。")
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
                        Label("在 Finder 中显示简历文件（方便拖给外部 AI）", systemImage: "folder")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(DQButtonStyle())
                }
            }
        }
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
                TextField("模型名称（可临时覆盖）", text: $modelOverride).dqInput()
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
                .disabled(testingConnection || !canStartInApp)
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
            if !canStartInApp {
                Text("尚未配置有效 API 接口或模型名；请先在设置中配置，或直接点击「复制给外部 AI」。")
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

    func startInAppInterview() {
        do {
            localError = nil
            try store.startFreeInterview(
                config: config,
                resume: activeResumePayload,
                profileID: selectedProfile?.id,
                modelOverride: effectiveModelName
            )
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
        NSPasteboard.general.clearContents()
        let ok = NSPasteboard.general.setString(generatedPrompt, forType: .string)
        copied = ok
        if ok {
            store.notice = "已复制外部 AI 模拟面试提示词"
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        }
    }
}
