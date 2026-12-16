package syncengine

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"way2offer-web/internal/syncproto"
)

type SyncResult struct {
	PushedTxs         int
	PulledTxs         int
	PendingBlocked    int
	WorkspaceChanged  bool
	QuickNotesChanged bool
	LibraryChanged    bool
	InterviewChanged  bool
	ObjectsUploaded   int
	ObjectsDownloaded int
}

func interviewDocsDigest(canon map[string]any) string {
	docs, _ := canon["documents"].(map[string]any)
	sub := map[string]any{}
	for rel, v := range docs {
		if isInterviewDocPath(rel) {
			sub[rel] = v
		}
	}
	b, _ := syncproto.CanonicalJSON(sub)
	return syncproto.SHA256Hex(b)
}

// PullWithChangeSummary pulls remote transactions and computes which business scopes changed on disk.
func (e *Engine) PullWithChangeSummary(ctx context.Context) (SyncResult, error) {
	var res SyncResult
	var wsBefore, qnBefore, libBefore, ivBefore string
	pulled, blocked, dlObjs, err := e.pullWithStatsHook(ctx, func() {
		wsBefore, _ = fileSHA256(e.WorkspacePath())
		qnBefore, _ = fileSHA256(e.QuickNotesPath())
		canonBefore, _, libHash, _ := syncproto.CanonicalizeLibraryDir(e.libraryDir)
		libBefore = libHash
		ivBefore = interviewDocsDigest(canonBefore)
	})
	res.PulledTxs = pulled
	res.PendingBlocked = blocked
	res.ObjectsDownloaded = dlObjs
	if pulled > 0 {
		wsAfter, _ := fileSHA256(e.WorkspacePath())
		qnAfter, _ := fileSHA256(e.QuickNotesPath())
		canonAfter, _, libAfter, _ := syncproto.CanonicalizeLibraryDir(e.libraryDir)
		ivAfter := interviewDocsDigest(canonAfter)
		res.WorkspaceChanged = wsAfter != wsBefore
		res.QuickNotesChanged = qnAfter != qnBefore
		res.LibraryChanged = libAfter != libBefore
		res.InterviewChanged = ivAfter != ivBefore
	}
	return res, err
}

// SyncOnce runs one serialized push + pull cycle (never holding the business file lock across network calls).
func (e *Engine) SyncOnce(ctx context.Context) (SyncResult, error) {
	var res SyncResult
	pushed, upObjs, err := e.pushWithStats(ctx)
	res.PushedTxs = pushed
	res.ObjectsUploaded = upObjs
	if err != nil {
		return res, err
	}
	pullRes, err := e.PullWithChangeSummary(ctx)
	res.PulledTxs = pullRes.PulledTxs
	res.PendingBlocked = pullRes.PendingBlocked
	res.ObjectsDownloaded = pullRes.ObjectsDownloaded
	res.WorkspaceChanged = pullRes.WorkspaceChanged
	res.QuickNotesChanged = pullRes.QuickNotesChanged
	res.LibraryChanged = pullRes.LibraryChanged
	res.InterviewChanged = pullRes.InterviewChanged
	return res, err
}

// Push batches pending outbox transactions into immutable packs and conditionally publishes heads/<deviceID>.
func (e *Engine) Push(ctx context.Context) (int, error) {
	pushed, _, err := e.pushWithStats(ctx)
	return pushed, err
}

func (e *Engine) pushWithStats(ctx context.Context) (int, int, error) {
	if e.remote == nil {
		return 0, 0, fmt.Errorf("syncengine: remote store not configured")
	}
	totalPushed := 0
	totalObjs := 0
	for {
		e.mu.Lock()
		repo, err := e.store.LoadRepo(e.store.db, e.repoID)
		if err != nil {
			e.mu.Unlock()
			return totalPushed, totalObjs, err
		}
		entries, err := e.store.ListUnpublishedOutbox(e.repoID, e.deviceID)
		e.mu.Unlock()
		if err != nil {
			return totalPushed, totalObjs, err
		}
		if len(entries) == 0 {
			return totalPushed, totalObjs, nil
		}
		if len(entries) > e.maxBatch {
			entries = entries[:e.maxBatch]
		}

		txs := make([]Transaction, len(entries))
		for i, ent := range entries {
			if err := json.Unmarshal([]byte(ent.PayloadJSON), &txs[i]); err != nil {
				return totalPushed, totalObjs, fmt.Errorf("corrupt outbox tx seq=%d: %w", ent.Seq, err)
			}
		}
		batchLen := 1
		if len(txs[0].Objects) == 0 {
			for batchLen < len(txs) && len(txs[batchLen].Objects) == 0 {
				batchLen++
			}
		} else {
			seenBatchObjs := map[string]bool{}
			for _, id := range txs[0].Objects {
				if id != "" {
					seenBatchObjs[id] = true
				}
			}
			for batchLen < len(txs) {
				extra := 0
				for _, id := range txs[batchLen].Objects {
					if id != "" && !seenBatchObjs[id] {
						extra++
					}
				}
				if len(seenBatchObjs)+extra > maxObjectsPerLibraryTx {
					break
				}
				for _, id := range txs[batchLen].Objects {
					if id != "" {
						seenBatchObjs[id] = true
					}
				}
				batchLen++
			}
		}
		entries = entries[:batchLen]
		txs = txs[:batchLen]
		upCount, err := e.uploadMissingObjects(ctx, txs)
		totalObjs += upCount
		if err != nil {
			return totalPushed, totalObjs, err
		}

		firstSeq := uint64(txs[0].Seq)
		lastSeq := uint64(txs[len(txs)-1].Seq)
		bodyHash, err := PackBodyHash(txs)
		if err != nil {
			return totalPushed, totalObjs, err
		}
		pack := Pack{
			Protocol:     ProtocolVersion,
			RepoID:       e.repoID,
			Epoch:        e.epoch,
			DeviceID:     e.deviceID,
			FirstSeq:     SeqNum(firstSeq),
			LastSeq:      SeqNum(lastSeq),
			PrevPackPath: repo.LastPackPath,
			PrevPackHash: repo.LastPackHash,
			BodyHash:     bodyHash,
			Transactions: txs,
		}
		packBytes, err := json.Marshal(pack)
		if err != nil {
			return totalPushed, totalObjs, err
		}
		packHash := syncproto.SHA256Hex(packBytes)
		packPath := formatPackPath(e.epoch, e.deviceID, firstSeq, lastSeq, bodyHash)

		if _, err := e.remote.PutImmutable(ctx, packPath, packBytes); err != nil {
			return totalPushed, totalObjs, fmt.Errorf("upload pack %s: %w", packPath, err)
		}

		head := Head{
			Protocol:     ProtocolVersion,
			RepoID:       e.repoID,
			Epoch:        e.epoch,
			DeviceID:     e.deviceID,
			Seq:          SeqNum(lastSeq),
			LastPackPath: packPath,
			LastPackHash: packHash,
			PrevHeadHash: repo.LastHeadHash,
			UpdatedAtMs:  time.Now().UTC().UnixMilli(),
		}
		headBytes, err := json.Marshal(head)
		if err != nil {
			return totalPushed, totalObjs, err
		}
		headPath := formatHeadPath(e.epoch, e.deviceID)
		_, putErr := e.remote.PutConditional(ctx, headPath, headBytes, repo.LastHeadHash)
		if putErr != nil {
			readBytes, readETag, readErr := e.remote.Get(ctx, headPath)
			if readErr == nil {
				var remoteHead Head
				if json.Unmarshal(readBytes, &remoteHead) == nil {
					if uint64(remoteHead.Seq) == lastSeq && remoteHead.LastPackHash == packHash {
						putErr = nil
						_ = readETag
					} else if errors.Is(putErr, ErrPreconditionFailed) {
						return totalPushed, totalObjs, fmt.Errorf("%w: local prev=%s remote seq=%d hash=%s", ErrDeviceForkDetected, repo.LastHeadHash, remoteHead.Seq, remoteHead.LastPackHash)
					}
				}
			}
			if putErr != nil {
				return totalPushed, totalObjs, fmt.Errorf("publish head %s: %w", headPath, putErr)
			}
		}

		rbBytes, rbETag, err := e.remote.Get(ctx, headPath)
		if err != nil {
			return totalPushed, totalObjs, fmt.Errorf("read-back head %s: %w", headPath, err)
		}
		var confirmed Head
		if err := json.Unmarshal(rbBytes, &confirmed); err != nil {
			return totalPushed, totalObjs, fmt.Errorf("invalid read-back head: %w", err)
		}
		if uint64(confirmed.Seq) < lastSeq || confirmed.LastPackHash != packHash {
			return totalPushed, totalObjs, fmt.Errorf("%w: read-back mismatch seq=%d hash=%s", ErrDeviceForkDetected, confirmed.Seq, confirmed.LastPackHash)
		}

		if err := e.markBatchPublished(entries, packPath, packHash, rbETag, firstSeq, lastSeq); err != nil {
			return totalPushed, totalObjs, err
		}
		totalPushed += len(entries)
	}
}

func (e *Engine) markBatchPublished(entries []OutboxEntry, packPath, packHash, headETag string, firstSeq, lastSeq uint64) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	sqlTx, err := e.store.db.Begin()
	if err != nil {
		return err
	}
	defer func() { _ = sqlTx.Rollback() }()
	if err := e.store.MarkOutboxState(sqlTx, e.deviceID, firstSeq, lastSeq, "published", packPath); err != nil {
		return err
	}
	if err := e.store.UpdateRepoHead(sqlTx, e.repoID, packPath, packHash, headETag); err != nil {
		return err
	}
	for _, ent := range entries {
		if err := e.store.DeleteJournal(sqlTx, ent.TxID); err != nil {
			return err
		}
	}
	return sqlTx.Commit()
}
