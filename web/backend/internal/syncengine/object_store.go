package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"

	"way2offer-web/internal/syncproto"
)

const MaxObjectFileBytes = 50 * 1024 * 1024 // 50 MiB per object safety limit

func formatObjectPath(epoch int64, objectID string) string {
	prefix := objectID
	if len(prefix) > 2 {
		prefix = prefix[:2]
	}
	return fmt.Sprintf("v1/%d/objects/%s/%s", epoch, prefix, objectID)
}

func (e *Engine) objectCacheDir() string {
	return filepath.Join(filepath.Dir(e.store.dbPath), "object-cache")
}

func (e *Engine) objectCachePath(objectID string) string {
	prefix := objectID
	if len(prefix) > 2 {
		prefix = prefix[:2]
	}
	return filepath.Join(e.objectCacheDir(), prefix, objectID)
}

func (e *Engine) computeObjectID(plain []byte) (string, error) {
	if er, ok := e.remote.(*EncryptedRemote); ok && er.KeyRing != nil {
		return er.KeyRing.HMACObjectID(plain)
	}
	return syncproto.SHA256Hex(plain), nil
}

// stageObjectBytes hashes plain bytes, writes them to the local object cache,
// and records an unverified row in SQLite objects (verified=1 only after remote confirmation).
func (e *Engine) stageObjectBytes(plain []byte) (objectID string, sha256Hex string, err error) {
	if len(plain) > MaxObjectFileBytes {
		return "", "", fmt.Errorf("object exceeds %d byte safety limit", MaxObjectFileBytes)
	}
	sha256Hex = syncproto.SHA256Hex(plain)
	objectID, err = e.computeObjectID(plain)
	if err != nil {
		return "", "", err
	}
	cachePath := e.objectCachePath(objectID)
	if _, statErr := os.Stat(cachePath); os.IsNotExist(statErr) {
		if err := writeStagingFile(cachePath+".tmp", plain); err != nil {
			return "", "", err
		}
		if err := os.Rename(cachePath+".tmp", cachePath); err != nil {
			_ = os.Remove(cachePath + ".tmp")
			return "", "", err
		}
	}
	_ = e.store.PutObject(e.store.db, ObjectRow{
		RepoID: e.repoID, ObjectID: objectID, Size: int64(len(plain)), LocalPath: cachePath, Verified: false,
	})
	return objectID, sha256Hex, nil
}

func (e *Engine) readCachedObject(objectID string) ([]byte, error) {
	return os.ReadFile(e.objectCachePath(objectID))
}

func (e *Engine) allObjectsCached(objectIDs []string) bool {
	for _, id := range objectIDs {
		if id == "" {
			continue
		}
		if _, err := os.Stat(e.objectCachePath(id)); err != nil {
			return false
		}
	}
	return true
}

func (e *Engine) uploadMissingObjects(ctx context.Context, txs []Transaction) (int, error) {
	seen := map[string]bool{}
	uploaded := 0
	for _, tx := range txs {
		for _, id := range tx.Objects {
			if id == "" || seen[id] {
				continue
			}
			seen[id] = true
			e.mu.Lock()
			row, found, _ := e.store.GetObject(e.store.db, e.repoID, id)
			e.mu.Unlock()
			if found && row.Verified {
				continue // already verified on remote -> zero re-upload (T10)
			}
			plain, err := e.readCachedObject(id)
			if err != nil {
				return uploaded, fmt.Errorf("read local object %s: %w", id, err)
			}
			remotePath := formatObjectPath(e.epoch, id)
			_, putErr := e.remote.PutImmutable(ctx, remotePath, plain)
			if putErr != nil && !errors.Is(putErr, ErrPreconditionFailed) {
				return uploaded, fmt.Errorf("upload object %s: %w", id, putErr)
			}
			if putErr == nil {
				uploaded++
			}
			e.mu.Lock()
			_ = e.store.PutObject(e.store.db, ObjectRow{
				RepoID: e.repoID, ObjectID: id, Size: int64(len(plain)),
				LocalPath: e.objectCachePath(id), Verified: true,
			})
			e.mu.Unlock()
		}
	}
	return uploaded, nil
}

func (e *Engine) seedMissingObjectsFromLibraryDir(missing map[string]bool) {
	if len(missing) == 0 || e.libraryDir == "" {
		return
	}
	blobDirs := []string{"项目文档", "实习正职文档", "个人简历", "面经/原文", "面经/应用草稿", "面经/.待识别图片"}
	for _, sub := range blobDirs {
		if len(missing) == 0 {
			return
		}
		root := filepath.Join(e.libraryDir, filepath.FromSlash(sub))
		if _, err := os.Stat(root); err != nil {
			continue
		}
		_ = filepath.WalkDir(root, func(p string, d fs.DirEntry, walkErr error) error {
			if walkErr != nil || len(missing) == 0 {
				return nil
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
			plain, err := os.ReadFile(p)
			if err != nil || len(plain) > MaxObjectFileBytes {
				return nil
			}
			oid, err := e.computeObjectID(plain)
			if err != nil || !missing[oid] {
				return nil
			}
			cachePath := e.objectCachePath(oid)
			if err := writeStagingFile(cachePath+".tmp", plain); err != nil {
				return nil
			}
			if err := os.Rename(cachePath+".tmp", cachePath); err != nil {
				_ = os.Remove(cachePath + ".tmp")
				return nil
			}
			e.mu.Lock()
			_ = e.store.PutObject(e.store.db, ObjectRow{
				RepoID: e.repoID, ObjectID: oid, Size: int64(len(plain)),
				LocalPath: cachePath, Verified: true,
			})
			e.mu.Unlock()
			delete(missing, oid)
			return nil
		})
	}
}

func (e *Engine) prefetchMissingObjects(ctx context.Context, txs []Transaction) (int, error) {
	missing := map[string]bool{}
	for _, tx := range txs {
		for _, id := range tx.Objects {
			if id == "" || missing[id] {
				continue
			}
			if _, err := os.Stat(e.objectCachePath(id)); err != nil {
				missing[id] = true
			}
		}
	}
	e.seedMissingObjectsFromLibraryDir(missing)

	seen := map[string]bool{}
	downloaded := 0
	for _, tx := range txs {
		for _, id := range tx.Objects {
			if id == "" || seen[id] {
				continue
			}
			seen[id] = true
			cachePath := e.objectCachePath(id)
			if _, err := os.Stat(cachePath); err == nil {
				continue // already cached locally -> zero download
			}
			plain, _, err := e.remote.Get(ctx, formatObjectPath(e.epoch, id))
			if errors.Is(err, ErrNotFound) {
				continue // object not replicated yet (T11/T18); barrier will hold tx
			}
			if err != nil {
				return downloaded, fmt.Errorf("download object %s: %w", id, err)
			}
			gotID, err := e.computeObjectID(plain)
			if err != nil || gotID != id {
				return downloaded, fmt.Errorf("%w: object %s integrity mismatch", ErrCorruptedPack, id)
			}
			if err := writeStagingFile(cachePath+".tmp", plain); err != nil {
				return downloaded, err
			}
			if err := os.Rename(cachePath+".tmp", cachePath); err != nil {
				_ = os.Remove(cachePath + ".tmp")
				return downloaded, err
			}
			downloaded++
			e.mu.Lock()
			_ = e.store.PutObject(e.store.db, ObjectRow{
				RepoID: e.repoID, ObjectID: id, Size: int64(len(plain)),
				LocalPath: cachePath, Verified: true,
			})
			e.mu.Unlock()
		}
	}
	return downloaded, nil
}

const maxRetainedTextBaseBytes = 256 * 1024

// PruneObjectCache deletes redundant cached blob files for already-verified objects
// while keeping SQLite verified=1 rows (zero re-upload) and protecting:
// 1) unpublished outbox tx objects, 2) unresolved conflict objects,
// 3) unverified objects, and 4) small (<=256KiB) active text library_file bases for offline 3-way merge.
func (e *Engine) PruneObjectCache() (int, error) {
	cacheDir := e.objectCacheDir()
	if _, err := os.Stat(cacheDir); os.IsNotExist(err) {
		return 0, nil
	}
	e.mu.Lock()
	protected := map[string]bool{}
	if pending, err := e.store.ListUnpublishedOutbox(e.repoID, e.deviceID); err == nil {
		for _, ob := range pending {
			var tx Transaction
			if json.Unmarshal([]byte(ob.PayloadJSON), &tx) == nil {
				for _, oid := range tx.Objects {
					if oid != "" {
						protected[oid] = true
					}
				}
			}
		}
	}
	if objs, err := e.store.ListObjects(e.store.db, e.repoID); err == nil {
		for _, o := range objs {
			if !o.Verified && o.ObjectID != "" {
				protected[o.ObjectID] = true
			}
		}
	}
	var conflictText string
	if cs, err := e.store.ListConflicts(e.repoID, true); err == nil {
		var sb strings.Builder
		for _, c := range cs {
			sb.WriteString(c.Base)
			sb.WriteString(c.Variants)
		}
		conflictText = sb.String()
	}
	if rows, err := e.store.ListEntitiesByKind(e.store.db, e.repoID, "library_file"); err == nil {
		for _, r := range rows {
			var l recordLedger
			if json.Unmarshal([]byte(r.FieldVersions), &l) != nil {
				continue
			}
			merged, deleted, _, _ := l.evaluate(e.repoID, "library_file", r.UID, e.epoch)
			if deleted {
				continue
			}
			isText, _ := merged["isText"].(bool)
			size := toInt64Any(merged["size"])
			if isText && size <= maxRetainedTextBaseBytes {
				if oid, ok := merged["objectID"].(string); ok && oid != "" {
					protected[oid] = true
				}
			}
		}
	}
	e.mu.Unlock()

	removed := 0
	var emptyDirs []string
	_ = filepath.WalkDir(cacheDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return nil
		}
		if d.IsDir() {
			if p != cacheDir {
				emptyDirs = append(emptyDirs, p)
			}
			return nil
		}
		name := d.Name()
		if strings.HasSuffix(name, ".tmp") {
			return nil
		}
		if protected[name] || (conflictText != "" && strings.Contains(conflictText, name)) {
			return nil
		}
		if os.Remove(p) == nil {
			removed++
			e.mu.Lock()
			_ = e.store.ClearObjectLocalPath(e.store.db, e.repoID, name)
			e.mu.Unlock()
		}
		return nil
	})
	for i := len(emptyDirs) - 1; i >= 0; i-- {
		_ = os.Remove(emptyDirs[i])
	}
	return removed, nil
}
