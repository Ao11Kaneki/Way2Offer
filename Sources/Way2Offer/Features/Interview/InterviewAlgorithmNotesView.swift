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
    @State private var copiedID: String?
    @State private var deletingSolution: InterviewAlgorithmSolution?
    @State private var errorMessage: String?

    private var solutions: [InterviewAlgorithmSolution] { question.solutions }
    private var activeSolution: InterviewAlgorithmSolution? {
        if let selectedID, let found = solutions.first(where: { $0.id == selectedID }) {
            return found
        }
        return solutions.first
    }
    private var canEdit: Bool { store != nil }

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
            selectedID = question.solutions.first?.id
            editingSolution = nil
            isAdding = false
            hideCode = false
            errorMessage = nil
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

    private var methodTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(solutions) { item in
                    let isSelected = activeSolution?.id == item.id
                    Button {
                        selectedID = item.id
                        hideCode = false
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
        }
    }

    private func solutionCard(_ item: InterviewAlgorithmSolution) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            methodTabs
            HStack(spacing: 6) {
                if !item.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.code, forType: .string)
                        copiedID = item.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if copiedID == item.id { copiedID = nil }
                        }
                    } label: {
                        Label(copiedID == item.id ? "已复制" : "复制", systemImage: copiedID == item.id ? "checkmark" : "doc.on.doc")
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
                    Text(InterviewDocuments.styledAnswer(item.note))
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DQStyle.soft.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            }

            if item.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("暂无代码，点击右上角编辑即可粘贴解题代码。")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                    .padding(.vertical, 8)
            } else if hideCode {
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 18))
                        .foregroundStyle(DQStyle.secondary)
                    Text("代码已隐藏，试着默写核心逻辑后点击「显示代码」核对")
                        .font(.system(size: 12))
                        .foregroundStyle(DQStyle.secondary)
                    Button("显示代码") { hideCode = false }
                        .buttonStyle(DQButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(DQStyle.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
            } else {
                HighlightedCodeBlock(code: item.code)
            }
        }
        .padding(10)
        .background(DQStyle.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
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
                Text("思路与复杂度要点（可选）").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                TextEditor(text: noteBinding)
                    .font(.system(size: 12.5))
                    .frame(height: 54)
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
            Text("可以把自己的解题代码放进来方便背诵，支持添加多种解法并自定义方法名（如“双指针”“哈希表”“动态规划”）。")
                .font(.system(size: 12))
                .foregroundStyle(DQStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
        let updated = solutions.filter { $0.id != target.id }
        do {
            try store.saveAlgorithmSolutions(for: question, solutions: updated)
            if selectedID == target.id {
                selectedID = updated.first?.id
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Popover for selecting how many top CodeTop algorithm problems to include in the bank.
struct InterviewCodeTopPickerView: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var customInput: String
    @State private var errorMessage: String?

    private let presets = [50, 100, 150, 200, 300, 500]
    private var maxCount: Int { max(1, store.codetopCatalogCount) }

    init(store: InterviewStore) {
        self.store = store
        _customInput = State(initialValue: "\(store.codetopTopN)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CodeTop 企业常考题").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("共 \(maxCount) 题").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            }

            HStack(spacing: 6) {
                Text("排名版本：\(store.codetopUpdatedAt.isEmpty ? "未知" : store.codetopUpdatedAt)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
                Button("官网 ↗") { NSWorkspace.shared.open(InterviewLibrary.codetopWebsiteURL) }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                Button("GitHub ↗") { NSWorkspace.shared.open(InterviewLibrary.codetopRepoURL) }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                Spacer()
                Button {
                    Task { await store.refreshCodeTopFromGitHub() }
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

            Text("调大时自动补齐；调小时仅移除未写笔记且未收藏的题目，已写代码绝不丢失。")
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(presets.filter { $0 <= maxCount }, id: \.self) { n in
                    let active = store.codetopTopN == n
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
        do {
            try store.setCodeTopTopN(n)
            errorMessage = nil
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
