package syncengine

import "time"

// SyncHistoryRow records anonymous per-round diagnostic metrics (Section 10 / 11.1 / 13.2).
type SyncHistoryRow struct {
	ID                int64  `json:"id"`
	RepoID            string `json:"repoID"`
	TimestampMs       int64  `json:"timestampMs"`
	DurationMs        int64  `json:"durationMs"`
	PushedTxs         int    `json:"pushedTxs"`
	PulledTxs         int    `json:"pulledTxs"`
	ObjectsUploaded   int    `json:"objectsUploaded"`
	ObjectsDownloaded int    `json:"objectsDownloaded"`
	BytesUp           int64  `json:"bytesUp"`
	BytesDown         int64  `json:"bytesDown"`
	Requests          int64  `json:"requests"`
	OK                bool   `json:"ok"`
	ErrorCode         string `json:"errorCode,omitempty"`
	ErrorSummary      string `json:"errorSummary,omitempty"`
}

func (s *SyncStore) AppendSyncHistory(h SyncHistoryRow) error {
	if h.TimestampMs == 0 {
		h.TimestampMs = time.Now().UTC().UnixMilli()
	}
	okVal := 0
	if h.OK {
		okVal = 1
	}
	_, err := s.db.Exec(`
		INSERT INTO sync_history
			(repo_id, timestamp_ms, duration_ms, pushed_txs, pulled_txs, objects_uploaded, objects_downloaded, bytes_up, bytes_down, requests, ok, error_code, error_summary)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		h.RepoID, h.TimestampMs, h.DurationMs, h.PushedTxs, h.PulledTxs,
		h.ObjectsUploaded, h.ObjectsDownloaded, h.BytesUp, h.BytesDown, h.Requests,
		okVal, h.ErrorCode, h.ErrorSummary,
	)
	if err != nil {
		return err
	}
	// Cap history to most recent 200 entries per repo.
	_, _ = s.db.Exec(`
		DELETE FROM sync_history WHERE repo_id = ? AND id NOT IN (
			SELECT id FROM sync_history WHERE repo_id = ? ORDER BY id DESC LIMIT 200
		)`, h.RepoID, h.RepoID)
	return nil
}

func (s *SyncStore) ListSyncHistory(repoID string, limit int) ([]SyncHistoryRow, error) {
	if limit <= 0 || limit > 200 {
		limit = 50
	}
	rows, err := s.db.Query(`
		SELECT id, repo_id, timestamp_ms, duration_ms, pushed_txs, pulled_txs, objects_uploaded, objects_downloaded,
		       bytes_up, bytes_down, requests, ok, error_code, error_summary
		FROM sync_history WHERE repo_id = ? ORDER BY id DESC LIMIT ?`, repoID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]SyncHistoryRow, 0)
	for rows.Next() {
		var r SyncHistoryRow
		var okInt int
		if err := rows.Scan(&r.ID, &r.RepoID, &r.TimestampMs, &r.DurationMs, &r.PushedTxs, &r.PulledTxs,
			&r.ObjectsUploaded, &r.ObjectsDownloaded, &r.BytesUp, &r.BytesDown, &r.Requests,
			&okInt, &r.ErrorCode, &r.ErrorSummary); err != nil {
			return nil, err
		}
		r.OK = okInt != 0
		out = append(out, r)
	}
	return out, rows.Err()
}

func (s *SyncStore) ListAllEntities(q sqlRunner, repoID string) ([]EntityRow, error) {
	rows, err := q.Query(
		`SELECT repo_id, kind, uid, local_id, base_hash, base_value, field_versions FROM entities WHERE repo_id = ? ORDER BY kind ASC, uid ASC`,
		repoID,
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

func (s *SyncStore) ListAllTombstones(q sqlRunner, repoID string) ([]tombstoneRow, error) {
	rows, err := q.Query(
		`SELECT kind, uid, delete_version, epoch FROM tombstones WHERE repo_id = ? ORDER BY kind ASC, uid ASC`,
		repoID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []tombstoneRow
	for rows.Next() {
		var t tombstoneRow
		if err := rows.Scan(&t.Kind, &t.UID, &t.DeleteVersion, &t.Epoch); err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}
