package ai

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
)

func TestSecretStoreAESGCMRoundTrip(t *testing.T) {
	store := NewSecretStore(t.TempDir())
	if err := store.Set("p1", "Bearer sk-test-1234567890"); err != nil {
		t.Fatal(err)
	}
	got, err := store.Get("p1")
	if err != nil || got != "sk-test-1234567890" {
		t.Fatalf("expected sanitized key, got %q err=%v", got, err)
	}
	masked, err := store.AllMasked()
	if err != nil || masked["p1"] != "sk-t••••7890" {
		t.Fatalf("unexpected mask: %+v", masked)
	}
	if err := store.Delete("p1"); err != nil {
		t.Fatal(err)
	}
	got, _ = store.Get("p1")
	if got != "" {
		t.Fatalf("expected deleted key empty, got %q", got)
	}
}

func TestValidateEndpointSSRFAndRedirect(t *testing.T) {
	if _, err := ValidateEndpoint("http://169.254.169.254/latest", false); err == nil {
		t.Fatalf("expected non-localhost http rejected")
	}
	if _, err := ValidateEndpoint("https://user:pass@api.openai.com/v1", false); err == nil {
		t.Fatalf("expected userinfo rejected")
	}
	if _, err := ValidateEndpoint("http://127.0.0.1:11434/v1", false); err != nil {
		t.Fatalf("expected localhost http allowed: %v", err)
	}
	u, err := ResolveRequestURL(Profile{Endpoint: "https://api.openai.com/v1/chat/completions/", APIProtocol: ProtocolResponses})
	if err != nil || u != "https://api.openai.com/v1/responses" {
		t.Fatalf("unexpected resolved URL: %s err=%v", u, err)
	}

	// Cross-origin redirect must be blocked
	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"choices":[{"message":{"content":"leaked"}}]}`))
	}))
	defer target.Close()
	redir := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, target.URL, http.StatusFound)
	}))
	defer redir.Close()
	_, err = Request(context.Background(), Profile{Endpoint: redir.URL, Model: "m", APIProtocol: ProtocolChatCompletions}, "sk-secret", "sys", "hi", 0)
	if err == nil || !strings.Contains(err.Error(), "cross-origin") {
		t.Fatalf("expected cross-origin redirect blocked, got %v", err)
	}
}

func TestThreeProtocolsRequestStreamAndRetry(t *testing.T) {
	var attempts atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/v1/chat/completions":
			if attempts.Add(1) == 1 {
				w.Header().Set("Retry-After", "0.5")
				http.Error(w, "rate limit", http.StatusTooManyRequests)
				return
			}
			if r.Header.Get("Accept") == "text/event-stream" {
				w.Header().Set("Content-Type", "text/event-stream")
				fmt.Fprint(w, "data: {\"choices\":[{\"delta\":{\"content\":\"Hello \"}}]}\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"Chat\"}}]}\n\ndata: [DONE]\n\n")
				return
			}
			fmt.Fprint(w, `{"choices":[{"message":{"content":"OK-chat"}}]}`)
		case "/v1/responses":
			if r.Header.Get("Accept") == "text/event-stream" {
				w.Header().Set("Content-Type", "text/event-stream")
				fmt.Fprint(w, "data: {\"type\":\"response.output_text.delta\",\"delta\":\"Hi \"}\n\ndata: {\"type\":\"response.output_text.delta\",\"delta\":\"Resp\"}\n\n")
				return
			}
			fmt.Fprint(w, `{"output_text":"OK-resp"}`)
		case "/v1/messages":
			if r.Header.Get("x-api-key") != "ant-key" {
				http.Error(w, "missing x-api-key", http.StatusUnauthorized)
				return
			}
			if r.Header.Get("Accept") == "text/event-stream" {
				w.Header().Set("Content-Type", "text/event-stream")
				fmt.Fprint(w, "data: {\"type\":\"content_block_delta\",\"delta\":{\"text\":\"Hi \"}}\n\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"text\":\"Claude\"}}\n\n")
				return
			}
			fmt.Fprint(w, `{"content":[{"type":"text","text":"OK-claude"}]}`)
		}
	}))
	defer srv.Close()

	// ChatCompletions with 429 retry
	out, err := Request(context.Background(), Profile{Endpoint: srv.URL + "/v1", Model: "gpt", APIProtocol: ProtocolChatCompletions}, "k", "s", "p", 1)
	if err != nil || out != "OK-chat" {
		t.Fatalf("chat request failed: %q err=%v", out, err)
	}
	// Stream ChatCompletions
	var chunks []string
	out, err = StreamChat(context.Background(), Profile{Endpoint: srv.URL + "/v1", Model: "gpt", APIProtocol: ProtocolChatCompletions}, "k", []ChatMessage{{Role: "user", Content: "hi"}}, func(d string) { chunks = append(chunks, d) })
	if err != nil || out != "Hello Chat" || len(chunks) != 2 {
		t.Fatalf("chat stream failed: %q chunks=%v err=%v", out, chunks, err)
	}
	// Responses request + stream
	out, err = Request(context.Background(), Profile{Endpoint: srv.URL + "/v1", Model: "gpt", APIProtocol: ProtocolResponses}, "k", "s", "p", 0)
	if err != nil || out != "OK-resp" {
		t.Fatalf("responses request failed: %q err=%v", out, err)
	}
	out, err = StreamChat(context.Background(), Profile{Endpoint: srv.URL + "/v1", Model: "gpt", APIProtocol: ProtocolResponses}, "k", []ChatMessage{{Role: "user", Content: "hi"}}, nil)
	if err != nil || out != "Hi Resp" {
		t.Fatalf("responses stream failed: %q err=%v", out, err)
	}
	// Anthropic request + stream
	out, err = Request(context.Background(), Profile{Endpoint: srv.URL + "/v1", Model: "claude", APIProtocol: ProtocolAnthropicMessages}, "ant-key", "s", "p", 0)
	if err != nil || out != "OK-claude" {
		t.Fatalf("anthropic request failed: %q err=%v", out, err)
	}
	out, err = StreamChat(context.Background(), Profile{Endpoint: srv.URL + "/v1", Model: "claude", APIProtocol: ProtocolAnthropicMessages}, "ant-key", []ChatMessage{{Role: "user", Content: "hi"}}, nil)
	if err != nil || out != "Hi Claude" {
		t.Fatalf("anthropic stream failed: %q err=%v", out, err)
	}
}
