import AppKit
import SwiftUI

/// Manages multiple independent, freely movable native macOS windows for individual sticky notes.
@MainActor
final class QuickNoteWindowManager: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var openNoteIDs: Set<UUID> = []
    @Published private(set) var pinnedNoteIDs: Set<UUID> = []

    private var windows: [UUID: NSWindow] = [:]
    private var cascadeOffset: CGFloat = 0

    func isOpen(_ noteID: UUID) -> Bool {
        openNoteIDs.contains(noteID)
    }

    func isPinned(_ noteID: UUID) -> Bool {
        pinnedNoteIDs.contains(noteID)
    }

    func openWindow(
        for noteID: UUID,
        noteStore: QuickNoteStore,
        interview: InterviewStore,
        quota: QuotaStore
    ) {
        if let existing = windows[noteID] {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let initialSize = NSSize(width: 400, height: 390)
        let origin = nextWindowOrigin(size: initialSize)
        let window = NSWindow(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 320, height: 260)
        window.title = noteStore.note(id: noteID)?.displayTitle ?? "便签"
        window.delegate = self

        let content = QuickNoteFloatingWindowView(
            noteID: noteID,
            windowManager: self
        )
        .environmentObject(noteStore)
        .environmentObject(interview)
        .environmentObject(quota)
        .tint(DQStyle.accent)
        .foregroundStyle(DQStyle.ink)

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        window.contentView = hosting
        windows[noteID] = window
        openNoteIDs.insert(noteID)
        window.makeKeyAndOrderFront(nil)
    }

    @discardableResult
    func createAndOpenWindow(
        dayKey: String? = nil,
        noteStore: QuickNoteStore,
        interview: InterviewStore,
        quota: QuotaStore
    ) -> QuickNote {
        let note = noteStore.createNote(dayKey: dayKey)
        openWindow(for: note.id, noteStore: noteStore, interview: interview, quota: quota)
        return note
    }

    func closeWindow(for noteID: UUID) {
        guard let window = windows.removeValue(forKey: noteID) else { return }
        openNoteIDs.remove(noteID)
        pinnedNoteIDs.remove(noteID)
        window.delegate = nil
        window.close()
    }

    func togglePin(for noteID: UUID) {
        guard let window = windows[noteID] else { return }
        if pinnedNoteIDs.contains(noteID) {
            pinnedNoteIDs.remove(noteID)
            window.level = .normal
        } else {
            pinnedNoteIDs.insert(noteID)
            window.level = .floating
        }
    }

    func updateWindowTitle(for noteID: UUID, title: String) {
        windows[noteID]?.title = title
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow,
              let match = windows.first(where: { $0.value === closed })?.key else { return }
        windows.removeValue(forKey: match)
        openNoteIDs.remove(match)
        pinnedNoteIDs.remove(match)
    }

    private func nextWindowOrigin(size: NSSize) -> NSPoint {
        let visible = (NSApp?.keyWindow?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let baseX = visible.midX - size.width / 2 + 120 + cascadeOffset
        let baseY = visible.midY - size.height / 2 + 40 - cascadeOffset
        cascadeOffset = (cascadeOffset + 28).truncatingRemainder(dividingBy: 140)
        let x = min(max(baseX, visible.minX + 24), visible.maxX - size.width - 24)
        let y = min(max(baseY, visible.minY + 24), visible.maxY - size.height - 24)
        return NSPoint(x: x, y: y)
    }
}

private struct QuickNoteFloatingWindowView: View {
    let noteID: UUID
    @ObservedObject var windowManager: QuickNoteWindowManager
    @EnvironmentObject private var noteStore: QuickNoteStore
    @EnvironmentObject private var interview: InterviewStore
    @EnvironmentObject private var quota: QuotaStore
    @State private var showAgentPrompt = false
    @State private var confirmDelete = false

    private var note: QuickNote? { noteStore.note(id: noteID) }
    private var pinned: Bool { windowManager.isPinned(noteID) }

    var body: some View {
        Group {
            if let note {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Spacer().frame(width: 66)
                        Text(note.dayKey)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(DQStyle.track, in: Capsule())
                        Spacer(minLength: 4)
                        Button {
                            showAgentPrompt = true
                        } label: {
                            Label("问 Agent", systemImage: "sparkles")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .help("生成提示词向外部 Agent 提问这条便签")

                        Button {
                            windowManager.togglePin(for: noteID)
                        } label: {
                            Image(systemName: pinned ? "pin.fill" : "pin")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(pinned ? DQStyle.accent : DQStyle.secondary)
                        }
                        .buttonStyle(DQIconButtonStyle(active: pinned))
                        .help(pinned ? "取消窗口置顶" : "窗口置顶（浮在最前）")

                        Button {
                            if note.isEmpty {
                                windowManager.closeWindow(for: noteID)
                                noteStore.deleteNote(id: noteID)
                            } else {
                                confirmDelete = true
                            }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11.5))
                                .foregroundStyle(DQStyle.secondary)
                        }
                        .buttonStyle(DQIconButtonStyle())
                        .help("删除这条便签")
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 9)
                    .padding(.bottom, 8)
                    .background(DQStyle.surface)

                    Rectangle().fill(DQStyle.line).frame(height: 1)

                    VStack(alignment: .leading, spacing: 8) {
                        TextField(
                            "便签标题",
                            text: Binding(
                                get: { noteStore.note(id: noteID)?.title ?? "" },
                                set: { newValue in
                                    noteStore.updateNote(id: noteID, title: newValue)
                                    windowManager.updateWindowTitle(
                                        for: noteID,
                                        title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                                    )
                                }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.top, 12)

                        Divider().padding(.horizontal, 14)

                        TextEditor(
                            text: Binding(
                                get: { noteStore.note(id: noteID)?.content ?? "" },
                                set: { newValue in
                                    noteStore.updateNote(id: noteID, content: newValue)
                                    windowManager.updateWindowTitle(
                                        for: noteID,
                                        title: noteStore.note(id: noteID)?.displayTitle ?? "便签"
                                    )
                                }
                            )
                        )
                        .font(.system(size: 13))
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 10)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DQStyle.canvas)
                }
                .confirmationDialog("删除这条便签？", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("删除", role: .destructive) {
                        windowManager.closeWindow(for: noteID)
                        noteStore.deleteNote(id: noteID)
                    }
                } message: {
                    Text("删除后不可恢复。")
                }
                .sheet(isPresented: $showAgentPrompt) {
                    QuickNoteAgentPromptSheet(
                        noteStore: noteStore,
                        interview: interview,
                        initialScope: .single(noteID),
                        preselectedNoteIDs: [noteID]
                    )
                }
            } else {
                InterviewEmptyState(icon: "note.text", title: "该便签已删除", detail: "可以关闭此窗口。")
                    .background(DQStyle.canvas)
            }
        }
        .onDisappear {
            noteStore.flushPendingSave()
        }
    }
}
