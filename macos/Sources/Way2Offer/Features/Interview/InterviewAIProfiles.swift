import Foundation

enum InterviewAIProtocol: String, Codable, CaseIterable, Identifiable, Sendable {
    case responses
    case chatCompletions
    case anthropicMessages

    var id: Self { self }

    var title: String {
        switch self {
        case .responses: "OpenAI Responses"
        case .chatCompletions: "Chat Completions"
        case .anthropicMessages: "Anthropic Messages"
        }
    }

    var defaultPathSuffix: String {
        switch self {
        case .responses: "/responses"
        case .chatCompletions: "/chat/completions"
        case .anthropicMessages: "/messages"
        }
    }
}

struct InterviewAIProfile: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var endpoint: String
    var model: String
    var apiProtocol: InterviewAIProtocol
    var useFullURL: Bool
    var cachedModels: [String]

    init(
        id: String = UUID().uuidString,
        name: String,
        endpoint: String = "",
        model: String = "",
        apiProtocol: InterviewAIProtocol = .responses,
        useFullURL: Bool = false,
        cachedModels: [String] = []
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.model = model
        self.apiProtocol = apiProtocol
        self.useFullURL = useFullURL
        self.cachedModels = cachedModels
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        apiProtocol = try c.decodeIfPresent(InterviewAIProtocol.self, forKey: .apiProtocol) ?? .chatCompletions
        useFullURL = try c.decodeIfPresent(Bool.self, forKey: .useFullURL) ?? false
        cachedModels = try c.decodeIfPresent([String].self, forKey: .cachedModels) ?? []
    }

    /// Keychain account name. The migrated default profile keeps `"api-key"` so
    /// existing users never need to re-enter their saved API key.
    var keychainAccount: String {
        id == Self.legacyDefaultID ? InterviewSecret.defaultAccount : "api-key.\(id)"
    }

    var asSettings: InterviewAISettings {
        InterviewAISettings(endpoint: endpoint, model: model, apiProtocol: apiProtocol, useFullURL: useFullURL)
    }

    var isConfigured: Bool {
        InterviewAIClient.requestURL(for: asSettings) != nil
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static let legacyDefaultID = "default"
}

enum InterviewAIProviderPreset: String, CaseIterable, Identifiable, Sendable {
    case openai
    case anthropic
    case gemini
    case deepseek
    case kimi
    case qwen
    case zhipu
    case doubao
    case minimax
    case openrouter
    case siliconflow
    case grok
    case ollama
    case lmstudio
    case custom

    var id: Self { self }

    var title: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Anthropic Claude"
        case .gemini: "Google Gemini"
        case .deepseek: "DeepSeek"
        case .kimi: "Kimi（月之暗面）"
        case .qwen: "通义千问（阿里云百炼）"
        case .zhipu: "智谱 GLM"
        case .doubao: "豆包（火山方舟）"
        case .minimax: "MiniMax"
        case .openrouter: "OpenRouter"
        case .siliconflow: "硅基流动"
        case .grok: "xAI Grok"
        case .ollama: "本地 Ollama"
        case .lmstudio: "本地 LM Studio"
        case .custom: "自定义服务商"
        }
    }

    var defaultEndpoint: String {
        switch self {
        case .openai: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .deepseek: "https://api.deepseek.com"
        case .kimi: "https://api.moonshot.cn/v1"
        case .qwen: "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .zhipu: "https://open.bigmodel.cn/api/paas/v4"
        case .doubao: "https://ark.cn-beijing.volces.com/api/v3"
        case .minimax: "https://api.minimaxi.com/v1"
        case .openrouter: "https://openrouter.ai/api/v1"
        case .siliconflow: "https://api.siliconflow.cn/v1"
        case .grok: "https://api.x.ai/v1"
        case .ollama: "http://localhost:11434/v1"
        case .lmstudio: "http://localhost:1234/v1"
        case .custom: ""
        }
    }

    var defaultModel: String {
        switch self {
        case .openai: "gpt-4o"
        case .anthropic: "claude-sonnet-4-5"
        case .gemini: "gemini-2.5-flash"
        case .deepseek: "deepseek-chat"
        case .kimi: "moonshot-v1-32k"
        case .qwen: "qwen-plus"
        case .zhipu: "glm-4-plus"
        case .doubao: ""
        case .minimax: "MiniMax-M2.5"
        case .openrouter: ""
        case .siliconflow: "deepseek-ai/DeepSeek-V3"
        case .grok: "grok-3"
        case .ollama: "qwen2.5:14b"
        case .lmstudio: ""
        case .custom: ""
        }
    }

    var defaultProtocol: InterviewAIProtocol {
        switch self {
        case .openai, .custom: .responses
        case .anthropic: .anthropicMessages
        case .gemini, .deepseek, .kimi, .qwen, .zhipu, .doubao, .minimax, .openrouter, .siliconflow, .grok, .ollama, .lmstudio:
            .chatCompletions
        }
    }

    func makeProfile() -> InterviewAIProfile {
        InterviewAIProfile(name: title, endpoint: defaultEndpoint, model: defaultModel, apiProtocol: defaultProtocol, useFullURL: false)
    }
}

struct InterviewChatMessage: Codable, Equatable, Sendable {
    var role: String
    var content: String
}

struct InterviewAIProfilesState: Codable, Equatable, Sendable {
    var profiles: [InterviewAIProfile]
    var activeID: String

    var activeProfile: InterviewAIProfile {
        profiles.first { $0.id == activeID } ?? profiles.first ?? InterviewAIProfile(
            id: InterviewAIProfile.legacyDefaultID,
            name: "默认配置"
        )
    }

    static let profilesKey = "interview.ai.profiles"
    static let legacySettingsKey = "interview.ai"

    static func load(from preferences: UserDefaults) -> InterviewAIProfilesState {
        if let data = preferences.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode(InterviewAIProfilesState.self, from: data),
           !decoded.profiles.isEmpty {
            let validActive = decoded.profiles.contains { $0.id == decoded.activeID }
                ? decoded.activeID
                : decoded.profiles[0].id
            return InterviewAIProfilesState(profiles: decoded.profiles, activeID: validActive)
        }

        let legacy = preferences.data(forKey: legacySettingsKey)
            .flatMap { try? JSONDecoder().decode(InterviewAISettings.self, from: $0) }
            ?? InterviewAISettings()
        let inferredName = inferProfileName(endpoint: legacy.endpoint)
        let migrated = InterviewAIProfile(
            id: InterviewAIProfile.legacyDefaultID,
            name: inferredName,
            endpoint: legacy.endpoint,
            model: legacy.model
        )
        return InterviewAIProfilesState(profiles: [migrated], activeID: migrated.id)
    }

    func save(to preferences: UserDefaults) throws {
        let data = try JSONEncoder().encode(self)
        preferences.set(data, forKey: Self.profilesKey)
        let legacyData = try JSONEncoder().encode(activeProfile.asSettings)
        preferences.set(legacyData, forKey: Self.legacySettingsKey)
    }

    private static func inferProfileName(endpoint: String) -> String {
        let lower = endpoint.lowercased()
        if lower.contains("deepseek") { return "DeepSeek" }
        if lower.contains("moonshot") { return "Kimi（月之暗面）" }
        if lower.contains("dashscope") { return "通义千问（阿里云百炼）" }
        if lower.contains("bigmodel.cn") { return "智谱 GLM" }
        if lower.contains("volces.com") { return "豆包（火山方舟）" }
        if lower.contains("minimax") { return "MiniMax" }
        if lower.contains("openai.com") { return "OpenAI" }
        if lower.contains("openrouter") { return "OpenRouter" }
        if lower.contains("siliconflow") { return "硅基流动" }
        if lower.contains("generativelanguage.googleapis") { return "Gemini" }
        if lower.contains("localhost") || lower.contains("127.0.0.1") { return "本地模型" }
        return "默认配置"
    }
}

extension InterviewAIClient {
    static func validatedEndpointURL(_ raw: String, allowQuery: Bool = false) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.lowercased(),
              let scheme = url.scheme?.lowercased(),
              url.user == nil, url.password == nil, url.fragment == nil,
              (allowQuery || url.query == nil),
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host)) else {
            return nil
        }
        return url
    }

    static func requestURL(for settings: InterviewAISettings) -> URL? {
        guard let url = validatedEndpointURL(settings.endpoint, allowQuery: settings.useFullURL) else { return nil }
        if settings.useFullURL { return url }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let suffix = settings.apiProtocol.defaultPathSuffix
        var path = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        for known in ["/chat/completions", "/responses", "/messages"] {
            if path.hasSuffix(known) {
                path = String(path.dropLast(known.count))
                break
            }
        }
        components.path = path + suffix
        return components.url
    }

    static func modelsURL(from endpoint: String) -> URL? {
        guard let url = validatedEndpointURL(endpoint),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        var path = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        for known in ["/chat/completions", "/responses", "/messages", "/completions"] {
            if path.hasSuffix(known) {
                path = String(path.dropLast(known.count))
                break
            }
        }
        if !path.hasSuffix("/models") {
            path += "/models"
        }
        components.path = path
        return components.url
    }

    static func extractResponsesText(from data: Data) -> String? {
        struct ResponsesPayload: Decodable {
            struct OutputItem: Decodable {
                struct ContentPart: Decodable {
                    let type: String?
                    let text: String?
                }
                let content: [ContentPart]?
            }
            let output_text: String?
            let output: [OutputItem]?
        }
        guard let decoded = try? JSONDecoder().decode(ResponsesPayload.self, from: data) else { return nil }
        if let direct = decoded.output_text, !direct.isEmpty { return direct }
        let joined = (decoded.output ?? [])
            .flatMap { $0.content ?? [] }
            .compactMap(\.text)
            .joined()
        return joined.isEmpty ? nil : joined
    }

    static func extractAnthropicText(from data: Data) -> String? {
        struct AnthropicPayload: Decodable {
            struct Block: Decodable {
                let type: String?
                let text: String?
            }
            let content: [Block]?
        }
        guard let decoded = try? JSONDecoder().decode(AnthropicPayload.self, from: data) else { return nil }
        let joined = (decoded.content ?? []).compactMap(\.text).joined()
        return joined.isEmpty ? nil : joined
    }

    func fetchModels() async throws -> [String] {
        guard let url = Self.modelsURL(from: settings.endpoint) else {
            throw InterviewError.message("请先填写有效的接口地址（远程需 HTTPS，本地可用 HTTP）。")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let cleanKey = InterviewSecret.sanitize(key)
        if settings.apiProtocol == .anthropicMessages {
            if !cleanKey.isEmpty { request.setValue(cleanKey, forHTTPHeaderField: "x-api-key") }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if !cleanKey.isEmpty {
            request.setValue("Bearer " + cleanKey, forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await transport.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let snippet = String(data: data.prefix(180), encoding: .utf8)?
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail = snippet.isEmpty ? "" : "：\(snippet)"
            throw InterviewError.message("拉取模型列表失败（HTTP \(code)\(detail)）。请检查接口地址和 API 密钥，或手动填写模型名称。")
        }

        let ids = Self.parseModelIDs(from: data)
        guard !ids.isEmpty else {
            throw InterviewError.message("该服务商返回了非标准或空的模型列表，请直接手动输入模型名称。")
        }
        return ids
    }

    static func parseModelIDs(from data: Data) -> [String] {
        struct ObjItem: Decodable {
            let id: String?
            let name: String?
        }
        struct DataObjResponse: Decodable { let data: [ObjItem] }
        struct DataStrResponse: Decodable { let data: [String] }
        struct ModelsObjResponse: Decodable { let models: [ObjItem] }
        struct ModelsStrResponse: Decodable { let models: [String] }

        var raw: [String] = []
        if let decoded = try? JSONDecoder().decode(DataObjResponse.self, from: data) {
            raw = decoded.data.compactMap { $0.id ?? $0.name }
        } else if let decoded = try? JSONDecoder().decode(DataStrResponse.self, from: data) {
            raw = decoded.data
        } else if let decoded = try? JSONDecoder().decode(ModelsObjResponse.self, from: data) {
            raw = decoded.models.compactMap { $0.id ?? $0.name }
        } else if let decoded = try? JSONDecoder().decode(ModelsStrResponse.self, from: data) {
            raw = decoded.models
        } else if let decoded = try? JSONDecoder().decode([ObjItem].self, from: data) {
            raw = decoded.compactMap { $0.id ?? $0.name }
        } else if let decoded = try? JSONDecoder().decode([String].self, from: data) {
            raw = decoded
        }

        let cleaned = raw.map { item -> String in
            let t = item.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.hasPrefix("models/") ? String(t.dropFirst(7)) : t
        }.filter { !$0.isEmpty }
        return Array(Set(cleaned)).sorted()
    }
}

extension InterviewAIClient {
    func streamChat(
        messages: [InterviewChatMessage],
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        let modelName = settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.requestURL(for: settings), !modelName.isEmpty else {
            throw InterviewError.message("请先在「设置 → 模拟面试」配置完整的接口地址和模型名称。")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let cleanKey = InterviewSecret.sanitize(key)
        if settings.apiProtocol == .anthropicMessages {
            if !cleanKey.isEmpty { request.setValue(cleanKey, forHTTPHeaderField: "x-api-key") }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else if !cleanKey.isEmpty {
            request.setValue("Bearer " + cleanKey, forHTTPHeaderField: "Authorization")
        }
        let bodyObj: [String: Any]
        switch settings.apiProtocol {
        case .chatCompletions:
            let payloadMessages = messages.map { ["role": $0.role, "content": $0.content] }
            bodyObj = ["model": modelName, "messages": payloadMessages, "stream": true]
        case .responses:
            let instructions = messages.filter { $0.role == "system" }.map(\.content).joined(separator: "\n\n")
            let inputItems = messages.filter { $0.role != "system" }.map { ["role": $0.role, "content": $0.content] }
            var dict: [String: Any] = ["model": modelName, "input": inputItems, "stream": true]
            if !instructions.isEmpty { dict["instructions"] = instructions }
            bodyObj = dict
        case .anthropicMessages:
            let instructions = messages.filter { $0.role == "system" }.map(\.content).joined(separator: "\n\n")
            let chatTurns = messages.filter { $0.role != "system" }.map { ["role": $0.role, "content": $0.content] }
            var dict: [String: Any] = ["model": modelName, "max_tokens": 4096, "messages": chatTurns, "stream": true]
            if !instructions.isEmpty { dict["system"] = instructions }
            bodyObj = dict
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)

        let (bytes, response) = try await transport.bytes(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw InterviewError.message("模型请求失败（HTTP \(code)）。请检查模型配置或稍后重试。")
        }

        struct ChatStreamChunk: Decodable {
            struct Choice: Decodable {
                struct Delta: Decodable { let content: String? }
                struct Message: Decodable { let content: String? }
                let delta: Delta?
                let message: Message?
            }
            let choices: [Choice]?
        }
        struct ResponsesStreamEvent: Decodable {
            let type: String?
            let delta: String?
            let text: String?
        }
        struct AnthropicStreamEvent: Decodable {
            struct Delta: Decodable { let text: String? }
            let type: String?
            let delta: Delta?
        }

        var accumulated = ""
        var rawLines: [String] = []
        var sawSSE = false

        for try await line in bytes.lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("data:") {
                sawSSE = true
                let dataPart = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if dataPart == "[DONE]" { break }
                guard let data = dataPart.data(using: .utf8) else { continue }
                switch settings.apiProtocol {
                case .chatCompletions:
                    if let chunk = try? JSONDecoder().decode(ChatStreamChunk.self, from: data),
                       let delta = chunk.choices?.first?.delta?.content ?? chunk.choices?.first?.message?.content,
                       !delta.isEmpty {
                        accumulated += delta
                        await onDelta(delta)
                    }
                case .responses:
                    if let event = try? JSONDecoder().decode(ResponsesStreamEvent.self, from: data) {
                        if event.type == "response.output_text.delta", let delta = event.delta, !delta.isEmpty {
                            accumulated += delta
                            await onDelta(delta)
                        } else if accumulated.isEmpty, event.type == "response.output_text.done", let full = event.text, !full.isEmpty {
                            accumulated = full
                            await onDelta(full)
                        }
                    }
                case .anthropicMessages:
                    if let event = try? JSONDecoder().decode(AnthropicStreamEvent.self, from: data),
                       event.type == "content_block_delta",
                       let delta = event.delta?.text, !delta.isEmpty {
                        accumulated += delta
                        await onDelta(delta)
                    }
                }
            } else if !sawSSE {
                rawLines.append(trimmed)
            }
        }

        if accumulated.isEmpty, !rawLines.isEmpty {
            let joined = rawLines.joined(separator: "\n")
            if let data = joined.data(using: .utf8) {
                let fallbackText: String? = switch settings.apiProtocol {
                case .chatCompletions:
                    (try? JSONDecoder().decode(ChatStreamChunk.self, from: data))?.choices?.first?.message?.content
                case .responses:
                    Self.extractResponsesText(from: data)
                case .anthropicMessages:
                    Self.extractAnthropicText(from: data)
                }
                if let content = fallbackText, !content.isEmpty {
                    accumulated = content
                    await onDelta(content)
                }
            }
        }

        guard !accumulated.isEmpty else {
            throw InterviewError.message("模型没有返回有效内容，请重试。")
        }
        return accumulated
    }
}
