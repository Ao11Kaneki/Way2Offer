package backup

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"way2offer-web/internal/domain/library"
)

func materializeLinkedDoc(sourcePath, title, id string, usedNames map[string]bool, dirRel string, out map[string][]byte) (string, bool) {
	if strings.TrimSpace(sourcePath) == "" {
		return "", false
	}
	raw, err := os.ReadFile(sourcePath)
	if err != nil {
		return "", false
	}
	base := strings.TrimSpace(filepath.Base(sourcePath))
	if base == "" || base == "." || base == "/" || !strings.HasSuffix(strings.ToLower(base), ".md") {
		base = sanitizeFilename(title, id) + ".md"
	}
	candidate := base
	for i := 2; usedNames[strings.ToLower(candidate)]; i++ {
		stem := strings.TrimSuffix(base, filepath.Ext(base))
		candidate = stem + "-" + id[:min(6, len(id))] + ".md"
		if usedNames[strings.ToLower(candidate)] {
			candidate = stem + "-" + string(rune('0'+i%10)) + ".md"
		}
	}
	usedNames[strings.ToLower(candidate)] = true
	out["interview/"+dirRel+"/"+candidate] = raw
	return candidate, true
}

func sanitizeFilename(title, fallback string) string {
	s := strings.Map(func(r rune) rune {
		if strings.ContainsRune(`\/:*?"<>|`+"\r\n", r) {
			return '-'
		}
		return r
	}, strings.TrimSpace(title))
	if s == "" {
		return fallback
	}
	return s
}

func collectExternalInterviewFiles(
	libRoot string,
	excludePersonalRaw bool,
	stripEvidencePaths bool,
	personalSourceNames map[string]bool,
	out map[string][]byte,
) error {
	excludedRawFiles := map[string]bool{}
	if excludePersonalRaw {
		for name := range personalSourceNames {
			excludedRawFiles[strings.ToLower(sanitizeFilename(name, "")+".md")] = true
			excludedRawFiles[strings.ToLower(strings.TrimSpace(name)+".md")] = true
		}
	}
	recDir := filepath.Join(libRoot, "面经", "导入记录")
	if entries, err := os.ReadDir(recDir); err == nil {
		for _, e := range entries {
			if e.IsDir() || strings.HasPrefix(e.Name(), ".") || !strings.HasSuffix(strings.ToLower(e.Name()), ".json") {
				continue
			}
			full := filepath.Join(recDir, e.Name())
			raw, err := os.ReadFile(full)
			if err != nil {
				continue
			}
			var rec map[string]any
			if json.Unmarshal(raw, &rec) == nil {
				src, _ := rec["source"].(map[string]any)
				isPersonal, _ := src["is_personal"].(bool)
				if excludePersonalRaw && isPersonal {
					if rf, ok := src["raw_file"].(string); ok && strings.TrimSpace(rf) != "" {
						excludedRawFiles[strings.ToLower(filepath.Base(filepath.ToSlash(rf)))] = true
					}
					if sname, ok := src["name"].(string); ok && strings.TrimSpace(sname) != "" {
						excludedRawFiles[strings.ToLower(sanitizeFilename(sname, "")+".md")] = true
					}
					excludedRawFiles[strings.ToLower(strings.TrimSuffix(e.Name(), filepath.Ext(e.Name()))+".md")] = true
					continue
				}
				if stripEvidencePaths && stripImportRecordEvidencePaths(rec) {
					if b, err := json.MarshalIndent(rec, "", "  "); err == nil {
						raw = append(b, '\n')
					}
				}
			}
			out["interview/面经/导入记录/"+e.Name()] = raw
		}
	}
	rawDir := filepath.Join(libRoot, "面经", "原文")
	if _, err := os.Stat(rawDir); err != nil {
		return nil
	}
	return filepath.WalkDir(rawDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil || d.IsDir() || d.Type()&os.ModeSymlink != 0 || strings.HasPrefix(d.Name(), ".") {
			return nil
		}
		subRel, err := filepath.Rel(rawDir, p)
		if err != nil {
			return nil
		}
		subSlash := filepath.ToSlash(subRel)
		if excludePersonalRaw && excludedRawFiles[strings.ToLower(filepath.Base(subSlash))] {
			return nil
		}
		if raw, err := os.ReadFile(p); err == nil {
			out["interview/面经/原文/"+subSlash] = raw
		}
		return nil
	})
}

func stripImportRecordEvidencePaths(rec map[string]any) bool {
	reviews, ok := rec["reviews"].([]any)
	if !ok {
		return false
	}
	changed := false
	cleanEvList := func(v any) {
		arr, ok := v.([]any)
		if !ok {
			return
		}
		for _, item := range arr {
			if em, ok := item.(map[string]any); ok {
				if _, has := em["path"]; has {
					delete(em, "path")
					changed = true
				}
			}
		}
	}
	for _, entry := range reviews {
		rm, ok := entry.(map[string]any)
		if !ok {
			continue
		}
		cleanEvList(rm["evidence"])
		if inner, ok := rm["review"].(map[string]any); ok {
			cleanEvList(inner["evidence"])
		}
	}
	return changed
}

func collectLinkedDocUsedNames(docsProj []library.ProjectDoc, docsExp []library.ExperienceDoc) map[string]bool {
	used := map[string]bool{}
	for _, d := range docsProj {
		if d.StoredFile != nil && *d.StoredFile != "" {
			used[strings.ToLower(filepath.Base(*d.StoredFile))] = true
		}
	}
	for _, d := range docsExp {
		if d.StoredFile != nil && *d.StoredFile != "" {
			used[strings.ToLower(filepath.Base(*d.StoredFile))] = true
		}
	}
	return used
}
