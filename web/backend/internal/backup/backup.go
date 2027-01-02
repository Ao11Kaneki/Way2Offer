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

// Options controls which scopes or granular parts are included in an export or import.
type Options struct {
	IncludeWorkspace               bool     `json:"includeWorkspace"`
	IncludeQuickNotes              bool     `json:"includeQuickNotes"`
	IncludeInterviewLibrary        bool     `json:"includeInterviewLibrary"`
	IncludePreferences             bool     `json:"includePreferences"`
	ExcludeSensitive               bool     `json:"excludeSensitive"`
	ShareMode                      bool     `json:"shareMode,omitempty"`
	IncludeUnexportedPracticeLinks bool     `json:"includeUnexportedPracticeLinks,omitempty"`
	Parts                          []string `json:"parts,omitempty"`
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

// Manifest mirrors macOS UnifiedBackupManifest (schemaVersion 1 for full, 2 for partial interview).
type Manifest struct {
	SchemaVersion   int               `json:"schemaVersion"`
	AppVersion      string            `json:"appVersion"`
	ExportedAt      string            `json:"exportedAt"`
	IncludedScopes  []string          `json:"includedScopes"`
	IncludedParts   []string          `json:"includedParts,omitempty"`
	PartCounts      map[string]int    `json:"partCounts,omitempty"`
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
	Manifest                 Manifest       `json:"manifest"`
	ContainsWorkspace        bool           `json:"containsWorkspace"`
	ContainsQuickNotes       bool           `json:"containsQuickNotes"`
	ContainsInterviewLibrary bool           `json:"containsInterviewLibrary"`
	ContainsPreferences      bool           `json:"containsPreferences"`
	AvailableParts           []string       `json:"availableParts"`
	PartCounts               map[string]int `json:"partCounts"`
	IsLegacyFullInterview    bool           `json:"isLegacyFullInterview,omitempty"`
	FileCount                int            `json:"fileCount"`
}

type ImportResult struct {
	RestoredScopes        []string `json:"restoredScopes"`
	RestoredParts         []string `json:"restoredParts"`
	MissingLocalPaths     []string `json:"missingLocalPaths"`
	RequiresAPIKeyReentry bool     `json:"requiresAPIKeyReentry"`
	RollbackBackupFile    string   `json:"rollbackBackupFile,omitempty"`
}

// Export builds a macOS-compatible .w2obackup ZIP archive in memory.
func Export(store *storage.Store, opts Options, appVersion string) ([]byte, Manifest, error) {
	requestedParts := ResolveOptionsParts(opts)
	isFullInterviewSelection := isSuperset(requestedParts, interviewPartSet)

	sanitized := opts.ExcludeSensitive || opts.ShareMode
	effectiveParts := make(map[string]bool, len(requestedParts))
	for p := range requestedParts {
		if sanitized && p == PartResumes {
			continue
		}
		effectiveParts[p] = true
	}
	if len(effectiveParts) == 0 {
		return nil, Manifest{}, errors.New("请至少选择一个可导出的模块")
	}

	effectiveInterviewParts := map[string]bool{}
	for p := range effectiveParts {
		if IsInterviewPart(p) {
			effectiveInterviewParts[p] = true
		}
	}

	files := map[string][]byte{}
	scopes := make([]string, 0, 4)
	exportedParts := map[string]bool{}

	err := store.WithReadLock(func() error {
		if effectiveParts[PartWorkspace] {
			if raw, err := os.ReadFile(store.WorkspacePath()); err == nil && len(raw) > 0 {
				files["workspace/workspace.json"] = encodeWorkspaceForSwift(raw)
				scopes = append(scopes, "workspace")
				exportedParts[PartWorkspace] = true
			}
		}
		if effectiveParts[PartQuickNotes] {
			if raw, err := os.ReadFile(store.QuickNotesPath()); err == nil && len(raw) > 0 {
				files["workspace/quick-notes.json"] = raw
				scopes = append(scopes, "quick_notes")
				exportedParts[PartQuickNotes] = true
			}
		}
		if len(effectiveInterviewParts) > 0 {
			if err := collectInterviewFiles(store.LibraryDir(), effectiveInterviewParts, opts, files); err != nil {
				return err
			}
			scopes = append(scopes, "interview")
			for p := range effectiveInterviewParts {
				exportedParts[p] = true
			}
		}
		if effectiveParts[PartPreferences] {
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
			exportedParts[PartPreferences] = true
		}
		return nil
	})
	if err != nil {
		return nil, Manifest{}, err
	}
	if len(exportedParts) == 0 {
		return nil, Manifest{}, errors.New("所选模块暂无可导出的数据")
	}

	orderedParts := OrderedParts(exportedParts)
	allCounts := computeArchiveCounts(files)
	partCounts := make(map[string]int, len(orderedParts))
	for _, p := range orderedParts {
		partCounts[p] = allCounts[p]
	}

	schemaVersion := 1
	if len(effectiveInterviewParts) > 0 && !isFullInterviewSelection {
		schemaVersion = 2
	}

	checksums := make(map[string]string, len(files))
	for rel, data := range files {
		sum := sha256.Sum256(data)
		checksums[rel] = hex.EncodeToString(sum[:])
	}
	manifest := Manifest{
		SchemaVersion:   schemaVersion,
		AppVersion:      appVersion,
		ExportedAt:      time.Now().UTC().Format(time.RFC3339),
		IncludedScopes:  scopes,
		IncludedParts:   orderedParts,
		PartCounts:      partCounts,
		SanitizedExport: sanitized,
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

func collectInterviewFiles(libRoot string, parts map[string]bool, opts Options, out map[string][]byte) error {
	if _, err := os.Stat(libRoot); errors.Is(err, os.ErrNotExist) {
		return nil
	}
	sanitized := opts.ExcludeSensitive || opts.ShareMode
	strictExpIDs := map[string]bool{}
	var sourceBank library.Record
	hasSourceBank := false
	if raw, err := os.ReadFile(filepath.Join(libRoot, "data", "bank.json")); err == nil {
		if json.Unmarshal(raw, &sourceBank) == nil {
			hasSourceBank = true
			for _, e := range sourceBank.Records("experiences") {
				if e.Str("confidentiality") == "strict" {
					strictExpIDs[e.Str("id")] = true
				}
			}
		}
	}

	refProjIDs := map[string]bool{}
	if parts[PartProjectDocs] {
		if err := collectSafeDir(libRoot, "项目文档", nil, out); err != nil {
			return err
		}
		if raw, err := os.ReadFile(filepath.Join(libRoot, "data", "project-docs.json")); err == nil {
			var reg library.ProjectDocsRegistry
			if json.Unmarshal(raw, &reg) == nil {
				usedNames := collectLinkedDocUsedNames(reg.Documents, nil)
				modified := false
				for i := range reg.Documents {
					d := &reg.Documents[i]
					if d.ProjectID != "" {
						refProjIDs[d.ProjectID] = true
					}
					if d.Mode == "linked" && d.SourcePath != nil && *d.SourcePath != "" {
						if sf, ok := materializeLinkedDoc(*d.SourcePath, d.Title, d.ID, usedNames, "项目文档", out); ok {
							d.Mode = "copied"
							d.StoredFile = &sf
							d.SourcePath = nil
							modified = true
						} else if sanitized {
							d.SourcePath = nil
							modified = true
						}
					}
				}
				if modified {
					if b, err := json.MarshalIndent(reg, "", "  "); err == nil {
						raw = append(b, '\n')
					}
				}
			}
			out["interview/data/project-docs.json"] = raw
		}
	}

	refExpIDs := map[string]bool{}
	excludedDocFiles := map[string]bool{}
	excludedDocIDs := map[string]bool{}
	if parts[PartExperienceDocs] {
		var reg library.ExperienceDocsRegistry
		hasReg := false
		var regRaw []byte
		if raw, err := os.ReadFile(filepath.Join(libRoot, "data", "experience-docs.json")); err == nil {
			regRaw = raw
			if json.Unmarshal(raw, &reg) == nil {
				hasReg = true
				modified := false
				if sanitized && len(strictExpIDs) > 0 {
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
					modified = true
				}
				usedNames := collectLinkedDocUsedNames(nil, reg.Documents)
				for i := range reg.Documents {
					d := &reg.Documents[i]
					if d.ExperienceID != "" {
						refExpIDs[d.ExperienceID] = true
					}
					if d.Mode == "linked" && d.SourcePath != nil && *d.SourcePath != "" {
						if sf, ok := materializeLinkedDoc(*d.SourcePath, d.Title, d.ID, usedNames, "实习正职文档", out); ok {
							d.Mode = "copied"
							d.StoredFile = &sf
							d.SourcePath = nil
							modified = true
						} else if sanitized {
							d.SourcePath = nil
							modified = true
						}
					}
				}
				if modified {
					if b, err := json.MarshalIndent(reg, "", "  "); err == nil {
						regRaw = append(b, '\n')
					}
				}
			}
			out["interview/data/experience-docs.json"] = regRaw
		}
		_ = hasReg
		skipExpAsset := func(subSlash string) bool {
			if !sanitized {
				return false
			}
			if excludedDocFiles[subSlash] {
				return true
			}
			for docID := range excludedDocIDs {
				if strings.HasPrefix(subSlash, "_assets/"+docID+"/") {
					return true
				}
			}
			return false
		}
		if err := collectSafeDir(libRoot, "实习正职文档", skipExpAsset, out); err != nil {
			return err
		}
	}

	var exportedBankBytes []byte
	if hasSourceBank && (hasAny(parts, bankJSONPartSet) || len(refProjIDs) > 0 || len(refExpIDs) > 0) {
		stagedBank := filterBankForExport(sourceBank, parts, opts, refProjIDs, refExpIDs, strictExpIDs)
		if b, err := json.MarshalIndent(stagedBank, "", "  "); err == nil {
			exportedBankBytes = append(b, '\n')
			out["interview/data/bank.json"] = exportedBankBytes
		}
	}

	filePairs := []struct{ part, rel string }{
		{PartResumes, "data/resumes.json"},
		{PartJobDescriptions, "data/job_descriptions.json"},
		{PartJobBoard, "data/job_board.json"},
		{PartCoachConfig, "data/coach-config.json"},
	}
	for _, fp := range filePairs {
		if !parts[fp.part] || (sanitized && fp.part == PartResumes) {
			continue
		}
		if raw, err := os.ReadFile(filepath.Join(libRoot, filepath.FromSlash(fp.rel))); err == nil {
			out["interview/"+fp.rel] = raw
		}
	}

	if parts[PartExternalInterviews] {
		_, _, personalSourceNames := collectPersonalEntityRefs(sourceBank)
		excludePersonalRaw := !parts[PartPersonalInterviews] || sanitized
		if err := collectExternalInterviewFiles(libRoot, excludePersonalRaw, sanitized, personalSourceNames, out); err != nil {
			return err
		}
	}

	dirPairs := []struct {
		part string
		dirs []string
	}{
		{PartInterviewSessions, []string{"练习记录/sessions"}},
		{PartFreeSessions, []string{"练习记录/free_sessions"}},
		{PartMemorizationLists, []string{"练习记录/memorization"}},
		{PartInterviewPlans, []string{"data/plans"}},
		{PartResumes, []string{"个人简历"}},
	}
	for _, dp := range dirPairs {
		if !parts[dp.part] || (sanitized && dp.part == PartResumes) {
			continue
		}
		for _, dirRel := range dp.dirs {
			if err := collectSafeDir(libRoot, dirRel, nil, out); err != nil {
				return err
			}
		}
	}

	if isSuperset(parts, questionBankPartSet) && !sanitized {
		if err := collectSafeDir(libRoot, "题目图片", nil, out); err != nil {
			return err
		}
	} else if len(exportedBankBytes) > 0 && (hasAny(parts, questionBankPartSet) || parts[PartPersonalInterviews]) {
		refs := referencedQuestionImages(exportedBankBytes)
		if len(refs) > 0 {
			if err := collectSafeDir(libRoot, "题目图片", func(sub string) bool { return !refs[sub] }, out); err != nil {
				return err
			}
		}
	}
	return nil
}

func collectSafeDir(libRoot, dirRel string, skip func(subSlash string) bool, out map[string][]byte) error {
	srcDir := filepath.Join(libRoot, filepath.FromSlash(dirRel))
	if _, err := os.Stat(srcDir); errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return filepath.WalkDir(srcDir, func(p string, d fs.DirEntry, walkErr error) error {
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
		if skip != nil && skip(subSlash) {
			return nil
		}
		raw, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		out["interview/"+dirRel+"/"+subSlash] = raw
		return nil
	})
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
