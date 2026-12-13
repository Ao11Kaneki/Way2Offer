import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct InterviewExperienceRegistrationSheet: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var kind: InterviewExperienceKind = .internship
    @State private var name = ""
    @State private var prefix = ""
    @State private var company = ""
    @State private var team = ""
    @State private var role = ""
    @State private var period = ""
    @State private var workspaceRoot = ""
    @State private var confidentiality: InterviewExperienceConfidentiality = .sanitized
    @State private var techStackText = ""
    @State private var ownership = ""
    @State private var docMode: InterviewProjectDocMode = .linked
    @State private var selectedDocURLs: [URL] = []
    @State private var error: String?
    @State private var workspaceNotice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("登记实习 / 正职").font(.system(size: 18, weight: .semibold))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            if let error { FieldError(message: error).textSelection(.enabled) }
            if let workspaceNotice {
                Text(workspaceNotice).font(.system(size: 11.5)).foregroundStyle(DQStyle.success)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("经历类型（必填）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        DQSegmented(
                            selection: $kind,
                            options: InterviewExperienceKind.allCases.map { ($0, $0.title) },
                            fill: true
                        )
                    }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("经历名称（建议脱敏展示名）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            TextField("例如：XX科技-搜索推荐实习", text: $name).dqInput()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("题号前缀（大写字母/数字）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            TextField("例如：SX1 / WK", text: $prefix).dqInput()
                        }.frame(width: 150)
                    }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("公司 / 组织（选填）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            TextField("如：XX 科技", text: $company).dqInput()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("部门 / 团队（选填）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            TextField("如：推荐基础设施组", text: $team).dqInput()
                        }
                    }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("岗位角色（选填）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            TextField("如：后端开发实习生 / 资深后端", text: $role).dqInput()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("起止时间（选填）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            TextField("如：2026-06 ~ 2026-09", text: $period).dqInput()
                        }.frame(width: 180)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("脱敏等级").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        DQSegmented(
                            selection: $confidentiality,
                            options: InterviewExperienceConfidentiality.allCases.map { ($0, $0.title) },
                            fill: true
                        )
                        Text(confidentiality.guidance)
                            .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("素材工作区目录（可选）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        HStack(spacing: 8) {
                            TextField("/path/to/your/work-materials", text: $workspaceRoot).dqInput()
                            Button("选择目录…") { chooseWorkspaceFolder() }.buttonStyle(DQButtonStyle())
                            Button("初始化目录") { initWorkspaceSkeleton() }
                                .buttonStyle(DQButtonStyle())
                                .disabled(workspaceRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .help("在该目录下创建 01_简历与总结 ~ 05_图表与素材 推荐子目录与说明")
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("个人职责（选填）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        TextField("如：主导召回链路延迟优化与监控建设，协作完成灰度发布", text: $ownership).dqInput()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("核心技术栈（选填，逗号分隔）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        TextField("如：Go, Redis, Kafka, ClickHouse", text: $techStackText).dqInput()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("已有实习/正职文档（可选，Markdown）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            Spacer()
                            DQSegmented(selection: $docMode, options: [(.linked, "关联源文件"), (.copied, "复制到资料库")])
                        }
                        HStack(spacing: 8) {
                            Button("选择文档…") { chooseDocFiles() }.buttonStyle(DQButtonStyle())
                            Text(selectedDocURLs.isEmpty ? "未选择文档" : "已选择 \(selectedDocURLs.count) 份 Markdown")
                                .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            Spacer()
                        }
                        if !selectedDocURLs.isEmpty {
                            ForEach(selectedDocURLs, id: \.path) { url in
                                HStack(spacing: 6) {
                                    Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                                    Text(url.lastPathComponent).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Button { selectedDocURLs.removeAll { $0.path == url.path } } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                    }.buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }.padding(1)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle())
                Button("登记\(kind.title)") { submit() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 580, height: 640)
    }

    private func chooseWorkspaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择该段实习/正职经历的素材工作区目录"
        if panel.runModal() == .OK, let url = panel.url {
            workspaceRoot = url.path
            if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { name = url.lastPathComponent }
        }
    }

    private func initWorkspaceSkeleton() {
        let path = workspaceRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        do {
            try store.initializeExperienceWorkspace(at: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
            workspaceNotice = "已初始化 5 个标准素材目录与放入素材说明.md。"
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func chooseDocFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "md"), UTType(filenameExtension: "markdown"), .plainText].compactMap { $0 }
        panel.message = "选择实习/正职复盘文档（Markdown，可选多个）"
        if panel.runModal() == .OK {
            for url in panel.urls where !selectedDocURLs.contains(where: { $0.path == url.path }) {
                selectedDocURLs.append(url)
            }
        }
    }

    private func submit() {
        let stack = techStackText.split { $0 == "," || $0 == "，" || $0 == "、" }.map(String.init)
        do {
            let expID = try store.registerExperience(
                name: name, kind: kind, prefix: prefix, company: company, team: team, role: role,
                period: period, workspaceRoot: workspaceRoot, confidentiality: confidentiality,
                techStack: stack, ownership: ownership
            )
            if !selectedDocURLs.isEmpty {
                try store.addExperienceDocs(experienceID: expID, urls: selectedDocURLs, mode: docMode)
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct InterviewExperienceBootstrapSection: View {
    @ObservedObject var store: InterviewStore
    var onNotice: (String) -> Void
    var onError: (String) -> Void

    @State private var registeringExperience = false
    @State private var selectedExperienceID: String?
    @State private var bootstrapMode: InterviewProjectBootstrapMode = .docsAndBank
    @State private var options = InterviewExperienceBootstrapOptions()
    @State private var showPromptPreview = false
    @State private var copied = false
    @State private var pendingDeleteExperience: (id: String, name: String)?

    private var filteredDocs: [InterviewExperienceDoc] {
        if let selectedExperienceID {
            return store.experienceDocs.documents.filter { $0.experienceID == selectedExperienceID }
        }
        return store.experienceDocs.documents
    }

    var body: some View {
        let prompt = store.experienceBootstrapPrompt(experienceID: selectedExperienceID, mode: bootstrapMode, options: options)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("实习/正职建库（同级题库 · 脱敏复盘）").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Button("登记实习/正职…") { registeringExperience = true }.buttonStyle(DQButtonStyle())
                }

                if !store.experiences.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            expPill(id: nil, title: "全部实习/正职")
                            ForEach(store.experiences.map { $0.text("id") }, id: \.self) { id in
                                if let exp = store.experiences.first(where: { $0.text("id") == id }) {
                                    let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                                    let prefix = exp.text("prefix")
                                    expPill(id: id, title: "[\(kind)] \(exp.text("name"))\(prefix.isEmpty ? "" : " · \(prefix)")")
                                        .contextMenu {
                                            Button("重新定位工作区目录…") { relocateExperienceWorkspace(id: id, name: exp.text("name")) }
                                            Divider()
                                            Button("移除此经历及关联题/文档", role: .destructive) {
                                                pendingDeleteExperience = (id: id, name: exp.text("name"))
                                            }
                                        }
                                }
                            }
                        }
                    }
                } else {
                    Text("请先点击右上角「登记实习/正职…」。")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("领域与题型配比").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(InterviewProjectDomain.allCases) { domain in
                                let selected = options.domain == domain
                                Button(domain.title) { options.domain = domain }
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(selected ? DQStyle.soft : DQStyle.canvas, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? DQStyle.accent.opacity(0.45) : DQStyle.line))
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    DQSegmented(selection: $options.focusMix, options: InterviewExperienceFocusMix.allCases.map { ($0, $0.title) }, fill: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("执行阶段").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    DQSegmented(selection: $options.stage, options: InterviewBootstrapStage.allCases.map { ($0, $0.title) }, fill: true)
                    if options.stage == .allInOne {
                        DQSegmented(selection: $bootstrapMode, options: InterviewProjectBootstrapMode.allCases.map { ($0, $0.title) }, fill: true)
                    }
                }

                HStack(spacing: 14) {
                    if options.stage != .docs {
                        HStack(spacing: 6) {
                            Text("目标题量").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            Stepper("\(options.questionCount) 题", value: $options.questionCount, in: 5...30)
                                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        }
                    }
                    Toggle("核对简历防穿帮", isOn: $options.alignResume)
                        .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                    if options.stage == .docs || (options.stage == .allInOne && bootstrapMode != .bankOnly) {
                        Toggle("动画 SVG", isOn: $options.includeSVG)
                            .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                    }
                    Spacer()
                }

                TextField("补充考察重点（可选，如：重点挖异步批处理重构与线上 OOM 排障）", text: $options.extraFocus).dqInput()

                HStack(spacing: 10) {
                    Button {
                        store.copyExperienceBootstrapPrompt(experienceID: selectedExperienceID, mode: bootstrapMode, options: options)
                        copied = true
                        onNotice("已复制「实习/正职 · \(options.stage.title)」建库指令。")
                        Task { try? await Task.sleep(for: .seconds(2)); copied = false }
                    } label: {
                        Label(copied ? "已复制「\(options.stage.title)」指令" : "一键复制「\(options.stage.title)」指令",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(prompt == nil)
                    Spacer()
                    Button { showPromptPreview.toggle() } label: {
                        Label(showPromptPreview ? "收起指令原文" : "预览指令原文", systemImage: showPromptPreview ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12))
                    }.buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                }

                if showPromptPreview {
                    InterviewImportCopyBox(value: prompt, label: "实习/正职建库指令", monospaced: true)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 12)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("实习/正职文档").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Toggle("题号转双链", isOn: Binding(
                        get: { store.experienceDocs.linkQuestions },
                        set: { enabled in
                            do {
                                try store.setExperienceDocsLinkQuestions(enabled)
                                onNotice(enabled ? "已开启实习/正职文档题号转双链。" : "已关闭实习/正职文档题号转双链。")
                            } catch { onError(error.localizedDescription) }
                        }
                    )).toggleStyle(.switch).controlSize(.small).font(.system(size: 12)).disabled(store.root == nil)

                    if let targetID = selectedExperienceID ?? (store.experiences.count == 1 ? store.experiences.first?.text("id") : nil) {
                        Menu {
                            Button("关联本地源文件（不复制）") { chooseAndAddDocs(experienceID: targetID, mode: .linked) }
                            Button("复制到资料库本地管理") { chooseAndAddDocs(experienceID: targetID, mode: .copied) }
                        } label: {
                            Label("添加文档", systemImage: "plus")
                        }.menuStyle(.borderlessButton).fixedSize()
                    }
                }
                if filteredDocs.isEmpty {
                    Text("暂无经历文档。")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                } else {
                    ForEach(filteredDocs) { doc in
                        let expName = store.experiences.first(where: { $0.text("id") == doc.experienceID })?.text("name") ?? doc.experienceID
                        HStack(spacing: 8) {
                            Image(systemName: "doc.richtext").font(.system(size: 12)).foregroundStyle(DQStyle.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(doc.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                Text("\(expName) · \(doc.mode.label)").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                do {
                                    try store.removeExperienceDoc(id: doc.id)
                                    onNotice("已移除实习/正职文档「\(doc.title)」。")
                                } catch { onError(error.localizedDescription) }
                            } label: {
                                Image(systemName: "trash").font(.system(size: 11))
                            }.buttonStyle(DQIconButtonStyle())
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).dqCard(radius: 12)
        }
        .sheet(isPresented: $registeringExperience) {
            InterviewExperienceRegistrationSheet(store: store)
        }
        .confirmationDialog(
            "移除实习/正职「\(pendingDeleteExperience?.name ?? "")」？",
            isPresented: Binding(get: { pendingDeleteExperience != nil }, set: { if !$0 { pendingDeleteExperience = nil } }),
            titleVisibility: .visible
        ) {
            Button("确认移除", role: .destructive) {
                guard let target = pendingDeleteExperience else { return }
                do {
                    try store.deleteExperience(id: target.id)
                    if selectedExperienceID == target.id { selectedExperienceID = nil }
                    onNotice("已移除经历「\(target.name)」。")
                } catch { onError(error.localizedDescription) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            if let target = pendingDeleteExperience {
                let qCount = store.questions.filter { $0.isExperience && $0.experience == target.id }.count
                let dCount = store.experienceDocs(for: target.id).count
                Text("将同时删除关联的 \(qCount) 道经历题与 \(dCount) 份文档登记，并清理相关引用。此操作无法撤销。")
            }
        }
    }

    private func expPill(id: String?, title: String) -> some View {
        let selected = selectedExperienceID == id
        return Button(title) { selectedExperienceID = id }
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? DQStyle.accent : DQStyle.ink)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(selected ? DQStyle.soft : DQStyle.canvas, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? DQStyle.accent.opacity(0.45) : DQStyle.line))
            .buttonStyle(.plain)
    }

    private func chooseAndAddDocs(experienceID: String, mode: InterviewProjectDocMode) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "md"), UTType(filenameExtension: "markdown"), .plainText].compactMap { $0 }
        panel.message = "选择实习/正职复盘文档（Markdown）"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        do {
            try store.addExperienceDocs(experienceID: experienceID, urls: panel.urls, mode: mode)
            onNotice("已添加 \(panel.urls.count) 份实习/正职文档。")
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func relocateExperienceWorkspace(id: String, name: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "为「\(name)」重新选择本地工作区素材目录"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            try store.updateExperience(id: id, workspaceRoot: folder.path)
            onNotice("已更新「\(name)」的工作区路径。")
        } catch {
            onError(error.localizedDescription)
        }
    }
}
