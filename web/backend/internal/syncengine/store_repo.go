package syncengine

import (
	"database/sql"
	"errors"
	"fmt"
)

type sqlRunner interface {
	Exec(query string, args ...any) (sql.Result, error)
	Query(query string, args ...any) (*sql.Rows, error)
	QueryRow(query string, args ...any) *sql.Row
}

type RepoBinding struct {
	RepoID         string
	Epoch          int64
	Protocol       int
	ActiveSnapshot string
	DeviceID       string
	NextSeq        uint64
	LastPackPath   string
	LastPackHash   string
	LastHeadHash   string
}

type PeerState struct {
	RepoID     string
	DeviceID   string
	SeenHead   uint64
	AppliedSeq uint64
	HeadHash   string
	ETag       string
}

type JournalEntry struct {
	TxID        string
	RepoID      string
	Origin      string // "local" | "remote"
	Phase       string // "prepared" | "filesWritten" | "committed" | "published" | "aborted"
	BeforeHash  string
	AfterHash   string
	TargetPath  string
	StagingPath string
	PayloadJSON string
}

type OutboxEntry struct {
	RepoID      string
	DeviceID    string
	Seq         uint64
	TxID        string
	PayloadRef  string
	PayloadJSON string
	State       string // "pending" | "packed" | "published"
	Attempt     int
	RetryAt     int64
}

func (s *SyncStore) InitOrLoadRepo(repoID, deviceID string, epoch int64, protocol int) (RepoBinding, error) {
	var b RepoBinding
	err := s.db.QueryRow(
		`SELECT repo_id, epoch, protocol, active_snapshot, device_id, next_seq, last_pack_path, last_pack_hash, last_head_hash FROM repositories WHERE repo_id = ?`,
		repoID,
	).Scan(&b.RepoID, &b.Epoch, &b.Protocol, &b.ActiveSnapshot, &b.DeviceID, &b.NextSeq, &b.LastPackPath, &b.LastPackHash, &b.LastHeadHash)
	if err == nil {
		return b, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return b, err
	}
	_, err = s.db.Exec(
		`INSERT INTO repositories (repo_id, epoch, protocol, active_snapshot, device_id, next_seq) VALUES (?, ?, ?, '', ?, 1)`,
		repoID, epoch, protocol, deviceID,
	)
	if err != nil {
		return b, err
	}
	return RepoBinding{RepoID: repoID, Epoch: epoch, Protocol: protocol, DeviceID: deviceID, NextSeq: 1}, nil
}

func (s *SyncStore) LoadRepo(q sqlRunner, repoID string) (RepoBinding, error) {
	var b RepoBinding
	err := q.QueryRow(
		`SELECT repo_id, epoch, protocol, active_snapshot, device_id, next_seq, last_pack_path, last_pack_hash, last_head_hash FROM repositories WHERE repo_id = ?`,
		repoID,
	).Scan(&b.RepoID, &b.Epoch, &b.Protocol, &b.ActiveSnapshot, &b.DeviceID, &b.NextSeq, &b.LastPackPath, &b.LastPackHash, &b.LastHeadHash)
	return b, err
}

func (s *SyncStore) UpdateRepoHead(q sqlRunner, repoID, lastPackPath, lastPackHash, lastHeadHash string) error {
	_, err := q.Exec(
		`UPDATE repositories SET last_pack_path = ?, last_pack_hash = ?, last_head_hash = ? WHERE repo_id = ?`,
		lastPackPath, lastPackHash, lastHeadHash, repoID,
	)
	return err
}

func (s *SyncStore) UpdateRepoSnapshot(q sqlRunner, repoID, snapshotID string) error {
	_, err := q.Exec(`UPDATE repositories SET active_snapshot = ? WHERE repo_id = ?`, snapshotID, repoID)
	return err
}

func (s *SyncStore) AllocateNextSeq(q sqlRunner, repoID string) (uint64, error) {
	var seq uint64
	if err := q.QueryRow(`SELECT next_seq FROM repositories WHERE repo_id = ?`, repoID).Scan(&seq); err != nil {
		return 0, err
	}
	if _, err := q.Exec(`UPDATE repositories SET next_seq = ? WHERE repo_id = ?`, seq+1, repoID); err != nil {
		return 0, err
	}
	return seq, nil
}

func (s *SyncStore) ListPeers(q sqlRunner, repoID string) (map[string]PeerState, error) {
	rows, err := q.Query(`SELECT repo_id, device_id, seen_head, applied_seq, head_hash, etag FROM peers WHERE repo_id = ?`, repoID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]PeerState{}
	for rows.Next() {
		var p PeerState
		if err := rows.Scan(&p.RepoID, &p.DeviceID, &p.SeenHead, &p.AppliedSeq, &p.HeadHash, &p.ETag); err != nil {
			return nil, err
		}
		out[p.DeviceID] = p
	}
	return out, rows.Err()
}

func (s *SyncStore) UpsertPeer(q sqlRunner, p PeerState) error {
	_, err := q.Exec(`
		INSERT INTO peers (repo_id, device_id, seen_head, applied_seq, head_hash, etag)
		VALUES (?, ?, ?, ?, ?, ?)
		ON CONFLICT(repo_id, device_id) DO UPDATE SET
			seen_head = excluded.seen_head,
			applied_seq = excluded.applied_seq,
			head_hash = excluded.head_hash,
			etag = excluded.etag`,
		p.RepoID, p.DeviceID, p.SeenHead, p.AppliedSeq, p.HeadHash, p.ETag,
	)
	return err
}

// CheckApplied checks whether opID was already applied; returns (true, nil) if exact duplicate,
// or ErrOpDigestMismatch if the same opID carries a different digest.
func (s *SyncStore) CheckApplied(q sqlRunner, repoID, opID, digest string) (bool, error) {
	var existing string
	err := q.QueryRow(`SELECT digest FROM applied WHERE repo_id = ? AND op_id = ?`, repoID, opID).Scan(&existing)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if existing != digest {
		return false, fmt.Errorf("%w: opID=%s existing=%s incoming=%s", ErrOpDigestMismatch, opID, existing, digest)
	}
	return true, nil
}

func (s *SyncStore) RecordApplied(q sqlRunner, repoID, opID, txID, digest string) error {
	_, err := q.Exec(`INSERT OR IGNORE INTO applied (repo_id, op_id, tx_id, digest) VALUES (?, ?, ?, ?)`, repoID, opID, txID, digest)
	return err
}
