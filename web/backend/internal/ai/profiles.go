package ai

type APIProtocol string

const (
	ProtocolResponses         APIProtocol = "responses"
	ProtocolChatCompletions   APIProtocol = "chatCompletions"
	ProtocolAnthropicMessages APIProtocol = "anthropicMessages"
)

type ProviderPreset struct {
	ID              string      `json:"id"`
	Title           string      `json:"title"`
	DefaultProtocol APIProtocol `json:"defaultProtocol"`
	DefaultEndpoint string      `json:"defaultEndpoint"`
	DefaultModel    string      `json:"defaultModel"`
}

// Profile matches macOS InterviewAIProfile (camelCase JSON).
type Profile struct {
	ID           string      `json:"id"`
	Name         string      `json:"name"`
	Endpoint     string      `json:"endpoint"`
	Model        string      `json:"model"`
	APIProtocol  APIProtocol `json:"apiProtocol"`
	UseFullURL   bool        `json:"useFullURL"`
	CachedModels []string    `json:"cachedModels"`
}

type ProfilesDocument struct {
	Profiles []Profile `json:"profiles"`
	ActiveID string    `json:"activeID"`
}

func DefaultPresets() []ProviderPreset {
	return []ProviderPreset{
		{ID: "openai", Title: "OpenAI", DefaultProtocol: ProtocolResponses, DefaultEndpoint: "https://api.openai.com/v1", DefaultModel: "gpt-4o"},
		{ID: "anthropic", Title: "Anthropic Claude", DefaultProtocol: ProtocolAnthropicMessages, DefaultEndpoint: "https://api.anthropic.com/v1", DefaultModel: "claude-sonnet-4-5"},
		{ID: "gemini", Title: "Google Gemini", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://generativelanguage.googleapis.com/v1beta/openai", DefaultModel: "gemini-2.5-flash"},
		{ID: "deepseek", Title: "DeepSeek", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://api.deepseek.com", DefaultModel: "deepseek-chat"},
		{ID: "kimi", Title: "Kimi（月之暗面）", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://api.moonshot.cn/v1", DefaultModel: "moonshot-v1-32k"},
		{ID: "qwen", Title: "通义千问（阿里云百炼）", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://dashscope.aliyuncs.com/compatible-mode/v1", DefaultModel: "qwen-plus"},
		{ID: "zhipu", Title: "智谱 GLM", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://open.bigmodel.cn/api/paas/v4", DefaultModel: "glm-4-plus"},
		{ID: "doubao", Title: "豆包（火山方舟）", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://ark.cn-beijing.volces.com/api/v3", DefaultModel: ""},
		{ID: "minimax", Title: "MiniMax", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://api.minimaxi.com/v1", DefaultModel: "MiniMax-M2.5"},
		{ID: "openrouter", Title: "OpenRouter", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://openrouter.ai/api/v1", DefaultModel: ""},
		{ID: "siliconflow", Title: "硅基流动", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://api.siliconflow.cn/v1", DefaultModel: "deepseek-ai/DeepSeek-V3"},
		{ID: "grok", Title: "xAI Grok", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "https://api.x.ai/v1", DefaultModel: "grok-3"},
		{ID: "ollama", Title: "本地 Ollama", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "http://localhost:11434/v1", DefaultModel: "qwen2.5:14b"},
		{ID: "lmstudio", Title: "本地 LM Studio", DefaultProtocol: ProtocolChatCompletions, DefaultEndpoint: "http://localhost:1234/v1", DefaultModel: ""},
		{ID: "custom", Title: "自定义服务商", DefaultProtocol: ProtocolResponses, DefaultEndpoint: "", DefaultModel: ""},
	}
}
