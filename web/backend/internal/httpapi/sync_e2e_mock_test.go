package httpapi

import (
	"bufio"
	"bytes"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"way2offer-web/internal/syncproto"
)

type e2eMemKV struct{ m map[string]string }

func (k *e2eMemKV) Get(key string) (string, error) { return k.m[key], nil }
func (k *e2eMemKV) Set(key, v string) error        { k.m[key] = v; return nil }
func (k *e2eMemKV) Delete(key string) error        { delete(k.m, key); return nil }

type e2eMockDAV struct {
	mu      sync.Mutex
	files   map[string][]byte
	user    string
	pass    string
	offline bool
}

func newE2EMockDAV(t *testing.T, user, pass string) (*httptest.Server, *e2eMockDAV) {
	t.Helper()
	m := &e2eMockDAV{files: map[string][]byte{}, user: user, pass: pass}
	srv := httptest.NewServer(http.HandlerFunc(m.serveHTTP))
	t.Cleanup(srv.Close)
	return srv, m
}

func (m *e2eMockDAV) setOffline(v bool) { m.mu.Lock(); m.offline = v; m.mu.Unlock() }

func (m *e2eMockDAV) serveHTTP(w http.ResponseWriter, r *http.Request) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.offline {
		w.WriteHeader(http.StatusServiceUnavailable)
		return
	}
	if u, p, ok := r.BasicAuth(); !ok || u != m.user || p != m.pass {
		w.WriteHeader(http.StatusUnauthorized)
		return
	}
	p := "/" + strings.Trim(r.URL.Path, "/")
	switch r.Method {
	case "MKCOL":
		w.WriteHeader(http.StatusCreated)
	case "PROPFIND":
		prefix := p
		if prefix != "/" {
			prefix += "/"
		}
		var rows []string
		rows = append(rows, fmt.Sprintf(`<d:response><d:href>%s</d:href><d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>`, xmlEsc(prefix)))
		for k, data := range m.files {
			if strings.HasPrefix(k, prefix) && !strings.Contains(strings.TrimPrefix(k, prefix), "/") {
				etag := `"` + syncproto.SHA256Hex(data) + `"`
				rows = append(rows, fmt.Sprintf(`<d:response><d:href>%s</d:href><d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop><d:getetag>%s</d:getetag><d:getcontentlength>%d</d:getcontentlength><d:resourcetype/></d:prop></d:propstat></d:response>`, xmlEsc(k), xmlEsc(etag), len(data)))
			}
		}
		w.Header().Set("Content-Type", "application/xml")
		w.WriteHeader(http.StatusMultiStatus)
		_, _ = io.WriteString(w, `<?xml version="1.0" encoding="utf-8"?><d:multistatus xmlns:d="DAV:">`+strings.Join(rows, "")+`</d:multistatus>`)
	case http.MethodGet, http.MethodHead:
		data, ok := m.files[p]
		if !ok {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		etag := `"` + syncproto.SHA256Hex(data) + `"`
		w.Header().Set("ETag", etag)
		if r.Header.Get("If-None-Match") == etag {
			w.WriteHeader(http.StatusNotModified)
			return
		}
		w.WriteHeader(http.StatusOK)
		if r.Method == http.MethodGet {
			_, _ = w.Write(data)
		}
	case http.MethodPut:
		data, _ := io.ReadAll(r.Body)
		existing, ok := m.files[p]
		if r.Header.Get("If-None-Match") == "*" && ok {
			w.WriteHeader(http.StatusPreconditionFailed)
			return
		}
		if im := r.Header.Get("If-Match"); im != "" && (!ok || `"`+syncproto.SHA256Hex(existing)+`"` != im) {
			w.WriteHeader(http.StatusPreconditionFailed)
			return
		}
		m.files[p] = append([]byte(nil), data...)
		w.Header().Set("ETag", `"`+syncproto.SHA256Hex(data)+`"`)
		w.WriteHeader(http.StatusCreated)
	case http.MethodDelete:
		delete(m.files, p)
		w.WriteHeader(http.StatusNoContent)
	}
}

func xmlEsc(s string) string {
	var b bytes.Buffer
	_ = xml.EscapeText(&b, []byte(s))
	return b.String()
}

func e2eCall(t *testing.T, method, url string, payload any) (int, []byte) {
	t.Helper()
	var body io.Reader
	if payload != nil {
		raw, _ := json.Marshal(payload)
		body = bytes.NewReader(raw)
	}
	req, _ := http.NewRequest(method, url, body)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Client-TZ", "Asia/Shanghai")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("%s %s: %v", method, url, err)
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(resp.Body)
	return resp.StatusCode, raw
}

type sseMsg struct{ event, data string }

func startSSEClient(t *testing.T, url string) (<-chan sseMsg, func()) {
	t.Helper()
	req, _ := http.NewRequest(http.MethodGet, url, nil)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("GET %s: %v", url, err)
	}
	ch := make(chan sseMsg, 32)
	go func() {
		defer close(ch)
		sc := bufio.NewScanner(resp.Body)
		var ev, data string
		for sc.Scan() {
			line := sc.Text()
			if strings.HasPrefix(line, "event: ") {
				ev = strings.TrimPrefix(line, "event: ")
			} else if strings.HasPrefix(line, "data: ") {
				data = strings.TrimPrefix(line, "data: ")
			} else if line == "" && ev != "" {
				ch <- sseMsg{event: ev, data: data}
				ev, data = "", ""
			}
		}
	}()
	return ch, func() { _ = resp.Body.Close() }
}

func waitSSE(t *testing.T, ch <-chan sseMsg, wantEvent string) sseMsg {
	t.Helper()
	deadline := time.After(5 * time.Second)
	for {
		select {
		case msg, ok := <-ch:
			if !ok {
				t.Fatalf("SSE closed while waiting for %s", wantEvent)
			}
			if msg.event == wantEvent {
				return msg
			}
		case <-deadline:
			t.Fatalf("timed out waiting for SSE event %s", wantEvent)
		}
	}
}
