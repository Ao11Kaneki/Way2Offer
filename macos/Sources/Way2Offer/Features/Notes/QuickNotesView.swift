import SwiftUI

struct QuickNotesView: View {
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var noteWindows: QuickNoteWindowManager
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var quota: QuotaStore

    @State private var search = ""
    @State private var activeNoteID: UUID?
    @State private var checkedNoteIDs: Set<UUID> = []
    @State private var pendingDeleteNote: QuickNote?
    @State private var confirmBatchDelete = false
    @State private var previewMarkdown = false
    @State private var focusBridge = QuickNoteFocusBridge()

    private var pinnedNotes: [QuickNote] {
        noteStore.pinnedNotes(matching: search)
    }

    private var groups: [QuickNoteDayGroup] {
        noteStore.dayGroups(matching: search, filterDayKey: nil, excludePinned: true)
    }

    private var visibleNoteIDs: [UUID] {
        pinnedNotes.map(\.id) + groups.flatMap { $0.notes.map(\.id) }
    }

    private var activeNote: QuickNote? {
        if let activeNoteID, let found = noteStore.note(id: activeNoteID) { return found }
        return pinnedNotes.first ?? groups.first?.notes.first ?? noteStore.notes.first
    }

    private var defaultAgentScope: QuickNotePromptScope {
        checkedNoteIDs.isEmpty ? .all : .selected
    }

    private func openAgentPrompt(_ scope: QuickNotePromptScope) {
        let preselected: Set<UUID> = {
            if case .single(let id) = scope { return [id] }
            return checkedNoteIDs
        }()
        noteWindows.openAgentPromptWindow(
            noteStore: noteStore,
            interview: interview,
            quota: quota,
            initialScope: scope,
            preselectedNoteIDs: preselected
        )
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
                    subtitle: "按日期沉淀学习疑问，支持独立窗口与 Agent 提问",
                    button: "新建第一条便签"
                ) {
                    createNote()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    noteListColumn
                        .frame(width: 264)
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
                self.activeNoteID = pinnedNotes.first?.id ?? groups.first?.notes.first?.id ?? ids.first
            } else if activeNoteID == nil {
                syncActiveSelection()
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
            Text("便签")
                .font(.system(size: 16, weight: .semibold))
                .fixedSize()

            Spacer(minLength: 4)

            Button {
                openAgentPrompt(defaultAgentScope)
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
                createNote()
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
                openAgentPrompt(.selected)
            }
            .buttonStyle(DQButtonStyle())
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
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(DQStyle.secondary)
                TextField("搜索标题、内容或日期", text: $search)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(DQStyle.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .dqCard(radius: 8)
            .padding(.horizontal, 10)
            .padding(.vertical, 10)

            Rectangle().fill(DQStyle.line).frame(height: 1)

            if pinnedNotes.isEmpty && groups.isEmpty {
                InterviewEmptyState(icon: "magnifyingglass", title: "没有匹配的便签", detail: "试试调整搜索词。")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if !pinnedNotes.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(DQStyle.accent)
                                    Text("置顶")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(DQStyle.accent)
                                    Text("\(pinnedNotes.count)")
                                        .font(.system(size: 10.5))
                                        .monospacedDigit()
                                        .foregroundStyle(DQStyle.secondary.opacity(0.75))
                                    Spacer()
                                }
                                .padding(.horizontal, 4)

                                ForEach(pinnedNotes) { note in
                                    noteRow(note, showDate: true)
                                }
                            }
                        }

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
                                        openAgentPrompt(.day(group.dayKey))
                                    } label: {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 10.5))
                                    }
                                    .buttonStyle(DQIconButtonStyle())
                                    .help("用 \(group.dayKey) 当天全部便签问外部 Agent")

                                    Button {
                                        createNote(dayKey: group.dayKey)
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .buttonStyle(DQIconButtonStyle())
                                    .help("在 \(group.dayKey) 新建便签")
                                }
                                .padding(.horizontal, 4)

                                ForEach(group.notes) { note in
                                    noteRow(note, showDate: false)
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func noteRow(_ note: QuickNote, showDate: Bool) -> some View {
        QuickNoteListRow(
            note: note,
            showDate: showDate,
            isSelected: activeNote?.id == note.id,
            isChecked: checkedNoteIDs.contains(note.id),
            isPoppedOut: noteWindows.isOpen(note.id),
            onSelect: { activeNoteID = note.id },
            onToggleCheck: {
                if checkedNoteIDs.contains(note.id) { checkedNoteIDs.remove(note.id) }
                else { checkedNoteIDs.insert(note.id) }
            },
            onTogglePin: { noteStore.togglePinned(id: note.id) },
            onPopOut: {
                noteWindows.openWindow(
                    for: note.id,
                    noteStore: noteStore,
                    interview: interview,
                    quota: quota
                )
            }
        )
        .contextMenu {
            Button(note.pinned ? "取消置顶" : "置顶便签") {
                noteStore.togglePinned(id: note.id)
            }
            Button(noteWindows.isOpen(note.id) ? "前置独立窗口" : "在独立窗口中打开") {
                noteWindows.openWindow(for: note.id, noteStore: noteStore, interview: interview, quota: quota)
            }
            Button("问外部 Agent") {
                openAgentPrompt(.single(note.id))
            }
            Divider()
            Button("删除便签", role: .destructive) {
                if note.isEmpty { deleteNote(note) } else { pendingDeleteNote = note }
            }
        }
    }

    @ViewBuilder
    private var editorColumn: some View {
        if let note = activeNote {
            let noteID = note.id
            let isPoppedOut = noteWindows.isOpen(noteID)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                        Text(QuickNoteStore.dayDisplayTitle(for: note.dayKey))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(DQStyle.track.opacity(0.65), in: Capsule())

                    Spacer(minLength: 4)

                    Button {
                        noteStore.togglePinned(id: noteID)
                    } label: {
                        Label(note.pinned ? "取消置顶" : "置顶", systemImage: note.pinned ? "pin.fill" : "pin")
                            .font(.system(size: 12))
                            .foregroundStyle(note.pinned ? DQStyle.accent : DQStyle.ink)
                            .lineLimit(1)
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
                    .help(note.pinned ? "取消置顶此便签" : "将此便签置顶到列表最上方")

                    Button {
                        if previewMarkdown {
                            previewMarkdown = false
                            DispatchQueue.main.async { focusBridge.insertCodeBlock() }
                        } else {
                            focusBridge.insertCodeBlock()
                        }
                    } label: {
                        Label("代码块", systemImage: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
                    .help("插入 Markdown 代码块（支持 ```语言 与 Tab 缩进）")

                    Button {
                        previewMarkdown.toggle()
                    } label: {
                        Label(previewMarkdown ? "编辑" : "预览", systemImage: previewMarkdown ? "pencil" : "eye")
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .buttonStyle(DQButtonStyle(prominent: previewMarkdown))
                    .fixedSize()
                    .help(previewMarkdown ? "返回 Markdown 编辑" : "预览 Markdown 与代码块高亮效果")

                    Button {
                        noteWindows.openWindow(
                            for: noteID,
                            noteStore: noteStore,
                            interview: interview,
                            quota: quota
                        )
                    } label: {
                        Label(isPoppedOut ? "前置浮窗" : "独立窗口", systemImage: "macwindow")
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
                    .help("在独立可移动窗口中打开此便签，方便边学边记")

                    Button {
                        openAgentPrompt(.single(noteID))
                    } label: {
                        Label("问 Agent", systemImage: "sparkles")
                            .font(.system(size: 12))
                            .lineLimit(1)
                    }
                    .buttonStyle(DQButtonStyle())
                    .fixedSize()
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

                QuickNoteTitleField(
                    placeholder: "便签标题",
                    text: note.title,
                    fontSize: 20,
                    onTextChange: { newValue in
                        noteStore.updateNote(id: noteID, title: newValue)
                        noteWindows.updateWindowTitle(
                            for: noteID,
                            title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                        )
                    },
                    onSubmit: {
                        if previewMarkdown {
                            previewMarkdown = false
                            DispatchQueue.main.async { focusBridge.focusBody() }
                        } else {
                            focusBridge.focusBody()
                        }
                    }
                )
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 10)

                Divider().padding(.horizontal, 22)

                if previewMarkdown {
                    ScrollView {
                        Group {
                            if note.trimmedContent.isEmpty {
                                Text("暂无内容")
                                    .font(.system(size: 14))
                                    .foregroundStyle(DQStyle.secondary.opacity(0.6))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                InterviewMarkdownView(text: note.content, fontSize: 14, libraryRoot: interview.root)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ZStack(alignment: .topLeading) {
                        if note.content.isEmpty {
                            Text("支持 Markdown 语法与 ``` 代码块，随手记录学习想法或待查知识点…")
                                .font(.system(size: 14))
                                .foregroundStyle(DQStyle.secondary.opacity(0.5))
                                .padding(.horizontal, 23)
                                .padding(.top, 12)
                                .allowsHitTesting(false)
                        }
                        QuickNoteBodyEditor(
                            text: note.content,
                            fontSize: 14,
                            lineSpacing: 5,
                            contentInset: NSSize(width: 18, height: 12),
                            focusBridge: focusBridge,
                            onTextChange: { newValue in
                                noteStore.updateNote(id: noteID, content: newValue)
                                noteWindows.updateWindowTitle(
                                    for: noteID,
                                    title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                                )
                            }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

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
                InterviewEmptyState(icon: "note.text", title: "选择或新建一条便签", detail: "")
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
            activeNoteID = pinnedNotes.first?.id ?? groups.first?.notes.first?.id ?? noteStore.notes.first?.id
        }
    }
}

private struct QuickNoteListRow: View {
    let note: QuickNote
    var showDate: Bool = false
    let isSelected: Bool
    let isChecked: Bool
    let isPoppedOut: Bool
    let onSelect: () -> Void
    let onToggleCheck: () -> Void
    let onTogglePin: () -> Void
    let onPopOut: () -> Void
    @State private var hovering = false

    private var timeLabel: String {
        if showDate {
            let shortDay = note.dayKey.count >= 10 ? String(note.dayKey.dropFirst(5)) : note.dayKey
            return shortDay
        }
        return note.updatedAt.formatted(.dateTime.hour().minute())
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onToggleCheck) {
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
                    Text(timeLabel)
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

            HStack(spacing: 2) {
                if note.pinned || hovering {
                    Button(action: onTogglePin) {
                        Image(systemName: note.pinned ? "pin.fill" : "pin")
                            .font(.system(size: 10.5))
                            .foregroundStyle(note.pinned ? DQStyle.accent : DQStyle.secondary)
                    }
                    .buttonStyle(DQIconButtonStyle(active: note.pinned))
                    .help(note.pinned ? "取消置顶" : "置顶此便签")
                }

                Button(action: onPopOut) {
                    Image(systemName: isPoppedOut ? "macwindow" : "macwindow.badge.plus")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(DQIconButtonStyle(active: isPoppedOut))
                .help(isPoppedOut ? "前置已打开的独立窗口" : "弹出独立可移动窗口")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(isSelected ? DQStyle.soft : (hovering ? DQStyle.hover : DQStyle.surface))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(
                    isSelected ? DQStyle.accent.opacity(0.45) : (hovering ? DQStyle.accent.opacity(0.22) : DQStyle.line.opacity(0.8)),
                    lineWidth: 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 9))
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
