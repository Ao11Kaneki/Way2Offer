import AppKit
import SwiftUI

struct QuickNoteAgentPromptSheet: View {
    @ObservedObject var noteStore: QuickNoteStore
    @ObservedObject var interview: InterviewStore
    var initialScope: QuickNotePromptScope = .all
    var preselectedNoteIDs: Set<UUID> = []
    var onClose: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    @State private var scopeKind: String = "all"
    @State private var singleNoteID: UUID?
    @State private var selectedNoteIDs: Set<UUID> = []
    @State private var selectedDayKey: String = ""

    @State private var selectedProjectIDs: Set<String> = []
    @State private var selectedExperienceIDs: Set<String> = []
    @State private var selectedKnowledgeTopics: Set<String> = []
    @State private var includeAlgorithm = false
    @State private var includeLibraryPath = true

    @State private var answerStyle: QuickNoteAnswerStyle = .interviewDeepDive
    @State private var numberByNote = true
    @State private var includeFollowUps = true
    @State private var includePitfalls = true
    @State private var suggestBankAdditions = false
    @State private var targetRole = ""
    @State private var extraInstruction = ""
    @State private var copied = false
    @State private var cachedPrompt = ""

    private struct PromptRefreshKey: Equatable {
        let scopeKind: String
        let singleNoteID: UUID?
        let selectedNoteIDs: Set<UUID>
        let selectedDayKey: String
        let selectedProjectIDs: Set<String>
        let selectedExperienceIDs: Set<String>
        let selectedKnowledgeTopics: Set<String>
        let includeAlgorithm: Bool
        let includeLibraryPath: Bool
        let answerStyle: QuickNoteAnswerStyle
        let numberByNote: Bool
        let includeFollowUps: Bool
        let includePitfalls: Bool
        let suggestBankAdditions: Bool
        let targetRole: String
        let extraInstruction: String
        let notesStamp: [Date]
    }

    private var promptRefreshKey: PromptRefreshKey {
        PromptRefreshKey(
            scopeKind: scopeKind,
            singleNoteID: singleNoteID,
            selectedNoteIDs: selectedNoteIDs,
            selectedDayKey: selectedDayKey,
            selectedProjectIDs: selectedProjectIDs,
            selectedExperienceIDs: selectedExperienceIDs,
            selectedKnowledgeTopics: selectedKnowledgeTopics,
            includeAlgorithm: includeAlgorithm,
            includeLibraryPath: includeLibraryPath,
            answerStyle: answerStyle,
            numberByNote: numberByNote,
            includeFollowUps: includeFollowUps,
            includePitfalls: includePitfalls,
            suggestBankAdditions: suggestBankAdditions,
            targetRole: targetRole,
            extraInstruction: extraInstruction,
            notesStamp: noteStore.notes.map(\.updatedAt)
        )
    }

    private var availableKnowledgeTopics: [String] {
        let fromBank = interview.cachedBankGroups
            .filter { $0.section == "八股" }
            .map(\.title)
        return fromBank.isEmpty ? QuickNoteAgentPrompt.defaultKnowledgeTopics : fromBank
    }

    private var targetNotes: [QuickNote] {
        let ordered = noteStore.notes.sorted {
            if $0.dayKey != $1.dayKey { return $0.dayKey > $1.dayKey }
            return $0.updatedAt > $1.updatedAt
        }
        switch scopeKind {
        case "single":
            guard let id = singleNoteID ?? ordered.first?.id,
                  let found = ordered.first(where: { $0.id == id }) else { return [] }
            return [found]
        case "selected":
            return ordered.filter { selectedNoteIDs.contains($0.id) }
        case "day":
            let key = selectedDayKey.isEmpty ? (noteStore.allDayKeys.first ?? QuickNoteStore.dayKey(for: Date())) : selectedDayKey
            return ordered.filter { $0.dayKey == key }
        default:
            return ordered
        }
    }

    private var scopeLabel: String {
        switch scopeKind {
        case "single":
            return "单条便签"
        case "selected":
            return "勾选便签"
        case "day":
            let key = selectedDayKey.isEmpty ? (noteStore.allDayKeys.first ?? QuickNoteStore.dayKey(for: Date())) : selectedDayKey
            return "\(key) 当日便签"
        default:
            return "全部便签"
        }
    }

    private var promptConfig: QuickNoteAgentPromptConfig {
        let root = interview.root
        let projectContexts = interview.projects
            .filter { selectedProjectIDs.contains($0.text("id")) }
            .map { rec -> QuickNoteProjectContext in
                let pid = rec.text("id")
                let docs: [(String, String)] = interview.projectDocs(for: pid).compactMap { doc in
                    guard let root, let url = InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: root) else { return nil }
                    return (doc.title, url.path)
                }
                return QuickNoteProjectContext(
                    id: pid,
                    name: rec.text("name").isEmpty ? pid : rec.text("name"),
                    techStack: rec.strings("tech_stack"),
                    sourceRoot: rec.text("source_root"),
                    docRefs: docs
                )
            }
        let expContexts = interview.experiences
            .filter { selectedExperienceIDs.contains($0.text("id")) }
            .map { rec -> QuickNoteExperienceContext in
                let eid = rec.text("id")
                let kindTitle = (InterviewExperienceKind(rawValue: rec.text("kind")) ?? .internship).title
                let meta = [rec.text("company"), rec.text("team"), rec.text("role"), rec.text("period")]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                let docs: [(String, String)] = interview.experienceDocs(for: eid).compactMap { doc in
                    guard let root, let url = InterviewExperienceDocs.resolvedSourceURL(for: doc, libraryRoot: root) else { return nil }
                    return (doc.title, url.path)
                }
                return QuickNoteExperienceContext(
                    id: eid,
                    kindTitle: kindTitle,
                    name: rec.text("name").isEmpty ? eid : rec.text("name"),
                    meta: meta,
                    techStack: rec.strings("tech_stack"),
                    workspaceRoot: rec.text("workspace_root"),
                    docRefs: docs
                )
            }
        let orderedTopics = availableKnowledgeTopics.filter { selectedKnowledgeTopics.contains($0) }
        return QuickNoteAgentPromptConfig(
            scopeLabel: scopeLabel,
            targetRole: targetRole,
            style: answerStyle,
            projects: projectContexts,
            experiences: expContexts,
            knowledgeTopics: orderedTopics,
            includeAlgorithm: includeAlgorithm,
            libraryRootPath: includeLibraryPath ? root?.path : nil,
            numberByNote: numberByNote,
            includeFollowUps: includeFollowUps,
            includePitfalls: includePitfalls,
            suggestBankAdditions: suggestBankAdditions,
            extraInstruction: extraInstruction
        )
    }

    private func rebuildPrompt() {
        cachedPrompt = QuickNoteAgentPrompt.build(notes: targetNotes, config: promptConfig)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "向外部 Agent 提问")
                Spacer()
                if onClose == nil {
                    Button { close() } label: { Image(systemName: "xmark") }
                        .buttonStyle(DQIconButtonStyle())
                        .keyboardShortcut(.cancelAction)
                        .accessibilityLabel("关闭")
                }
            }

            HStack(alignment: .top, spacing: 16) {
                configColumn.frame(width: 350)
                previewColumn.frame(maxWidth: .infinity)
            }
            .frame(maxHeight: .infinity)

            footerBar
        }
        .padding(22)
        .frame(
            minWidth: 740,
            idealWidth: 860,
            maxWidth: .infinity,
            minHeight: 520,
            idealHeight: 620,
            maxHeight: .infinity
        )
        .background(DQStyle.canvas)
        .onAppear {
            targetRole = interview.role
            selectedNoteIDs = preselectedNoteIDs
            selectedDayKey = noteStore.allDayKeys.first ?? QuickNoteStore.dayKey(for: Date())
            switch initialScope {
            case .single(let id):
                scopeKind = "single"
                singleNoteID = id
            case .selected:
                scopeKind = preselectedNoteIDs.isEmpty ? "all" : "selected"
            case .day(let key):
                scopeKind = "day"
                selectedDayKey = key
            case .all:
                scopeKind = "all"
            }
            rebuildPrompt()
        }
        .onChange(of: promptRefreshKey) { _, _ in
            rebuildPrompt()
        }
    }

    private var configColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                sectionCard(title: "1. 便签范围") {
                    DQSegmented(
                        selection: $scopeKind,
                        options: [
                            ("single", "单个"),
                            ("selected", "已勾选(\(selectedNoteIDs.count))"),
                            ("day", "按日期"),
                            ("all", "全部(\(noteStore.notes.count))")
                        ],
                        fill: true,
                        animateSelection: false
                    )
                    scopeDetailControl
                }

                sectionCard(title: "2. 关联背景") {
                    if !interview.projects.isEmpty {
                        chipGroup(title: "项目", items: interview.projects.map {
                            let id = $0.text("id")
                            return (id, $0.text("name").isEmpty ? id : $0.text("name"))
                        }, selection: $selectedProjectIDs)
                    }
                    if !interview.experiences.isEmpty {
                        chipGroup(title: "实习 / 正职", items: interview.experiences.map {
                            let id = $0.text("id")
                            return (id, $0.text("name").isEmpty ? id : $0.text("name"))
                        }, selection: $selectedExperienceIDs)
                    }
                    chipGroup(
                        title: "八股专题",
                        items: availableKnowledgeTopics.map { ($0, $0) },
                        selection: $selectedKnowledgeTopics
                    )
                    HStack(spacing: 14) {
                        Toggle("结合算法视角", isOn: $includeAlgorithm)
                            .toggleStyle(.checkbox)
                        if interview.root != nil {
                            Toggle("附带本地资料库路径", isOn: $includeLibraryPath)
                                .toggleStyle(.checkbox)
                        }
                    }
                    .font(.system(size: 12))
                }

                sectionCard(title: "3. 回答风格与输出增强") {
                    VStack(spacing: 6) {
                        ForEach(QuickNoteAnswerStyle.allCases) { style in
                            let active = answerStyle == style
                            Button { answerStyle = style } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: active ? "largecircle.fill.circle" : "circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(active ? DQStyle.accent : DQStyle.secondary)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(style.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(DQStyle.ink)
                                        Text(style.hint).font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(active ? DQStyle.soft : DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? DQStyle.accent.opacity(0.45) : DQStyle.line))
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("按便签编号逐条对照作答", isOn: $numberByNote)
                        Toggle("每条补充面试高频追问与切入答法", isOn: $includeFollowUps)
                        Toggle("标出常见误区 / 边界条件并纠偏", isOn: $includePitfalls)
                        Toggle("末尾给出「值得沉淀进题库」的建议", isOn: $suggestBankAdditions)
                    }
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                }

                sectionCard(title: "4. 岗位与补充要求") {
                    HStack(spacing: 8) {
                        Text("目标岗位").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        TextField("如：Java 后端工程师", text: $targetRole)
                            .dqInput()
                            .font(.system(size: 12))
                    }
                    TextField("例如：结合高并发秒杀场景解答", text: $extraInstruction)
                        .dqInput()
                        .font(.system(size: 12))
                }
            }
            .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 8))
        }
    }

    @ViewBuilder
    private var scopeDetailControl: some View {
        let ordered = noteStore.notes.sorted {
            if $0.dayKey != $1.dayKey { return $0.dayKey > $1.dayKey }
            return $0.updatedAt > $1.updatedAt
        }
        switch scopeKind {
        case "single":
            if ordered.isEmpty {
                Text("暂无便签").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            } else {
                Picker("选择便签", selection: Binding(
                    get: { singleNoteID ?? ordered.first?.id ?? UUID() },
                    set: { singleNoteID = $0 }
                )) {
                    ForEach(ordered) { note in
                        Text("[\(note.dayKey)] \(note.displayTitle)").tag(note.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        case "selected":
            if ordered.isEmpty {
                Text("暂无便签").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("可在此微调勾选：").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                        Spacer()
                        Button("全选") { selectedNoteIDs = Set(ordered.map(\.id)) }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                        Button("清空") { selectedNoteIDs.removeAll() }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(ordered) { note in
                                let checked = selectedNoteIDs.contains(note.id)
                                Button {
                                    if checked { selectedNoteIDs.remove(note.id) }
                                    else { selectedNoteIDs.insert(note.id) }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: checked ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 12))
                                            .foregroundStyle(checked ? DQStyle.accent : DQStyle.secondary)
                                        Text(note.dayKey).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(DQStyle.secondary)
                                        Text(note.displayTitle).font(.system(size: 11.5)).foregroundStyle(DQStyle.ink).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 110)
                }
            }
        case "day":
            let days = noteStore.allDayKeys
            if days.isEmpty {
                Text("暂无便签").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            } else {
                Picker("选择日期", selection: $selectedDayKey) {
                    ForEach(days, id: \.self) { day in
                        Text(QuickNoteStore.dayDisplayTitle(for: day)).tag(day)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        default:
            EmptyView()
        }
    }

    private func chipGroup(title: String, items: [(id: String, label: String)], selection: Binding<Set<String>>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
            DQFlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(items, id: \.id) { item in
                    let active = selection.wrappedValue.contains(item.id)
                    Button {
                        if active { selection.wrappedValue.remove(item.id) }
                        else { selection.wrappedValue.insert(item.id) }
                    } label: {
                        Text(item.label)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .lineLimit(1)
                            .foregroundStyle(active ? DQStyle.accent : DQStyle.ink)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(active ? DQStyle.soft : DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? DQStyle.accent.opacity(0.5) : DQStyle.line))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var previewColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("提示词预览").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("含 \(targetNotes.count) 条便签 · \(cachedPrompt.count) 字")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.secondary)
            }
            ScrollView {
                Text(cachedPrompt)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dqCard(radius: 10)
        }
    }

    private var footerBar: some View {
        HStack {
            if targetNotes.isEmpty {
                Text("当前范围暂无便签，请先选择或新建便签。")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.warning)
            }
            Spacer()
            Button("关闭") { close() }
                .buttonStyle(DQButtonStyle())
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(cachedPrompt, forType: .string)
                copied = true
                interview.notice = "已复制 \(targetNotes.count) 条便签的提问提示词"
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copied = false }
            } label: {
                Label(copied ? "已复制提示词" : "一键复制提示词", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(DQButtonStyle(prominent: true))
            .disabled(targetNotes.isEmpty)
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DQStyle.ink)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dqCard(radius: 10)
    }
}
