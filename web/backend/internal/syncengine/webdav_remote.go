package syncengine

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"path"
	"sort"
	"strings"
	"sync"
	"time"
)

type WebDAVConfig struct {
	BaseURL                string
	Username               string
	Password               string
	RemoteDir              string
	DisableConditionalPut  bool // fallback for servers lacking If-Match support
	HTTPClient             *http.Client
}

type WebDAVRemote struct {
	baseURL    *url.URL
	rootPath   string
	remoteDir  string
	username   string
	password   string
	disableCnd bool
	client     *http.Client

	dirMu       sync.Mutex
	createdDirs map[string]bool
	seededDirs  map[string]bool

	paceMu        sync.Mutex
	minInterval   time.Duration
	nextReqAt     time.Time
	cleanSince429 int
}

func NewWebDAVRemote(cfg WebDAVConfig) (*WebDAVRemote, error) {
	raw := strings.TrimSpace(cfg.BaseURL)
	if raw == "" {
		return nil, errors.New("WebDAV 服务器地址不能为空")
	}
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" {
		return nil, fmt.Errorf("无效的 WebDAV 地址：%s", raw)
	}
	hostOnly := u.Hostname()
	isLoopback := strings.EqualFold(hostOnly, "localhost") || hostOnly == "127.0.0.1" || hostOnly == "::1"
	if ip := net.ParseIP(hostOnly); ip != nil && ip.IsLoopback() {
		isLoopback = true
	}
	if u.Scheme != "https" && !(u.Scheme == "http" && isLoopback) {
		return nil, errors.New("WebDAV 必须使用 HTTPS（仅本机回环测试允许 HTTP）")
	}
	rootPath := strings.TrimRight(u.Path, "/")
	dir := strings.Trim(path.Clean("/"+strings.TrimSpace(cfg.RemoteDir)), "/")
	if dir != "" {
		u.Path = rootPath + "/" + dir
	} else {
		u.Path = rootPath
	}

	client := cfg.HTTPClient
	if client == nil {
		originScheme, originHost := u.Scheme, u.Host
		client = &http.Client{
			Timeout: 30 * time.Second,
			CheckRedirect: func(req *http.Request, via []*http.Request) error {
				if len(via) >= 3 || req.URL.Scheme != originScheme || req.URL.Host != originHost {
					return errors.New("refusing cross-origin or excessive WebDAV redirect")
				}
				return nil
			},
		}
	}
	return &WebDAVRemote{
		baseURL:     u,
		rootPath:    rootPath,
		remoteDir:   dir,
		username:    cfg.Username,
		password:    cfg.Password,
		disableCnd:  cfg.DisableConditionalPut,
		client:      client,
		createdDirs: map[string]bool{},
		seededDirs:  map[string]bool{},
	}, nil
}

func (w *WebDAVRemote) targetURLFrom(basePath, rel string) string {
	u := *w.baseURL
	clean := strings.TrimLeft(rel, "/")
	if clean == "" {
		u.Path = strings.TrimRight(basePath, "/") + "/"
	} else {
		u.Path = strings.TrimRight(basePath, "/") + "/" + clean
	}
	return u.String()
}

func (w *WebDAVRemote) targetURL(rel string) string {
	return w.targetURLFrom(w.baseURL.Path, rel)
}

func (w *WebDAVRemote) doReq(ctx context.Context, method, rel string, body []byte, headers map[string]string) (*http.Response, error) {
	return w.doReqURL(ctx, method, w.targetURL(rel), body, headers)
}

func (w *WebDAVRemote) waitPace(ctx context.Context) error {
	w.paceMu.Lock()
	interval := w.minInterval
	if interval <= 0 {
		w.paceMu.Unlock()
		return nil
	}
	now := time.Now()
	slot := now
	if w.nextReqAt.After(now) {
		slot = w.nextReqAt
	}
	w.nextReqAt = slot.Add(interval)
	w.paceMu.Unlock()

	wait := time.Until(slot)
	if wait <= 0 {
		return nil
	}
	t := time.NewTimer(wait)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return fmt.Errorf("%w: %v", ErrTemporary, ctx.Err())
	case <-t.C:
		return nil
	}
}

func (w *WebDAVRemote) recordBurst429(wait time.Duration) {
	w.paceMu.Lock()
	defer w.paceMu.Unlock()
	w.cleanSince429 = 0
	if w.minInterval < 600*time.Millisecond {
		w.minInterval = 600 * time.Millisecond
	} else if w.minInterval < 2*time.Second {
		w.minInterval = min(2*time.Second, w.minInterval+300*time.Millisecond)
	}
	until := time.Now().Add(wait)
	if until.After(w.nextReqAt) {
		w.nextReqAt = until
	}
}

func (w *WebDAVRemote) recordCleanResp() {
	w.paceMu.Lock()
	defer w.paceMu.Unlock()
	if w.minInterval <= 0 {
		return
	}
	w.cleanSince429++
	if w.cleanSince429 >= 20 {
		w.cleanSince429 = 0
		if w.minInterval > 400*time.Millisecond {
			w.minInterval -= 100 * time.Millisecond
		}
	}
}

func (w *WebDAVRemote) doReqURL(ctx context.Context, method, rawURL string, body []byte, headers map[string]string) (*http.Response, error) {
	const maxBurstRetries = 3
	for attempt := 0; attempt <= maxBurstRetries; attempt++ {
		if err := w.waitPace(ctx); err != nil {
			return nil, err
		}
		var r io.Reader
		if body != nil {
			r = bytes.NewReader(body)
		}
		req, err := http.NewRequestWithContext(ctx, method, rawURL, r)
		if err != nil {
			return nil, err
		}
		if w.username != "" || w.password != "" {
			req.SetBasicAuth(w.username, w.password)
		}
		for k, v := range headers {
			if v != "" {
				req.Header.Set(k, v)
			}
		}
		resp, err := w.client.Do(req)
		if err != nil {
			return nil, fmt.Errorf("%w: %v", ErrTemporary, err)
		}
		if resp.StatusCode != http.StatusTooManyRequests {
			if resp.StatusCode >= 200 && resp.StatusCode < 400 {
				w.recordCleanResp()
			}
			return resp, nil
		}
		ra := parseRetryAfter(resp.Header.Get("Retry-After"), time.Now())
		if ra > 3*time.Second || attempt == maxBurstRetries {
			return resp, nil
		}
		_, _ = io.Copy(io.Discard, resp.Body)
		_ = resp.Body.Close()
		wait := max(ra, time.Duration(attempt+1)*700*time.Millisecond)
		w.recordBurst429(wait)
		t := time.NewTimer(wait)
		select {
		case <-ctx.Done():
			t.Stop()
			return nil, fmt.Errorf("%w: %v", ErrTemporary, ctx.Err())
		case <-t.C:
		}
	}
	return nil, fmt.Errorf("%w: exhausted retries", ErrTemporary)
}

func mapDAVStatus(code int) error {
	return mapDAVStatusWithRetry(code, "")
}

func mapDAVStatusResp(resp *http.Response) error {
	if resp == nil {
		return nil
	}
	return mapDAVStatusWithRetry(resp.StatusCode, resp.Header.Get("Retry-After"))
}

func mapDAVStatusWithRetry(code int, retryAfterHeader string) error {
	switch {
	case code >= 200 && code < 300:
		return nil
	case code == http.StatusNotModified:
		return ErrNotModified
	case code == http.StatusUnauthorized || code == http.StatusForbidden:
		return ErrUnauthorized
	case code == http.StatusNotFound:
		return ErrNotFound
	case code == http.StatusPreconditionFailed:
		return ErrPreconditionFailed
	case code == http.StatusTooManyRequests:
		return &RateLimitError{RetryAfter: parseRetryAfter(retryAfterHeader, time.Now()), StatusCode: code}
	case code == http.StatusInsufficientStorage:
		return ErrQuotaExceeded
	default:
		if code == http.StatusServiceUnavailable && strings.TrimSpace(retryAfterHeader) != "" {
			return &RateLimitError{RetryAfter: parseRetryAfter(retryAfterHeader, time.Now()), StatusCode: code}
		}
		return fmt.Errorf("%w: HTTP %d", ErrTemporary, code)
	}
}

func (w *WebDAVRemote) collectionExists(ctx context.Context, dirURL string) bool {
	reqBody := []byte(`<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>`)
	resp, err := w.doReqURL(ctx, "PROPFIND", dirURL, reqBody, map[string]string{
		"Depth":        "0",
		"Content-Type": "application/xml; charset=utf-8",
	})
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
	if err != nil {
		return false
	}
	if resp.StatusCode != http.StatusMultiStatus && (resp.StatusCode < 200 || resp.StatusCode >= 300) {
		return false
	}
	return propfindHasCollection(body)
}

func (w *WebDAVRemote) ensureParentDirs(ctx context.Context, rel string) error {
	relDir := path.Dir(strings.TrimLeft(rel, "/"))
	if relDir == "." || relDir == "/" {
		relDir = ""
	}
	fullDir := w.remoteDir
	if relDir != "" {
		if fullDir == "" {
			fullDir = relDir
		} else {
			fullDir = fullDir + "/" + relDir
		}
	}
	if fullDir == "" {
		return nil
	}
	parts := strings.Split(fullDir, "/")
	cur := ""
	for i, part := range parts {
		if part == "" {
			continue
		}
		if cur == "" {
			cur = part
		} else {
			cur = cur + "/" + part
		}
		w.dirMu.Lock()
		seen := w.createdDirs[cur]
		w.dirMu.Unlock()
		if !seen {
			dirURL := w.targetURLFrom(w.rootPath, cur+"/")
			resp, err := w.doReqURL(ctx, "MKCOL", dirURL, nil, nil)
			if err != nil {
				return err
			}
			_, _ = io.Copy(io.Discard, resp.Body)
			_ = resp.Body.Close()
			// 201 Created, 405 Method Not Allowed (already exists), 200/204/301 ok.
			// Some non-standard servers return 409 for an existing collection; confirm with PROPFIND Depth: 0.
			if resp.StatusCode == http.StatusCreated ||
				resp.StatusCode == http.StatusMethodNotAllowed ||
				resp.StatusCode == http.StatusOK ||
				resp.StatusCode == http.StatusNoContent ||
				resp.StatusCode == http.StatusMovedPermanently ||
				(resp.StatusCode == http.StatusConflict && w.collectionExists(ctx, dirURL)) {
				w.dirMu.Lock()
				w.createdDirs[cur] = true
				w.dirMu.Unlock()
			} else if err := mapDAVStatusResp(resp); err != nil {
				return err
			}
		}
		// Seed existing 2-hex object shard subdirs once via 1 PROPFIND Depth: 1 to avoid 256+ MKCOLs after restart.
		if part == "objects" && i < len(parts)-1 {
			if err := w.seedSubdirs(ctx, cur); err != nil {
				return err
			}
		}
	}
	return nil
}

func (w *WebDAVRemote) seedSubdirs(ctx context.Context, fullDir string) error {
	w.dirMu.Lock()
	if w.seededDirs[fullDir] {
		w.dirMu.Unlock()
		return nil
	}
	w.dirMu.Unlock()

	reqBody := []byte(`<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>`)
	resp, err := w.doReqURL(ctx, "PROPFIND", w.targetURLFrom(w.rootPath, fullDir+"/"), reqBody, map[string]string{
		"Depth":        "1",
		"Content-Type": "application/xml; charset=utf-8",
	})
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	body, rerr := io.ReadAll(io.LimitReader(resp.Body, 4*1024*1024))
	if rerr != nil {
		return nil
	}
	if resp.StatusCode == http.StatusTooManyRequests {
		return mapDAVStatusResp(resp)
	}
	if resp.StatusCode != http.StatusMultiStatus && (resp.StatusCode < 200 || resp.StatusCode >= 300) {
		return nil
	}
	cols, perr := parsePropfindCollections(body, w.rootPath)
	if perr != nil {
		return nil
	}
	w.dirMu.Lock()
	w.seededDirs[fullDir] = true
	for _, c := range cols {
		w.createdDirs[c] = true
	}
	w.dirMu.Unlock()
	return nil
}

func (w *WebDAVRemote) List(ctx context.Context, prefix string) ([]RemoteEntry, error) {
	reqBody := []byte(`<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getcontentlength/><d:resourcetype/></d:prop></d:propfind>`)
	dirRel := strings.TrimSuffix(strings.TrimLeft(prefix, "/"), "/")
	if dirRel != "" {
		dirRel += "/"
	}
	resp, err := w.doReq(ctx, "PROPFIND", dirRel, reqBody, map[string]string{
		"Depth":        "1",
		"Content-Type": "application/xml; charset=utf-8",
	})
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 8*1024*1024))
	if err != nil {
		return nil, err
	}
	if resp.StatusCode == http.StatusNotFound {
		return []RemoteEntry{}, nil
	}
	if resp.StatusCode != http.StatusMultiStatus && (resp.StatusCode < 200 || resp.StatusCode >= 300) {
		return nil, mapDAVStatusResp(resp)
	}
	entries, err := parsePropfindResponse(body, w.baseURL.Path, prefix)
	if err != nil {
		return nil, err
	}
	sort.Slice(entries, func(i, j int) bool { return entries[i].Path < entries[j].Path })
	return entries, nil
}

func (w *WebDAVRemote) Get(ctx context.Context, rel string) ([]byte, string, error) {
	return w.GetIfChanged(ctx, rel, "")
}

func (w *WebDAVRemote) GetIfChanged(ctx context.Context, rel, ifNoneMatch string) ([]byte, string, error) {
	hdr := map[string]string{}
	if ifNoneMatch != "" {
		hdr["If-None-Match"] = ifNoneMatch
	}
	resp, err := w.doReq(ctx, http.MethodGet, rel, nil, hdr)
	if err != nil {
		return nil, "", err
	}
	defer resp.Body.Close()
	etag := strings.TrimSpace(resp.Header.Get("ETag"))
	if resp.StatusCode == http.StatusNotModified {
		return nil, etag, ErrNotModified
	}
	if err := mapDAVStatusResp(resp); err != nil {
		return nil, etag, err
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, MaxDecompressedBytes+1024*1024))
	return raw, etag, err
}

func (w *WebDAVRemote) PutImmutable(ctx context.Context, rel string, data []byte) (string, error) {
	if err := w.ensureParentDirs(ctx, rel); err != nil {
		return "", err
	}
	resp, err := w.doReq(ctx, http.MethodPut, rel, data, map[string]string{
		"If-None-Match": "*",
		"Content-Type":  "application/octet-stream",
	})
	if err != nil {
		return "", err
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode == http.StatusPreconditionFailed {
		// Verify whether existing bytes are identical (idempotent retry).
		if existing, etag, gerr := w.Get(ctx, rel); gerr == nil && bytes.Equal(existing, data) {
			return etag, nil
		}
		return "", ErrPreconditionFailed
	}
	if err := mapDAVStatusResp(resp); err != nil {
		return "", err
	}
	return strings.TrimSpace(resp.Header.Get("ETag")), nil
}

func (w *WebDAVRemote) PutConditional(ctx context.Context, rel string, data []byte, ifMatch string) (string, error) {
	if err := w.ensureParentDirs(ctx, rel); err != nil {
		return "", err
	}
	hdr := map[string]string{"Content-Type": "application/octet-stream"}
	if !w.disableCnd {
		if ifMatch == "" {
			hdr["If-None-Match"] = "*"
		} else {
			hdr["If-Match"] = ifMatch
		}
	}
	resp, err := w.doReq(ctx, http.MethodPut, rel, data, hdr)
	if err != nil {
		return "", err
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()
	if err := mapDAVStatusResp(resp); err != nil {
		return "", err
	}
	return strings.TrimSpace(resp.Header.Get("ETag")), nil
}

func (w *WebDAVRemote) Delete(ctx context.Context, rel string) error {
	resp, err := w.doReq(ctx, http.MethodDelete, rel, nil, nil)
	if err != nil {
		return err
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound || (resp.StatusCode >= 200 && resp.StatusCode < 300) {
		if cleanRel := strings.Trim(rel, "/"); cleanRel != "" {
			dirKey := cleanRel
			if w.remoteDir != "" {
				dirKey = w.remoteDir + "/" + cleanRel
			}
			w.dirMu.Lock()
			delete(w.createdDirs, dirKey)
			delete(w.seededDirs, dirKey)
			w.dirMu.Unlock()
		}
	}
	if resp.StatusCode == http.StatusNotFound {
		return nil
	}
	return mapDAVStatusResp(resp)
}

func (w *WebDAVRemote) Stat(ctx context.Context, rel string) (RemoteEntry, error) {
	resp, err := w.doReq(ctx, http.MethodHead, rel, nil, nil)
	if err != nil {
		return RemoteEntry{}, err
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	_ = resp.Body.Close()
	if err := mapDAVStatusResp(resp); err != nil {
		return RemoteEntry{}, err
	}
	return RemoteEntry{
		Path: strings.TrimLeft(rel, "/"),
		Size: resp.ContentLength,
		ETag: strings.TrimSpace(resp.Header.Get("ETag")),
	}, nil
}
