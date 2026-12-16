package syncengine

import (
	"database/sql"
	"errors"

	"way2offer-web/internal/syncproto"
)

type EntityRow struct {
	RepoID        string
	Kind          string
	UID           string
	LocalID       string
	BaseHash      string
	BaseValue     string
	FieldVersions string
}

type ConflictRow struct {
	ConflictID     string `json:"conflictID"`
	RepoID         string `json:"repoID"`
	UID            string `json:"uid"`
	Base           string `json:"base"`
	Variants       string `json:"variants"`
	VariantsDigest string `json:"variantsDigest,omitempty"`
	Resolution     string `json:"resolution"`
}

func (s *SyncStore) GetEntity(q sqlRunner, repoID, kind, uid string) (EntityRow, bool, error) {
	var e EntityRow
	err := q.QueryRow(
		`SELECT repo_id, kind, uid, local_id, base_hash, base_value, field_versions FROM entities WHERE repo_id = ? AND kind = ? AND uid = ?`,
		repoID, kind, uid,
	).Scan(&e.RepoID, &e.Kind, &e.UID, &e.LocalID, &e.BaseHash, &e.BaseValue, &e.FieldVersions)
	if errors.Is(err, sql.ErrNoRows) {
		return e, false, nil
	}
	return e, err == nil, err
}

func (s *SyncStore) PutEntity(q sqlRunner, e EntityRow) error {
	_, err := q.Exec(`
		INSERT INTO entities (repo_id, kind, uid, local_id, base_hash, base_value, field_versions)
		VALUES (?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT(repo_id, kind, uid) DO UPDATE SET
			local_id = excluded.local_id,
			base_hash = excluded.base_hash,
			base_value = excluded.base_value,
			field_versions = excluded.field_versions`,
		e.RepoID, e.Kind, e.UID, e.LocalID, e.BaseHash, e.BaseValue, e.FieldVersions,
	)
	return err
}

func (s *SyncStore) ListEntitiesByKind(q sqlRunner, repoID, kind string) ([]EntityRow, error) {
	rows, err := q.Query(
		`SELECT repo_id, kind, uid, local_id, base_hash, base_value, field_versions FROM entities WHERE repo_id = ? AND kind = ? ORDER BY uid ASC`,
		repoID, kind,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []EntityRow
	for rows.Next() {
		var e EntityRow
		if err := rows.Scan(&e.RepoID, &e.Kind, &e.UID, &e.LocalID, &e.BaseHash, &e.BaseValue, &e.FieldVersions); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

func (s *SyncStore) UpsertJournal(q sqlRunner, j JournalEntry) error {
	_, err := q.Exec(`
		INSERT INTO journal (tx_id, repo_id, origin, phase, before_hash, after_hash, target_path, staging_path, payload_json)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT(tx_id) DO UPDATE SET phase = excluded.phase, after_hash = excluded.after_hash, payload_json = excluded.payload_json`,
		j.TxID, j.RepoID, j.Origin, j.Phase, j.BeforeHash, j.AfterHash, j.TargetPath, j.StagingPath, j.PayloadJSON,
	)
	return err
}

func (s *SyncStore) UpdateJournalPhase(q sqlRunner, txID, phase string) error {
	_, err := q.Exec(`UPDATE journal SET phase = ? WHERE tx_id = ?`, phase, txID)
	return err
}

func (s *SyncStore) DeleteJournal(q sqlRunner, txID string) error {
	_, err := q.Exec(`DELETE FROM journal WHERE tx_id = ?`, txID)
	return err
}

func (s *SyncStore) PruneFinishedJournals() error {
	_, err := s.db.Exec(`DELETE FROM journal WHERE phase IN ('done', 'aborted', 'published')`)
	return err
}

func (s *SyncStore) ListIncompleteJournals(repoID string) ([]JournalEntry, error) {
	rows, err := s.db.Query(
		`SELECT tx_id, repo_id, origin, phase, before_hash, after_hash, target_path, staging_path, payload_json
		 FROM journal WHERE repo_id = ? AND phase IN ('prepared', 'filesWritten', 'committed') ORDER BY rowid ASC`,
		repoID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []JournalEntry
	for rows.Next() {
		var j JournalEntry
		if err := rows.Scan(&j.TxID, &j.RepoID, &j.Origin, &j.Phase, &j.BeforeHash, &j.AfterHash, &j.TargetPath, &j.StagingPath, &j.PayloadJSON); err != nil {
			return nil, err
		}
		out = append(out, j)
	}
	return out, rows.Err()
}

func (s *SyncStore) EnqueueOutbox(q sqlRunner, o OutboxEntry) error {
	_, err := q.Exec(`
		INSERT OR REPLACE INTO outbox (repo_id, device_id, seq, tx_id, payload_ref, payload_json, state, attempt, retry_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		o.RepoID, o.DeviceID, o.Seq, o.TxID, o.PayloadRef, o.PayloadJSON, o.State, o.Attempt, o.RetryAt,
	)
	return err
}

func (s *SyncStore) ListUnpublishedOutbox(repoID, deviceID string) ([]OutboxEntry, error) {
	rows, err := s.db.Query(
		`SELECT repo_id, device_id, seq, tx_id, payload_ref, payload_json, state, attempt, retry_at
		 FROM outbox WHERE repo_id = ? AND device_id = ? AND state != 'published' ORDER BY seq ASC`,
		repoID, deviceID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []OutboxEntry
	for rows.Next() {
		var o OutboxEntry
		if err := rows.Scan(&o.RepoID, &o.DeviceID, &o.Seq, &o.TxID, &o.PayloadRef, &o.PayloadJSON, &o.State, &o.Attempt, &o.RetryAt); err != nil {
			return nil, err
		}
		out = append(out, o)
	}
	return out, rows.Err()
}

func (s *SyncStore) MarkOutboxState(q sqlRunner, deviceID string, firstSeq, lastSeq uint64, state, payloadRef string) error {
	_, err := q.Exec(
		`UPDATE outbox
		 SET state = ?,
		     payload_ref = CASE WHEN ? != '' THEN ? ELSE payload_ref END,
		     payload_json = CASE WHEN ? = 'published' THEN '' ELSE payload_json END,
		     attempt = attempt + 1
		 WHERE device_id = ? AND seq BETWEEN ? AND ?`,
		state, payloadRef, payloadRef, state, deviceID, firstSeq, lastSeq,
	)
	return err
}

func (s *SyncStore) PrunePublishedOutboxPayload() error {
	_, err := s.db.Exec(`UPDATE outbox SET payload_json = '' WHERE state = 'published' AND payload_json != ''`)
	return err
}

func (s *SyncStore) PurgeOtherRepos(activeRepoID string) error {
	if activeRepoID == "" {
		return nil
	}
	tables := []string{
		"repositories", "peers", "entities", "journal", "outbox",
		"applied", "objects", "conflicts", "tombstones", "sync_history",
	}
	tx, err := s.db.Begin()
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	for _, tbl := range tables {
		if _, err := tx.Exec("DELETE FROM "+tbl+" WHERE repo_id != ?", activeRepoID); err != nil {
			return err
		}
	}
	return tx.Commit()
}

func (s *SyncStore) Maintain(activeRepoID string) error {
	_ = s.PruneFinishedJournals()
	_ = s.PrunePublishedOutboxPayload()
	if activeRepoID != "" {
		_ = s.PurgeOtherRepos(activeRepoID)
	}
	_, _ = s.db.Exec(`PRAGMA incremental_vacuum(2000);`)
	_, _ = s.db.Exec(`PRAGMA wal_checkpoint(TRUNCATE);`)
	return nil
}

func (s *SyncStore) ListObjects(q sqlRunner, repoID string) ([]ObjectRow, error) {
	rows, err := q.Query(
		`SELECT repo_id, object_id, size, local_path, verified, key_version FROM objects WHERE repo_id = ?`,
		repoID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []ObjectRow
	for rows.Next() {
		var o ObjectRow
		var v int
		if err := rows.Scan(&o.RepoID, &o.ObjectID, &o.Size, &o.LocalPath, &v, &o.KeyVersion); err != nil {
			return nil, err
		}
		o.Verified = v != 0
		out = append(out, o)
	}
	return out, rows.Err()
}

func (s *SyncStore) ClearObjectLocalPath(q sqlRunner, repoID, objectID string) error {
	_, err := q.Exec(`UPDATE objects SET local_path = '' WHERE repo_id = ? AND object_id = ?`, repoID, objectID)
	return err
}

func (s *SyncStore) UpsertConflict(q sqlRunner, c ConflictRow) error {
	_, err := q.Exec(`
		INSERT INTO conflicts (conflict_id, repo_id, uid, base, variants, resolution)
		VALUES (?, ?, ?, ?, ?, ?)
		ON CONFLICT(conflict_id) DO UPDATE SET base = excluded.base, variants = excluded.variants, resolution = excluded.resolution`,
		c.ConflictID, c.RepoID, c.UID, c.Base, c.Variants, c.Resolution,
	)
	return err
}

func (s *SyncStore) ListConflicts(repoID string, onlyUnresolved bool) ([]ConflictRow, error) {
	query := `SELECT conflict_id, repo_id, uid, base, variants, resolution FROM conflicts WHERE repo_id = ?`
	if onlyUnresolved {
		query += ` AND resolution = ''`
	}
	query += ` ORDER BY conflict_id ASC`
	rows, err := s.db.Query(query, repoID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []ConflictRow
	for rows.Next() {
		var c ConflictRow
		if err := rows.Scan(&c.ConflictID, &c.RepoID, &c.UID, &c.Base, &c.Variants, &c.Resolution); err != nil {
			return nil, err
		}
		c.VariantsDigest = syncproto.SHA256Hex([]byte(c.Variants))
		out = append(out, c)
	}
	return out, rows.Err()
}

func (s *SyncStore) PutTombstone(q sqlRunner, repoID, kind, uid, deleteVersion string, epoch int64) error {
	_, err := q.Exec(`
		INSERT INTO tombstones (repo_id, kind, uid, delete_version, epoch)
		VALUES (?, ?, ?, ?, ?)
		ON CONFLICT(repo_id, kind, uid) DO UPDATE SET delete_version = excluded.delete_version, epoch = excluded.epoch`,
		repoID, kind, uid, deleteVersion, epoch,
	)
	return err
}

func (s *SyncStore) HasTombstone(q sqlRunner, repoID, kind, uid string) (bool, string, error) {
	var ver string
	err := q.QueryRow(`SELECT delete_version FROM tombstones WHERE repo_id = ? AND kind = ? AND uid = ?`, repoID, kind, uid).Scan(&ver)
	if errors.Is(err, sql.ErrNoRows) {
		return false, "", nil
	}
	return err == nil, ver, err
}

type ObjectRow struct {
	RepoID     string
	ObjectID   string
	Size       int64
	LocalPath  string
	Verified   bool
	KeyVersion int
}

func (s *SyncStore) PutObject(q sqlRunner, o ObjectRow) error {
	ver := 0
	if o.Verified {
		ver = 1
	}
	kv := o.KeyVersion
	if kv <= 0 {
		kv = 1
	}
	_, err := q.Exec(`
		INSERT INTO objects (repo_id, object_id, size, local_path, verified, key_version)
		VALUES (?, ?, ?, ?, ?, ?)
		ON CONFLICT(repo_id, object_id) DO UPDATE SET
			size = excluded.size,
			local_path = CASE WHEN excluded.local_path != '' THEN excluded.local_path ELSE objects.local_path END,
			verified = MAX(objects.verified, excluded.verified),
			key_version = excluded.key_version`,
		o.RepoID, o.ObjectID, o.Size, o.LocalPath, ver, kv,
	)
	return err
}

func (s *SyncStore) GetObject(q sqlRunner, repoID, objectID string) (ObjectRow, bool, error) {
	var o ObjectRow
	var ver int
	err := q.QueryRow(
		`SELECT repo_id, object_id, size, local_path, verified, key_version FROM objects WHERE repo_id = ? AND object_id = ?`,
		repoID, objectID,
	).Scan(&o.RepoID, &o.ObjectID, &o.Size, &o.LocalPath, &ver, &o.KeyVersion)
	if errors.Is(err, sql.ErrNoRows) {
		return o, false, nil
	}
	o.Verified = ver != 0
	return o, err == nil, err
}
