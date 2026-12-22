package syncproto

import (
	"fmt"
	"os"
	"path"
	"path/filepath"
	"strings"
)

var allowedLibraryBlobPrefixes = []string{
	"项目文档/",
	"实习正职文档/",
	"个人简历/",
	"面经/原文/",
	"面经/应用草稿/",
	"面经/.待识别图片/",
	"题目图片/",
}

// ValidateSafeLibraryRelPath enforces that a synced library file path is strictly relative,
// free of traversal segments, and rooted under one of the registered M4 business blob folders.
func ValidateSafeLibraryRelPath(rel string) (string, error) {
	if rel == "" || strings.Contains(rel, "\x00") || strings.Contains(rel, "\\") {
		return "", fmt.Errorf("invalid library path %q", rel)
	}
	if strings.HasPrefix(rel, "/") {
		return "", fmt.Errorf("absolute library path rejected: %q", rel)
	}
	cleaned := path.Clean(rel)
	if cleaned == "." || cleaned == ".." || strings.HasPrefix(cleaned, "../") || strings.Contains("/"+cleaned+"/", "/../") {
		return "", fmt.Errorf("path traversal rejected: %q", rel)
	}
	for _, prefix := range allowedLibraryBlobPrefixes {
		if strings.HasPrefix(cleaned, prefix) && len(cleaned) > len(prefix) {
			return cleaned, nil
		}
	}
	return "", fmt.Errorf("unregistered library blob prefix: %q", rel)
}

// VerifyNoSymlinkEscape verifies that neither the target path nor any existing parent component
// inside libDir is a symlink escaping outside libDir (Section 10).
func VerifyNoSymlinkEscape(libDir, rel string) error {
	cleaned, err := ValidateSafeLibraryRelPath(rel)
	if err != nil {
		return err
	}
	absRoot, err := filepath.Abs(libDir)
	if err != nil {
		return err
	}
	if resolved, err := filepath.EvalSymlinks(absRoot); err == nil {
		absRoot = resolved
	}
	cur := absRoot
	for _, seg := range strings.Split(cleaned, "/") {
		cur = filepath.Join(cur, seg)
		fi, err := os.Lstat(cur)
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return err
		}
		if fi.Mode()&os.ModeSymlink != 0 {
			return fmt.Errorf("symlink rejected inside library path: %q", rel)
		}
	}
	return nil
}

func convertMillisKeysToRFC3339(obj map[string]any, keys ...string) {
	for _, k := range keys {
		if v, exists := obj[k]; exists && v != nil {
			if ms, err := toInt64(v); err == nil {
				obj[k] = formatUTCMillisRFC3339(ms)
			}
		}
	}
}

// ApplyCanonicalBank materializes canonical bank.json while preserving per-device
// source_root (on projects) and workspace_root (on experiences) from localRaw.
func ApplyCanonicalBank(canonical map[string]any, localRaw []byte) ([]byte, error) {
	projRoots := map[string]any{}
	expRoots := map[string]any{}
	if len(localRaw) > 0 {
		if locObj, err := decodeJSONObject(localRaw); err == nil {
			if ps, ok := locObj["projects"].([]any); ok {
				for _, item := range ps {
					if m, ok := item.(map[string]any); ok {
						if sr, has := m["source_root"]; has && sr != nil && sr != "" {
							projRoots[fmt.Sprint(m["id"])] = sr
						}
					}
				}
			}
			if es, ok := locObj["experiences"].([]any); ok {
				for _, item := range es {
					if m, ok := item.(map[string]any); ok {
						if wr, has := m["workspace_root"]; has && wr != nil && wr != "" {
							expRoots[fmt.Sprint(m["id"])] = wr
						}
					}
				}
			}
		}
	}
	out := cloneMap(canonical)
	if _, ok := out["projects"]; !ok {
		out["projects"] = []any{}
	}
	if _, ok := out["questions"]; !ok {
		out["questions"] = []any{}
	}
	if ps, ok := out["projects"].([]any); ok {
		outP := make([]any, len(ps))
		for i, item := range ps {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "last_synced_at")
				if sr, ok := projRoots[fmt.Sprint(cp["id"])]; ok {
					cp["source_root"] = sr
				}
				outP[i] = cp
			}
		}
		out["projects"] = outP
	}
	if es, ok := out["experiences"].([]any); ok {
		outE := make([]any, len(es))
		for i, item := range es {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "last_synced_at")
				if wr, ok := expRoots[fmt.Sprint(cp["id"])]; ok {
					cp["workspace_root"] = wr
				}
				outE[i] = cp
			}
		}
		out["experiences"] = outE
	}
	if pis, ok := out["personal_interviews"].([]any); ok {
		outPI := make([]any, len(pis))
		for i, item := range pis {
			if m, ok := item.(map[string]any); ok {
				cp := cloneMap(m)
				convertMillisKeysToRFC3339(cp, "created_at")
				outPI[i] = cp
			}
		}
		out["personal_interviews"] = outPI
	}
	return marshalPrettyJSON(out)
}
