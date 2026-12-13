package httpapi

import (
	"fmt"
	"io"
	"net/http"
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

func (s *Server) handleExportBackup(w http.ResponseWriter, r *http.Request) {
	opts := backup.Options{
		IncludeWorkspace:        parseQueryBool(r, "workspace", true),
		IncludeQuickNotes:       parseQueryBool(r, "quickNotes", true),
		IncludeInterviewLibrary: parseQueryBool(r, "interview", true),
		IncludePreferences:      parseQueryBool(r, "preferences", true),
		ExcludeSensitive:        parseQueryBool(r, "excludeSensitive", false),
	}
	data, _, err := backup.Export(s.store, opts, AppVersion)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	loc := clientLocation(r)
	day := time.Now().In(loc).Format("2006-01-02")
	suffix := ""
	if opts.ExcludeSensitive {
		suffix = "-sanitized"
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
	data, stats, err := obsidian.ExportZIP(s.store)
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
	if strings.TrimSpace(s.store.ObsidianDir) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{
			"error": "未挂载 Obsidian 同步目录（请设置 WAY2OFFER_OBSIDIAN_DIR 或使用「导出 Obsidian ZIP」）",
		})
		return
	}
	stats, err := obsidian.SyncToDir(s.store, s.store.ObsidianDir)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, stats)
}
