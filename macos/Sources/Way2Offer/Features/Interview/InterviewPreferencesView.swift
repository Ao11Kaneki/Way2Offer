import SwiftUI

enum InterviewSettingsSection {
    case library
    case interview
}

struct InterviewPreferencesView: View {
    var section: InterviewSettingsSection = .library
    @EnvironmentObject private var interview: InterviewStore
    @State private var clear = false
    @State private var showCodeTopPicker = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch section {
            case .library:
                sectionCard("浏览与题库") {
                    HStack {
                        Text("默认进入背诵题库").font(.system(size: 13))
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { interview.defaultLibraryMemorization },
                            set: { value in interview.perform { try interview.setDefaultLibraryMemorization(value) } }
                        )).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    Divider()
                    HStack {
                        Text("允许累计项目题面经次数").font(.system(size: 13))
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { interview.countProjectSeenIn },
                            set: { value in interview.perform { try interview.setCountProjectSeenIn(value) } }
                        )).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    Divider()
                    Text(interview.root?.path ?? "资料库暂不可用").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(DQStyle.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    HStack(spacing: 8) {
                        Button("打开资料库") { interview.revealRoot() }
                        Button("复制路径") { interview.copyLibraryPath() }
                    }.buttonStyle(DQButtonStyle())
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CodeTop 算法题库").font(.system(size: 13))
                            Text("前 \(interview.codetopTopN) 名 · \(interview.codetopUpdatedAt.isEmpty ? "内置" : interview.codetopUpdatedAt)")
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        }
                        Spacer()
                        Button(interview.updatingCodeTop ? "更新中…" : "更新排名") {
                            Task { await interview.refreshCodeTopFromGitHub() }
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(interview.updatingCodeTop || interview.syncing || interview.busy)
                        Button("前 \(interview.codetopTopN) 名…") { showCodeTopPicker = true }
                            .buttonStyle(DQButtonStyle())
                            .disabled(interview.updatingCodeTop || interview.syncing || interview.busy)
                            .popover(isPresented: $showCodeTopPicker, arrowEdge: .bottom) {
                                InterviewCodeTopPickerView(store: interview)
                            }
                    }
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("LeetCode Hot 100").font(.system(size: 13))
                            Text((interview.hot100Enabled ? "已引入" : "未引入") + " · \(interview.hot100UpdatedAt.isEmpty ? "内置" : interview.hot100UpdatedAt)")
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        }
                        Spacer()
                        Button(interview.updatingHot100 ? "更新中…" : "更新题单") {
                            Task { await interview.refreshHot100FromLeetCode() }
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(interview.updatingHot100 || interview.syncing || interview.busy)
                        Button(interview.hot100Enabled ? "移除" : "一键引入") {
                            interview.perform { try interview.setHot100Enabled(!interview.hot100Enabled) }
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(interview.updatingHot100 || interview.syncing || interview.busy)
                    }
                }
                sectionCard("Obsidian 同步") {
                    Text(interview.outputFolder?.path ?? "未设置同步目录").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(DQStyle.secondary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    HStack {
                        Button("选择文件夹…") { interview.chooseOutputFolder() }
                        Button("打开目录") { interview.revealExports() }.disabled(interview.outputFolder == nil)
                        Button(interview.syncing ? "正在同步…" : "立即同步") { Task { await interview.synchronize() } }.disabled(interview.syncing || interview.outputFolder == nil)
                        Button("更新并同步题库") { interview.perform { try interview.exportBank() } }.disabled(interview.syncing)
                        Menu { Button("打开本地记录") { interview.revealLocalExports() }; Button("关闭自动同步") { interview.perform { try interview.saveOutputFolder(nil) } } } label: { Image(systemName: "ellipsis") }.fixedSize()
                    }.buttonStyle(DQButtonStyle())
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("同步内容")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Button("全选") {
                                interview.perform { try interview.setSyncSections(Set(InterviewSyncSection.allCases)) }
                            }
                            .font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(DQStyle.accent)
                            .disabled(interview.syncing || interview.busy)
                            Button("仅选已有内容") {
                                interview.perform { try interview.setSyncSections(nonEmptySyncSections) }
                            }
                            .font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(DQStyle.accent)
                            .disabled(interview.syncing || interview.busy)
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                            ForEach(InterviewSyncSection.allCases) { item in
                                let countText = syncSectionCountLabel(item)
                                Toggle(isOn: Binding(
                                    get: { interview.syncSections.contains(item) },
                                    set: { enabled in
                                        var updated = interview.syncSections
                                        if enabled { updated.insert(item) } else { updated.remove(item) }
                                        interview.perform { try interview.setSyncSections(updated) }
                                    }
                                )) {
                                    HStack(spacing: 4) {
                                        Text(item.title).font(.system(size: 12))
                                        Text(countText)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(countText == "暂无" ? DQStyle.secondary.opacity(0.65) : DQStyle.secondary)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                .disabled(interview.syncing || interview.busy)
                            }
                        }
                    }
                }
            case .interview:
                sectionCard("AI 模型") {
                    InterviewAIProfileSettingsCard(interview: interview)
                }
                .id("settings-ai-model")
                sectionCard("记录与备份") {
                    HStack {
                        Button("清空面试历史…", role: .destructive) { clear = true }.disabled(interview.busy || interview.syncing)
                        Button("查看已删除资料") { interview.revealDeleted() }
                        Button("打开题库备份") { interview.revealBackups() }
                    }.buttonStyle(DQButtonStyle())
                }
            }
        }
        .confirmationDialog("清空全部面试历史？", isPresented: $clear, titleVisibility: .visible) {
            Button("清空历史", role: .destructive) { interview.perform { try interview.clearHistory() } }
        } message: { Text("移除全部面试记录、评分、试卷和旧背诵文档，题库与面经原文保留。") }
        .disabled(interview.busy)
        .onAppear { interview.loadKey() }
        .alert("设置", isPresented: Binding(get: { interview.error != nil }, set: { if !$0 { interview.error = nil } })) {
            Button("好") { interview.error = nil }
        } message: { Text(interview.error ?? "") }
    }
    private func sectionCard<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 13, weight: .semibold))
            content()
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(DQStyle.line))
    }
    private func field<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(title).font(.system(size: 11)).foregroundStyle(DQStyle.secondary); content() }
    }
    private func syncSectionCount(_ item: InterviewSyncSection) -> Int {
        switch item {
        case .allBank: interview.questions.count
        case .projectDocs: interview.projectDocs.documents.count
        case .projectBank: interview.questions.filter { $0.section == "项目" }.count
        case .knowledgeBank: interview.questions.filter { $0.section == "八股" }.count
        case .memorizationBank: interview.memorizationBankIDs.count
        case .dailyLists: interview.memorizationLists.count + interview.sessions.filter { !$0.active }.count + interview.freeSessions.filter { !$0.active }.count
        case .personalInterviews: interview.personalInterviews.count
        case .experienceBank: interview.questions.filter(\.isExperience).count
        case .experienceDocs: interview.experienceDocs.documents.count
        }
    }
    private func syncSectionCountLabel(_ item: InterviewSyncSection) -> String {
        let count = syncSectionCount(item)
        return count == 0 ? "暂无" : "\(count)"
    }
    private var nonEmptySyncSections: Set<InterviewSyncSection> {
        Set(InterviewSyncSection.allCases.filter { syncSectionCount($0) > 0 })
    }
}

private struct InterviewAIProfileSettingsCard: View {
    @ObservedObject var interview: InterviewStore
    @State private var editingID = ""
    @State private var name = ""
    @State private var endpoint = ""
    @State private var model = ""
    @State private var apiProtocol: InterviewAIProtocol = .responses
    @State private var useFullURL = false
    @State private var cachedModels: [String] = []
    @State private var keyInput = ""
    @State private var testingConnection = false
    @State private var testStatusText: String?
    @State private var testStatusOK = false

    private var resolvedPreviewURL: String? {
        InterviewAIClient.requestURL(for: InterviewAISettings(
            endpoint: endpoint,
            model: model,
            apiProtocol: apiProtocol,
            useFullURL: useFullURL
        ))?.absoluteString
    }

    private var currentProfile: InterviewAIProfile? {
        interview.aiProfiles.first { $0.id == editingID } ?? interview.aiProfiles.first
    }

    private var isActiveProfile: Bool {
        currentProfile?.id == interview.activeAIProfileID
    }

    private var hasKeyForCurrent: Bool {
        currentProfile.map { interview.hasStoredKey(for: $0) } ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(interview.aiProfiles) { profile in
                            let selected = profile.id == currentProfile?.id
                            let active = profile.id == interview.activeAIProfileID
                            Button {
                                loadIntoEditor(profile)
                            } label: {
                                HStack(spacing: 5) {
                                    if active {
                                        Circle().fill(DQStyle.success).frame(width: 6, height: 6)
                                    }
                                    Text(profile.name).font(.system(size: 12, weight: selected ? .semibold : .regular))
                                }
                                .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(selected ? DQStyle.soft : DQStyle.canvas, in: Capsule())
                                .overlay(Capsule().strokeBorder(selected ? DQStyle.accent.opacity(0.45) : DQStyle.line))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .dqHorizontalMouseScroll()
                }
                Menu {
                    ForEach(InterviewAIProviderPreset.allCases) { preset in
                        Button(preset.title) {
                            interview.perform {
                                let created = try interview.addAIProfile(preset: preset)
                                loadIntoEditor(created)
                            }
                        }
                    }
                } label: {
                    Label("添加配置", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("配置名称").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    TextField("DeepSeek / OpenRouter", text: $name).dqInput()
                }
                if !isActiveProfile, let profile = currentProfile {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(" ").font(.system(size: 11))
                        Button("设为默认") {
                            interview.perform {
                                try saveCurrent(makeActive: true)
                                try interview.selectActiveAIProfile(profile.id)
                            }
                        }
                        .buttonStyle(DQButtonStyle())
                    }
                }
                if interview.aiProfiles.count > 1, let profile = currentProfile {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(" ").font(.system(size: 11))
                        Button(role: .destructive) {
                            interview.perform {
                                try interview.deleteAIProfile(profile.id)
                                if let next = interview.aiProfiles.first { loadIntoEditor(next) }
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .help("删除此配置")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("接口协议").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                DQSegmented(selection: $apiProtocol, options: InterviewAIProtocol.allCases.map { ($0, $0.title) }, fill: true)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("API 请求地址").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Toggle("完整 URL", isOn: $useFullURL)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                }
                TextField(useFullURL ? "https://…/v1\(apiProtocol.defaultPathSuffix)" : "https://api.openai.com/v1", text: $endpoint).dqInput()
                if let resolved = resolvedPreviewURL {
                    Text(resolved)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("模型名称").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    if !cachedModels.isEmpty {
                        Text("\(cachedModels.count) 个模型")
                            .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                    }
                }
                HStack(spacing: 8) {
                    TextField("模型名称", text: $model).dqInput()
                    if !cachedModels.isEmpty {
                        Menu {
                            ForEach(cachedModels, id: \.self) { id in
                                Button(id) { model = id }
                            }
                        } label: {
                            Label("选模型", systemImage: "chevron.down.circle")
                                .font(.system(size: 12))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    Button(interview.fetchingModels ? "拉取中…" : "拉取模型") {
                        guard let profile = currentProfile else { return }
                        Task {
                            if let models = await interview.fetchModels(for: profile.id, endpoint: endpoint, apiProtocol: apiProtocol, keyOverride: keyInput) {
                                cachedModels = models
                                if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let first = models.first {
                                    model = first
                                }
                            }
                        }
                    }
                    .buttonStyle(DQButtonStyle())
                    .disabled(interview.fetchingModels || endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("API 密钥").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                HStack(spacing: 8) {
                    SecureField(hasKeyForCurrent ? "已保存" : "API Key", text: $keyInput).dqInput()
                    if hasKeyForCurrent, let profile = currentProfile {
                        Button("清除") {
                            interview.perform { try interview.clearKey(for: profile.id) }
                            keyInput = ""
                        }.buttonStyle(DQButtonStyle())
                    }
                }
            }

            HStack(spacing: 10) {
                Button("保存配置") {
                    interview.perform { try saveCurrent(makeActive: isActiveProfile) }
                }.buttonStyle(DQButtonStyle(prominent: true))
                Button(testingConnection ? "测试中…" : "测试连接") {
                    Task { await runDirectTest() }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(testingConnection || resolvedPreviewURL == nil || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("保存并测试") {
                    guard currentProfile != nil else { return }
                    do {
                        try saveCurrent(makeActive: isActiveProfile)
                        Task { await runDirectTest() }
                    } catch {
                        interview.error = error.localizedDescription
                    }
                }.buttonStyle(DQButtonStyle()).disabled(testingConnection)
                if interview.busy || testingConnection { ProgressView().controlSize(.small) }
            }
            if let testStatusText {
                HStack(spacing: 6) {
                    Image(systemName: testStatusOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(testStatusOK ? DQStyle.success : Color.orange)
                        .font(.system(size: 11.5))
                    Text(testStatusText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(testStatusOK ? DQStyle.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            if let active = interview.aiProfiles.first(where: { $0.id == interview.activeAIProfileID }) ?? interview.aiProfiles.first {
                loadIntoEditor(active)
            }
        }
    }

    private func loadIntoEditor(_ profile: InterviewAIProfile) {
        editingID = profile.id
        name = profile.name
        endpoint = profile.endpoint
        model = profile.model
        apiProtocol = profile.apiProtocol
        useFullURL = profile.useFullURL
        cachedModels = profile.cachedModels
        keyInput = ""
        testStatusText = nil
    }

    private func runDirectTest() async {
        guard !testingConnection else { return }
        testingConnection = true
        testStatusText = nil
        defer { testingConnection = false }
        switch await interview.testAIConnection(
            profileID: currentProfile?.id,
            modelOverride: model,
            endpointOverride: endpoint,
            apiProtocolOverride: apiProtocol,
            useFullURLOverride: useFullURL,
            keyOverride: keyInput
        ) {
        case .success(let ms):
            testStatusOK = true
            testStatusText = "连接成功（\(ms) ms）"
        case .failure(let err):
            testStatusOK = false
            testStatusText = err.localizedDescription
        }
    }

    private func saveCurrent(makeActive: Bool) throws {
        guard var profile = currentProfile else { return }
        profile.name = name
        profile.endpoint = endpoint
        profile.model = model
        profile.apiProtocol = apiProtocol
        profile.useFullURL = useFullURL
        profile.cachedModels = cachedModels
        try interview.saveAIProfile(profile, newKey: keyInput, makeActive: makeActive)
        keyInput = ""
    }
}
