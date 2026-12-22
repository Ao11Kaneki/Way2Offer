import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExternalAIReceiptImportSheet: View {
    @ObservedObject var store: InterviewStore
    var onImported: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var companyName = ""
    @State private var role = ""
    @State private var roundTitle = ExternalInterviewRound.firstRound.title
    @State private var providerName = "外部 AI"
    @State private var modelName = ""
    @State private var questionCount = 8
    @State private var topicsSummary = ""
    @State private var resumeTitle = ""
    @State private var selectedJDSelection = ""
    @State private var jobDescription = ""
    @State private var rawReceiptText = ""
    @State private var importedFileName: String? = nil
    @State private var previousSessionID: String? = nil
    @State private var localError: String?

    private static let quickProviders = ["ChatGPT", "Claude", "DeepSeek", "Gemini", "豆包", "外部 AI"]

    private var parsed: ParsedExternalInterviewReceipt {
        FreeAIInterviewReceiptParser.parse(from: rawReceiptText)
    }

    private var canImport: Bool {
        !rawReceiptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "导入外部 AI 面试回执")
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }

            HStack(alignment: .top, spacing: 16) {
                metadataColumn.frame(width: 344).clipped()
                receiptColumn.frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)

            if let localError { FieldError(message: localError) }

            HStack(spacing: 10) {
                Button("取消") { dismiss() }
                    .buttonStyle(DQButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    importReceipt()
                } label: {
                    Label("导入并查看复盘", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canImport)
            }
        }
        .padding(22)
        .frame(width: 900, height: 640)
        .background(DQStyle.canvas)
        .onAppear(perform: preloadDraft)
        .onChange(of: rawReceiptText) { _, newValue in
            applyDetectedMetadata(from: FreeAIInterviewReceiptParser.parse(from: newValue))
        }
    }
}

private extension ExternalAIReceiptImportSheet {
    var metadataColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(title: "外部 AI 来源")
                    HStack(spacing: 6) {
                        TextField("如：ChatGPT / Claude", text: $providerName).dqInput()
                        TextField("模型", text: $modelName).dqInput()
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(Self.quickProviders, id: \.self) { name in
                            Button {
                                providerName = name
                            } label: {
                                Text(name)
                                    .font(.system(size: 11, weight: providerName == name ? .semibold : .regular))
                                    .lineLimit(1)
                                    .foregroundStyle(providerName == name ? DQStyle.accent : DQStyle.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .background(providerName == name ? DQStyle.soft : DQStyle.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(providerName == name ? DQStyle.accent.opacity(0.4) : DQStyle.line))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(12).dqCard(radius: 10)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "目标公司")
                        TextField("如：字节跳动", text: $companyName).dqInput()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "目标岗位")
                        TextField("如：后端工程师", text: $role).dqInput()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(title: "面试风格")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(ExternalInterviewRound.allCases, id: \.title) { round in
                            let selected = roundTitle == round.title
                            Button {
                                roundTitle = round.title
                            } label: {
                                Text(round.title)
                                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                    .lineLimit(1)
                                    .foregroundStyle(selected ? DQStyle.accent : DQStyle.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 6).padding(.vertical, 5)
                                    .background(selected ? DQStyle.soft : DQStyle.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(selected ? DQStyle.accent.opacity(0.4) : DQStyle.line))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack {
                        FieldLabel(title: "题目数量")
                        Spacer()
                        DQNumberInput(value: $questionCount, in: 1...30, suffix: "题")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        FieldLabel(title: "考察模块")
                        TextField("自动识别，如：项目深挖4·八股基础4", text: $topicsSummary).dqInput()
                    }
                }
                .padding(12).dqCard(radius: 10)

                if !store.jobDescriptions.isEmpty || !jobDescription.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(title: "关联岗位 JD")
                        Picker("选择岗位 JD", selection: $selectedJDSelection) {
                            Text("不关联 JD").tag("")
                            ForEach(store.jobDescriptions) { jd in
                                Text(jd.pickerLabel).tag(jd.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onChange(of: selectedJDSelection) { _, newID in
                            if let jd = store.jobDescriptions.first(where: { $0.id == newID }) {
                                jobDescription = jd.content
                                if companyName.isEmpty, !jd.company.isEmpty { companyName = jd.company }
                                if role.isEmpty, !jd.role.isEmpty { role = jd.role }
                            } else {
                                jobDescription = ""
                            }
                        }
                    }
                    .padding(12).dqCard(radius: 10)
                }

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: "关联简历名称")
                    TextField("如：2026主简历", text: $resumeTitle).dqInput()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 10))
        }
    }
}

private extension ExternalAIReceiptImportSheet {
    var receiptColumn: some View {
        let current = parsed
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("外部 AI 复盘报告 / 回执原文").font(.system(size: 13, weight: .semibold))
                Spacer()
                if !rawReceiptText.isEmpty {
                    Button("清空") {
                        rawReceiptText = ""
                        importedFileName = nil
                        localError = nil
                    }.buttonStyle(DQButtonStyle())
                }
                Button {
                    importReceiptFile()
                } label: {
                    Label("导入文件", systemImage: "folder")
                }
                .buttonStyle(DQButtonStyle())
                Button {
                    if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                        rawReceiptText = text
                        importedFileName = nil
                        localError = nil
                    }
                } label: {
                    Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(DQButtonStyle())
            }
            if let fileName = importedFileName {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.fill").font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                    Text("已读取文件：\(fileName)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                }
            }

            TextEditor(text: $rawReceiptText)
                .font(.system(size: 12.5, design: .monospaced))
                .lineSpacing(4)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
                .overlay(alignment: .topLeading) {
                    if rawReceiptText.isEmpty {
                        Text("粘贴或点击右上角「导入文件」读取外部 AI 输出的 JSON 回执（.json）、《模拟面试复盘报告》（.md/.txt）或对话记录…")
                            .font(.system(size: 12)).lineSpacing(5)
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 15).padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }

            parsedPreviewCard(current)
        }
    }

    @ViewBuilder
    func parsedPreviewCard(_ result: ParsedExternalInterviewReceipt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                switch result.format {
                case .structuredJSON:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(DQStyle.success)
                    Text("已识别结构化回执（way2offer-receipt）").font(.system(size: 12, weight: .semibold))
                case .markdownReport:
                    Image(systemName: "doc.text.magnifyingglass").foregroundStyle(DQStyle.accent)
                    Text("已从 Markdown 复盘报告提取摘要").font(.system(size: 12, weight: .semibold))
                case .rawTranscript:
                    Image(systemName: "text.alignleft").foregroundStyle(DQStyle.secondary)
                    Text(rawReceiptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? "等待粘贴或导入回执内容"
                         : "未检测到标准评分回执，将按原文归档到历史复盘")
                        .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                Spacer()
            }
            if let summary = result.summary {
                let passScore = store.config.integer("pass_score", 60)
                let qCount = summary.questions?.count ?? 0
                let fupAnsCount = (summary.questions ?? []).reduce(0) { acc, q in
                    acc + (q.followUpAnswers?.filter { !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count ?? 0)
                }
                let wCount = summary.questions?.filter { ($0.score ?? 100) < passScore }.count ?? 0
                let bits = [
                    summary.overallScore.map { "综合 \($0) 分" },
                    summary.jdMatchScore.map { "JD 匹配 \($0)%" },
                    summary.hireRecommendation,
                    qCount > 0 ? "逐题复盘 \(qCount) 题" : nil,
                    fupAnsCount > 0 ? "追问答案 \(fupAnsCount) 条" : nil,
                    wCount > 0 ? "薄弱 \(wCount) 题（<\(passScore)分）" : nil
                ].compactMap { $0 }
                if !bits.isEmpty {
                    Text(bits.joined(separator: " · "))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                }
                if let overview = summary.summary, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineLimit(2)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 10)
    }

    func preloadDraft() {
        if let draft = store.lastExternalInterviewDraft {
            companyName = draft.companyName
            role = draft.role
            roundTitle = draft.round
            questionCount = draft.questionCount
            topicsSummary = draft.topicsSummary
            resumeTitle = draft.resumeTitle ?? ""
            previousSessionID = draft.previousSessionID
            if let jdID = draft.jobDescriptionID, store.jobDescriptions.contains(where: { $0.id == jdID }) {
                selectedJDSelection = jdID
                jobDescription = draft.jobDescription ?? store.jobDescriptions.first(where: { $0.id == jdID })?.content ?? ""
            } else {
                jobDescription = draft.jobDescription ?? ""
            }
        } else {
            role = store.role
            resumeTitle = store.resumes.first?.title ?? ""
        }
    }

    func applyDetectedMetadata(from result: ParsedExternalInterviewReceipt) {
        if companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let c = result.company {
            companyName = c
        }
        if role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let r = result.role {
            role = r
        }
        if let round = result.roundTitle,
           ExternalInterviewRound.allCases.contains(where: { $0.title == round }) {
            roundTitle = round
        }
        if let count = result.questionCount, count > 0 {
            questionCount = min(max(count, 1), 30)
        }
        if topicsSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let topics = result.topicsSummary {
            topicsSummary = topics
        }
    }

    func importReceiptFile() {
        let panel = NSOpenPanel()
        panel.title = "选择外部 AI 面试回执文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.json, .plainText]
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
                .replacingOccurrences(of: "\u{FEFF}", with: "")
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                localError = "所选文件内容为空。"
                return
            }
            rawReceiptText = content
            importedFileName = url.lastPathComponent
            localError = nil
        } catch {
            localError = "读取文件失败：\(error.localizedDescription)"
        }
    }

    func importReceipt() {
        do {
            localError = nil
            try store.importExternalInterviewReceipt(
                rawText: rawReceiptText,
                companyName: companyName,
                role: role,
                roundTitle: roundTitle,
                questionCount: questionCount,
                topicsSummary: topicsSummary,
                providerName: providerName,
                modelName: modelName,
                resumeTitle: resumeTitle,
                jobDescriptionID: selectedJDSelection.isEmpty ? nil : selectedJDSelection,
                jobDescription: jobDescription,
                previousSessionID: previousSessionID
            )
            onImported?()
            dismiss()
        } catch {
            localError = error.localizedDescription
        }
    }
}
