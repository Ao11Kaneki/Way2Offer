package httpapi

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/backup"
	"way2offer-web/internal/obsidian"
)

const maxBackupUploadBytes = 128 << 20 // 128 MiB upload limit for .w2obackup

func parseQueryBool(r *http.Request, key string, def bool) bool {
	raw := strings.TrimSpace(r.URL.Query().Get(key))
	if raw == "" {
		return def
	}
	b, err := strconv.ParseBool(raw)
	if err != nil {
		return def
	}
	return b
}

func parsePartsParam(raw string) []string {
	var parts []string
	seen := map[string]bool{}
	for _, seg := range strings.Split(raw, ",") {
		p := strings.TrimSpace(seg)
		if p != "" && backup.IsValidPart(p) && !seen[p] {
			seen[p] = true
			parts = append(parts, p)
		}
	}
	return parts
}

func (s *Server) handleBackupContent(w http.ResponseWriter, r *http.Request) {
	counts := backup.ComputeStoreCounts(s.store)
	linkageStats := backup.ComputeStoreLinkageStats(s.store)
	writeJSON(w, http.StatusOK, map[string]any{
		"counts":       counts,
		"linkageStats": linkageStats,
	})
}

func (s *Server) handleExportBackup(w http.ResponseWriter, r *http.Request) {
	opts := backup.Options{
		IncludeWorkspace:               parseQueryBool(r, "workspace", true),
		IncludeQuickNotes:              parseQueryBool(r, "quickNotes", true),
		IncludeInterviewLibrary:        parseQueryBool(r, "interview", true),
		IncludePreferences:             parseQueryBool(r, "preferences", true),
		ExcludeSensitive:               parseQueryBool(r, "excludeSensitive", false),
		ShareMode:                      parseQueryBool(r, "shareMode", false),
		IncludeUnexportedPracticeLinks: parseQueryBool(r, "includeUnexportedPracticeLinks", false),
	}
	if rawParts := strings.TrimSpace(r.URL.Query().Get("parts")); rawParts != "" {
		parsed := parsePartsParam(rawParts)
		if len(parsed) == 0 {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未选择有效的导出模块"})
			return
		}
		opts.Parts = parsed
	}
	data, _, err := backup.Export(s.store, opts, AppVersion)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	loc := clientLocation(r)
	day := time.Now().In(loc).Format("2006-01-02")
	suffix := ""
	if len(backup.ResolveOptionsParts(opts)) < len(backup.AllParts) {
		suffix += "-partial"
	}
	if opts.ShareMode {
		suffix += "-share"
	} else if opts.ExcludeSensitive {
		suffix += "-sanitized"
	}
	filename := fmt.Sprintf("Way2Offer-backup-%s%s.%s", day, suffix, backup.FileExtension)
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, filename))
	w.Header().Set("Content-Length", strconv.Itoa(len(data)))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

func readUploadedArchive(w http.ResponseWriter, r *http.Request) ([]byte, error) {
	r.Body = http.MaxBytesReader(w, r.Body, maxBackupUploadBytes)
	ct := r.Header.Get("Content-Type")
	if strings.HasPrefix(ct, "multipart/form-data") {
		if err := r.ParseMultipartForm(32 << 20); err != nil {
			return nil, fmt.Errorf("解析上传表单失败: %w", err)
		}
		file, _, err := r.FormFile("file")
		if err != nil {
			return nil, fmt.Errorf("请先选择 .w2obackup 备份文件")
		}
		defer file.Close()
		return io.ReadAll(file)
	}
	return io.ReadAll(r.Body)
}

func (s *Server) handleInspectBackup(w http.ResponseWriter, r *http.Request) {
	data, err := readUploadedArchive(w, r)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	insp, err := backup.Inspect(data)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, insp)
}

func formBool(r *http.Request, key string, def bool) bool {
	v := strings.TrimSpace(r.FormValue(key))
	if v == "" {
		return def
	}
	b, err := strconv.ParseBool(v)
	if err != nil {
		return def
	}
	return b
}

func (s *Server) handleImportBackup(w http.ResponseWriter, r *http.Request) {
	data, err := readUploadedArchive(w, r)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	opts := backup.Options{
		IncludeWorkspace:        formBool(r, "workspace", true),
		IncludeQuickNotes:       formBool(r, "quickNotes", true),
		IncludeInterviewLibrary: formBool(r, "interview", true),
		IncludePreferences:      formBool(r, "preferences", true),
	}
	if rawParts := strings.TrimSpace(r.FormValue("parts")); rawParts != "" {
		parsed := parsePartsParam(rawParts)
		if len(parsed) == 0 {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未选择有效的恢复模块"})
			return
		}
		opts.Parts = parsed
	}
	res, err := backup.Import(s.store, data, opts, AppVersion)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleListBackupSnapshots(w http.ResponseWriter, r *http.Request) {
	list, err := backup.ListSnapshots(s.store)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"snapshots": list})
}

func (s *Server) handleExportObsidianZIP(w http.ResponseWriter, r *http.Request) {
	sel, ok := vaultSelection(w, r)
	if !ok {
		return
	}
	data, stats, err := obsidian.ExportSelectedZIP(s.store, sel)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	loc := clientLocation(r)
	day := time.Now().In(loc).Format("2006-01-02")
	filename := fmt.Sprintf("Way2Offer-Obsidian-%s.zip", day)
	w.Header().Set("Content-Type", "application/zip")
	w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, filename))
	w.Header().Set("X-Way2Offer-File-Count", strconv.Itoa(stats.TotalFiles))
	w.Header().Set("Content-Length", strconv.Itoa(len(data)))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

func (s *Server) handleSyncObsidian(w http.ResponseWriter, r *http.Request) {
	dir := strings.TrimSpace(s.store.EffectiveObsidianDir())
	if dir == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{
			"error": "请先设置 Obsidian 同步目录，或使用「导出 Obsidian ZIP」",
		})
		return
	}
	sel, ok := vaultSelection(w, r)
	if !ok {
		return
	}
	s.vaultMu.Lock()
	defer s.vaultMu.Unlock()
	stats, err := obsidian.SyncSelected(s.store, dir, sel)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, stats)
}

func (s *Server) scheduleObsidianAutoSync() {
	if strings.TrimSpace(s.store.EffectiveObsidianDir()) == "" {
		return
	}
	go func() {
		s.vaultMu.Lock()
		defer s.vaultMu.Unlock()
		dir := strings.TrimSpace(s.store.EffectiveObsidianDir())
		if dir == "" {
			return
		}
		_, _ = obsidian.SyncSelected(s.store, dir, obsidian.Selection{obsidian.ListsDir: true})
	}()
}

func (s *Server) validateAndNormalizeObsidianDir(raw string) (string, error) {
	dir := strings.TrimSpace(raw)
	if dir == "" {
		return "", nil
	}
	if dir == "~" || strings.HasPrefix(dir, "~/") {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("无法解析主目录 ~: %w", err)
		}
		if dir == "~" {
			dir = home
		} else {
			dir = filepath.Join(home, strings.TrimPrefix(dir, "~/"))
		}
	}
	absDir, err := filepath.Abs(dir)
	if err != nil {
		return "", fmt.Errorf("目录路径无效: %w", err)
	}
	absData, err := filepath.Abs(s.store.DataDir)
	if err == nil {
		if absDir == absData ||
			strings.HasPrefix(absDir, absData+string(filepath.Separator)) ||
			strings.HasPrefix(absData, absDir+string(filepath.Separator)) {
			return "", fmt.Errorf("同步目录不能与数据卷目录重叠")
		}
	}
	info, err := os.Stat(absDir)
	if err != nil || !info.IsDir() {
		return "", fmt.Errorf("目录不存在或不是有效文件夹，请检查路径后重试")
	}
	return absDir, nil
}

func (s *Server) handleSetObsidianDirectory(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Directory string `json:"directory"`
	}
	if !decodeBody(w, r, &body) {
		return
	}
	resolved, err := s.validateAndNormalizeObsidianDir(body.Directory)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if err := s.store.SetObsidianDir(resolved); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	effective := s.store.EffectiveObsidianDir()
	writeJSON(w, http.StatusOK, map[string]any{
		"directory":          effective,
		"obsidianConfigured": effective != "",
	})
}

func isLoopbackRequest(r *http.Request) bool {
	if strings.TrimSpace(r.Header.Get("X-Forwarded-For")) != "" {
		return false
	}
	host := r.RemoteAddr
	if h, _, err := net.SplitHostPort(host); err == nil {
		host = h
	}
	ip := net.ParseIP(strings.Trim(host, "[]"))
	return ip != nil && ip.IsLoopback()
}

func canPickNativeDirectory(r *http.Request) bool {
	if !isLoopbackRequest(r) {
		return false
	}
	if _, err := os.Stat("/.dockerenv"); err == nil {
		return false
	}
	switch runtime.GOOS {
	case "darwin":
		_, err := exec.LookPath("osascript")
		return err == nil
	case "windows":
		_, err := exec.LookPath("powershell")
		return err == nil
	default:
		if os.Getenv("DISPLAY") == "" && os.Getenv("WAYLAND_DISPLAY") == "" {
			return false
		}
		if _, err := exec.LookPath("zenity"); err == nil {
			return true
		}
		_, err := exec.LookPath("kdialog")
		return err == nil
	}
}

func pickNativeDirectory(ctx context.Context) (string, bool, error) {
	var cmd *exec.Cmd
	switch runtime.GOOS {
	case "darwin":
		cmd = exec.CommandContext(ctx, "osascript", "-e", `POSIX path of (choose folder with prompt "选择 Obsidian 同步目录")`)
	case "windows":
		script := `Add-Type -AssemblyName System.Windows.Forms; $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = '选择 Obsidian 同步目录'; if ($d.ShowDialog() -eq 'OK') { Write-Output $d.SelectedPath }`
		cmd = exec.CommandContext(ctx, "powershell", "-NoProfile", "-STA", "-Command", script)
	default:
		if _, err := exec.LookPath("zenity"); err == nil {
			cmd = exec.CommandContext(ctx, "zenity", "--file-selection", "--directory", "--title=选择 Obsidian 同步目录")
		} else {
			cmd = exec.CommandContext(ctx, "kdialog", "--getexistingdirectory")
		}
	}
	out, err := cmd.CombinedOutput()
	if err != nil {
		msg := strings.ToLower(string(out))
		if strings.Contains(msg, "cancel") || strings.Contains(msg, "-128") {
			return "", true, nil
		}
		if runtime.GOOS != "darwin" && strings.TrimSpace(string(out)) == "" {
			return "", true, nil
		}
		return "", false, fmt.Errorf("打开目录选择器失败: %s", strings.TrimSpace(string(out)))
	}
	chosen := strings.TrimSpace(string(out))
	if chosen == "" {
		return "", true, nil
	}
	return chosen, false, nil
}

func (s *Server) handlePickObsidianDirectory(w http.ResponseWriter, r *http.Request) {
	if !canPickNativeDirectory(r) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "当前环境不支持本机弹窗选目录，请直接输入路径并保存"})
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Minute)
	defer cancel()
	chosen, canceled, err := pickNativeDirectory(ctx)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if canceled {
		writeJSON(w, http.StatusOK, map[string]any{"canceled": true, "directory": s.store.EffectiveObsidianDir()})
		return
	}
	resolved, err := s.validateAndNormalizeObsidianDir(chosen)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if err := s.store.SetObsidianDir(resolved); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"canceled":           false,
		"directory":          resolved,
		"obsidianConfigured": true,
	})
}

var vaultDirs = []string{
	obsidian.AllBankDir, obsidian.ProjectDocsDir, obsidian.ProjectsDir,
	obsidian.KnowledgeDir, obsidian.MemorizationDir, obsidian.ListsDir,
	obsidian.PersonalInterviewsDir, obsidian.ExperiencesDir, obsidian.ExperienceDocsDir,
}

func vaultSelection(w http.ResponseWriter, r *http.Request) (obsidian.Selection, bool) {
	q := r.URL.Query()
	if !q.Has("folders") {
		return nil, true
	}
	sel := obsidian.Selection{}
	for _, id := range strings.Split(q.Get("folders"), ",") {
		n, err := strconv.Atoi(id)
		if err != nil || n < 1 || n > len(vaultDirs) {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "请选择有效的同步内容"})
			return nil, false
		}
		sel[vaultDirs[n-1]] = true
	}
	return sel, true
}

func (s *Server) handleObsidianContent(w http.ResponseWriter, r *http.Request) {
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	projects, err := s.store.LoadProjectDocs()
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	experiences, err := s.store.LoadExperienceDocs()
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	lists, err := s.store.LoadMemorizations()
	if err != nil {
		writeJSON(w, 500, map[string]string{"error": err.Error()})
		return
	}
	sessions, _ := s.store.LoadSessions()
	freeSessions, _ := s.store.LoadFreeSessions()
	finishedReviews := len(lists)
	for _, sess := range sessions {
		if !strings.EqualFold(sess.Str("status"), "active") {
			finishedReviews++
		}
	}
	for _, fs := range freeSessions {
		if !fs.Active {
			finishedReviews++
		}
	}
	memo := map[string]bool{}
	for _, id := range bank.Strings("memorization_bank_ids") {
		memo[id] = true
	}
	counts := map[string]int{
		obsidian.ProjectDocsDir: len(projects.Documents), obsidian.ExperienceDocsDir: len(experiences.Documents),
		obsidian.ListsDir: finishedReviews, obsidian.PersonalInterviewsDir: len(bank.Records("personal_interviews")),
	}
	for _, q := range bank.Records("questions") {
		if strings.EqualFold(q.Str("status"), "deprecated") {
			continue
		}
		counts[obsidian.AllBankDir]++
		if memo[q.Str("id")] {
			counts[obsidian.MemorizationDir]++
		}
		switch q.Str("section") {
		case "项目":
			counts[obsidian.ProjectsDir]++
		case "八股":
			counts[obsidian.KnowledgeDir]++
		case "实习/正职":
			counts[obsidian.ExperiencesDir]++
		}
	}
	totals := make([]int, len(vaultDirs))
	for i, d := range vaultDirs {
		totals[i] = counts[d]
	}
	writeJSON(w, 200, map[string]any{
		"counts":           totals,
		"directory":        s.store.EffectiveObsidianDir(),
		"canPickDirectory": canPickNativeDirectory(r),
	})
}
