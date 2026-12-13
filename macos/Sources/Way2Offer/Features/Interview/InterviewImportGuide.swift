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

private enum InterviewImportSourceKind: String, CaseIterable, Identifiable {
    case others
    case personal

    var id: Self { self }
    var title: String {
        switch self {
        case .others: "他人面经（通用八股）"
        case .personal: "我的真实面经"
        }
    }
}

struct InterviewImportGuide: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var scenario: ExternalImportScenario = .interviews
    @State private var interviewSourceKind: InterviewImportSourceKind = .others
    @State private var interviewProjectIDs: Set<String> = []
    @State private var interviewExperienceIDs: Set<String> = []
    @State private var previewBeforeCommit = true
    @State private var interviewLinkProjects = true

    @State private var bulkProjectIDs: Set<String> = []
    @State private var bulkExperienceIDs: Set<String> = []
    @State private var preserveAnswers = true
    @State private var bulkLinkProjects = true
    @State private var batchSize = 20

    @State private var refactorProjectID: String = ""
    @State private var refactorIncludeSVG = false
    @State private var refactorSyncMissing = true
    @State private var templatesOutdated = false

    private var hasEntities: Bool { !store.projects.isEmpty || !store.experiences.isEmpty }
    private var orderedInterviewProjectIDs: [String] {
        store.projects.map { $0.text("id") }.filter { interviewProjectIDs.contains($0) }
    }
    private var orderedInterviewExperienceIDs: [String] {
        store.experiences.map { $0.text("id") }.filter { interviewExperienceIDs.contains($0) }
    }
    private var orderedBulkProjectIDs: [String] {
        store.projects.map { $0.text("id") }.filter { bulkProjectIDs.contains($0) }
    }
    private var orderedBulkExperienceIDs: [String] {
        store.experiences.map { $0.text("id") }.filter { bulkExperienceIDs.contains($0) }
    }
    private var chosenRefactorProjectID: String? {
        refactorProjectID.isEmpty ? nil : refactorProjectID
    }

    private var interviewPrompt: String? {
        store.externalInterviewImportPrompt(
            isPersonal: interviewSourceKind == .personal,
            projectIDs: orderedInterviewProjectIDs,
            experienceIDs: orderedInterviewExperienceIDs,
            previewBeforeCommit: previewBeforeCommit,
            linkProjects: hasEntities && interviewLinkProjects
        )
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
                    if templatesOutdated {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .font(.system(size: 13)).foregroundStyle(DQStyle.warning)
                            Text("资料库内的导入脚本或 Skill 有新版本（已支持单场多项目/多经历导入），建议先同步再发给 Agent。")
                                .font(.system(size: 11.5)).foregroundStyle(DQStyle.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button("更新规则模板") {
                                store.perform { try store.refreshAgentTemplates() }
                                templatesOutdated = store.hasOutdatedImportTemplates
                            }
                            .buttonStyle(DQButtonStyle(prominent: true))
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(DQStyle.warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.warning.opacity(0.4)))
                    }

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
        .frame(width: 680, height: 680)
        .onAppear { templatesOutdated = store.hasOutdatedImportTemplates }
    }

    @ViewBuilder
    private var interviewsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                DQSegmented(
                    selection: $interviewSourceKind.animation(DQStyle.spring),
                    options: InterviewImportSourceKind.allCases.map { ($0, $0.title) },
                    fill: true
                )
                Text(interviewSourceKind == .personal
                     ? "归档至「个人面经」，可关联已登记项目与经历。"
                     : "仅提炼通用八股与算法考点，不改动个人项目题。")
                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }

            if interviewSourceKind == .personal {
                if !store.projects.isEmpty {
                    multiSelectSection(
                        title: "本场涉及项目（可多选）",
                        emptyHint: "未选 = 本场不涉及项目题",
                        items: store.projects.map { (id: $0.text("id"), label: "\($0.text("name"))（\($0.text("prefix"))）") },
                        selection: $interviewProjectIDs
                    )
                }
                if !store.experiences.isEmpty {
                    multiSelectSection(
                        title: "本场涉及实习/正职（可多选）",
                        emptyHint: "未选 = 本场不涉及实习/正职题",
                        items: store.experiences.map { e in
                            let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                            return (id: e.text("id"), label: "[\(kind)] \(e.text("name"))（\(e.text("prefix"))）")
                        },
                        selection: $interviewExperienceIDs
                    )
                }
            }

            Divider()
            HStack(spacing: 18) {
                Toggle("先给我看匹配预览，批准后再入库", isOn: $previewBeforeCommit)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                if hasEntities {
                    Toggle("八股答案自动联动项目与实习/正职实战", isOn: $interviewLinkProjects)
                        .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                }
                Spacer()
            }
        }
        .padding(12).dqCard(radius: 10)

        step("2. 复制导入指令并附上面经",
             "粘贴下方指令发给外部 Agent，再附上脱敏文字、截图或文件；Agent 会自动加载 way2offer-import Skill 完成拆分、检索去重、源码核验与入库。")
        InterviewImportCopyBox(value: interviewPrompt, label: "面经导入指令")
        noticeBox(title: "Skill 规范保障", bullets: [
            "自动读取库内 .agents/skills/way2offer-import/SKILL.md、AGENT.md 与资料格式.md，不自行编造规则。",
            "先关键词 + 语义匹配复用旧题，再判断独立考点是否值得新建并自动分配新题号；无关寒暄题自动跳过。",
            "单场面经支持同时勾选多个项目与实习/正职，入库时分别核验对应源码目录并写入个人面经记录。"
        ])
    }

    @ViewBuilder
    private var existingBankContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.projects.isEmpty {
                multiSelectSection(
                    title: "涉及项目（可多选，留空则自动识别）",
                    emptyHint: "未选 = 自动识别或仅八股",
                    items: store.projects.map { (id: $0.text("id"), label: "\($0.text("name"))（\($0.text("prefix"))）") },
                    selection: $bulkProjectIDs
                )
            }
            if !store.experiences.isEmpty {
                multiSelectSection(
                    title: "涉及实习/正职（可多选，留空则自动识别）",
                    emptyHint: "未选 = 自动识别",
                    items: store.experiences.map { e in
                        let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                        return (id: e.text("id"), label: "[\(kind)] \(e.text("name"))（\(e.text("prefix"))）")
                    },
                    selection: $bulkExperienceIDs
                )
            }
            if hasEntities { Divider() }
            HStack(spacing: 16) {
                Toggle("尽量保留原笔记正确内容", isOn: $preserveAnswers)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                if hasEntities {
                    Toggle("八股联动已登记实战", isOn: $bulkLinkProjects)
                        .toggleStyle(.switch).controlSize(.small).font(.system(size: 12))
                }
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
                projectIDs: orderedBulkProjectIDs,
                experienceIDs: orderedBulkExperienceIDs,
                preserveExistingAnswers: preserveAnswers,
                batchSize: batchSize,
                linkProjects: hasEntities && bulkLinkProjects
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
                    Picker("目标项目", selection: $refactorProjectID) {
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
                projectID: chosenRefactorProjectID,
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

    private func multiSelectSection(
        title: String,
        emptyHint: String,
        items: [(id: String, label: String)],
        selection: Binding<Set<String>>
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(DQStyle.secondary)
                Spacer()
                if selection.wrappedValue.isEmpty {
                    Text(emptyHint).font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary.opacity(0.8))
                } else {
                    Text("已选 \(selection.wrappedValue.count) 项")
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(DQStyle.accent)
                    Button("清空") { selection.wrappedValue.removeAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                }
            }
            DQFlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(items, id: \.id) { item in
                    let isSelected = selection.wrappedValue.contains(item.id)
                    Button {
                        if isSelected { selection.wrappedValue.remove(item.id) }
                        else { selection.wrappedValue.insert(item.id) }
                    } label: {
                        HStack(spacing: 4) {
                            if isSelected {
                                Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold))
                            }
                            Text(item.label).lineLimit(1)
                        }
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.ink.opacity(0.85))
                        .padding(.horizontal, 9).padding(.vertical, 4.5)
                        .background(isSelected ? DQStyle.accent.opacity(0.14) : DQStyle.canvas, in: Capsule())
                        .overlay(Capsule().stroke(isSelected ? DQStyle.accent.opacity(0.55) : DQStyle.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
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
