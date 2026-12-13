package backup

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

type SnapshotInfo struct {
	Filename string `json:"filename"`
	Size     int64  `json:"size"`
	ModTime  string `json:"modTime"`
}

// Inspect validates ZIP safety limits, manifest schema, and SHA-256 checksums without mutating disk.
func Inspect(zipBytes []byte) (Inspection, error) {
	files, manifest, err := readAndValidateArchive(zipBytes)
	if err != nil {
		return Inspection{}, err
	}
	_, hasWS := files["workspace/workspace.json"]
	_, hasNotes := files["workspace/quick-notes.json"]
	_, hasBank := files["interview/data/bank.json"]
	_, hasPrefs := files["preferences.json"]
	return Inspection{
		Manifest:                 manifest,
		ContainsWorkspace:        hasWS,
		ContainsQuickNotes:       hasNotes,
		ContainsInterviewLibrary: hasBank,
		ContainsPreferences:      hasPrefs,
		FileCount:                len(files),
	}, nil
}

// Import validates a .w2obackup ZIP, saves an automatic rollback snapshot, and atomically restores selected scopes.
func Import(store *storage.Store, zipBytes []byte, opts Options, appVersion string) (ImportResult, error) {
	files, _, err := readAndValidateArchive(zipBytes)
	if err != nil {
		return ImportResult{}, err
	}

	// Pre-validate all selected JSON payloads before modifying any live state.
	var wsRaw []byte
	if opts.IncludeWorkspace {
		if raw, ok := files["workspace/workspace.json"]; ok {
			var ws quota.WorkspaceData
			if err := json.Unmarshal(raw, &ws); err != nil {
				return ImportResult{}, fmt.Errorf("workspace.json 格式无效: %w", err)
			}
			wsRaw = raw
		}
	}
	var notesRaw []byte
	if opts.IncludeQuickNotes {
		if raw, ok := files["workspace/quick-notes.json"]; ok {
			var doc any
			if err := json.Unmarshal(raw, &doc); err != nil {
				return ImportResult{}, fmt.Errorf("quick-notes.json 格式无效: %w", err)
			}
			notesRaw = raw
		}
	}
	var missingPaths []string
	willImportInterview := false
	if opts.IncludeInterviewLibrary {
		if raw, ok := files["interview/data/bank.json"]; ok {
			var bank library.Record
			if err := json.Unmarshal(raw, &bank); err != nil {
				return ImportResult{}, fmt.Errorf("bank.json 格式无效: %w", err)
			}
			willImportInterview = true
			for _, p := range bank.Records("projects") {
				if sr := strings.TrimSpace(p.Str("source_root")); sr != "" {
					if _, err := os.Stat(sr); err != nil {
						missingPaths = append(missingPaths, p.Str("name")+": "+sr)
					}
				}
			}
			for _, e := range bank.Records("experiences") {
				if wr := strings.TrimSpace(e.Str("workspace_root")); wr != "" {
					if _, err := os.Stat(wr); err != nil {
						missingPaths = append(missingPaths, e.Str("name")+": "+wr)
					}
				}
			}
		}
	}
	var decodedPrefs *BackupPreferences
	if opts.IncludePreferences {
		if raw, ok := files["preferences.json"]; ok {
			var bp BackupPreferences
			if err := json.Unmarshal(raw, &bp); err != nil {
				return ImportResult{}, fmt.Errorf("preferences.json 格式无效: %w", err)
			}
			decodedPrefs = &bp
		}
	}
	if wsRaw == nil && notesRaw == nil && !willImportInterview && decodedPrefs == nil {
		return ImportResult{}, errors.New("未选择或备份包中不包含可恢复的内容")
	}

	// Automatic pre-import rollback snapshot under /data/backups/
	stamp := time.Now().Format("2006-01-02T15-04-05")
	rollbackName := fmt.Sprintf("full-before-import-%s.%s", stamp, FileExtension)
	rollbackPath := filepath.Join(store.BackupsDir(), rollbackName)
	savedRollback := ""
	if _, err := ExportToFile(store, rollbackPath, FullOptions(), appVersion); err == nil {
		savedRollback = rollbackName
	}

	restoredScopes := make([]string, 0, 4)
	requiresReentry := false

	err = store.WithWriteLock(func() error {
		if wsRaw != nil {
			if err := storage.WriteFileAtomic(store.WorkspacePath(), wsRaw, 0o644); err != nil {
				return err
			}
			restoredScopes = append(restoredScopes, "workspace")
		}
		if notesRaw != nil {
			if err := storage.WriteFileAtomic(store.QuickNotesPath(), notesRaw, 0o644); err != nil {
				return err
			}
			restoredScopes = append(restoredScopes, "quick_notes")
		}
		if willImportInterview {
			if err := applyInterviewFiles(store.LibraryDir(), files); err != nil {
				return err
			}
			restoredScopes = append(restoredScopes, "interview")
		}
		if decodedPrefs != nil {
			if err := applyPreferences(store, *decodedPrefs); err != nil {
				return err
			}
			restoredScopes = append(restoredScopes, "preferences")
			requiresReentry = len(decodedPrefs.AIProfiles) > 0
		}
		return store.EnsureLayout()
	})
	if err != nil {
		return ImportResult{}, err
	}
	if missingPaths == nil {
		missingPaths = []string{}
	}
	return ImportResult{
		RestoredScopes:        restoredScopes,
		MissingLocalPaths:     missingPaths,
		RequiresAPIKeyReentry: requiresReentry,
		RollbackBackupFile:    savedRollback,
	}, nil
}

func readAndValidateArchive(zipBytes []byte) (map[string][]byte, Manifest, error) {
	zr, err := zip.NewReader(bytes.NewReader(zipBytes), int64(len(zipBytes)))
	if err != nil {
		return nil, Manifest{}, fmt.Errorf("备份包不是有效的 ZIP 归档: %w", err)
	}
	if len(zr.File) == 0 {
		return nil, Manifest{}, errors.New("备份包为空")
	}
	if len(zr.File) > MaxEntryCount {
		return nil, Manifest{}, fmt.Errorf("备份包文件数量超过安全上限（%d）", MaxEntryCount)
	}

	files := make(map[string][]byte, len(zr.File))
	var totalBytes uint64

	for _, f := range zr.File {
		name := strings.ReplaceAll(f.Name, "\\", "/")
		if name == "" || strings.HasPrefix(name, "/") || strings.ContainsRune(name, 0) {
			return nil, Manifest{}, fmt.Errorf("备份包包含不安全路径，已拒绝导入：%s", f.Name)
		}
		for _, seg := range strings.Split(name, "/") {
			if seg == ".." {
				return nil, Manifest{}, fmt.Errorf("备份包包含路径穿越片段，已拒绝导入：%s", f.Name)
			}
		}
		if f.Mode()&os.ModeSymlink != 0 {
			return nil, Manifest{}, fmt.Errorf("备份包包含符号链接，已拒绝导入：%s", f.Name)
		}
		if f.FileInfo().IsDir() || strings.HasSuffix(name, "/") {
			continue
		}
		if f.UncompressedSize64 > MaxUncompressedBytes || totalBytes+f.UncompressedSize64 > MaxUncompressedBytes {
			return nil, Manifest{}, errors.New("备份包解压体积超过安全上限（512 MB），已中止导入")
		}
		rc, err := f.Open()
		if err != nil {
			return nil, Manifest{}, fmt.Errorf("读取归档条目 %s 失败: %w", name, err)
		}
		remaining := int64(MaxUncompressedBytes - totalBytes)
		data, err := io.ReadAll(io.LimitReader(rc, remaining+1))
		_ = rc.Close()
		if err != nil {
			return nil, Manifest{}, fmt.Errorf("解压条目 %s 失败: %w", name, err)
		}
		if int64(len(data)) > remaining {
			return nil, Manifest{}, errors.New("备份包解压体积超过安全上限（512 MB），已中止导入")
		}
		totalBytes += uint64(len(data))
		files[name] = data
	}

	manifestRaw, ok := files["manifest.json"]
	if !ok {
		return nil, Manifest{}, errors.New("备份包缺少 manifest.json，不是有效的 Way2Offer 统一备份")
	}
	var manifest Manifest
	if err := json.Unmarshal(manifestRaw, &manifest); err != nil {
		return nil, Manifest{}, fmt.Errorf("manifest.json 解析失败: %w", err)
	}
	if manifest.SchemaVersion != 1 {
		return nil, Manifest{}, fmt.Errorf("不支持的备份格式版本（v%d），请升级 Way2Offer 后再试", manifest.SchemaVersion)
	}
	for rel, expected := range manifest.Checksums {
		actualData, exists := files[rel]
		if !exists {
			return nil, Manifest{}, fmt.Errorf("备份文件缺失（校验失败）：%s", rel)
		}
		sum := sha256.Sum256(actualData)
		if hex.EncodeToString(sum[:]) != expected {
			return nil, Manifest{}, fmt.Errorf("备份文件校验失败（已损坏或被篡改）：%s", rel)
		}
	}
	return files, manifest, nil
}

func applyInterviewFiles(libRoot string, files map[string][]byte) error {
	// Replace user files (preserving data/bank.json and data/coach-config.json defaults if absent in partial backup)
	for _, rel := range interviewUserFiles {
		dst, err := storage.SafeJoin(libRoot, rel)
		if err != nil {
			return err
		}
		if data, ok := files["interview/"+rel]; ok {
			if err := storage.WriteFileAtomic(dst, data, 0o644); err != nil {
				return err
			}
		} else if rel != "data/bank.json" && rel != "data/coach-config.json" {
			_ = os.Remove(dst)
		}
	}

	// Clean & restore managed directories
	for _, dirRel := range interviewUserDirs {
		dstDir, err := storage.SafeJoin(libRoot, dirRel)
		if err != nil {
			return err
		}
		if err := os.RemoveAll(dstDir); err != nil {
			return err
		}
		if err := os.MkdirAll(dstDir, 0o755); err != nil {
			return err
		}
	}

	const prefix = "interview/"
	for rel, data := range files {
		if !strings.HasPrefix(rel, prefix) {
			continue
		}
		sub := strings.TrimPrefix(rel, prefix)
		allowed := false
		for _, dirRel := range interviewUserDirs {
			if strings.HasPrefix(sub, dirRel+"/") {
				allowed = true
				break
			}
		}
		if !allowed {
			continue
		}
		dst, err := storage.SafeJoin(libRoot, sub)
		if err != nil {
			return err
		}
		if err := storage.WriteFileAtomic(dst, data, 0o644); err != nil {
			return err
		}
	}
	return nil
}

func applyPreferences(store *storage.Store, bp BackupPreferences) error {
	cur := storage.Preferences{Language: "zh", Appearance: "system"}
	if raw, err := os.ReadFile(store.PreferencesPath()); err == nil {
		_ = json.Unmarshal(raw, &cur)
	}
	if bp.Appearance == "light" || bp.Appearance == "dark" || bp.Appearance == "system" {
		cur.Appearance = bp.Appearance
	}
	if bp.Language == "zh" || bp.Language == "en" {
		cur.Language = bp.Language
	}
	if err := storage.WriteJSONAtomic(store.PreferencesPath(), cur); err != nil {
		return err
	}
	if len(bp.AIProfiles) > 0 {
		doc := ai.ProfilesDocument{
			ActiveID: bp.ActiveAIProfileID,
			Profiles: bp.AIProfiles,
		}
		if doc.ActiveID == "" {
			doc.ActiveID = doc.Profiles[0].ID
		}
		if err := storage.WriteJSONAtomic(store.AIProfilesPath(), doc); err != nil {
			return err
		}
	}
	return nil
}

// ListSnapshots lists automatic pre-import rollback backups stored in /data/backups/.
func ListSnapshots(store *storage.Store) ([]SnapshotInfo, error) {
	entries, err := os.ReadDir(store.BackupsDir())
	if errors.Is(err, os.ErrNotExist) {
		return []SnapshotInfo{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := make([]SnapshotInfo, 0, len(entries))
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), "."+FileExtension) {
			continue
		}
		info, err := e.Info()
		if err != nil {
			continue
		}
		out = append(out, SnapshotInfo{
			Filename: e.Name(),
			Size:     info.Size(),
			ModTime:  info.ModTime().UTC().Format(time.RFC3339),
		})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ModTime > out[j].ModTime })
	return out, nil
}
