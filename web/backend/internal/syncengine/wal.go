package syncengine

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"way2offer-web/internal/syncproto"
)

var ErrSimulatedCrash = errors.New("simulated crash for WAL test")

type tombstoneRow struct {
	Kind          string `json:"kind"`
	UID           string `json:"uid"`
	DeleteVersion string `json:"deleteVersion"`
	Epoch         int64  `json:"epoch"`
}

type appliedOpRow struct {
	OpID   string `json:"opID"`
	Digest string `json:"digest"`
}

type walFileTarget struct {
	TargetPath  string `json:"targetPath"`
	StagingPath string `json:"stagingPath"`
	BeforeHash  string `json:"beforeHash"`
	AfterHash   string `json:"afterHash"`
}

type walCommitPayload struct {
	Origin              string          `json:"origin"`
	Tx                  Transaction     `json:"tx"`
	PeerUpdate          *PeerState      `json:"peerUpdate,omitempty"`
	EntityRows          []EntityRow     `json:"entityRows"`
	Conflicts           []ConflictRow   `json:"conflicts,omitempty"`
	SupersededConflicts []string        `json:"supersededConflicts,omitempty"`
	Tombstones          []tombstoneRow  `json:"tombstones,omitempty"`
	AppliedOps          []appliedOpRow  `json:"appliedOps"`
	EnqueueLocal        bool            `json:"enqueueLocal"`
	ExtraTargets        []walFileTarget `json:"extraTargets,omitempty"`
}

func fileSHA256(path string) (string, error) {
	raw, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	return syncproto.SHA256Hex(raw), nil
}

func writeStagingFile(stagingPath string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(stagingPath), 0o755); err != nil {
		return err
	}
	f, err := os.OpenFile(stagingPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return err
	}
	if _, err := f.Write(data); err != nil {
		_ = f.Close()
		return err
	}
	if err := f.Sync(); err != nil {
		_ = f.Close()
		return err
	}
	return f.Close()
}

type walFileWrite struct {
	TargetPath string
	BeforeHash string
	AfterBytes []byte
}

func (e *Engine) executeWALCommit(targetPath string, beforeHash string, afterBytes []byte, p walCommitPayload) (Transaction, error) {
	return e.executeWALCommitFiles([]walFileWrite{{TargetPath: targetPath, BeforeHash: beforeHash, AfterBytes: afterBytes}}, p)
}

func (e *Engine) executeWALCommitFiles(files []walFileWrite, p walCommitPayload) (Transaction, error) {
	if len(files) == 0 {
		return e.commitMetadataTx(p.Tx.TxID, p)
	}
	staged := make([]walFileTarget, len(files))
	cleanup := func() {
		for _, s := range staged {
			if s.StagingPath != "" {
				_ = os.Remove(s.StagingPath)
			}
		}
	}
	for i, f := range files {
		sp := filepath.Join(filepath.Dir(f.TargetPath), fmt.Sprintf(".wal-%s-%d.tmp", p.Tx.TxID, i))
		if err := writeStagingFile(sp, f.AfterBytes); err != nil {
			cleanup()
			return p.Tx, fmt.Errorf("write wal staging: %w", err)
		}
		staged[i] = walFileTarget{
			TargetPath:  f.TargetPath,
			StagingPath: sp,
			BeforeHash:  f.BeforeHash,
			AfterHash:   syncproto.SHA256Hex(f.AfterBytes),
		}
	}
	if len(staged) > 1 {
		p.ExtraTargets = staged[1:]
	}
	payloadRaw, err := json.Marshal(p)
	if err != nil {
		cleanup()
		return p.Tx, err
	}
	entry := JournalEntry{
		TxID:        p.Tx.TxID,
		RepoID:      e.repoID,
		Origin:      p.Origin,
		Phase:       "prepared",
		BeforeHash:  staged[0].BeforeHash,
		AfterHash:   staged[0].AfterHash,
		TargetPath:  staged[0].TargetPath,
		StagingPath: staged[0].StagingPath,
		PayloadJSON: string(payloadRaw),
	}
	if err := e.store.UpsertJournal(e.store.db, entry); err != nil {
		cleanup()
		return p.Tx, err
	}
	if e.FailAfterPhase == "prepared" {
		return p.Tx, ErrSimulatedCrash
	}
	for _, s := range staged {
		if err := os.Rename(s.StagingPath, s.TargetPath); err != nil {
			return p.Tx, fmt.Errorf("atomic replace %s: %w", s.TargetPath, err)
		}
	}
	if e.FailAfterPhase == "afterRename" {
		return p.Tx, ErrSimulatedCrash
	}
	if err := e.store.UpdateJournalPhase(e.store.db, entry.TxID, "filesWritten"); err != nil {
		return p.Tx, err
	}
	if e.FailAfterPhase == "filesWritten" {
		return p.Tx, ErrSimulatedCrash
	}
	tx, err := e.commitMetadataTx(entry.TxID, p)
	if err != nil {
		return p.Tx, err
	}
	if e.FailAfterPhase == "committed" {
		return tx, ErrSimulatedCrash
	}
	cleanup()
	_ = e.store.DeleteJournal(e.store.db, entry.TxID)
	return tx, nil
}
