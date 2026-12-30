import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct JobApplicationsRootView: View {
    @ObservedObject var interview: InterviewStore
    let quota: QuotaStore
    var widgetRequest: InterviewWidgetRequest? = nil
    @State private var jobDescriptionsSheet = false
    @State private var initialJDManagementID: String? = nil
    @State private var handledWidgetRequestID: UUID?

    var body: some View {
        Group {
            if interview.root == nil {
                InterviewEmptyState(icon: "tablecells", title: "资料库暂不可用", detail: "请在设置中检查资料目录，或刷新重试。")
            } else {
                JobApplicationsView(
                    store: interview,
                    openJobDescription: { jdID in
                        initialJDManagementID = jdID
                        jobDescriptionsSheet = true
                    },
                    openPersonalInterview: { personalID in
                        interview.pendingPersonalInterviewID = personalID
                        quota.route = .library
                    }
                )
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $jobDescriptionsSheet, onDismiss: { initialJDManagementID = nil }) {
            InterviewJobDescriptionsSheet(
                store: interview,
                initialSelectedID: initialJDManagementID,
                startFreeInterview: { jdID in
                    interview.pendingFreeInterviewJDID = jdID
                    quota.route = .interview
                },
                startJDMemorization: { jdID in
                    interview.pendingJDMemorizationID = jdID
                    quota.route = .interview
                },
                openFreeSession: { freeID in
                    interview.pendingHistoryItemID = "free:" + freeID
                    quota.route = .interview
                },
                openPersonalInterview: { personalID in
                    interview.pendingPersonalInterviewID = personalID
                    quota.route = .library
                }
            )
        }
        .onAppear {
            interview.perform { try interview.reloadIfBankChanged() }
            handleWidgetRequest(widgetRequest)
        }
        .onChange(of: widgetRequest) { _, request in
            handleWidgetRequest(request)
        }
    }

    private func handleWidgetRequest(_ request: InterviewWidgetRequest?) {
        guard let request, request.action == .applications, handledWidgetRequestID != request.id else { return }
        handledWidgetRequestID = request.id
        quota.consumeInterviewWidgetRequest(request.id)
        interview.notice = nil
        interview.pendingJobApplicationTarget = PendingJobApplicationTarget(
            sheetID: request.sheetID,
            recordID: request.recordID
        )
    }
}

struct JobApplicationsView: View {
    @ObservedObject var store: InterviewStore
    let openJobDescription: (String) -> Void
    let openPersonalInterview: (String) -> Void

    @State private var activeSheetID: String? = nil // nil = 全部
    @State private var searchText = ""
    @State private var showFilterPopover = false
    @State private var columnFilterTarget: String? = nil
    @State private var editingFilterPillID: String? = nil
    @State private var hoveringHeaderKey: String? = nil
    @State private var showSummary = true
    @State private var expandedTable = false

    @State private var selectedID: String? = nil
    @State private var showInspector = false
    @State private var inspectorEditing = false

    @State private var sheetEditorTarget: JobBoardSheet? = nil
    @State private var showNewSheetEditor = false
    @State private var fieldEditorTarget: JobBoardField? = nil
    @State private var showNewFieldEditor = false
    @State private var showOptionsManager = false
    @State private var optionsManagerGroup = "status"
    @State private var renameColumnTarget: JobBoardColumnRenameTarget? = nil
    @State private var deletingRecord: JobApplicationRecord? = nil
    @State private var deletingSheet: JobBoardSheet? = nil
    @State private var liveWidths: [String: CGFloat] = [:]
    @State private var inspectorWidth: CGFloat = 375
    @State private var checkedIDs: Set<String> = []
    @State private var lastCheckedID: String? = nil
    @State private var showBatchDeleteConfirm = false
    @State private var hoveringHeaderIndex = false

    private var board: JobBoardSchema { store.jobBoard }
    private var allRecords: [JobApplicationRecord] { board.allRecords }

    private var sheetRows: [JobApplicationRecord] {
        guard let sid = activeSheetID else { return allRecords }
        return allRecords.filter { board.resolveSheetID(for: $0) == sid }
    }

    private func compareNonEmpty(_ a: String, _ b: String, asc: Bool, numeric: Bool = false) -> Bool {
        let ca = a.trimmingCharacters(in: .whitespacesAndNewlines)
        let cb = b.trimmingCharacters(in: .whitespacesAndNewlines)
        if ca.isEmpty && cb.isEmpty { return false }
        if ca.isEmpty { return false }
        if cb.isEmpty { return true }
        if numeric, let na = Double(ca), let nb = Double(cb) {
            return asc ? na < nb : na > nb
        }
        let cmp = ca.localizedStandardCompare(cb)
        return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
    }

    private var filteredRows: [JobApplicationRecord] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let active = activeFilters
        var list = sheetRows.filter { item in
            guard board.matchesAllFilters(active, item: item) else { return false }
            guard !q.isEmpty else { return true }
            let fields = [item.company, item.role, item.department ?? "", item.location ?? "",
                          item.channel ?? "", item.notes ?? "", item.url ?? ""]
                + (item.customFields?.values.map { $0 } ?? [])
            return fields.contains { $0.localizedCaseInsensitiveContains(q) }
        }
        let asc = sortAscending
        if sortKey.hasPrefix("cf:") {
            let fid = String(sortKey.dropFirst(3))
            let field = board.customFields.first { $0.id == fid }
            if field?.fieldKind == .select {
                let order = Dictionary(uniqueKeysWithValues: (field?.resolvedOptions ?? []).enumerated().map { ($1.id, $0) })
                list.sort {
                    let va = $0.customFields?[fid] ?? ""
                    let vb = $1.customFields?[fid] ?? ""
                    if va.isEmpty && vb.isEmpty { return false }
                    if va.isEmpty { return false }
                    if vb.isEmpty { return true }
                    let oa = order[va] ?? 999
                    let ob = order[vb] ?? 999
                    return asc ? oa < ob : oa > ob
                }
            } else {
                let isNum = field?.fieldKind == .number
                list.sort { compareNonEmpty($0.customFields?[fid] ?? "", $1.customFields?[fid] ?? "", asc: asc, numeric: isNum) }
            }
            return list
        }
        switch sortKey {
        case "appliedDate":
            list.sort {
                let da = board.resolveTimelineColumnDisplay(for: $0).sortDate
                let db = board.resolveTimelineColumnDisplay(for: $1).sortDate
                return compareNonEmpty(da, db, asc: asc)
            }
        case "status":
            let order = Dictionary(uniqueKeysWithValues: board.statusOptions.enumerated().map { ($1.id, $0) })
            list.sort {
                let oa = order[board.resolveStatusOption(for: $0.status).id] ?? 999
                let ob = order[board.resolveStatusOption(for: $1.status).id] ?? 999
                return asc ? oa < ob : oa > ob
            }
        case "company":
            list.sort { compareNonEmpty($0.company, $1.company, asc: asc) }
        case "role":
            list.sort { compareNonEmpty($0.role, $1.role, asc: asc) }
        case "location":
            list.sort { compareNonEmpty($0.location ?? "", $1.location ?? "", asc: asc) }
        case "channel":
            let order = Dictionary(uniqueKeysWithValues: board.channelOptions.enumerated().map { ($1.id, $0) })
            list.sort {
                let va = $0.channel ?? ""
                let vb = $1.channel ?? ""
                if va.isEmpty && vb.isEmpty { return false }
                if va.isEmpty { return false }
                if vb.isEmpty { return true }
                let oa = order[va] ?? 999
                let ob = order[vb] ?? 999
                if oa != ob { return asc ? oa < ob : oa > ob }
                return compareNonEmpty(va, vb, asc: asc)
            }
        case "url":
            list.sort { compareNonEmpty($0.url ?? "", $1.url ?? "", asc: asc) }
        case "notes":
            list.sort { compareNonEmpty($0.notes ?? "", $1.notes ?? "", asc: asc) }
        default:
            list.sort { asc ? ($0.updatedAt < $1.updatedAt) : ($0.updatedAt > $1.updatedAt) }
        }
        return list
    }

    private var selectedRecord: JobApplicationRecord? {
        guard let selectedID else { return nil }
        return allRecords.first { $0.id == selectedID }
    }

    private var visibleCustomFields: [JobBoardField] {
        board.visibleCustomFields(for: activeSheetID)
    }

    private var customFieldsByID: [String: JobBoardField] {
        Dictionary(uniqueKeysWithValues: visibleCustomFields.map { ($0.id, $0) })
    }

    private var orderedColumnKeys: [String] {
        board.orderedColumnKeys(visibleCustomFields: visibleCustomFields)
    }

    private var rowDensity: JobBoardRowDensity { board.resolvedRowDensity }
    private var sortKey: String { board.resolvedSortKey }
    private var sortAscending: Bool { board.resolvedSortAscending }

    private func defaultWidth(for key: String) -> CGFloat {
        if key.hasPrefix("cf:") {
            let fid = String(key.dropFirst(3))
            return customFieldsByID[fid]?.fieldKind == .multiSelect ? 160 : 120
        }
        switch key {
        case "company": return 170
        case "role": return 195
        case "status": return 128
        case "location": return 156
        case "channel": return 102
        case "appliedDate": return 132
        case "url": return 134
        case "notes": return 150
        default: return 120
        }
    }

    private func width(for key: String) -> CGFloat {
        liveWidths[key] ?? board.columnWidth(for: key, fallback: defaultWidth(for: key))
    }

    private func commitWidth(_ w: CGFloat, for key: String) {
        liveWidths.removeValue(forKey: key)
        var next = store.jobBoard
        var map = next.columnWidths ?? [:]
        map[key] = Int(round(w))
        next.columnWidths = map
        store.saveJobBoard(next)
    }

    private func resetWidth(for key: String) {
        liveWidths.removeValue(forKey: key)
        var next = store.jobBoard
        var map = next.columnWidths ?? [:]
        map.removeValue(forKey: key)
        next.columnWidths = map.isEmpty ? nil : map
        store.saveJobBoard(next)
    }

    private func moveColumn(_ key: String, delta: Int) {
        var order = orderedColumnKeys
        guard let idx = order.firstIndex(of: key) else { return }
        let target = idx + delta
        guard target >= 0 && target < order.count else { return }
        order.swapAt(idx, target)
        var next = store.jobBoard
        next.columnOrder = order
        store.saveJobBoard(next)
    }

    private func setRowDensity(_ density: JobBoardRowDensity) {
        var next = store.jobBoard
        next.rowDensity = density == .normal ? nil : density.rawValue
        store.saveJobBoard(next)
    }

    private var activeFilters: [JobBoardFilter] {
        board.activeFilters(visibleCustomFieldIDs: Set(visibleCustomFields.map(\.id)))
    }

    private var filterableColumns: [(key: String, title: String)] {
        (["company", "role"] + orderedColumnKeys).map { key in
            (key, board.filterColumnMeta(for: key).title)
        }
    }

    private func saveFilters(_ nextFilters: [JobBoardFilter]) {
        var next = store.jobBoard
        let cleaned = nextFilters.compactMap { $0.sanitized() }
        next.filters = cleaned.isEmpty ? nil : cleaned
        store.saveJobBoard(next)
    }

    private func upsertFilter(_ filter: JobBoardFilter) {
        guard let clean = filter.sanitized() else { return }
        var list = board.filters ?? []
        if let idx = list.firstIndex(where: { $0.id == clean.id }) {
            list[idx] = clean
        } else {
            list.append(clean)
        }
        saveFilters(list)
    }

    private func removeFilter(id: String) {
        var list = board.filters ?? []
        list.removeAll { $0.id == id }
        saveFilters(list)
    }

    private func removeFilters(forColumn key: String) {
        var list = board.filters ?? []
        list.removeAll { $0.column == key }
        saveFilters(list)
    }

    private func clearAllFilters() {
        saveFilters([])
    }

    private func isSummaryPillActive(column: String, values: [String]) -> Bool {
        guard !values.isEmpty else { return false }
        return activeFilters.contains { flt in
            guard flt.column == column && flt.filterOp == .in else { return false }
            let cur = Set(flt.values ?? [])
            return values.allSatisfy { cur.contains($0) }
        }
    }

    private func isStatusSetActive(_ values: [String]) -> Bool {
        guard !values.isEmpty else { return false }
        let target = Set(values)
        return activeFilters.contains {
            $0.column == "status" && $0.filterOp == .in && Set($0.values ?? []) == target
        }
    }

    private func toggleStatusSetFilter(_ values: [String]) {
        guard !values.isEmpty else { return }
        var list = board.filters ?? []
        if isStatusSetActive(values) {
            list.removeAll { $0.column == "status" && $0.filterOp == .in }
        } else if let idx = list.firstIndex(where: { $0.column == "status" && $0.filterOp == .in }) {
            list[idx].values = values
        } else {
            list.append(JobBoardFilter(
                id: "flt-\(UUID().uuidString.prefix(8).lowercased())",
                column: "status",
                op: JobBoardFilterOp.in.rawValue,
                values: values,
                value: nil
            ))
        }
        saveFilters(list)
    }

    private func toggleSummaryPillFilter(column: String, values: [String]) {
        guard !values.isEmpty else { return }
        var list = board.filters ?? []
        if let idx = list.firstIndex(where: { $0.column == column && $0.filterOp == .in }) {
            var cur = list[idx].values ?? []
            let allPresent = values.allSatisfy { cur.contains($0) }
            if allPresent {
                let removeSet = Set(values)
                cur.removeAll { removeSet.contains($0) }
                if cur.isEmpty { list.remove(at: idx) } else { list[idx].values = cur }
            } else {
                for v in values where !cur.contains(v) { cur.append(v) }
                list[idx].values = cur
            }
        } else {
            list.append(JobBoardFilter(
                id: "flt-\(UUID().uuidString.prefix(8).lowercased())",
                column: column,
                op: JobBoardFilterOp.in.rawValue,
                values: values,
                value: nil
            ))
        }
        saveFilters(list)
    }

    private func setSort(_ key: String, ascending: Bool) {
        var next = store.jobBoard
        if key == "updated" && !ascending {
            next.sortKey = nil
            next.sortAscending = nil
        } else {
            next.sortKey = key
            next.sortAscending = ascending
        }
        store.saveJobBoard(next)
    }

    private func toggleRowCheck(_ id: String) {
        let shift = NSEvent.modifierFlags.contains(.shift)
        if shift, let anchor = lastCheckedID,
           let i1 = filteredRows.firstIndex(where: { $0.id == anchor }),
           let i2 = filteredRows.firstIndex(where: { $0.id == id }) {
            let range = min(i1, i2)...max(i1, i2)
            for row in filteredRows[range] { checkedIDs.insert(row.id) }
        } else if checkedIDs.contains(id) {
            checkedIDs.remove(id)
        } else {
            checkedIDs.insert(id)
        }
        lastCheckedID = id
    }

    private func exportCurrentCSV() {
        let csv = board.exportCSV(rows: filteredRows, orderedKeys: orderedColumnKeys, customFieldsByID: customFieldsByID)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        let sheetName = board.sheet(for: activeSheetID)?.name ?? "全部"
        panel.nameFieldStringValue = "投递进度-\(sheetName)-\(InterviewClock.day()).csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try csv.write(to: url, atomically: true, encoding: .utf8)
                store.notice = "已导出 \(filteredRows.count) 条投递记录到 \(url.lastPathComponent)"
            } catch {
                store.notice = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !expandedTable {
                sheetTabsBar
                if showSummary { compactSummaryCard }
            }
            HStack(spacing: 0) {
                feishuTableCard.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showInspector {
                    FeishuPanelResizeDivider(width: $inspectorWidth)
                    JobApplicationInspector(
                        store: store,
                        board: board,
                        item: selectedRecord,
                        activeSheetID: activeSheetID,
                        isFilteredOut: selectedRecord != nil
                            && (!activeFilters.isEmpty || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            && !filteredRows.contains(where: { $0.id == selectedRecord?.id }),
                        isEditing: $inspectorEditing,
                        onClearFilters: {
                            searchText = ""
                            clearAllFilters()
                        },
                        onSaved: { saved in
                            selectedID = saved.id
                            showInspector = true
                        },
                        onDelete: { deletingRecord = $0 },
                        onClose: {
                            showInspector = false
                            inspectorEditing = false
                        },
                        openJobDescription: openJobDescription,
                        openPersonalInterview: openPersonalInterview
                    )
                    .frame(width: inspectorWidth)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(DQStyle.line))
        }
        .sheet(isPresented: $showNewSheetEditor) {
            JobBoardSheetEditorSheet(board: board, editingSheet: nil) { newSheet in
                var next = store.jobBoard
                next.sheets.append(newSheet)
                store.saveJobBoard(next)
                activeSheetID = newSheet.id
            }
        }
        .sheet(item: $sheetEditorTarget) { target in
            JobBoardSheetEditorSheet(board: board, editingSheet: target) { updated in
                var next = store.jobBoard
                if let idx = next.sheets.firstIndex(where: { $0.id == updated.id }) { next.sheets[idx] = updated }
                store.saveJobBoard(next)
            }
        }
        .sheet(isPresented: $showNewFieldEditor) {
            JobBoardFieldEditorSheet(board: board, activeSheetID: activeSheetID, editingField: nil, onSave: { field in
                var next = store.jobBoard
                next.customFields.append(field)
                store.saveJobBoard(next)
            }, onDelete: nil)
        }
        .sheet(item: $fieldEditorTarget) { target in
            JobBoardFieldEditorSheet(board: board, activeSheetID: activeSheetID, editingField: target, onSave: { updated in
                var next = store.jobBoard
                if let idx = next.customFields.firstIndex(where: { $0.id == updated.id }) { next.customFields[idx] = updated }
                store.saveJobBoard(next)
            }, onDelete: { toDelete in
                var next = store.jobBoard
                next.customFields.removeAll { $0.id == toDelete.id }
                store.saveJobBoard(next)
            })
        }
        .sheet(isPresented: $showOptionsManager) {
            JobBoardOptionsManagerSheet(
                board: Binding(get: { store.jobBoard }, set: { store.jobBoard = $0 }),
                initialGroup: optionsManagerGroup,
                onCommit: { store.saveJobBoard($0) }
            )
        }
        .sheet(item: $renameColumnTarget) { target in
            JobBoardColumnRenameSheet(target: target) { newTitle in
                var next = store.jobBoard
                var map = next.columnLabels ?? [:]
                if newTitle.isEmpty || newTitle == target.defaultTitle {
                    map.removeValue(forKey: target.id)
                } else {
                    map[target.id] = newTitle
                }
                next.columnLabels = map.isEmpty ? nil : map
                store.saveJobBoard(next)
            }
        }
        .confirmationDialog("删除这条投递记录？", isPresented: Binding(get: { deletingRecord != nil }, set: { if !$0 { deletingRecord = nil } }), titleVisibility: .visible) {
            if let rec = deletingRecord {
                Button("删除", role: .destructive) {
                    store.deleteJobApplicationRecord(id: rec.id)
                    if selectedID == rec.id { selectedID = nil; showInspector = false }
                    deletingRecord = nil
                }
            }
        }
        .confirmationDialog("删除分表「\(deletingSheet?.name ?? "")」？", isPresented: Binding(get: { deletingSheet != nil }, set: { if !$0 { deletingSheet = nil } }), titleVisibility: .visible) {
            if let target = deletingSheet {
                Button("删除分表（记录移至默认表）", role: .destructive) {
                    deleteSheet(target)
                    deletingSheet = nil
                }
            }
        }
        .confirmationDialog("删除选中的 \(checkedIDs.count) 条投递记录？", isPresented: $showBatchDeleteConfirm, titleVisibility: .visible) {
            Button("确认删除 \(checkedIDs.count) 条", role: .destructive) {
                let ids = checkedIDs
                store.batchDeleteJobApplicationRecords(ids: ids)
                if let sel = selectedID, ids.contains(sel) { selectedID = nil; showInspector = false }
                checkedIDs.removeAll()
                store.notice = "已删除 \(ids.count) 条投递记录"
            }
        }
        .onAppear { consumePendingNavigationTarget() }
        .onChange(of: store.pendingJobApplicationTarget) { _, _ in consumePendingNavigationTarget() }
    }

    private func consumePendingNavigationTarget() {
        guard let target = store.pendingJobApplicationTarget else { return }
        store.pendingJobApplicationTarget = nil
        if let sid = target.sheetID, board.sheets.contains(where: { $0.id == sid }) {
            activeSheetID = sid
        } else if target.sheetID == nil {
            activeSheetID = nil
        }
        if let recID = target.recordID, allRecords.contains(where: { $0.id == recID }) {
            searchText = ""
            selectedID = recID
            inspectorEditing = false
            showInspector = true
        }
    }

    private func deleteSheet(_ target: JobBoardSheet) {
        guard board.sheets.count > 1 else { return }
        var next = store.jobBoard
        next.sheets.removeAll { $0.id == target.id }
        let fallbackID = next.sheets.first?.id ?? ""
        var recs = next.allRecords
        for i in recs.indices where recs[i].sheetId == target.id {
            recs[i].sheetId = fallbackID
        }
        next.records = recs
        store.saveJobBoard(next)
        if activeSheetID == target.id { activeSheetID = nil }
    }
}

private extension JobApplicationsView {
    var sheetTabsBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    sheetTabButton(title: "全部", count: allRecords.count, color: DQStyle.accent, selected: activeSheetID == nil) {
                        activeSheetID = nil
                    }
                    ForEach(board.sheets) { sheet in
                        let count = allRecords.filter { board.resolveSheetID(for: $0) == sheet.id }.count
                        sheetTabButton(title: sheet.name, count: count, color: sheet.palette.dot, selected: activeSheetID == sheet.id) {
                            activeSheetID = sheet.id
                        }
                        .contextMenu {
                            Button("分表与默认值设置…") { sheetEditorTarget = sheet }
                            if board.sheets.count > 1 {
                                Divider()
                                Button("删除分表…", role: .destructive) { deletingSheet = sheet }
                            }
                        }
                    }
                    Button { showNewSheetEditor = true } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .frame(width: 28, height: 28)
                            .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(DQStyle.line, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    }
                    .buttonStyle(.plain)
                    .help("新建分表")
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 1)
                .dqHorizontalMouseScroll()
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Menu {
                    if let current = board.sheet(for: activeSheetID) {
                        Button { sheetEditorTarget = current } label: {
                            Label("「\(current.name)」分表与默认值…", systemImage: "slider.horizontal.3")
                        }
                    } else if let first = board.sheets.first {
                        Button { sheetEditorTarget = first } label: {
                            Label("编辑「\(first.name)」默认值…", systemImage: "slider.horizontal.3")
                        }
                    }
                    Button {
                        optionsManagerGroup = "status"
                        showOptionsManager = true
                    } label: {
                        Label("管理进度 / 地点 / 来源配色…", systemImage: "paintpalette")
                    }
                    Button { showNewFieldEditor = true } label: {
                        Label("新增自定义字段…", systemImage: "plus.rectangle.on.rectangle")
                    }
                    Button { exportCurrentCSV() } label: {
                        Label("导出当前表为 CSV…", systemImage: "square.and.arrow.up")
                    }
                    if let hidden = board.hiddenColumns, !hidden.isEmpty {
                        Menu("恢复已隐藏列") {
                            ForEach(hidden, id: \.self) { colKey in
                                Button(Self.defaultColumnTitle(for: colKey)) {
                                    var next = store.jobBoard
                                    var list = next.hiddenColumns ?? []
                                    list.removeAll { $0 == colKey }
                                    next.hiddenColumns = list.isEmpty ? nil : list
                                    store.saveJobBoard(next)
                                }
                            }
                            Divider()
                            Button("全部恢复显示") {
                                var next = store.jobBoard
                                next.hiddenColumns = nil
                                store.saveJobBoard(next)
                            }
                        }
                    }
                    if !(board.columnWidths ?? [:]).isEmpty || !(board.columnOrder ?? []).isEmpty {
                        Divider()
                        if !(board.columnWidths ?? [:]).isEmpty {
                            Button {
                                liveWidths.removeAll()
                                var next = store.jobBoard
                                next.columnWidths = nil
                                store.saveJobBoard(next)
                            } label: { Label("重置所有列宽", systemImage: "arrow.left.and.right") }
                        }
                        if !(board.columnOrder ?? []).isEmpty {
                            Button {
                                var next = store.jobBoard
                                next.columnOrder = nil
                                store.saveJobBoard(next)
                            } label: { Label("恢复默认列顺序", systemImage: "arrow.uturn.backward") }
                        }
                    }
                    Divider()
                    Button { withAnimation(DQStyle.spring) { showSummary.toggle() } } label: {
                        Label(showSummary ? "隐藏顶部统计条" : "显示顶部统计条", systemImage: "chart.bar")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "gearshape").font(.system(size: 12))
                        Text("表设置").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(DQStyle.ink)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                QuickNoteEntryButton()
                Button { store.refresh() } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }.help("刷新资料库").buttonStyle(DQIconButtonStyle())

                Button {
                    selectedID = nil
                    inspectorEditing = true
                    withAnimation(DQStyle.spring) { showInspector = true }
                } label: {
                    Label("新增投递", systemImage: "plus")
                }.buttonStyle(DQButtonStyle(prominent: true))
            }
        }
    }

    func sheetTabButton(title: String, count: Int, color: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 6.5, height: 6.5)
                Text(title).font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? DQStyle.ink : DQStyle.secondary)
                if count > 0 || selected {
                    Text("\(count)").font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(selected ? color : DQStyle.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background((selected ? color.opacity(0.14) : DQStyle.line.opacity(0.55)), in: Capsule())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 5.5)
            .background(selected ? DQStyle.surface : DQStyle.canvas.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? color.opacity(0.45) : DQStyle.line, lineWidth: selected ? 1.2 : 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    var compactSummaryCard: some View {
        let rows = sheetRows
        let total = rows.count
        let activeStatuses = board.summaryStatusPills(in: rows)
        let inProgressIDs = board.statusOptions
            .filter { $0.resolvedStage == .inProgress || $0.resolvedStage == .interview }
            .map(\.id)
        let offerIDs = board.statusOptions.filter { $0.resolvedStage == .offer }.map(\.id)
        let inProgress = rows.filter {
            let st = board.resolveStatusOption(for: $0.status).resolvedStage
            return st == .inProgress || st == .interview
        }.count
        let offers = rows.filter { board.resolveStatusOption(for: $0.status).resolvedStage == .offer }.count
        let activeChannels: [(JobBoardOption, Int)] = board.channelOptions.compactMap { opt in
            let c = rows.filter { ($0.channel ?? "") == opt.id || ($0.channel ?? "") == opt.label }.count
            return c > 0 ? (opt, c) : nil
        }
        let hasAnyFilter = !activeFilters.isEmpty || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(spacing: 12) {
            inlineStat(
                "总投递",
                "\(total)",
                palette: .blue,
                active: false,
                helpText: hasAnyFilter ? "点击清除筛选，查看全部 \(total) 条记录" : "当前分表共 \(total) 条投递记录"
            ) {
                if hasAnyFilter {
                    searchText = ""
                    clearAllFilters()
                }
            }
            inlineStat(
                "推进中",
                "\(inProgress)",
                palette: .purple,
                active: isStatusSetActive(inProgressIDs),
                helpText: "点击筛选全部推进中（笔试/测评与面试中）记录"
            ) {
                if inProgress > 0 || isStatusSetActive(inProgressIDs) {
                    toggleStatusSetFilter(inProgressIDs)
                }
            }
            inlineStat(
                "Offer",
                "\(offers)",
                palette: .green,
                active: isStatusSetActive(offerIDs),
                helpText: "点击筛选全部 Offer 记录"
            ) {
                if offers > 0 || isStatusSetActive(offerIDs) {
                    toggleStatusSetFilter(offerIDs)
                }
            }
            if !activeStatuses.isEmpty || !activeChannels.isEmpty {
                Divider().frame(height: 14)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(activeStatuses) { pill in
                            let active = isSummaryPillActive(column: "status", values: pill.filterValues)
                            Button { toggleSummaryPillFilter(column: "status", values: pill.filterValues) } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(pill.palette.dot).frame(width: 5.5, height: 5.5)
                                    Text(pill.label).font(.system(size: 11, weight: active ? .semibold : .medium))
                                    Text("\(pill.count)").font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                                }
                                .foregroundStyle(active ? pill.palette.fg : DQStyle.ink)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(active ? pill.palette.bg : DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? pill.palette.fg.opacity(0.45) : DQStyle.line, lineWidth: 0.75))
                            }.buttonStyle(.plain)
                        }
                        if !activeChannels.isEmpty {
                            Divider().frame(height: 14)
                            ForEach(activeChannels, id: \.0.id) { opt, count in
                                let active = isSummaryPillActive(column: "channel", values: [opt.id])
                                Button { toggleSummaryPillFilter(column: "channel", values: [opt.id]) } label: {
                                    HStack(spacing: 4) {
                                        Text(opt.label).font(.system(size: 11, weight: .medium))
                                        Text("\(count)").font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                                    }
                                    .foregroundStyle(opt.palette.fg)
                                    .padding(.horizontal, 7.5).padding(.vertical, 2.5)
                                    .background(opt.palette.bg.opacity(active ? 1 : 0.65), in: Capsule())
                                    .overlay(Capsule().strokeBorder(active ? opt.palette.fg : .clear, lineWidth: 1))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 1)
                    .dqHorizontalMouseScroll()
                }
            } else {
                Spacer()
            }
            if !activeFilters.isEmpty {
                Button("清除筛选") { clearAllFilters() }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.accent)
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 8)
        .dqCard(radius: 10)
    }

    func inlineStat(
        _ label: String,
        _ value: String,
        detail: String? = nil,
        palette: JobBoardPalette,
        active: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle().fill(palette.dot).frame(width: 6, height: 6)
                Text(label).font(.system(size: 11.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? palette.fg : DQStyle.secondary)
                Text(value).font(.system(size: 13.5, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(active ? palette.fg : DQStyle.ink)
                if let detail {
                    Text(detail)
                        .font(.system(size: 10, weight: .medium)).monospacedDigit()
                        .foregroundStyle(DQStyle.secondary)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .background(active ? palette.bg : .clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(active ? palette.fg.opacity(0.4) : .clear, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

private extension JobApplicationsView {
    var feishuTableCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Slim integrated view toolbar / batch action bar inside the table card
            HStack(spacing: 8) {
                if !checkedIDs.isEmpty {
                    HStack(spacing: 6) {
                        Text("已选 \(checkedIDs.count) 条")
                            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                            .background(DQStyle.soft, in: Capsule())
                        Menu {
                            ForEach(board.statusMenuOptions) { opt in
                                Button(opt.label) {
                                    store.batchUpdateJobApplicationStatus(ids: checkedIDs, statusID: opt.id)
                                    store.notice = "已将 \(checkedIDs.count) 条记录改为「\(opt.label)」"
                                }
                            }
                        } label: { Label("改进度", systemImage: "flag").font(.system(size: 11.5, weight: .medium)) }
                            .menuStyle(.borderlessButton).fixedSize()
                        Menu {
                            ForEach(board.sheets) { s in
                                Button(s.name) {
                                    store.batchMutateJobApplicationRecords(ids: checkedIDs) { $0.sheetId = s.id }
                                    store.notice = "已将 \(checkedIDs.count) 条记录移至「\(s.name)」"
                                }
                            }
                        } label: { Label("移分表", systemImage: "folder").font(.system(size: 11.5, weight: .medium)) }
                            .menuStyle(.borderlessButton).fixedSize()
                        Menu {
                            Button("清空来源") { store.batchMutateJobApplicationRecords(ids: checkedIDs) { $0.channel = nil } }
                            Divider()
                            ForEach(board.channelOptions) { opt in
                                Button(opt.label) { store.batchMutateJobApplicationRecords(ids: checkedIDs) { $0.channel = opt.id } }
                            }
                        } label: { Label("改来源", systemImage: "paperplane").font(.system(size: 11.5, weight: .medium)) }
                            .menuStyle(.borderlessButton).fixedSize()
                        Button {
                            let ordered = filteredRows.map(\.id).filter { checkedIDs.contains($0) }
                            let created = store.duplicateJobApplicationRecords(ids: ordered)
                            store.notice = "已复制 \(created.count) 条记录"
                            checkedIDs.removeAll()
                        } label: { Label("复制", systemImage: "doc.on.doc").font(.system(size: 11.5, weight: .medium)) }
                            .buttonStyle(DQButtonStyle())
                        Button(role: .destructive) { showBatchDeleteConfirm = true } label: {
                            Label("删除", systemImage: "trash").font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(DQButtonStyle(destructive: true))
                    }
                    Spacer()
                    Button("取消选择") { checkedIDs.removeAll() }
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).buttonStyle(.plain)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                        TextField("搜索公司、部门、岗位、地点、来源、备注…", text: $searchText)
                            .textFieldStyle(.plain).font(.system(size: 12))
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.secondary) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(DQStyle.line.opacity(0.85)))
                    .frame(maxWidth: 260)

                    Spacer(minLength: 6)
                    activeFilterPillsRow
                    if sortKey != "updated" || sortAscending {
                        Button {
                            setSort("updated", ascending: false)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: sortAscending ? "arrow.up" : "arrow.down").font(.system(size: 9.5, weight: .semibold))
                                Text("按\(currentSortTitle)").font(.system(size: 11, weight: .medium))
                                Image(systemName: "xmark").font(.system(size: 9))
                            }
                            .foregroundStyle(DQStyle.accent)
                            .padding(.horizontal, 7.5).padding(.vertical, 3.5)
                            .background(DQStyle.soft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("点击取消排序，恢复默认按最近更新")
                    }
                    Menu {
                        ForEach(JobBoardRowDensity.allCases) { d in
                            Button {
                                setRowDensity(d)
                            } label: {
                                if rowDensity == d {
                                    Label(d.title, systemImage: "checkmark")
                                } else {
                                    Text(d.title)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.and.down.text.horizontal").font(.system(size: 10.5))
                            Text(rowDensity.title).font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(DQStyle.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 3.5)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .help("切换表格行高（紧凑 / 适中 / 宽松）")
                    Button {
                        withAnimation(DQStyle.spring) { expandedTable.toggle() }
                    } label: {
                        Image(systemName: expandedTable ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(expandedTable ? DQStyle.accent : DQStyle.secondary)
                            .frame(width: 24, height: 22)
                            .background(expandedTable ? DQStyle.soft : DQStyle.canvas, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(expandedTable ? "恢复顶部栏（显示分表与统计条）" : "放大表格（隐藏顶部栏）")
                    Text(filteredRows.count != sheetRows.count ? "\(filteredRows.count) / \(sheetRows.count) 条" : "共 \(filteredRows.count) 条")
                        .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(DQStyle.surface)
            Divider()

            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    tableHeaderRow
                    Divider()
                    if filteredRows.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "tablecells")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(DQStyle.secondary.opacity(0.65))
                            Text(sheetRows.isEmpty ? "当前分表还没有投递记录" : "没有符合筛选条件的记录")
                                .font(.system(size: 13.5, weight: .medium)).foregroundStyle(DQStyle.secondary)
                            if !sheetRows.isEmpty && (!activeFilters.isEmpty || !searchText.isEmpty) {
                                Button {
                                    searchText = ""
                                    clearAllFilters()
                                } label: {
                                    Label("清除筛选条件", systemImage: "xmark.circle")
                                }.buttonStyle(DQButtonStyle(prominent: true))
                            } else {
                                Button {
                                    selectedID = nil
                                    inspectorEditing = true
                                    withAnimation(DQStyle.spring) { showInspector = true }
                                } label: {
                                    Label("新增第一条投递", systemImage: "plus")
                                }.buttonStyle(DQButtonStyle(prominent: true))
                            }
                        }
                        .frame(minWidth: 960, maxWidth: .infinity, minHeight: 240, maxHeight: .infinity)
                        .background(DQStyle.surface)
                    } else {
                        ScrollView(.vertical, showsIndicators: true) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(filteredRows.enumerated()), id: \.element.id) { index, item in
                                    JobApplicationTableRow(
                                        index: index + 1,
                                        item: item,
                                        board: board,
                                        showSheetDot: activeSheetID == nil,
                                        orderedKeys: orderedColumnKeys,
                                        customFieldsByID: customFieldsByID,
                                        widthFor: width(for:),
                                        rowDensity: rowDensity,
                                        isSelected: showInspector && selectedID == item.id,
                                        isChecked: checkedIDs.contains(item.id),
                                        hasAnyChecked: !checkedIDs.isEmpty,
                                        onToggleCheck: { toggleRowCheck(item.id) },
                                        onSelectRow: {
                                            selectedID = item.id
                                            inspectorEditing = false
                                            withAnimation(DQStyle.spring) { showInspector = true }
                                        },
                                        onUpdateStatus: { store.updateJobApplicationRecordStatus(id: item.id, statusID: $0) },
                                        onUpdateStatusOutcome: { store.updateJobApplicationStatusOutcome(id: item.id, outcome: $0) },
                                        onUpdateLocation: { val in
                                            store.mutateJobApplicationRecord(id: item.id) { $0.location = val }
                                        },
                                        onUpdateChannel: { val in
                                            store.mutateJobApplicationRecord(id: item.id) { $0.channel = val }
                                        },
                                        onUpdateTextField: { key, val in
                                            store.mutateJobApplicationRecord(id: item.id) { row in
                                                let clean = val.trimmingCharacters(in: .whitespacesAndNewlines)
                                                switch key {
                                                case "company": if !clean.isEmpty { row.company = clean }
                                                case "department": row.department = clean.isEmpty ? nil : clean
                                                case "role": if !clean.isEmpty { row.role = clean }
                                                case "appliedDate": row.appliedDate = clean.isEmpty ? nil : clean
                                                case "url": row.url = clean.isEmpty ? nil : clean
                                                case "notes": row.notes = clean.isEmpty ? nil : clean
                                                default: break
                                                }
                                            }
                                        },
                                        onUpdateTimelineDate: { entryID, newDate in
                                            let boardCopy = store.jobBoard
                                            store.mutateJobApplicationRecord(id: item.id) { row in
                                                boardCopy.applyInlineDateEdit(to: &row, targetTimelineEntryID: entryID, newDate: newDate)
                                            }
                                        },
                                        onUpdateCustomField: { fid, val in
                                            store.mutateJobApplicationRecord(id: item.id) { row in
                                                var map = row.customFields ?? [:]
                                                if let val, !val.isEmpty { map[fid] = val } else { map.removeValue(forKey: fid) }
                                                row.customFields = map.isEmpty ? nil : map
                                            }
                                        },
                                        onAddOption: { group, opt in
                                            var next = store.jobBoard
                                            switch group {
                                            case "status":
                                                if !next.statusOptions.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
                                                    next.statusOptions.append(opt)
                                                }
                                            case "channel":
                                                if !next.channelOptions.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
                                                    next.channelOptions.append(opt)
                                                }
                                            case "location":
                                                var locs = next.resolvedLocationOptions
                                                if !locs.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
                                                    locs.append(opt)
                                                    next.locationOptions = locs
                                                }
                                            default:
                                                if let idx = next.customFields.firstIndex(where: { $0.id == group }) {
                                                    var opts = next.customFields[idx].options ?? []
                                                    if !opts.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
                                                        opts.append(opt)
                                                        next.customFields[idx].options = opts
                                                    }
                                                }
                                            }
                                            store.saveJobBoard(next)
                                        },
                                        onDuplicate: {
                                            if let dup = store.duplicateJobApplicationRecords(ids: [item.id]).first {
                                                selectedID = dup.id
                                                store.notice = "已复制记录：\(dup.displayTitle)"
                                            }
                                        },
                                        onMoveToSheet: { targetSheetID in
                                            store.mutateJobApplicationRecord(id: item.id) { $0.sheetId = targetSheetID }
                                        },
                                        onDelete: { deletingRecord = item }
                                    )
                                    Divider().opacity(0.6)
                                }
                                footerAddRow
                            }
                        }
                        .background(DQStyle.surface)
                    }
                }
            }
        }
        .background(DQStyle.surface)
    }

    static func defaultColumnTitle(for key: String) -> String {
        switch key {
        case "company": "公司 / 部门"
        case "role": "岗位"
        case "status": "进度"
        case "location": "地点"
        case "channel": "来源"
        case "appliedDate": "时间"
        case "url": "投递链接"
        case "notes": "备注"
        default: key
        }
    }

    private var currentSortTitle: String {
        if sortKey.hasPrefix("cf:") {
            let fid = String(sortKey.dropFirst(3))
            return board.customFields.first { $0.id == fid }?.name ?? "自定义字段"
        }
        return board.columnTitle(for: sortKey, fallback: Self.defaultColumnTitle(for: sortKey))
    }

    private func hideColumn(_ key: String) {
        var next = store.jobBoard
        var list = next.hiddenColumns ?? []
        if !list.contains(key) { list.append(key) }
        next.hiddenColumns = list
        store.saveJobBoard(next)
    }

    private func openCurrentSheetDefaults() {
        if let cur = board.sheet(for: activeSheetID) ?? board.sheets.first {
            sheetEditorTarget = cur
        }
    }

    var tableHeaderRow: some View {
        let allVisibleIDs = Set(filteredRows.map(\.id))
        let allChecked = !allVisibleIDs.isEmpty && allVisibleIDs.isSubset(of: checkedIDs)
        let someChecked = !allChecked && !allVisibleIDs.isDisjoint(with: checkedIDs)
        let keys = orderedColumnKeys

        return HStack(spacing: 0) {
            ZStack {
                if hoveringHeaderIndex || !checkedIDs.isEmpty {
                    Button {
                        if allChecked { checkedIDs.subtract(allVisibleIDs) } else { checkedIDs.formUnion(allVisibleIDs) }
                    } label: {
                        Image(systemName: allChecked ? "checkmark.square.fill" : (someChecked ? "minus.square.fill" : "square"))
                            .font(.system(size: 13))
                            .foregroundStyle((allChecked || someChecked) ? DQStyle.accent : DQStyle.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(allChecked ? "取消全选" : "全选当前列表")
                } else {
                    Text("#").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DQStyle.secondary)
                }
            }
            .frame(width: 40, height: 34)
            .contentShape(Rectangle())
            .onHover { hoveringHeaderIndex = $0 }
            .overlay(alignment: .trailing) { Rectangle().fill(DQStyle.line.opacity(0.75)).frame(width: 1) }

            builtInHeaderCell(key: "company", icon: "building.2", canHide: false, canMoveLeft: false, canMoveRight: false)
            builtInHeaderCell(key: "role", icon: "briefcase", canHide: false, canMoveLeft: false, canMoveRight: false)
            ForEach(Array(keys.enumerated()), id: \.element) { idx, key in
                let canL = idx > 0
                let canR = idx + 1 < keys.count
                if key.hasPrefix("cf:"), let field = customFieldsByID[String(key.dropFirst(3))] {
                    customHeaderCell(field: field, key: key, canMoveLeft: canL, canMoveRight: canR)
                } else {
                    builtInHeaderForDynamicKey(key: key, canMoveLeft: canL, canMoveRight: canR)
                }
            }
            Button { showNewFieldEditor = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DQStyle.accent)
                    .frame(width: 48, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("新增自定义字段列")
        }
        .background(DQStyle.canvas)
    }

    @ViewBuilder
    func builtInHeaderForDynamicKey(key: String, canMoveLeft: Bool, canMoveRight: Bool) -> some View {
        switch key {
        case "status":
            builtInHeaderCell(key: "status", icon: "flag", optionsGroup: "status", canMoveLeft: canMoveLeft, canMoveRight: canMoveRight)
        case "location":
            builtInHeaderCell(key: "location", icon: "mappin.and.ellipse", optionsGroup: "location", canMoveLeft: canMoveLeft, canMoveRight: canMoveRight)
        case "channel":
            builtInHeaderCell(key: "channel", icon: "paperplane", optionsGroup: "channel", canMoveLeft: canMoveLeft, canMoveRight: canMoveRight)
        case "appliedDate":
            builtInHeaderCell(key: "appliedDate", icon: "calendar", canMoveLeft: canMoveLeft, canMoveRight: canMoveRight)
        case "url":
            builtInHeaderCell(key: "url", icon: "link", canMoveLeft: canMoveLeft, canMoveRight: canMoveRight)
        case "notes":
            builtInHeaderCell(key: "notes", icon: "text.alignleft", canMoveLeft: canMoveLeft, canMoveRight: canMoveRight)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    var activeFilterPillsRow: some View {
        let visible = activeFilters.count <= 3 ? activeFilters : Array(activeFilters.prefix(2))
        let overflowCount = activeFilters.count - visible.count
        ForEach(visible) { flt in
            HStack(spacing: 4) {
                Button {
                    editingFilterPillID = flt.id
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "line.3.horizontal.decrease").font(.system(size: 9.5, weight: .semibold))
                        Text(board.filterPillSummary(for: flt))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help("点击修改筛选条件")
                Button {
                    if editingFilterPillID == flt.id { editingFilterPillID = nil }
                    removeFilter(id: flt.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9))
                }
                .buttonStyle(.plain)
                .help("移除此筛选")
            }
            .fixedSize()
            .foregroundStyle(DQStyle.accent)
            .padding(.horizontal, 7.5).padding(.vertical, 3.5)
            .background(DQStyle.soft, in: Capsule())
            .popover(
                isPresented: Binding(
                    get: { editingFilterPillID == flt.id },
                    set: { if !$0 && editingFilterPillID == flt.id { editingFilterPillID = nil } }
                ),
                arrowEdge: .bottom
            ) {
                JobBoardColumnFilterEditor(
                    board: board,
                    sheetRows: sheetRows,
                    initialColumn: flt.column,
                    existingFilter: flt,
                    onApply: { next in
                        upsertFilter(next)
                        editingFilterPillID = nil
                    },
                    onClear: {
                        editingFilterPillID = nil
                        removeFilter(id: flt.id)
                    }
                )
                .padding(12)
                .frame(width: 280)
            }
        }
        if overflowCount > 0 {
            HStack(spacing: 3) {
                Button {
                    showFilterPopover = true
                } label: {
                    Text("+\(overflowCount) 项筛选")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                Button { clearAllFilters() } label: {
                    Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).padding(.horizontal, 2)
                }
                .buttonStyle(.plain)
                .help("清空全部筛选")
            }
            .foregroundStyle(DQStyle.accent)
            .padding(.horizontal, 7.5).padding(.vertical, 3.5)
            .background(DQStyle.soft, in: Capsule())
            .popover(isPresented: $showFilterPopover, arrowEdge: .bottom) {
                JobBoardToolbarFilterPopover(
                    board: board,
                    sheetRows: sheetRows,
                    columnOptions: filterableColumns,
                    activeFilters: activeFilters,
                    onUpsertFilter: upsertFilter,
                    onRemoveFilter: removeFilter,
                    onClearAll: clearAllFilters,
                    onDismiss: { showFilterPopover = false }
                )
            }
        }
    }

    func customHeaderCell(field: JobBoardField, key: String, canMoveLeft: Bool, canMoveRight: Bool) -> some View {
        let hasColFilter = activeFilters.contains { $0.column == key }
        return headerCell(field.name, icon: field.fieldKind.icon, colKey: key, sortKey: key)
        .help("点击漏斗可筛选；拖拽右边缘可调列宽；右键可排序、筛选、移动或编辑字段「\(field.name)」")
        .contextMenu {
            Button { columnFilterTarget = key } label: { Label("按此列筛选…", systemImage: "line.3.horizontal.decrease") }
            if hasColFilter {
                Button("清除此列筛选") { removeFilters(forColumn: key) }
            }
            Divider()
            Button { setSort(key, ascending: true) } label: { Label("升序排列", systemImage: "arrow.up") }
            Button { setSort(key, ascending: false) } label: { Label("降序排列", systemImage: "arrow.down") }
            if sortKey == key {
                Button("取消排序") { setSort("updated", ascending: false) }
            }
            if canMoveLeft || canMoveRight {
                Divider()
                if canMoveLeft { Button { moveColumn(key, delta: -1) } label: { Label("向左移动此列", systemImage: "arrow.left") } }
                if canMoveRight { Button { moveColumn(key, delta: 1) } label: { Label("向右移动此列", systemImage: "arrow.right") } }
            }
            if board.columnWidths?[key] != nil {
                Button { resetWidth(for: key) } label: { Label("重置此列宽度", systemImage: "arrow.left.and.right") }
            }
            Divider()
            Button { fieldEditorTarget = field } label: { Label("编辑字段…", systemImage: "pencil") }
            Button(role: .destructive) {
                var next = store.jobBoard
                next.customFields.removeAll { $0.id == field.id }
                if next.sortKey == key {
                    next.sortKey = nil
                    next.sortAscending = nil
                }
                if var flts = next.filters {
                    flts.removeAll { $0.column == key }
                    next.filters = flts.isEmpty ? nil : flts
                }
                store.saveJobBoard(next)
            } label: { Label("删除此字段", systemImage: "trash") }
        }
    }

    func builtInHeaderCell(
        key: String,
        icon: String,
        canHide: Bool = true,
        optionsGroup: String? = nil,
        canMoveLeft: Bool = false,
        canMoveRight: Bool = false
    ) -> some View {
        let defTitle = Self.defaultColumnTitle(for: key)
        let title = board.columnTitle(for: key, fallback: defTitle)
        let hasColFilter = activeFilters.contains { $0.column == key }
        return headerCell(title, icon: icon, colKey: key, sortKey: key)
        .help("点击漏斗可筛选；拖拽右边缘可调列宽；右键可排序、筛选、移动或修改列设置")
        .contextMenu {
            Button { columnFilterTarget = key } label: { Label("按此列筛选…", systemImage: "line.3.horizontal.decrease") }
            if hasColFilter {
                Button("清除此列筛选") { removeFilters(forColumn: key) }
            }
            Divider()
            Button { setSort(key, ascending: true) } label: {
                Label(key == "appliedDate" ? "按时间从早到晚（升序）" : "升序排列", systemImage: "arrow.up")
            }
            Button { setSort(key, ascending: false) } label: {
                Label(key == "appliedDate" ? "按时间从晚到早（降序）" : "降序排列", systemImage: "arrow.down")
            }
            if sortKey == key {
                Button("取消排序（恢复默认）") { setSort("updated", ascending: false) }
            }
            if canMoveLeft || canMoveRight {
                Divider()
                if canMoveLeft { Button { moveColumn(key, delta: -1) } label: { Label("向左移动此列", systemImage: "arrow.left") } }
                if canMoveRight { Button { moveColumn(key, delta: 1) } label: { Label("向右移动此列", systemImage: "arrow.right") } }
            }
            Divider()
            Button {
                renameColumnTarget = JobBoardColumnRenameTarget(id: key, defaultTitle: defTitle, currentTitle: title)
            } label: { Label("重命名此列…", systemImage: "pencil") }
            if let optionsGroup {
                Button {
                    optionsManagerGroup = optionsGroup
                    showOptionsManager = true
                } label: { Label("管理选项与配色…", systemImage: "paintpalette") }
            }
            Button { openCurrentSheetDefaults() } label: { Label("设置当前分表默认值…", systemImage: "slider.horizontal.3") }
            if board.columnWidths?[key] != nil {
                Button { resetWidth(for: key) } label: { Label("重置此列宽度", systemImage: "arrow.left.and.right") }
            }
            if canHide {
                Divider()
                Button { hideColumn(key) } label: { Label("隐藏此列", systemImage: "eye.slash") }
            }
        }
    }

    func headerCell(_ title: String, icon: String?, colKey: String, align: Alignment = .leading, sortKey cellSortKey: String?) -> some View {
        let isSorted = cellSortKey != nil && sortKey == cellSortKey
        let colFilter = activeFilters.first { $0.column == colKey }
        let isFiltered = colFilter != nil
        let showFunnel = isFiltered || hoveringHeaderKey == colKey || columnFilterTarget == colKey
        let w = width(for: colKey)
        return HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 10.5))
                    .foregroundStyle((isSorted || isFiltered) ? DQStyle.accent : DQStyle.secondary.opacity(0.85))
            }
            Text(title).font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle((isSorted || isFiltered) ? DQStyle.accent : DQStyle.secondary).lineLimit(1)
            Spacer(minLength: 2)
            if isSorted {
                Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(DQStyle.accent)
            }
            if showFunnel {
                Button {
                    columnFilterTarget = colKey
                } label: {
                    Image(systemName: isFiltered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isFiltered ? DQStyle.accent : DQStyle.secondary.opacity(0.8))
                        .padding(2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isFiltered ? "编辑「\(title)」筛选条件" : "按「\(title)」筛选")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: w, height: 34, alignment: align)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveringHeaderKey = hovering ? colKey : (hoveringHeaderKey == colKey ? nil : hoveringHeaderKey)
        }
        .popover(
            isPresented: Binding(
                get: { columnFilterTarget == colKey },
                set: { if !$0 && columnFilterTarget == colKey { columnFilterTarget = nil } }
            ),
            arrowEdge: .bottom
        ) {
            JobBoardColumnFilterEditor(
                board: board,
                sheetRows: sheetRows,
                initialColumn: colKey,
                existingFilter: colFilter,
                onApply: { next in
                    upsertFilter(next)
                    columnFilterTarget = nil
                },
                onClear: colFilter.map { target in
                    {
                        columnFilterTarget = nil
                        removeFilter(id: target.id)
                    }
                }
            )
            .padding(12)
            .frame(width: 280)
        }
        .overlay(alignment: .trailing) {
            FeishuColumnResizeHandle(
                currentWidth: w,
                onLiveChange: { liveWidths[colKey] = $0 },
                onCommit: { commitWidth($0, for: colKey) },
                onReset: { resetWidth(for: colKey) }
            )
            .offset(x: 3.5)
        }
    }

    var footerAddRow: some View {
        Button {
            selectedID = nil
            inspectorEditing = true
            withAnimation(DQStyle.spring) { showInspector = true }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                Text("新增一条投递记录").font(.system(size: 12, weight: .medium))
                Spacer()
            }
            .foregroundStyle(DQStyle.secondary)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(DQStyle.canvas.opacity(0.3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct JobApplicationTableRow: View {
    let index: Int
    let item: JobApplicationRecord
    let board: JobBoardSchema
    let showSheetDot: Bool
    let orderedKeys: [String]
    let customFieldsByID: [String: JobBoardField]
    let widthFor: (String) -> CGFloat
    let rowDensity: JobBoardRowDensity
    let isSelected: Bool
    let isChecked: Bool
    let hasAnyChecked: Bool
    let onToggleCheck: () -> Void
    let onSelectRow: () -> Void
    let onUpdateStatus: (String) -> Void
    let onUpdateStatusOutcome: (String?) -> Void
    let onUpdateLocation: (String?) -> Void
    let onUpdateChannel: (String?) -> Void
    let onUpdateTextField: (String, String) -> Void
    let onUpdateTimelineDate: (String?, String) -> Void
    let onUpdateCustomField: (String, String?) -> Void
    let onAddOption: (String, JobBoardOption) -> Void
    let onDuplicate: () -> Void
    let onMoveToSheet: (String) -> Void
    let onDelete: () -> Void

    @State private var hovering = false
    @State private var hoveringInspectorButton = false

    var body: some View {
        let sheet = board.sheet(for: board.resolveSheetID(for: item))

        HStack(spacing: 0) {
            cell(width: 40, align: .center) {
                if hovering || isChecked || hasAnyChecked {
                    Button(action: onToggleCheck) {
                        Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                            .font(.system(size: 13))
                            .foregroundStyle(isChecked ? DQStyle.accent : DQStyle.secondary)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("\(index)").font(.system(size: 11)).monospacedDigit().foregroundStyle(DQStyle.secondary)
                }
            }
            cell(width: widthFor("company")) {
                if rowDensity != .compact, let dept = item.department, !dept.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            if showSheetDot, let sheet {
                                Circle().fill(sheet.palette.dot).frame(width: 6, height: 6)
                                    .help("分表：\(sheet.name)")
                            }
                            FeishuInlineTextCell(
                                text: item.company,
                                placeholder: "未填公司",
                                fontSize: 12.5,
                                fontWeight: .semibold,
                                color: DQStyle.ink,
                                lineLimit: 1,
                                fillHeight: false,
                                onCommit: { onUpdateTextField("company", $0) }
                            )
                        }
                        FeishuInlineTextCell(
                            text: dept,
                            placeholder: "部门",
                            fontSize: 10.5,
                            fontWeight: .regular,
                            color: DQStyle.secondary,
                            lineLimit: 1,
                            fillHeight: false,
                            onCommit: { onUpdateTextField("department", $0) }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 5) {
                        if showSheetDot, let sheet {
                            Circle().fill(sheet.palette.dot).frame(width: 6, height: 6)
                                .help("分表：\(sheet.name)")
                        }
                        FeishuInlineTextCell(
                            text: item.company,
                            placeholder: "未填公司",
                            fontSize: 12.5,
                            fontWeight: .semibold,
                            color: DQStyle.ink,
                            lineLimit: 1,
                            onCommit: { onUpdateTextField("company", $0) }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            cell(width: widthFor("role")) {
                FeishuInlineTextCell(
                    text: item.role,
                    placeholder: "未命名岗位",
                    fontSize: 12.5,
                    fontWeight: .medium,
                    color: DQStyle.ink,
                    lineLimit: rowDensity.textLineLimit,
                    onCommit: { onUpdateTextField("role", $0) }
                )
            }
            ForEach(orderedKeys, id: \.self) { key in
                dynamicCell(for: key)
            }
            Button { onSelectRow() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle((isSelected || hoveringInspectorButton) ? DQStyle.accent : DQStyle.secondary)
                    .frame(width: 28, height: 24)
                    .background(
                        (isSelected || hoveringInspectorButton) ? DQStyle.accent.opacity(0.14) : .clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .frame(width: 48, height: rowDensity.rowHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringInspectorButton = $0 }
            .help("打开右侧详情栏")
        }
        .frame(height: rowDensity.rowHeight)
        .background(
            isChecked ? DQStyle.soft.opacity(0.65)
                : (isSelected ? DQStyle.soft.opacity(0.85) : (hovering ? DQStyle.hover.opacity(0.75) : DQStyle.surface))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("查看 / 编辑详情") { onSelectRow() }
                        Menu("修改进度") {
                            let curID = board.resolvedDisplayStatus(for: item).option.id
                            ForEach(board.statusMenuOptions) { opt in
                                Button {
                                    onUpdateStatus(opt.id)
                                } label: {
                                    if curID == opt.id {
                                        Label(opt.label, systemImage: "checkmark")
                                    } else {
                                        Text(opt.label)
                                    }
                                }
                            }
                        }
                        Button("复制此条记录") { onDuplicate() }
            if board.sheets.count > 1 {
                Menu("移动到分表") {
                    ForEach(board.sheets) { s in
                        if s.id != board.resolveSheetID(for: item) {
                            Button(s.name) { onMoveToSheet(s.id) }
                        }
                    }
                }
            }
            if let url = JobBoardSchema.normalizedURL(item.url) {
                Button("在浏览器打开投递链接") { NSWorkspace.shared.open(url) }
            }
            Divider()
            Button("删除记录…", role: .destructive) { onDelete() }
        }
    }

    @ViewBuilder
    func dynamicCell(for key: String) -> some View {
        let colW = widthFor(key)
        if key.hasPrefix("cf:"), let field = customFieldsByID[String(key.dropFirst(3))] {
            let val = item.customFields?[field.id] ?? ""
            cell(width: colW) {
                if field.fieldKind == .select {
                    FeishuOptionCellButton(
                        selectedOption: field.option(for: val),
                        placeholder: "—",
                        options: field.resolvedOptions,
                        allowClear: true,
                        triggerOnDoubleClick: true,
                        fillCell: true,
                        onSelect: { onUpdateCustomField(field.id, $0) },
                        onAddOption: { onAddOption(field.id, $0) }
                    )
                } else if field.fieldKind == .multiSelect {
                    FeishuMultiOptionCellButton(
                        selectedValues: JobBoardSchema.parseMultiValues(val),
                        resolvedSelected: field.resolveMultiOptions(for: val),
                        placeholder: "—",
                        options: field.resolvedOptions,
                        maxWidth: max(48, colW - 24),
                        triggerOnDoubleClick: true,
                        fillCell: true,
                        onChange: { vals in
                            let formatted = JobBoardSchema.formatMultiValues(vals)
                            onUpdateCustomField(field.id, formatted.isEmpty ? nil : formatted)
                        },
                        onAddOption: { onAddOption(field.id, $0) }
                    )
                } else if field.fieldKind == .date {
                    FeishuDateTimePickerButton(
                        value: val,
                        placeholder: "—",
                        defaultIncludeTime: false,
                        allowClear: true,
                        bordered: false,
                        font: .system(size: 11.5),
                        triggerOnDoubleClick: true,
                        fillCell: true,
                        onChange: { onUpdateCustomField(field.id, $0.isEmpty ? nil : $0) }
                    )
                } else if field.fieldKind == .url {
                    FeishuInlineURLCell(
                        rawURL: val,
                        placeholder: "—",
                        onCommit: { onUpdateCustomField(field.id, $0.isEmpty ? nil : $0) }
                    )
                } else {
                    FeishuInlineTextCell(
                        text: val,
                        placeholder: "—",
                        fontSize: 12,
                        fontWeight: .regular,
                        color: DQStyle.ink,
                        lineLimit: rowDensity.textLineLimit,
                        onCommit: { onUpdateCustomField(field.id, $0.isEmpty ? nil : $0) }
                    )
                }
            }
        } else {
            switch key {
            case "status":
                let displayStatus = board.resolvedDisplayStatus(for: item)
                let outcomeCtx = board.editableStatusOutcomeContext(for: item)
                cell(width: colW) {
                    FeishuOptionCellButton(
                        selectedOption: displayStatus.option,
                        dotColor: displayStatus.dotPalette?.dot,
                        placeholder: "进度", options: board.statusMenuOptions,
                        allowClear: false, showStagePickerOnCreate: true,
                        triggerOnDoubleClick: true, fillCell: true,
                        outcomeContext: outcomeCtx,
                        onSelectOutcome: onUpdateStatusOutcome,
                        onSelect: { if let id = $0 { onUpdateStatus(id) } },
                        onAddOption: { onAddOption("status", $0) }
                    )
                }
            case "location":
                cell(width: colW) {
                    FeishuMultiOptionCellButton(
                        selectedValues: JobBoardSchema.parseMultiValues(item.location),
                        resolvedSelected: board.resolveLocationOptions(for: item.location),
                        placeholder: "—",
                        options: board.resolvedLocationOptions,
                        maxWidth: max(48, colW - 24),
                        triggerOnDoubleClick: true,
                        fillCell: true,
                        onChange: { vals in
                            let formatted = JobBoardSchema.formatMultiValues(vals)
                            onUpdateLocation(formatted.isEmpty ? nil : formatted)
                        },
                        onAddOption: { onAddOption("location", $0) }
                    )
                }
            case "channel":
                let channelOpt = board.resolveChannelOption(for: item.channel)
                cell(width: colW) {
                    FeishuOptionCellButton(
                        selectedOption: channelOpt, placeholder: "—", options: board.channelOptions,
                        allowClear: true,
                        triggerOnDoubleClick: true, fillCell: true,
                        onSelect: onUpdateChannel,
                        onAddOption: { onAddOption("channel", $0) }
                    )
                }
            case "appliedDate":
                let info = board.resolveTimelineColumnDisplay(for: item)
                cell(width: colW) {
                    FeishuTimelineDateCell(
                        info: info,
                        allowClear: info.targetTimelineEntryID == nil,
                        onCommit: { onUpdateTimelineDate(info.targetTimelineEntryID, $0) }
                    )
                }
            case "url":
                cell(width: colW) {
                    FeishuInlineURLCell(
                        rawURL: item.url ?? "",
                        placeholder: "—",
                        onCommit: { onUpdateTextField("url", $0) }
                    )
                }
            case "notes":
                cell(width: colW) {
                    FeishuInlineTextCell(
                        text: item.notes ?? "",
                        placeholder: "—",
                        fontSize: 11.5,
                        fontWeight: .regular,
                        color: DQStyle.secondary,
                        lineLimit: rowDensity.textLineLimit,
                        onCommit: { onUpdateTextField("notes", $0) }
                    )
                }
            default:
                EmptyView()
            }
        }
    }

    func cell<Content: View>(width: CGFloat, align: Alignment = .leading, trailingBorder: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 10)
            .frame(width: width, height: rowDensity.rowHeight, alignment: align)
            .overlay(alignment: .trailing) {
                if trailingBorder { Rectangle().fill(DQStyle.line.opacity(0.5)).frame(width: 1) }
            }
    }
}
