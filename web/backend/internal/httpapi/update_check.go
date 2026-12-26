package httpapi

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const (
	defaultGitHubReleaseURL    = "https://api.github.com/repos/Ao11Kaneki/Way2Offer/releases/latest"
	defaultGitHubWebReleaseURL = "https://github.com/Ao11Kaneki/Way2Offer/releases/latest"
	updateCheckTTL             = 6 * time.Hour
)

type AppUpdateInfo struct {
	CurrentVersion string `json:"currentVersion"`
	LatestVersion  string `json:"latestVersion"`
	HasUpdate      bool   `json:"hasUpdate"`
	ReleaseURL     string `json:"releaseUrl"`
	DMGDownloadURL string `json:"dmgDownloadUrl,omitempty"`
	ReleaseNotes   string `json:"releaseNotes,omitempty"`
	PublishedAt    string `json:"publishedAt,omitempty"`
	CheckedAt      string `json:"checkedAt"`
}

type githubReleaseAsset struct {
	Name               string `json:"name"`
	BrowserDownloadURL string `json:"browser_download_url"`
}

type githubReleasePayload struct {
	TagName     string               `json:"tag_name"`
	HTMLURL     string               `json:"html_url"`
	Body        string               `json:"body"`
	Draft       bool                 `json:"draft"`
	Prerelease  bool                 `json:"prerelease"`
	PublishedAt string               `json:"published_at"`
	Assets      []githubReleaseAsset `json:"assets"`
}

// CompareSemver compares two dotted numeric version strings (e.g. "v1.4.10" vs "1.4.2").
// Returns -1 if a < b, 0 if a == b, 1 if a > b.
func CompareSemver(a, b string) int {
	pa := parseVersionParts(a)
	pb := parseVersionParts(b)
	n := max(len(pa), len(pb))
	for i := 0; i < n; i++ {
		var va, vb int
		if i < len(pa) {
			va = pa[i]
		}
		if i < len(pb) {
			vb = pb[i]
		}
		if va < vb {
			return -1
		}
		if va > vb {
			return 1
		}
	}
	return 0
}

func normalizeVersionTag(raw string) string {
	s := strings.TrimSpace(raw)
	s = strings.TrimLeft(s, "vV")
	if idx := strings.IndexAny(s, "-+"); idx >= 0 {
		s = s[:idx]
	}
	return strings.TrimSpace(s)
}

func parseVersionParts(raw string) []int {
	clean := normalizeVersionTag(raw)
	if clean == "" {
		return nil
	}
	segs := strings.Split(clean, ".")
	out := make([]int, 0, len(segs))
	for _, seg := range segs {
		v, err := strconv.Atoi(strings.TrimSpace(seg))
		if err != nil {
			break
		}
		out = append(out, v)
	}
	return out
}

func (s *Server) handleUpdateCheck(w http.ResponseWriter, r *http.Request) {
	force := r.URL.Query().Get("force") == "1" || strings.EqualFold(r.URL.Query().Get("force"), "true")

	s.updateMu.Lock()
	cached := s.updateCached
	checkedAt := s.updateCheckedAt
	etag := s.updateETag
	endpoint := s.githubReleaseURL
	webEndpoint := s.githubWebReleaseURL
	s.updateMu.Unlock()

	if endpoint == "" {
		endpoint = defaultGitHubReleaseURL
	}
	if webEndpoint == "" {
		webEndpoint = defaultGitHubWebReleaseURL
	}
	if !force && cached != nil && time.Since(checkedAt) < updateCheckTTL {
		writeJSON(w, http.StatusOK, cached)
		return
	}

	ctx, cancel := context.WithTimeout(r.Context(), 8*time.Second)
	defer cancel()

	nowStr := time.Now().UTC().Format(time.RFC3339)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": err.Error()})
		return
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "Way2Offer-Web/"+AppVersion)
	if etag != "" {
		req.Header.Set("If-None-Match", etag)
	}

	shouldFallback := false
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		shouldFallback = true
	} else {
		defer resp.Body.Close()

		if resp.StatusCode == http.StatusNotModified && cached != nil {
			updated := *cached
			updated.CheckedAt = nowStr
			s.cacheUpdateInfo(&updated, "")
			writeJSON(w, http.StatusOK, &updated)
			return
		}
		if resp.StatusCode == http.StatusNotFound {
			info := upToDateUpdateInfo(nowStr)
			s.cacheUpdateInfo(info, "")
			writeJSON(w, http.StatusOK, info)
			return
		}
		if resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusTooManyRequests || resp.StatusCode >= 500 {
			shouldFallback = true
		} else if resp.StatusCode != http.StatusOK {
			if !force && cached != nil {
				writeJSON(w, http.StatusOK, cached)
				return
			}
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": fmt.Sprintf("GitHub 返回 HTTP %d", resp.StatusCode)})
			return
		} else {
			bodyBytes, readErr := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
			if readErr != nil {
				writeJSON(w, http.StatusBadGateway, map[string]string{"error": "读取版本信息失败"})
				return
			}
			var payload githubReleasePayload
			if unmarshalErr := json.Unmarshal(bodyBytes, &payload); unmarshalErr != nil {
				writeJSON(w, http.StatusBadGateway, map[string]string{"error": "解析版本信息失败"})
				return
			}
			if payload.Draft || payload.Prerelease || normalizeVersionTag(payload.TagName) == "" {
				info := upToDateUpdateInfo(nowStr)
				s.cacheUpdateInfo(info, "")
				writeJSON(w, http.StatusOK, info)
				return
			}

			latest := normalizeVersionTag(payload.TagName)
			var dmgURL string
			for _, asset := range payload.Assets {
				if strings.HasSuffix(strings.ToLower(asset.Name), ".dmg") && asset.BrowserDownloadURL != "" {
					dmgURL = asset.BrowserDownloadURL
					break
				}
			}
			releaseURL := strings.TrimSpace(payload.HTMLURL)
			if releaseURL == "" {
				releaseURL = defaultGitHubWebReleaseURL
			}
			info := &AppUpdateInfo{
				CurrentVersion: AppVersion,
				LatestVersion:  latest,
				HasUpdate:      CompareSemver(AppVersion, latest) < 0,
				ReleaseURL:     releaseURL,
				DMGDownloadURL: dmgURL,
				ReleaseNotes:   strings.TrimSpace(payload.Body),
				PublishedAt:    payload.PublishedAt,
				CheckedAt:      nowStr,
			}
			s.cacheUpdateInfo(info, strings.TrimSpace(resp.Header.Get("ETag")))
			writeJSON(w, http.StatusOK, info)
			return
		}
	}

	if shouldFallback {
		info, statusCode, fbErr := fetchGitHubWebRelease(ctx, webEndpoint, cached, nowStr)
		if fbErr == nil {
			clearETag := cached == nil || cached.LatestVersion != info.LatestVersion
			s.cacheUpdateInfoWithReset(info, clearETag)
			writeJSON(w, http.StatusOK, info)
			return
		}
		if !force && cached != nil {
			writeJSON(w, http.StatusOK, cached)
			return
		}
		if statusCode > 0 {
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": fmt.Sprintf("GitHub 返回 HTTP %d", statusCode)})
			return
		}
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "无法连接 GitHub 检查更新"})
	}
}

func (s *Server) cacheUpdateInfo(info *AppUpdateInfo, nextETag string) {
	s.updateMu.Lock()
	s.updateCached = info
	s.updateCheckedAt = time.Now()
	if nextETag != "" {
		s.updateETag = nextETag
	}
	s.updateMu.Unlock()
}

func (s *Server) cacheUpdateInfoWithReset(info *AppUpdateInfo, clearETag bool) {
	s.updateMu.Lock()
	s.updateCached = info
	s.updateCheckedAt = time.Now()
	if clearETag {
		s.updateETag = ""
	}
	s.updateMu.Unlock()
}

func upToDateUpdateInfo(nowStr string) *AppUpdateInfo {
	return &AppUpdateInfo{
		CurrentVersion: AppVersion,
		LatestVersion:  AppVersion,
		HasUpdate:      false,
		ReleaseURL:     "https://github.com/Ao11Kaneki/Way2Offer/releases",
		CheckedAt:      nowStr,
	}
}

func fetchGitHubWebRelease(ctx context.Context, webEndpoint string, cached *AppUpdateInfo, nowStr string) (*AppUpdateInfo, int, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, webEndpoint, nil)
	if err != nil {
		return nil, 0, err
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "Way2Offer-Web/"+AppVersion)

	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotFound {
		return upToDateUpdateInfo(nowStr), http.StatusNotFound, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 400 {
		return nil, resp.StatusCode, fmt.Errorf("unexpected status %d", resp.StatusCode)
	}

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
	if err != nil {
		return nil, 0, err
	}

	rawTag, releaseURL := extractWebReleaseTag(bodyBytes, resp)
	if rawTag == "" {
		if pointsToEmptyReleasesList(resp) {
			return upToDateUpdateInfo(nowStr), resp.StatusCode, nil
		}
		return nil, 0, fmt.Errorf("missing release tag")
	}

	latest := normalizeVersionTag(rawTag)
	if latest == "" {
		return upToDateUpdateInfo(nowStr), resp.StatusCode, nil
	}
	info := &AppUpdateInfo{
		CurrentVersion: AppVersion,
		LatestVersion:  latest,
		HasUpdate:      CompareSemver(AppVersion, latest) < 0,
		ReleaseURL:     releaseURL,
		CheckedAt:      nowStr,
	}
	if cached != nil && cached.LatestVersion == latest {
		info.DMGDownloadURL = cached.DMGDownloadURL
		info.ReleaseNotes = cached.ReleaseNotes
		info.PublishedAt = cached.PublishedAt
	}
	return info, resp.StatusCode, nil
}

func extractWebReleaseTag(body []byte, resp *http.Response) (string, string) {
	var rawTag string
	var payload struct {
		TagName string `json:"tag_name"`
	}
	if json.Unmarshal(body, &payload) == nil {
		rawTag = strings.TrimSpace(payload.TagName)
	}

	var candidates []string
	if loc := strings.TrimSpace(resp.Header.Get("Location")); loc != "" {
		candidates = append(candidates, loc)
	}
	if resp.Request != nil && resp.Request.URL != nil {
		candidates = append(candidates, resp.Request.URL.String())
	}

	var tagURL string
	for _, u := range candidates {
		const marker = "/releases/tag/"
		if idx := strings.Index(u, marker); idx >= 0 {
			tail := u[idx+len(marker):]
			if cut := strings.IndexAny(tail, "/?#"); cut >= 0 {
				tail = tail[:cut]
			}
			if rawTag == "" && tail != "" {
				if unescaped, err := url.PathUnescape(tail); err == nil {
					rawTag = unescaped
				} else {
					rawTag = tail
				}
			}
			base := u
			if cut := strings.IndexAny(base, "?#"); cut >= 0 {
				base = base[:cut]
			}
			tagURL = base
			break
		}
	}

	if rawTag == "" {
		return "", ""
	}
	if tagURL == "" {
		tagURL = "https://github.com/Ao11Kaneki/Way2Offer/releases/tag/" + rawTag
	}
	return rawTag, tagURL
}

func pointsToEmptyReleasesList(resp *http.Response) bool {
	check := func(s string) bool {
		return strings.HasSuffix(s, "/releases") || strings.HasSuffix(s, "/releases/")
	}
	if check(strings.TrimSpace(resp.Header.Get("Location"))) {
		return true
	}
	if resp.Request != nil && resp.Request.URL != nil && check(resp.Request.URL.Path) {
		return true
	}
	return false
}
