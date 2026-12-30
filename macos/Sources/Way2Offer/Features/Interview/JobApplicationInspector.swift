import AppKit
import SwiftUI

struct JobApplicationInspector: View {
    @ObservedObject var store: InterviewStore
    let board: JobBoardSchema
    let item: JobApplicationRecord?
    let activeSheetID: String?
    var isFilteredOut: Bool = false
    @Binding var isEditing: Bool
    var onClearFilters: (() -> Void)? = nil
    let onSaved: (JobApplicationRecord) -> Void
    let onDelete: (JobApplicationRecord) -> Void
    let onClose: () -> Void
    let openJobDescription: (String) -> Void
    let openPersonalInterview: (String) -> Void

    @State private var draftSheetId = ""
    @State private var draftCompany = ""
    @State private var draftDepartment = ""
    @State private var draftRole = ""
    @State private var draftLocation = ""
    @State private var draftChannel = ""
    @State private var draftStatus = "applied"
    @State private var draftAppliedDate = ""
    @State private var draftNextInterviewDate = ""
    @State private var draftURL = ""
    @State private var draftNotes = ""
    @State private var draftJDID = ""
    @State private var draftCustomFields: [String: String] = [:]
    @State private var draftTimeline: [JobApplicationTimelineEntry] = []
    @State private var tlDate = InterviewClock.day()
    @State private var tlLabel = ""
    @State private var tlStatusID = ""
    @State private var tlOutcome = ""
    @State private var tlPersonalInterviewID = ""
    @State private var localError: String?

    private var visibleCustomFields: [JobBoardField] {
        board.visibleCustomFields(for: draftSheetId.isEmpty ? activeSheetID : draftSheetId)
    }

    private func linkedJD(for rec: JobApplicationRecord) -> InterviewJobDescription? {
        guard let jid = rec.jdId, !jid.isEmpty else { return nil }
        return store.jobDescriptions.first { $0.id == jid }
    }

    var body: some View {
        Group {
            if isEditing || item == nil {
                editorBody
            } else if let rec = item {
                viewerBody(rec)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DQStyle.surface)
        .overlay(alignment: .leading) {
            Rectangle().fill(DQStyle.line).frame(width: 1)
        }
        .onAppear { syncDraft() }
        .onChange(of: item?.id) { _, _ in syncDraft() }
        .onChange(of: isEditing) { _, editing in if editing { syncDraft() } }
    }

    private func syncDraft() {
        localError = nil
        if let rec = item {
            draftSheetId = board.resolveSheetID(for: rec)
            draftCompany = rec.company
            draftDepartment = rec.department ?? ""
            draftRole = rec.role
            draftLocation = rec.location ?? ""
            draftChannel = rec.channel ?? ""
            draftStatus = board.resolveStatusOption(for: rec.status).id
            draftAppliedDate = rec.appliedDate ?? ""
            draftNextInterviewDate = rec.nextInterviewDate ?? ""
            draftURL = rec.url ?? ""
            draftNotes = rec.notes ?? ""
            draftJDID = rec.jdId ?? ""
            draftCustomFields = rec.customFields ?? [:]
            draftTimeline = board.sortTimeline(rec.timeline ?? [])
            tlDate = InterviewClock.day()
            tlLabel = ""
            tlStatusID = ""
            tlOutcome = ""
            tlPersonalInterviewID = ""
        } else {
            let sheet = board.sheet(for: activeSheetID) ?? board.sheets.first
            draftSheetId = sheet?.id ?? ""
            draftCompany = ""
            draftDepartment = sheet?.defaultValue(for: "department") ?? ""
            draftRole = ""
            draftLocation = sheet?.defaultValue(for: "location") ?? ""
            draftChannel = sheet?.defaultValue(for: "channel") ?? ""
            let defSt = sheet?.defaultValue(for: "status") ?? ""
            draftStatus = defSt.isEmpty ? (board.statusOptions.first { $0.id == "applied" }?.id ?? board.statusOptions.first?.id ?? "applied") : defSt
            draftAppliedDate = sheet?.defaultValue(for: "appliedDate") ?? InterviewClock.day()
            draftNextInterviewDate = sheet?.defaultValue(for: "nextInterviewDate") ?? ""
            draftURL = sheet?.defaultValue(for: "url") ?? ""
            draftNotes = sheet?.defaultValue(for: "notes") ?? ""
            draftJDID = ""
            var cf: [String: String] = [:]
            for f in board.visibleCustomFields(for: draftSheetId) {
                let resolved = JobBoardSchema.resolveDefaultToken(f.defaultValue)
                if !resolved.isEmpty { cf[f.id] = resolved }
            }
            draftCustomFields = cf
            draftTimeline = []
            tlDate = draftAppliedDate.isEmpty ? InterviewClock.day() : draftAppliedDate
            tlLabel = ""
            tlStatusID = ""
            tlOutcome = ""
            tlPersonalInterviewID = ""
        }
    }
}

private extension JobApplicationInspector {
    func viewerBody(_ rec: JobApplicationRecord) -> some View {
        let displayStatus = board.resolvedDisplayStatus(for: rec)
        let channelOpt = board.resolveChannelOption(for: rec.channel)
        let sheet = board.sheet(for: board.resolveSheetID(for: rec))
        let customCols = board.visibleCustomFields(for: sheet?.id)
        let linked = linkedJD(for: rec)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(rec.company.isEmpty ? "未填公司" : rec.company)
                            .font(.system(size: 16.5, weight: .semibold)).lineLimit(1)
                        if let dept = rec.department, !dept.isEmpty {
                            Text(dept)
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(DQStyle.canvas, in: Capsule())
                        }
                    }
                    Text(rec.role.isEmpty ? "未命名岗位" : rec.role)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(DQStyle.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                Button { isEditing = true } label: { Image(systemName: "pencil") }
                    .buttonStyle(DQIconButtonStyle()).help("编辑")
                Button { onDelete(rec) } label: { Image(systemName: "trash") }
                    .buttonStyle(DQIconButtonStyle()).help("删除")
                Button { onClose() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle()).help("收起")
            }
            .padding(14)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isFilteredOut {
                        HStack(spacing: 6) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DQStyle.secondary)
                            Text("当前记录已被表格筛选条件隐藏")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DQStyle.secondary)
                            Spacer(minLength: 4)
                            if let onClearFilters {
                                Button("显示全部") { onClearFilters() }
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent)
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(DQStyle.soft.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        propRow("进度状态") {
                            FeishuOptionCellButton(
                                selectedOption: displayStatus.option,
                                dotColor: displayStatus.dotPalette?.dot,
                                placeholder: "选择进度", options: board.statusMenuOptions,
                                allowClear: false, showStagePickerOnCreate: true,
                                outcomeContext: board.editableStatusOutcomeContext(for: rec),
                                onSelectOutcome: { store.updateJobApplicationStatusOutcome(id: rec.id, outcome: $0) },
                                onSelect: { if let id = $0 { store.updateJobApplicationRecordStatus(id: rec.id, statusID: id) } },
                                onAddOption: { opt in
                                    var next = store.jobBoard
                                    next.statusOptions.append(opt)
                                    store.saveJobBoard(next)
                                }
                            )
                        }
                        if let sheet {
                            propRow("所属分表") { FeishuOptionPill(label: sheet.name, palette: sheet.palette, compact: true) }
                        }
                        if let channelOpt {
                            propRow("投递来源") { FeishuOptionPill(label: channelOpt.label, palette: channelOpt.palette, compact: true) }
                        }
                        propRow("工作地点") {
                            FeishuMultiOptionCellButton(
                                selectedValues: JobBoardSchema.parseMultiValues(rec.location),
                                resolvedSelected: board.resolveLocationOptions(for: rec.location),
                                placeholder: "点击添加地点",
                                options: board.resolvedLocationOptions,
                                maxWidth: nil,
                                onChange: { vals in
                                    let formatted = JobBoardSchema.formatMultiValues(vals)
                                    store.mutateJobApplicationRecord(id: rec.id) { $0.location = formatted.isEmpty ? nil : formatted }
                                },
                                onAddOption: { addLocationOption($0) }
                            )
                        }
                        if (rec.timeline ?? []).isEmpty {
                            if let applied = rec.appliedDate, !applied.isEmpty {
                                propRow("投递时间") { Text(applied).font(.system(size: 12.5)).monospacedDigit() }
                            }
                            if let nextDate = rec.nextInterviewDate, !nextDate.isEmpty {
                                propRow("笔面试时间") {
                                    Text(nextDate).font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                                        .foregroundStyle(JobBoardPalette.orange.fg)
                                }
                            }
                        }
                        if let rawURL = rec.url, !rawURL.isEmpty {
                            propRow("投递链接") { FeishuLinkPill(rawURL: rawURL, compact: false) }
                        }
                        ForEach(customCols) { col in
                            let val = rec.customFields?[col.id] ?? ""
                            if !val.isEmpty {
                                propRow(col.name) {
                                    if col.fieldKind == .select, let opt = col.option(for: val) {
                                        FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                                    } else if col.fieldKind == .multiSelect {
                                        FeishuMultiOptionPills(options: col.resolveMultiOptions(for: val), maxWidth: nil)
                                    } else if col.fieldKind == .url {
                                        FeishuLinkPill(rawURL: val, compact: false)
                                    } else {
                                        Text(val).font(.system(size: 12.5)).textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                    .padding(12).dqCard(radius: 10)

                    JobApplicationTimelineCard(
                        store: store,
                        board: board,
                        record: rec,
                        openPersonalInterview: openPersonalInterview
                    )

                    if let notes = rec.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel(title: "备注")
                            Text(notes).font(.system(size: 12.5)).lineSpacing(4).textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12).dqCard(radius: 10)
                    }

                    if let linked {
                        LinkedJDCompactCard(title: linked.displayTitle) {
                            openJobDescription(linked.id)
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    func propRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(label).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).frame(width: 66, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }
}

private extension JobApplicationInspector {
    var editorBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(item == nil ? "新增投递记录" : "编辑投递记录")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button {
                    if item == nil { onClose() } else { isEditing = false }
                } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            .padding(14)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.jobDescriptions.isEmpty {
                        fieldBox("关联岗位 JD") {
                            Picker("关联岗位 JD", selection: $draftJDID) {
                                Text("不关联").tag("")
                                ForEach(store.jobDescriptions) { jd in Text(jd.displayTitle).tag(jd.id) }
                            }
                            .labelsHidden().pickerStyle(.menu)
                            .onChange(of: draftJDID) { _, newID in
                                applyJDPrefill(jdID: newID)
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        fieldBox("公司 *") { TextField("如：小米 / 字节", text: $draftCompany).dqInput() }
                        fieldBox("部门") { TextField("如：手机部", text: $draftDepartment).dqInput() }
                    }
                    HStack(alignment: .top, spacing: 8) {
                        fieldBox("岗位 *") { TextField("如：后端开发实习生", text: $draftRole).dqInput() }
                        fieldBox("地点") {
                            FeishuMultiOptionCellButton(
                                selectedValues: JobBoardSchema.parseMultiValues(draftLocation),
                                resolvedSelected: board.resolveLocationOptions(for: draftLocation),
                                placeholder: "选择或新增地点…",
                                options: board.resolvedLocationOptions,
                                maxWidth: nil,
                                bordered: true,
                                onChange: { draftLocation = JobBoardSchema.formatMultiValues($0) },
                                onAddOption: { addLocationOption($0) }
                            )
                        }
                    }
                    HStack(spacing: 8) {
                        fieldBox("所属分表") {
                            Picker("分表", selection: $draftSheetId) {
                                ForEach(board.sheets) { s in Text(s.name).tag(s.id) }
                            }.labelsHidden().pickerStyle(.menu)
                        }
                        fieldBox("投递来源") {
                            Picker("来源", selection: $draftChannel) {
                                Text("未设置").tag("")
                                ForEach(board.channelOptions) { o in Text(o.label).tag(o.id) }
                            }.labelsHidden().pickerStyle(.menu)
                        }
                    }
                    fieldBox("网申 / 进度链接") {
                        HStack(spacing: 6) {
                            TextField(text: $draftURL, prompt: Text(verbatim: "https://jobs.mi.com/...")) { EmptyView() }.dqInput()
                            if let target = JobBoardSchema.normalizedURL(draftURL) {
                                Button { NSWorkspace.shared.open(target) } label: { Image(systemName: "arrow.up.right.square") }
                                    .buttonStyle(DQIconButtonStyle()).help("打开测试")
                            }
                        }
                    }
                    fieldBox("备注") { TextField("内推人、岗位亮点或薪资沟通…", text: $draftNotes).dqInput() }

                    draftTimelineEditorSection

                    if !visibleCustomFields.isEmpty {
                        Divider()
                        FieldLabel(title: "自定义字段")
                        ForEach(visibleCustomFields) { f in customFieldEditorRow(f) }
                    }
                    if let localError { FieldError(message: localError) }
                }
                .padding(14)
            }
            Divider()
            HStack {
                Button("取消") { if item == nil { onClose() } else { isEditing = false } }.buttonStyle(DQButtonStyle())
                Spacer()
                Button { saveDraft() } label: { Label("保存记录", systemImage: "checkmark") }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(12)
        }
    }

    @ViewBuilder
    func customFieldEditorRow(_ f: JobBoardField) -> some View {
        let binding = Binding(
            get: { draftCustomFields[f.id] ?? "" },
            set: { draftCustomFields[f.id] = $0 }
        )
        fieldBox(f.name) {
            if f.fieldKind == .select {
                Picker(f.name, selection: binding) {
                    Text("未设置").tag("")
                    ForEach(f.resolvedOptions) { opt in Text(opt.label).tag(opt.id) }
                }.labelsHidden().pickerStyle(.menu)
            } else if f.fieldKind == .multiSelect {
                FeishuMultiOptionCellButton(
                    selectedValues: JobBoardSchema.parseMultiValues(draftCustomFields[f.id]),
                    resolvedSelected: f.resolveMultiOptions(for: draftCustomFields[f.id]),
                    placeholder: "选择或新增\(f.name)…",
                    options: f.resolvedOptions,
                    maxWidth: nil,
                    bordered: true,
                    onChange: { draftCustomFields[f.id] = JobBoardSchema.formatMultiValues($0) },
                    onAddOption: { addCustomFieldOption(fieldID: f.id, opt: $0) }
                )
            } else if f.fieldKind == .date {
                FeishuDateTimePickerButton(
                    value: draftCustomFields[f.id] ?? "",
                    placeholder: "选择日期 / 时间",
                    defaultIncludeTime: false,
                    bordered: true,
                    onChange: { draftCustomFields[f.id] = $0 }
                )
            } else {
                TextField(f.fieldKind == .url ? "https://..." : "填写\(f.name)…", text: binding).dqInput()
            }
        }
    }

    func addLocationOption(_ opt: JobBoardOption) {
        var next = store.jobBoard
        var list = next.resolvedLocationOptions
        if !list.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
            list.append(opt)
            next.locationOptions = list
            store.saveJobBoard(next)
        }
    }

    func addCustomFieldOption(fieldID: String, opt: JobBoardOption) {
        var next = store.jobBoard
        if let idx = next.customFields.firstIndex(where: { $0.id == fieldID }) {
            var opts = next.customFields[idx].options ?? []
            if !opts.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
                opts.append(opt)
                next.customFields[idx].options = opts
                store.saveJobBoard(next)
            }
        }
    }

    func fieldBox<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    func applyJDPrefill(jdID: String) {
        guard !jdID.isEmpty, let jd = store.jobDescriptions.first(where: { $0.id == jdID }) else { return }
        let extracted = JobBoardSchema.extractPrefill(from: jd)
        if !extracted.company.isEmpty { draftCompany = extracted.company }
        if !extracted.role.isEmpty { draftRole = extracted.role }
        if !extracted.department.isEmpty { draftDepartment = extracted.department }
        if !extracted.location.isEmpty { draftLocation = extracted.location }
        if draftURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !extracted.url.isEmpty {
            draftURL = extracted.url
        }
    }

    func saveDraft() {
        var workingTL = draftTimeline
        let pendingLbl = tlLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pendingLbl.isEmpty {
            let out = JobApplicationTimelineEntry.normalizedOutcome(tlOutcome)
            let sid = tlStatusID.isEmpty ? board.inferStatusID(forLabel: pendingLbl, outcome: out) : tlStatusID
            workingTL.append(JobApplicationTimelineEntry(
                id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
                date: JobBoardSchema.normalizeTimelineDate(tlDate),
                label: pendingLbl,
                statusId: sid,
                outcome: out,
                personalInterviewId: tlPersonalInterviewID.isEmpty ? nil : tlPersonalInterviewID
            ))
        }
        let sortedTL = pendingLbl.isEmpty
            ? board.sortTimeline(workingTL)
            : board.autoPassPrecedingTimelineNodes(workingTL)
        let derivedStatus = board.deriveStatusID(from: sortedTL, fallback: draftStatus)
        let appliedNode = sortedTL.first { $0.statusId == "applied" || $0.label.contains("投递") } ?? sortedTL.first
        let derivedApplied: String = {
            if let d = appliedNode?.date, !d.isEmpty { return String(d.prefix(10)) }
            return draftAppliedDate
        }()
        let derivedNext: String = {
            let statusOpt = board.resolveStatusOption(for: derivedStatus)
            if statusOpt.resolvedStage == .closed || statusOpt.resolvedStage == .offer { return "" }
            if let last = sortedTL.last, last.outcome == nil, last.date.contains(" ") { return last.date }
            return draftNextInterviewDate
        }()
        guard let saved = store.saveJobApplicationRecord(
            existingID: item?.id,
            sheetId: draftSheetId,
            company: draftCompany,
            department: draftDepartment,
            role: draftRole,
            location: draftLocation,
            status: derivedStatus,
            appliedDate: derivedApplied,
            nextInterviewDate: derivedNext,
            channel: draftChannel,
            url: draftURL,
            notes: draftNotes,
            jdId: draftJDID,
            customFields: draftCustomFields,
            timeline: sortedTL
        ) else {
            localError = "请至少填写目标公司或目标岗位。"
            return
        }
        store.notice = item == nil ? "已新增投递：\(saved.displayTitle)" : "已更新投递：\(saved.displayTitle)"
        isEditing = false
        onSaved(saved)
    }

    var draftTimelineEditorSection: some View {
        let selectedOpt = board.statusOptions.first { $0.id == tlStatusID || $0.label == tlLabel }
        let inferredOffer = selectedOpt?.resolvedStage == .offer
            || board.inferStatusID(forLabel: tlLabel, outcome: nil).flatMap({ id in board.statusOptions.first(where: { $0.id == id })?.resolvedStage }) == .offer
        let showOutcome = selectedOpt.map { $0.resolvedStage != .closed && $0.resolvedStage != .planned } ?? true
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("进度与时间线").font(.system(size: 11, weight: .medium)).foregroundStyle(DQStyle.secondary)
                Spacer()
                if !draftTimeline.isEmpty {
                    Text("\(draftTimeline.count) 个节点").font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                }
            }
            if !draftTimeline.isEmpty {
                VStack(spacing: 4) {
                    ForEach(draftTimeline) { entry in
                        let badge = board.resolvedTimelineEntryBadge(entry)
                        let entryStage = board.statusOption(for: entry)?.resolvedStage
                        let allowOutcome = entryStage != .closed && entryStage != .planned
                        HStack(spacing: 6) {
                            Text(JobBoardSchema.shortTimelineDate(entry.date))
                                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(DQStyle.secondary)
                            if allowOutcome {
                                Button {
                                    cycleDraftTimelineOutcome(entry.id)
                                } label: {
                                    FeishuOptionPill(
                                        label: badge.label,
                                        palette: badge.palette,
                                        dotColor: badge.dotPalette?.dot,
                                        compact: true
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("点击切换结果：进行中 / 待结果 / 通过 / 挂 / 已拒绝")
                            } else {
                                FeishuOptionPill(
                                    label: badge.label,
                                    palette: badge.palette,
                                    dotColor: badge.dotPalette?.dot,
                                    compact: true
                                )
                            }
                            if let pid = entry.personalInterviewId,
                               let pi = store.personalInterviews.first(where: { $0.id == pid }) {
                                Text("面经")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DQStyle.accent)
                                    .padding(.horizontal, 5.5).padding(.vertical, 2)
                                    .background(DQStyle.soft, in: Capsule())
                                    .help("已关联：\(pi.displayTitle)")
                            }
                            Spacer(minLength: 2)
                            Button {
                                draftTimeline.removeAll { $0.id == entry.id }
                            } label: { Image(systemName: "xmark").font(.system(size: 9.5)) }
                            .buttonStyle(DQIconButtonStyle())
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
            FeishuWrapLayout(spacing: 5, lineSpacing: 5) {
                ForEach(board.statusOptions) { opt in
                    let active = tlStatusID == opt.id || (tlStatusID.isEmpty && tlLabel == opt.label)
                    Button {
                        tlLabel = opt.label
                        tlStatusID = opt.id
                        if opt.resolvedStage == .closed || opt.resolvedStage == .planned {
                            tlOutcome = ""
                        }
                    } label: {
                        Text(opt.label)
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? opt.palette.fg : DQStyle.secondary)
                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                            .background(active ? opt.palette.bg : DQStyle.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? opt.palette.fg.opacity(0.45) : DQStyle.line, lineWidth: 0.75))
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 6) {
                FeishuDateTimePickerButton(
                    value: tlDate,
                    placeholder: "选择日期",
                    allowClear: false,
                    bordered: true,
                    compact: false,
                    font: .system(size: 12.5),
                    onChange: { tlDate = $0 }
                )
                .frame(width: 132)
                TextField("阶段名称", text: $tlLabel)
                    .onChange(of: tlLabel) { _, val in
                        if let match = board.statusOptions.first(where: { $0.label == val }) {
                            tlStatusID = match.id
                        } else {
                            tlStatusID = ""
                        }
                    }
                    .onSubmit { appendDraftTimelineEntry() }
                    .dqInput()
            }
            if !store.personalInterviews.isEmpty {
                TimelinePersonalInterviewPickerRow(
                    selection: $tlPersonalInterviewID,
                    candidates: sortedPersonalInterviewCandidates(
                        store.personalInterviews,
                        company: draftCompany,
                        jdID: draftJDID
                    )
                )
            }
            HStack(spacing: 6) {
                if showOutcome {
                    TimelineOutcomePicker(selection: $tlOutcome, isOfferStage: inferredOffer)
                }
                Spacer()
                Button("添加") { appendDraftTimelineEntry() }
                    .buttonStyle(DQButtonStyle())
                    .disabled(tlLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 9))
    }

    func appendDraftTimelineEntry() {
        let lbl = tlLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lbl.isEmpty else { return }
        let out = JobApplicationTimelineEntry.normalizedOutcome(tlOutcome)
        let date = JobBoardSchema.normalizeTimelineDate(tlDate)
        let sid = tlStatusID.isEmpty ? board.inferStatusID(forLabel: lbl, outcome: out) : tlStatusID
        let entry = JobApplicationTimelineEntry(
            id: "tl-\(UUID().uuidString.prefix(8).lowercased())",
            date: date,
            label: lbl,
            statusId: sid,
            outcome: out,
            personalInterviewId: tlPersonalInterviewID.isEmpty ? nil : tlPersonalInterviewID
        )
        draftTimeline.append(entry)
        draftTimeline = board.autoPassPrecedingTimelineNodes(draftTimeline)
        tlLabel = ""
        tlStatusID = ""
        tlOutcome = ""
        tlPersonalInterviewID = ""
    }

    func cycleDraftTimelineOutcome(_ id: String) {
        guard let idx = draftTimeline.firstIndex(where: { $0.id == id }) else { return }
        let order = ["", "pending", "pass", "fail", "declined"]
        let cur = draftTimeline[idx].outcome ?? ""
        let nextIdx = ((order.firstIndex(of: cur) ?? 0) + 1) % order.count
        let next = order[nextIdx]
        draftTimeline[idx].outcome = next.isEmpty ? nil : next
    }
}

private struct TimelineOutcomePicker: View {
    @Binding var selection: String
    var isOfferStage: Bool = false

    private var items: [(String, String, JobBoardPalette)] {
        if isOfferStage {
            return [
                ("", "已获Offer", .green),
                ("pending", "待发/审批", .amber),
                ("pass", "已接受", .green),
                ("fail", "审批未过", .red),
                ("declined", "已拒Offer", .gray)
            ]
        }
        return [
            ("", "进行中", .gray),
            ("pending", "待结果", .amber),
            ("pass", "通过", .green),
            ("fail", "挂", .red),
            ("declined", "已拒绝", .gray)
        ]
    }

    var body: some View {
        FeishuWrapLayout(spacing: 4, lineSpacing: 4) {
            ForEach(items, id: \.0) { value, label, pal in
                let active = selection == value
                Button { selection = value } label: {
                    Text(label)
                        .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? pal.fg : DQStyle.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(active ? pal.bg : DQStyle.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(active ? pal.fg.opacity(0.45) : DQStyle.line, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private func sortedPersonalInterviewCandidates(
    _ interviews: [PersonalInterview],
    company: String,
    jdID: String?
) -> [PersonalInterview] {
    let cleanJD = (jdID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanCompany = company.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    func rank(_ pi: PersonalInterview) -> Int {
        if !cleanJD.isEmpty, pi.jdID == cleanJD { return 0 }
        let pc = pi.company.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !cleanCompany.isEmpty, !pc.isEmpty,
           pc == cleanCompany || pc.contains(cleanCompany) || cleanCompany.contains(pc) {
            return 1
        }
        return 2
    }
    return interviews.enumerated().sorted { a, b in
        let ra = rank(a.element)
        let rb = rank(b.element)
        if ra != rb { return ra < rb }
        return a.offset < b.offset
    }.map(\.element)
}

private func personalInterviewPickerTitle(_ pi: PersonalInterview) -> String {
    var parts: [String] = []
    if !pi.date.isEmpty { parts.append(JobBoardSchema.shortTimelineDate(pi.date)) }
    if !pi.company.isEmpty { parts.append(pi.company) }
    if !pi.round.isEmpty { parts.append(pi.round) }
    if parts.isEmpty { parts.append(pi.displayTitle) }
    return "\(parts.joined(separator: " · "))（\(pi.items.count) 题）"
}

private func personalInterviewChipTitle(_ pi: PersonalInterview, recordCompany: String) -> String {
    let rc = recordCompany.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let pc = pi.company.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let sameCompany = !rc.isEmpty && !pc.isEmpty && (pc == rc || pc.contains(rc) || rc.contains(pc))
    let base: String
    if sameCompany && !pi.round.isEmpty {
        base = pi.round
    } else {
        base = pi.displayTitle
    }
    return "面经 · \(base)（\(pi.items.count) 题）"
}

private struct LinkedJDCompactCard: View {
    let title: String
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text("已关联岗位 JD")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DQStyle.secondary)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(hovering ? DQStyle.accent : DQStyle.secondary.opacity(0.8))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(hovering ? DQStyle.accent : DQStyle.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .dqCard(radius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("点击查看岗位 JD")
    }
}

private struct TimelinePersonalInterviewPickerRow: View {
    @Binding var selection: String
    let candidates: [PersonalInterview]

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.text")
                .font(.system(size: 10.5))
                .foregroundStyle(DQStyle.secondary)
            Text("关联面经")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DQStyle.secondary)
            Picker("关联面经", selection: $selection) {
                Text("不关联").tag("")
                ForEach(candidates) { pi in
                    Text(personalInterviewPickerTitle(pi)).tag(pi.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct JobApplicationTimelineCard: View {
    @ObservedObject var store: InterviewStore
    let board: JobBoardSchema
    let record: JobApplicationRecord
    let openPersonalInterview: (String) -> Void

    @State private var newDate = InterviewClock.day()
    @State private var newLabel = ""
    @State private var newStatusID = ""
    @State private var newOutcome = ""
    @State private var newNote = ""
    @State private var newPersonalInterviewID = ""
    @State private var showAddForm = false
    @State private var editingEntryID: String? = nil
    @State private var editDate = ""
    @State private var editLabel = ""
    @State private var editStatusID = ""
    @State private var editOutcome = ""
    @State private var editNote = ""
    @State private var editPersonalInterviewID = ""

    private var personalInterviewCandidates: [PersonalInterview] {
        sortedPersonalInterviewCandidates(store.personalInterviews, company: record.company, jdID: record.jdId)
    }

    private func linkedPersonalInterview(for entry: JobApplicationTimelineEntry) -> PersonalInterview? {
        guard let pid = entry.personalInterviewId, !pid.isEmpty else { return nil }
        return store.personalInterviews.first { $0.id == pid }
    }

    private func submitNewEntry() {
        guard !newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store.addJobApplicationTimelineEntry(
            recordID: record.id,
            rawDate: newDate,
            label: newLabel,
            statusId: newStatusID.isEmpty ? nil : newStatusID,
            outcome: newOutcome.isEmpty ? nil : newOutcome,
            note: newNote,
            personalInterviewId: newPersonalInterviewID.isEmpty ? nil : newPersonalInterviewID
        )
        newLabel = ""
        newStatusID = ""
        newOutcome = ""
        newNote = ""
        newPersonalInterviewID = ""
    }

    var body: some View {
        let entries = board.sortTimeline(record.timeline ?? [])
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                FieldLabel(title: entries.isEmpty ? "进展时间线" : "进展时间线（\(entries.count)）")
                Spacer()
                Button {
                    withAnimation(DQStyle.spring) {
                        showAddForm.toggle()
                        if showAddForm { newDate = InterviewClock.day() }
                    }
                } label: {
                    Label(showAddForm ? "收起" : "加节点", systemImage: showAddForm ? "chevron.up" : "plus")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(DQButtonStyle())
            }

            if entries.isEmpty && !showAddForm {
                Text("暂无节点")
                    .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            } else if !entries.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                        let pal = board.paletteForTimelineEntry(entry)
                        let isLast = idx == entries.count - 1
                        if editingEntryID == entry.id {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    FeishuDateTimePickerButton(
                                        value: editDate,
                                        placeholder: "选择日期",
                                        defaultIncludeTime: false,
                                        allowClear: false,
                                        bordered: true,
                                        compact: false,
                                        font: .system(size: 12.5),
                                        onChange: { editDate = $0 }
                                    )
                                    .frame(width: 132)
                                    TextField("阶段名称", text: $editLabel).dqInput()
                                }
                                TextField("备注", text: $editNote).dqInput()
                                if !personalInterviewCandidates.isEmpty {
                                    TimelinePersonalInterviewPickerRow(
                                        selection: $editPersonalInterviewID,
                                        candidates: personalInterviewCandidates
                                    )
                                }
                                let editIsOffer = board.inferStatusID(forLabel: editLabel, outcome: nil)
                                    .flatMap { id in board.statusOptions.first(where: { $0.id == id })?.resolvedStage } == .offer
                                HStack(spacing: 6) {
                                    TimelineOutcomePicker(selection: $editOutcome, isOfferStage: editIsOffer)
                                    Spacer()
                                    Button("取消") { editingEntryID = nil }.buttonStyle(DQButtonStyle())
                                    Button("保存") {
                                        var updated = entry
                                        if editLabel.trimmingCharacters(in: .whitespacesAndNewlines) != entry.label.trimmingCharacters(in: .whitespacesAndNewlines) {
                                            updated.statusId = nil
                                        }
                                        updated.date = editDate
                                        updated.label = editLabel
                                        updated.outcome = editOutcome.isEmpty ? nil : editOutcome
                                        updated.note = editNote
                                        updated.personalInterviewId = editPersonalInterviewID.isEmpty ? nil : editPersonalInterviewID
                                        store.updateJobApplicationTimelineEntry(recordID: record.id, entry: updated)
                                        editingEntryID = nil
                                    }
                                    .buttonStyle(DQButtonStyle(prominent: true))
                                    .disabled(editLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                            .padding(8)
                            .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                            .padding(.bottom, 6)
                        } else {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(spacing: 0) {
                                    Circle().fill(pal.dot).frame(width: 8, height: 8).padding(.top, 5)
                                    if !isLast {
                                        Rectangle().fill(DQStyle.line).frame(width: 1.5).frame(minHeight: 20, maxHeight: .infinity)
                                    }
                                }
                                .frame(width: 10)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        let badge = board.resolvedTimelineEntryBadge(entry)
                                        let entryStage = board.statusOption(for: entry)?.resolvedStage
                                        let allowQuickOutcome = entryStage != .closed && entryStage != .planned
                                        Text(JobBoardSchema.shortTimelineDate(entry.date))
                                            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                                            .foregroundStyle(DQStyle.secondary)
                                        if allowQuickOutcome {
                                            let outcomeChoices: [(String?, String)] = entryStage == .offer
                                                ? [(nil, "已获Offer"), ("pending", "待发/审批"), ("pass", "已接受"), ("fail", "审批未过"), ("declined", "已拒Offer")]
                                                : [(nil, "进行中"), ("pending", "待结果"), ("pass", "通过"), ("fail", "挂"), ("declined", "已拒绝")]
                                            Menu {
                                                ForEach(outcomeChoices, id: \.1) { val, title in
                                                    Button {
                                                        var updated = entry
                                                        updated.outcome = val
                                                        store.updateJobApplicationTimelineEntry(recordID: record.id, entry: updated)
                                                    } label: {
                                                        if entry.outcome == val {
                                                            Label(title, systemImage: "checkmark")
                                                        } else {
                                                            Text(title)
                                                        }
                                                    }
                                                }
                                            } label: {
                                                FeishuOptionPill(
                                                    label: badge.label,
                                                    palette: badge.palette,
                                                    dotColor: badge.dotPalette?.dot,
                                                    compact: true
                                                )
                                            }
                                            .menuStyle(.borderlessButton)
                                            .menuIndicator(.hidden)
                                            .fixedSize()
                                            .help("点击快捷切换节点结果")
                                        } else {
                                            FeishuOptionPill(
                                                label: badge.label,
                                                palette: badge.palette,
                                                dotColor: badge.dotPalette?.dot,
                                                compact: true
                                            )
                                        }
                                        Spacer(minLength: 2)
                                        Menu {
                                            if personalInterviewCandidates.isEmpty {
                                                Text("暂无可关联的个人面经")
                                            } else {
                                                Button {
                                                    var updated = entry
                                                    updated.personalInterviewId = nil
                                                    store.updateJobApplicationTimelineEntry(recordID: record.id, entry: updated)
                                                } label: {
                                                    if (entry.personalInterviewId ?? "").isEmpty {
                                                        Label("不关联面经", systemImage: "checkmark")
                                                    } else {
                                                        Text("不关联面经")
                                                    }
                                                }
                                                Divider()
                                                ForEach(personalInterviewCandidates) { pi in
                                                    Button {
                                                        var updated = entry
                                                        updated.personalInterviewId = pi.id
                                                        store.updateJobApplicationTimelineEntry(recordID: record.id, entry: updated)
                                                    } label: {
                                                        if entry.personalInterviewId == pi.id {
                                                            Label(personalInterviewPickerTitle(pi), systemImage: "checkmark")
                                                        } else {
                                                            Text(personalInterviewPickerTitle(pi))
                                                        }
                                                    }
                                                }
                                            }
                                        } label: {
                                            Image(systemName: "doc.text")
                                                .font(.system(size: 10))
                                                .foregroundStyle(linkedPersonalInterview(for: entry) != nil ? DQStyle.accent : DQStyle.secondary)
                                                .frame(width: 20, height: 20)
                                        }
                                        .menuStyle(.borderlessButton)
                                        .menuIndicator(.hidden)
                                        .fixedSize()
                                        .help("关联个人面经")
                                        Button {
                                            editingEntryID = entry.id
                                            editDate = entry.date
                                            editLabel = entry.label
                                            editOutcome = entry.outcome ?? ""
                                            editNote = entry.note ?? ""
                                            editPersonalInterviewID = entry.personalInterviewId ?? ""
                                        } label: { Image(systemName: "pencil").font(.system(size: 10)) }
                                        .buttonStyle(DQIconButtonStyle()).help("编辑节点")
                                        Button {
                                            store.deleteJobApplicationTimelineEntry(recordID: record.id, entryID: entry.id)
                                        } label: { Image(systemName: "trash").font(.system(size: 10)) }
                                        .buttonStyle(DQIconButtonStyle()).help("删除节点")
                                    }
                                    if let linkedPI = linkedPersonalInterview(for: entry) {
                                        Button {
                                            openPersonalInterview(linkedPI.id)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "doc.text")
                                                    .font(.system(size: 9.5, weight: .medium))
                                                Text(personalInterviewChipTitle(linkedPI, recordCompany: record.company))
                                                    .font(.system(size: 11, weight: .medium))
                                                    .lineLimit(1)
                                                Image(systemName: "arrow.up.right")
                                                    .font(.system(size: 8.5, weight: .semibold))
                                                    .opacity(0.75)
                                            }
                                            .foregroundStyle(DQStyle.accent)
                                            .padding(.horizontal, 7.5).padding(.vertical, 3)
                                            .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .help("点击查看个人面经：\(linkedPI.displayTitle)")
                                    }
                                    if let note = entry.note, !note.isEmpty {
                                        Text(note).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary).lineSpacing(3)
                                    }
                                }
                                .padding(.bottom, isLast ? 2 : 10)
                            }
                        }
                    }
                }
            }

            if showAddForm {
                let selectedAddOpt = board.statusOptions.first { $0.id == newStatusID || $0.label == newLabel }
                let addIsOffer = selectedAddOpt?.resolvedStage == .offer
                    || board.inferStatusID(forLabel: newLabel, outcome: nil)
                        .flatMap({ id in board.statusOptions.first(where: { $0.id == id })?.resolvedStage }) == .offer
                let showAddOutcome = selectedAddOpt.map { $0.resolvedStage != .closed && $0.resolvedStage != .planned } ?? true
                VStack(alignment: .leading, spacing: 7) {
                    FeishuWrapLayout(spacing: 5, lineSpacing: 5) {
                        ForEach(board.statusOptions) { opt in
                            let active = newStatusID == opt.id || (newStatusID.isEmpty && newLabel == opt.label)
                            Button {
                                newLabel = opt.label
                                newStatusID = opt.id
                                if opt.resolvedStage == .closed || opt.resolvedStage == .planned {
                                    newOutcome = ""
                                }
                            } label: {
                                Text(opt.label).font(.system(size: 11, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? opt.palette.fg : DQStyle.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 3.5)
                                    .background(active ? opt.palette.bg : DQStyle.surface, in: Capsule())
                                    .overlay(Capsule().strokeBorder(active ? opt.palette.fg.opacity(0.45) : DQStyle.line, lineWidth: 0.75))
                            }.buttonStyle(.plain)
                        }
                    }
                    HStack(spacing: 6) {
                        FeishuDateTimePickerButton(
                            value: newDate,
                            placeholder: "选择日期",
                            defaultIncludeTime: false,
                            allowClear: false,
                            bordered: true,
                            compact: false,
                            font: .system(size: 12.5),
                            onChange: { newDate = $0 }
                        )
                        .frame(width: 132)
                        TextField("阶段名称", text: $newLabel)
                            .onChange(of: newLabel) { _, val in
                                if let match = board.statusOptions.first(where: { $0.label == val }) {
                                    newStatusID = match.id
                                } else {
                                    newStatusID = ""
                                }
                            }
                            .onSubmit { submitNewEntry() }
                            .dqInput()
                    }
                    HStack(spacing: 6) {
                        TextField("备注", text: $newNote)
                            .onSubmit { submitNewEntry() }
                            .dqInput()
                    }
                    if !personalInterviewCandidates.isEmpty {
                        TimelinePersonalInterviewPickerRow(
                            selection: $newPersonalInterviewID,
                            candidates: personalInterviewCandidates
                        )
                    }
                    HStack(spacing: 6) {
                        if showAddOutcome {
                            TimelineOutcomePicker(selection: $newOutcome, isOfferStage: addIsOffer)
                        }
                        Spacer()
                        Button("添加") { submitNewEntry() }
                            .buttonStyle(DQButtonStyle(prominent: true))
                            .disabled(newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(9)
                .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).dqCard(radius: 10)
    }
}
