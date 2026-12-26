package httpapi

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"

	"way2offer-web/internal/storage"
)

func TestCompareSemver(t *testing.T) {
	cases := []struct {
		a, b string
		want int
	}{
		{"1.4.1", "1.4.2", -1},
		{"1.4.2", "1.4.10", -1},
		{"v1.4.2", "1.4.2", 0},
		{"1.4", "1.4.0", 0},
		{"2.0.0", "1.9.9", 1},
		{"1.4.2", "1.4.1", 1},
	}
	for _, tc := range cases {
		if got := CompareSemver(tc.a, tc.b); got != tc.want {
			t.Fatalf("CompareSemver(%q, %q) = %d, want %d", tc.a, tc.b, got, tc.want)
		}
	}
}

func TestHandleUpdateCheckETagAndCache(t *testing.T) {
	var hits atomic.Int32
	gh := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		if r.Header.Get("If-None-Match") == `"v9.9.9"` {
			w.WriteHeader(http.StatusNotModified)
			return
		}
		w.Header().Set("ETag", `"v9.9.9"`)
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{
			"tag_name": "v9.9.9",
			"html_url": "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/v9.9.9",
			"body": "### 优化\n- 测试更新",
			"assets": [{"name": "Way2Offer-9.9.9.dmg", "browser_download_url": "https://example.com/Way2Offer-9.9.9.dmg"}]
		}`))
	}))
	defer gh.Close()

	st, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(st, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	srv.githubReleaseURL = gh.URL

	// 1. First request hits GitHub and parses update
	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/app/update-check", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	var info AppUpdateInfo
	if err := json.Unmarshal(rec.Body.Bytes(), &info); err != nil {
		t.Fatal(err)
	}
	if !info.HasUpdate || info.LatestVersion != "9.9.9" || info.DMGDownloadURL != "https://example.com/Way2Offer-9.9.9.dmg" {
		t.Fatalf("unexpected info: %+v", info)
	}
	if hits.Load() != 1 {
		t.Fatalf("expected 1 upstream hit, got %d", hits.Load())
	}

	// 2. Second non-forced request serves from TTL cache (0 extra upstream hits)
	rec2 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec2, httptest.NewRequest(http.MethodGet, "/api/app/update-check", nil))
	if rec2.Code != http.StatusOK || hits.Load() != 1 {
		t.Fatalf("expected TTL cache hit, code=%d hits=%d", rec2.Code, hits.Load())
	}

	// 3. Forced request sends ETag and handles 304 seamlessly
	rec3 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec3, httptest.NewRequest(http.MethodGet, "/api/app/update-check?force=1", nil))
	if rec3.Code != http.StatusOK || hits.Load() != 2 {
		t.Fatalf("expected ETag 304 check, code=%d hits=%d", rec3.Code, hits.Load())
	}
	var info3 AppUpdateInfo
	if err := json.Unmarshal(rec3.Body.Bytes(), &info3); err != nil {
		t.Fatal(err)
	}
	if !info3.HasUpdate || info3.LatestVersion != "9.9.9" {
		t.Fatalf("unexpected 304 info: %+v", info3)
	}
}

func TestHandleUpdateCheckFallsBackOn403RateLimit(t *testing.T) {
	apiSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = w.Write([]byte(`{"message":"API rate limit exceeded"}`))
	}))
	defer apiSrv.Close()

	webSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/releases/latest":
			http.Redirect(w, r, "/releases/tag/v9.9.8", http.StatusFound)
		case "/releases/tag/v9.9.8":
			w.Header().Set("Content-Type", "application/json")
			_, _ = w.Write([]byte(`{"id":1,"tag_name":"v9.9.8"}`))
		case "/releases/latest-html":
			http.Redirect(w, r, "/releases/tag/v9.9.9", http.StatusFound)
		case "/releases/tag/v9.9.9":
			w.Header().Set("Content-Type", "text/html")
			_, _ = w.Write([]byte(`<html>release</html>`))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer webSrv.Close()

	st, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(st, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	srv.githubReleaseURL = apiSrv.URL
	srv.githubWebReleaseURL = webSrv.URL + "/releases/latest"

	rec := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/app/update-check?force=1", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 fallback, got %d: %s", rec.Code, rec.Body.String())
	}
	var info AppUpdateInfo
	if err := json.Unmarshal(rec.Body.Bytes(), &info); err != nil {
		t.Fatal(err)
	}
	if !info.HasUpdate || info.LatestVersion != "9.9.8" {
		t.Fatalf("unexpected fallback info: %+v", info)
	}

	// HTML-only redirect fallback also resolves tag from redirected URL
	srv.githubWebReleaseURL = webSrv.URL + "/releases/latest-html"
	rec2 := httptest.NewRecorder()
	srv.Handler().ServeHTTP(rec2, httptest.NewRequest(http.MethodGet, "/api/app/update-check?force=1", nil))
	if rec2.Code != http.StatusOK {
		t.Fatalf("expected 200 HTML fallback, got %d: %s", rec2.Code, rec2.Body.String())
	}
	var info2 AppUpdateInfo
	if err := json.Unmarshal(rec2.Body.Bytes(), &info2); err != nil {
		t.Fatal(err)
	}
	if !info2.HasUpdate || info2.LatestVersion != "9.9.9" {
		t.Fatalf("unexpected HTML fallback info: %+v", info2)
	}
}
