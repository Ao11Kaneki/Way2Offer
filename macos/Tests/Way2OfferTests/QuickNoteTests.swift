import AppKit
import Foundation
import Testing
@testable import Way2Offer

@MainActor
struct QuickNoteTests {
    @Test func storeGroupsByDateSearchesAndPersistsAcrossReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("way2offer-notes-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("quick-notes.json")

        let store = QuickNoteStore(storageURL: file)
        let n1 = store.createNote(title: "Redis 缓存穿透", content: "布隆过滤器误判率怎么算？", dayKey: "2026-12-04")
        let n2 = store.createNote(title: "MySQL MVCC", content: "ReadView 何时生成？", dayKey: "2026-12-06")
        let n3 = store.createNote(title: "", content: "只写正文第一行作为标题", dayKey: "2026-12-06")

        let groups = store.dayGroups()
        #expect(groups.map(\.dayKey) == ["2026-12-06", "2026-12-04"])
        #expect(groups[0].notes.count == 2)
        #expect(n3.displayTitle == "只写正文第一行作为标题")

        let filtered = store.dayGroups(matching: "MVCC")
        #expect(filtered.count == 1)
        #expect(filtered[0].notes.map(\.id) == [n2.id])

        store.updateNote(id: n1.id, content: "布隆过滤器 + 空值缓存对比")
        store.flushPendingSave()

        let reloaded = QuickNoteStore(storageURL: file)
        #expect(reloaded.notes.count == 3)
        #expect(reloaded.note(id: n1.id)?.content == "布隆过滤器 + 空值缓存对比")

        reloaded.deleteNotes(ids: [n2.id, n3.id])
        #expect(reloaded.notes.map(\.id) == [n1.id])
    }

    @Test func agentPromptIncludesAllSelectedContextsAndParameters() {
        let notes = [
            QuickNote(title: "线程池拒绝策略", content: "CallerRunsPolicy 在高并发下会不会拖垮 Tomcat 线程？", dayKey: "2026-12-06"),
            QuickNote(title: "Redisson 看门狗机制", content: "", dayKey: "2026-12-05")
        ]
        let config = QuickNoteAgentPromptConfig(
            scopeLabel: "勾选便签",
            targetRole: "Java 后端工程师",
            style: .sourceCodeVerify,
            projects: [
                QuickNoteProjectContext(
                    id: "seckill",
                    name: "高并发秒杀系统",
                    techStack: ["Java", "Redis", "Kafka"],
                    sourceRoot: "/tmp/seckill",
                    docRefs: [("全景架构", "/tmp/docs/seckill.md")]
                )
            ],
            experiences: [
                QuickNoteExperienceContext(
                    id: "exp1",
                    kindTitle: "实习",
                    name: "交易链路优化",
                    meta: "某大厂 · 交易组",
                    techStack: ["Go", "MySQL"],
                    workspaceRoot: "/tmp/work",
                    docRefs: [("实习复盘", "/tmp/docs/exp.md")]
                )
            ],
            knowledgeTopics: ["Java 并发", "Redis"],
            includeAlgorithm: true,
            libraryRootPath: "/tmp/InterviewLibrary",
            numberByNote: true,
            includeFollowUps: true,
            includePitfalls: true,
            suggestBankAdditions: true,
            extraInstruction: "重点结合字节二面视角回答"
        )

        let prompt = QuickNoteAgentPrompt.build(notes: notes, config: config)
        #expect(prompt.contains("Java 后端工程师"))
        #expect(prompt.contains("高并发秒杀系统"))
        #expect(prompt.contains("/tmp/seckill"))
        #expect(prompt.contains("交易链路优化"))
        #expect(prompt.contains("Java 并发、Redis"))
        #expect(prompt.contains("关联算法视角"))
        #expect(prompt.contains("/tmp/InterviewLibrary"))
        #expect(prompt.contains("源码与工程核验"))
        #expect(prompt.contains("面试高频追问"))
        #expect(prompt.contains("题库沉淀建议"))
        #expect(prompt.contains("重点结合字节二面视角回答"))
        #expect(prompt.contains("[便签 1] 线程池拒绝策略（日期：2026-12-06）"))
        #expect(prompt.contains("[便签 2] Redisson 看门狗机制（日期：2026-12-05）"))
        #expect(prompt.contains("仅记录了标题"))
    }

    @Test func windowManagerSupportsMultipleMovableFloatingWindowsAndCollapseToggle() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("way2offer-notewin-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let noteStore = QuickNoteStore(storageURL: dir.appendingPathComponent("notes.json"))
        let interview = InterviewStore(preferences: UserDefaults(suiteName: "QuickNoteTests-\(UUID().uuidString)")!)
        let quota = QuotaStore(storageURL: dir.appendingPathComponent("ws.w2odata"), preferences: nil)
        let manager = QuickNoteWindowManager()

        let a = manager.createAndOpenWindow(noteStore: noteStore, interview: interview, quota: quota)
        let b = manager.createAndOpenWindow(noteStore: noteStore, interview: interview, quota: quota)
        #expect(manager.openNoteIDs == [a.id, b.id])
        #expect(!manager.isCollapsed(a.id))

        manager.toggleCollapse(for: a.id)
        #expect(manager.isCollapsed(a.id))
        manager.toggleCollapse(for: a.id)
        #expect(!manager.isCollapsed(a.id))

        manager.closeWindow(for: a.id)
        manager.closeWindow(for: b.id)
        #expect(manager.openNoteIDs.isEmpty)
    }

    @Test func bodyEditorPreservesIMEMarkedTextAndCaretPosition() {
        var reported: [String] = []
        let coordinator = QuickNoteBodyEditor.Coordinator(
            lastReportedText: "Hello world",
            typingAttributes: [:],
            onTextChange: { reported.append($0) }
        )

        let textView = QuickNoteNSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
        textView.string = "Hello world"
        textView.setSelectedRange(NSRange(location: 5, length: 0))

        // Mid-text cursor stays put when the store echoes back the same content.
        coordinator.applyExternalText("Hello world", to: textView)
        #expect(textView.selectedRange() == NSRange(location: 5, length: 0))

        // Active IME composition (marked text) must neither emit to the store nor be overwritten.
        textView.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(textView.hasMarkedText())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        #expect(reported.isEmpty)

        coordinator.applyExternalText("stale external text", to: textView)
        #expect(textView.hasMarkedText())
        #expect(textView.string == "Hellonihao world")

        // Committing the IME candidate clears marked text and reports the final text once.
        textView.insertText("你好", replacementRange: textView.markedRange())
        #expect(!textView.hasMarkedText())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        #expect(reported == ["Hello你好 world"])

        // Editor views must not trigger window drag when clicking/selecting inside.
        #expect(!textView.mouseDownCanMoveWindow)
        #expect(!QuickNoteScrollView().mouseDownCanMoveWindow)
        #expect(!QuickNoteTitleNSTextField().mouseDownCanMoveWindow)
    }

    @Test func titleFieldSkipsSubmitDuringIMEMarkedText() {
        var submitted = 0
        let coordinator = QuickNoteTitleField.Coordinator(
            lastReportedText: "",
            onTextChange: { _ in },
            onSubmit: { submitted += 1 }
        )

        let field = QuickNoteTitleNSTextField()
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
        editor.setMarkedText("ceshi", selectedRange: NSRange(location: 5, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))

        let handledDuringIME = coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(!handledDuringIME)
        #expect(submitted == 0)

        editor.unmarkText()
        let handledAfterCommit = coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
        #expect(handledAfterCommit)
        #expect(submitted == 1)
    }

    @Test func pinningPersistsPreservesUpdatedAtAndDecodesLegacyNotes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("way2offer-pin-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("quick-notes.json")

        let legacyJSON = """
        {"version":1,"notes":[{"id":"11111111-1111-4111-8111-111111111111","title":"旧便签","content":"内容","dayKey":"2026-12-01","createdAt":"2026-12-01T10:00:00Z","updatedAt":"2026-12-01T10:00:00Z"}]}
        """
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: file)

        let store = QuickNoteStore(storageURL: file)
        #expect(store.notes.count == 1)
        #expect(store.notes[0].pinned == false)
        let originalUpdatedAt = store.notes[0].updatedAt

        let newer = store.createNote(title: "新便签", content: "今日笔记", dayKey: "2026-12-27")
        store.togglePinned(id: store.notes.first { $0.title == "旧便签" }!.id)

        let pinned = store.pinnedNotes()
        #expect(pinned.map(\.title) == ["旧便签"])
        #expect(pinned[0].updatedAt == originalUpdatedAt)
        let unpinnedGroups = store.dayGroups(excludePinned: true)
        #expect(unpinnedGroups.flatMap { $0.notes.map(\.id) } == [newer.id])

        let reloaded = QuickNoteStore(storageURL: file)
        #expect(reloaded.pinnedNotes().map(\.title) == ["旧便签"])
    }

    @Test func bodyEditorSupportsTabIndentAndCodeBlockInsertion() {
        var latest = ""
        let coordinator = QuickNoteBodyEditor.Coordinator(
            lastReportedText: "",
            typingAttributes: [:],
            onTextChange: { latest = $0 }
        )
        let tv = QuickNoteNSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
        tv.delegate = coordinator
        tv.string = "hello"
        tv.setSelectedRange(NSRange(location: 5, length: 0))

        let handledTab = coordinator.textView(tv, doCommandBy: #selector(NSResponder.insertTab(_:)))
        #expect(handledTab)
        #expect(tv.string == "hello  ")

        let bridge = QuickNoteFocusBridge()
        bridge.bodyView = tv
        tv.setSelectedRange(NSRange(location: 7, length: 0))
        bridge.insertCodeBlock()
        #expect(tv.string == "hello  \n```\n\n```")
        #expect(tv.selectedRange().location == 12)
        #expect(latest == "hello  \n```\n\n```")
    }
}
