package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"path"
	"sort"
)

// Pull discovers peer heads, verifies pack hash chains, prefetches missing objects,
// enforces causal dependsOn & missing-object barriers, and commits ready transactions contiguously.
func (e *Engine) Pull(ctx context.Context) (pulled int, blocked int, err error) {
	pulled, blocked, _, err = e.pullWithStatsHook(ctx, nil)
	return pulled, blocked, err
}

func (e *Engine) pullWithStats(ctx context.Context) (pulled int, blocked int, downloadedObjs int, err error) {
	return e.pullWithStatsHook(ctx, nil)
}

func (e *Engine) pullWithStatsHook(ctx context.Context, beforeDrain func()) (pulled int, blocked int, downloadedObjs int, err error) {
	if e.remote == nil {
		return 0, 0, 0, fmt.Errorf("syncengine: remote store not configured")
	}
	headsPrefix := fmt.Sprintf("v1/%d/heads/", e.epoch)
	entries, err := e.remote.List(ctx, headsPrefix)
	if err != nil {
		return 0, 0, 0, fmt.Errorf("list heads: %w", err)
	}

	e.mu.Lock()
	peers, err := e.store.ListPeers(e.store.db, e.repoID)
	e.mu.Unlock()
	if err != nil {
		return 0, 0, 0, err
	}

	latestHeadMeta := map[string]PeerState{}
	for _, entry := range entries {
		peerDev := path.Base(entry.Path)
		if peerDev == "" || peerDev == e.deviceID {
			continue
		}
		ps := peers[peerDev]
		ps.RepoID = e.repoID
		ps.DeviceID = peerDev
		if entry.ETag != "" && entry.ETag == ps.ETag && ps.AppliedSeq == ps.SeenHead {
			continue // unchanged peer head -> zero pack fetches
		}
		headBytes, headETag, err := e.remote.GetIfChanged(ctx, entry.Path, ps.ETag)
		if errors.Is(err, ErrNotModified) {
			continue
		}
		if errors.Is(err, ErrNotFound) {
			continue
		}
		if err != nil {
			return 0, 0, downloadedObjs, fmt.Errorf("get head %s: %w", entry.Path, err)
		}
		var head Head
		if err := json.Unmarshal(headBytes, &head); err != nil {
			return 0, 0, downloadedObjs, fmt.Errorf("%w: invalid head %s: %v", ErrCorruptedPack, entry.Path, err)
		}
		if head.Protocol > ProtocolVersion {
			return 0, 0, downloadedObjs, fmt.Errorf("%w: peer %s protocol %d", ErrUpgradeRequired, peerDev, head.Protocol)
		}
		if head.RepoID != e.repoID || head.Epoch != e.epoch || head.DeviceID != peerDev {
			return 0, 0, downloadedObjs, fmt.Errorf("%w: head identity mismatch for %s", ErrCorruptedPack, peerDev)
		}
		headSeq := uint64(head.Seq)
		if headSeq < ps.AppliedSeq {
			return 0, 0, downloadedObjs, fmt.Errorf("%w: peer %s rolled back from %d to %d", ErrPeerForkDetected, peerDev, ps.AppliedSeq, headSeq)
		}
		if headSeq == ps.AppliedSeq {
			if ps.HeadHash != "" && head.LastPackHash != ps.HeadHash {
				return 0, 0, downloadedObjs, fmt.Errorf("%w: peer %s diverged at seq %d", ErrPeerForkDetected, peerDev, headSeq)
			}
			ps.ETag = headETag
			ps.SeenHead = headSeq
			ps.HeadHash = head.LastPackHash
			e.mu.Lock()
			_ = e.store.UpsertPeer(e.store.db, ps)
			e.mu.Unlock()
			continue
		}

		// Backtrack packs from head down to ps.AppliedSeq + 1.
		txs, missingPack, err := e.fetchPackChain(ctx, peerDev, head, ps.AppliedSeq)
		if err != nil {
			return 0, 0, downloadedObjs, err
		}
		if missingPack {
			continue
		}
		e.mu.Lock()
		if e.pendingRemote[peerDev] == nil {
			e.pendingRemote[peerDev] = map[uint64]Transaction{}
		}
		for _, tx := range txs {
			e.pendingRemote[peerDev][uint64(tx.Seq)] = tx
		}
		e.mu.Unlock()
		latestHeadMeta[peerDev] = PeerState{
			RepoID:     e.repoID,
			DeviceID:   peerDev,
			SeenHead:   headSeq,
			AppliedSeq: ps.AppliedSeq,
			HeadHash:   head.LastPackHash,
			ETag:       headETag,
		}
	}

	// Prefetch missing objects for ALL buffered pending transactions (including previously blocked ones!).
	e.mu.Lock()
	var allPending []Transaction
	for _, buf := range e.pendingRemote {
		for _, tx := range buf {
			allPending = append(allPending, tx)
		}
	}
	e.mu.Unlock()
	sort.Slice(allPending, func(i, j int) bool {
		if allPending[i].DeviceID != allPending[j].DeviceID {
			return allPending[i].DeviceID < allPending[j].DeviceID
		}
		return allPending[i].Seq < allPending[j].Seq
	})
	var dlErr error
	if len(allPending) > 0 {
		var dl int
		dl, dlErr = e.prefetchMissingObjects(ctx, allPending)
		downloadedObjs += dl
		if beforeDrain != nil {
			beforeDrain()
		}
	}

	pulled, blocked, err = e.drainReadyRemoteTxs(latestHeadMeta)
	if err == nil && dlErr != nil {
		err = dlErr
	}
	return pulled, blocked, downloadedObjs, err
}
