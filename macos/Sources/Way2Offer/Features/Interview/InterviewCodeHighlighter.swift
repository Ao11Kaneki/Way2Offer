import SwiftUI
import AppKit

/// Lightweight LeetCode-style syntax highlighter for algorithm notes (Java, C++, Python, Go, Swift, JS/TS).
@MainActor
enum InterviewCodeHighlighter {
    private static let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private static let paragraphStyle: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        return p
    }()

    private static func dynamicColor(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        }
    }

    private static let baseColor = dynamicColor(light: 0x1F2328, dark: 0xD4D4D4)
    private static let keywordColor = dynamicColor(light: 0x0000FF, dark: 0x569CD6)
    private static let controlColor = dynamicColor(light: 0xAF00DB, dark: 0xC586C0)
    private static let typeColor = dynamicColor(light: 0x267F99, dark: 0x4EC9B0)
    private static let stringColor = dynamicColor(light: 0xA31515, dark: 0xCE9178)
    private static let commentColor = dynamicColor(light: 0x008000, dark: 0x6A9955)
    private static let numberColor = dynamicColor(light: 0x098658, dark: 0xB5CEA8)
    private static let functionColor = dynamicColor(light: 0x795E26, dark: 0xDCDCAA)

    private static let controlKeywords: Set<String> = [
        "if", "else", "elif", "for", "while", "do", "switch", "case", "default",
        "break", "continue", "return", "try", "catch", "finally", "throw", "throws",
        "guard", "defer", "yield", "pass", "raise", "import", "from", "as", "package"
    ]

    private static let declarationKeywords: Set<String> = [
        "public", "private", "protected", "class", "struct", "interface", "enum",
        "static", "final", "const", "void", "new", "this", "super", "null", "nil",
        "true", "false", "True", "False", "None", "def", "lambda", "func", "function",
        "let", "var", "in", "not", "and", "or", "is", "extends", "implements",
        "self", "async", "await", "go", "range", "type", "map", "chan", "virtual",
        "override", "template", "typename", "using", "namespace", "nullptr", "sizeof", "explicit", "delete"
    ]

    private static let builtinTypes: Set<String> = [
        "int", "long", "double", "float", "char", "boolean", "bool", "byte", "short",
        "auto", "size_t", "unsigned", "signed", "uint", "int64", "int32", "float64",
        "String", "Integer", "Long", "Character", "Boolean", "Double", "Object",
        "List", "ArrayList", "LinkedList", "Map", "HashMap", "TreeMap", "Set", "HashSet",
        "Queue", "Deque", "ArrayDeque", "Stack", "PriorityQueue", "Arrays", "Collections",
        "Math", "StringBuilder", "ListNode", "TreeNode", "Node", "Pair",
        "vector", "string", "unordered_map", "unordered_set", "pair", "queue", "deque", "stack",
        "dict", "list", "set", "tuple", "str", "Int", "Double", "Bool", "Array", "Dictionary"
    ]

    // Single-pass tokenizer: comments & strings win over keywords so nothing inside them is mis-highlighted.
    private static let tokenRegex: NSRegularExpression = {
        let pattern = [
            #"//[^\n]*"#,                        // line comment (C/Java/Go/Swift/JS)
            #"/\*[\s\S]*?\*/"#,                  // block comment
            #"#[^\n]*"#,                         // Python comment / C++ preprocessor
            #""(?:\\.|[^"\\])*""#,               // double-quoted string
            #"'(?:\\.|[^'\\])*'"#,               // single-quoted char/string
            #"\b\d+(?:\.\d+)?\b"#,               // number
            #"\b[A-Za-z_][A-Za-z0-9_]*\b"#       // identifier / keyword / type / function
        ].joined(separator: "|")
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    static func highlight(_ code: String) -> NSAttributedString {
        let fullRange = NSRange(location: 0, length: (code as NSString).length)
        let result = NSMutableAttributedString(string: code, attributes: [
            .font: font,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraphStyle
        ])
        applyHighlight(to: result, in: fullRange)
        return result
    }

    private final class HighlightedCodeBox: NSObject {
        let value: AttributedString
        init(_ value: AttributedString) { self.value = value }
    }

    private static let attributedCache: NSCache<NSString, HighlightedCodeBox> = {
        let cache = NSCache<NSString, HighlightedCodeBox>()
        cache.countLimit = 128
        return cache
    }()

    static func attributedString(_ code: String) -> AttributedString {
        let key = code as NSString
        if let hit = attributedCache.object(forKey: key) { return hit.value }
        let value = (try? AttributedString(highlight(code), including: \.appKit)) ?? AttributedString(code)
        attributedCache.setObject(HighlightedCodeBox(value), forKey: key)
        return value
    }

    static func applyHighlight(to storage: NSMutableAttributedString, in range: NSRange) {
        let text = storage.string as NSString
        guard range.location + range.length <= text.length else { return }
        storage.addAttributes([
            .font: font,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraphStyle
        ], range: range)

        for match in tokenRegex.matches(in: storage.string, options: [], range: range) {
            let tokenRange = match.range
            let token = text.substring(with: tokenRange)
            guard let first = token.first else { continue }
            let color: NSColor?
            if token.hasPrefix("//") || token.hasPrefix("/*") || first == "#" {
                color = commentColor
            } else if first == "\"" || first == "'" {
                color = stringColor
            } else if first.isNumber {
                color = numberColor
            } else if controlKeywords.contains(token) {
                color = controlColor
            } else if declarationKeywords.contains(token) {
                color = keywordColor
            } else if builtinTypes.contains(token) {
                color = typeColor
            } else {
                // Check if followed by '(' -> function/method call.
                let nextLoc = tokenRange.location + tokenRange.length
                if nextLoc < text.length {
                    var scan = nextLoc
                    while scan < text.length, text.character(at: scan) == 32 { scan += 1 }
                    color = (scan < text.length && text.character(at: scan) == 40) ? functionColor : nil
                } else {
                    color = nil
                }
            }
            if let color {
                storage.addAttribute(.foregroundColor, value: color, range: tokenRange)
            }
        }
    }
}

/// Read-only highlighted code block with subtle line numbers.
struct HighlightedCodeBlock: View {
    let code: String

    private var normalizedCode: String {
        code
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private var lineCount: Int {
        normalizedCode.components(separatedBy: "\n").count
    }

    private var lineNumbersText: String {
        (1...max(1, lineCount)).map(String.init).joined(separator: "\n")
    }

    var body: some View {
        let displayCode = normalizedCode.isEmpty ? " " : normalizedCode
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(alignment: .top, spacing: 10) {
                Text(lineNumbersText)
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(4)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(DQStyle.secondary.opacity(0.55))
                    .textSelection(.disabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(.trailing, 8)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(DQStyle.line.opacity(0.8)).frame(width: 1)
                    }

                // Apply SwiftUI `.lineSpacing(4)` directly so it stays locked 1:1 with the line-number column;
                // SwiftUI `Text(AttributedString)` ignores `NSParagraphStyle.lineSpacing`.
                Text(InterviewCodeHighlighter.attributedString(displayCode))
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
        }
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
    }
}

extension NSScrollView {
    /// Forwards vertical scroll-wheel events to the enclosing ScrollView when this nested editor
    /// has no vertical overflow, is receiving unfocused trackpad momentum, or is at its top/bottom edge.
    func handleNestedEditorScrollWheel(_ event: NSEvent, superCall: (NSEvent) -> Void) {
        let dy = event.scrollingDeltaY
        let dx = event.scrollingDeltaX
        if abs(dx) > abs(dy) && abs(dx) > 0.01 {
            superCall(event)
            return
        }
        guard abs(dy) > 0.01 else {
            superCall(event)
            return
        }
        guard let docView = documentView else {
            nextResponder?.scrollWheel(with: event)
            return
        }
        let visible = contentView.bounds
        let docHeight = docView.frame.height
        if docHeight <= visible.height + 1.0 {
            nextResponder?.scrollWheel(with: event)
            return
        }
        let isFocused = (window?.firstResponder as? NSView).map { $0 === docView || $0.isDescendant(of: docView) } ?? false
        if !isFocused && !event.momentumPhase.isEmpty {
            nextResponder?.scrollWheel(with: event)
            return
        }
        let atTop = visible.origin.y <= 0.5
        let atBottom = visible.origin.y + visible.height >= docHeight - 0.5
        if (dy > 0 && atTop) || (dy < 0 && atBottom) {
            nextResponder?.scrollWheel(with: event)
            return
        }
        superCall(event)
    }
}

private final class VisibilityAwareScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let textView = documentView as? NSTextView else { return }
        let size = contentSize
        guard size.width > 0, size.height > 0 else { return }
        if abs(textView.minSize.width - size.width) > 0.5 || abs(textView.minSize.height - size.height) > 0.5 {
            textView.minSize = size
            var frame = textView.frame
            if frame.width < size.width { frame.size.width = size.width }
            if frame.height < size.height { frame.size.height = size.height }
            if frame != textView.frame { textView.frame = frame }
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard !isHiddenOrHasHiddenAncestor else { return }
        handleNestedEditorScrollWheel(event) { super.scrollWheel(with: $0) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor else { return nil }
        return super.hitTest(point)
    }
}

/// Live LeetCode-style syntax-highlighted macOS code editor (horizontal scrolling, no smart-quote mangling).
struct InterviewCodeEditor: NSViewRepresentable {
    @Environment(\.isPaneVisible) private var isPaneVisible
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = VisibilityAwareScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        AppKitVisibility.sync(scroll, isVisible: isPaneVisible)

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 260))
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

        scroll.documentView = textView
        context.coordinator.applyText(text, to: textView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        AppKitVisibility.sync(scroll, isVisible: isPaneVisible)
        guard let textView = scroll.documentView as? NSTextView else { return }
        context.coordinator.applyExternalText(text, to: textView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: InterviewCodeEditor
        private var isUpdating = false
        private var lastReportedText: String
        private var pendingHighlightTask: Task<Void, Never>?

        init(_ parent: InterviewCodeEditor) {
            self.parent = parent
            self.lastReportedText = parent.text
        }

        deinit {
            pendingHighlightTask?.cancel()
        }

        func applyExternalText(_ value: String, to textView: NSTextView) {
            guard !textView.hasMarkedText() else { return }
            guard value != lastReportedText, textView.string != value else {
                lastReportedText = value
                return
            }
            applyText(value, to: textView)
        }

        func applyText(_ value: String, to textView: NSTextView) {
            pendingHighlightTask?.cancel()
            isUpdating = true
            defer { isUpdating = false }
            let selected = textView.selectedRanges
            textView.string = value
            highlightNow(textView)
            let maxLen = (value as NSString).length
            let clamped = selected.compactMap { rangeValue -> NSValue? in
                let r = rangeValue.rangeValue
                let loc = min(r.location, maxLen)
                let len = min(r.length, maxLen - loc)
                return NSValue(range: NSRange(location: loc, length: len))
            }
            if !clamped.isEmpty { textView.selectedRanges = clamped }
            lastReportedText = value
        }

        private func highlightNow(_ textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
            let selected = textView.selectedRanges
            storage.beginEditing()
            InterviewCodeHighlighter.applyHighlight(to: storage, in: NSRange(location: 0, length: storage.length))
            storage.endEditing()
            textView.selectedRanges = selected
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NSTextView else { return }
            guard !textView.hasMarkedText() else { return }
            isUpdating = true
            let current = textView.string
            lastReportedText = current
            if parent.text != current {
                parent.text = current
            }
            if current.utf16.count <= 4000 {
                pendingHighlightTask?.cancel()
                highlightNow(textView)
                isUpdating = false
            } else {
                isUpdating = false
                pendingHighlightTask?.cancel()
                pendingHighlightTask = Task { [weak self, weak textView] in
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled, let self, let textView, !textView.hasMarkedText() else { return }
                    self.isUpdating = true
                    self.highlightNow(textView)
                    self.isUpdating = false
                }
            }
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertTab(_:)), !textView.hasMarkedText() {
                textView.insertText("    ", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }
    }
}
