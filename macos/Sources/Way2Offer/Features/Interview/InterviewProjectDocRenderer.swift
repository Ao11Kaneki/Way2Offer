import Foundation

enum InterviewProjectDocRenderer {
    /// Pre-processes a project Markdown document for WKWebView rendering:
    /// - Strips YAML frontmatter
    /// - Embeds local images (including animated SVGs) as base64 data URIs
    /// - Converts Obsidian `[[#Heading|Alias]]` anchor links
    /// - Converts question display IDs (e.g. `OF-001`) into interactive pills
    static func preprocessMarkdown(
        _ raw: String,
        sourceDirectory: URL,
        questionDisplayIDs: Set<String>
    ) -> String {
        let lines = raw.components(separatedBy: "\n")
        var out: [String] = []
        out.reserveCapacity(lines.count)

        var idx = 0
        if let first = lines.first, first.trimmingCharacters(in: .whitespacesAndNewlines) == "---" {
            idx = 1
            while idx < lines.count {
                let t = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                idx += 1
                if t == "---" || t == "..." { break }
            }
        }

        var fenceChar: Character?
        var fenceLen = 0
        var prevWasBlockquote = false
        var prevBlockquoteIsCallout = false
        var imageCache: [String: EmbeddedImage] = [:]

        while idx < lines.count {
            let line = lines[idx]
            idx += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let fc = fenceChar {
                out.append(line)
                if isClosingFence(trimmed, char: fc, minLen: fenceLen) {
                    fenceChar = nil
                    fenceLen = 0
                }
                continue
            }
            if let open = openingFence(trimmed) {
                if prevWasBlockquote {
                    out.append("")
                    prevWasBlockquote = false
                    prevBlockquoteIsCallout = false
                }
                fenceChar = open.0
                fenceLen = open.1
                out.append(line)
                continue
            }

            let isBlockquote = trimmed.hasPrefix(">")
            if prevWasBlockquote && !isBlockquote && !trimmed.isEmpty {
                if prevBlockquoteIsCallout || shouldBreakBlockquote(trimmed) {
                    out.append("")
                }
                prevWasBlockquote = false
                prevBlockquoteIsCallout = false
            } else if trimmed.isEmpty {
                prevWasBlockquote = false
                prevBlockquoteIsCallout = false
            }
            if isBlockquote {
                prevWasBlockquote = true
                if trimmed.contains("📌") { prevBlockquoteIsCallout = true }
            }

            var processed = rewriteLocalImages(in: line, baseDir: sourceDirectory, cache: &imageCache)
            processed = rewriteObsidianLinks(in: processed, questionDisplayIDs: questionDisplayIDs)
            processed = rewriteQuestionTokens(in: processed, questionDisplayIDs: questionDisplayIDs)
            out.append(processed)
        }
        return out.joined(separator: "\n")
    }

    private nonisolated(unsafe) static let htmlCache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 16
        return cache
    }()

    static func cachedHTML(
        docID: String,
        sourceURL: URL,
        questionDisplayIDs: Set<String>,
        isDark: Bool
    ) -> String? {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let idsSignature = InterviewBankCatalog.suffix(questionDisplayIDs.sorted().joined(separator: ","))
        let key = "\(docID)|\(Int(mtime))|\(isDark ? "d" : "l")|\(idsSignature)" as NSString
        if let cached = htmlCache.object(forKey: key) {
            return cached as String
        }
        guard let raw = try? String(contentsOf: sourceURL, encoding: .utf8) else { return nil }
        let preprocessed = preprocessMarkdown(
            raw,
            sourceDirectory: sourceURL.deletingLastPathComponent(),
            questionDisplayIDs: questionDisplayIDs
        )
        let html = buildHTML(preprocessedMarkdown: preprocessed, isDark: isDark)
        htmlCache.setObject(html as NSString, forKey: key)
        return html
    }

    static func invalidateCache() {
        htmlCache.removeAllObjects()
    }

    static func buildHTML(
        preprocessedMarkdown: String,
        isDark: Bool,
        initialScrollY: Double = 0
    ) -> String {
        let mdJSON = encodeJSONString(preprocessedMarkdown)
        let themeClass = isDark ? "dark" : "light"
        let mermaidTheme = isDark ? "dark" : "default"
        return """
        <!DOCTYPE html>
        <html lang="zh-CN" class="\(themeClass)">
        <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src way2offer-asset: 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: way2offer-asset:; font-src data: way2offer-asset:; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none';" />
        <style>
        \(cssStyles)
        </style>
        </head>
        <body>
        <article id="content" class="markdown-body"></article>
        <div id="lightbox" class="lightbox" onclick="closeLightbox()">
          <div class="lightbox-inner" onclick="event.stopPropagation()">
            <button class="lightbox-close" onclick="closeLightbox()" title="关闭 (Esc)">×</button>
            <div id="lightbox-body"></div>
          </div>
        </div>
        <script src="marked.min.js"></script>
        <script src="katex.min.js"></script>
        <script>
        const RAW_MD = \(mdJSON);
        const INITIAL_SCROLL_Y = \(Int(initialScrollY.rounded()));
        const MERMAID_THEME = "\(mermaidTheme)";
        \(jsRuntime)
        </script>
        </body>
        </html>
        """
    }
}

extension InterviewProjectDocRenderer {
    private static func openingFence(_ trimmed: String) -> (Character, Int)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        return (first, count)
    }

    private static func isClosingFence(_ trimmed: String, char: Character, minLen: Int) -> Bool {
        let count = trimmed.prefix { $0 == char }.count
        return count >= minLen && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Prevent CommonMark lazy blockquote continuation from swallowing following lists (`2.`/`3.`) or headings.
    private static func shouldBreakBlockquote(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("![") { return true }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") { return true }
        let digits = trimmed.prefix(while: \.isNumber)
        if !digits.isEmpty {
            let rest = trimmed.dropFirst(digits.count)
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") { return true }
        }
        return false
    }

    private struct EmbeddedImage {
        let src: String
        let animatedSrc: String?
    }

    private static func rewriteLocalImages(
        in line: String,
        baseDir: URL,
        cache: inout [String: EmbeddedImage]
    ) -> String {
        guard line.contains("![") else { return line }
        guard let regex = try? NSRegularExpression(pattern: #"!\[([^\]]*)\]\(([^)]+)\)"#) else { return line }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return line }

        var result = line
        for match in matches.reversed() {
            let alt = ns.substring(with: match.range(at: 1))
            let rawTarget = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
            let cleaned = rawTarget.trimmingCharacters(in: CharacterSet(charactersIn: "<>\"'"))
            if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") || cleaned.hasPrefix("data:") {
                continue
            }
            let embedded: EmbeddedImage
            if let cached = cache[cleaned] {
                embedded = cached
            } else if let encoded = loadLocalImage(relativePath: cleaned, baseDir: baseDir) {
                cache[cleaned] = encoded
                embedded = encoded
            } else {
                continue
            }
            let escapedAlt = escapeHTML(alt)
            let extraAttrs: String
            if let animatedSrc = embedded.animatedSrc {
                extraAttrs = " data-static-src=\"\(embedded.src)\" data-animated-src=\"\(animatedSrc)\""
            } else {
                extraAttrs = ""
            }
            let replacement = "\n<figure class=\"doc-figure\"><img class=\"doc-img\" src=\"\(embedded.src)\"\(extraAttrs) alt=\"\(escapedAlt)\" /><figcaption>\(escapedAlt)</figcaption></figure>\n"
            if let swiftRange = Range(match.range, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }

    private static let allowedImageExtensions: Set<String> = ["svg", "png", "jpg", "jpeg", "webp", "gif"]
    private static let maxEmbeddedImageBytes = 15 * 1024 * 1024
    private static let svgAnimationRegex = try? NSRegularExpression(
        pattern: #"@keyframes\b|animation(?:-name)?\s*:|<(?:animate|animateTransform|animateMotion|set)\b"#,
        options: [.caseInsensitive]
    )
    private static let smilAnimationElementRegex = try? NSRegularExpression(
        pattern: #"<(?:animate|animateTransform|animateMotion|set)\b[^>]*(?:\/>|>[\s\S]*?<\/(?:animate|animateTransform|animateMotion|set)>)"#,
        options: [.caseInsensitive]
    )

    static func staticSVGData(from svgData: Data) -> Data? {
        guard let text = String(data: svgData, encoding: .utf8) else { return nil }
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard svgAnimationRegex?.firstMatch(in: text, range: fullRange) != nil else { return nil }
        var frozen = text
        if let smilRegex = smilAnimationElementRegex {
            let range = NSRange(frozen.startIndex..<frozen.endIndex, in: frozen)
            frozen = smilRegex.stringByReplacingMatches(in: frozen, range: range, withTemplate: "")
        }
        guard let closeRange = frozen.range(of: "</svg>", options: [.caseInsensitive, .backwards]) else {
            return nil
        }
        // Disable CSS animations/transitions so offscreen/hidden SVGs drop WebKit timers & CVDisplayLink.
        let freezeStyle = "<style>*,*::before,*::after{animation:none !important;transition:none !important;}</style>"
        frozen.insert(contentsOf: freezeStyle, at: closeRange.lowerBound)
        return frozen.data(using: .utf8)
    }

    private static func loadLocalImage(relativePath: String, baseDir: URL) -> EmbeddedImage? {
        let decoded = relativePath.removingPercentEncoding ?? relativePath
        guard !decoded.isEmpty, !decoded.hasPrefix("/") else { return nil }
        let canonicalBase = URL(fileURLWithPath: baseDir.path, isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let resolved = URL(fileURLWithPath: decoded, relativeTo: canonicalBase)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let basePrefix = canonicalBase.path.hasSuffix("/") ? canonicalBase.path : canonicalBase.path + "/"
        guard resolved.path.hasPrefix(basePrefix) else { return nil }
        let ext = resolved.pathExtension.lowercased()
        guard allowedImageExtensions.contains(ext) else { return nil }
        if let size = (try? resolved.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
           size <= 0 || size > maxEmbeddedImageBytes {
            return nil
        }
        guard let data = try? Data(contentsOf: resolved),
              !data.isEmpty, data.count <= maxEmbeddedImageBytes else { return nil }
        let mime: String = switch ext {
        case "svg": "image/svg+xml"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "webp": "image/webp"
        case "gif": "image/gif"
        default: ""
        }
        guard !mime.isEmpty else { return nil }
        let originalURI = "data:\(mime);base64,\(data.base64EncodedString())"
        if ext == "svg", let frozenData = staticSVGData(from: data) {
            let staticURI = "data:image/svg+xml;base64,\(frozenData.base64EncodedString())"
            return EmbeddedImage(src: staticURI, animatedSrc: originalURI)
        }
        return EmbeddedImage(src: originalURI, animatedSrc: nil)
    }

    private static func rewriteObsidianLinks(in line: String, questionDisplayIDs: Set<String>) -> String {
        guard line.contains("[[") else { return line }
        guard let regex = try? NSRegularExpression(pattern: #"\[\[([^\[\]]+)\]\]"#) else { return line }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return line }

        var result = line
        for match in matches.reversed() {
            let inner = ns.substring(with: match.range(at: 1))
            let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let target = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let label = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : target

            let html: String
            if target.hasPrefix("#") {
                let heading = String(target.dropFirst()).trimmingCharacters(in: .whitespaces)
                let display = parts.count > 1 ? label : heading
                html = "<a class=\"doc-anchor\" href=\"#\" data-heading=\"\(escapeAttr(heading))\">\(escapeHTML(display))</a>"
            } else if questionDisplayIDs.contains(label) {
                html = "<a class=\"q-link\" href=\"way2offer://question/\(escapeAttr(label))\" data-qid=\"\(escapeAttr(label))\">\(escapeHTML(label))</a>"
            } else {
                continue
            }
            if let swiftRange = Range(match.range, in: result) {
                result.replaceSubrange(swiftRange, with: html)
            }
        }
        return result
    }
}

extension InterviewProjectDocRenderer {
    private static func rewriteQuestionTokens(in line: String, questionDisplayIDs: Set<String>) -> String {
        guard !questionDisplayIDs.isEmpty else { return line }
        // Match backtick-wrapped (`OF-001`, `K8S-001`) or standalone display IDs, skipping HTML tags.
        guard let regex = try? NSRegularExpression(pattern: #"`([A-Z][A-Z0-9]{0,15}-\d{1,6})`|(?<![A-Za-z0-9_/"'=-])([A-Z][A-Z0-9]{0,15}-\d{1,6})(?![A-Za-z0-9_-])"#) else {
            return line
        }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return line }

        var result = line
        for match in matches.reversed() {
            // Skip matches inside an existing HTML tag (e.g. data-qid="OF-001") OR inside an existing <a ...>...</a> link
            let before = ns.substring(to: match.range.location)
            if let lastOpen = before.lastIndex(of: "<"),
               (before.lastIndex(of: ">").map { $0 < lastOpen } ?? true) {
                continue
            }
            if let lastA = before.range(of: "<a", options: [.backwards, .caseInsensitive]) {
                let lastCloseA = before.range(of: "</a>", options: [.backwards, .caseInsensitive])
                if lastCloseA == nil || lastCloseA!.lowerBound < lastA.lowerBound {
                    continue
                }
            }
            let tokenRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            let token = ns.substring(with: tokenRange)
            guard questionDisplayIDs.contains(token) else { continue }
            let pill = "<a class=\"q-link\" href=\"way2offer://question/\(escapeAttr(token))\" data-qid=\"\(escapeAttr(token))\">\(escapeHTML(token))</a>"
            if let swiftRange = Range(match.range, in: result) {
                result.replaceSubrange(swiftRange, with: pill)
            }
        }
        return result
    }

    private static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttr(_ s: String) -> String {
        escapeHTML(s).replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func encodeJSONString(_ s: String) -> String {
        guard let data = try? JSONEncoder().encode(s), let json = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return json.replacingOccurrences(of: "</", with: "<\\/")
    }

    private static let cssStyles = """
    :root {
      --bg: #ffffff; --fg: #111c2e; --muted: #55657d; --line: #dde4ee;
      --surface: #f5f7fa; --accent: #165a9e; --accent-soft: rgba(22,90,158,0.10);
      --code-bg: #eef2f7; --callout-bg: #e8f2fc; --callout-border: #165a9e;
      --highlight: rgba(22,90,158,0.16);
    }
    html.dark {
      --bg: #0d1524; --fg: #edf3fa; --muted: #8ea2be; --line: #243552;
      --surface: #141f33; --accent: #5eb7f2; --accent-soft: rgba(94,183,242,0.15);
      --code-bg: #18253b; --callout-bg: #173254; --callout-border: #5eb7f2;
      --highlight: rgba(94,183,242,0.22);
    }
    * { box-sizing: border-box; }
    html, body {
      margin: 0; padding: 0; background: var(--bg); color: var(--fg);
      font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "SF Pro Text", sans-serif;
      font-size: 14.5px; line-height: 1.72; -webkit-font-smoothing: antialiased;
    }
    .markdown-body { max-width: 920px; margin: 0 auto; padding: 18px 28px 64px; }
    h1, h2, h3, h4, h5 { margin: 1.5em 0 0.6em; line-height: 1.35; font-weight: 650; scroll-margin-top: 14px; }
    h1 { font-size: 1.65em; margin-top: 0.2em; padding-bottom: 0.35em; border-bottom: 1px solid var(--line); }
    h2 { font-size: 1.34em; padding-bottom: 0.28em; border-bottom: 1px solid var(--line); }
    h3 { font-size: 1.18em; }
    h4 { font-size: 1.06em; color: var(--fg); padding-left: 9px; border-left: 3px solid var(--accent); }
    h5 { font-size: 1.0em; color: var(--fg); margin: 1.15em 0 0.45em; line-height: 1.45; }
    .heading-flash { animation: hflash 1.4s ease-out; border-radius: 6px; }
    h4.heading-flash { border-radius: 0 6px 6px 0; }
    @keyframes hflash { 0% { background: var(--highlight); } 100% { background: transparent; } }
    p { margin: 0.7em 0; }
    hr { border: 0; border-top: 1px solid var(--line); margin: 1.6em 0; }
    ul, ol { padding-left: 1.5em; margin: 0.55em 0; }
    li { margin: 0.28em 0; }
    a { color: var(--accent); text-decoration: none; cursor: pointer; }
    a:hover { text-decoration: underline; }
    a.q-link {
      display: inline-flex; align-items: center; gap: 3px;
      padding: 1px 7px; margin: 0 2px; border-radius: 999px;
      background: var(--accent-soft); color: var(--accent);
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      font-size: 0.85em; font-weight: 600; text-decoration: none;
      border: 1px solid rgba(59,102,209,0.25); vertical-align: baseline;
      transition: background 0.12s ease;
    }
    a.q-link:hover { background: var(--accent); color: #fff; text-decoration: none; }
    code {
      font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 0.88em;
      background: var(--code-bg); padding: 0.14em 0.42em; border-radius: 5px;
    }
    pre {
      background: var(--surface); border: 1px solid var(--line); border-radius: 10px;
      padding: 13px 16px; overflow-x: auto; line-height: 1.55; margin: 0.9em 0;
    }
    pre code { background: transparent; padding: 0; font-size: 12.8px; }
    blockquote {
      margin: 0.9em 0; padding: 10px 14px; border-left: 3.5px solid var(--line);
      background: var(--surface); border-radius: 0 8px 8px 0; color: var(--muted);
    }
    blockquote.callout {
      border-left-color: var(--callout-border); background: var(--callout-bg); color: var(--fg);
    }
    blockquote p { margin: 0.3em 0; }
    table { width: 100%; border-collapse: collapse; margin: 1em 0; font-size: 13.5px; }
    th, td { border: 1px solid var(--line); padding: 8px 11px; text-align: left; vertical-align: top; }
    th { background: var(--surface); font-weight: 600; }
    .doc-figure {
      margin: 1.2em 0; padding: 12px; background: var(--surface);
      border: 1px solid var(--line); border-radius: 12px; text-align: center;
    }
    .doc-img { max-width: 100%; height: auto; border-radius: 8px; cursor: zoom-in; display: block; margin: 0 auto; }
    .doc-figure figcaption { margin-top: 8px; font-size: 12px; color: var(--muted); }
    .mermaid-wrap {
      margin: 1.2em 0; padding: 14px; background: var(--surface);
      border: 1px solid var(--line); border-radius: 12px; overflow-x: auto;
      text-align: center; cursor: zoom-in;
    }
    .mermaid-wrap svg { max-width: 100%; height: auto; }
    .mermaid-wrap svg foreignObject,
    .lightbox-inner svg foreignObject { overflow: visible; }
    .mermaid-wrap svg .cluster-label div,
    .mermaid-wrap svg .cluster-label span,
    .lightbox-inner svg .cluster-label div,
    .lightbox-inner svg .cluster-label span {
      max-width: none !important; white-space: nowrap !important; overflow: visible !important;
    }
    .lightbox {
      display: none; position: fixed; inset: 0; z-index: 9999;
      background: rgba(15,23,42,0.72); -webkit-backdrop-filter: blur(4px); backdrop-filter: blur(4px);
      align-items: center; justify-content: center; padding: 24px;
    }
    .lightbox.open { display: flex; }
    .lightbox-inner {
      position: relative; max-width: 94vw; max-height: 90vh; overflow: auto;
      background: var(--bg); border-radius: 14px; padding: 20px;
      box-shadow: 0 20px 60px rgba(0,0,0,0.35);
    }
    .lightbox-inner img { max-width: 88vw; max-height: 82vh; width: auto; height: auto; display: block; }
    .lightbox-inner svg { display: block; margin: 0 auto; }
    .katex { font-size: 1.04em; }
    .katex-display { display: block; text-align: center; margin: 1em 0; overflow-x: auto; }
    .lightbox-close {
      position: sticky; top: 0; float: right; border: 0; background: var(--surface);
      color: var(--fg); width: 28px; height: 28px; border-radius: 999px;
      font-size: 18px; line-height: 1; cursor: pointer; z-index: 2;
    }
    """
}

extension InterviewProjectDocRenderer {
    private static let jsRuntime = """
    function normalizeHeading(s) {
      return (s || '').replace(/\\s+/g, ' ').trim();
    }
    function escapeHtmlText(s) {
      return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
    }
    function sanitizeInto(container, html) {
      const parsed = new DOMParser().parseFromString(html, 'text/html');
      const blockedTags = new Set(['SCRIPT', 'IFRAME', 'OBJECT', 'EMBED', 'FORM', 'BASE', 'META', 'LINK', 'STYLE', 'FOREIGNOBJECT', 'AUDIO', 'VIDEO', 'SOURCE']);
      const walk = (node) => {
        for (const child of Array.from(node.childNodes)) {
          if (child.nodeType !== 1) continue;
          if (blockedTags.has(child.tagName.toUpperCase())) {
            child.remove();
            continue;
          }
          for (const attr of Array.from(child.attributes)) {
            const name = attr.name.toLowerCase();
            const val = (attr.value || '').trim();
            if (name.startsWith('on') || name === 'srcdoc') {
              child.removeAttribute(attr.name);
              continue;
            }
            if (name === 'href' || name === 'src' || name === 'xlink:href') {
              const lower = val.toLowerCase();
              const allowed = lower.startsWith('#') || lower.startsWith('http://') || lower.startsWith('https://')
                || lower.startsWith('way2offer://') || lower.startsWith('data:image/')
                || (!/^[a-z][a-z0-9+.-]*:/i.test(lower));
              if (!allowed) child.removeAttribute(attr.name);
            } else if (name === 'data-animated-src' || name === 'data-static-src') {
              if (!val.toLowerCase().startsWith('data:image/')) child.removeAttribute(attr.name);
            }
          }
          walk(child);
        }
      };
      walk(parsed.body);
      container.replaceChildren(...Array.from(parsed.body.childNodes));
    }
    let hostAnimationsActive = false;
    let syncAnimatedImages = () => {};
    let refreshVisibleAnimatedImages = () => {};
    window.__setAnimationsActive = (active) => {
      const next = !!active;
      if (hostAnimationsActive === next) return;
      hostAnimationsActive = next;
      if (next) refreshVisibleAnimatedImages();
      syncAnimatedImages();
    };
    function openLightbox(node) {
      const body = document.getElementById('lightbox-body');
      body.replaceChildren(node);
      document.getElementById('lightbox').classList.add('open');
      syncAnimatedImages();
    }
    function closeLightbox() {
      document.getElementById('lightbox').classList.remove('open');
      document.getElementById('lightbox-body').replaceChildren();
    }
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') closeLightbox();
    });

    (async function renderDoc() {
      marked.setOptions({ gfm: true, breaks: false });
      const mathSlots = [];
      const stashed = RAW_MD.replace(/(```[\\s\\S]*?```|`[^`\\n]+`|\\$\\$[\\s\\S]+?\\$\\$|\\$(?!\\s)(?:\\\\.|[^$\\\\\\n])+(?<!\\s)\\$)/g, (m) => {
        if (m.startsWith('`')) return m;
        const isDisplay = m.startsWith('$$');
        const tex = (isDisplay ? m.slice(2, -2) : m.slice(1, -1)).trim();
        if (!tex) return m;
        if (!isDisplay && /^\\d/.test(tex) && !/[\\\\^_{}=+\\-*/<>]/.test(tex)) return m;
        const idx = mathSlots.length;
        mathSlots.push({ tex, display: isDisplay });
        return 'WAY2OFFERMATH' + idx + 'END';
      });
      const root = document.getElementById('content');
      const parsed = marked.parse(stashed);
      const renderedHTML = parsed.replace(/WAY2OFFERMATH(\\d+)END/g, (_, i) => {
        const slot = mathSlots[Number(i)];
        if (!slot || !window.katex) return '';
        try {
          const rendered = katex.renderToString(slot.tex, { output: 'mathml', displayMode: slot.display, throwOnError: false });
          return slot.display ? '<div class="katex-display">' + rendered + '</div>' : rendered;
        } catch {
          return escapeHtmlText(slot.tex);
        }
      });
      sanitizeInto(root, renderedHTML);

      // Style interview callouts
      root.querySelectorAll('blockquote').forEach(bq => {
        if (bq.textContent && bq.textContent.includes('📌')) bq.classList.add('callout');
      });

      // Convert mermaid code blocks to lazy placeholders so text & SVGs paint immediately
      const mermaidWraps = [];
      root.querySelectorAll('pre > code.language-mermaid').forEach(code => {
        const pre = code.parentElement;
        const wrap = document.createElement('div');
        wrap.className = 'mermaid-wrap';
        wrap.dataset.source = code.textContent || '';
        wrap.innerHTML = '<div style="padding:18px;font-size:12px;color:var(--muted);">流程图加载中…</div>';
        pre.replaceWith(wrap);
        mermaidWraps.push(wrap);
      });

      // Play animated SVGs only while inside the viewport and while the host webview/window is visible.
      const animatedImgs = Array.from(root.querySelectorAll('img.doc-img[data-animated-src][data-static-src]'));
      const visibleAnimImgs = new Set();
      const isInViewport = (img) => {
        const r = img.getBoundingClientRect();
        const vh = window.innerHeight || document.documentElement.clientHeight || 0;
        return r.width > 0 && r.height > 0 && r.bottom >= -80 && r.top <= vh + 80;
      };
      refreshVisibleAnimatedImages = () => {
        visibleAnimImgs.clear();
        for (const img of animatedImgs) {
          if (isInViewport(img)) visibleAnimImgs.add(img);
        }
      };
      syncAnimatedImages = () => {
        const allowPlay = hostAnimationsActive;
        for (const img of animatedImgs) {
          const target = (allowPlay && visibleAnimImgs.has(img))
            ? img.dataset.animatedSrc
            : img.dataset.staticSrc;
          if (target && img.getAttribute('src') !== target) {
            img.setAttribute('src', target);
          }
        }
        const zoomImg = document.querySelector('#lightbox.open #lightbox-body img[data-animated-src][data-static-src]');
        if (zoomImg) {
          const target = allowPlay ? zoomImg.dataset.animatedSrc : zoomImg.dataset.staticSrc;
          if (target && zoomImg.getAttribute('src') !== target) {
            zoomImg.setAttribute('src', target);
          }
        }
      };
      if (animatedImgs.length > 0) {
        const animIO = new IntersectionObserver((entries) => {
          for (const entry of entries) {
            if (entry.isIntersecting) visibleAnimImgs.add(entry.target);
            else visibleAnimImgs.delete(entry.target);
          }
          syncAnimatedImages();
        }, { rootMargin: '80px 0px' });
        animatedImgs.forEach((img) => animIO.observe(img));
        refreshVisibleAnimatedImages();
      }

      // Lightbox click-to-zoom for animated SVGs & Mermaid diagrams
      root.querySelectorAll('img.doc-img').forEach(img => {
        img.addEventListener('click', () => {
          const zoomImg = document.createElement('img');
          if (img.dataset.animatedSrc && img.dataset.staticSrc) {
            zoomImg.dataset.animatedSrc = img.dataset.animatedSrc;
            zoomImg.dataset.staticSrc = img.dataset.staticSrc;
            zoomImg.src = hostAnimationsActive
              ? img.dataset.animatedSrc
              : img.dataset.staticSrc;
          } else {
            zoomImg.src = img.src;
          }
          zoomImg.alt = img.alt || '';
          openLightbox(zoomImg);
        });
      });
      mermaidWraps.forEach(wrap => {
        wrap.addEventListener('click', () => {
          const svg = wrap.querySelector('svg');
          if (!svg) return;
          const clone = svg.cloneNode(true);
          const vb = svg.viewBox && svg.viewBox.baseVal;
          const rect = svg.getBoundingClientRect();
          const baseW = (vb && vb.width > 0) ? vb.width : (rect.width || 600);
          const baseH = (vb && vb.height > 0) ? vb.height : (rect.height || 400);
          const scale = Math.min((window.innerWidth * 0.84) / baseW, (window.innerHeight * 0.78) / baseH, 2.2);
          clone.style.maxWidth = 'none';
          clone.setAttribute('width', String(Math.round(baseW * scale)));
          clone.setAttribute('height', String(Math.round(baseH * scale)));
          openLightbox(clone);
        });
      });

      let renderOne = async () => {};
      let mermaidReady = Promise.resolve();
      if (mermaidWraps.length > 0) {
        mermaidReady = new Promise((resolve) => {
          const loadMermaid = () => {
            const script = document.createElement('script');
            script.src = 'mermaid.min.js';
            script.async = true;
            script.onload = () => {
              if (!window.mermaid) { resolve(); return; }
              mermaid.initialize({
                startOnLoad: false,
                theme: MERMAID_THEME,
                securityLevel: 'strict',
                fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "SF Pro Text", sans-serif',
                flowchart: { useMaxWidth: true, htmlLabels: true, curve: 'basis', padding: 18, wrappingWidth: 360 }
              });
              const sanitizeMermaid = (raw) => raw
                .replace(/(["`]|<br\\s*\\/?>)(\\s*)(\\d+)\\.\\s+/gi, '$1$2$3.\\u200B ')
                .replace(/(["`]|<br\\s*\\/?>)(\\s*)([-*])\\s+/gi, '$1$2$3\\u200B ');
              let renderSeq = 0;
              renderOne = async (wrap) => {
                if (wrap.dataset.rendered) return;
                wrap.dataset.rendered = '1';
                const src = wrap.dataset.source || '';
                try {
                  const { svg } = await mermaid.render('mmd-' + (++renderSeq), sanitizeMermaid(src));
                  wrap.innerHTML = svg;
                } catch (err) {
                  console.error(err);
                  wrap.innerHTML = '<pre><code>' + src.replace(/</g, '&lt;') + '</code></pre>';
                }
              };
              const io = new IntersectionObserver((entries) => {
                entries.forEach(entry => {
                  if (entry.isIntersecting) {
                    io.unobserve(entry.target);
                    renderOne(entry.target);
                  }
                });
              }, { rootMargin: '500px 0px' });
              mermaidWraps.forEach(w => io.observe(w));
              resolve();
            };
            script.onerror = () => resolve();
            document.body.appendChild(script);
          };
          requestAnimationFrame(loadMermaid);
        });
      }

      // Heading anchor jumps: [[#Heading|Alias]], standard Markdown [text](#heading), and TOC jump API
      const headings = Array.from(root.querySelectorAll('h1,h2,h3,h4,h5,h6'));
      let anchorJumpSeq = 0;
      const jumpToElement = (found) => {
        if (!found) return;
        const seq = ++anchorJumpSeq;
        const snap = () => {
          found.scrollIntoView({ behavior: 'auto', block: 'start' });
          found.classList.remove('heading-flash');
          void found.offsetWidth;
          found.classList.add('heading-flash');
          found.addEventListener('animationend', () => found.classList.remove('heading-flash'), { once: true });
        };
        snap();
        const pendingBefore = mermaidWraps.filter(w =>
          !w.dataset.rendered && (w.compareDocumentPosition(found) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0
        );
        if (pendingBefore.length > 0) {
          mermaidReady.then(async () => {
            for (const w of pendingBefore) {
              if (seq !== anchorJumpSeq) return;
              await renderOne(w);
            }
            if (seq === anchorJumpSeq) {
              requestAnimationFrame(snap);
            }
          });
        }
      };
      const jumpToHeadingName = (rawName) => {
        const target = normalizeHeading(rawName);
        if (!target) return;
        const found = headings.find(h => normalizeHeading(h.textContent) === target)
          || headings.find(h => normalizeHeading(h.textContent).includes(target));
        jumpToElement(found);
      };
      window.__jumpToHeading = (index) => {
        if (typeof index === 'number' && index >= 0 && index < headings.length) {
          jumpToElement(headings[index]);
        }
      };
      window.__findInDoc = (query, backwards) => {
        if (!query) return false;
        return window.find(query, false, Boolean(backwards), true, false, false, false);
      };
      if (window.webkit?.messageHandlers?.way2offer) {
        const toc = headings
          .map((h, i) => ({ index: i, level: Number(h.tagName.slice(1)) || 2, text: (h.textContent || '').trim() }))
          .filter(item => item.level <= 4 && item.text.length > 0);
        window.webkit.messageHandlers.way2offer.postMessage({ type: 'headings', items: toc });
      }
      root.addEventListener('click', (e) => {
        const qLink = e.target.closest('a.q-link');
        if (qLink) {
          e.preventDefault();
          const qid = qLink.getAttribute('data-qid');
          if (qid && window.webkit?.messageHandlers?.way2offer) {
            window.webkit.messageHandlers.way2offer.postMessage({ type: 'openQuestion', displayID: qid });
          }
          return;
        }
        const anchor = e.target.closest('a.doc-anchor');
        if (anchor) {
          e.preventDefault();
          jumpToHeadingName(anchor.getAttribute('data-heading'));
          return;
        }
        const relLink = e.target.closest('a[href]');
        if (relLink) {
          const href = relLink.getAttribute('href') || '';
          if (href.startsWith('#') && href.length > 1) {
            e.preventDefault();
            let decoded = href.slice(1);
            try { decoded = decodeURIComponent(decoded); } catch {}
            jumpToHeadingName(decoded);
            return;
          }
          if (href && !href.startsWith('http://') && !href.startsWith('https://') && !href.startsWith('#') && !href.startsWith('way2offer://')) {
            e.preventDefault();
            if (window.webkit?.messageHandlers?.way2offer) {
              window.webkit.messageHandlers.way2offer.postMessage({ type: 'openFile', href });
            }
          }
        }
      });

      let restoring = false;
      let restoreTimer = null;
      const anchorBlocks = () => Array.from(root.querySelectorAll('h1,h2,h3,h4,h5,h6,p,li,pre,blockquote,table,figure,.mermaid-wrap'));
      let readAnchor = null;
      let readAnchorOffset = 0;
      const captureReadAnchor = () => {
        if (window.scrollY <= 4) { readAnchor = null; readAnchorOffset = 0; return; }
        const blocks = anchorBlocks();
        for (const el of blocks) {
          const r = el.getBoundingClientRect();
          if (r.bottom > 8) {
            readAnchor = el;
            readAnchorOffset = r.top;
            return;
          }
        }
      };
      let lastViewportWidth = window.innerWidth;
      let resizeTimer = null;
      window.addEventListener('resize', () => {
        if (Math.abs(window.innerWidth - lastViewportWidth) < 2) return;
        lastViewportWidth = window.innerWidth;
        if (!readAnchor || !readAnchor.isConnected) return;
        restoring = true;
        clearTimeout(restoreTimer);
        clearTimeout(resizeTimer);
        const snapToAnchor = () => {
          if (!readAnchor || !readAnchor.isConnected) return;
          const targetY = window.scrollY + readAnchor.getBoundingClientRect().top - readAnchorOffset;
          window.scrollTo(0, Math.max(0, Math.round(targetY)));
        };
        snapToAnchor();
        resizeTimer = setTimeout(() => {
          requestAnimationFrame(snapToAnchor);
          restoreTimer = setTimeout(() => {
            restoring = false;
            captureReadAnchor();
          }, 180);
        }, 60);
      });

      window.__restoreScroll = (y) => {
        restoring = true;
        clearTimeout(restoreTimer);
        window.scrollTo(0, y);
        restoreTimer = setTimeout(() => {
          restoring = false;
          captureReadAnchor();
        }, 350);
      };
      if (INITIAL_SCROLL_Y > 0) {
        requestAnimationFrame(() => window.__restoreScroll(INITIAL_SCROLL_Y));
      }
      let scrollTimer = null;
      window.addEventListener('scroll', () => {
        if (restoring) return;
        captureReadAnchor();
        clearTimeout(scrollTimer);
        scrollTimer = setTimeout(() => {
          if (!restoring && window.webkit?.messageHandlers?.way2offer) {
            window.webkit.messageHandlers.way2offer.postMessage({ type: 'scroll', y: window.scrollY });
          }
        }, 180);
      }, { passive: true });
    })();
    """
}
