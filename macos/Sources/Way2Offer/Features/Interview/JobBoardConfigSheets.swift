import SwiftUI

struct JobBoardSheetEditorSheet: View {
    let board: JobBoardSchema
    let editingSheet: JobBoardSheet?
    let onSave: (JobBoardSheet) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var color = "blue"
    @State private var defStatus = "applied"
    @State private var defAppliedToday = true
    @State private var defAppliedDate = ""
    @State private var defJobType = ""
    @State private var defChannel = ""
    @State private var defLocation = ""
    @State private var defDepartment = ""
    @State private var defURL = ""
    @State private var defNotes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                FormHeading(title: editingSheet == nil ? "新建分表" : "分表与默认值设置")
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "分表名称与标识色")
                        TextField("例如：暑期实习 / 日常实习 / 秋招 / 大厂冲刺", text: $name).dqInput()
                        FeishuColorPickerRow(selectedColor: $color)
                    }
                    .padding(12).dqCard(radius: 10)

                    VStack(alignment: .leading, spacing: 10) {
                        FieldLabel(title: "新建记录默认属性")
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("默认进度").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                Picker("默认进度", selection: $defStatus) {
                                    Text("不预设").tag("")
                                    ForEach(board.statusOptions) { opt in Text(opt.label).tag(opt.id) }
                                }.labelsHidden().pickerStyle(.menu)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("默认来源").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                Picker("默认来源", selection: $defChannel) {
                                    Text("不预设").tag("")
                                    ForEach(board.channelOptions) { opt in Text(opt.label).tag(opt.id) }
                                }.labelsHidden().pickerStyle(.menu)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack(spacing: 10) {
                            Toggle("投递时间自动填入当天", isOn: $defAppliedToday)
                                .toggleStyle(.checkbox).font(.system(size: 12))
                            if !defAppliedToday {
                                FeishuDateTimePickerButton(
                                    value: defAppliedDate,
                                    placeholder: "选择默认日期",
                                    defaultIncludeTime: false,
                                    bordered: true,
                                    onChange: { defAppliedDate = $0 }
                                )
                            }
                        }
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("默认地点").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                TextField("如：北京 / 上海", text: $defLocation).dqInput()
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("默认部门").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                TextField("如：基础架构部", text: $defDepartment).dqInput()
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("默认投递链接").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            TextField("如：https://jobs.mi.com", text: $defURL).dqInput()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("默认备注模板").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            TextField("如：内推人：/ 投递账号：", text: $defNotes).dqInput()
                        }
                    }
                    .padding(12).dqCard(radius: 10)
                }
                .padding(2)
            }
            HStack {
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle())
                Spacer()
                Button("保存分表") { save() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .background(DQStyle.canvas)
        .onAppear(perform: hydrate)
    }

    private func hydrate() {
        guard let sheet = editingSheet else { return }
        name = sheet.name
        color = sheet.color
        let d = sheet.defaults ?? [:]
        defStatus = d["status"] ?? ""
        let rawDate = d["appliedDate"] ?? ""
        defAppliedToday = rawDate == JobBoardSchema.todayToken
        defAppliedDate = defAppliedToday ? "" : rawDate
        defJobType = d["jobType"] ?? sheet.defaultJobType ?? ""
        defChannel = d["channel"] ?? ""
        defLocation = d["location"] ?? ""
        defDepartment = d["department"] ?? ""
        defURL = d["url"] ?? ""
        defNotes = d["notes"] ?? ""
    }

    private func save() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        var defs: [String: String] = [:]
        func put(_ k: String, _ v: String) {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { defs[k] = t }
        }
        put("status", defStatus)
        if defAppliedToday { defs["appliedDate"] = JobBoardSchema.todayToken } else { put("appliedDate", defAppliedDate) }
        put("jobType", defJobType)
        put("channel", defChannel)
        put("location", defLocation)
        put("department", defDepartment)
        put("url", defURL)
        put("notes", defNotes)
        let result = JobBoardSheet(
            id: editingSheet?.id ?? "sheet-\(UUID().uuidString.prefix(8).lowercased())",
            name: cleanName,
            color: color,
            defaultJobType: defJobType.isEmpty ? nil : defJobType,
            defaults: defs.isEmpty ? nil : defs
        )
        onSave(result)
        dismiss()
    }
}

struct JobBoardFieldEditorSheet: View {
    let board: JobBoardSchema
    let activeSheetID: String?
    let editingField: JobBoardField?
    let onSave: (JobBoardField) -> Void
    let onDelete: ((JobBoardField) -> Void)?
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var kind: JobBoardFieldKind = .select
    @State private var scopeSheetID = ""
    @State private var defaultValue = ""
    @State private var dateDefaultToday = false
    @State private var options: [JobBoardOption] = []
    @State private var newOptLabel = ""
    @State private var newOptColor = "blue"
    @State private var draggingFieldOptID: String? = nil
    @State private var fieldDragOffsetY: CGFloat = 0
    @State private var fieldDragAccumY: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                FormHeading(title: editingField == nil ? "新增自定义字段" : "编辑自定义字段")
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "字段名称与类型")
                        TextField("例如：薪资预期 / 面试形式 / 内推码 / 优先级", text: $name).dqInput()
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("字段类型").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                Picker("字段类型", selection: $kind) {
                                    ForEach(JobBoardFieldKind.allCases) { k in
                                        Label(k.title, systemImage: k.icon).tag(k)
                                    }
                                }.labelsHidden().pickerStyle(.menu)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("显示范围").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                                Picker("显示范围", selection: $scopeSheetID) {
                                    Text("所有分表共用").tag("")
                                    ForEach(board.sheets) { s in Text("仅「\(s.name)」").tag(s.id) }
                                }.labelsHidden().pickerStyle(.menu)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(12).dqCard(radius: 10)

                    if kind == .select || kind == .multiSelect {
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel(title: kind == .multiSelect ? "多选标签选项" : "单选标签选项")
                            if !options.isEmpty {
                                let strideY: CGFloat = 39
                                VStack(spacing: 5) {
                                    ForEach(options) { opt in
                                        let isDragging = draggingFieldOptID == opt.id
                                        HStack(spacing: 6) {
                                            Image(systemName: "line.3.horizontal")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(isDragging ? DQStyle.accent : DQStyle.secondary.opacity(0.65))
                                            FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                                            Spacer()
                                            Button {
                                                options.removeAll { $0.id == opt.id }
                                                if kind == .multiSelect {
                                                    let remain = JobBoardSchema.parseMultiValues(defaultValue).filter { $0 != opt.id }
                                                    defaultValue = JobBoardSchema.formatMultiValues(remain)
                                                } else if defaultValue == opt.id {
                                                    defaultValue = ""
                                                }
                                            } label: { Image(systemName: "trash").font(.system(size: 11)) }
                                            .buttonStyle(DQIconButtonStyle())
                                        }
                                        .padding(.horizontal, 8)
                                        .frame(height: 34)
                                        .background(isDragging ? DQStyle.surface : DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
                                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isDragging ? DQStyle.accent.opacity(0.6) : .clear, lineWidth: 1))
                                        .shadow(color: isDragging ? DQStyle.shadow.opacity(2.2) : .clear, radius: 6, y: 3)
                                        .offset(y: isDragging ? fieldDragOffsetY : 0)
                                        .zIndex(isDragging ? 10 : 0)
                                        .contentShape(Rectangle())
                                        .gesture(
                                            DragGesture(minimumDistance: 2, coordinateSpace: .named("fieldOptList"))
                                                .onChanged { value in
                                                    if draggingFieldOptID != opt.id {
                                                        draggingFieldOptID = opt.id
                                                        fieldDragAccumY = 0
                                                    }
                                                    var delta = value.translation.height - fieldDragAccumY
                                                    while delta > strideY * 0.5,
                                                          let idx = options.firstIndex(where: { $0.id == opt.id }),
                                                          idx + 1 < options.count {
                                                        withAnimation(.easeOut(duration: 0.14)) { options.swapAt(idx, idx + 1) }
                                                        fieldDragAccumY += strideY
                                                        delta -= strideY
                                                    }
                                                    while delta < -strideY * 0.5,
                                                          let idx = options.firstIndex(where: { $0.id == opt.id }),
                                                          idx > 0 {
                                                        withAnimation(.easeOut(duration: 0.14)) { options.swapAt(idx, idx - 1) }
                                                        fieldDragAccumY -= strideY
                                                        delta += strideY
                                                    }
                                                    fieldDragOffsetY = delta
                                                }
                                                .onEnded { _ in
                                                    withAnimation(.easeOut(duration: 0.14)) {
                                                        draggingFieldOptID = nil
                                                        fieldDragOffsetY = 0
                                                        fieldDragAccumY = 0
                                                    }
                                                }
                                        )
                                    }
                                }
                                .coordinateSpace(name: "fieldOptList")
                            }
                            HStack(spacing: 6) {
                                TextField("新增选项名…", text: $newOptLabel).dqInput()
                                Button("添加") {
                                    let t = newOptLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !t.isEmpty else { return }
                                    options.append(JobBoardOption(id: t, label: t, color: newOptColor))
                                    newOptLabel = ""
                                }
                                .buttonStyle(DQButtonStyle())
                                .disabled(newOptLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            FeishuColorPickerRow(selectedColor: $newOptColor)
                        }
                        .padding(12).dqCard(radius: 10)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel(title: "默认值")
                        if kind == .select {
                            Picker("默认选项", selection: $defaultValue) {
                                Text("不设默认值").tag("")
                                ForEach(options) { opt in Text(opt.label).tag(opt.id) }
                            }.labelsHidden().pickerStyle(.menu)
                        } else if kind == .multiSelect {
                            if options.isEmpty {
                                Text("暂无选项")
                                    .font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                            } else {
                                let picked = Set(JobBoardSchema.parseMultiValues(defaultValue))
                                FeishuWrapLayout(spacing: 6, lineSpacing: 6) {
                                    ForEach(options) { opt in
                                        let active = picked.contains(opt.id)
                                        Button {
                                            var arr = JobBoardSchema.parseMultiValues(defaultValue)
                                            if active { arr.removeAll { $0 == opt.id } } else { arr.append(opt.id) }
                                            defaultValue = JobBoardSchema.formatMultiValues(arr)
                                        } label: {
                                            FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                                                .opacity(active ? 1 : 0.45)
                                                .overlay(Capsule().strokeBorder(active ? opt.palette.fg : .clear, lineWidth: 1.25))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        } else if kind == .date {
                            Toggle("自动填入当天日期", isOn: $dateDefaultToday).toggleStyle(.checkbox).font(.system(size: 12))
                            if !dateDefaultToday {
                                FeishuDateTimePickerButton(
                                    value: defaultValue,
                                    placeholder: "选择默认日期 / 时间",
                                    defaultIncludeTime: false,
                                    bordered: true,
                                    onChange: { defaultValue = $0 }
                                )
                            }
                        } else {
                            TextField(kind == .url ? "https://..." : "默认值", text: $defaultValue).dqInput()
                        }
                    }
                    .padding(12).dqCard(radius: 10)
                }
                .padding(2)
            }
            HStack {
                if let editingField, let onDelete {
                    Button("删除字段", role: .destructive) {
                        onDelete(editingField)
                        dismiss()
                    }.buttonStyle(DQButtonStyle(destructive: true))
                }
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle())
                Spacer()
                Button("保存字段") { save() }
                    .buttonStyle(DQButtonStyle(prominent: true))
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 500)
        .background(DQStyle.canvas)
        .onAppear(perform: hydrate)
    }

    private func hydrate() {
        if let f = editingField {
            name = f.name
            kind = f.fieldKind
            scopeSheetID = f.sheetId ?? ""
            options = f.resolvedOptions
            let dv = f.defaultValue ?? ""
            dateDefaultToday = dv == JobBoardSchema.todayToken
            defaultValue = dateDefaultToday ? "" : dv
        } else {
            scopeSheetID = activeSheetID ?? ""
        }
    }

    private func save() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let dv: String? = (kind == .date && dateDefaultToday)
            ? JobBoardSchema.todayToken
            : (defaultValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : defaultValue.trimmingCharacters(in: .whitespacesAndNewlines))
        let field = JobBoardField(
            id: editingField?.id ?? "cf-\(UUID().uuidString.prefix(8).lowercased())",
            name: cleanName,
            kind: kind.rawValue,
            sheetId: scopeSheetID.isEmpty ? nil : scopeSheetID,
            defaultValue: dv,
            options: (kind == .select || kind == .multiSelect) ? options : nil
        )
        onSave(field)
        dismiss()
    }
}

struct JobBoardOptionsManagerSheet: View {
    @Binding var board: JobBoardSchema
    var initialGroup: String = "status"
    let onCommit: (JobBoardSchema) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var activeGroup = "status"
    @State private var localOptions: [JobBoardOption] = []
    @State private var newLabel = ""
    @State private var newColor = "blue"
    @State private var newStage = JobBoardStage.inProgress.rawValue
    @State private var draggingOptID: String? = nil
    @State private var dragOffsetY: CGFloat = 0
    @State private var dragAccumY: CGFloat = 0

    private func readOptions(for group: String) -> [JobBoardOption] {
        switch group {
        case "channel": board.channelOptions
        case "location": board.resolvedLocationOptions
        case "jobType": board.jobTypeOptions
        default: board.statusOptions
        }
    }

    private func writeLocalOptionsToBoard() {
        var next = board
        switch activeGroup {
        case "channel": next.channelOptions = localOptions
        case "location": next.locationOptions = localOptions
        case "jobType": next.jobTypeOptions = localOptions
        default: next.statusOptions = localOptions
        }
        board = next
        onCommit(next)
    }

    var body: some View {
        let strideY: CGFloat = 46
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                FormHeading(title: "选项与配色管理")
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            DQSegmented(
                selection: $activeGroup,
                options: [("status", "进度选项"), ("location", "地点选项"), ("channel", "来源选项")],
                fill: true
            )
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(localOptions) { opt in
                        let isDragging = draggingOptID == opt.id
                        HStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(isDragging ? DQStyle.accent : DQStyle.secondary.opacity(0.6))
                                .frame(width: 20, height: 28)
                                .contentShape(Rectangle())
                                .help("按住上下拖拽调整顺序")
                            FeishuOptionPill(label: opt.label, palette: opt.palette, compact: true)
                            if activeGroup == "status" {
                                Text("· \(opt.resolvedStage.title)")
                                    .font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            }
                            Spacer()
                            Menu {
                                ForEach(JobBoardPalette.allCases) { p in
                                    Button(p.label) { updateColor(optID: opt.id, color: p.rawValue) }
                                }
                            } label: {
                                Label("换色", systemImage: "paintpalette").font(.system(size: 11.5))
                            }
                            .menuStyle(.borderlessButton).fixedSize()
                            if localOptions.count > 1 {
                                Button { deleteOption(optID: opt.id) } label: {
                                    Image(systemName: "trash").font(.system(size: 11))
                                }.buttonStyle(DQIconButtonStyle())
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 40)
                        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isDragging ? DQStyle.accent.opacity(0.65) : DQStyle.line, lineWidth: isDragging ? 1.5 : 1)
                        )
                        .shadow(color: isDragging ? DQStyle.shadow.opacity(2.6) : DQStyle.shadow, radius: isDragging ? 8 : 2, y: isDragging ? 4 : 1)
                        .offset(y: isDragging ? dragOffsetY : 0)
                        .zIndex(isDragging ? 10 : 0)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2, coordinateSpace: .named("mgrOptList"))
                                .onChanged { value in
                                    if draggingOptID != opt.id {
                                        draggingOptID = opt.id
                                        dragAccumY = 0
                                    }
                                    var delta = value.translation.height - dragAccumY
                                    while delta > strideY * 0.5,
                                          let idx = localOptions.firstIndex(where: { $0.id == opt.id }),
                                          idx + 1 < localOptions.count {
                                        withAnimation(.easeOut(duration: 0.14)) { localOptions.swapAt(idx, idx + 1) }
                                        dragAccumY += strideY
                                        delta -= strideY
                                    }
                                    while delta < -strideY * 0.5,
                                          let idx = localOptions.firstIndex(where: { $0.id == opt.id }),
                                          idx > 0 {
                                        withAnimation(.easeOut(duration: 0.14)) { localOptions.swapAt(idx, idx - 1) }
                                        dragAccumY -= strideY
                                        delta += strideY
                                    }
                                    dragOffsetY = delta
                                }
                                .onEnded { _ in
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        draggingOptID = nil
                                        dragOffsetY = 0
                                        dragAccumY = 0
                                    }
                                    writeLocalOptionsToBoard()
                                }
                        )
                    }
                }
                .padding(.vertical, 2).padding(.horizontal, 2)
                .coordinateSpace(name: "mgrOptList")
            }
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(title: "新增选项")
                HStack(spacing: 6) {
                    TextField("输入选项名称…", text: $newLabel).dqInput()
                    if activeGroup == "status" {
                        Picker("漏斗归类", selection: $newStage) {
                            ForEach(JobBoardStage.allCases) { s in Text(s.title).tag(s.rawValue) }
                        }.labelsHidden().pickerStyle(.menu).frame(width: 110)
                    }
                    Button("添加") { addOption() }
                        .buttonStyle(DQButtonStyle(prominent: true))
                        .disabled(newLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                FeishuColorPickerRow(selectedColor: $newColor)
            }
            .padding(12).dqCard(radius: 10)
            HStack {
                Spacer()
                Button("完成") { dismiss() }.buttonStyle(DQButtonStyle(prominent: true))
            }
        }
        .padding(20)
        .frame(width: 500, height: 500)
        .background(DQStyle.canvas)
        .onAppear {
            activeGroup = initialGroup
            localOptions = readOptions(for: initialGroup)
        }
        .onChange(of: activeGroup) { _, nextGroup in
            draggingOptID = nil
            dragOffsetY = 0
            dragAccumY = 0
            localOptions = readOptions(for: nextGroup)
        }
    }

    private func updateColor(optID: String, color: String) {
        if let idx = localOptions.firstIndex(where: { $0.id == optID }) {
            localOptions[idx].color = color
            writeLocalOptionsToBoard()
        }
    }

    private func deleteOption(optID: String) {
        localOptions.removeAll { $0.id == optID }
        writeLocalOptionsToBoard()
    }

    private func addOption() {
        let label = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        let id = activeGroup == "status" ? "st-\(UUID().uuidString.prefix(6).lowercased())" : label
        let opt = JobBoardOption(id: id, label: label, color: newColor, stage: activeGroup == "status" ? newStage : nil)
        if !localOptions.contains(where: { $0.id == opt.id || $0.label == opt.label }) {
            localOptions.append(opt)
            writeLocalOptionsToBoard()
        }
        newLabel = ""
    }
}

struct JobBoardColumnRenameTarget: Identifiable {
    let id: String
    let defaultTitle: String
    let currentTitle: String
}

struct JobBoardColumnRenameSheet: View {
    let target: JobBoardColumnRenameTarget
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                FormHeading(title: "重命名字段")
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(DQIconButtonStyle())
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("默认名称：\(target.defaultTitle)").font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
                TextField("输入自定义列名，留空恢复默认", text: $title).dqInput()
            }
            HStack {
                Button("恢复默认") {
                    onSave("")
                    dismiss()
                }.buttonStyle(DQButtonStyle())
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(DQButtonStyle())
                Button("保存") {
                    onSave(title.trimmingCharacters(in: .whitespacesAndNewlines))
                    dismiss()
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(DQStyle.canvas)
        .onAppear { title = target.currentTitle }
    }
}
