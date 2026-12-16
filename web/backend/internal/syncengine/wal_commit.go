package syncengine

import (
	"encoding/json"
	"fmt"
	"os"
)

func (e *Engine) commitMetadataTx(txID string, p walCommitPayload) (Transaction, error) {
	sqlTx, err := e.store.db.Begin()
	if err != nil {
		return p.Tx, err
	}
	defer func() { _ = sqlTx.Rollback() }()

	// Idempotent guard: check every opID against applied table.
	for _, op := range p.AppliedOps {
		already, err := e.store.CheckApplied(sqlTx, e.repoID, op.OpID, op.Digest)
		if err != nil {
			return p.Tx, err
		}
		if !already {
			if err := e.store.RecordApplied(sqlTx, e.repoID, op.OpID, txID, op.Digest); err != nil {
				return p.Tx, err
			}
		}
	}
	// Allocate contiguous seq before writing entities/tombstones so ledger origins carry real seq.
	if p.EnqueueLocal {
		var existingSeq uint64
		err := sqlTx.QueryRow(`SELECT seq FROM outbox WHERE repo_id = ? AND tx_id = ?`, e.repoID, txID).Scan(&existingSeq)
		if err != nil {
			seq, err := e.store.AllocateNextSeq(sqlTx, e.repoID)
			if err != nil {
				return p.Tx, err
			}
			p.Tx.Seq = SeqNum(seq)
			stampLocalSeqOnPayload(&p, e.deviceID, seq)
			txBytes, err := json.Marshal(p.Tx)
			if err != nil {
				return p.Tx, err
			}
			if err := e.store.EnqueueOutbox(sqlTx, OutboxEntry{
				RepoID:      e.repoID,
				DeviceID:    e.deviceID,
				Seq:         seq,
				TxID:        txID,
				PayloadJSON: string(txBytes),
				State:       "pending",
			}); err != nil {
				return p.Tx, err
			}
		} else {
			p.Tx.Seq = SeqNum(existingSeq)
			stampLocalSeqOnPayload(&p, e.deviceID, existingSeq)
		}
	}
	for _, row := range p.EntityRows {
		if err := e.store.PutEntity(sqlTx, row); err != nil {
			return p.Tx, err
		}
	}
	for _, c := range p.Conflicts {
		if err := e.store.UpsertConflict(sqlTx, c); err != nil {
			return p.Tx, err
		}
	}
	for _, cid := range p.SupersededConflicts {
		if _, err := sqlTx.Exec(
			`UPDATE conflicts SET resolution = '{"superseded":true}' WHERE repo_id = ? AND conflict_id = ? AND resolution = ''`,
			e.repoID, cid,
		); err != nil {
			return p.Tx, err
		}
	}
	for _, ts := range p.Tombstones {
		if err := e.store.PutTombstone(sqlTx, e.repoID, ts.Kind, ts.UID, ts.DeleteVersion, ts.Epoch); err != nil {
			return p.Tx, err
		}
	}
	if p.PeerUpdate != nil {
		if err := e.store.UpsertPeer(sqlTx, *p.PeerUpdate); err != nil {
			return p.Tx, err
		}
	}
	if p.Origin == "remote" {
		if err := e.store.DeleteJournal(sqlTx, txID); err != nil {
			return p.Tx, err
		}
	} else {
		if err := e.store.UpdateJournalPhase(sqlTx, txID, "committed"); err != nil {
			return p.Tx, err
		}
	}
	if err := sqlTx.Commit(); err != nil {
		return p.Tx, err
	}
	return p.Tx, nil
}

// Recover replays or rolls back any incomplete WAL journal entries after a crash.
func (e *Engine) Recover() error {
	e.mu.Lock()
	defer e.mu.Unlock()
	entries, err := e.store.ListIncompleteJournals(e.repoID)
	if err != nil {
		return err
	}
	for _, j := range entries {
		var p walCommitPayload
		if err := json.Unmarshal([]byte(j.PayloadJSON), &p); err != nil {
			return fmt.Errorf("corrupt journal payload %s: %w", j.TxID, err)
		}
		allTargets := append([]walFileTarget{{
			TargetPath: j.TargetPath, StagingPath: j.StagingPath, BeforeHash: j.BeforeHash, AfterHash: j.AfterHash,
		}}, p.ExtraTargets...)
		cleanupStages := func() {
			for _, t := range allTargets {
				if t.StagingPath != "" {
					_ = os.Remove(t.StagingPath)
				}
			}
		}
		switch j.Phase {
		case "prepared":
			allBefore, anyAfter := true, false
			for _, t := range allTargets {
				curHash, err := fileSHA256(t.TargetPath)
				if err != nil {
					return err
				}
				if curHash == t.AfterHash {
					allBefore = false
					anyAfter = true
				} else if curHash != t.BeforeHash {
					if raw, rerr := os.ReadFile(t.TargetPath); rerr == nil {
						_ = os.WriteFile(t.TargetPath+".external-recovery-"+j.TxID, raw, 0o644)
					}
					return fmt.Errorf("%w: tx=%s expected before=%s or after=%s, got=%s", ErrExternalConflictRecovery, j.TxID, t.BeforeHash, t.AfterHash, curHash)
				}
			}
			if allBefore {
				cleanupStages()
				if err := e.store.DeleteJournal(e.store.db, j.TxID); err != nil {
					return err
				}
			} else if anyAfter {
				// Complete any remaining staged renames in the multi-file group before committing metadata.
				for _, t := range allTargets {
					curHash, _ := fileSHA256(t.TargetPath)
					if curHash != t.AfterHash {
						if err := os.Rename(t.StagingPath, t.TargetPath); err != nil {
							return fmt.Errorf("replay rename %s: %w", t.TargetPath, err)
						}
					}
				}
				if err := e.store.UpdateJournalPhase(e.store.db, j.TxID, "filesWritten"); err != nil {
					return err
				}
				if _, err := e.commitMetadataTx(j.TxID, p); err != nil {
					return err
				}
				cleanupStages()
				_ = e.store.DeleteJournal(e.store.db, j.TxID)
			}
		case "filesWritten":
			for _, t := range allTargets {
				curHash, err := fileSHA256(t.TargetPath)
				if err != nil {
					return err
				}
				if curHash != t.AfterHash {
					if raw, rerr := os.ReadFile(t.TargetPath); rerr == nil {
						_ = os.WriteFile(t.TargetPath+".external-recovery-"+j.TxID, raw, 0o644)
					}
					return fmt.Errorf("%w: tx=%s filesWritten hash mismatch", ErrExternalConflictRecovery, j.TxID)
				}
			}
			if _, err := e.commitMetadataTx(j.TxID, p); err != nil {
				return err
			}
			cleanupStages()
			_ = e.store.DeleteJournal(e.store.db, j.TxID)
		case "committed":
			cleanupStages()
			_ = e.store.DeleteJournal(e.store.db, j.TxID)
		}
	}
	_ = e.store.PruneFinishedJournals()
	return nil
}
