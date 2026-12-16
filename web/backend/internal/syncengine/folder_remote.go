package syncengine

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"

	"way2offer-web/internal/syncproto"
)

// FolderRemote stores encrypted sync artifacts in a user-selected local/cloud-synced directory
// (e.g. iCloud Drive, OneDrive, Dropbox folder).
type FolderRemote struct {
	mu      sync.Mutex
	rootDir string
}

func NewFolderRemote(rootDir, businessDataDir string) (*FolderRemote, error) {
	if strings.TrimSpace(rootDir) == "" {
		return nil, errors.New("同步文件夹路径不能为空")
	}
	absRoot, err := filepath.Abs(rootDir)
	if err != nil {
		return nil, err
	}
	if err := os.MkdirAll(absRoot, 0o755); err != nil {
		return nil, fmt.Errorf("无法访问或创建同步文件夹：%w", err)
	}
	if businessDataDir != "" {
		absBiz, err := filepath.Abs(businessDataDir)
		if err == nil {
			if pathsOverlap(absRoot, absBiz) {
				return nil, errors.New("同步文件夹与本地业务目录禁止互相包含")
			}
		}
	}
	return &FolderRemote{rootDir: absRoot}, nil
}

func pathsOverlap(a, b string) bool {
	ra, err1 := filepath.EvalSymlinks(a)
	if err1 == nil {
		a = ra
	}
	rb, err2 := filepath.EvalSymlinks(b)
	if err2 == nil {
		b = rb
	}
	a = filepath.Clean(a)
	b = filepath.Clean(b)
	if a == b {
		return true
	}
	return strings.HasPrefix(a, b+string(os.PathSeparator)) || strings.HasPrefix(b, a+string(os.PathSeparator))
}

func (f *FolderRemote) safeJoin(rel string) (string, error) {
	clean := filepath.Clean(filepath.FromSlash(strings.TrimPrefix(rel, "/")))
	if clean == "." || strings.HasPrefix(clean, "..") {
		return "", fmt.Errorf("unsafe remote path %q", rel)
	}
	full := filepath.Join(f.rootDir, clean)
	if !strings.HasPrefix(full, f.rootDir+string(os.PathSeparator)) {
		return "", fmt.Errorf("path escapes sync folder %q", rel)
	}
	return full, nil
}

func (f *FolderRemote) ensureRootAvailable() error {
	st, err := os.Stat(f.rootDir)
	if err != nil || !st.IsDir() {
		return fmt.Errorf("%w (%s)", ErrFolderUnavailable, f.rootDir)
	}
	return nil
}

func (f *FolderRemote) List(_ context.Context, prefix string) ([]RemoteEntry, error) {
	if err := f.ensureRootAvailable(); err != nil {
		return nil, err
	}
	cleanPrefix := strings.TrimPrefix(prefix, "/")
	base := f.rootDir
	if cleanPrefix != "" {
		p, err := f.safeJoin(strings.TrimSuffix(cleanPrefix, "/"))
		if err != nil {
			return nil, err
		}
		if st, err := os.Stat(p); err == nil && st.IsDir() {
			base = p
		} else if os.IsNotExist(err) {
			return []RemoteEntry{}, nil
		}
	}
	var out []RemoteEntry
	err := filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		name := d.Name()
		if strings.HasPrefix(name, ".w2o-tmp-") || name == ".DS_Store" {
			return nil
		}
		if d.IsDir() || d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		rel, err := filepath.Rel(f.rootDir, p)
		if err != nil {
			return nil
		}
		slash := filepath.ToSlash(rel)
		if !strings.HasPrefix(slash, cleanPrefix) {
			return nil
		}
		raw, err := os.ReadFile(p)
		if err != nil {
			return nil
		}
		out = append(out, RemoteEntry{Path: slash, Size: int64(len(raw)), ETag: syncproto.SHA256Hex(raw)})
		return nil
	})
	if err != nil {
		return nil, err
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Path < out[j].Path })
	return out, nil
}

func (f *FolderRemote) Get(_ context.Context, path string) ([]byte, string, error) {
	if err := f.ensureRootAvailable(); err != nil {
		return nil, "", err
	}
	full, err := f.safeJoin(path)
	if err != nil {
		return nil, "", err
	}
	raw, err := os.ReadFile(full)
	if os.IsNotExist(err) {
		return nil, "", ErrNotFound
	}
	if err != nil {
		return nil, "", err
	}
	return raw, syncproto.SHA256Hex(raw), nil
}

func (f *FolderRemote) GetIfChanged(ctx context.Context, path, ifNoneMatch string) ([]byte, string, error) {
	raw, etag, err := f.Get(ctx, path)
	if err != nil {
		return nil, "", err
	}
	if ifNoneMatch != "" && etag == ifNoneMatch {
		return nil, etag, ErrNotModified
	}
	return raw, etag, nil
}

func (f *FolderRemote) PutImmutable(_ context.Context, path string, data []byte) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.ensureRootAvailable(); err != nil {
		return "", err
	}
	full, err := f.safeJoin(path)
	if err != nil {
		return "", err
	}
	if existing, err := os.ReadFile(full); err == nil {
		if bytes.Equal(existing, data) {
			return syncproto.SHA256Hex(existing), nil
		}
		return "", ErrPreconditionFailed
	}
	return atomicWriteFolderFile(full, data)
}

func (f *FolderRemote) PutConditional(_ context.Context, path string, data []byte, ifMatch string) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.ensureRootAvailable(); err != nil {
		return "", err
	}
	full, err := f.safeJoin(path)
	if err != nil {
		return "", err
	}
	existing, err := os.ReadFile(full)
	exists := err == nil
	if ifMatch == "" {
		if exists {
			return "", ErrPreconditionFailed
		}
	} else {
		if !exists || syncproto.SHA256Hex(existing) != ifMatch {
			return "", ErrPreconditionFailed
		}
	}
	return atomicWriteFolderFile(full, data)
}

func (f *FolderRemote) Delete(_ context.Context, path string) error {
	full, err := f.safeJoin(strings.TrimSuffix(path, "/"))
	if err != nil {
		return err
	}
	err = os.Remove(full)
	if os.IsNotExist(err) {
		return nil
	}
	return err
}

func (f *FolderRemote) Stat(ctx context.Context, path string) (RemoteEntry, error) {
	raw, etag, err := f.Get(ctx, path)
	if err != nil {
		return RemoteEntry{}, err
	}
	return RemoteEntry{Path: path, Size: int64(len(raw)), ETag: etag}, nil
}

func atomicWriteFolderFile(full string, data []byte) (string, error) {
	dir := filepath.Dir(full)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", mapLocalIOError(err)
	}
	tmp, err := os.CreateTemp(dir, ".w2o-tmp-*")
	if err != nil {
		return "", mapLocalIOError(err)
	}
	tmpName := tmp.Name()
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmpName)
		return "", mapLocalIOError(err)
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		_ = os.Remove(tmpName)
		return "", mapLocalIOError(err)
	}
	if err := tmp.Close(); err != nil {
		_ = os.Remove(tmpName)
		return "", mapLocalIOError(err)
	}
	if err := os.Rename(tmpName, full); err != nil {
		_ = os.Remove(tmpName)
		return "", mapLocalIOError(err)
	}
	return syncproto.SHA256Hex(data), nil
}
