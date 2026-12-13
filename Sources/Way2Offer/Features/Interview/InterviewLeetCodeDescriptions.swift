import Foundation
import SwiftUI

enum InterviewLeetCodeDescriptions {
    static let cachePath = "data/leetcode-descriptions.json"

    struct InlineRun: Equatable, Sendable {
        var text: String
        var bold: Bool = false
        var italic: Bool = false
        var code: Bool = false
        var underline: Bool = false
    }

    enum Block: Equatable, Sendable {
        case paragraph([InlineRun])
        case bullet([InlineRun])
        case ordered(Int, [InlineRun])
        case exampleBox([InlineRun])
        case image(URL)
    }

    static func loadCache(libraryRoot: URL?) -> [String: String] {
        guard let root = libraryRoot else { return [:] }
        let url = root.appendingPathComponent(cachePath)
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    static func saveCache(_ cache: [String: String], libraryRoot: URL?) {
        guard let root = libraryRoot else { return }
        let url = root.appendingPathComponent(cachePath)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(cache) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func fetchHTML(slug: String) async throws -> String {
        let cleanSlug = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSlug.isEmpty else {
            throw InterviewError.message("该题缺少力扣题目标识。")
        }
        if let cnHTML = try? await queryGraphQL(
            endpoint: "https://leetcode.cn/graphql/",
            origin: "https://leetcode.cn",
            slug: cleanSlug,
            preferTranslated: true
        ), !cnHTML.isEmpty {
            return cnHTML
        }
        if let comHTML = try? await queryGraphQL(
            endpoint: "https://leetcode.com/graphql/",
            origin: "https://leetcode.com",
            slug: cleanSlug,
            preferTranslated: false
        ), !comHTML.isEmpty {
            return comHTML
        }
        throw InterviewError.message("未能拉取题目描述，请检查网络或点击「力扣原题」查看。")
    }

    private static func queryGraphQL(
        endpoint: String,
        origin: String,
        slug: String,
        preferTranslated: Bool
    ) async throws -> String {
        guard let url = URL(string: endpoint) else { return "" }
        let query = preferTranslated
            ? "query questionData($titleSlug: String!) { question(titleSlug: $titleSlug) { translatedContent content } }"
            : "query questionData($titleSlug: String!) { question(titleSlug: $titleSlug) { content } }"
        let body: [String: Any] = [
            "operationName": "questionData",
            "variables": ["titleSlug": slug],
            "query": query
        ]
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("\(origin)/problems/\(slug)/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = json["data"] as? [String: Any],
              let question = payload["question"] as? [String: Any] else {
            return ""
        }
        if preferTranslated,
           let translated = question["translatedContent"] as? String,
           !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return translated
        }
        return (question["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let hiddenBlockRegex = try! NSRegularExpression(pattern: #"(?is)<!--.*?-->|<script\b[^>]*>.*?</script>|<style\b[^>]*>.*?</style>"#)
    private static let supRegex = try! NSRegularExpression(pattern: #"(?is)<sup\b[^>]*>(.*?)</sup>"#)
    private static let subRegex = try! NSRegularExpression(pattern: #"(?is)<sub\b[^>]*>(.*?)</sub>"#)
    private static let tagTokenRegex = try! NSRegularExpression(pattern: #"(?s)<(/?)([a-zA-Z0-9]+)([^>]*)>"#)
    private static let imgSrcRegex = try! NSRegularExpression(pattern: #"(?is)\bsrc\s*=\s*["']([^"']+)["']"#)
    private static let numericEntityRegex = try! NSRegularExpression(pattern: #"&#(x?[0-9a-fA-F]+);"#)

    static func parseBlocks(fromHTML rawHTML: String) -> [Block] {
        var html = hiddenBlockRegex.stringByReplacingMatches(
            in: rawHTML,
            range: NSRange(location: 0, length: (rawHTML as NSString).length),
            withTemplate: ""
        )
        html = replaceScripts(in: html, regex: supRegex, map: superscriptMap, fallbackPrefix: "^")
        html = replaceScripts(in: html, regex: subRegex, map: subscriptMap, fallbackPrefix: "_")

        let ns = html as NSString
        let matches = tagTokenRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))

        var blocks: [Block] = []
        var buffer: [InlineRun] = []
        var boldDepth = 0
        var italicDepth = 0
        var codeDepth = 0
        var underlineDepth = 0
        var preDepth = 0
        var exampleDivDepth = 0
        var listStack: [(ordered: Bool, count: Int)] = []
        var inListItem = false
        var itemOrdered = false
        var itemNumber = 0
        var cursor = 0

        func appendText(_ raw: String) {
            let decoded = decodeEntities(raw)
            guard !decoded.isEmpty else { return }
            let normalized: String
            if preDepth > 0 {
                normalized = decoded
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
            } else {
                normalized = decoded.replacingOccurrences(of: #"[\t\r\n ]+"#, with: " ", options: .regularExpression)
            }
            guard !normalized.isEmpty else { return }
            buffer.append(InlineRun(
                text: normalized,
                bold: boldDepth > 0,
                italic: italicDepth > 0,
                code: codeDepth > 0 && preDepth == 0,
                underline: underlineDepth > 0
            ))
        }

        func appendLineBreak() {
            buffer.append(InlineRun(text: "\u{2028}"))
        }

        func flushBuffer(asExample: Bool = false) {
            let runs = finalizeRuns(buffer, preserveWhitespace: preDepth > 0)
            buffer.removeAll(keepingCapacity: true)
            guard !runs.isEmpty else { return }
            if asExample || preDepth > 0 || exampleDivDepth > 0 {
                blocks.append(.exampleBox(runs))
            } else if inListItem {
                blocks.append(itemOrdered ? .ordered(itemNumber, runs) : .bullet(runs))
            } else {
                blocks.append(.paragraph(runs))
            }
        }

        for m in matches {
            if m.range.location > cursor {
                appendText(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            }
            let isClosing = ns.substring(with: m.range(at: 1)) == "/"
            let tag = ns.substring(with: m.range(at: 2)).lowercased()
            let attrs = ns.substring(with: m.range(at: 3))

            switch tag {
            case "strong", "b":
                boldDepth = isClosing ? max(0, boldDepth - 1) : boldDepth + 1
            case "em", "i":
                italicDepth = isClosing ? max(0, italicDepth - 1) : italicDepth + 1
            case "code":
                codeDepth = isClosing ? max(0, codeDepth - 1) : codeDepth + 1
            case "u":
                underlineDepth = isClosing ? max(0, underlineDepth - 1) : underlineDepth + 1
            case "br":
                if !isClosing { appendLineBreak() }
            case "pre":
                if isClosing {
                    flushBuffer(asExample: true)
                    preDepth = max(0, preDepth - 1)
                } else {
                    flushBuffer()
                    preDepth += 1
                }
            case "div":
                if isClosing {
                    if exampleDivDepth == 1 {
                        flushBuffer(asExample: true)
                        exampleDivDepth = 0
                    } else if exampleDivDepth > 1 {
                        exampleDivDepth -= 1
                    } else {
                        flushBuffer()
                    }
                } else if exampleDivDepth > 0 {
                    exampleDivDepth += 1
                } else if attrs.localizedCaseInsensitiveContains("example-block") {
                    flushBuffer()
                    exampleDivDepth = 1
                } else {
                    flushBuffer()
                }
            case "ul", "ol":
                flushBuffer()
                inListItem = false
                if isClosing {
                    if !listStack.isEmpty { listStack.removeLast() }
                } else {
                    listStack.append((ordered: tag == "ol", count: 0))
                }
            case "li":
                flushBuffer()
                if isClosing {
                    inListItem = false
                } else {
                    inListItem = true
                    if !listStack.isEmpty {
                        listStack[listStack.count - 1].count += 1
                        itemOrdered = listStack[listStack.count - 1].ordered
                        itemNumber = listStack[listStack.count - 1].count
                    } else {
                        itemOrdered = false
                        itemNumber = 0
                    }
                }
            case "p", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "tr", "hr":
                if exampleDivDepth > 0 {
                    if isClosing && !buffer.isEmpty { appendLineBreak() }
                } else {
                    flushBuffer()
                }
            case "img":
                if !isClosing,
                   let srcMatch = imgSrcRegex.firstMatch(in: attrs, range: NSRange(location: 0, length: (attrs as NSString).length)) {
                    let rawURL = decodeEntities((attrs as NSString).substring(with: srcMatch.range(at: 1)))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if let url = URL(string: rawURL),
                       let scheme = url.scheme?.lowercased(),
                       ["https", "http"].contains(scheme) {
                        flushBuffer()
                        blocks.append(.image(url))
                    }
                }
            default:
                break
            }
            cursor = m.range.location + m.range.length
        }

        if cursor < ns.length {
            appendText(ns.substring(from: cursor))
        }
        flushBuffer()
        return blocks
    }

    private static func finalizeRuns(_ rawRuns: [InlineRun], preserveWhitespace: Bool) -> [InlineRun] {
        var runs: [InlineRun] = []
        for var run in rawRuns {
            let text = run.text.replacingOccurrences(of: "\u{2028}", with: "\n")
            guard !text.isEmpty else { continue }
            run.text = text
            if !preserveWhitespace, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // Keep plain space/newline without stray bold/code styling (fixes LeetCode's <strong>&nbsp;</strong>).
                run = InlineRun(text: text.contains("\n") ? "\n" : " ")
            }
            if !preserveWhitespace, let last = runs.last, last.text.hasSuffix(" "), run.text.hasPrefix(" ") {
                run.text = String(run.text.drop(while: { $0 == " " }))
                if run.text.isEmpty { continue }
            }
            if !preserveWhitespace, let last = runs.last, last.text.hasSuffix("\n"), run.text.hasPrefix(" ") {
                run.text = String(run.text.drop(while: { $0 == " " }))
                if run.text.isEmpty { continue }
            }
            if var last = runs.last,
               last.bold == run.bold && last.italic == run.italic && last.code == run.code && last.underline == run.underline {
                last.text += run.text
                runs[runs.count - 1] = last
            } else {
                runs.append(run)
            }
        }

        let trimSet: CharacterSet = preserveWhitespace ? .newlines : .whitespacesAndNewlines
        while let first = runs.first {
            let trimmed = trimLeading(first.text, in: trimSet)
            if trimmed.isEmpty {
                runs.removeFirst()
            } else {
                runs[0].text = trimmed
                break
            }
        }
        while let last = runs.last {
            let trimmed = trimTrailing(last.text, in: trimSet)
            if trimmed.isEmpty {
                runs.removeLast()
            } else {
                runs[runs.count - 1].text = trimmed
                break
            }
        }
        return runs
    }

    private static func trimLeading(_ s: String, in set: CharacterSet) -> String {
        String(s.unicodeScalars.drop(while: { set.contains($0) }))
    }

    private static func trimTrailing(_ s: String, in set: CharacterSet) -> String {
        var scalars = Array(s.unicodeScalars)
        while let last = scalars.last, set.contains(last) { scalars.removeLast() }
        return String(String.UnicodeScalarView(scalars))
    }

    private static let superscriptMap: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
        "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ"
    ]

    private static let subscriptMap: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄",
        "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "(": "₍", ")": "₎",
        "a": "ₐ", "e": "ₑ", "h": "ₕ", "i": "ᵢ", "j": "ⱼ", "k": "ₖ",
        "l": "ₗ", "m": "ₘ", "n": "ₙ", "o": "ₒ", "p": "ₚ", "r": "ᵣ",
        "s": "ₛ", "t": "ₜ", "u": "ᵤ", "v": "ᵥ", "x": "ₓ"
    ]

    private static func replaceScripts(
        in html: String,
        regex: NSRegularExpression,
        map: [Character: Character],
        fallbackPrefix: String
    ) -> String {
        var result = html
        let ns = result as NSString
        for match in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed() {
            let rawInner = ns.substring(with: match.range(at: 1))
            let stripped = tagTokenRegex.stringByReplacingMatches(
                in: rawInner,
                range: NSRange(location: 0, length: (rawInner as NSString).length),
                withTemplate: ""
            )
            let cleaned = decodeEntities(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
            let compact = cleaned.replacingOccurrences(of: " ", with: "")
            let mapped = compact.compactMap { map[$0] }
            let replacement = !compact.isEmpty && mapped.count == compact.count
                ? String(mapped)
                : "\(fallbackPrefix)\(cleaned)"
            if let range = Range(match.range, in: result) {
                result.replaceSubrange(range, with: replacement)
            }
        }
        return result
    }

    private static func decodeEntities(_ text: String) -> String {
        var s = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&le;", with: "≤")
            .replacingOccurrences(of: "&ge;", with: "≥")
            .replacingOccurrences(of: "&times;", with: "×")
            .replacingOccurrences(of: "&minus;", with: "−")
            .replacingOccurrences(of: "&rarr;", with: "→")
            .replacingOccurrences(of: "&amp;", with: "&")
        let ns = s as NSString
        for match in numericEntityRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
            let token = ns.substring(with: match.range(at: 1))
            let scalarVal: UInt32? = token.lowercased().hasPrefix("x")
                ? UInt32(token.dropFirst(), radix: 16)
                : UInt32(token, radix: 10)
            if let scalarVal, let scalar = UnicodeScalar(scalarVal), let range = Range(match.range, in: s) {
                s.replaceSubrange(range, with: String(scalar))
            }
        }
        return s
    }

    static func attributedString(from runs: [InlineRun], baseSize: CGFloat = 13.5, monospaced: Bool = false) -> AttributedString {
        var output = AttributedString()
        for run in runs {
            var part = AttributedString(run.text)
            let weight: Font.Weight = run.bold ? .semibold : .regular
            let isMono = monospaced || run.code
            var font: Font = isMono
                ? .system(size: monospaced ? baseSize : max(11.5, baseSize - 1), weight: weight, design: .monospaced)
                : .system(size: baseSize, weight: weight)
            if run.italic { font = font.italic() }
            part.font = font
            if run.code && !monospaced {
                part.backgroundColor = DQStyle.track
            }
            if run.underline {
                part.underlineStyle = .single
            }
            output.append(part)
        }
        return output
    }
}

struct InterviewAlgorithmDescriptionSection: View {
    let question: InterviewQuestion
    var store: InterviewStore? = nil

    var body: some View {
        let slug = question.leetcodeSlug
        if !slug.isEmpty, let store {
            InterviewAlgorithmDescriptionContent(slug: slug, store: store)
        }
    }
}

private struct InterviewAlgorithmDescriptionContent: View {
    let slug: String
    @ObservedObject var store: InterviewStore

    @State private var collapsed = false

    private var cachedHTML: String? { store.algorithmDescriptions[slug] }
    private var isLoading: Bool { store.loadingAlgorithmSlugs.contains(slug) }
    private var errorText: String? { store.algorithmDescriptionErrors[slug] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    collapsed.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DQStyle.secondary)
                            .frame(width: 12)
                        Text("题目描述")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DQStyle.ink)
                    }
                }
                .buttonStyle(DQIconButtonStyle())
                .padding(.leading, -7)

                Spacer()

                if isLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Button {
                        Task { await store.ensureAlgorithmDescription(for: slug, force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(DQIconButtonStyle())
                    .help("重新拉取题目描述")
                }
            }
            .textSelection(.disabled)

            if !collapsed {
                contentBody
            }
        }
        .task(id: slug) {
            await store.ensureAlgorithmDescription(for: slug)
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if let html = cachedHTML {
            let blocks = InterviewLeetCodeDescriptions.parseBlocks(fromHTML: html)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .paragraph(let runs):
                        Text(InterviewLeetCodeDescriptions.attributedString(from: runs))
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    case .bullet(let runs):
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text("•")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(DQStyle.secondary)
                                .frame(width: 12, alignment: .center)
                            Text(InterviewLeetCodeDescriptions.attributedString(from: runs))
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.leading, 4)
                    case .ordered(let number, let runs):
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(number).")
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(DQStyle.secondary)
                                .frame(minWidth: 18, alignment: .trailing)
                            Text(InterviewLeetCodeDescriptions.attributedString(from: runs))
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.leading, 2)
                    case .exampleBox(let runs):
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(InterviewLeetCodeDescriptions.attributedString(from: runs, baseSize: 12.5, monospaced: true))
                                .lineSpacing(4)
                                .foregroundStyle(DQStyle.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DQStyle.track.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line.opacity(0.8)))
                    case .image(let url):
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: 480, maxHeight: 260)
                                    .padding(8)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(DQStyle.line))
                            case .empty:
                                ProgressView().controlSize(.small).padding(.vertical, 8)
                            case .failure:
                                EmptyView()
                            @unknown default:
                                EmptyView()
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DQStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
        } else if let errorText {
            HStack(spacing: 10) {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
                Spacer()
                Button("重试") {
                    Task { await store.ensureAlgorithmDescription(for: slug, force: true) }
                }
                .buttonStyle(DQButtonStyle())
            }
            .padding(12)
            .background(DQStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
        } else if isLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在拉取题目描述…")
                    .font(.system(size: 12))
                    .foregroundStyle(DQStyle.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DQStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DQStyle.line))
        }
    }
}
