package syncengine_test

import (
	"context"
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"path"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"way2offer-web/internal/syncengine"
	"way2offer-web/internal/syncproto"
)

func TestM2FolderRemoteProbeOverlapGuardAndEncryptedSync(t *testing.T) {
	ctx := context.Background()
	root := t.TempDir()
	bizDir := filepath.Join(root, "business")
	syncDir := filepath.Join(root, "cloud-sync")

	// Overlap guard: sync folder inside business dir or vice versa MUST fail.
	if _, err := syncengine.NewFolderRemote(filepath.Join(bizDir, "sub"), bizDir); err == nil {
		t.Fatalf("expected error when sync folder is inside business dir")
	}
	if _, err := syncengine.NewFolderRemote(root, bizDir); err == nil {
		t.Fatalf("expected error when business dir is inside sync folder")
	}

	fr, err := syncengine.NewFolderRemote(syncDir, bizDir)
	if err != nil {
		t.Fatalf("NewFolderRemote: %v", err)
	}
	probe := syncengine.ProbeRemote(ctx, "folder", fr)
	if !probe.OK || !probe.SupportsList || !probe.SupportsConditionalWrite || !probe.SupportsDelete {
		t.Fatalf("FolderRemote probe failed: %+v", probe)
	}
	// Probe must clean up its own test objects
	leftovers, _ := fr.List(ctx, "")
	if len(leftovers) != 0 {
		t.Fatalf("probe left %d files behind: %+v", len(leftovers), leftovers)
	}

	// Full encrypted 2-peer sync over FolderRemote
	kr, _, _, _ := syncengine.CreateRepoCrypto("repo-m1", 1, "folder-pass-123")
	a := newPeerWithRemote(t, syncengine.NewEncryptedRemote(fr, kr), "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, syncengine.NewEncryptedRemote(fr, kr), "devB", "en", testGoal2, 3)
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "f-a-1")
	_, _ = b.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 4, "", "f-b-1")
	syncAll(t, a, b)
	if a.task1Completed() != 9 || b.task1Completed() != 9 {
		t.Fatalf("folder encrypted sync mismatch: A=%d B=%d want 9", a.task1Completed(), b.task1Completed())
	}
}

type mockDAVServer struct {
	mu                      sync.Mutex
	files                   map[string][]byte
	dirs                    map[string]bool
	user                    string
	pass                    string
	offline                 bool
	conflictOnExistingMKCOL bool
	getCount                int
	mkcolCount              int
}

func newMockDAV(t *testing.T, user, pass string) (*httptest.Server, *mockDAVServer) {
	t.Helper()
	m := &mockDAVServer{files: map[string][]byte{}, dirs: map[string]bool{"/": true}, user: user, pass: pass}
	srv := httptest.NewServer(http.HandlerFunc(m.serveHTTP))
	t.Cleanup(srv.Close)
	return srv, m
}

func (m *mockDAVServer) serveHTTP(w http.ResponseWriter, r *http.Request) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.offline {
		w.WriteHeader(http.StatusServiceUnavailable)
		return
	}
	u, p, ok := r.BasicAuth()
	if !ok || u != m.user || p != m.pass {
		w.WriteHeader(http.StatusUnauthorized)
		return
	}
	pClean := "/" + strings.Trim(r.URL.Path, "/")
	switch r.Method {
	case "MKCOL":
		m.mkcolCount++
		parent := path.Dir(pClean)
		if !m.dirs[parent] {
			w.WriteHeader(http.StatusConflict)
			return
		}
		if m.dirs[pClean] {
			if m.conflictOnExistingMKCOL {
				w.WriteHeader(http.StatusConflict)
			} else {
				w.WriteHeader(http.StatusMethodNotAllowed)
			}
			return
		}
		m.dirs[pClean] = true
		w.WriteHeader(http.StatusCreated)
	case "PROPFIND":
		if !m.dirs[pClean] {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		prefix := pClean
		if prefix != "/" {
			prefix += "/"
		}
		var responses []string
		responses = append(responses, fmt.Sprintf(`<d:response><d:href>%s</d:href><d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>`, prefix))
		if r.Header.Get("Depth") != "0" {
			for d := range m.dirs {
				if d != pClean && strings.HasPrefix(d, prefix) && !strings.Contains(strings.TrimPrefix(d, prefix), "/") {
					responses = append(responses, fmt.Sprintf(`<d:response><d:href>%s/</d:href><d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>`, d))
				}
			}
			for k, data := range m.files {
				if strings.HasPrefix(k, prefix) && !strings.Contains(strings.TrimPrefix(k, prefix), "/") {
					etag := `"` + syncproto.SHA256Hex(data) + `"`
					var esc bytesEscape
					responses = append(responses, fmt.Sprintf(`<d:response><d:href>%s</d:href><d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop><d:getetag>%s</d:getetag><d:getcontentlength>%d</d:getcontentlength><d:resourcetype/></d:prop></d:propstat></d:response>`, esc.escape(k), esc.escape(etag), len(data)))
				}
			}
		}
		w.Header().Set("Content-Type", "application/xml")
		w.WriteHeader(http.StatusMultiStatus)
		_, _ = io.WriteString(w, `<?xml version="1.0" encoding="utf-8"?><d:multistatus xmlns:d="DAV:">`+strings.Join(responses, "")+`</d:multistatus>`)
	case http.MethodGet, http.MethodHead:
		m.getCount++
		data, exists := m.files[pClean]
		if !exists {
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
		if !m.dirs[path.Dir(pClean)] {
			w.WriteHeader(http.StatusConflict)
			return
		}
		data, _ := io.ReadAll(r.Body)
		existing, exists := m.files[pClean]
		if r.Header.Get("If-None-Match") == "*" && exists {
			w.WriteHeader(http.StatusPreconditionFailed)
			return
		}
		if im := r.Header.Get("If-Match"); im != "" {
			if !exists || `"`+syncproto.SHA256Hex(existing)+`"` != im {
				w.WriteHeader(http.StatusPreconditionFailed)
				return
			}
		}
		m.files[pClean] = data
		w.Header().Set("ETag", `"`+syncproto.SHA256Hex(data)+`"`)
		w.WriteHeader(http.StatusCreated)
	case http.MethodDelete:
		delete(m.files, pClean)
		delete(m.dirs, pClean)
		w.WriteHeader(http.StatusNoContent)
	}
}

type bytesEscape struct{}

func (bytesEscape) escape(s string) string {
	var sb strings.Builder
	_ = xml.EscapeText(&sb, []byte(s))
	return sb.String()
}

func TestM2WebDAVRemoteProbeAuthOfflineRetryAndEncryptedSync(t *testing.T) {
	ctx := context.Background()
	srv, dav := newMockDAV(t, "alice", "app-secret")

	// Reject plain HTTP for non-loopback host
	if _, err := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{BaseURL: "http://dav.example.com/remote.php/dav"}); err == nil {
		t.Fatalf("expected non-loopback plain HTTP WebDAV URL to be rejected")
	}

	// Wrong credentials -> Probe fails cleanly
	badDAV, _ := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{BaseURL: srv.URL, Username: "alice", Password: "wrong", RemoteDir: "/Way2Offer"})
	if pr := syncengine.ProbeRemote(ctx, "webdav", badDAV); pr.OK {
		t.Fatalf("expected bad auth probe to fail")
	}

	davRemote, err := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{BaseURL: srv.URL, Username: "alice", Password: "app-secret", RemoteDir: "/Way2Offer"})
	if err != nil {
		t.Fatalf("NewWebDAVRemote: %v", err)
	}
	probe := syncengine.ProbeRemote(ctx, "webdav", davRemote)
	if !probe.OK || !probe.SupportsList || !probe.SupportsIfNoneMatch || !probe.SupportsConditionalWrite || !probe.SupportsDelete {
		t.Fatalf("WebDAV probe failed: %+v", probe)
	}

	kr, _, _, _ := syncengine.CreateRepoCrypto("repo-m1", 1, "webdav-pass-123")
	a := newPeerWithRemote(t, syncengine.NewEncryptedRemote(davRemote, kr), "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, syncengine.NewEncryptedRemote(davRemote, kr), "devB", "en", testGoal2, 3)

	// Offline edits while WebDAV is unreachable -> fail gracefully, then converge when back online!
	dav.offline = true
	_, _ = a.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 2, "", "dav-a-1")
	_, _ = b.eng.AddTaskProgress(testGoal1, testTask1, testDay, testTZ, 1, "", "dav-b-1")
	if _, err := a.eng.SyncOnce(ctx); !errors.Is(err, syncengine.ErrTemporary) {
		t.Fatalf("expected ErrTemporary while WebDAV offline, got %v", err)
	}
	dav.offline = false
	syncAll(t, a, b)
	if a.task1Completed() != 6 || b.task1Completed() != 6 {
		t.Fatalf("WebDAV encrypted sync mismatch: A=%d B=%d want 6", a.task1Completed(), b.task1Completed())
	}
}

func TestWebDAVRemoteAutoCreatesMissingRemoteDirAndStrict409(t *testing.T) {
	ctx := context.Background()
	srv, dav := newMockDAV(t, "alice", "app-secret")
	dav.dirs["/dav"] = true

	// 1. Multi-level missing RemoteDir under /dav must be created top-down before probe/PUT.
	r1, err := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{
		BaseURL: srv.URL + "/dav", Username: "alice", Password: "app-secret", RemoteDir: "/team/Way2Offer/",
	})
	if err != nil {
		t.Fatalf("NewWebDAVRemote: %v", err)
	}
	if p := syncengine.ProbeRemote(ctx, "webdav", r1); !p.OK {
		t.Fatalf("expected nested missing RemoteDir probe to succeed, got: %+v", p)
	}

	// 2. Direct root-level object (e.g. repository.json) must also create missing RemoteDir.
	r2, err := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{
		BaseURL: srv.URL + "/dav", Username: "alice", Password: "app-secret", RemoteDir: "/fresh/sub/",
	})
	if err != nil {
		t.Fatalf("NewWebDAVRemote r2: %v", err)
	}
	if _, err := r2.PutImmutable(ctx, "repository.json", []byte(`{"ok":true}`)); err != nil {
		t.Fatalf("expected root-level PUT to create missing RemoteDir, got: %v", err)
	}

	// 3. Non-standard server returning 409 on MKCOL for an existing dir should verify via PROPFIND Depth: 0.
	dav.conflictOnExistingMKCOL = true
	r3, err := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{
		BaseURL: srv.URL + "/dav", Username: "alice", Password: "app-secret", RemoteDir: "/team/Way2Offer/",
	})
	if err != nil {
		t.Fatalf("NewWebDAVRemote r3: %v", err)
	}
	if p := syncengine.ProbeRemote(ctx, "webdav", r3); !p.OK {
		t.Fatalf("expected probe to tolerate 409 on existing MKCOL, got: %+v", p)
	}

	// 4. Truly missing BaseURL mount point must still fail with HTTP 409.
	rBadBase, _ := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{
		BaseURL: srv.URL + "/missing-mount", Username: "alice", Password: "app-secret", RemoteDir: "/Way2Offer/",
	})
	if p := syncengine.ProbeRemote(ctx, "webdav", rBadBase); p.OK || !strings.Contains(p.Error, "409") {
		t.Fatalf("expected missing BaseURL mount to fail with 409, got: %+v", p)
	}

	// 5. Root RemoteDir ("/") under /dav works cleanly.
	dav.conflictOnExistingMKCOL = false
	rRoot, _ := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{
		BaseURL: srv.URL + "/dav", Username: "alice", Password: "app-secret", RemoteDir: "/",
	})
	if p := syncengine.ProbeRemote(ctx, "webdav", rRoot); !p.OK {
		t.Fatalf("expected root RemoteDir probe to succeed, got: %+v", p)
	}

	// 6. Restarted WebDAVRemote seeds existing objects/<xx> shard dirs in 1 PROPFIND instead of N MKCOLs.
	for _, shard := range []string{"aa", "bb", "cc", "dd"} {
		if _, err := r1.PutImmutable(ctx, "v1/1/objects/"+shard+"/"+shard+"01", []byte("seed-"+shard)); err != nil {
			t.Fatalf("seed object %s: %v", shard, err)
		}
	}
	dav.conflictOnExistingMKCOL = true
	dav.mu.Lock()
	dav.mkcolCount = 0
	dav.mu.Unlock()
	rRestart, _ := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{
		BaseURL: srv.URL + "/dav", Username: "alice", Password: "app-secret", RemoteDir: "/team/Way2Offer/",
	})
	for _, shard := range []string{"aa", "bb", "cc", "dd"} {
		if _, err := rRestart.PutImmutable(ctx, "v1/1/objects/"+shard+"/"+shard+"02", []byte("next-"+shard)); err != nil {
			t.Fatalf("restarted put %s: %v", shard, err)
		}
	}
	dav.mu.Lock()
	mkcols := dav.mkcolCount
	dav.mu.Unlock()
	// Only the 5 ancestor dirs (team, Way2Offer, v1, 1, objects) should get MKCOL; 0 MKCOLs for aa/bb/cc/dd!
	if mkcols > 5 {
		t.Fatalf("expected existing object shard dirs to be seeded without per-shard MKCOLs, got mkcolCount=%d", mkcols)
	}
}

func TestWebDAVAdaptiveRetryOnBurst429WithoutRetryAfter(t *testing.T) {
	ctx := context.Background()
	var mu sync.Mutex
	var lastReq time.Time
	var rateLimitedOnce bool
	var longRetry bool
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		if longRetry {
			w.Header().Set("Retry-After", "45")
			w.WriteHeader(http.StatusTooManyRequests)
			return
		}
		now := time.Now()
		if !lastReq.IsZero() && now.Sub(lastReq) < 200*time.Millisecond {
			rateLimitedOnce = true
			w.WriteHeader(http.StatusTooManyRequests)
			return
		}
		lastReq = now
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	}))
	defer srv.Close()

	r, err := syncengine.NewWebDAVRemote(syncengine.WebDAVConfig{BaseURL: srv.URL, RemoteDir: "/"})
	if err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 4; i++ {
		body, _, err := r.Get(ctx, fmt.Sprintf("f-%d", i))
		if err != nil || string(body) != "ok" {
			t.Fatalf("req %d failed under burst limiter: body=%q err=%v", i, string(body), err)
		}
	}
	if !rateLimitedOnce {
		t.Fatalf("expected mock server to trigger at least one burst 429 before pacing kicked in")
	}

	// Long Retry-After (e.g. 45s) MUST still fail fast with ErrRateLimited without sleeping 45s.
	mu.Lock()
	longRetry = true
	mu.Unlock()
	start := time.Now()
	_, _, err = r.Get(ctx, "f-long")
	if !errors.Is(err, syncengine.ErrRateLimited) || time.Since(start) > 2*time.Second {
		t.Fatalf("expected fast ErrRateLimited on Retry-After: 45, got err=%v elapsed=%v", err, time.Since(start))
	}
}
