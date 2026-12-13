package ai

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"time"
)

type ChatMessage struct {
	Role    string `json:"role"` // "system" | "user" | "assistant"
	Content string `json:"content"`
}

func isLocalHost(host string) bool {
	h := strings.ToLower(strings.TrimSpace(host))
	return h == "localhost" || h == "127.0.0.1" || h == "::1"
}

// ValidateEndpoint enforces HTTPS (or HTTP only for loopback) and rejects userinfo/fragments/unexpected queries.
func ValidateEndpoint(raw string, useFullURL bool) (*url.URL, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil, errors.New("API 地址不能为空")
	}
	u, err := url.Parse(trimmed)
	if err != nil || u.Scheme == "" || u.Host == "" {
		return nil, errors.New("API 地址格式无效")
	}
	scheme := strings.ToLower(u.Scheme)
	if scheme != "https" && !(scheme == "http" && isLocalHost(u.Hostname())) {
		return nil, errors.New("仅允许 HTTPS 地址（本地 localhost / 127.0.0.1 允许 HTTP）")
	}
	if u.User != nil || u.Fragment != "" {
		return nil, errors.New("API 地址不能包含用户信息或锚点片段")
	}
	if !useFullURL && u.RawQuery != "" {
		return nil, errors.New("非完整请求地址模式不能携带 Query 参数")
	}
	return u, nil
}

func stripEndpointSuffixes(p string, suffixes []string) string {
	clean := strings.TrimRight(p, "/")
	for _, suf := range suffixes {
		if strings.HasSuffix(strings.ToLower(clean), suf) {
			return clean[:len(clean)-len(suf)]
		}
	}
	return clean
}

func ResolveRequestURL(profile Profile) (string, error) {
	u, err := ValidateEndpoint(profile.Endpoint, profile.UseFullURL)
	if err != nil {
		return "", err
	}
	if profile.UseFullURL {
		return u.String(), nil
	}
	base := stripEndpointSuffixes(u.Path, []string{"/chat/completions", "/responses", "/messages"})
	suffix := "/chat/completions"
	switch profile.APIProtocol {
	case ProtocolResponses:
		suffix = "/responses"
	case ProtocolAnthropicMessages:
		suffix = "/messages"
	}
	u.Path = base + suffix
	return u.String(), nil
}

func ResolveModelsURL(profile Profile) (string, error) {
	u, err := ValidateEndpoint(profile.Endpoint, profile.UseFullURL)
	if err != nil {
		return "", err
	}
	base := stripEndpointSuffixes(u.Path, []string{"/chat/completions", "/responses", "/messages", "/completions"})
	if !strings.HasSuffix(strings.ToLower(base), "/models") {
		base += "/models"
	}
	u.Path = base
	u.RawQuery = ""
	return u.String(), nil
}

func newSafeHTTPClient(timeout time.Duration) *http.Client {
	return &http.Client{
		Timeout: timeout,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if len(via) >= 5 {
				return errors.New("too many redirects")
			}
			orig := via[0].URL
			if !strings.EqualFold(req.URL.Scheme, orig.Scheme) || !strings.EqualFold(req.URL.Host, orig.Host) {
				return errors.New("blocked cross-origin redirect to protect API key")
			}
			return nil
		},
	}
}

func applyAuthHeaders(req *http.Request, protocol APIProtocol, apiKey string) {
	clean := SanitizeAPIKey(apiKey)
	if protocol == ProtocolAnthropicMessages {
		if clean != "" {
			req.Header.Set("x-api-key", clean)
		}
		req.Header.Set("anthropic-version", "2023-06-01")
	} else if clean != "" {
		req.Header.Set("Authorization", "Bearer "+clean)
	}
}

func FetchModels(ctx context.Context, profile Profile, apiKey string) ([]string, error) {
	target, err := ResolveModelsURL(profile)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return nil, err
	}
	applyAuthHeaders(req, profile.APIProtocol, apiKey)
	client := newSafeHTTPClient(30 * time.Second)
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return nil, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("拉取模型失败 (HTTP %d): %s", resp.StatusCode, truncateErr(body))
	}
	return parseModelList(body), nil
}

func parseModelList(body []byte) []string {
	seen := map[string]struct{}{}
	add := func(raw string) {
		s := strings.TrimPrefix(strings.TrimSpace(raw), "models/")
		if s != "" {
			seen[s] = struct{}{}
		}
	}
	collectArr := func(arr []any) {
		for _, item := range arr {
			switch v := item.(type) {
			case string:
				add(v)
			case map[string]any:
				if id, ok := v["id"].(string); ok && id != "" {
					add(id)
				} else if name, ok := v["name"].(string); ok && name != "" {
					add(name)
				}
			}
		}
	}
	var obj map[string]any
	if json.Unmarshal(body, &obj) == nil {
		if arr, ok := obj["data"].([]any); ok {
			collectArr(arr)
		}
		if arr, ok := obj["models"].([]any); ok {
			collectArr(arr)
		}
	} else {
		var arr []any
		if json.Unmarshal(body, &arr) == nil {
			collectArr(arr)
		}
	}
	out := make([]string, 0, len(seen))
	for m := range seen {
		out = append(out, m)
	}
	sort.Strings(out)
	return out
}

func buildNonStreamBody(profile Profile, system, payload string) map[string]any {
	switch profile.APIProtocol {
	case ProtocolResponses:
		return map[string]any{
			"model":        strings.TrimSpace(profile.Model),
			"instructions": system,
			"input":        payload,
			"stream":       false,
		}
	case ProtocolAnthropicMessages:
		return map[string]any{
			"model":      strings.TrimSpace(profile.Model),
			"max_tokens": 8192,
			"system":     system,
			"messages":   []map[string]string{{"role": "user", "content": payload}},
			"stream":     false,
		}
	default:
		return map[string]any{
			"model": strings.TrimSpace(profile.Model),
			"messages": []map[string]string{
				{"role": "system", "content": system},
				{"role": "user", "content": payload},
			},
			"stream": false,
		}
	}
}

func extractNonStreamText(protocol APIProtocol, body []byte) (string, error) {
	var raw map[string]any
	if err := json.Unmarshal(body, &raw); err != nil {
		return "", fmt.Errorf("模型响应非有效 JSON: %s", truncateErr(body))
	}
	switch protocol {
	case ProtocolResponses:
		if ot, ok := raw["output_text"].(string); ok && strings.TrimSpace(ot) != "" {
			return ot, nil
		}
		var parts []string
		if outArr, ok := raw["output"].([]any); ok {
			for _, o := range outArr {
				if om, ok := o.(map[string]any); ok {
					if content, ok := om["content"].([]any); ok {
						for _, c := range content {
							if cm, ok := c.(map[string]any); ok {
								if txt, ok := cm["text"].(string); ok && txt != "" {
									parts = append(parts, txt)
								}
							}
						}
					}
				}
			}
		}
		if len(parts) > 0 {
			return strings.Join(parts, ""), nil
		}
	case ProtocolAnthropicMessages:
		var parts []string
		if content, ok := raw["content"].([]any); ok {
			for _, c := range content {
				if cm, ok := c.(map[string]any); ok {
					if txt, ok := cm["text"].(string); ok && txt != "" {
						parts = append(parts, txt)
					}
				}
			}
		}
		if len(parts) > 0 {
			return strings.Join(parts, ""), nil
		}
	default:
		if choices, ok := raw["choices"].([]any); ok && len(choices) > 0 {
			if c0, ok := choices[0].(map[string]any); ok {
				if msg, ok := c0["message"].(map[string]any); ok {
					if txt, ok := msg["content"].(string); ok {
						return txt, nil
					}
				}
			}
		}
	}
	return "", fmt.Errorf("未能从响应提取文本: %s", truncateErr(body))
}

func shouldRetryStatus(code int) bool {
	return code == 429 || code == 500 || code == 502 || code == 503 || code == 504
}

func retryDelay(attempt int, retryAfter string) time.Duration {
	if s := strings.TrimSpace(retryAfter); s != "" {
		if sec, err := strconv.ParseFloat(s, 64); err == nil {
			if sec < 0.5 {
				sec = 0.5
			}
			if sec > 15 {
				sec = 15
			}
			return time.Duration(sec * float64(time.Second))
		}
	}
	d := time.Second << attempt
	if d > 15*time.Second {
		d = 15 * time.Second
	}
	return d
}

// Request invokes the AI provider non-streaming with exponential backoff retry on transient errors.
func Request(ctx context.Context, profile Profile, apiKey, system, payload string, maxRetries int) (string, error) {
	if strings.TrimSpace(profile.Model) == "" {
		return "", errors.New("请先配置模型名称")
	}
	target, err := ResolveRequestURL(profile)
	if err != nil {
		return "", err
	}
	reqBytes, _ := json.Marshal(buildNonStreamBody(profile, system, payload))
	client := newSafeHTTPClient(180 * time.Second)

	var lastErr error
	for attempt := 0; attempt <= maxRetries; attempt++ {
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, bytes.NewReader(reqBytes))
		if err != nil {
			return "", err
		}
		req.Header.Set("Content-Type", "application/json")
		applyAuthHeaders(req, profile.APIProtocol, apiKey)

		resp, err := client.Do(req)
		if err != nil {
			lastErr = err
			if attempt < maxRetries && ctx.Err() == nil {
				select {
				case <-time.After(retryDelay(attempt, "")):
					continue
				case <-ctx.Done():
					return "", ctx.Err()
				}
			}
			return "", err
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
		resp.Body.Close()
		if readErr != nil {
			lastErr = readErr
			continue
		}
		if resp.StatusCode >= 200 && resp.StatusCode < 300 {
			return extractNonStreamText(profile.APIProtocol, body)
		}
		lastErr = fmt.Errorf("AI 服务返回 HTTP %d: %s", resp.StatusCode, truncateErr(body))
		if attempt < maxRetries && shouldRetryStatus(resp.StatusCode) {
			select {
			case <-time.After(retryDelay(attempt, resp.Header.Get("Retry-After"))):
				continue
			case <-ctx.Done():
				return "", ctx.Err()
			}
		}
		return "", lastErr
	}
	return "", lastErr
}

func TestConnection(ctx context.Context, profile Profile, apiKey string) (reply string, latencyMs int64, err error) {
	start := time.Now()
	reply, err = Request(ctx, profile, apiKey, "请只回复：OK", "ping", 0)
	return reply, time.Since(start).Milliseconds(), err
}

func buildStreamBody(profile Profile, messages []ChatMessage) map[string]any {
	var sysParts []string
	nonSys := make([]map[string]string, 0, len(messages))
	for _, m := range messages {
		if m.Role == "system" {
			if strings.TrimSpace(m.Content) != "" {
				sysParts = append(sysParts, m.Content)
			}
		} else {
			nonSys = append(nonSys, map[string]string{"role": m.Role, "content": m.Content})
		}
	}
	joinedSys := strings.Join(sysParts, "\n\n")
	switch profile.APIProtocol {
	case ProtocolResponses:
		body := map[string]any{
			"model":  strings.TrimSpace(profile.Model),
			"input":  nonSys,
			"stream": true,
		}
		if joinedSys != "" {
			body["instructions"] = joinedSys
		}
		return body
	case ProtocolAnthropicMessages:
		body := map[string]any{
			"model":      strings.TrimSpace(profile.Model),
			"max_tokens": 4096,
			"messages":   nonSys,
			"stream":     true,
		}
		if joinedSys != "" {
			body["system"] = joinedSys
		}
		return body
	default:
		all := make([]map[string]string, 0, len(messages))
		for _, m := range messages {
			all = append(all, map[string]string{"role": m.Role, "content": m.Content})
		}
		return map[string]any{
			"model":    strings.TrimSpace(profile.Model),
			"messages": all,
			"stream":   true,
		}
	}
}

// StreamChat streams assistant tokens across all 3 protocols with non-SSE JSON fallback.
func StreamChat(ctx context.Context, profile Profile, apiKey string, messages []ChatMessage, onDelta func(string)) (string, error) {
	if strings.TrimSpace(profile.Model) == "" {
		return "", errors.New("请先配置模型名称")
	}
	target, err := ResolveRequestURL(profile)
	if err != nil {
		return "", err
	}
	reqBytes, _ := json.Marshal(buildStreamBody(profile, messages))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, bytes.NewReader(reqBytes))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "text/event-stream")
	applyAuthHeaders(req, profile.APIProtocol, apiKey)

	client := newSafeHTTPClient(180 * time.Second)
	resp, err := client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
		return "", fmt.Errorf("AI 流式请求失败 (HTTP %d): %s", resp.StatusCode, truncateErr(body))
	}

	var accumulated strings.Builder
	var rawBuf strings.Builder
	sawSSE := false

	scanner := bufio.NewScanner(resp.Body)
	scanner.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)
	for scanner.Scan() {
		line := scanner.Text()
		rawBuf.WriteString(line)
		rawBuf.WriteByte('\n')
		trimmed := strings.TrimSpace(line)
		if !strings.HasPrefix(trimmed, "data:") {
			continue
		}
		sawSSE = true
		data := strings.TrimSpace(strings.TrimPrefix(trimmed, "data:"))
		if data == "" || data == "[DONE]" {
			continue
		}
		delta := extractSSEDelta(profile.APIProtocol, []byte(data), accumulated.Len() == 0)
		if delta != "" {
			accumulated.WriteString(delta)
			if onDelta != nil {
				onDelta(delta)
			}
		}
	}
	if err := scanner.Err(); err != nil && !errors.Is(err, context.Canceled) {
		if accumulated.Len() > 0 {
			return accumulated.String(), err
		}
		return "", err
	}
	if !sawSSE && accumulated.Len() == 0 && rawBuf.Len() > 0 {
		txt, err := extractNonStreamText(profile.APIProtocol, []byte(rawBuf.String()))
		if err != nil {
			return "", err
		}
		if txt != "" && onDelta != nil {
			onDelta(txt)
		}
		return txt, nil
	}
	return accumulated.String(), nil
}

func extractSSEDelta(protocol APIProtocol, data []byte, emptySoFar bool) string {
	var obj map[string]any
	if json.Unmarshal(data, &obj) != nil {
		return ""
	}
	switch protocol {
	case ProtocolResponses:
		typ, _ := obj["type"].(string)
		if typ == "response.output_text.delta" {
			if d, ok := obj["delta"].(string); ok {
				return d
			}
		} else if emptySoFar && typ == "response.output_text.done" {
			if t, ok := obj["text"].(string); ok {
				return t
			}
		}
	case ProtocolAnthropicMessages:
		typ, _ := obj["type"].(string)
		if typ == "content_block_delta" {
			if dm, ok := obj["delta"].(map[string]any); ok {
				if t, ok := dm["text"].(string); ok {
					return t
				}
			}
		}
	default:
		if choices, ok := obj["choices"].([]any); ok && len(choices) > 0 {
			if c0, ok := choices[0].(map[string]any); ok {
				if dm, ok := c0["delta"].(map[string]any); ok {
					if c, ok := dm["content"].(string); ok {
						return c
					}
				}
				if emptySoFar {
					if mm, ok := c0["message"].(map[string]any); ok {
						if c, ok := mm["content"].(string); ok {
							return c
						}
					}
				}
			}
		}
	}
	return ""
}

func truncateErr(b []byte) string {
	s := strings.TrimSpace(string(b))
	if len(s) > 260 {
		return s[:260] + "…"
	}
	return s
}
