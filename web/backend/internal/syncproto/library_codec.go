package syncproto

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
)

// CanonicalizeLibraryDir validates and canonicalizes all business JSON and binary/markdown files
// inside a library directory while ignoring device_config, rebuildable_cache, and runtime_state files.
func CanonicalizeLibraryDir(libDir string) (map[string]any, []byte, string, error) {
	m, err := DefaultManifest()
	if err != nil {
		return nil, nil, "", err
	}
	docs := map[string]any{}
	blobs := map[string]any{}

	readIfExists := func(rel string) ([]byte, bool, error) {
		p := filepath.Join(libDir, filepath.FromSlash(rel))
		raw, err := os.ReadFile(p)
		if os.IsNotExist(err) {
			return nil, false, nil
		}
		return raw, err == nil, err
	}

	if raw, ok, err := readIfExists("data/bank.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeBank(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["data/bank.json"] = v
	}
	if raw, ok, err := readIfExists("data/project-docs.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeProjectDocs(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["data/project-docs.json"] = v
	}
	if raw, ok, err := readIfExists("data/experience-docs.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeExperienceDocs(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["data/experience-docs.json"] = v
	}
	if raw, ok, err := readIfExists("data/resumes.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeResumes(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["data/resumes.json"] = v
	}
	if raw, ok, err := readIfExists("data/job_descriptions.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeJobDescriptions(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["data/job_descriptions.json"] = v
	}
	if raw, ok, err := readIfExists("data/job_board.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeJobBoard(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["data/job_board.json"] = v
	}
	if raw, ok, err := readIfExists("面经/批量草稿.json"); err != nil {
		return nil, nil, "", err
	} else if ok {
		v, err := canonicalizeBatchDraft(m, raw)
		if err != nil {
			return nil, nil, "", err
		}
		docs["面经/批量草稿.json"] = v
	}

	if err := walkJSONDir(libDir, "data/plans", func(rel string, raw []byte) error {
		v, err := canonicalizePlan(m, rel, raw)
		if err != nil {
			return err
		}
		docs[rel] = v
		return nil
	}); err != nil {
		return nil, nil, "", err
	}
	if err := walkJSONDir(libDir, "练习记录/sessions", func(rel string, raw []byte) error {
		v, err := canonicalizeSession(m, rel, raw)
		if err != nil {
			return err
		}
		docs[rel] = v
		return nil
	}); err != nil {
		return nil, nil, "", err
	}
	if err := walkJSONDir(libDir, "练习记录/memorization", func(rel string, raw []byte) error {
		v, err := canonicalizeMemorization(m, rel, raw)
		if err != nil {
			return err
		}
		docs[rel] = v
		return nil
	}); err != nil {
		return nil, nil, "", err
	}
	if err := walkJSONDir(libDir, "练习记录/free_sessions", func(rel string, raw []byte) error {
		v, err := canonicalizeFreeSession(m, rel, raw)
		if err != nil {
			return err
		}
		docs[rel] = v
		return nil
	}); err != nil {
		return nil, nil, "", err
	}
	if err := walkJSONDir(libDir, "面经/导入记录", func(rel string, raw []byte) error {
		v, err := canonicalizeImportRecord(m, rel, raw)
		if err != nil {
			return err
		}
		docs[rel] = v
		return nil
	}); err != nil {
		return nil, nil, "", err
	}

	blobDirs := []string{"项目文档", "实习正职文档", "个人简历", "面经/原文", "面经/应用草稿", "面经/.待识别图片", "题目图片"}
	for _, dir := range blobDirs {
		if err := walkBlobDir(libDir, dir, blobs); err != nil {
			return nil, nil, "", err
		}
	}

	out := map[string]any{"documents": docs, "blobs": blobs}
	b, err := CanonicalJSON(out)
	if err != nil {
		return nil, nil, "", err
	}
	return out, b, SHA256Hex(b), nil
}

func walkJSONDir(libDir, sub string, fn func(rel string, raw []byte) error) error {
	root := filepath.Join(libDir, filepath.FromSlash(sub))
	entries, err := os.ReadDir(root)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(root, e.Name()))
		if err != nil {
			return err
		}
		if err := fn(sub+"/"+e.Name(), raw); err != nil {
			return err
		}
	}
	return nil
}

func walkBlobDir(libDir, sub string, blobs map[string]any) error {
	root := filepath.Join(libDir, filepath.FromSlash(sub))
	if _, err := os.Stat(root); os.IsNotExist(err) {
		return nil
	}
	return filepath.WalkDir(root, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		name := d.Name()
		if name == ".DS_Store" || name == "__pycache__" || strings.HasSuffix(strings.ToLower(name), ".pyc") {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() || d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		rel, err := filepath.Rel(libDir, p)
		if err != nil {
			return err
		}
		raw, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		blobs[filepath.ToSlash(rel)] = map[string]any{
			"size":   int64(len(raw)),
			"sha256": SHA256Hex(raw),
		}
		return nil
	})
}

func normISOKeys(obj map[string]any, path string, keys ...string) error {
	for _, k := range keys {
		if v, exists := obj[k]; exists {
			c, err := normISOField(v)
			if err != nil {
				return fmt.Errorf("%s.%s: %w", path, k, err)
			}
			obj[k] = c
		}
	}
	return nil
}
