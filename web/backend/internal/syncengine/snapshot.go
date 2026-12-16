package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

type SnapshotIndex struct {
	Protocol int      `json:"protocol"`
	RepoID   string   `json:"repoID"`
	Epoch    int64    `json:"epoch"`
	LatestID string   `json:"latestID"`
	History  []string `json:"history"` // newest first; retains >= 2 verified snapshots for fallback
}

type SnapshotManifest struct {
	Protocol            int               `json:"protocol"`
	RepoID              string            `json:"repoID"`
	Epoch               int64             `json:"epoch"`
	SnapshotID          string            `json:"snapshotID"`
	PrevSnapshotID      string            `json:"prevSnapshotID,omitempty"`
	CreatedAtMs         int64             `json:"createdAtMs"`
	CreatorDevice       string            `json:"creatorDevice"`
	CoveredVector       map[string]SeqNum `json:"coveredVector"`
	WorkspaceShard      string            `json:"workspaceShard,omitempty"`
	WorkspaceHash       string            `json:"workspaceHash,omitempty"`
	QuickNotesShard     string            `json:"quickNotesShard,omitempty"`
	QuickNotesHash      string            `json:"quickNotesHash,omitempty"`
	LibraryDocsShard    string            `json:"libraryDocsShard,omitempty"`
	LibraryDigest       string            `json:"libraryDigest,omitempty"`
	EntityBuckets       map[string]string `json:"entityBuckets"`
	EntityBucketHashes  map[string]string `json:"entityBucketHashes"`
	Objects             []string          `json:"objects"`
	ObjectPaths         map[string]string `json:"objectPaths,omitempty"` // relPath -> objectID
	Tombstones          []tombstoneRow    `json:"tombstones,omitempty"`
	UnresolvedConflicts []ConflictRow     `json:"unresolvedConflicts,omitempty"`
	Counts              map[string]int    `json:"counts"`
}

func snapshotIndexPath(epoch int64) string {
	return fmt.Sprintf("v1/%d/snapshots/index.json", epoch)
}

func snapshotManifestPath(epoch int64, snapID string) string {
	return fmt.Sprintf("v1/%d/snapshots/%s.json", epoch, snapID)
}

func snapshotBucketPath(epoch int64, sha string) string {
	return fmt.Sprintf("v1/%d/snapshots/buckets/%s.json", epoch, sha)
}

// CreateSnapshot publishes a verified, content-addressed, encrypted snapshot (Section 9.2).
// Never deletes old packs/objects (v1 auto-GC is OFF); retains previous snapshots for fallback.
func (e *Engine) CreateSnapshot(ctx context.Context) (SnapshotManifest, int, error) {
	if e.remote == nil {
		return SnapshotManifest{}, 0, fmt.Errorf("syncengine: remote store not configured")
	}
	// Ensure all local outbox operations covered by this snapshot are published first.
	if _, err := e.Push(ctx); err != nil {
		return SnapshotManifest{}, 0, fmt.Errorf("push before snapshot: %w", err)
	}

	e.mu.Lock()
	vec, err := e.KnownVector()
	if err != nil {
		e.mu.Unlock()
		return SnapshotManifest{}, 0, err
	}
	entities, err := e.store.ListAllEntities(e.store.db, e.repoID)
	if err != nil {
		e.mu.Unlock()
		return SnapshotManifest{}, 0, err
	}
	tombs, err := e.store.ListAllTombstones(e.store.db, e.repoID)
	if err != nil {
		e.mu.Unlock()
		return SnapshotManifest{}, 0, err
	}
	conflicts, err := e.store.ListConflicts(e.repoID, true)
	if err != nil {
		e.mu.Unlock()
		return SnapshotManifest{}, 0, err
	}
	e.mu.Unlock()

	man := SnapshotManifest{
		Protocol:            ProtocolVersion,
		RepoID:              e.repoID,
		Epoch:               e.epoch,
		SnapshotID:          fmt.Sprintf("snap-%d-%s", time.Now().UTC().UnixMilli(), strings.ToLower(quota.NewUUID())[:8]),
		CreatedAtMs:         time.Now().UTC().UnixMilli(),
		CreatorDevice:       e.deviceID,
		CoveredVector:       vec,
		EntityBuckets:       map[string]string{},
		EntityBucketHashes:  map[string]string{},
		ObjectPaths:         map[string]string{},
		Tombstones:          tombs,
		UnresolvedConflicts: conflicts,
		Counts:              map[string]int{},
	}

	putShard := func(raw []byte) (string, string, error) {
		h := syncproto.SHA256Hex(raw)
		p := snapshotBucketPath(e.epoch, h)
		if _, err := e.remote.PutImmutable(ctx, p, raw); err != nil && !errors.Is(err, ErrPreconditionFailed) {
			return "", "", err
		}
		return p, h, nil
	}

	if wsRaw, rerr := os.ReadFile(e.WorkspacePath()); rerr == nil && len(wsRaw) > 0 {
		if wsMap, wsCanon, wsHash, cerr := syncproto.CanonicalizeWorkspace(wsRaw); cerr == nil {
			if p, h, perr := putShard(wsCanon); perr != nil {
				return SnapshotManifest{}, 0, perr
			} else {
				man.WorkspaceShard, man.WorkspaceHash = p, h
			}
			_ = wsHash
			man.Counts["tasks"] = countCanonicalTasks(wsMap)
		}
	}
	if qnRaw, rerr := os.ReadFile(e.QuickNotesPath()); rerr == nil && len(qnRaw) > 0 {
		if qnMap, qnCanon, _, cerr := syncproto.CanonicalizeQuickNotes(qnRaw); cerr == nil {
			if p, h, perr := putShard(qnCanon); perr != nil {
				return SnapshotManifest{}, 0, perr
			} else {
				man.QuickNotesShard, man.QuickNotesHash = p, h
			}
			if notes, ok := qnMap["notes"].([]any); ok {
				man.Counts["notes"] = len(notes)
			}
		}
	}
	var objIDs []string
	seenObj := map[string]bool{}
	if _, statErr := os.Stat(e.libraryDir); statErr == nil {
		if libMap, _, libHash, cerr := syncproto.CanonicalizeLibraryDir(e.libraryDir); cerr == nil {
			man.LibraryDigest = libHash
			docs, _ := libMap["documents"].(map[string]any)
			if docBytes, derr := syncproto.CanonicalJSON(docs); derr == nil {
				if p, _, perr := putShard(docBytes); perr != nil {
					return SnapshotManifest{}, 0, perr
				} else {
					man.LibraryDocsShard = p
				}
			}
			if bank, ok := docs["data/bank.json"].(map[string]any); ok {
				if qs, ok := bank["questions"].([]any); ok {
					man.Counts["questions"] = len(qs)
				}
			}
			sessCount := 0
			for rel := range docs {
				if strings.HasPrefix(rel, "练习记录/sessions/") || strings.HasPrefix(rel, "练习记录/free_sessions/") {
					sessCount++
				}
			}
			man.Counts["sessions"] = sessCount
			blobs, _ := libMap["blobs"].(map[string]any)
			man.Counts["files"] = len(blobs)
			for rel := range blobs {
				absPath, perr := e.libraryFileAbsPath(rel)
				if perr != nil {
					continue
				}
				plain, rerr := os.ReadFile(absPath)
				if rerr != nil {
					continue
				}
				oid, _, serr := e.stageObjectBytes(plain)
				if serr != nil {
					return SnapshotManifest{}, 0, serr
				}
				man.ObjectPaths[rel] = oid
				if !seenObj[oid] {
					seenObj[oid] = true
					objIDs = append(objIDs, oid)
				}
			}
		}
	}
	sort.Strings(objIDs)
	man.Objects = objIDs
	upObjs, err := e.uploadMissingObjects(ctx, []Transaction{{Objects: objIDs}})
	if err != nil {
		return SnapshotManifest{}, upObjs, fmt.Errorf("upload snapshot objects: %w", err)
	}

	// Bucket entities by kind so untouched entity groups reuse immutable shards!
	byKind := map[string][]EntityRow{}
	for _, er := range entities {
		byKind[er.Kind] = append(byKind[er.Kind], er)
	}
	kinds := make([]string, 0, len(byKind))
	for k := range byKind {
		kinds = append(kinds, k)
	}
	sort.Strings(kinds)
	for _, k := range kinds {
		b, _ := json.Marshal(byKind[k])
		p, h, perr := putShard(b)
		if perr != nil {
			return SnapshotManifest{}, upObjs, perr
		}
		man.EntityBuckets[k] = p
		man.EntityBucketHashes[k] = h
	}

	// Read existing snapshot index to chain PrevSnapshotID & preserve >= 2 valid snapshots.
	idxPath := snapshotIndexPath(e.epoch)
	var prevIdx SnapshotIndex
	prevETag := ""
	if raw, etag, gerr := e.remote.Get(ctx, idxPath); gerr == nil {
		if json.Unmarshal(raw, &prevIdx) == nil && prevIdx.LatestID != "" {
			man.PrevSnapshotID = prevIdx.LatestID
			prevETag = etag
		}
	}

	manBytes, err := json.Marshal(man)
	if err != nil {
		return SnapshotManifest{}, upObjs, err
	}
	if _, err := e.remote.PutImmutable(ctx, snapshotManifestPath(e.epoch, man.SnapshotID), manBytes); err != nil {
		return SnapshotManifest{}, upObjs, fmt.Errorf("put snapshot manifest: %w", err)
	}
	history := []string{man.SnapshotID}
	for _, old := range prevIdx.History {
		if old != "" && old != man.SnapshotID && len(history) < 5 {
			history = append(history, old)
		}
	}
	newIdx := SnapshotIndex{
		Protocol: ProtocolVersion, RepoID: e.repoID, Epoch: e.epoch,
		LatestID: man.SnapshotID, History: history,
	}
	idxBytes, _ := json.Marshal(newIdx)
	if _, err := e.remote.PutConditional(ctx, idxPath, idxBytes, prevETag); err != nil {
		return SnapshotManifest{}, upObjs, fmt.Errorf("publish snapshot index: %w", err)
	}
	e.mu.Lock()
	_ = e.store.UpdateRepoSnapshot(e.store.db, e.repoID, man.SnapshotID)
	e.mu.Unlock()
	return man, upObjs, nil
}

func countCanonicalTasks(wsMap map[string]any) int {
	if goals, ok := wsMap["goals"].([]any); ok && len(goals) > 0 {
		total := 0
		for _, g := range goals {
			if gm, ok := g.(map[string]any); ok {
				if gw, ok := gm["workspace"].(map[string]any); ok {
					if ts, ok := gw["tasks"].([]any); ok {
						total += len(ts)
					}
				}
			}
		}
		if total > 0 {
			return total
		}
	}
	if tasks, ok := wsMap["tasks"].([]any); ok {
		return len(tasks)
	}
	return 0
}
