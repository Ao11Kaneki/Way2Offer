import AppKit
import SwiftUI

struct InterviewImportActions: View {
    let store: InterviewStore
    let openImport: () -> Void

    var body: some View {
        Button(action: openImport) {
            Label("导入面经", systemImage: "square.and.arrow.down")
        }
        .buttonStyle(DQButtonStyle())
        .fixedSize()
    }
}

private enum ExternalImportScenario: String, CaseIterable, Identifiable {
    case interviews
    case existingBank
    case refactorDoc

    var id: Self { self }
    var title: String {
        switch self {
        case .interviews: "导入面经"
        case .existingBank: "批量导入存量题库"
        case .refactorDoc: "改造已有学习文档"
        }
    }
}

struct InterviewImportGuide: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var scenario: ExternalImportScenario = .interviews
    @State private var selectedProjectID: String = ""
    @State private var selectedExperienceID: String = ""
    @State private var personalInterview = false
    @State private var previewBeforeCommit = true
    @State private var preserveAnswers = true
    @State private var linkProjects = true
    @State private var batchSize = 20
    @State private var refactorIncludeSVG = false
    @State private var refactorSyncMissing = true

    private var chosenProjectID: String? {
        selectedProjectID.isEmpty ? nil : selectedProjectID
    }
    private var chosenExperienceID: String? {
        selectedExperienceID.isEmpty ? nil : selectedExperienceID
    }

    private var interviewPrompt: String? {
        guard var base = store.externalImportPrompt else { return nil }
        var extras: [String] = []
        if personalInterview {
            extras.append("本次面经请作为「个人真实面经」归档：请在导入包 source 补齐 is_personal: true、company、role、round、interview_date 等字段，并在预览与正式写入命令后追加 --personal。")
        }
        if let projectID = chosenProjectID,
           let p = store.projects.first(where: { $0.text("id") == projectID }) {
            extras.append("这是已登记项目「\(p.text("name"))」（id: \(projectID)，前缀: \(p.text("prefix"))）的真实面经，预览与正式入库请使用 --project-interview \(projectID)，并按项目源码核验相关项目题。")
        }
        if let expID = chosenExperienceID,
           let e = store.experiences.first(where: { $0.text("id") == expID }) {
            let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
            extras.append("这是已登记\(kind)「\(e.text("name"))」（id: \(expID)，前缀: \(e.text("prefix"))）的真实面经，预览与正式入库请使用 --experience-interview \(expID)，新题 section 写 \"实习/正职\" 并填 experience_id，按工作区素材与脱敏要求核验。")
        }
        if previewBeforeCommit {
            extras.append("请先给我看拆分与匹配预览（复用哪些旧题、拟新增哪些题、哪些跳过不建卡），等我批准后再正式入库。")
        }
        if linkProjects && (!store.projects.isEmpty || !store.experiences.isEmpty) {
            extras.append("本次导入产生的八股题，若命中已登记项目或实习/正职的真实落点，请在答案末尾按 AGENT.md 追加「**项目实战联动（<名称>）**」或「**实习/正职实战联动（<名称>）**」（未命中不硬凑，不改变原分类）。")
        }
        if !extras.isEmpty, let range = base.range(of: "以下是本次面经：") {
            base.insert(contentsOf: extras.joined(separator: "\n") + "\n\n", at: range.lowerBound)
        }
        return base
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("导入面经与资料").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            DQSegmented(selection: $scenario, options: ExternalImportScenario.allCases.map { ($0, $0.title) }, fill: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    step("1. 在资料库目录建立外部 Agent 工作区",
                         "用 Claude Code / Cursor / Codex / Antigravity 等工具打开下方资料库目录作为工作区；库内已内置 .agents/skills/way2offer-import Skill 与 AGENT.md 规范。")
                    InterviewImportCopyBox(value: store.root?.path, label: "资料库路径", monospaced: true)

                    switch scenario {
                    case .interviews:
                        interviewsContent
                    case .existingBank:
                        existingBankContent
                    case .refactorDoc:
                        refactorDocContent
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            HStack {
                Button("打开资料库") { store.revealRoot() }.disabled(store.root == nil)
                Button("刷新题库") { store.perform { try store.reload() } }.disabled(store.root == nil)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.buttonStyle(DQButtonStyle())
        }
        .padding(22)
        .frame(width: 680, height: 660)
    }

    @ViewBuilder
    private var interviewsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.experiences.isEmpty {
                HStack {
                    Text("涉及实习/正职（可选）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Picker("涉及实习/正职", selection: $selectedExperienceID) {
                        Text("不限定 / 自动识别").tag("")
                        ForEach(store.experiences.indices, id: \.self) { idx in
                            let e = store.experiences[idx]
                            let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                            Text("[\(kind)] \(e.text("name"))（\(e.text("prefix"))）").tag(e.text("id"))
                        }
                    }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 260)
                }
            }
            if !store.projects.isEmpty {
                HStack {
                    Text("涉及项目（可选）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Picker("涉及项目", selection: $selectedProjectID) {
                        Text("仅普通面经 / 自动识别").tag("")
                        ForEach(store.projects.indices, id: \.self) { idx in
                            let p = store.projects[idx]
                            Text("\(p.text("name"))（\(p.text("prefix"))）").tag(p.text("id"))
                        }
                    }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 260)
                }
            }
            HStack(spacing: 16) {
                Toggle("先给我看匹配预览，批准后再入库", isOn: $previewBeforeCommit)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                Toggle("作为「个人真实面经」导入", isOn: $personalInterview)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                Spacer()
            }
            if !store.projects.isEmpty || !store.experiences.isEmpty {
                Toggle("八股答案自动联动已登记项目与实习/正职实战", isOn: $linkProjects)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
            }
        }
        .padding(12).dqCard(radius: 10)

        step("2. 复制导入指令并附上面经",
             "粘贴下方指令发给外部 Agent，再附上脱敏文字、截图或文件；Agent 会自动加载 way2offer-import Skill 完成拆分、检索去重、源码核验与入库。")
        InterviewImportCopyBox(value: interviewPrompt, label: "面经导入指令")
        noticeBox(title: "Skill 规范保障", bullets: [
            "自动读取库内 .agents/skills/way2offer-import/SKILL.md、AGENT.md 与资料格式.md，不自行编造规则。",
            "先关键词 + 语义匹配复用旧题，再判断独立考点是否值得新建并自动分配新题号；无关寒暄题自动跳过。",
            "涉及项目题时会自动核验已登记项目的真实源码；导入完成后点下方「刷新题库」即可查看。"
        ])
    }

    @ViewBuilder
    private var existingBankContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.projects.isEmpty {
                HStack {
                    Text("涉及项目（可选）").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Picker("项目", selection: $selectedProjectID) {
                        Text("自动识别 / 仅八股题").tag("")
                        ForEach(store.projects.indices, id: \.self) { idx in
                            let p = store.projects[idx]
                            Text("\(p.text("name"))（\(p.text("prefix"))）").tag(p.text("id"))
                        }
                    }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 240)
                }
            }
            HStack(spacing: 16) {
                Toggle("尽量保留原笔记正确内容", isOn: $preserveAnswers)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                Toggle("八股联动已登记项目实战", isOn: $linkProjects)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                Spacer()
                HStack(spacing: 6) {
                    Text("单批上限").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Stepper("\(batchSize) 题", value: $batchSize, in: 10...40, step: 5)
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                }
            }
        }
        .padding(12).dqCard(radius: 10)

        step("2. 复制指令并附上你的存量八股/项目题文件或目录",
             "支持 Markdown、Notion/Obsidian/飞书导出笔记、TXT、JSON 或整个题库文件夹，把路径或内容贴在指令后即可。")
        InterviewImportCopyBox(
            value: store.externalBulkBankImportPrompt(
                projectID: chosenProjectID,
                preserveExistingAnswers: preserveAnswers,
                batchSize: batchSize,
                linkProjects: linkProjects
            ),
            label: "存量题库导入指令"
        )
        noticeBox(title: "已内置的防错边界", bullets: [
            "大题库自动按每批 \(batchSize) 题分批写入并逐批 validate，防止单次输出截断或 JSON 损坏。",
            "存量整理题的 seen_in 强制留空，绝不伪造面经次数；自动与现有题库语义去重并保留你的背诵题库配置。",
            "未登记的项目题会先向你确认项目名与前缀，避免产生孤儿题号；非题目杂项会自动过滤并汇报。"
        ])
    }

    @ViewBuilder
    private var refactorDocContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.projects.isEmpty {
                HStack {
                    Text("目标项目").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Picker("目标项目", selection: $selectedProjectID) {
                        Text("由 Agent 确认或新建").tag("")
                        ForEach(store.projects.indices, id: \.self) { idx in
                            let p = store.projects[idx]
                            Text("\(p.text("name"))（\(p.text("prefix"))）").tag(p.text("id"))
                        }
                    }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 240)
                }
            }
            HStack(spacing: 16) {
                Toggle("缺失考点一并补入题库", isOn: $refactorSyncMissing)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                Toggle("补充手写动画 SVG", isOn: $refactorIncludeSVG)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                Spacer()
            }
        }
        .padding(12).dqCard(radius: 10)

        step("2. 复制指令并附上你已有的项目学习文档",
             "粘贴原 Markdown/Wiki 文件路径或正文，Agent 会按 Way2Offer 全景文档结构重组并登记到项目文档清单。")
        InterviewImportCopyBox(
            value: store.externalDocRefactorPrompt(
                projectID: chosenProjectID,
                includeSVG: refactorIncludeSVG,
                syncMissingQuestions: refactorSyncMissing
            ),
            label: "学习文档改造指令"
        )
        noticeBox(title: "已内置的防错边界", bullets: [
            "只读你的原文件，默认在资料库「项目文档/」生成新副本，绝不覆盖原仓库笔记。",
            "正文标题禁用反引号、自动生成 Obsidian 页内目录锚点，并将原文档引用的本地图片迁移至同级 assets/ 防止同步断图。",
            "自动读取已有项目题号嵌入「📌 面试呼应」块；如登记了源码目录，会顺带核验并标出原文档中过时的实现描述。"
        ])
    }

    private func noticeBox(title: String, bullets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DQStyle.accent)
            ForEach(bullets, id: \.self) { line in
                Text("• \(line)").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
    }

    private func step(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 13.5, weight: .semibold))
            Text(detail).font(.system(size: 12.5)).foregroundStyle(DQStyle.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct InterviewImportCopyBox: View {
    let value: String?
    let label: String
    var monospaced = false
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(value ?? "资料库暂不可用")
                .font(.system(size: 12, design: monospaced ? .monospaced : .default))
                .foregroundStyle(DQStyle.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(DQStyle.hover, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DQStyle.line).allowsHitTesting(false))
            Button {
                guard let value else { return }
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(value, forType: .string)
            } label: {
                Image(systemName: copied ? "checkmark" : "document.on.document")
                    .font(.system(size: 12))
                    .frame(width: 14, height: 20)
            }
            .buttonStyle(DQIconButtonStyle(active: copied))
            .accessibilityLabel(copied ? "已复制\(label)" : "复制\(label)")
            .help(copied ? "已复制\(label)" : "复制\(label)")
            .disabled(value == nil)
        }
        .onChange(of: value) { _, _ in copied = false }
    }
}
