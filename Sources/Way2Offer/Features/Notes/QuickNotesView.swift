import SwiftUI

struct QuickNotesView: View {
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var noteWindows: QuickNoteWindowManager
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var quota: QuotaStore

    @State private var search = ""
    @State private var filterDayKey: String = ""
    @State private var activeNoteID: UUID?
    @State private var checkedNoteIDs: Set<UUID> = []
    @State private var agentSheetScope: QuickNotePromptScope?
    @State private var pendingDeleteNote: QuickNote?
    @State private var confirmBatchDelete = false

    private var groups: [QuickNoteDayGroup] {
        noteStore.dayGroups(matching: search, filterDayKey: filterDayKey.isEmpty ? nil : filterDayKey)
    }

    private var visibleNoteIDs: [UUID] {
        groups.flatMap { $0.notes.map(\.id) }
    }

    private var activeNote: QuickNote? {
        if let activeNoteID, let found = noteStore.note(id: activeNoteID) { return found }
        return groups.first?.notes.first ?? noteStore.notes.first
    }

    private var defaultAgentScope: QuickNotePromptScope {
        if !checkedNoteIDs.isEmpty { return .selected }
        if !filterDayKey.isEmpty { return .day(filterDayKey) }
        return .all
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(DQStyle.line).frame(height: 1).padding(.horizontal, 22)
            if !checkedNoteIDs.isEmpty {
                selectionBanner
            }
            if noteStore.notes.isEmpty {
                EmptyState(
                    icon: "note.text",
                    title: "还没有学习便签",
                    subtitle: "随手记录学习卡点、面试疑问或待查资料，按日期沉淀，随时弹出独立窗口或一键向外部 Agent 提问。",
                    button: "新建第一条便签"
                ) {
                    createNote()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    noteListColumn
                        .frame(width: 310)
                        .background(DQStyle.surface.opacity(0.45))
                    Rectangle().fill(DQStyle.line).frame(width: 1)
                    editorColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DQStyle.canvas)
        .onAppear {
            syncActiveSelection()
        }
        .onChange(of: noteStore.notes.map(\.id)) { _, ids in
            let idSet = Set(ids)
            checkedNoteIDs = checkedNoteIDs.intersection(idSet)
            if let activeNoteID, !idSet.contains(activeNoteID) {
                self.activeNoteID = groups.first?.notes.first?.id ?? ids.first
            } else if activeNoteID == nil {
                syncActiveSelection()
            }
            if !filterDayKey.isEmpty, !noteStore.allDayKeys.contains(filterDayKey) {
                filterDayKey = ""
            }
        }
        .sheet(isPresented: Binding(
            get: { agentSheetScope != nil },
            set: { if !$0 { agentSheetScope = nil } }
        )) {
            if let scope = agentSheetScope {
                QuickNoteAgentPromptSheet(
                    noteStore: noteStore,
                    interview: interview,
                    initialScope: scope,
                    preselectedNoteIDs: {
                        if case .single(let id) = scope { return [id] }
                        return checkedNoteIDs
                    }()
                )
            }
        }
        .confirmationDialog(
            "删除这条便签？",
            isPresented: Binding(get: { pendingDeleteNote != nil }, set: { if !$0 { pendingDeleteNote = nil } }),
            titleVisibility: .visible
        ) {
            if let target = pendingDeleteNote {
                Button("删除", role: .destructive) {
                    deleteNote(target)
                    pendingDeleteNote = nil
                }
            }
        } message: {
            Text("删除后不可恢复。")
        }
        .confirmationDialog(
            "删除已勾选的 \(checkedNoteIDs.count) 条便签？",
            isPresented: $confirmBatchDelete,
            titleVisibility: .visible
        ) {
            Button("删除 \(checkedNoteIDs.count) 条", role: .destructive) {
                let ids = checkedNoteIDs
                for id in ids { noteWindows.closeWindow(for: id) }
                noteStore.deleteNotes(ids: ids)
                checkedNoteIDs.removeAll()
            }
        } message: {
            Text("删除后不可恢复。")
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("便签")
                    .font(.system(size: 16, weight: .semibold))
                    .fixedSize()
                Text("共 \(noteStore.notes.count) 条 · 今日 \(noteStore.todayCount()) 条")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.secondary)
                    .fixedSize()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
                TextField("搜索标题、内容或日期", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(DQStyle.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(minWidth: 150, maxWidth: 260, minHeight: 30, maxHeight: 30)
            .dqCard(radius: 8)

            if !noteStore.allDayKeys.isEmpty {
                Picker("日期筛选", selection: $filterDayKey) {
                    Text("全部日期").tag("")
                    ForEach(noteStore.allDayKeys, id: \.self) { key in
                        Text(QuickNoteStore.dayDisplayTitle(for: key)).tag(key)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 145)
            }

            Spacer(minLength: 4)

            Button {
                agentSheetScope = defaultAgentScope
            } label: {
                let label = checkedNoteIDs.isEmpty
                    ? "问外部 Agent"
                    : "问外部 Agent (\(checkedNoteIDs.count))"
                Label(label, systemImage: "sparkles")
            }
            .buttonStyle(DQButtonStyle())
            .fixedSize()
            .disabled(noteStore.notes.isEmpty)
            .help("基于勾选、当日或全部便签生成定制提示词，一键复制到外部 Agent 提问")

            Button {
                createNote(dayKey: filterDayKey.isEmpty ? nil : filterDayKey)
            } label: {
                Label("新建便签", systemImage: "plus")
            }
            .buttonStyle(DQButtonStyle(prominent: true))
            .fixedSize()
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var selectionBanner: some View {
        HStack(spacing: 10) {
            Text("已勾选 \(checkedNoteIDs.count) 条便签")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(DQStyle.accent)
            Spacer()
            Button("全选当前列表") {
                checkedNoteIDs.formUnion(visibleNoteIDs)
            }
            .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(DQStyle.accent)
            Button("清空勾选") {
                checkedNoteIDs.removeAll()
            }
            .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary)
            Button("用已勾选问 Agent") {
                agentSheetScope = .selected
            }
            .buttonStyle(DQButtonStyle(prominent: true))
            Button("批量删除") {
                confirmBatchDelete = true
            }
            .buttonStyle(DQButtonStyle(destructive: true))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
        .background(DQStyle.soft.opacity(0.55))
        .overlay(alignment: .bottom) { Rectangle().fill(DQStyle.line).frame(height: 1) }
    }

    private var noteListColumn: some View {
        Group {
            if groups.isEmpty {
                InterviewEmptyState(icon: "magnifyingglass", title: "没有匹配的便签", detail: "试试调整搜索词或日期筛选。")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(QuickNoteStore.dayDisplayTitle(for: group.dayKey))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(DQStyle.secondary)
                                    Text("\(group.notes.count)")
                                        .font(.system(size: 10.5))
                                        .monospacedDigit()
                                        .foregroundStyle(DQStyle.secondary.opacity(0.75))
                                    Spacer()
                                    Button {
                                        agentSheetScope = .day(group.dayKey)
                                    } label: {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(DQStyle.secondary)
                                    }
                                    .buttonStyle(DQIconButtonStyle())
                                    .help("用 \(group.dayKey) 当天全部便签问外部 Agent")

                                    Button {
                                        createNote(dayKey: group.dayKey)
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(DQStyle.secondary)
                                    }
                                    .buttonStyle(DQIconButtonStyle())
                                    .help("在 \(group.dayKey) 新建便签")
                                }
                                .padding(.horizontal, 4)

                                ForEach(group.notes) { note in
                                    noteRow(note)
                                }
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func noteRow(_ note: QuickNote) -> some View {
        let isSelected = activeNote?.id == note.id
        let isChecked = checkedNoteIDs.contains(note.id)
        let isPoppedOut = noteWindows.isOpen(note.id)

        return HStack(alignment: .top, spacing: 8) {
            Button {
                if isChecked { checkedNoteIDs.remove(note.id) }
                else { checkedNoteIDs.insert(note.id) }
            } label: {
                Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13))
                    .foregroundStyle(isChecked ? DQStyle.accent : DQStyle.secondary.opacity(0.65))
                    .padding(.top, 2)
            }
            .buttonStyle(.plain)
            .help(isChecked ? "取消勾选" : "勾选以便批量向 Agent 提问")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(note.displayTitle)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? DQStyle.accent : DQStyle.ink)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(note.updatedAt.formatted(.dateTime.hour().minute()))
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(DQStyle.secondary)
                }
                Text(note.previewText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                activeNoteID = note.id
            }

            Button {
                noteWindows.openWindow(
                    for: note.id,
                    noteStore: noteStore,
                    interview: interview,
                    quota: quota
                )
            } label: {
                Image(systemName: isPoppedOut ? "macwindow" : "macwindow.badge.plus")
                    .font(.system(size: 11.5))
                    .foregroundStyle(isPoppedOut ? DQStyle.accent : DQStyle.secondary)
            }
            .buttonStyle(DQIconButtonStyle(active: isPoppedOut))
            .help(isPoppedOut ? "前置已打开的独立窗口" : "弹出独立可移动窗口")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(isSelected ? DQStyle.soft : DQStyle.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(isSelected ? DQStyle.accent.opacity(0.45) : DQStyle.line.opacity(0.8), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var editorColumn: some View {
        if let note = activeNote {
            let noteID = note.id
            let isPoppedOut = noteWindows.isOpen(noteID)
            let dayBinding = Binding<Date>(
                get: { QuickNoteStore.date(from: noteStore.note(id: noteID)?.dayKey ?? note.dayKey) ?? Date() },
                set: { newDate in
                    let newKey = QuickNoteStore.dayKey(for: newDate)
                    noteStore.updateNote(id: noteID, dayKey: newKey)
                }
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    DatePicker("", selection: dayBinding, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .frame(width: 118)
                        .help("调整这条便签归属的日期")

                    Spacer(minLength: 4)

                    Button {
                        noteWindows.openWindow(
                            for: noteID,
                            noteStore: noteStore,
                            interview: interview,
                            quota: quota
                        )
                    } label: {
                        Label(isPoppedOut ? "前置独立窗口" : "独立窗口打开", systemImage: "macwindow")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(DQButtonStyle())
                    .help("在独立可移动窗口中打开此便签，方便边学边记")

                    Button {
                        agentSheetScope = .single(noteID)
                    } label: {
                        Label("问 Agent（此条）", systemImage: "sparkles")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(DQButtonStyle())
                    .help("针对当前这条便签生成外部 Agent 提问提示词")

                    Button {
                        if note.isEmpty {
                            deleteNote(note)
                        } else {
                            pendingDeleteNote = note
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("删除当前便签")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(DQStyle.surface.opacity(0.6))

                Rectangle().fill(DQStyle.line).frame(height: 1)

                TextField(
                    "便签标题",
                    text: Binding(
                        get: { noteStore.note(id: noteID)?.title ?? "" },
                        set: { newValue in
                            noteStore.updateNote(id: noteID, title: newValue)
                            noteWindows.updateWindowTitle(
                                for: noteID,
                                title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                            )
                        }
                    )
                )
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .semibold))
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 10)

                Divider().padding(.horizontal, 22)

                TextEditor(
                    text: Binding(
                        get: { noteStore.note(id: noteID)?.content ?? "" },
                        set: { newValue in
                            noteStore.updateNote(id: noteID, content: newValue)
                            noteWindows.updateWindowTitle(
                                for: noteID,
                                title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                            )
                        }
                    )
                )
                .font(.system(size: 14))
                .lineSpacing(5)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle().fill(DQStyle.line).frame(height: 1)
                HStack {
                    Text("创建于 \(note.createdAt.formatted(.dateTime.month().day().hour().minute())) · 更新于 \(note.updatedAt.formatted(.dateTime.hour().minute()))")
                    Spacer()
                    Text("\(note.trimmedContent.count) 字")
                        .monospacedDigit()
                }
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
                .background(DQStyle.surface.opacity(0.45))
            }
            .id(noteID)
        } else {
            VStack(spacing: 14) {
                InterviewEmptyState(icon: "note.text", title: "选择或新建一条便签", detail: "支持在主页面编辑，也可随时弹出独立可移动窗口。")
                HStack(spacing: 10) {
                    Button("新建便签") { createNote() }
                        .buttonStyle(DQButtonStyle(prominent: true))
                    Button("新建独立窗口便签") {
                        let created = noteWindows.createAndOpenWindow(
                            noteStore: noteStore,
                            interview: interview,
                            quota: quota
                        )
                        activeNoteID = created.id
                    }
                    .buttonStyle(DQButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func createNote(dayKey: String? = nil) {
        let note = noteStore.createNote(dayKey: dayKey)
        activeNoteID = note.id
    }

    private func deleteNote(_ note: QuickNote) {
        noteWindows.closeWindow(for: note.id)
        checkedNoteIDs.remove(note.id)
        noteStore.deleteNote(id: note.id)
    }

    private func syncActiveSelection() {
        if activeNoteID == nil {
            activeNoteID = groups.first?.notes.first?.id ?? noteStore.notes.first?.id
        }
    }
}
