package httpapi

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sort"
	"testing"
	"time"

	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncengine"
)

func TestM6HTTPEndpointsAndWebToPWASSELatencyP95(t *testing.T) {
	davSrv, _ := newE2EMockDAV(t, "u6", "p6")
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	webSrv := httptest.NewServer(srv.Handler())
	defer webSrv.Close()

	_, _ = e2eCall(t, http.MethodGet, webSrv.URL+"/api/workspace", nil)
	connIn := syncengine.ConnectInput{
		Provider: "webdav", BaseURL: davSrv.URL, Username: "u6", Password: "p6",
		RemoteDir: "/w2o-m6/", Passphrase: "m6-strong-pass-1", DeviceName: "Web-M6",
	}
	_, prevRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/preview", connIn)
	var prevResp struct{ Preview syncengine.ConnectPreview `json:"preview"` }
	_ = json.Unmarshal(prevRaw, &prevResp)
	autoOff := false
	code, connRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/connect", syncengine.ConnectConfirm{
		PreviewID: prevResp.Preview.PreviewID, Strategy: "merge", AutoSync: &autoOff,
	})
	if code != http.StatusOK {
		t.Fatalf("connect failed %d: %s", code, connRaw)
	}
	var connResp syncengine.ConnectResult
	_ = json.Unmarshal(connRaw, &connResp)

	// Measure 10 Web -> PWA SSE delivery latencies (Section 13.2: P95 < 1000ms).
	sseCh, closeSSE := startSSEClient(t, webSrv.URL+"/api/events")
	defer closeSSE()
	waitSSE(t, sseCh, "connected")

	samples := make([]int64, 0, 10)
	for i := 0; i < 10; i++ {
		t0 := time.Now()
		c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/quick-notes", map[string]any{
			"title": "SSE测速", "content": "第N条",
		})
		if c != http.StatusOK {
			t.Fatalf("create note %d failed %d: %s", i, c, b)
		}
		waitSSE(t, sseCh, "data.changed")
		samples = append(samples, time.Since(t0).Milliseconds())
	}
	sort.Slice(samples, func(i, j int) bool { return samples[i] < samples[j] })
	p50, p95 := samples[len(samples)/2], samples[len(samples)-1]
	if p95 >= 1000 {
		t.Fatalf("13.2 SSE P95 budget exceeded: %dms >= 1000ms", p95)
	}

	// Verify M6 endpoints: /api/sync/snapshot, /api/sync/recovery-drill, /api/sync/history, /api/sync/rebuild-epoch.
	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/snapshot", map[string]any{}); c != http.StatusOK {
		t.Fatalf("snapshot endpoint failed %d: %s", c, b)
	}
	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/recovery-drill", map[string]any{"recoveryKey": connResp.RecoveryKey}); c != http.StatusOK {
		t.Fatalf("recovery-drill endpoint failed %d: %s", c, b)
	}
	if c, b := e2eCall(t, http.MethodGet, webSrv.URL+"/api/sync/history?limit=10", nil); c != http.StatusOK {
		t.Fatalf("history endpoint failed %d: %s", c, b)
	}
	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/rebuild-epoch", map[string]any{"passphrase": "m6-new-pass-2"}); c != http.StatusOK {
		t.Fatalf("rebuild-epoch endpoint failed %d: %s", c, b)
	}
	t.Logf("[M6-BENCH 13.2 SSE] Web->PWA 10 samples P50=%dms P95=%dms (<1000ms)", p50, p95)
}
