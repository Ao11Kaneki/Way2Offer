import AppKit
import SwiftUI

/// Bridges Return-key navigation, code-block insertion, and click-to-edit transitions to a note's body editor.
@MainActor
final class QuickNoteFocusBridge {
    private enum PendingAction { case focus, insertCodeBlock }

    weak var bodyView: NSTextView?
    var onRequestEdit: (() -> Void)?
    private var pendingAction: PendingAction?

    func focusBody() {
        if let bodyView, let window = bodyView.window {
            window.makeFirstResponder(bodyView)
            return
        }
        pendingAction = .focus
        onRequestEdit?()
    }

    func insertCodeBlock() {
        if let tv = bodyView, tv.window != nil || onRequestEdit == nil {
            performInsertCodeBlock(in: tv)
            return
        }
        pendingAction = .insertCodeBlock
        onRequestEdit?()
    }

    func attachBodyView(_ tv: NSTextView) {
        bodyView = tv
        guard let action = pendingAction else { return }
        pendingAction = nil
        DispatchQueue.main.async { [weak self, weak tv] in
            guard let self, let tv else { return }
            if let window = tv.window { window.makeFirstResponder(tv) }
            if action == .insertCodeBlock {
                self.performInsertCodeBlock(in: tv)
            }
        }
    }

    func detachBodyView(_ tv: NSTextView) {
        if bodyView === tv { bodyView = nil }
    }

    private func performInsertCodeBlock(in tv: NSTextView) {
        if let window = tv.window { window.makeFirstResponder(tv) }
        let ns = tv.string as NSString
        let range = tv.selectedRange()
        let safeLoc = min(max(0, range.location), ns.length)
        let safeLen = min(max(0, range.length), ns.length - safeLoc)
        let target = NSRange(location: safeLoc, length: safeLen)
        let selectedText = safeLen > 0 ? ns.substring(with: target) : ""
        let needsLead = safeLoc > 0 && ns.character(at: safeLoc - 1) != 10
        let endLoc = safeLoc + safeLen
        let needsTrail = endLoc < ns.length && ns.character(at: endLoc) != 10
        let prefix = (needsLead ? "\n" : "") + "```\n"
        let suffix = "\n```" + (needsTrail ? "\n" : "")
        let snippet = prefix + selectedText + suffix
        if tv.shouldChangeText(in: target, replacementString: snippet) {
            tv.textStorage?.replaceCharacters(in: target, with: snippet)
            tv.didChangeText()
            let caret = safeLoc + (prefix as NSString).length + (selectedText as NSString).length
            tv.setSelectedRange(NSRange(location: caret, length: 0))
            tv.scrollRangeToVisible(NSRange(location: caret, length: 0))
        }
    }
}

final class QuickNoteTitleNSTextField: NSTextField {
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Native single-line title input that preserves macOS IME marked text and selection
/// when QuickNoteStore publishes updates.
struct QuickNoteTitleField: NSViewRepresentable {
    let placeholder: String
    let text: String
    let fontSize: CGFloat
    let onTextChange: (String) -> Void
    var onSubmit: (() -> Void)? = nil
    @Environment(\.isPaneVisible) private var isPaneVisible

    func makeCoordinator() -> Coordinator {
        Coordinator(lastReportedText: text, onTextChange: onTextChange, onSubmit: onSubmit)
    }

    func makeNSView(context: Context) -> QuickNoteTitleNSTextField {
        let field = QuickNoteTitleNSTextField()
        field.placeholderString = placeholder
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        field.textColor = DQStyle.inkNSColor
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultHigh, for: .vertical)
        field.delegate = context.coordinator
        field.stringValue = text
        AppKitVisibility.sync(field, isVisible: isPaneVisible)
        return field
    }

    func updateNSView(_ field: QuickNoteTitleNSTextField, context: Context) {
        context.coordinator.onTextChange = onTextChange
        context.coordinator.onSubmit = onSubmit
        AppKitVisibility.sync(field, isVisible: isPaneVisible)
        context.coordinator.applyExternalText(text, to: field)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: QuickNoteTitleNSTextField, context: Context) -> CGSize? {
        let intrinsic = nsView.intrinsicContentSize
        return CGSize(width: proposal.width ?? intrinsic.width, height: max(intrinsic.height, fontSize + 8))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onTextChange: (String) -> Void
        var onSubmit: (() -> Void)?
        private var isApplyingExternalText = false
        private(set) var lastReportedText: String

        init(lastReportedText: String, onTextChange: @escaping (String) -> Void, onSubmit: (() -> Void)?) {
            self.lastReportedText = lastReportedText
            self.onTextChange = onTextChange
            self.onSubmit = onSubmit
        }

        func applyExternalText(_ value: String, to field: NSTextField) {
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
            guard field.stringValue != value else {
                lastReportedText = value
                return
            }
            isApplyingExternalText = true
            defer { isApplyingExternalText = false }
            field.stringValue = value
            lastReportedText = value
        }

        func controlTextDidChange(_ obj: Notification) {
            guard !isApplyingExternalText, let field = obj.object as? NSTextField else { return }
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
            commitIfChanged(field.stringValue)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard !isApplyingExternalText, let field = obj.object as? NSTextField else { return }
            commitIfChanged(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)),
                  !textView.hasMarkedText(),
                  let onSubmit else { return false }
            onSubmit()
            return true
        }

        private func commitIfChanged(_ current: String) {
            guard current != lastReportedText else { return }
            lastReportedText = current
            onTextChange(current)
        }
    }
}

final class QuickNoteScrollView: NSScrollView {
    override var mouseDownCanMoveWindow: Bool { false }

    override func layout() {
        super.layout()
        guard let textView = documentView as? NSTextView else { return }
        let size = contentSize
        if size.width > 0, abs(textView.frame.width - size.width) > 0.5 {
            textView.frame.size.width = size.width
        }
        if size.height > 0, abs(textView.minSize.height - size.height) > 0.5 {
            textView.minSize = NSSize(width: 0, height: size.height)
            if textView.frame.height < size.height {
                textView.frame.size.height = size.height
            }
        }
    }
}

/// Lightweight live Markdown & fenced code-block styler for `QuickNoteBodyEditor`.
@MainActor
enum QuickNoteMarkdownStyler {
    static let codeBlockBackground = DQStyle.adaptiveNSColor(light: 0xF3F6FA, dark: 0x1B273B)
    static let codeBlockBorder = DQStyle.adaptiveNSColor(light: 0xDDE5F0, dark: 0x2B3B54)
    private static let fenceColor = DQStyle.adaptiveNSColor(light: 0x64748B, dark: 0x7E93B0)
    private static let inlineCodeColor = DQStyle.adaptiveNSColor(light: 0x1E4E8C, dark: 0x7CC4FA)
    private static let inlineCodeBackground = DQStyle.adaptiveNSColor(light: 0xEDF2F8, dark: 0x22314A)
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"`[^`\n]+`"#, options: [])

    struct Result {
        let fullBlockRanges: [NSRange]
        let codeBodyRanges: [NSRange]
    }

    static func apply(
        to storage: NSMutableAttributedString,
        baseAttributes: [NSAttributedString.Key: Any],
        fontSize: CGFloat
    ) -> Result {
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return Result(fullBlockRanges: [], codeBodyRanges: []) }

        var base = baseAttributes
        if base[.font] == nil { base[.font] = NSFont.systemFont(ofSize: fontSize) }
        if base[.foregroundColor] == nil { base[.foregroundColor] = DQStyle.inkNSColor }
        storage.setAttributes(base, range: fullRange)

        let ns = storage.string as NSString
        let fenceFont = NSFont.monospacedSystemFont(ofSize: max(11, fontSize - 2), weight: .medium)
        let inlineCodeFont = NSFont.monospacedSystemFont(ofSize: max(11.5, fontSize - 1), weight: .regular)

        var fullBlockRanges: [NSRange] = []
        var codeBodyRanges: [NSRange] = []
        var inFence = false
        var fenceChar: Character = "`"
        var fenceCount = 0
        var blockStart = 0
        var codeBodyStart = 0
        var codeBodyEnd = 0
        var pos = 0

        while pos < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: pos, length: 0))
            pos = NSMaxRange(lineRange)
            var contentLen = lineRange.length
            while contentLen > 0 {
                let c = ns.character(at: lineRange.location + contentLen - 1)
                if c == 10 || c == 13 { contentLen -= 1 } else { break }
            }
            let contentRange = NSRange(location: lineRange.location, length: contentLen)
            let trimmed = ns.substring(with: contentRange).trimmingCharacters(in: .whitespaces)

            if !inFence {
                if let fence = parseOpeningFence(trimmed) {
                    inFence = true
                    fenceChar = fence.char
                    fenceCount = fence.count
                    blockStart = lineRange.location
                    codeBodyStart = NSMaxRange(lineRange)
                    codeBodyEnd = codeBodyStart
                    storage.addAttributes([.font: fenceFont, .foregroundColor: fenceColor], range: contentRange)
                    continue
                }
                styleMarkdownLine(
                    in: storage,
                    contentRange: contentRange,
                    trimmed: trimmed,
                    fontSize: fontSize,
                    inlineCodeFont: inlineCodeFont
                )
            } else if isClosingFence(trimmed, char: fenceChar, minCount: fenceCount) {
                if codeBodyEnd > codeBodyStart {
                    let bodyRange = NSRange(location: codeBodyStart, length: codeBodyEnd - codeBodyStart)
                    InterviewCodeHighlighter.applyHighlight(to: storage, in: bodyRange)
                    codeBodyRanges.append(bodyRange)
                }
                storage.addAttributes([.font: fenceFont, .foregroundColor: fenceColor], range: contentRange)
                fullBlockRanges.append(NSRange(location: blockStart, length: NSMaxRange(lineRange) - blockStart))
                inFence = false
            } else {
                codeBodyEnd = NSMaxRange(lineRange)
            }
        }

        if inFence {
            if codeBodyEnd > codeBodyStart {
                let bodyRange = NSRange(location: codeBodyStart, length: codeBodyEnd - codeBodyStart)
                InterviewCodeHighlighter.applyHighlight(to: storage, in: bodyRange)
                codeBodyRanges.append(bodyRange)
            }
            fullBlockRanges.append(NSRange(location: blockStart, length: ns.length - blockStart))
        }
        return Result(fullBlockRanges: fullBlockRanges, codeBodyRanges: codeBodyRanges)
    }

    private static func parseOpeningFence(_ trimmed: String) -> (char: Character, count: Int)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        if first == "`", trimmed.dropFirst(count).contains("`") { return nil }
        return (first, count)
    }

    private static func isClosingFence(_ trimmed: String, char: Character, minCount: Int) -> Bool {
        trimmed.count >= minCount && trimmed.allSatisfy { $0 == char }
    }

    private static func styleMarkdownLine(
        in storage: NSMutableAttributedString,
        contentRange: NSRange,
        trimmed: String,
        fontSize: CGFloat,
        inlineCodeFont: NSFont
    ) {
        guard contentRange.length > 0 else { return }
        if trimmed.hasPrefix("# ") {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: fontSize + 2, weight: .semibold), range: contentRange)
        } else if trimmed.hasPrefix("## ") {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: fontSize + 1, weight: .semibold), range: contentRange)
        } else if trimmed.hasPrefix("### ") {
            storage.addAttribute(.font, value: NSFont.systemFont(ofSize: fontSize, weight: .semibold), range: contentRange)
        }
        for match in inlineCodeRegex.matches(in: storage.string, options: [], range: contentRange) {
            storage.addAttributes([
                .font: inlineCodeFont,
                .foregroundColor: inlineCodeColor,
                .backgroundColor: inlineCodeBackground
            ], range: match.range)
        }
    }
}

final class QuickNoteNSTextView: NSTextView {
    override var mouseDownCanMoveWindow: Bool { false }
    var codeBlockRanges: [NSRange] = []
    var placeholder: String = "" {
        didSet { if oldValue != placeholder { needsDisplay = true } }
    }
    var placeholderFont: NSFont = .systemFont(ofSize: 13) {
        didSet { if oldValue != placeholderFont { needsDisplay = true } }
    }
    private static let placeholderColor = DQStyle.adaptiveNSColor(light: 0x55657D, dark: 0x8EA2BE)
    private var wasShowingPlaceholder = false

    var showsPlaceholder: Bool {
        !placeholder.isEmpty && string.isEmpty && !hasMarkedText()
    }

    private func refreshPlaceholderIfNeeded() {
        let now = showsPlaceholder
        if now != wasShowingPlaceholder {
            wasShowingPlaceholder = now
            needsDisplay = true
        }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        refreshPlaceholderIfNeeded()
    }

    override func unmarkText() {
        super.unmarkText()
        refreshPlaceholderIfNeeded()
    }

    override func didChangeText() {
        super.didChangeText()
        refreshPlaceholderIfNeeded()
    }

    override func drawBackground(in rect: NSRect) {
        if !codeBlockRanges.isEmpty, let layoutManager, let textContainer {
            let origin = textContainerOrigin
            let insetX = max(4, textContainerInset.width - 2)
            let boxWidth = max(0, bounds.width - insetX * 2)
            let totalLen = (string as NSString).length
            if boxWidth > 12 {
                for range in codeBlockRanges {
                    guard range.location >= 0, NSMaxRange(range) <= totalLen else { continue }
                    let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                    guard glyphRange.length > 0 else { continue }
                    var blockRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                    if NSMaxRange(range) == totalLen, string.hasSuffix("\n"), !layoutManager.extraLineFragmentRect.isEmpty {
                        blockRect = blockRect.union(layoutManager.extraLineFragmentRect)
                    }
                    blockRect.origin.x = insetX
                    blockRect.origin.y += origin.y - 2
                    blockRect.size.width = boxWidth
                    blockRect.size.height += 4
                    guard blockRect.intersects(rect) else { continue }
                    let path = NSBezierPath(roundedRect: blockRect, xRadius: 7, yRadius: 7)
                    QuickNoteMarkdownStyler.codeBlockBackground.setFill()
                    path.fill()
                    QuickNoteMarkdownStyler.codeBlockBorder.setStroke()
                    path.lineWidth = 1
                    path.stroke()
                }
            }
        }
        super.drawBackground(in: rect)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let shouldShow = showsPlaceholder
        wasShowingPlaceholder = shouldShow
        guard shouldShow else { return }
        let origin = textContainerOrigin
        let pad = textContainer?.lineFragmentPadding ?? 5
        let x = origin.x + pad
        let y = origin.y
        let width = max(0, bounds.width - x - origin.x - pad)
        let height = max(0, bounds.height - y)
        guard width > 0, height > 0 else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: placeholderFont,
            .foregroundColor: Self.placeholderColor.withAlphaComponent(0.55)
        ]
        (placeholder as NSString).draw(
            with: NSRect(x: x, y: y, width: width, height: height),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )
    }
}

/// Native multi-line note editor backed by NSTextView. Preserves Chinese/CJK IME
/// marked text, caret position, and undo stack across QuickNoteStore publishes.
struct QuickNoteBodyEditor: NSViewRepresentable {
    let text: String
    var placeholder: String = ""
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let contentInset: NSSize
    var focusBridge: QuickNoteFocusBridge? = nil
    var autoFocusOnAppear: Bool = false
    var finishOnEscape: Bool = true
    var finishOnWindowResignKey: Bool = true
    let onTextChange: (String) -> Void
    var onEndEditing: ((String) -> Void)? = nil
    @Environment(\.isPaneVisible) private var isPaneVisible

    func makeCoordinator() -> Coordinator {
        Coordinator(
            lastReportedText: text,
            typingAttributes: makeTypingAttributes(),
            fontSize: fontSize,
            focusBridge: focusBridge,
            finishOnEscape: finishOnEscape,
            finishOnWindowResignKey: finishOnWindowResignKey,
            onTextChange: onTextChange,
            onEndEditing: onEndEditing
        )
    }

    func makeNSView(context: Context) -> QuickNoteScrollView {
        let scroll = QuickNoteScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = QuickNoteNSTextView(frame: .zero, textContainer: container)
        textView.delegate = context.coordinator
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = contentInset

        let attrs = context.coordinator.typingAttributes
        textView.font = attrs[.font] as? NSFont
        textView.textColor = DQStyle.inkNSColor
        textView.insertionPointColor = DQStyle.inkNSColor
        textView.defaultParagraphStyle = attrs[.paragraphStyle] as? NSParagraphStyle
        textView.typingAttributes = attrs
        textView.placeholder = placeholder
        textView.placeholderFont = NSFont.systemFont(ofSize: fontSize)
        textView.string = text
        context.coordinator.attachWindowObserver(for: textView)
        context.coordinator.applyMarkdownStyling(to: textView)

        scroll.documentView = textView
        focusBridge?.attachBodyView(textView)
        AppKitVisibility.sync(scroll, isVisible: isPaneVisible)

        if autoFocusOnAppear {
            DispatchQueue.main.async { [weak textView] in
                guard let textView, let window = textView.window, window.firstResponder !== textView else { return }
                window.makeFirstResponder(textView)
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: QuickNoteScrollView, context: Context) {
        context.coordinator.onTextChange = onTextChange
        context.coordinator.onEndEditing = onEndEditing
        context.coordinator.focusBridge = focusBridge
        context.coordinator.finishOnEscape = finishOnEscape
        context.coordinator.finishOnWindowResignKey = finishOnWindowResignKey
        AppKitVisibility.sync(scroll, isVisible: isPaneVisible)
        guard let textView = scroll.documentView as? NSTextView else { return }
        if let quickTV = textView as? QuickNoteNSTextView {
            quickTV.placeholder = placeholder
            quickTV.placeholderFont = NSFont.systemFont(ofSize: fontSize)
        }
        focusBridge?.attachBodyView(textView)
        context.coordinator.applyExternalText(text, to: textView)
    }

    static func dismantleNSView(_ scroll: QuickNoteScrollView, coordinator: Coordinator) {
        if let textView = scroll.documentView as? NSTextView {
            coordinator.detach(from: textView)
        }
    }

    private func makeTypingAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        return [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: DQStyle.inkNSColor,
            .paragraphStyle: paragraph
        ]
    }
}

extension QuickNoteBodyEditor {
    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var onTextChange: (String) -> Void
        var onEndEditing: ((String) -> Void)?
        weak var focusBridge: QuickNoteFocusBridge?
        var finishOnEscape: Bool
        var finishOnWindowResignKey: Bool
        let typingAttributes: [NSAttributedString.Key: Any]
        let fontSize: CGFloat
        private var isApplyingExternalText = false
        private(set) var lastReportedText: String
        private weak var observedTextView: NSTextView?
        nonisolated(unsafe) private var resignObserver: NSObjectProtocol?
        nonisolated(unsafe) private var pendingStyleTask: Task<Void, Never>?

        init(
            lastReportedText: String,
            typingAttributes: [NSAttributedString.Key: Any],
            fontSize: CGFloat = 13,
            focusBridge: QuickNoteFocusBridge? = nil,
            finishOnEscape: Bool = true,
            finishOnWindowResignKey: Bool = true,
            onTextChange: @escaping (String) -> Void,
            onEndEditing: ((String) -> Void)? = nil
        ) {
            self.lastReportedText = lastReportedText
            self.typingAttributes = typingAttributes
            self.fontSize = fontSize
            self.focusBridge = focusBridge
            self.finishOnEscape = finishOnEscape
            self.finishOnWindowResignKey = finishOnWindowResignKey
            self.onTextChange = onTextChange
            self.onEndEditing = onEndEditing
        }

        deinit {
            pendingStyleTask?.cancel()
            if let resignObserver {
                NotificationCenter.default.removeObserver(resignObserver)
            }
        }

        func attachWindowObserver(for textView: NSTextView) {
            observedTextView = textView
            guard resignObserver == nil else { return }
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let resignedWindowID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self,
                          self.finishOnWindowResignKey,
                          let textView = self.observedTextView,
                          let noteWindow = textView.window,
                          resignedWindowID == ObjectIdentifier(noteWindow),
                          noteWindow.firstResponder === textView,
                          !textView.hasMarkedText() else { return }
                    self.commitIfChanged(textView.string)
                    self.onEndEditing?(textView.string)
                }
            }
        }

        func detach(from textView: NSTextView) {
            pendingStyleTask?.cancel()
            focusBridge?.detachBodyView(textView)
            if observedTextView === textView { observedTextView = nil }
        }

        func applyExternalText(_ value: String, to textView: NSTextView) {
            guard !textView.hasMarkedText() else { return }
            guard textView.string != value else {
                lastReportedText = value
                return
            }
            pendingStyleTask?.cancel()
            isApplyingExternalText = true
            defer { isApplyingExternalText = false }
            let selected = textView.selectedRanges
            textView.string = value
            applyMarkdownStyling(to: textView)
            let maxLen = (value as NSString).length
            let clamped = selected.compactMap { rangeValue -> NSValue? in
                let r = rangeValue.rangeValue
                let loc = min(r.location, maxLen)
                let len = min(r.length, maxLen - loc)
                return NSValue(range: NSRange(location: loc, length: len))
            }
            if !clamped.isEmpty {
                textView.selectedRanges = clamped
            }
            lastReportedText = value
        }

        func applyMarkdownStyling(to textView: NSTextView) {
            guard !textView.hasMarkedText(), let storage = textView.textStorage else { return }
            let selected = textView.selectedRanges
            storage.beginEditing()
            let result = QuickNoteMarkdownStyler.apply(to: storage, baseAttributes: typingAttributes, fontSize: fontSize)
            storage.endEditing()
            if let quickTV = textView as? QuickNoteNSTextView {
                quickTV.codeBlockRanges = result.fullBlockRanges
                quickTV.needsDisplay = true
            }
            textView.selectedRanges = selected
            let caretLoc = textView.selectedRange().location
            let inCode = result.codeBodyRanges.contains { caretLoc >= $0.location && caretLoc <= NSMaxRange($0) }
            if inCode {
                var codeTyping = typingAttributes
                codeTyping[.font] = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
                codeTyping[.backgroundColor] = nil
                textView.typingAttributes = codeTyping
            } else {
                textView.typingAttributes = typingAttributes
            }
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText, let textView = notification.object as? NSTextView else { return }
            guard !textView.hasMarkedText() else { return }
            let current = textView.string
            commitIfChanged(current)
            if current.utf16.count <= 6000 {
                pendingStyleTask?.cancel()
                isApplyingExternalText = true
                applyMarkdownStyling(to: textView)
                isApplyingExternalText = false
            } else {
                pendingStyleTask?.cancel()
                pendingStyleTask = Task { [weak self, weak textView] in
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled, let self, let textView, !textView.hasMarkedText() else { return }
                    self.isApplyingExternalText = true
                    self.applyMarkdownStyling(to: textView)
                    self.isApplyingExternalText = false
                }
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            guard !isApplyingExternalText, let textView = notification.object as? NSTextView else { return }
            commitIfChanged(textView.string)
            onEndEditing?(textView.string)
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertTab(_:)), !textView.hasMarkedText() {
                textView.insertText("  ", replacementRange: textView.selectedRange())
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)),
               finishOnEscape,
               !textView.hasMarkedText() {
                textView.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }

        private func commitIfChanged(_ current: String) {
            guard current != lastReportedText else { return }
            lastReportedText = current
            onTextChange(current)
        }
    }
}

@MainActor
final class QuickNotePreviewClickSuppressor {
    private var suppressed = false
    func suppress() { suppressed = true }
    func clear() { suppressed = false }
    func consume() -> Bool {
        let was = suppressed
        suppressed = false
        return was
    }
}

/// Detects clean clicks (without drag-selection, modifier keys, copy-button clicks, or link opens)
/// on a rendered Markdown preview so users can both drag-select partial code to copy AND click to edit.
struct QuickNotePreviewClickCatcher: NSViewRepresentable {
    let suppressor: QuickNotePreviewClickSuppressor
    let onCleanClick: () -> Void
    @Environment(\.isPaneVisible) private var isPaneVisible

    static func shouldTriggerEdit(
        downPoint: NSPoint,
        upPoint: NSPoint,
        clickCount: Int,
        modifiers: NSEvent.ModifierFlags,
        pasteboardChanged: Bool,
        suppressed: Bool
    ) -> Bool {
        guard clickCount == 1, !pasteboardChanged, !suppressed else { return false }
        guard modifiers.intersection([.shift, .command, .control, .option]).isEmpty else { return false }
        return hypot(upPoint.x - downPoint.x, upPoint.y - downPoint.y) <= 4
    }

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.suppressor = suppressor
        view.onCleanClick = onCleanClick
        view.isPaneVisible = isPaneVisible
        return view
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.suppressor = suppressor
        view.onCleanClick = onCleanClick
        view.isPaneVisible = isPaneVisible
    }

    static func dismantleNSView(_ view: ObserverView, coordinator: ()) {
        view.stopObserving()
    }

    final class ObserverView: NSView {
        var suppressor: QuickNotePreviewClickSuppressor?
        var onCleanClick: (() -> Void)?
        var isPaneVisible = true
        private var monitor: Any?
        private var pendingDown: (point: NSPoint, pasteboardCount: Int)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) }
                return event
            }
        }

        func stopObserving() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            pendingDown = nil
        }

        private func isControlOrScroller(_ view: NSView?) -> Bool {
            var cur = view
            while let v = cur {
                if v is NSScroller || v is NSControl { return true }
                cur = v.superview
            }
            return false
        }

        private func handle(_ event: NSEvent) {
            guard isPaneVisible,
                  !isHiddenOrHasHiddenAncestor,
                  let window,
                  event.window === window,
                  window.attachedSheet == nil else {
                pendingDown = nil
                return
            }
            let localPt = convert(event.locationInWindow, from: nil)
            if event.type == .leftMouseDown {
                suppressor?.clear()
                let hit = window.contentView?.hitTest(event.locationInWindow)
                if bounds.contains(localPt), !isControlOrScroller(hit) {
                    pendingDown = (event.locationInWindow, NSPasteboard.general.changeCount)
                } else {
                    pendingDown = nil
                }
                return
            }
            guard event.type == .leftMouseUp, let down = pendingDown else { return }
            pendingDown = nil
            guard bounds.contains(localPt) else { return }
            let upPoint = event.locationInWindow
            let clickCount = event.clickCount
            let modifiers = event.modifierFlags
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isPaneVisible, !self.isHiddenOrHasHiddenAncestor else { return }
                let pasteboardChanged = NSPasteboard.general.changeCount != down.pasteboardCount
                let suppressed = self.suppressor?.consume() ?? false
                if QuickNotePreviewClickCatcher.shouldTriggerEdit(
                    downPoint: down.point,
                    upPoint: upPoint,
                    clickCount: clickCount,
                    modifiers: modifiers,
                    pasteboardChanged: pasteboardChanged,
                    suppressed: suppressed
                ) {
                    self.onCleanClick?()
                }
            }
        }
    }
}

/// Auto-rendering Markdown editor: silently renders Markdown & code blocks when idle,
/// supports partial drag-selection & copy directly in rendered mode, enters live-highlighted
/// edit mode on a clean click/input, and silently renders again on blur.
struct QuickNoteMarkdownEditor: View {
    let text: String
    let placeholder: String
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let contentInset: NSSize
    let previewHorizontalPadding: CGFloat
    let previewVerticalPadding: CGFloat
    var libraryRoot: URL? = nil
    let focusBridge: QuickNoteFocusBridge
    @Binding var isEditing: Bool
    var autoFocusWhenEditing: Bool = false
    var finishOnEscape: Bool = true
    var finishOnWindowResignKey: Bool = true
    var accessibilityLabelText: String? = nil
    let onTextChange: (String) -> Void

    @State private var clickSuppressor = QuickNotePreviewClickSuppressor()

    private var hasContent: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Group {
            if !isEditing && hasContent {
                GeometryReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            InterviewMarkdownView(
                                text: text,
                                fontSize: fontSize,
                                libraryRoot: libraryRoot
                            )
                            .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, previewHorizontalPadding)
                        .padding(.vertical, previewVerticalPadding)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                    }
                    .environment(\.openURL, OpenURLAction { url in
                        clickSuppressor.suppress()
                        return .systemAction(url)
                    })
                    .background(
                        QuickNotePreviewClickCatcher(suppressor: clickSuppressor) {
                            focusBridge.focusBody()
                        }
                    )
                }
            } else {
                let editor = QuickNoteBodyEditor(
                    text: text,
                    placeholder: placeholder,
                    fontSize: fontSize,
                    lineSpacing: lineSpacing,
                    contentInset: contentInset,
                    focusBridge: focusBridge,
                    autoFocusOnAppear: autoFocusWhenEditing,
                    finishOnEscape: finishOnEscape,
                    finishOnWindowResignKey: finishOnWindowResignKey,
                    onTextChange: onTextChange,
                    onEndEditing: { currentText in
                        if !currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            isEditing = false
                        }
                    }
                )
                if let accessibilityLabelText {
                    editor.accessibilityLabel(accessibilityLabelText)
                } else {
                    editor
                }
            }
        }
        .onAppear {
            focusBridge.onRequestEdit = { isEditing = true }
        }
        .onChange(of: isEditing) { _, _ in
            focusBridge.onRequestEdit = { isEditing = true }
        }
    }
}
