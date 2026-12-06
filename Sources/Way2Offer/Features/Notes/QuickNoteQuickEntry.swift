import SwiftUI

/// Compact top-bar entry placed on every non-Notes module so users can create or open
/// standalone movable sticky-note windows without leaving their current screen.
struct QuickNoteEntryButton: View {
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var noteWindows: QuickNoteWindowManager
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var quota: QuotaStore

    var compact: Bool = false
    @State private var showPopover = false
    @State private var query = ""
    @State private var agentSheetTarget: QuickNotePromptScope?

    private var groups: [QuickNoteDayGroup] {
        noteStore.dayGroups(matching: query)
    }

    var body: some View {
        Button {
            showPopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "note.text")
                    .font(.system(size: 12, weight: .medium))
                if !compact {
                    Text(quota.text("便签", "Notes"))
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
                if !noteWindows.openNoteIDs.isEmpty {
                    Circle()
                        .fill(DQStyle.accent)
                        .frame(width: 6, height: 6)
                }
            }
        }
        .buttonStyle(DQButtonStyle())
        .fixedSize()
        .help(quota.text("打开或新建独立便签窗口（不切换当前页面）", "Open or create a floating note without leaving this page"))
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            popoverBody
        }
        .sheet(isPresented: Binding(
            get: { agentSheetTarget != nil },
            set: { if !$0 { agentSheetTarget = nil } }
        )) {
            if let scope = agentSheetTarget {
                QuickNoteAgentPromptSheet(
                    noteStore: noteStore,
                    interview: interview,
                    initialScope: scope,
                    preselectedNoteIDs: {
                        if case .single(let id) = scope { return [id] }
                        return []
                    }()
                )
            }
        }
    }

    private var popoverBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("快捷便签")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("\(noteStore.notes.count)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Button {
                    showPopover = false
                    noteWindows.createAndOpenWindow(
                        noteStore: noteStore,
                        interview: interview,
                        quota: quota
                    )
                } label: {
                    Label("新建独立窗口", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(DQButtonStyle(prominent: true))

                Button {
                    showPopover = false
                    quota.route = .notes
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 12))
                }
                .buttonStyle(DQIconButtonStyle())
                .help("切换到便签管理页")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.secondary)
                TextField("搜索便签标题、内容或日期", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .dqCard(radius: 7)

            if groups.isEmpty {
                VStack(spacing: 8) {
                    Text(query.isEmpty ? "还没有便签" : "没有匹配的便签")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(DQStyle.secondary)
                    if query.isEmpty {
                        Text("点击右上角「新建独立窗口」随时记录学习疑问，可自由拖拽到任意位置。")
                            .font(.system(size: 11))
                            .foregroundStyle(DQStyle.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(QuickNoteStore.dayDisplayTitle(for: group.dayKey))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(DQStyle.secondary)
                                ForEach(group.notes) { note in
                                    popoverRow(note)
                                }
                            }
                        }
                    }
                    .padding(.trailing, 2)
                }
                .frame(maxHeight: 280)
            }

            if !noteStore.notes.isEmpty {
                Divider()
                HStack {
                    Text("点击任意便签以独立窗口打开")
                        .font(.system(size: 10.5))
                        .foregroundStyle(DQStyle.secondary)
                    Spacer()
                    Button {
                        showPopover = false
                        agentSheetTarget = .all
                    } label: {
                        Label("问外部 Agent", systemImage: "sparkles")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(DQIconButtonStyle())
                }
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(DQStyle.canvas)
    }

    private func popoverRow(_ note: QuickNote) -> some View {
        let isOpen = noteWindows.isOpen(note.id)
        return HStack(spacing: 8) {
            Button {
                showPopover = false
                noteWindows.openWindow(
                    for: note.id,
                    noteStore: noteStore,
                    interview: interview,
                    quota: quota
                )
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(note.displayTitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(DQStyle.ink)
                            .lineLimit(1)
                        if isOpen {
                            Text("已打开")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(DQStyle.accent)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(DQStyle.soft, in: Capsule())
                        }
                    }
                    Text(note.previewText)
                        .font(.system(size: 11))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                showPopover = false
                agentSheetTarget = .single(note.id)
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.accent)
            }
            .buttonStyle(DQIconButtonStyle())
            .help("用这条便签向外部 Agent 提问")
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .dqCard(radius: 8, fill: isOpen ? DQStyle.soft.opacity(0.45) : DQStyle.surface)
    }
}
