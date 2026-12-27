import AppKit
import SwiftUI

final class MarkdownImageScrollView: NSScrollView {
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

    override func scrollWheel(with event: NSEvent) {
        guard !isHiddenOrHasHiddenAncestor else { return }
        handleNestedEditorScrollWheel(event) { super.scrollWheel(with: $0) }
    }
}

final class ImagePasteNSTextView: NSTextView {
    var libraryRoot: URL?
    var onImageInserted: ((Int) -> Void)?
    var onImageError: ((String) -> Void)?

    override func paste(_ sender: Any?) {
        if let root = libraryRoot,
           let images = InterviewQuestionAssets.extractClipboardImages(from: .general),
           !images.isEmpty {
            saveAndInsert(images: images, libraryRoot: root)
            return
        }
        super.paste(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if libraryRoot != nil, !extractDraggedImageURLs(from: sender).isEmpty {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let root = libraryRoot {
            let urls = extractDraggedImageURLs(from: sender)
            if !urls.isEmpty {
                do {
                    let paths = try urls.map { try InterviewQuestionAssets.saveImageFile(at: $0, libraryRoot: root) }
                    insertMarkdownImagePaths(paths)
                    onImageInserted?(paths.count)
                    return true
                } catch {
                    onImageError?(error.localizedDescription)
                    return false
                }
            }
        }
        return super.performDragOperation(sender)
    }

    private func extractDraggedImageURLs(from sender: NSDraggingInfo) -> [URL] {
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else {
            return []
        }
        return urls.filter { InterviewQuestionAssets.allowedExtensions.contains($0.pathExtension.lowercased()) }
    }

    private func saveAndInsert(images: [(data: Data, ext: String)], libraryRoot: URL) {
        do {
            let paths = try images.map { item in
                try InterviewQuestionAssets.saveImageData(item.data, preferredExtension: item.ext, libraryRoot: libraryRoot)
            }
            insertMarkdownImagePaths(paths)
            onImageInserted?(paths.count)
        } catch {
            onImageError?(error.localizedDescription)
        }
    }

    func insertMarkdownImagePaths(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let ns = self.string as NSString
        let range = selectedRange()
        let safeLoc = min(max(0, range.location), ns.length)
        let safeLen = min(max(0, range.length), ns.length - safeLoc)
        let targetRange = NSRange(location: safeLoc, length: safeLen)

        let needsLeadingNewline = safeLoc > 0 && ns.character(at: safeLoc - 1) != 10
        let endLoc = safeLoc + safeLen
        let needsTrailingNewline = endLoc < ns.length && ns.character(at: endLoc) != 10
        let markdown = paths.map { "![图片](\($0))" }.joined(separator: "\n")
        let snippet = (needsLeadingNewline ? "\n" : "") + markdown + (needsTrailingNewline ? "\n" : "")

        if shouldChangeText(in: targetRange, replacementString: snippet) {
            textStorage?.replaceCharacters(in: targetRange, with: snippet)
            didChangeText()
            let nextCaret = safeLoc + (snippet as NSString).length
            setSelectedRange(NSRange(location: nextCaret, length: 0))
            scrollRangeToVisible(NSRange(location: nextCaret, length: 0))
        }
    }
}

struct MarkdownImageTextEditor: NSViewRepresentable {
    @Binding var text: String
    var libraryRoot: URL?
    var fontSize: CGFloat = 13
    var onImageInserted: ((Int) -> Void)? = nil
    var onImageError: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, typingAttributes: makeTypingAttributes())
    }

    func makeNSView(context: Context) -> MarkdownImageScrollView {
        let scroll = MarkdownImageScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = ImagePasteNSTextView(frame: .zero, textContainer: container)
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
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])

        let attrs = context.coordinator.typingAttributes
        textView.font = attrs[.font] as? NSFont
        textView.textColor = DQStyle.inkNSColor
        textView.insertionPointColor = DQStyle.inkNSColor
        textView.defaultParagraphStyle = attrs[.paragraphStyle] as? NSParagraphStyle
        textView.typingAttributes = attrs
        textView.libraryRoot = libraryRoot
        textView.onImageInserted = onImageInserted
        textView.onImageError = onImageError
        textView.string = text

        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: MarkdownImageScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scroll.documentView as? ImagePasteNSTextView else { return }
        textView.libraryRoot = libraryRoot
        textView.onImageInserted = onImageInserted
        textView.onImageError = onImageError
        context.coordinator.applyExternalText(text, to: textView)
    }

    private func makeTypingAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        return [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: DQStyle.inkNSColor,
            .paragraphStyle: paragraph
        ]
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        let typingAttributes: [NSAttributedString.Key: Any]
        private var isApplyingExternalText = false
        private var lastReportedText: String

        init(text: Binding<String>, typingAttributes: [NSAttributedString.Key: Any]) {
            self.text = text
            self.typingAttributes = typingAttributes
            self.lastReportedText = text.wrappedValue
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText, let tv = notification.object as? NSTextView else { return }
            let current = tv.string
            lastReportedText = current
            if text.wrappedValue != current {
                text.wrappedValue = current
            }
        }

        func applyExternalText(_ incoming: String, to textView: NSTextView) {
            if textView.hasMarkedText() { return }
            guard incoming != lastReportedText, textView.string != incoming else { return }
            isApplyingExternalText = true
            let prevRange = textView.selectedRange()
            textView.string = incoming
            textView.typingAttributes = typingAttributes
            let clamped = min(prevRange.location, (incoming as NSString).length)
            textView.setSelectedRange(NSRange(location: clamped, length: 0))
            lastReportedText = incoming
            isApplyingExternalText = false
        }
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertTab(_:)), !textView.hasMarkedText() {
                textView.insertText("  ", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }
    }
}
