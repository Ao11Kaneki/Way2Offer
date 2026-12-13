import Foundation

/// Detects whether a solution is already in ACM stdin/stdout mode and converts
/// core-code (LeetCode-style) solutions into runnable ACM-mode programs via the built-in AI API.
enum InterviewAlgorithmACM {
    private static let acmRegexes: [NSRegularExpression] = [
        #"\b(?:int|signed)\s+main\s*\("#,
        #"\bpublic\s+static\s+void\s+main\s*\("#,
        #"\bstatic\s+void\s+Main\s*\("#,
        #"\bfunc\s+main\s*\(\s*\)"#,
        #"\bfn\s+main\s*\(\s*\)"#,
        #"if\s+__name__\s*==\s*['"]__main__['"]"#,
        #"\b(?:std::)?cin\s*>>"#,
        #"\bgetline\s*\(\s*(?:std::)?cin\b"#,
        #"\bscanf\s*\("#,
        #"\bScanner\s*\(\s*System\.in\s*\)"#,
        #"\bInputStreamReader\s*\(\s*System\.in\s*\)"#,
        #"\bsys\.stdin\b"#,
        #"\bos\.Stdin\b"#,
        #"\bfmt\.Scan(?:f|ln)?\s*\("#,
        #"\bio::stdin\s*\("#,
        #"\bfs\.readFileSync\s*\(\s*0\b"#,
        #"\breadline\.createInterface\s*\("#,
        #"\breadLine\s*\("#,
        #"\bConsole\.ReadLine\s*\("#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// Returns true if the code already contains an entry point or standard-input reader.
    static func looksLikeACM(_ code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return acmRegexes.contains { $0.firstMatch(in: trimmed, range: range) != nil }
    }

    /// Strips optional Markdown code fences from an LLM response so only runnable code remains.
    static func extractCode(from raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        let lines = text.components(separatedBy: .newlines)
        if let startIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }) {
            let afterStart = startIdx + 1
            if afterStart < lines.count {
                if let endIdx = lines[afterStart...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }) {
                    return lines[afterStart..<endIdx].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return lines[afterStart...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    static func generateACMCode(
        question: InterviewQuestion,
        solution: InterviewAlgorithmSolution,
        descriptionHTML: String?,
        client: InterviewAIClient
    ) async throws -> String {
        let source = solution.code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            throw InterviewError.message("当前解法还没有代码，无法生成 ACM 模式代码。")
        }
        let system = """
        你是算法笔试与面试代码转换助手。请把用户给出的核心代码模式（如力扣 Solution 类/函数）转换为完整、可直接编译运行的 ACM 输入输出模式代码。
        要求：
        1. 保持与原解法完全相同的编程语言和核心算法实现，不要更换语言或随意改写算法思路。
        2. 补全所需头文件/导包、数据结构定义（如 ListNode/TreeNode 及其建表/建树与输出函数）和完整 main 入口，从标准输入读取数据并向标准输出打印结果。
        3. 在代码最顶部用 1–2 行简洁注释写明约定的标准输入输出格式（尽量贴近笔试常见格式）。
        4. 只输出完整可运行的代码本身，不要在代码前后附加任何解释性文字。
        """

        var payloadObj: [String: String] = [
            "title": question.title,
            "method_name": solution.name,
            "source_code": source
        ]
        if !question.leetcodeID.isEmpty {
            payloadObj["leetcode_id"] = question.leetcodeID
        }
        if let html = descriptionHTML, !html.isEmpty {
            let plain = plainDescriptionExcerpt(fromHTML: html)
            if !plain.isEmpty {
                payloadObj["problem_description"] = plain
            }
        }
        let payloadData = try JSONSerialization.data(withJSONObject: payloadObj, options: [.sortedKeys])
        let payload = String(decoding: payloadData, as: UTF8.self)

        let raw = try await client.request(system: system, payload: payload)
        let code = extractCode(from: raw)
        guard !code.isEmpty else {
            throw InterviewError.message("模型未返回有效代码，请重试。")
        }
        return code
    }

    private static func plainDescriptionExcerpt(fromHTML html: String) -> String {
        let stripped = html
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(stripped.prefix(1800))
    }
}
