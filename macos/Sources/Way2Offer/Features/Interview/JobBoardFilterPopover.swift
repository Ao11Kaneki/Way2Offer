import SwiftUI

/// Reusable single-column filter editor used by both column header popovers and the toolbar filter builder.
struct JobBoardColumnFilterEditor: View {
    let board: JobBoardSchema
    let sheetRows: [JobApplicationRecord]
    let columnOptions: [(key: String, title: String)]? // nil = column locked
    let initialColumn: String
    let existingFilter: JobBoardFilter?
    let onApply: (JobBoardFilter) -> Void
    let onClear: (() -> Void)?

    @State private var selectedColumn: String
    @State private var selectedOp: JobBoardFilterOp
    @State private var selectedValues: [String]
    @State private var textValue: String
    @State private var choiceSearch = ""

    init(
        board: JobBoardSchema,
        sheetRows: [JobApplicationRecord],
        columnOptions: [(key: String, title: String)]? = nil,
        initialColumn: String,
        existingFilter: JobBoardFilter? = nil,
        onApply: @escaping (JobBoardFilter) -> Void,
        onClear: (() -> Void)? = nil
    ) {
        self.board = board
        self.sheetRows = sheetRows
        self.columnOptions = columnOptions
        self.initialColumn = initialColumn
        self.existingFilter = existingFilter
        self.onApply = onApply
        self.onClear = onClear
        let col = existingFilter?.column ?? initialColumn
        _selectedColumn = State(initialValue: col)
        _selectedOp = State(initialValue: existingFilter?.filterOp ?? board.defaultFilterOp(for: col))
        _selectedValues = State(initialValue: existingFilter?.values ?? [])
        _textValue = State(initialValue: existingFilter?.value ?? "")
    }

    private var meta: JobBoardSchema.FilterColumnMeta { board.filterColumnMeta(for: selectedColumn) }
    private var supportedOps: [JobBoardFilterOp] { board.supportedFilterOps(for: selectedColumn) }
    private var choices: [JobBoardFilterChoice] {
        let all = board.filterChoices(for: selectedColumn, in: sheetRows)
        let q = choiceSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.label.localizedCaseInsensitiveContains(q) }
    }

    private var canApply: Bool {
        switch selectedOp {
        case .isEmpty, .isNotEmpty: true
        case .in, .notIn: !selectedValues.isEmpty
        case .contains, .notContains, .equals, .gte, .lte:
            !textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var inputPlaceholder: String {
        if meta.isDate { return "如 12-24 或 2026-12-24" }
        if meta.isNumber { return "输入数字…" }
        return "输入筛选关键字…"
    }

    private func submit() {
        let draft = JobBoardFilter(
            id: existingFilter?.id ?? "flt-\(UUID().uuidString.prefix(8).lowercased())",
            column: selectedColumn,
            op: selectedOp.rawValue,
            values: selectedOp.usesMultiValues ? selectedValues : nil,
            value: selectedOp.usesTextValue ? textValue : nil
        )
        guard let clean = draft.sanitized() else { return }
        onApply(clean)
    }

    private func toggleValue(_ id: String) {
        if let idx = selectedValues.firstIndex(of: id) {
            selectedValues.remove(at: idx)
        } else {
            selectedValues.append(id)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                if let columnOptions {
                    Picker("筛选列", selection: $selectedColumn) {
                        ForEach(columnOptions, id: \.key) { col in
                            Text(col.title).tag(col.key)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 130)
                    .onChange(of: selectedColumn) { _, newCol in
                        let ops = board.supportedFilterOps(for: newCol)
                        if !ops.contains(selectedOp) { selectedOp = ops.first ?? .contains }
                        selectedValues = []
                        textValue = ""
                        choiceSearch = ""
                    }
                } else {
                    Text("筛选「\(meta.title)」")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DQStyle.ink)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Picker("条件", selection: $selectedOp) {
                    ForEach(supportedOps) { op in
                        Text(op.title(isOptionColumn: meta.isOption, isDate: meta.isDate, isNumber: meta.isNumber)).tag(op)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }

            if selectedOp.usesMultiValues {
                let allChoices = board.filterChoices(for: selectedColumn, in: sheetRows)
                if allChoices.count > 6 {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                        TextField("过滤选项…", text: $choiceSearch)
                            .textFieldStyle(.plain).font(.system(size: 11.5))
                        if !choiceSearch.isEmpty {
                            Button { choiceSearch = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(DQStyle.line.opacity(0.85)))
                }

                if choices.isEmpty {
                    Text(allChoices.isEmpty ? "当前分表暂无可选值，可切换为「包含」自定义输入" : "无匹配选项")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                        .padding(.vertical, 10)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(choices) { choice in
                                let checked = selectedValues.contains(choice.id)
                                Button { toggleValue(choice.id) } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: checked ? "checkmark.square.fill" : "square")
                                            .font(.system(size: 12))
                                            .foregroundStyle(checked ? DQStyle.accent : DQStyle.secondary.opacity(0.75))
                                        if let palette = choice.palette {
                                            FeishuOptionPill(label: choice.label, palette: palette, compact: true)
                                        } else {
                                            Text(choice.label)
                                                .font(.system(size: 12))
                                                .foregroundStyle(DQStyle.ink)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 6)
                                        Text("\(choice.count)")
                                            .font(.system(size: 10.5)).monospacedDigit()
                                            .foregroundStyle(DQStyle.secondary)
                                    }
                                    .padding(.horizontal, 7).padding(.vertical, 4)
                                    .background(checked ? DQStyle.soft.opacity(0.7) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.trailing, 4)
                    }
                    .frame(maxHeight: 210)
                }
            } else if selectedOp.usesTextValue {
                TextField(inputPlaceholder, text: $textValue)
                    .dqInput()
                    .onSubmit { submit() }
            }

            HStack(spacing: 8) {
                if let onClear {
                    Button("移除此条件", role: .destructive) { onClear() }
                        .font(.system(size: 11.5))
                        .foregroundStyle(DQStyle.danger)
                        .buttonStyle(.plain)
                } else if selectedOp.usesMultiValues && !selectedValues.isEmpty {
                    Button("清空勾选") { selectedValues = [] }
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).buttonStyle(.plain)
                }
                Spacer()
                Button(existingFilter == nil ? "应用筛选" : "更新筛选") { submit() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(!canApply)
            }
        }
    }
}

/// Toolbar "筛选" popover: shows active persisted filters (editable / removable) + quick add form.
struct JobBoardToolbarFilterPopover: View {
    let board: JobBoardSchema
    let sheetRows: [JobApplicationRecord]
    let columnOptions: [(key: String, title: String)]
    let activeFilters: [JobBoardFilter]
    let onUpsertFilter: (JobBoardFilter) -> Void
    let onRemoveFilter: (String) -> Void
    let onClearAll: () -> Void
    let onDismiss: () -> Void

    @State private var editingFilter: JobBoardFilter? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !activeFilters.isEmpty {
                HStack {
                    Text("已生效筛选（\(activeFilters.count)）")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Button("清空全部") {
                        onClearAll()
                        onDismiss()
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.accent).buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(activeFilters) { flt in
                        HStack(spacing: 6) {
                            Button { editingFilter = flt } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "line.3.horizontal.decrease")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text(board.filterPillSummary(for: flt))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                }
                                .foregroundStyle(editingFilter?.id == flt.id ? DQStyle.accent : DQStyle.ink)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button {
                                if editingFilter?.id == flt.id { editingFilter = nil }
                                onRemoveFilter(flt.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(DQStyle.secondary)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                            .help("移除此筛选")
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4.5)
                        .background(editingFilter?.id == flt.id ? DQStyle.soft : DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(editingFilter?.id == flt.id ? DQStyle.accent.opacity(0.45) : DQStyle.line.opacity(0.8), lineWidth: 0.75))
                    }
                }
                Divider()
            }

            JobBoardColumnFilterEditor(
                board: board,
                sheetRows: sheetRows,
                columnOptions: columnOptions,
                initialColumn: editingFilter?.column ?? (columnOptions.first(where: { $0.key == "status" })?.key ?? columnOptions.first?.key ?? "company"),
                existingFilter: editingFilter,
                onApply: { next in
                    onUpsertFilter(next)
                    editingFilter = nil
                },
                onClear: editingFilter.map { target in
                    {
                        onRemoveFilter(target.id)
                        editingFilter = nil
                    }
                }
            )
            .id(editingFilter?.id ?? "new-filter-\(activeFilters.count)")
        }
        .padding(12)
        .frame(width: 300)
    }
}
