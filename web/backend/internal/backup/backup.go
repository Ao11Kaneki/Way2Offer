package backup

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

const (
	FileExtension        = "w2obackup"
	MaxEntryCount        = 5000
	MaxUncompressedBytes = 512 * 1024 * 1024 // 512 MiB matching macOS UnifiedBackupArchive
)

var (
	interviewUserFiles = []string{
		"data/bank.json",
		"data/project-docs.json",
		"data/experience-docs.json",
		"data/resumes.json",
		"data/coach-config.json",
		"data/job_descriptions.json",
		"data/job_board.json",
	}
	interviewUserDirs = []string{
		"data/plans",
		"练习记录/sessions",
		"练习记录/memorization",
		"练习记录/free_sessions",
		"项目文档",
		"实习正职文档",
		"个人简历",
		"面经/原文",
		"面经/导入记录",
		"题目图片",
	}
)

// Options controls which scopes are included in an export or import.
type Options struct {
	IncludeWorkspace        bool `json:"includeWorkspace"`
	IncludeQuickNotes       bool `json:"includeQuickNotes"`
	IncludeInterviewLibrary bool `json:"includeInterviewLibrary"`
	IncludePreferences      bool `json:"includePreferences"`
	ExcludeSensitive        bool `json:"excludeSensitive"`
}

func FullOptions() Options {
	return Options{
		IncludeWorkspace:        true,
		IncludeQuickNotes:       true,
		IncludeInterviewLibrary: true,
		IncludePreferences:      true,
		ExcludeSensitive:        false,
	}
}

// Manifest mirrors macOS UnifiedBackupManifest (schemaVersion 1).
type Manifest struct {
	SchemaVersion   int               `json:"schemaVersion"`
	AppVersion      string            `json:"appVersion"`
	ExportedAt      string            `json:"exportedAt"`
	IncludedScopes  []string          `json:"includedScopes"`
	SanitizedExport bool              `json:"sanitizedExport"`
	Checksums       map[string]string `json:"checksums"`
}

// BackupPreferences mirrors macOS UnifiedBackupPreferences (never stores API keys).
type BackupPreferences struct {
	Appearance        string       `json:"appearance,omitempty"`
	Language          string       `json:"language,omitempty"`
	AIProfiles        []ai.Profile `json:"aiProfiles,omitempty"`
	ActiveAIProfileID string       `json:"activeAIProfileID,omitempty"`
}

type Inspection struct {
	Manifest                 Manifest `json:"manifest"`
	ContainsWorkspace        bool     `json:"containsWorkspace"`
	ContainsQuickNotes       bool     `json:"containsQuickNotes"`
	ContainsInterviewLibrary bool     `json:"containsInterviewLibrary"`
	ContainsPreferences      bool     `json:"containsPreferences"`
	FileCount                int      `json:"fileCount"`
}

type ImportResult struct {
	RestoredScopes        []string `json:"restoredScopes"`
	MissingLocalPaths     []string `json:"missingLocalPaths"`
	RequiresAPIKeyReentry bool     `json:"requiresAPIKeyReentry"`
	RollbackBackupFile    string   `json:"rollbackBackupFile,omitempty"`
}

// Export builds a macOS-compatible .w2obackup ZIP archive in memory.
func Export(store *storage.Store, opts Options, appVersion string) ([]byte, Manifest, error) {
	if !opts.IncludeWorkspace && !opts.IncludeQuickNotes && !opts.IncludeInterviewLibrary && !opts.IncludePreferences {
		return nil, Manifest{}, errors.New("请至少选择一个导出范围")
	}
	files := map[string][]byte{}
	scopes := make([]string, 0, 4)

	err := store.WithReadLock(func() error {
		if opts.IncludeWorkspace {
			if raw, err := os.ReadFile(store.WorkspacePath()); err == nil && len(raw) > 0 {
				files["workspace/workspace.json"] = encodeWorkspaceForSwift(raw)
				scopes = append(scopes, "workspace")
			}
		}
		if opts.IncludeQuickNotes {
			if raw, err := os.ReadFile(store.QuickNotesPath()); err == nil && len(raw) > 0 {
				files["workspace/quick-notes.json"] = raw
				scopes = append(scopes, "quick_notes")
			}
		}
		if opts.IncludeInterviewLibrary {
			if err := collectInterviewFiles(store.LibraryDir(), opts.ExcludeSensitive, files); err != nil {
				return err
			}
			scopes = append(scopes, "interview")
		}
		if opts.IncludePreferences {
			prefs, err := collectPreferences(store)
			if err != nil {
				return err
			}
			raw, err := json.MarshalIndent(prefs, "", "  ")
			if err != nil {
				return err
			}
			files["preferences.json"] = append(raw, '\n')
			scopes = append(scopes, "preferences")
		}
		return nil
	})
	if err != nil {
		return nil, Manifest{}, err
	}

	checksums := make(map[string]string, len(files))
	for rel, data := range files {
		sum := sha256.Sum256(data)
		checksums[rel] = hex.EncodeToString(sum[:])
	}
	manifest := Manifest{
		SchemaVersion:   1,
		AppVersion:      appVersion,
		ExportedAt:      time.Now().UTC().Format(time.RFC3339),
		IncludedScopes:  scopes,
		SanitizedExport: opts.ExcludeSensitive,
		Checksums:       checksums,
	}
	manifestBytes, err := json.MarshalIndent(manifest, "", "  ")
	if err != nil {
		return nil, Manifest{}, err
	}
	files["manifest.json"] = append(manifestBytes, '\n')

	zipBytes, err := encodeZIP(files)
	if err != nil {
		return nil, Manifest{}, err
	}
	return zipBytes, manifest, nil
}

// ExportToFile writes a .w2obackup snapshot atomically to dstPath.
func ExportToFile(store *storage.Store, dstPath string, opts Options, appVersion string) (Manifest, error) {
	data, manifest, err := Export(store, opts, appVersion)
	if err != nil {
		return Manifest{}, err
	}
	if err := storage.WriteFileAtomic(dstPath, data, 0o600); err != nil {
		return Manifest{}, err
	}
	return manifest, nil
}

func collectPreferences(store *storage.Store) (BackupPreferences, error) {
	out := BackupPreferences{}
	if raw, err := os.ReadFile(store.PreferencesPath()); err == nil {
		var p storage.Preferences
		if json.Unmarshal(raw, &p) == nil {
			out.Appearance = p.Appearance
			out.Language = p.Language
		}
	}
	if raw, err := os.ReadFile(store.AIProfilesPath()); err == nil {
		var doc ai.ProfilesDocument
		if json.Unmarshal(raw, &doc) == nil && len(doc.Profiles) > 0 {
			out.AIProfiles = doc.Profiles
			out.ActiveAIProfileID = doc.ActiveID
		}
	}
	return out, nil
}

func collectInterviewFiles(libRoot string, excludeSensitive bool, out map[string][]byte) error {
	if _, err := os.Stat(libRoot); errors.Is(err, os.ErrNotExist) {
		return nil
	}
	strictExpIDs := map[string]bool{}
	bankPath := filepath.Join(libRoot, "data", "bank.json")
	if raw, err := os.ReadFile(bankPath); err == nil {
		if excludeSensitive {
			var bank library.Record
			if json.Unmarshal(raw, &bank) == nil {
				exps := bank.Records("experiences")
				changed := false
				for i := range exps {
					if exps[i].Str("confidentiality") == "strict" {
						strictExpIDs[exps[i].Str("id")] = true
						exps[i]["company"] = ""
						exps[i]["team"] = ""
						changed = true
					}
				}
				if changed {
					arr := make([]any, len(exps))
					for i, e := range exps {
						arr[i] = map[string]any(e)
					}
					bank["experiences"] = arr
				}
				if b, err := json.MarshalIndent(bank, "", "  "); err == nil {
					raw = append(b, '\n')
				}
			}
		}
		out["interview/data/bank.json"] = raw
	}

	excludedDocFiles := map[string]bool{}
	excludedDocIDs := map[string]bool{}
	expDocsPath := filepath.Join(libRoot, "data", "experience-docs.json")
	if raw, err := os.ReadFile(expDocsPath); err == nil {
		if excludeSensitive && len(strictExpIDs) > 0 {
			var reg library.ExperienceDocsRegistry
			if json.Unmarshal(raw, &reg) == nil {
				kept := make([]library.ExperienceDoc, 0, len(reg.Documents))
				for _, d := range reg.Documents {
					if strictExpIDs[d.ExperienceID] {
						excludedDocIDs[d.ID] = true
						if d.StoredFile != nil && *d.StoredFile != "" {
							excludedDocFiles[*d.StoredFile] = true
						}
						continue
					}
					kept = append(kept, d)
				}
				reg.Documents = kept
				if b, err := json.MarshalIndent(reg, "", "  "); err == nil {
					raw = append(b, '\n')
				}
			}
		}
		out["interview/data/experience-docs.json"] = raw
	}

	for _, rel := range interviewUserFiles {
		if rel == "data/bank.json" || rel == "data/experience-docs.json" {
			continue
		}
		if excludeSensitive && rel == "data/resumes.json" {
			continue
		}
		if raw, err := os.ReadFile(filepath.Join(libRoot, filepath.FromSlash(rel))); err == nil {
			out["interview/"+rel] = raw
		}
	}

	for _, dirRel := range interviewUserDirs {
		if excludeSensitive && dirRel == "个人简历" {
			continue
		}
		srcDir := filepath.Join(libRoot, filepath.FromSlash(dirRel))
		if _, err := os.Stat(srcDir); errors.Is(err, os.ErrNotExist) {
			continue
		}
		err := filepath.WalkDir(srcDir, func(p string, d fs.DirEntry, walkErr error) error {
			if walkErr != nil {
				return nil
			}
			name := d.Name()
			if name == ".DS_Store" || name == "__pycache__" || strings.HasSuffix(strings.ToLower(name), ".pyc") {
				if d.IsDir() {
					return filepath.SkipDir
				}
				return nil
			}
			if d.Type()&os.ModeSymlink != 0 || d.IsDir() {
				return nil
			}
			subRel, err := filepath.Rel(srcDir, p)
			if err != nil {
				return nil
			}
			subSlash := filepath.ToSlash(subRel)
			if excludeSensitive && dirRel == "实习正职文档" {
				if excludedDocFiles[subSlash] {
					return nil
				}
				for docID := range excludedDocIDs {
					if strings.HasPrefix(subSlash, "_assets/"+docID+"/") {
						return nil
					}
				}
			}
			raw, err := os.ReadFile(p)
			if err != nil {
				return err
			}
			out["interview/"+dirRel+"/"+subSlash] = raw
			return nil
		})
		if err != nil {
			return err
		}
	}
	return nil
}

func encodeZIP(files map[string][]byte) ([]byte, error) {
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	keys := make([]string, 0, len(files))
	for k := range files {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		hdr := &zip.FileHeader{
			Name:     k,
			Method:   zip.Deflate,
			Modified: time.Now(),
		}
		hdr.SetMode(0o644)
		w, err := zw.CreateHeader(hdr)
		if err != nil {
			return nil, err
		}
		if _, err := w.Write(files[k]); err != nil {
			return nil, err
		}
	}
	if err := zw.Close(); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

// encodeWorkspaceForSwift converts JSON object fields `legacyCredit` and `optionCompleted`
// to Swift Codable's flat alternating array format ([uuid, int, ...]) so exported .w2obackup
// files import cleanly on macOS as well as Web.
func encodeWorkspaceForSwift(raw []byte) []byte {
	var doc any
	if err := json.Unmarshal(raw, &doc); err != nil {
		return raw
	}
	convertUUIDDictsToSwiftArrays(doc)
	encoded, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return raw
	}
	return append(encoded, '\n')
}

func convertUUIDDictsToSwiftArrays(v any) {
	switch node := v.(type) {
	case map[string]any:
		for k, val := range node {
			if k == "legacyCredit" || k == "optionCompleted" {
				if m, ok := val.(map[string]any); ok {
					keys := make([]string, 0, len(m))
					for mk := range m {
						keys = append(keys, mk)
					}
					sort.Strings(keys)
					flat := make([]any, 0, len(keys)*2)
					for _, mk := range keys {
						flat = append(flat, mk, m[mk])
					}
					node[k] = flat
					continue
				}
			}
			convertUUIDDictsToSwiftArrays(val)
		}
	case []any:
		for _, item := range node {
			convertUUIDDictsToSwiftArrays(item)
		}
	}
}
