package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"way2offer-web/internal/syncproto"
)

type loadedSnapshot struct {
	Manifest   SnapshotManifest
	Workspace  []byte
	QuickNotes []byte
	LibDocs    map[string]any
	Entities   []EntityRow
	Fallback   bool // true if newest snapshot was corrupted and we fell back to an older verified one
}

// LoadVerifiedSnapshot walks snapshot history newest -> oldest and automatically falls back
// to the previous verified snapshot if the latest one is unreadable or tampered (Section 9.2 / T14).
func (e *Engine) LoadVerifiedSnapshot(ctx context.Context) (*loadedSnapshot, error) {
	if e.remote == nil {
		return nil, fmt.Errorf("syncengine: remote store not configured")
	}
	rawIdx, _, err := e.remote.Get(ctx, snapshotIndexPath(e.epoch))
	if err != nil {
		return nil, err
	}
	var idx SnapshotIndex
	if err := json.Unmarshal(rawIdx, &idx); err != nil || idx.RepoID != e.repoID || idx.Epoch != e.epoch {
		return nil, fmt.Errorf("%w: invalid snapshot index", ErrCorruptedPack)
	}
	candidates := idx.History
	if len(candidates) == 0 && idx.LatestID != "" {
		candidates = []string{idx.LatestID}
	}
	var lastErr error
	for i, snapID := range candidates {
		ls, verr := e.loadAndVerifyOneSnapshot(ctx, snapID)
		if verr == nil {
			ls.Fallback = i > 0
			return ls, nil
		}
		lastErr = verr
	}
	if lastErr == nil {
		lastErr = ErrNotFound
	}
	return nil, lastErr
}

func (e *Engine) loadAndVerifyOneSnapshot(ctx context.Context, snapID string) (*loadedSnapshot, error) {
	rawMan, _, err := e.remote.Get(ctx, snapshotManifestPath(e.epoch, snapID))
	if err != nil {
		return nil, err
	}
	var man SnapshotManifest
	if err := json.Unmarshal(rawMan, &man); err != nil {
		return nil, fmt.Errorf("%w: decode snapshot %s: %v", ErrCorruptedPack, snapID, err)
	}
	if man.Protocol > ProtocolVersion {
		return nil, fmt.Errorf("%w: snapshot protocol %d", ErrUpgradeRequired, man.Protocol)
	}
	if man.RepoID != e.repoID || man.Epoch != e.epoch || man.SnapshotID != snapID {
		return nil, fmt.Errorf("%w: snapshot identity mismatch %s", ErrCorruptedPack, snapID)
	}
	ls := &loadedSnapshot{Manifest: man}
	if man.WorkspaceShard != "" {
		b, _, err := e.remote.Get(ctx, man.WorkspaceShard)
		if err != nil || (man.WorkspaceHash != "" && syncproto.SHA256Hex(b) != man.WorkspaceHash) {
			return nil, fmt.Errorf("%w: workspace shard corrupted in %s", ErrCorruptedPack, snapID)
		}
		ls.Workspace = b
	}
	if man.QuickNotesShard != "" {
		b, _, err := e.remote.Get(ctx, man.QuickNotesShard)
		if err != nil || (man.QuickNotesHash != "" && syncproto.SHA256Hex(b) != man.QuickNotesHash) {
			return nil, fmt.Errorf("%w: quick-notes shard corrupted in %s", ErrCorruptedPack, snapID)
		}
		ls.QuickNotes = b
	}
	if man.LibraryDocsShard != "" {
		b, _, err := e.remote.Get(ctx, man.LibraryDocsShard)
		if err != nil {
			return nil, fmt.Errorf("%w: library docs shard unreadable in %s", ErrCorruptedPack, snapID)
		}
		var docs map[string]any
		if err := json.Unmarshal(b, &docs); err != nil {
			return nil, fmt.Errorf("%w: library docs JSON invalid in %s", ErrCorruptedPack, snapID)
		}
		ls.LibDocs = docs
	}
	for kind, p := range man.EntityBuckets {
		b, _, err := e.remote.Get(ctx, p)
		if err != nil {
			return nil, fmt.Errorf("%w: entity bucket %s missing in %s", ErrCorruptedPack, kind, snapID)
		}
		if want := man.EntityBucketHashes[kind]; want != "" && syncproto.SHA256Hex(b) != want {
			return nil, fmt.Errorf("%w: entity bucket %s hash mismatch in %s", ErrCorruptedPack, kind, snapID)
		}
		var rows []EntityRow
		if err := json.Unmarshal(b, &rows); err != nil {
			return nil, fmt.Errorf("%w: entity bucket %s JSON invalid in %s", ErrCorruptedPack, kind, snapID)
		}
		ls.Entities = append(ls.Entities, rows...)
	}
	if len(man.Objects) > 0 {
		if _, err := e.prefetchMissingObjects(ctx, []Transaction{{Objects: man.Objects}}); err != nil {
			return nil, err
		}
		if !e.allObjectsCached(man.Objects) {
			return nil, fmt.Errorf("%w: missing objects for snapshot %s", ErrCorruptedPack, snapID)
		}
	}
	return ls, nil
}

// RestoreFromSnapshotPreservingOfflineOps applies a verified snapshot (with bad-snapshot fallback)
// while preserving any local unpublished outbox operations and re-applying them on top (T14).
func (e *Engine) RestoreFromSnapshotPreservingOfflineOps(ctx context.Context, extraPreservedOps []Operation) (SnapshotManifest, bool, int, error) {
	// 1. Capture local unpublished outbox operations before loading snapshot state.
	e.mu.Lock()
	unpublished, _ := e.store.ListUnpublishedOutbox(e.repoID, e.deviceID)
	e.mu.Unlock()
	preservedOps := append([]Operation(nil), extraPreservedOps...)
	for _, ob := range unpublished {
		var tx Transaction
		if json.Unmarshal([]byte(ob.PayloadJSON), &tx) == nil {
			preservedOps = append(preservedOps, tx.Operations...)
		}
	}

	// 2. Load & verify snapshot (falls back automatically if latest is corrupted).
	ls, err := e.LoadVerifiedSnapshot(ctx)
	if err != nil {
		return SnapshotManifest{}, false, 0, err
	}

	// 3. Materialize business files preserving per-device local settings!
	if len(ls.Workspace) > 0 {
		var canon map[string]any
		if json.Unmarshal(ls.Workspace, &canon) == nil {
			localWS, _ := os.ReadFile(e.WorkspacePath())
			if out, aerr := syncproto.ApplyCanonicalWorkspace(canon, localWS, e.forSwift); aerr == nil {
				_ = os.MkdirAll(filepath.Dir(e.WorkspacePath()), 0o755)
				_ = os.WriteFile(e.WorkspacePath(), out, 0o644)
			}
		}
	}
	if len(ls.QuickNotes) > 0 {
		var canon map[string]any
		if json.Unmarshal(ls.QuickNotes, &canon) == nil {
			if out, aerr := syncproto.ApplyCanonicalQuickNotes(canon, e.forSwift); aerr == nil {
				_ = os.MkdirAll(filepath.Dir(e.QuickNotesPath()), 0o755)
				_ = os.WriteFile(e.QuickNotesPath(), out, 0o644)
			}
		}
	}
	if err := e.materializeSnapshotLibrary(ls); err != nil {
		return SnapshotManifest{}, ls.Fallback, 0, err
	}

	// 4. Restore SQLite metadata (entities, tombstones, conflicts, covered peer cursors).
	e.mu.Lock()
	txDB, err := e.store.db.Begin()
	if err != nil {
		e.mu.Unlock()
		return SnapshotManifest{}, ls.Fallback, 0, err
	}
	for _, er := range ls.Entities {
		er.RepoID = e.repoID
		_ = e.store.PutEntity(txDB, er)
	}
	for _, tb := range ls.Manifest.Tombstones {
		_ = e.store.PutTombstone(txDB, e.repoID, tb.Kind, tb.UID, tb.DeleteVersion, e.epoch)
	}
	for _, cf := range ls.Manifest.UnresolvedConflicts {
		cf.RepoID = e.repoID
		_ = e.store.UpsertConflict(txDB, cf)
	}
	for peerDev, seq := range ls.Manifest.CoveredVector {
		if peerDev == e.deviceID {
			continue
		}
		_ = e.store.UpsertPeer(txDB, PeerState{
			RepoID: e.repoID, DeviceID: peerDev, SeenHead: uint64(seq), AppliedSeq: uint64(seq),
		})
	}
	_ = e.store.UpdateRepoSnapshot(txDB, e.repoID, ls.Manifest.SnapshotID)
	// Mark old pre-snapshot unpublished outbox rows published so re-applied ops get fresh clean seqs.
	for _, ob := range unpublished {
		_ = e.store.MarkOutboxState(txDB, e.deviceID, ob.Seq, ob.Seq, "published", "superseded-by-snapshot")
	}
	err = txDB.Commit()
	e.mu.Unlock()
	if err != nil {
		return SnapshotManifest{}, ls.Fallback, 0, err
	}

	// 5. Re-apply preserved offline local ops on top of the snapshot (never silently dropped!).
	replayed := 0
	for _, op := range preservedOps {
		// Assign fresh opID if already recorded in applied table, preserving user intent cleanly.
		op.OpID = "reapply-" + op.OpID
		if _, cerr := e.CommitLocalOps([]Operation{op}); cerr == nil {
			replayed++
		}
	}
	// 6. Pull any transactions committed after the snapshot's CoveredVector.
	_, _, pullErr := e.Pull(ctx)
	if pullErr != nil && !errors.Is(pullErr, ErrNotFound) {
		return ls.Manifest, ls.Fallback, replayed, pullErr
	}
	return ls.Manifest, ls.Fallback, replayed, nil
}

func (e *Engine) materializeSnapshotLibrary(ls *loadedSnapshot) error {
	if len(ls.LibDocs) == 0 && len(ls.Manifest.ObjectPaths) == 0 {
		return nil
	}
	touchedDocs := map[string]bool{}
	touchedPerFile := map[string]string{}
	for rel := range ls.LibDocs {
		switch {
		case rel == "data/bank.json", rel == "data/project-docs.json", rel == "data/experience-docs.json",
			rel == "data/resumes.json", rel == "data/job_descriptions.json", rel == "data/job_board.json", rel == "面经/批量草稿.json":
			touchedDocs[rel] = true
		case strings.HasPrefix(rel, "面经/导入记录/"):
			touchedPerFile[rel] = "import_record"
		case strings.HasPrefix(rel, "data/plans/"):
			touchedPerFile[rel] = "interview_plan"
		case strings.HasPrefix(rel, "练习记录/sessions/"):
			touchedPerFile[rel] = "interview_session"
		case strings.HasPrefix(rel, "练习记录/memorization/"):
			touchedPerFile[rel] = "interview_memorization"
		case strings.HasPrefix(rel, "练习记录/free_sessions/"):
			touchedPerFile[rel] = "free_session"
		}
	}
	var res libraryApplyResult
	if err := e.materializeTouchedLibraryDocs(ls.LibDocs, touchedDocs, touchedPerFile, map[string]string{}, &res); err != nil {
		return err
	}
	for _, fw := range res.Files {
		if err := os.MkdirAll(filepath.Dir(fw.TargetPath), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(fw.TargetPath, fw.AfterBytes, 0o644); err != nil {
			return err
		}
	}
	for rel, oid := range ls.Manifest.ObjectPaths {
		absPath, err := e.libraryFileAbsPath(rel)
		if err != nil {
			return err
		}
		plain, err := e.readCachedObject(oid)
		if err != nil {
			return err
		}
		if err := os.MkdirAll(filepath.Dir(absPath), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(absPath, plain, 0o644); err != nil {
			return err
		}
	}
	return nil
}
