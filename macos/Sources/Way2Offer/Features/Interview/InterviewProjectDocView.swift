import SwiftUI
import AppKit
import WebKit

struct DocTOCHeading: Identifiable, Equatable {
    let index: Int
    let level: Int
    let text: String
    var id: Int { index }
}

struct DocFindCommand: Equatable {
    let id: UUID
    let query: String
    let backwards: Bool
}

struct InterviewProjectDocView: View {
    let doc: InterviewProjectDoc
    @ObservedObject var store: InterviewStore
    @Binding var focusDetail: Bool
    var showFocusToggle: Bool = true
    var initialScrollY: Double
    var onScrollYChange: (Double) -> Void
    var onOpenQuestionByDisplayID: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isPaneVisible) private var isPaneVisible
    @AppStorage(DQAppearance.storageKey) private var storedAppearance = ""
    @State private var loadedDoc: (key: String, html: String)?
    @State private var loadFailed = false
    @State private var scrollToTopTrigger = 0
    @State private var headings: [DocTOCHeading] = []
    @State private var showTOC = false
    @State private var headingJumpRequest: (id: UUID, index: Int)? = nil
    @State private var showFindBar = false
    @State private var findQuery = ""
    @State private var findCommand: DocFindCommand? = nil
    @FocusState private var findFocused: Bool

    private var isDarkAppearance: Bool {
        storedAppearance == DQAppearance.dark.rawValue || (storedAppearance.isEmpty && colorScheme == .dark)
    }

    private var sourceURL: URL? {
        store.root.flatMap { InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: $0) }
    }

    private var projectRecord: InterviewRecord? {
        store.projects.first(where: { $0.text("id") == doc.projectID })
    }

    private var projectName: String {
        projectRecord?.text("name") ?? doc.projectID
    }

    private var projectSourceRootURL: URL? {
        let path = projectRecord?.text("source_root").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }

    private var renderKey: String {
        "\(doc.id)-\(isDarkAppearance ? "d" : "l")-\(store.reloadRevision)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DQStyle.accent)
                    Text(doc.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DQStyle.ink)
                        .lineLimit(1)
                    Text(projectName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1).fixedSize()
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                }
                Spacer(minLength: 4)
                if !headings.isEmpty {
                    Button { showTOC.toggle() } label: {
                        Label("目录", systemImage: "list.bullet.indent")
                            .font(.system(size: 11.5)).lineLimit(1).fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .popover(isPresented: $showTOC, arrowEdge: .bottom) {
                        DocTOCPopover(headings: headings) { idx in
                            headingJumpRequest = (UUID(), idx)
                            showTOC = false
                        }
                    }
                }
                Button {
                    showFindBar.toggle()
                    if showFindBar { findFocused = true }
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(DQIconButtonStyle())
                .disabled(loadedDoc == nil)
                .help("页内查找 (⌘F)")
                if let rootURL = projectSourceRootURL {
                    Button {
                        NSWorkspace.shared.open(rootURL)
                    } label: {
                        Label("打开源码目录", systemImage: "folder")
                            .font(.system(size: 11.5))
                            .lineLimit(1).fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .help(rootURL.path)
                }
                Button {
                    scrollToTopTrigger += 1
                    onScrollYChange(0)
                } label: {
                    Image(systemName: "arrow.up.to.line")
                }
                .buttonStyle(DQIconButtonStyle())
                .disabled(loadedDoc == nil)
                .help("回到顶部")
                if showFocusToggle {
                    Button {
                        focusDetail.toggle()
                    } label: {
                        Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help(focusDetail ? "还原三栏视图" : "宽屏专注查看")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Rectangle().fill(DQStyle.line).frame(height: 1)

            if showFindBar {
                DocFindBar(
                    query: $findQuery,
                    focused: $findFocused,
                    onFind: { backwards in
                        let q = findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        findCommand = DocFindCommand(id: UUID(), query: q, backwards: backwards)
                    },
                    onClose: { showFindBar = false }
                )
            }

            if let loaded = loadedDoc, let url = sourceURL {
                InterviewProjectDocWebView(
                    docKey: loaded.key,
                    html: loaded.html,
                    sourceDirectory: url.deletingLastPathComponent(),
                    initialScrollY: initialScrollY,
                    scrollToTopTrigger: scrollToTopTrigger,
                    headingJumpRequest: headingJumpRequest,
                    findCommand: findCommand,
                    onScrollYChange: onScrollYChange,
                    onHeadingsChange: { headings = $0 },
                    onOpenQuestionByDisplayID: onOpenQuestionByDisplayID
                )
                .id(doc.id)
            } else if loadFailed {
                InterviewEmptyState(
                    icon: "doc.questionmark",
                    title: "无法读取项目文档",
                    detail: sourceURL?.path ?? "未找到文档源文件，请在设置中重新关联。"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("正在加载项目文档…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 250, maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: .way2offerFindInDoc)) { note in
            guard isPaneVisible else { return }
            if let target = note.object as? String, target != doc.id { return }
            showFindBar = true
            findFocused = true
        }
        .task(id: renderKey) {
            loadFailed = false
            guard let url = sourceURL else {
                loadedDoc = nil
                loadFailed = true
                return
            }
            let targetKey = renderKey
            let docID = doc.id
            let isDark = isDarkAppearance
            let displayIDs = Set(store.questions.map(\.displayID).filter { !$0.isEmpty })
            let html = await Task.detached(priority: .userInitiated) {
                InterviewProjectDocRenderer.cachedHTML(
                    docID: docID,
                    sourceURL: url,
                    questionDisplayIDs: displayIDs,
                    isDark: isDark
                )
            }.value
            guard !Task.isCancelled else { return }
            if let html {
                loadedDoc = (key: targetKey, html: html)
                loadFailed = false
            } else {
                loadedDoc = nil
                loadFailed = true
            }
        }
    }
}

final class VisibilityAwareWebView: WKWebView {
    private weak var observedWindow: NSWindow?
    private var lastSentAnimationsActive: Bool?

    var isEffectivelyVisible: Bool {
        guard !isHiddenOrHasHiddenAncestor,
              !(NSApp?.isHidden ?? false),
              let window else { return false }
        return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }

    override var isHidden: Bool {
        didSet {
            if oldValue != isHidden {
                syncAnimationPlaybackState()
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateVisibilityObservers()
        syncAnimationPlaybackState()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func syncAnimationPlaybackState(force: Bool = false) {
        let active = isEffectivelyVisible
        guard force || lastSentAnimationsActive != active else { return }
        lastSentAnimationsActive = active
        evaluateJavaScript(
            "window.__setAnimationsActive && window.__setAnimationsActive(\(active ? "true" : "false"));",
            completionHandler: nil
        )
    }

    private func updateVisibilityObservers() {
        let center = NotificationCenter.default
        if let prev = observedWindow {
            center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: prev)
            center.removeObserver(self, name: NSWindow.willMiniaturizeNotification, object: prev)
            center.removeObserver(self, name: NSWindow.didDeminiaturizeNotification, object: prev)
            center.removeObserver(self, name: NSWindow.willCloseNotification, object: prev)
        }
        center.removeObserver(self, name: NSApplication.didHideNotification, object: nil)
        center.removeObserver(self, name: NSApplication.didUnhideNotification, object: nil)

        observedWindow = window
        if let window {
            center.addObserver(self, selector: #selector(handleVisibilityChange(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            center.addObserver(self, selector: #selector(handleVisibilityChange(_:)), name: NSWindow.willMiniaturizeNotification, object: window)
            center.addObserver(self, selector: #selector(handleVisibilityChange(_:)), name: NSWindow.didDeminiaturizeNotification, object: window)
            center.addObserver(self, selector: #selector(handleVisibilityChange(_:)), name: NSWindow.willCloseNotification, object: window)
            center.addObserver(self, selector: #selector(handleVisibilityChange(_:)), name: NSApplication.didHideNotification, object: nil)
            center.addObserver(self, selector: #selector(handleVisibilityChange(_:)), name: NSApplication.didUnhideNotification, object: nil)
        }
    }

    @objc private func handleVisibilityChange(_ notification: Notification) {
        syncAnimationPlaybackState()
    }

    override func scrollWheel(with event: NSEvent) {
        guard !isHiddenOrHasHiddenAncestor else { return }
        super.scrollWheel(with: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor else { return nil }
        return super.hitTest(point)
    }
}

private struct InterviewProjectDocWebView: NSViewRepresentable {
    @Environment(\.isPaneVisible) private var isPaneVisible
    let docKey: String
    let html: String
    let sourceDirectory: URL
    let initialScrollY: Double
    var scrollToTopTrigger: Int = 0
    var headingJumpRequest: (id: UUID, index: Int)? = nil
    var findCommand: DocFindCommand? = nil
    var onScrollYChange: (Double) -> Void
    var onHeadingsChange: (([DocTOCHeading]) -> Void)? = nil
    var onOpenQuestionByDisplayID: (String) -> Void

    static var webAssetsDirectory: URL? {
        #if SWIFT_PACKAGE
        Bundle.module.url(forResource: "WebAssets", withExtension: nil)
        #else
        Bundle.main.url(forResource: "WebAssets", withExtension: nil)
        #endif
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            sourceDirectory: sourceDirectory,
            initialScrollY: initialScrollY,
            lastScrollToTopTrigger: scrollToTopTrigger,
            onScrollYChange: onScrollYChange,
            onHeadingsChange: onHeadingsChange,
            onOpenQuestionByDisplayID: onOpenQuestionByDisplayID
        )
    }

    private static let assetBaseURL = URL(string: "way2offer-asset://local/")!

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(WebAssetsSchemeHandler(), forURLScheme: "way2offer-asset")
        config.userContentController.add(WeakScriptMessageHandler(target: context.coordinator), name: "way2offer")
        let webView = VisibilityAwareWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        AppKitVisibility.sync(webView, isVisible: isPaneVisible)
        context.coordinator.loadedKey = docKey
        webView.loadHTMLString(html, baseURL: Self.assetBaseURL)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        AppKitVisibility.sync(webView, isVisible: isPaneVisible)
        (webView as? VisibilityAwareWebView)?.syncAnimationPlaybackState()
        context.coordinator.sourceDirectory = sourceDirectory
        context.coordinator.onScrollYChange = onScrollYChange
        context.coordinator.onHeadingsChange = onHeadingsChange
        context.coordinator.onOpenQuestionByDisplayID = onOpenQuestionByDisplayID
        if context.coordinator.loadedKey != docKey {
            context.coordinator.loadedKey = docKey
            context.coordinator.initialScrollY = initialScrollY
            context.coordinator.lastScrollToTopTrigger = scrollToTopTrigger
            webView.loadHTMLString(html, baseURL: Self.assetBaseURL)
        } else if context.coordinator.lastScrollToTopTrigger != scrollToTopTrigger {
            context.coordinator.lastScrollToTopTrigger = scrollToTopTrigger
            webView.evaluateJavaScript("window.scrollTo({ top: 0, behavior: 'smooth' });", completionHandler: nil)
        }
        if let jump = headingJumpRequest, context.coordinator.lastHeadingJumpID != jump.id {
            context.coordinator.lastHeadingJumpID = jump.id
            webView.evaluateJavaScript("window.__jumpToHeading && window.__jumpToHeading(\(jump.index));", completionHandler: nil)
        }
        if let find = findCommand, context.coordinator.lastFindCommandID != find.id {
            context.coordinator.lastFindCommandID = find.id
            if let data = try? JSONEncoder().encode(find.query),
               let jsonStr = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.__findInDoc && window.__findInDoc(\(jsonStr), \(find.backwards ? "true" : "false"));", completionHandler: nil)
            }
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "way2offer")
        webView.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var loadedKey = ""
        var sourceDirectory: URL
        var initialScrollY: Double
        var lastScrollToTopTrigger: Int
        var lastHeadingJumpID: UUID?
        var lastFindCommandID: UUID?
        var onScrollYChange: (Double) -> Void
        var onHeadingsChange: (([DocTOCHeading]) -> Void)?
        var onOpenQuestionByDisplayID: (String) -> Void

        init(
            sourceDirectory: URL,
            initialScrollY: Double,
            lastScrollToTopTrigger: Int,
            onScrollYChange: @escaping (Double) -> Void,
            onHeadingsChange: (([DocTOCHeading]) -> Void)?,
            onOpenQuestionByDisplayID: @escaping (String) -> Void
        ) {
            self.sourceDirectory = sourceDirectory
            self.initialScrollY = initialScrollY
            self.lastScrollToTopTrigger = lastScrollToTopTrigger
            self.onScrollYChange = onScrollYChange
            self.onHeadingsChange = onHeadingsChange
            self.onOpenQuestionByDisplayID = onOpenQuestionByDisplayID
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            (webView as? VisibilityAwareWebView)?.syncAnimationPlaybackState(force: true)
            let y = initialScrollY > 0 ? Int(initialScrollY.rounded()) : 0
            webView.evaluateJavaScript("window.__restoreScroll ? window.__restoreScroll(\(y)) : window.scrollTo(0, \(y));", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let dict = message.body as? [String: Any], let type = dict["type"] as? String else { return }
            switch type {
            case "openQuestion":
                if let displayID = dict["displayID"] as? String, !displayID.isEmpty {
                    onOpenQuestionByDisplayID(displayID)
                }
            case "openFile":
                if let href = dict["href"] as? String, !href.isEmpty {
                    let pathPart = href.components(separatedBy: "#").first ?? href
                    let decoded = pathPart.removingPercentEncoding ?? pathPart
                    Self.revealConfinedFile(relativePath: decoded, within: sourceDirectory)
                }
            case "scroll":
                guard !(message.webView?.isHiddenOrHasHiddenAncestor ?? true) else { return }
                if let y = dict["y"] as? Double {
                    onScrollYChange(y)
                }
            case "headings":
                if let rawItems = dict["items"] as? [[String: Any]] {
                    let parsed = rawItems.compactMap { item -> DocTOCHeading? in
                        guard let idx = item["index"] as? Int,
                              let level = item["level"] as? Int,
                              let text = item["text"] as? String else { return nil }
                        return DocTOCHeading(index: idx, level: level, text: text)
                    }
                    onHeadingsChange?(parsed)
                }
            default:
                break
            }
        }

        private static func revealConfinedFile(relativePath: String, within baseDirectory: URL) {
            guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else { return }
            let canonicalBase = URL(fileURLWithPath: baseDirectory.path, isDirectory: true)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            let resolved = URL(fileURLWithPath: relativePath, relativeTo: canonicalBase)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            let prefix = canonicalBase.path.hasSuffix("/") ? canonicalBase.path : canonicalBase.path + "/"
            guard resolved.path.hasPrefix(prefix),
                  FileManager.default.fileExists(atPath: resolved.path) else { return }
            // Reveal in Finder instead of executing arbitrary files/scripts from untrusted Markdown.
            NSWorkspace.shared.activateFileViewerSelecting([resolved])
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if url.scheme == "way2offer", url.host == "question" {
                let displayID = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !displayID.isEmpty { onOpenQuestionByDisplayID(displayID) }
                decisionHandler(.cancel)
                return
            }
            if url.scheme == "http" || url.scheme == "https" {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            if url.isFileURL {
                if let webAssets = InterviewProjectDocWebView.webAssetsDirectory,
                   url.path.hasPrefix(webAssets.path) {
                    let rel = String(url.path.dropFirst(webAssets.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    Self.revealConfinedFile(relativePath: rel, within: sourceDirectory)
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.cancel)
        }
    }
}

final class WebAssetsSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let assetsDir = InterviewProjectDocWebView.webAssetsDirectory else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let name = url.lastPathComponent
        let fileURL = assetsDir.appendingPathComponent(name)
        guard !name.isEmpty,
              fileURL.standardizedFileURL.path.hasPrefix(assetsDir.standardizedFileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = fileURL.pathExtension.lowercased() == "js" ? "application/javascript" : "application/octet-stream"
        let response = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8")
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

private struct DocTOCPopover: View {
    let headings: [DocTOCHeading]
    var onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("文档目录")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Text("\(headings.count) 节")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DQStyle.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().overlay(DQStyle.line)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(headings) { item in
                        Button { onSelect(item.index) } label: {
                            Text(item.text)
                                .font(.system(size: item.level <= 2 ? 12.5 : 11.5, weight: item.level == 1 ? .semibold : .regular))
                                .foregroundStyle(item.level <= 2 ? DQStyle.ink : DQStyle.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.leading, CGFloat(max(0, item.level - 1) * 12))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .frame(width: 280, height: min(380, CGFloat(headings.count * 28 + 56)))
    }
}

private struct DocFindBar: View {
    @Binding var query: String
    var focused: FocusState<Bool>.Binding
    var onFind: (_ backwards: Bool) -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
            TextField("在文档中查找…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused(focused)
                .onSubmit { onFind(false) }
                .onKeyPress(.escape) { onClose(); return .handled }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                }.buttonStyle(.plain)
            }
            Button { onFind(true) } label: {
                Image(systemName: "chevron.up").font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(DQIconButtonStyle())
            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("上一个")
            Button { onFind(false) } label: {
                Image(systemName: "chevron.down").font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(DQIconButtonStyle())
            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("下一个 (Enter)")
            Button { onClose() } label: {
                Image(systemName: "xmark").font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(DQIconButtonStyle())
            .help("关闭查找 (Esc)")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(DQStyle.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(DQStyle.line).frame(height: 1) }
    }
}

struct InterviewExperienceDocView: View {
    let doc: InterviewExperienceDoc
    @ObservedObject var store: InterviewStore
    @Binding var focusDetail: Bool
    var showFocusToggle: Bool = true
    var initialScrollY: Double
    var onScrollYChange: (Double) -> Void
    var onOpenQuestionByDisplayID: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isPaneVisible) private var isPaneVisible
    @AppStorage(DQAppearance.storageKey) private var storedAppearance = ""
    @State private var loadedDoc: (key: String, html: String)?
    @State private var loadFailed = false
    @State private var scrollToTopTrigger = 0
    @State private var headings: [DocTOCHeading] = []
    @State private var showTOC = false
    @State private var headingJumpRequest: (id: UUID, index: Int)? = nil
    @State private var showFindBar = false
    @State private var findQuery = ""
    @State private var findCommand: DocFindCommand? = nil
    @FocusState private var findFocused: Bool

    private var isDarkAppearance: Bool {
        storedAppearance == DQAppearance.dark.rawValue || (storedAppearance.isEmpty && colorScheme == .dark)
    }
    private var sourceURL: URL? {
        store.root.flatMap { InterviewExperienceDocs.resolvedSourceURL(for: doc, libraryRoot: $0) }
    }
    private var expRecord: InterviewRecord? {
        store.experiences.first(where: { $0.text("id") == doc.experienceID })
    }
    private var expName: String { expRecord?.text("name") ?? doc.experienceID }
    private var expKindTitle: String { (InterviewExperienceKind(rawValue: expRecord?.text("kind") ?? "") ?? .internship).title }
    private var confTitle: String? {
        guard let raw = expRecord?.text("confidentiality"), !raw.isEmpty,
              let c = InterviewExperienceConfidentiality(rawValue: raw) else { return nil }
        return c.title
    }
    private var workspaceURL: URL? {
        let path = expRecord?.text("workspace_root").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }
    private var renderKey: String {
        "exp-\(doc.id)-\(isDarkAppearance ? "d" : "l")-\(store.reloadRevision)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "briefcase").font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.accent)
                    Text(doc.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DQStyle.ink)
                        .lineLimit(1)
                    Text("\(expKindTitle) · \(expName)")
                        .font(.system(size: 10.5, weight: .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(DQStyle.soft, in: Capsule())
                    if let confTitle {
                        Text(confTitle)
                            .font(.system(size: 10.5)).foregroundStyle(DQStyle.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(DQStyle.track, in: Capsule())
                    }
                }
                Spacer(minLength: 4)
                if !headings.isEmpty {
                    Button { showTOC.toggle() } label: {
                        Label("目录", systemImage: "list.bullet.indent")
                            .font(.system(size: 11.5)).lineLimit(1).fixedSize()
                    }
                    .buttonStyle(DQButtonStyle())
                    .popover(isPresented: $showTOC, arrowEdge: .bottom) {
                        DocTOCPopover(headings: headings) { idx in
                            headingJumpRequest = (UUID(), idx)
                            showTOC = false
                        }
                    }
                }
                Button {
                    showFindBar.toggle()
                    if showFindBar { findFocused = true }
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(DQIconButtonStyle())
                .disabled(loadedDoc == nil)
                .help("页内查找 (⌘F)")
                if let rootURL = workspaceURL {
                    Button { NSWorkspace.shared.open(rootURL) } label: {
                        Label("打开工作区", systemImage: "folder").font(.system(size: 11.5)).lineLimit(1).fixedSize()
                    }.buttonStyle(DQButtonStyle()).help(rootURL.path)
                }
                Button {
                    scrollToTopTrigger += 1
                    onScrollYChange(0)
                } label: {
                    Image(systemName: "arrow.up.to.line")
                }
                .buttonStyle(DQIconButtonStyle())
                .disabled(loadedDoc == nil)
                .help("回到顶部")
                if showFocusToggle {
                    Button { focusDetail.toggle() } label: {
                        Image(systemName: focusDetail ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }.buttonStyle(DQIconButtonStyle()).help(focusDetail ? "还原三栏视图" : "宽屏专注查看")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Rectangle().fill(DQStyle.line).frame(height: 1)

            if showFindBar {
                DocFindBar(
                    query: $findQuery,
                    focused: $findFocused,
                    onFind: { backwards in
                        let q = findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        findCommand = DocFindCommand(id: UUID(), query: q, backwards: backwards)
                    },
                    onClose: { showFindBar = false }
                )
            }

            if let loaded = loadedDoc, let url = sourceURL {
                InterviewProjectDocWebView(
                    docKey: loaded.key, html: loaded.html, sourceDirectory: url.deletingLastPathComponent(),
                    initialScrollY: initialScrollY, scrollToTopTrigger: scrollToTopTrigger,
                    headingJumpRequest: headingJumpRequest, findCommand: findCommand,
                    onScrollYChange: onScrollYChange, onHeadingsChange: { headings = $0 },
                    onOpenQuestionByDisplayID: onOpenQuestionByDisplayID
                )
                .id(doc.id)
            } else if loadFailed {
                InterviewEmptyState(icon: "doc.questionmark", title: "无法读取实习/正职文档", detail: sourceURL?.path ?? "未找到文档源文件。")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("正在加载实习/正职文档…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 250, maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: .way2offerFindInDoc)) { note in
            guard isPaneVisible else { return }
            if let target = note.object as? String, target != "exp:" + doc.id { return }
            showFindBar = true
            findFocused = true
        }
        .task(id: renderKey) {
            loadFailed = false
            guard let url = sourceURL else { loadedDoc = nil; loadFailed = true; return }
            let targetKey = renderKey, docID = "exp-" + doc.id, isDark = isDarkAppearance
            let displayIDs = Set(store.questions.map(\.displayID).filter { !$0.isEmpty })
            let html = await Task.detached(priority: .userInitiated) {
                InterviewProjectDocRenderer.cachedHTML(docID: docID, sourceURL: url, questionDisplayIDs: displayIDs, isDark: isDark)
            }.value
            guard !Task.isCancelled else { return }
            if let html { loadedDoc = (targetKey, html) } else { loadedDoc = nil; loadFailed = true }
        }
    }
}
