package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"

	"way2offer-web/internal/syncproto"
)

func (e *Engine) packCachePeerDir(peerDev string) string {
	return filepath.Join(filepath.Dir(e.store.dbPath), "pack-cache", filepath.Base(peerDev))
}

func (e *Engine) packCachePath(peerDev, expectedHash string) string {
	return filepath.Join(e.packCachePeerDir(peerDev), expectedHash+".pack")
}

func (e *Engine) readCachedPack(peerDev, expectedHash string) ([]byte, bool) {
	if expectedHash == "" {
		return nil, false
	}
	raw, err := os.ReadFile(e.packCachePath(peerDev, expectedHash))
	if err != nil {
		return nil, false
	}
	if syncproto.SHA256Hex(raw) != expectedHash {
		_ = os.Remove(e.packCachePath(peerDev, expectedHash))
		return nil, false
	}
	return raw, true
}

func (e *Engine) writeCachedPack(peerDev, expectedHash string, raw []byte) {
	if expectedHash == "" || len(raw) == 0 {
		return
	}
	p := e.packCachePath(peerDev, expectedHash)
	if err := writeStagingFile(p+".tmp", raw); err != nil {
		return
	}
	if err := os.Rename(p+".tmp", p); err != nil {
		_ = os.Remove(p + ".tmp")
	}
}

func (e *Engine) fetchPackChain(ctx context.Context, peerDev string, head Head, appliedSeq uint64) ([]Transaction, bool, error) {
	var packs []Pack
	curPath := head.LastPackPath
	expectedHash := head.LastPackHash
	visited := map[string]bool{}

	for curPath != "" {
		if visited[curPath] {
			return nil, false, fmt.Errorf("%w: cycle in pack chain at %s", ErrCorruptedPack, curPath)
		}
		visited[curPath] = true
		raw, cached := e.readCachedPack(peerDev, expectedHash)
		if !cached {
			var err error
			raw, _, err = e.remote.Get(ctx, curPath)
			if errors.Is(err, ErrNotFound) {
				return nil, true, nil // delayed pack arrival; retry next round
			}
			if err != nil {
				return nil, false, fmt.Errorf("fetch pack %s: %w", curPath, err)
			}
			if syncproto.SHA256Hex(raw) != expectedHash {
				return nil, false, fmt.Errorf("%w: pack hash mismatch for %s", ErrCorruptedPack, curPath)
			}
			e.writeCachedPack(peerDev, expectedHash, raw)
		}
		var pk Pack
		if err := json.Unmarshal(raw, &pk); err != nil {
			return nil, false, fmt.Errorf("%w: malformed pack %s: %v", ErrCorruptedPack, curPath, err)
		}
		if pk.Protocol > ProtocolVersion {
			return nil, false, fmt.Errorf("%w: pack %s protocol %d", ErrUpgradeRequired, curPath, pk.Protocol)
		}
		if pk.RepoID != e.repoID || pk.Epoch != e.epoch || pk.DeviceID != peerDev {
			return nil, false, fmt.Errorf("%w: pack identity mismatch %s", ErrCorruptedPack, curPath)
		}
		bodyHash, err := PackBodyHash(pk.Transactions)
		if err != nil || bodyHash != pk.BodyHash {
			return nil, false, fmt.Errorf("%w: pack body hash mismatch %s", ErrCorruptedPack, curPath)
		}
		if len(pk.Transactions) == 0 {
			return nil, false, fmt.Errorf("%w: empty pack %s", ErrCorruptedPack, curPath)
		}
		for i, tx := range pk.Transactions {
			wantSeq := uint64(pk.FirstSeq) + uint64(i)
			if uint64(tx.Seq) != wantSeq || tx.DeviceID != peerDev {
				return nil, false, fmt.Errorf("%w: non-contiguous seq in %s", ErrCorruptedPack, curPath)
			}
		}
		if uint64(pk.Transactions[len(pk.Transactions)-1].Seq) != uint64(pk.LastSeq) {
			return nil, false, fmt.Errorf("%w: lastSeq mismatch in %s", ErrCorruptedPack, curPath)
		}
		packs = append(packs, pk)
		if uint64(pk.FirstSeq) <= appliedSeq+1 {
			break
		}
		curPath = pk.PrevPackPath
		expectedHash = pk.PrevPackHash
	}

	// Reverse packs into ascending seq order and verify contiguous chain across packs.
	var out []Transaction
	var expectSeq uint64 = appliedSeq + 1
	for i := len(packs) - 1; i >= 0; i-- {
		for _, tx := range packs[i].Transactions {
			if uint64(tx.Seq) <= appliedSeq {
				continue
			}
			if uint64(tx.Seq) != expectSeq {
				return nil, false, fmt.Errorf("%w: missing seq gap for %s (want %d got %d)", ErrCorruptedPack, peerDev, expectSeq, tx.Seq)
			}
			out = append(out, tx)
			expectSeq++
		}
	}
	return out, false, nil
}

func (e *Engine) drainReadyRemoteTxs(latestHeadMeta map[string]PeerState) (pulled int, blocked int, err error) {
	e.mu.Lock()
	defer e.mu.Unlock()

	for {
		progress := false
		peers, err := e.store.ListPeers(e.store.db, e.repoID)
		if err != nil {
			return pulled, 0, err
		}
		repo, err := e.store.LoadRepo(e.store.db, e.repoID)
		if err != nil {
			return pulled, 0, err
		}

		peerIDs := make([]string, 0, len(e.pendingRemote))
		for dev := range e.pendingRemote {
			peerIDs = append(peerIDs, dev)
		}
		sort.Strings(peerIDs)

		for _, dev := range peerIDs {
			buf := e.pendingRemote[dev]
			ps := peers[dev]
			ps.RepoID = e.repoID
			ps.DeviceID = dev
			nextSeq := ps.AppliedSeq + 1
			tx, exists := buf[nextSeq]
			if !exists {
				continue
			}
			if !e.depsSatisfied(tx.DependsOn, repo, peers) {
				continue
			}
			if !e.allObjectsCached(tx.Objects) {
				continue // wait for missing objects before advancing peer cursor (T11/T18)
			}
			updatedPeer := ps
			updatedPeer.AppliedSeq = nextSeq
			if meta, ok := latestHeadMeta[dev]; ok {
				updatedPeer.SeenHead = max(updatedPeer.SeenHead, meta.SeenHead)
				if updatedPeer.AppliedSeq == meta.SeenHead {
					updatedPeer.HeadHash = meta.HeadHash
					updatedPeer.ETag = meta.ETag
				} else {
					updatedPeer.ETag = "" // keep uncached until fully caught up
				}
			}
			if _, err := e.applyTxLocked(tx, "remote", &updatedPeer); err != nil {
				return pulled, countPending(e.pendingRemote), err
			}
			delete(buf, nextSeq)
			if len(buf) == 0 {
				delete(e.pendingRemote, dev)
				_ = os.RemoveAll(e.packCachePeerDir(dev))
			}
			pulled++
			progress = true
		}
		if !progress {
			break
		}
	}
	return pulled, countPending(e.pendingRemote), nil
}

func (e *Engine) depsSatisfied(deps map[string]SeqNum, repo RepoBinding, peers map[string]PeerState) bool {
	for depDev, needSeq := range deps {
		if needSeq == 0 {
			continue
		}
		if depDev == e.deviceID {
			if repo.NextSeq-1 < uint64(needSeq) {
				return false
			}
			continue
		}
		if peers[depDev].AppliedSeq < uint64(needSeq) {
			return false
		}
	}
	return true
}

func countPending(m map[string]map[uint64]Transaction) int {
	n := 0
	for _, sub := range m {
		n += len(sub)
	}
	return n
}
