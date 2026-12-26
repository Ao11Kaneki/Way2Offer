import SwiftUI
import AppKit

/// Interactive multi-solution code notes section for algorithm questions.
/// Supports custom method names, optional intuition/complexity notes, monospaced code blocks,
/// one-click copy, and a hide/reveal toggle for active code recitation.
struct InterviewAlgorithmNotesSection: View {
    let question: InterviewQuestion
    var store: InterviewStore? = nil

    @State private var selectedID: String?
    @State private var editingSolution: InterviewAlgorithmSolution?
    @State private var isAdding = false
    @State private var hideCode = false
    @State private var showACM = false
    @State private var editingACM = false
    @State private var acmDraft = ""
    @State private var generatingACMSolutionID: String?
    @State private var acmGenerationTask: Task<Void, Never>?
    @State private var copiedID: String?
    @State private var deletingSolution: InterviewAlgorithmSolution?
    @State private var confirmingClearACM = false
    @State private var pendingSwitchSolutionID: String?
    @State private var errorMessage: String?

    private var solutions: [InterviewAlgorithmSolution] { question.solutions }
    private var activeSolution: InterviewAlgorithmSolution? {
        if let selectedID, let found = solutions.first(where: { $0.id == selectedID }) {
            return found
        }
        return solutions.first
    }
    private var canEdit: Bool { store != nil }
    private var hasUnsavedACMDraft: Bool {
        editingACM && acmDraft.trimmingCharacters(in: .whitespacesAndNewlines) != (activeSolution?.acmCode.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow
            if let errorMessage {
                FieldError(message: errorMessage)
            }
            if let draft = editingSolution {
                solutionEditor(draft: draft)
            } else if solutions.isEmpty {
                emptyState
            } else if let current = activeSolution {
                solutionCard(current)
            }
        }
        .onChange(of: question.id) { _, _ in
            acmGenerationTask?.cancel()
            acmGenerationTask = nil
            generatingACMSolutionID = nil
            selectedID = question.solutions.first?.id
            editingSolution = nil
            isAdding = false
            hideCode = false
            showACM = false
            editingACM = false
            acmDraft = ""
            confirmingClearACM = false
            pendingSwitchSolutionID = nil
            errorMessage = nil
        }
        .onDisappear {
            acmGenerationTask?.cancel()
            acmGenerationTask = nil
            generatingACMSolutionID = nil
        }
        .confirmationDialog(
            "删除这个解法？",
            isPresented: Binding(get: { deletingSolution != nil }, set: { if !$0 { deletingSolution = nil } }),
            titleVisibility: .visible
        ) {
            if let target = deletingSolution {
                Button("删除解法", role: .destructive) {
                    deleteSolution(target)
                    deletingSolution = nil
                }
            }
        } message: {
            Text("删除后将从本题的解题笔记中移除该解法代码。")
        }
        .confirmationDialog("清除 ACM 模式代码？", isPresented: $confirmingClearACM, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                if let item = activeSolution {
                    let hasSourceCode = !item.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    saveACMCode("", for: item)
                    if !hasSourceCode || InterviewAlgorithmACM.looksLikeACM(item.code) {
                        showACM = false
                    }
                }
            }
        } message: {
            Text("清除后将移除当前解法的 ACM 输入输出代码，如需使用可再次生成或手动填写。")
        }
        .confirmationDialog(
            "放弃未保存的 ACM 代码草稿？",
            isPresented: Binding(get: { pendingSwitchSolutionID != nil }, set: { if !$0 { pendingSwitchSolutionID = nil } }),
            titleVisibility: .visible
        ) {
            Button("放弃并切换", role: .destructive) {
                if let targetID = pendingSwitchSolutionID {
                    pendingSwitchSolutionID = nil
                    applySolutionSwitch(to: targetID)
                }
            }
        } message: {
            Text("当前 ACM 代码编辑尚未保存，切换解法会丢失未保存内容。")
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text("解题笔记")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DQStyle.ink)
            if !solutions.isEmpty {
                Text("\(solutions.count) 种解法")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.accent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(DQStyle.soft, in: Capsule())
            }
            Spacer()
            if canEdit && editingSolution == nil {
                Button {
                    startAdding()
                } label: {
                    Label("添加解法", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(DQButtonStyle())
                .disabled(store?.syncing == true || store?.busy == true)
            }
        }
    }

    private func applySolutionSwitch(to id: String) {
        selectedID = id
        hideCode = false
        showACM = false
        editingACM = false
        acmDraft = ""
        errorMessage = nil
    }

    private var methodTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(solutions) { item in
                    let isSelected = activeSolution?.id == item.id
                    Button {
                        guard !isSelected else { return }
                        if hasUnsavedACMDraft {
                            pendingSwitchSolutionID = item.id
                        } else {
                            applySolutionSwitch(to: item.id)
                        }
                    } label: {
                        Text(item.name)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize()
                            .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.secondary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(
                                Capsule().fill(isSelected ? DQStyle.soft : DQStyle.track)
                            )
                            .overlay(
                                Capsule().strokeBorder(isSelected ? DQStyle.accent.opacity(0.35) : .clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .dqHorizontalMouseScroll()
        }
    }

    private func solutionCard(_ item: InterviewAlgorithmSolution) -> some View {
        let trimmedCode = item.code.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedACM = item.acmCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasACM = !trimmedACM.isEmpty
        let canShowACM = hasACM || (!trimmedCode.isEmpty && !InterviewAlgorithmACM.looksLikeACM(trimmedCode))
        let isGeneratingThis = generatingACMSolutionID == item.id
        let activeCode = showACM ? item.acmCode : item.code
        let hasActiveCode = !(showACM ? trimmedACM : trimmedCode).isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            methodTabs
            HStack(spacing: 6) {
                if canShowACM {
                    Button {
                        errorMessage = nil
                        if showACM {
                            showACM = false
                            editingACM = false
                        } else {
                            showACM = true
                            editingACM = false
                            hideCode = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "terminal")
                                .font(.system(size: 10.5))
                            Text("ACM")
                                .font(.system(size: 11, weight: showACM ? .semibold : .medium))
                            if hasACM && !showACM {
                                Circle()
                                    .fill(DQStyle.accent)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(showACM ? DQStyle.accent : DQStyle.ink)
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
                    .help(showACM ? "切换回核心代码" : (hasACM ? "切换到 ACM 模式代码" : "生成或填写 ACM 模式代码"))
                }

                if hasActiveCode && !editingACM && !isGeneratingThis {
                    Button {
                        hideCode.toggle()
                    } label: {
                        Label(hideCode ? "显示代码" : "隐藏背诵", systemImage: hideCode ? "eye" : "eye.slash")
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
                    .help(hideCode ? "显示代码核对" : "隐藏代码，按方法名和思路自行默写")

                    let copyKey = showACM ? "\(item.id):acm" : item.id
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(activeCode, forType: .string)
                        copiedID = copyKey
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if copiedID == copyKey { copiedID = nil }
                        }
                    } label: {
                        Label(copiedID == copyKey ? "已复制" : "复制", systemImage: copiedID == copyKey ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
                }
                Spacer(minLength: 4)
                if canEdit {
                    Button {
                        isAdding = false
                        showACM = false
                        editingACM = false
                        errorMessage = nil
                        editingSolution = item
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("编辑此解法")
                    .disabled(store?.syncing == true || store?.busy == true)

                    Button {
                        deletingSolution = item
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("删除此解法")
                    .disabled(store?.syncing == true || store?.busy == true)
                }
            }

            if !item.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("思路与复杂度")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                    InterviewMarkdownView(text: item.note, fontSize: 13, libraryRoot: store?.root)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            }

            if showACM {
                acmCodeSection(for: item, hasACM: hasACM, hasSourceCode: !trimmedCode.isEmpty, isGenerating: isGeneratingThis)
            } else if trimmedCode.isEmpty {
                Text("暂无代码")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                    .padding(.vertical, 8)
            } else if hideCode {
                hiddenCodeBox
            } else {
                HighlightedCodeBlock(code: item.code)
            }
        }
        .padding(10)
        .background(DQStyle.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
    }

    private var hiddenCodeBox: some View {
        VStack(spacing: 8) {
            Image(systemName: "eye.slash")
                .font(.system(size: 18))
                .foregroundStyle(DQStyle.secondary)
            Text("代码已隐藏")
                .font(.system(size: 12))
                .foregroundStyle(DQStyle.secondary)
            Button("显示代码") { hideCode = false }
                .buttonStyle(DQButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(DQStyle.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder
    private func acmCodeSection(for item: InterviewAlgorithmSolution, hasACM: Bool, hasSourceCode: Bool, isGenerating: Bool) -> some View {
        if editingACM {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("ACM 模式代码")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(DQStyle.accent)
                    Spacer(minLength: 4)
                    if canEdit && hasSourceCode {
                        Button {
                            generateACM(for: item, saveImmediately: false)
                        } label: {
                            Label(isGenerating ? "生成中…" : "AI 生成", systemImage: "sparkles")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(DQButtonStyle())
                        .disabled(isGenerating || store?.syncing == true || store?.busy == true)
                    }
                    Button("取消") {
                        if isGenerating {
                            acmGenerationTask?.cancel()
                            acmGenerationTask = nil
                            generatingACMSolutionID = nil
                        }
                        editingACM = false
                        errorMessage = nil
                    }
                    .buttonStyle(DQButtonStyle())
                    Button("保存") {
                        saveACMCode(acmDraft, for: item)
                        editingACM = false
                    }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(isGenerating || store?.syncing == true || store?.busy == true)
                }
                InterviewCodeEditor(text: $acmDraft)
                    .frame(minHeight: 200, idealHeight: 260)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            }
        } else if isGenerating {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在生成 ACM 模式代码…")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Button("取消") {
                    acmGenerationTask?.cancel()
                    acmGenerationTask = nil
                    generatingACMSolutionID = nil
                }
                .buttonStyle(DQButtonStyle())
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(DQStyle.track.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
        } else if hasACM {
            if hideCode {
                hiddenCodeBox
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("ACM 输入输出模式")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DQStyle.secondary)
                        Spacer(minLength: 4)
                        if canEdit {
                            Button("编辑") {
                                acmDraft = item.acmCode
                                editingACM = true
                                errorMessage = nil
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                            .disabled(store?.syncing == true || store?.busy == true)
                            if hasSourceCode {
                                Button {
                                    generateACM(for: item, saveImmediately: true)
                                } label: {
                                    Label("重新生成", systemImage: "sparkles")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(DQStyle.accent)
                                .disabled(store?.syncing == true || store?.busy == true)
                            }
                            Button("清除") {
                                confirmingClearACM = true
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                            .disabled(store?.syncing == true || store?.busy == true)
                        }
                    }
                    .textSelection(.disabled)
                    .padding(.horizontal, 2)
                    HighlightedCodeBlock(code: item.acmCode)
                }
            }
        } else {
            HStack(spacing: 8) {
                if canEdit {
                    if hasSourceCode {
                        Button {
                            generateACM(for: item, saveImmediately: true)
                        } label: {
                            Label("AI 生成 ACM 代码", systemImage: "sparkles")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .disabled(store?.syncing == true || store?.busy == true)
                    }
                    Button {
                        acmDraft = ""
                        editingACM = true
                        errorMessage = nil
                    } label: {
                        Label("手动填写", systemImage: "pencil")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(DQButtonStyle())
                    .disabled(store?.syncing == true || store?.busy == true)
                } else {
                    Text("暂无 ACM 代码")
                        .font(.system(size: 12))
                        .foregroundStyle(DQStyle.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DQStyle.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private func solutionEditor(draft: InterviewAlgorithmSolution) -> some View {
        let nameBinding = Binding(
            get: { editingSolution?.name ?? "" },
            set: { editingSolution?.name = $0 }
        )
        let noteBinding = Binding(
            get: { editingSolution?.note ?? "" },
            set: { editingSolution?.note = $0 }
        )
        let codeBinding = Binding(
            get: { editingSolution?.code ?? "" },
            set: { editingSolution?.code = $0 }
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(isAdding ? "新增解题方法" : "编辑解题方法")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DQStyle.accent)
                Spacer(minLength: 4)
                Button("取消") {
                    editingSolution = nil
                    isAdding = false
                    errorMessage = nil
                }
                .buttonStyle(DQButtonStyle())
                .fixedSize()
                Button("保存解法") {
                    saveDraft()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .fixedSize()
                .disabled(store?.syncing == true || store?.busy == true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("方法").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                TextField("例如：滑动窗口 + 哈希表、迭代双指针、空间优化 DP", text: nameBinding)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("思路与复杂度").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                MarkdownImageTextEditor(text: noteBinding, libraryRoot: store?.root, fontSize: 12.5)
                    .frame(height: 68)
                    .padding(4)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("解题代码").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                InterviewCodeEditor(text: codeBinding)
                    .frame(minHeight: 200, idealHeight: 260)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            }
        }
        .padding(12)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.accent.opacity(0.35)))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("还没有解题笔记")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DQStyle.ink)
            if canEdit {
                Button {
                    startAdding()
                } label: {
                    Label("添加第一个解法", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(store?.syncing == true || store?.busy == true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DQStyle.track.opacity(0.45), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(DQStyle.line))
    }

    private func startAdding() {
        isAdding = true
        errorMessage = nil
        let defaultName = solutions.isEmpty ? "解法一" : "解法 \(solutions.count + 1)"
        editingSolution = InterviewAlgorithmSolution(name: defaultName, note: "", code: "")
    }

    private func saveDraft() {
        guard let store, let draft = editingSolution else { return }
        let trimmedName = draft.name.importTrimmed
        guard !trimmedName.isEmpty else {
            errorMessage = "请填写方法名称。"
            return
        }
        var updated = solutions
        var clean = draft
        clean.name = trimmedName
        if let idx = updated.firstIndex(where: { $0.id == clean.id }) {
            updated[idx] = clean
        } else {
            updated.append(clean)
        }
        do {
            try store.saveAlgorithmSolutions(for: question, solutions: updated)
            selectedID = clean.id
            editingSolution = nil
            isAdding = false
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteSolution(_ target: InterviewAlgorithmSolution) {
        guard let store else { return }
        if generatingACMSolutionID == target.id {
            acmGenerationTask?.cancel()
            acmGenerationTask = nil
            generatingACMSolutionID = nil
        }
        let updated = solutions.filter { $0.id != target.id }
        do {
            try store.saveAlgorithmSolutions(for: question, solutions: updated)
            if selectedID == target.id {
                selectedID = updated.first?.id
                showACM = false
                editingACM = false
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveACMCode(_ acmCode: String, for target: InterviewAlgorithmSolution) {
        guard let store else { return }
        let freshQuestion = store.questions.first(where: { $0.id == question.id }) ?? question
        var updated = freshQuestion.solutions
        guard let idx = updated.firstIndex(where: { $0.id == target.id }) else { return }
        updated[idx].acmCode = acmCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : acmCode
        do {
            try store.saveAlgorithmSolutions(for: freshQuestion, solutions: updated)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func generateACM(for target: InterviewAlgorithmSolution, saveImmediately: Bool) {
        guard let store else { return }
        acmGenerationTask?.cancel()
        errorMessage = nil
        let client: InterviewAIClient
        do {
            client = try store.aiClient()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let targetQuestion = question
        let descHTML = store.algorithmDescriptions[targetQuestion.leetcodeSlug]
        generatingACMSolutionID = target.id
        hideCode = false
        acmGenerationTask = Task {
            do {
                let generated = try await InterviewAlgorithmACM.generateACMCode(
                    question: targetQuestion,
                    solution: target,
                    descriptionHTML: descHTML,
                    client: client
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    generatingACMSolutionID = nil
                    acmGenerationTask = nil
                    if saveImmediately {
                        saveACMCode(generated, for: target)
                    } else if editingACM && activeSolution?.id == target.id {
                        acmDraft = generated
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    if generatingACMSolutionID == target.id {
                        generatingACMSolutionID = nil
                        acmGenerationTask = nil
                    }
                }
            } catch {
                await MainActor.run {
                    if generatingACMSolutionID == target.id {
                        generatingACMSolutionID = nil
                        acmGenerationTask = nil
                        errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }
}

/// Popover for selecting how many top CodeTop algorithm problems to include in the bank.
struct InterviewCodeTopPickerView: View {
    @ObservedObject var store: InterviewStore
    let company: InterviewLibrary.CodeTopCompany?
    @Environment(\.dismiss) private var dismiss
    @State private var customInput: String
    @State private var errorMessage: String?

    private let presets = [50, 100, 150, 200, 300, 500]
    private var activeTopN: Int { company == nil ? store.codetopTopN : store.codetopCompanyTopN }
    private var maxCount: Int {
        let count = company == nil ? store.codetopCatalogCount : store.activeCodeTopCatalogCount
        if count > 0 { return count }
        return company == nil ? 1 : 500
    }
    private var updatedAtText: String {
        let value = company == nil ? store.codetopUpdatedAt : store.activeCodeTopUpdatedAt
        return value.isEmpty ? "未知" : value
    }
    private var visiblePresets: [Int] {
        let filtered = presets.filter { $0 <= maxCount }
        return filtered.isEmpty ? [maxCount] : filtered
    }

    init(store: InterviewStore, company: InterviewLibrary.CodeTopCompany? = nil) {
        self.store = store
        self.company = company
        let initial = company == nil ? store.codetopTopN : store.codetopCompanyTopN
        let rawCount = company == nil ? store.codetopCatalogCount : store.activeCodeTopCatalogCount
        let upper = rawCount > 0 ? rawCount : (company == nil ? 1 : 500)
        _customInput = State(initialValue: "\(initial > 0 ? initial : min(100, upper))")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(company.map { "\($0.name) · CodeTop" } ?? "CodeTop 企业常考题")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                if company != nil && store.activeCodeTopCachedCount > 0 && store.activeCodeTopCachedCount < maxCount {
                    Text("已拉 \(store.activeCodeTopCachedCount) / \(maxCount) 题")
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                } else {
                    Text("共 \(maxCount) 题").font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                }
            }

            HStack(spacing: 6) {
                Text("排名版本：\(updatedAtText)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
                Button("官网 ↗") { NSWorkspace.shared.open(InterviewLibrary.codetopWebsiteURL) }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                if company == nil {
                    Button("GitHub ↗") { NSWorkspace.shared.open(InterviewLibrary.codetopRepoURL) }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                }
                Spacer()
                Button {
                    Task { await store.refreshCodeTop(company: company) }
                } label: {
                    if store.updatingCodeTop {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label("更新排名", systemImage: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(DQButtonStyle())
                .disabled(store.updatingCodeTop || store.syncing || store.busy)
                .help("直接从 CodeTop 官网（codetop.cc）拉取最新排名并同步")
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(DQStyle.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))

            if company != nil && store.codetopCompanyTopN > 0 {
                HStack {
                    Spacer()
                    Button("全部已入库") {
                        store.clearCodeTopCompanyTopNCap()
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.accent)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(visiblePresets, id: \.self) { n in
                    let active = activeTopN == n
                    Button {
                        customInput = "\(n)"
                        apply(n)
                    } label: {
                        Text("前 \(n) 名")
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .foregroundStyle(active ? DQStyle.accent : DQStyle.ink)
                            .background(active ? DQStyle.soft : DQStyle.track, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(active ? DQStyle.accent.opacity(0.4) : .clear))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.updatingCodeTop || store.syncing || store.busy)
                }
            }

            HStack(spacing: 8) {
                Text("自定义前").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                TextField("1-\(maxCount)", text: $customInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)
                    .monospacedDigit()
                Text("名").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Button("应用") {
                    guard let value = Int(customInput.trimmingCharacters(in: .whitespacesAndNewlines)),
                          (0...maxCount).contains(value) else {
                        errorMessage = "请输入 0 到 \(maxCount) 之间的整数。"
                        return
                    }
                    apply(value)
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(store.updatingCodeTop || store.syncing || store.busy)
            }

            if let errorMessage {
                FieldError(message: errorMessage)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func apply(_ n: Int) {
        if let company {
            Task {
                do {
                    try await store.setCodeTopCompanyTopN(n, for: company)
                    errorMessage = nil
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } else {
            do {
                try store.setCodeTopTopN(n)
                errorMessage = nil
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
