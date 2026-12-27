import AppKit
import SwiftUI

/// Bridges Return-key navigation, code-block insertion, and initial focus to a note's body editor.
@MainActor
final class QuickNoteFocusBridge {
    weak var bodyView: NSTextView?

    func focusBody() {
        guard let bodyView, let window = bodyView.window else { return }
        window.makeFirstResponder(bodyView)
    }

    func insertCodeBlock() {
        guard let tv = bodyView else { return }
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

final class QuickNoteNSTextView: NSTextView {
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Native multi-line note editor backed by NSTextView. Preserves Chinese/CJK IME
/// marked text, caret position, and undo stack across QuickNoteStore publishes.
struct QuickNoteBodyEditor: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let contentInset: NSSize
    var focusBridge: QuickNoteFocusBridge? = nil
    var autoFocusOnAppear: Bool = false
    let onTextChange: (String) -> Void
    @Environment(\.isPaneVisible) private var isPaneVisible

    func makeCoordinator() -> Coordinator {
        Coordinator(lastReportedText: text, typingAttributes: makeTypingAttributes(), onTextChange: onTextChange)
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
        textView.string = text

        scroll.documentView = textView
        focusBridge?.bodyView = textView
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
        AppKitVisibility.sync(scroll, isVisible: isPaneVisible)
        guard let textView = scroll.documentView as? NSTextView else { return }
        focusBridge?.bodyView = textView
        context.coordinator.applyExternalText(text, to: textView)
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
        let typingAttributes: [NSAttributedString.Key: Any]
        private var isApplyingExternalText = false
        private(set) var lastReportedText: String

        init(lastReportedText: String, typingAttributes: [NSAttributedString.Key: Any], onTextChange: @escaping (String) -> Void) {
            self.lastReportedText = lastReportedText
            self.typingAttributes = typingAttributes
            self.onTextChange = onTextChange
        }

        func applyExternalText(_ value: String, to textView: NSTextView) {
            guard !textView.hasMarkedText() else { return }
            guard textView.string != value else {
                lastReportedText = value
                return
            }
            isApplyingExternalText = true
            defer { isApplyingExternalText = false }
            let selected = textView.selectedRanges
            textView.string = value
            textView.typingAttributes = typingAttributes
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

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText, let textView = notification.object as? NSTextView else { return }
            guard !textView.hasMarkedText() else { return }
            commitIfChanged(textView.string)
        }

        func textDidEndEditing(_ notification: Notification) {
            guard !isApplyingExternalText, let textView = notification.object as? NSTextView else { return }
            commitIfChanged(textView.string)
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertTab(_:)), !textView.hasMarkedText() {
                textView.insertText("  ", replacementRange: textView.selectedRange())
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
