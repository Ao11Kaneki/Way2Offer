import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
private func makeMarkdownOpenPanel(message: String, allowsMultiple: Bool) -> NSOpenPanel {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.canCreateDirectories = false
    panel.allowsMultipleSelection = allowsMultiple
    panel.allowedContentTypes = [UTType(filenameExtension: "md"), UTType(filenameExtension: "markdown"), .plainText].compactMap { $0 }
    panel.message = message
    return panel
}

/// Shown only when the user's interview bank has 0 questions, guiding new
/// open-source users to bootstrap their own private question bank.
struct InterviewZeroBankOnboardingCard: View {
    @ObservedObject var store: InterviewStore
    let openImportGuide: () -> Void
    var openAgentWorkspace: (() -> Void)? = nil
    @State private var registeringProject = false
    @State private var selectedDomain: InterviewProjectDomain = .backend

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("从 0 建立你的专属题库").font(.system(size: 16, weight: .semibold))
                Text("Way2Offer 本身定位为本地知识库与练习工具，开源版不含私人题库。推荐按「先建项目 → 再建/联动八股」的顺序，把建库、批量优化及软件个性化拓展交给外部 Coding Agent：")
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary).fixedSize(horizontal: false, vertical: true)
            }
            stepRow(
                number: "1",
                title: "先登记项目，用 Agent 从源码生成项目文档与题库",
                detail: "登记项目名称、本地源码目录与可选学习文档，选择项目领域后一键复制阶段 1 测绘指令，或打开完整建库工作台分步执行 1/2/3 阶段。"
            ) {
                HStack(spacing: 8) {
                    Button("登记项目…") { registeringProject = true }.buttonStyle(DQButtonStyle(prominent: true))
                    Picker("领域", selection: $selectedDomain) {
                        ForEach(InterviewProjectDomain.allCases) { domain in
                            Text(domain.title).tag(domain)
                        }
                    }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 135)
                    Button("复制阶段 1 测绘指令") {
                        store.copyProjectBootstrapPrompt(options: InterviewBootstrapOptions(domain: selectedDomain, stage: .outline))
                    }.buttonStyle(DQButtonStyle())
                    if let openAgentWorkspace {
                        Button("完整建库工作台…") { openAgentWorkspace() }.buttonStyle(DQButtonStyle())
                    }
                }
                if !store.projects.isEmpty {
                    HStack(spacing: 6) {
                        Text("已登记：").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        ForEach(store.projects.map { $0.text("id") }, id: \.self) { id in
                            if let project = store.projects.first(where: { $0.text("id") == id }) {
                                Button("复制「\(project.text("name"))」指令") {
                                    store.copyProjectBootstrapPrompt(
                                        projectID: id,
                                        options: InterviewBootstrapOptions(domain: selectedDomain, stage: .outline)
                                    )
                                }.buttonStyle(DQButtonStyle())
                            }
                        }
                    }
                }
            }
            Divider()
            stepRow(
                number: "2",
                title: "建立八股题库（自动联动项目实战）或导入面经/存量笔记",
                detail: "用外部 Agent 按目标岗位从 0 生成高频八股（命中已登记项目技术点时自动补上真实项目落点），或导入面经、存量八股与已有项目文档。"
            ) {
                HStack(spacing: 8) {
                    Button("复制从 0 生成八股指令") {
                        store.copyKnowledgeBankPrompt(mode: .bootstrapFromScratch, role: "")
                    }.buttonStyle(DQButtonStyle())
                    Button("打开面经与资料导入") { openImportGuide() }.buttonStyle(DQButtonStyle())
                }
            }
            Divider()
            stepRow(
                number: "3",
                title: "先加载 6 题示例库体验完整流程",
                detail: "载入虚构示例项目与经典八股/算法题，立即体验模拟面试、AI 评分、每日背诵与 Obsidian 同步。"
            ) {
                Button("加载示例题库（6 题）") { store.perform { try store.loadDemoBank() } }.buttonStyle(DQButtonStyle())
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 14)
        .sheet(isPresented: $registeringProject) {
            InterviewProjectRegistrationSheet(store: store)
        }
    }

    private func stepRow<Actions: View>(
        number: String,
        title: String,
        detail: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(DQStyle.accent)
                .frame(width: 24, height: 24)
                .background(DQStyle.accent.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(DQStyle.secondary).fixedSize(horizontal: false, vertical: true)
                actions()
            }
        }
    }
}

struct InterviewProjectRegistrationSheet: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var prefix = ""
    @State private var sourceRoot = ""
    @State private var selectedDocURLs: [URL] = []
    @State private var docMode: InterviewProjectDocMode = .linked
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("登记我的项目").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            Text("登记后，你可以一键复制建库指令交给 Agent（未登记文档时会默认一起生成全景学习文档），也可以在导入面经时勾选该项目做源码取证。")
                .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            if let error {
                FieldError(message: error)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("项目名称").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                TextField("例如：OrderFlow / 个人微服务项目", text: $name).dqInput()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("题号前缀（大写字母/数字，如 OF、MP）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                TextField("例如：OF", text: $prefix).dqInput()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("本地源码目录（可选，用于 Agent 源码建库与导入核验）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                HStack(spacing: 8) {
                    TextField("/path/to/your/project", text: $sourceRoot).dqInput()
                    Button("选择目录…") { chooseSourceFolder() }.buttonStyle(DQButtonStyle())
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("项目学习文档（可选，Markdown）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    DQSegmented(selection: $docMode, options: [(.linked, "关联源文件"), (.copied, "复制到资料库")])
                }
                HStack(spacing: 8) {
                    Button("选择文档…") { chooseDocFiles() }.buttonStyle(DQButtonStyle())
                    Text(selectedDocURLs.isEmpty ? "未选择文档（可稍后补登或让 Agent 生成）" : "已选择 \(selectedDocURLs.count) 份 Markdown")
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                }
                if !selectedDocURLs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(selectedDocURLs, id: \.path) { url in
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                                Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button {
                                    selectedDocURLs.removeAll { $0.path == url.path }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                }.buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
                Text("关联本地文档后，同步至 Obsidian 时会单向生成至 `02_项目文档/`，自动把文中题号转为可点击双链，并在背诵清单顶部提供入口；绝不改动你的原文件。")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle())
                Button("登记项目") { submit() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 520)
    }

    private func chooseSourceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择项目源代码根目录"
        if panel.runModal() == .OK, let url = panel.url {
            sourceRoot = url.path
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                name = url.lastPathComponent
            }
        }
    }

    private func chooseDocFiles() {
        let panel = makeMarkdownOpenPanel(message: "选择项目学习文档（Markdown，可选多个）", allowsMultiple: true)
        if panel.runModal() == .OK {
            for url in panel.urls where !selectedDocURLs.contains(where: { $0.path == url.path }) {
                selectedDocURLs.append(url)
            }
        }
    }

    private func submit() {
        do {
            let projectID = try store.registerProject(name: name, prefix: prefix, sourceRoot: sourceRoot)
            if !selectedDocURLs.isEmpty {
                try store.addProjectDocs(projectID: projectID, urls: selectedDocURLs, mode: docMode)
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private enum AgentBootstrapTab: String, CaseIterable, Identifiable {
    case project
    case experience
    case knowledge

    var id: Self { self }
    var title: String {
        switch self {
        case .project: "项目建库"
        case .experience: "实习/正职建库"
        case .knowledge: "八股建库"
        }
    }
}

/// Visual workspace inside the Mock Interview module surfacing project registration,
/// inline Agent bootstrap prompt, project study docs management, and built-in Agent Skills.
struct InterviewAgentWorkspaceSheet: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: AgentBootstrapTab = .project
    @State private var registeringProject = false
    @State private var selectedProjectID: String?
    @State private var bootstrapMode: InterviewProjectBootstrapMode = .docsAndBank
    @State private var bootstrapOptions = InterviewBootstrapOptions()
    @State private var showPromptPreview = false
    @State private var copiedBootstrap = false
    @State private var knowledgeMode: InterviewKnowledgeBankMode = .optimizeAndLinkProjects
    @State private var knowledgeRole = ""
    @State private var knowledgeCount = 30
    @State private var knowledgeFocus = ""
    @State private var knowledgeMemorizationOnly = false
    @State private var knowledgeSkipOptimized = true
    @State private var showKnowledgePreview = false
    @State private var copiedKnowledge = false
    @State private var skills: [InterviewBundledSkill] = []
    @State private var expandedSkillIDs = Set<String>()
    @State private var copiedSkillID: String?
    @State private var localNotice: String?
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("建库内置 Skill").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle()).help("关闭")
            }

            DQSegmented(
                selection: $activeTab,
                options: AgentBootstrapTab.allCases.map { ($0, $0.title) },
                fill: true
            )

            if let localError {
                FieldError(message: localError).textSelection(.enabled)
            }
            if let localNotice {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(DQStyle.success)
                    Text(localNotice).font(.system(size: 12)).foregroundStyle(DQStyle.ink).textSelection(.enabled)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(DQStyle.success.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    agentPositioningBanner
                    switch activeTab {
                    case .project:
                        promptSection
                        projectDocsSection
                    case .experience:
                        InterviewExperienceBootstrapSection(
                            store: store,
                            onNotice: { showNotice($0) },
                            onError: { localError = $0 }
                        )
                    case .knowledge:
                        knowledgeBankSection
                    }
                    skillsSection
                }.padding(1)
            }

            HStack {
                Button("打开资料库") { store.revealRoot() }
                    .disabled(store.root == nil)
                Button("刷新题库") {
                    runAction {
                        try store.reload()
                        showNotice("题库与文档已刷新。")
                    }
                }
                .disabled(store.root == nil)
                Spacer()
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .buttonStyle(DQButtonStyle())
        }
        .padding(22)
        .frame(width: 720, height: 660)
        .background(DQStyle.canvas)
        .onAppear {
            reloadSkills()
            bootstrapMode = store.defaultBootstrapMode(projectID: selectedProjectID)
            knowledgeMode = store.questions.contains(where: { $0.section == "八股" })
                ? .optimizeAndLinkProjects
                : .bootstrapFromScratch
        }
        .onChange(of: selectedProjectID) { _, newValue in
            bootstrapMode = store.defaultBootstrapMode(projectID: newValue)
        }
        .sheet(isPresented: $registeringProject) {
            InterviewProjectRegistrationSheet(store: store)
        }
    }

    private func makeMarkdownOpenPanel(message: String, allowsMultiple: Bool) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = allowsMultiple
        panel.allowedContentTypes = [UTType(filenameExtension: "md"), UTType(filenameExtension: "markdown"), .plainText].compactMap { $0 }
        panel.message = message
        return panel
    }

    private var agentPositioningBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 14))
                .foregroundStyle(DQStyle.accent)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("Way2Offer 定位为本地知识库与练习工具").font(.system(size: 13, weight: .semibold))
                Text("题库批量优化、八股联动项目实战、面经深度导入，以及对开源软件本身的个性化功能拓展，均推荐在外部 Coding Agent（Claude Code / Cursor / Codex / Antigravity）中完成；改完资料库后回软件点「刷新」即可生效。")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DQStyle.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DQStyle.accent.opacity(0.22)))
    }

    private var knowledgeBankSection: some View {
        let memKnowledgeCount = store.memorizationBank.filter { $0.section == "八股" }.count
        let optimizedKnowledgeCount = store.questions.filter { $0.section == "八股" && $0.isAnswerOptimized }.count
        let prompt = store.externalKnowledgeBankPrompt(
            mode: knowledgeMode,
            role: knowledgeRole,
            projectID: selectedProjectID,
            questionCount: knowledgeCount,
            extraFocus: knowledgeFocus,
            memorizationOnly: knowledgeMemorizationOnly,
            skipOptimized: knowledgeSkipOptimized
        )
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("八股建库与项目实战联动").font(.system(size: 14, weight: .semibold))
                Spacer()
                if store.projects.isEmpty {
                    Text("尚未登记项目（仅通用八股）")
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                } else {
                    Text("可联动 \(selectedProjectID == nil ? store.projects.count : 1) 个已登记项目")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.accent)
                }
            }

            DQSegmented(
                selection: $knowledgeMode,
                options: InterviewKnowledgeBankMode.allCases.map { ($0, $0.title) },
                fill: true
            )
            Text(knowledgeMode.hint)
                .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if knowledgeMode == .optimizeAndLinkProjects {
                HStack(spacing: 16) {
                    Toggle("仅优化背诵题库中的八股（\(memKnowledgeCount) 题）", isOn: $knowledgeMemorizationOnly)
                        .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                    Toggle("跳过已优化题目（已标 \(optimizedKnowledgeCount) 题）", isOn: $knowledgeSkipOptimized)
                        .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                    Spacer()
                }
            } else {
                HStack(spacing: 10) {
                    TextField("目标岗位/方向（如：Java 后端 / AI Agent / 前端）", text: $knowledgeRole)
                        .dqInput()
                    HStack(spacing: 6) {
                        Text("目标题量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        Stepper("\(knowledgeCount) 题", value: $knowledgeCount, in: 10...80, step: 5)
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    }
                }
            }

            TextField(
                knowledgeMode == .optimizeAndLinkProjects
                    ? "补充联动重点，或单独点名需重写的题号（如：BG-012 仍需补充细节；重点联动线程池、Kafka）"
                    : "补充联动或出题重点（可选，如：线程池参数配置、Kafka 分区与防堆积、Redis 缓存）",
                text: $knowledgeFocus
            )
            .dqInput()

            HStack(spacing: 10) {
                Button {
                    store.copyKnowledgeBankPrompt(
                        mode: knowledgeMode,
                        role: knowledgeRole,
                        projectID: selectedProjectID,
                        questionCount: knowledgeCount,
                        extraFocus: knowledgeFocus,
                        memorizationOnly: knowledgeMemorizationOnly,
                        skipOptimized: knowledgeSkipOptimized
                    )
                    copiedKnowledge = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedKnowledge = false
                    }
                } label: {
                    Label(
                        copiedKnowledge ? "已复制「\(knowledgeMode.title)」指令" : "一键复制「\(knowledgeMode.title)」指令",
                        systemImage: copiedKnowledge ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(prompt == nil)

                Spacer()

                Button {
                    showKnowledgePreview.toggle()
                } label: {
                    Label(showKnowledgePreview ? "收起指令原文" : "预览指令原文", systemImage: showKnowledgePreview ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DQStyle.secondary)
            }

            if showKnowledgePreview {
                InterviewImportCopyBox(value: prompt, label: "八股联动指令", monospaced: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 12)
    }

    private var promptSection: some View {
        let prompt = store.projectBootstrapPrompt(
            projectID: selectedProjectID,
            mode: bootstrapMode,
            options: bootstrapOptions
        )
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("项目源码建库（分步精做）").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("登记项目…") { registeringProject = true }
                    .buttonStyle(DQButtonStyle())
            }

            if !store.projects.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        projectPill(id: nil, title: "全部项目")
                        ForEach(store.projects.map { $0.text("id") }, id: \.self) { id in
                            if let project = store.projects.first(where: { $0.text("id") == id }) {
                                let prefix = project.text("prefix")
                                let label = prefix.isEmpty ? project.text("name") : "\(project.text("name")) · \(prefix)"
                                projectPill(id: id, title: label)
                                    .contextMenu {
                                        Button("重新定位本地源码目录…") { relocateProjectSource(id: id, name: project.text("name")) }
                                        Divider()
                                        Button("移除此项目及关联题/文档", role: .destructive) {
                                            runAction {
                                                try store.deleteProject(id: id)
                                                if selectedProjectID == id { selectedProjectID = nil }
                                                showNotice("已移除项目「\(project.text("name"))」。")
                                            }
                                        }
                                    }
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("项目领域（自动匹配专精建库规则）").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(InterviewProjectDomain.allCases) { domain in
                            let selected = bootstrapOptions.domain == domain
                            Button(domain.title) {
                                bootstrapOptions.domain = domain
                            }
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(selected ? DQStyle.soft : DQStyle.canvas, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? DQStyle.accent.opacity(0.45) : DQStyle.line))
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("执行阶段（推荐分 3 步给外部 Agent 执行，质量最稳）").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                DQSegmented(
                    selection: $bootstrapOptions.stage,
                    options: InterviewBootstrapStage.allCases.map { ($0, $0.title) },
                    fill: true
                )
                Text(bootstrapOptions.stage.hint)
                    .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if bootstrapOptions.stage == .allInOne {
                DQSegmented(
                    selection: $bootstrapMode,
                    options: InterviewProjectBootstrapMode.allCases.map { ($0, $0.title) },
                    fill: true
                )
            }

            HStack(spacing: 14) {
                if bootstrapOptions.stage != .docs {
                    HStack(spacing: 6) {
                        Text("目标题量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        Stepper("\(bootstrapOptions.questionCount) 题", value: $bootstrapOptions.questionCount, in: 5...30)
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    }
                }
                if bootstrapOptions.stage == .docs || (bootstrapOptions.stage == .allInOne && bootstrapMode != .bankOnly) {
                    Toggle("生成动画 SVG", isOn: $bootstrapOptions.includeSVG)
                        .toggleStyle(.switch).controlSize(.small)
                        .font(.system(size: 12))
                }
                Spacer()
            }

            TextField("补充考察重点（可选，如：重点梳理 Agent 调度与容错恢复）", text: $bootstrapOptions.extraFocus)
                .dqInput()

            HStack(spacing: 10) {
                Button {
                    store.copyProjectBootstrapPrompt(
                        projectID: selectedProjectID,
                        mode: bootstrapMode,
                        options: bootstrapOptions
                    )
                    copiedBootstrap = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedBootstrap = false
                    }
                } label: {
                    Label(
                        copiedBootstrap ? "已复制「\(bootstrapOptions.stage.title)」指令" : "一键复制「\(bootstrapOptions.stage.title)」指令",
                        systemImage: copiedBootstrap ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(prompt == nil)

                Spacer()

                Button {
                    showPromptPreview.toggle()
                } label: {
                    Label(showPromptPreview ? "收起指令原文" : "预览指令原文", systemImage: showPromptPreview ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DQStyle.secondary)
            }

            if showPromptPreview {
                InterviewImportCopyBox(value: prompt, label: "源码建库指令", monospaced: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 12)
    }

    private var filteredProjectDocs: [InterviewProjectDoc] {
        if let selectedProjectID {
            return store.projectDocs.documents.filter { $0.projectID == selectedProjectID }
        }
        return store.projectDocs.documents
    }

    private var projectDocsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("项目文档（同步至 02_项目文档）").font(.system(size: 14, weight: .semibold))
                Spacer()
                Toggle("题号转双链", isOn: Binding(
                    get: { store.projectDocs.linkQuestions },
                    set: { enabled in
                        runAction {
                            try store.setProjectDocsLinkQuestions(enabled)
                            showNotice(enabled ? "已开启同步时自动将题号转为 Obsidian 双链。" : "已关闭同步时题号自动转双链。")
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))
                .disabled(store.root == nil)

                if let targetID = selectedProjectID ?? (store.projects.count == 1 ? store.projects.first?.text("id") : nil) {
                    Menu {
                        Button("关联本地源文件（推荐，不复制）") { chooseAndAddDocs(projectID: targetID, mode: .linked) }
                        Button("复制到资料库本地管理") { chooseAndAddDocs(projectID: targetID, mode: .copied) }
                    } label: {
                        Label("添加文档…", systemImage: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else if !store.projects.isEmpty {
                    Menu {
                        ForEach(store.projects.map { $0.text("id") }, id: \.self) { id in
                            if let project = store.projects.first(where: { $0.text("id") == id }) {
                                Menu(project.text("name")) {
                                    Button("关联本地源文件（推荐）") { chooseAndAddDocs(projectID: id, mode: .linked) }
                                    Button("复制到资料库") { chooseAndAddDocs(projectID: id, mode: .copied) }
                                }
                            }
                        }
                    } label: {
                        Label("添加文档…", systemImage: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            if store.projects.isEmpty {
                Text("请先在上方「登记项目…」，之后即可关联各项目的 Markdown 学习文档。")
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            } else if filteredProjectDocs.isEmpty {
                Text("当前未登记项目文档（不登记不影响题库与练习）。点右上角「添加文档…」关联现有 Markdown，或直接复制上方「文档 + 题库」指令让 Agent 从源码生成。")
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    ForEach(filteredProjectDocs) { doc in
                        projectDocRow(doc)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 12)
    }

    private func projectDocRow(_ doc: InterviewProjectDoc) -> some View {
        let projectName = store.projects.first(where: { $0.text("id") == doc.projectID })?.text("name") ?? doc.projectID
        let available = store.root.map { InterviewProjectDocs.isSourceAvailable(for: doc, libraryRoot: $0) } ?? false
        let sourceURL = store.root.flatMap { InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: $0) }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(doc.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(projectName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                    Text(doc.mode.label)
                        .font(.system(size: 10))
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(DQStyle.track, in: Capsule())
                    if !available {
                        Text("源文件缺失")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }
                if let sourceURL {
                    Text(sourceURL.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            Spacer()
            if !available {
                Button("重新定位…") { relocateDoc(doc) }.buttonStyle(DQButtonStyle())
            } else if let sourceURL {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([sourceURL])
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                }
                .buttonStyle(DQIconButtonStyle())
                .help("在 Finder 中显示")
            }
            Button {
                runAction {
                    try store.removeProjectDoc(id: doc.id)
                    showNotice("已移除「\(doc.title)」（源文件未改动）。")
                    bootstrapMode = store.defaultBootstrapMode(projectID: selectedProjectID)
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
            }
            .buttonStyle(DQIconButtonStyle())
            .help("从登记清单移除（仅清理同步副本，不删源文件）")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
    }

    private func chooseAndAddDocs(projectID: String, mode: InterviewProjectDocMode) {
        let panel = makeMarkdownOpenPanel(message: "选择要登记的项目 Markdown 文档", allowsMultiple: true)
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        runAction {
            try store.addProjectDocs(projectID: projectID, urls: panel.urls, mode: mode)
            showNotice("已登记 \(panel.urls.count) 份项目文档。")
            bootstrapMode = store.defaultBootstrapMode(projectID: selectedProjectID)
        }
    }

    private func relocateDoc(_ doc: InterviewProjectDoc) {
        let panel = makeMarkdownOpenPanel(message: "重新定位「\(doc.title)」的本地 Markdown 文件", allowsMultiple: false)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        runAction {
            try store.relocateProjectDoc(id: doc.id, to: url)
            showNotice("已更新「\(doc.title)」的源文件位置。")
        }
    }

    private func projectPill(id: String?, title: String) -> some View {
        let active = selectedProjectID == id
        return Button {
            selectedProjectID = id
        } label: {
            Text(title)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? DQStyle.accent : DQStyle.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(active ? DQStyle.soft : DQStyle.canvas, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? DQStyle.accent.opacity(0.35) : DQStyle.line))
        }.buttonStyle(.plain)
    }

    private var skillsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("内置 Skills").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("更新内置规则") {
                    runAction {
                        guard let root = store.root else { throw InterviewError.message("资料库暂不可用。") }
                        let count = try InterviewLibrary.refreshAgentTemplates(in: root)
                        reloadSkills()
                        showNotice(count == 0 ? "内置 Agent 规则与 Skill 已是最新版本。" : "已同步 \(count) 个内置规则文件，个人题库与记录未受影响。")
                    }
                }.buttonStyle(DQButtonStyle()).disabled(store.root == nil)

                if !skills.isEmpty {
                    Menu {
                        ForEach(Self.installTargets, id: \.title) { target in
                            Button(target.title) {
                                runAction {
                                    let count = try installAllSkillsLocally(into: target.url)
                                    showNotice("已将 \(count) 个内置 Skill 安装到 \(target.url.path)")
                                }
                            }
                        }
                        Divider()
                        Button("选择项目或自定义目录…") {
                            chooseAndInstallSkills(skill: nil)
                        }
                    } label: {
                        Label("安装到 Agent", systemImage: "square.and.arrow.down")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            if skills.isEmpty {
                Text("未检测到内置 Skill 资源，请重新安装完整应用。")
                    .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(skills) { skill in
                        skillCard(skill)
                    }
                }
            }

            Divider()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                    .padding(.top, 2)
                Text("需要个性化拓展软件功能（如调整界面、评分口径或同步结构）？直接用外部 Coding Agent 打开开源仓库源码即可二次开发；本地资料库与软件源码完全独立，修改或重装不会丢失题库数据。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 12)
    }

    private func skillCard(_ skill: InterviewBundledSkill) -> some View {
        let expanded = expandedSkillIDs.contains(skill.id)
        let copied = copiedSkillID == skill.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(skill.displayTitle).font(.system(size: 13, weight: .medium))
                Text(skill.id)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(DQStyle.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(DQStyle.track, in: Capsule())
                Text(skill.isSyncedToLibrary ? "已同步" : "待同步")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(skill.isSyncedToLibrary ? DQStyle.success : DQStyle.accent)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((skill.isSyncedToLibrary ? DQStyle.success : DQStyle.accent).opacity(0.12), in: Capsule())

                Spacer()

                Button(expanded ? "收起" : "预览") {
                    if expanded { expandedSkillIDs.remove(skill.id) } else { expandedSkillIDs.insert(skill.id) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DQStyle.accent)

                Button {
                    if let content = try? String(contentsOf: skill.skillFileURL, encoding: .utf8) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(content, forType: .string)
                        copiedSkillID = skill.id
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "document.on.document")
                        .font(.system(size: 11))
                }
                .buttonStyle(DQIconButtonStyle(active: copied))
                .help(copied ? "已复制 SKILL.md" : "复制 SKILL.md")

                Menu {
                    ForEach(Self.installTargets, id: \.title) { target in
                        Button(target.title) {
                            runAction {
                                let dest = try InterviewLibrary.installBundledSkill(skill, intoSkillsDirectory: target.url)
                                showNotice("已安装「\(skill.id)」到 \(dest.path)")
                            }
                        }
                    }
                    Divider()
                    Button("选择项目或自定义目录…") {
                        chooseAndInstallSkills(skill: skill)
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(DQStyle.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("安装到外部 Agent 目录")
            }

            if expanded {
                let preview = (try? String(contentsOf: skill.skillFileURL, encoding: .utf8)) ?? "无法读取文件内容"
                ScrollView {
                    Text(preview)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DQStyle.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 170)
                .padding(10)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
    }

    private struct InstallTarget {
        let title: String
        let url: URL
    }

    private static var installTargets: [InstallTarget] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            InstallTarget(title: "通用 Agent 目录 (~/.agents/skills)", url: home.appendingPathComponent(".agents/skills")),
            InstallTarget(title: "Claude Code (~/.claude/skills)", url: home.appendingPathComponent(".claude/skills")),
            InstallTarget(title: "Gemini / Antigravity (~/.gemini/skills)", url: home.appendingPathComponent(".gemini/skills")),
            InstallTarget(title: "Codex (~/.codex/skills)", url: home.appendingPathComponent(".codex/skills")),
        ]
    }

    private func relocateProjectSource(id: String, name: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "为项目「\(name)」重新选择本地源码根目录"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        runAction {
            try store.updateProject(id: id, sourceRoot: folder.path)
            showNotice("已更新「\(name)」的源码路径。")
        }
    }

    private func installAllSkillsLocally(into directory: URL) throws -> Int {
        guard !skills.isEmpty else { throw InterviewError.message("应用包内未找到内置 Skill 资源。") }
        for skill in skills {
            _ = try InterviewLibrary.installBundledSkill(skill, intoSkillsDirectory: directory)
        }
        return skills.count
    }

    private func chooseAndInstallSkills(skill: InterviewBundledSkill?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择项目根目录（将自动安装到 .agents/skills/）或直接选择目标 skills 目录"
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        let targetDir = chosen.lastPathComponent.lowercased() == "skills"
            ? chosen
            : chosen.appendingPathComponent(".agents/skills")
        runAction {
            if let skill {
                let dest = try InterviewLibrary.installBundledSkill(skill, intoSkillsDirectory: targetDir)
                showNotice("已安装「\(skill.id)」到 \(dest.path)")
            } else {
                let count = try installAllSkillsLocally(into: targetDir)
                showNotice("已将 \(count) 个内置 Skill 安装到 \(targetDir.path)")
            }
        }
    }

    private func reloadSkills() {
        skills = store.bundledSkills()
    }

    private func showNotice(_ message: String) {
        localError = nil
        localNotice = message
    }

    private func runAction(_ work: () throws -> Void) {
        do {
            localError = nil
            try work()
        } catch {
            localNotice = nil
            localError = error.localizedDescription
        }
    }
}
