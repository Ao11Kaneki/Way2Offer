package syncengine

import (
	"database/sql"
	"fmt"
	"os"
	"path/filepath"

	_ "modernc.org/sqlite"
)

const schemaSQL = `
CREATE TABLE IF NOT EXISTS repositories (
	repo_id TEXT PRIMARY KEY,
	epoch INTEGER NOT NULL,
	protocol INTEGER NOT NULL,
	active_snapshot TEXT NOT NULL DEFAULT '',
	device_id TEXT NOT NULL,
	next_seq INTEGER NOT NULL DEFAULT 1,
	last_pack_path TEXT NOT NULL DEFAULT '',
	last_pack_hash TEXT NOT NULL DEFAULT '',
	last_head_hash TEXT NOT NULL DEFAULT ''
);

CREATE TABLE IF NOT EXISTS peers (
	repo_id TEXT NOT NULL,
	device_id TEXT NOT NULL,
	seen_head INTEGER NOT NULL DEFAULT 0,
	applied_seq INTEGER NOT NULL DEFAULT 0,
	head_hash TEXT NOT NULL DEFAULT '',
	etag TEXT NOT NULL DEFAULT '',
	PRIMARY KEY (repo_id, device_id)
);

CREATE TABLE IF NOT EXISTS entities (
	repo_id TEXT NOT NULL,
	kind TEXT NOT NULL,
	uid TEXT NOT NULL,
	local_id TEXT NOT NULL DEFAULT '',
	base_hash TEXT NOT NULL DEFAULT '',
	base_value TEXT NOT NULL DEFAULT '{}',
	field_versions TEXT NOT NULL DEFAULT '{}',
	PRIMARY KEY (repo_id, kind, uid)
);

CREATE TABLE IF NOT EXISTS journal (
	tx_id TEXT PRIMARY KEY,
	repo_id TEXT NOT NULL,
	origin TEXT NOT NULL,
	phase TEXT NOT NULL,
	before_hash TEXT NOT NULL,
	after_hash TEXT NOT NULL,
	target_path TEXT NOT NULL,
	staging_path TEXT NOT NULL,
	payload_json TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS outbox (
	repo_id TEXT NOT NULL,
	device_id TEXT NOT NULL,
	seq INTEGER NOT NULL,
	tx_id TEXT NOT NULL,
	payload_ref TEXT NOT NULL DEFAULT '',
	payload_json TEXT NOT NULL,
	state TEXT NOT NULL,
	attempt INTEGER NOT NULL DEFAULT 0,
	retry_at INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (device_id, seq)
);

CREATE TABLE IF NOT EXISTS applied (
	repo_id TEXT NOT NULL,
	op_id TEXT NOT NULL,
	tx_id TEXT NOT NULL,
	digest TEXT NOT NULL,
	PRIMARY KEY (repo_id, op_id)
);

CREATE TABLE IF NOT EXISTS objects (
	repo_id TEXT NOT NULL,
	object_id TEXT NOT NULL,
	size INTEGER NOT NULL,
	local_path TEXT NOT NULL DEFAULT '',
	verified INTEGER NOT NULL DEFAULT 0,
	key_version INTEGER NOT NULL DEFAULT 1,
	PRIMARY KEY (repo_id, object_id)
);

CREATE TABLE IF NOT EXISTS conflicts (
	conflict_id TEXT PRIMARY KEY,
	repo_id TEXT NOT NULL,
	uid TEXT NOT NULL,
	base TEXT NOT NULL,
	variants TEXT NOT NULL,
	resolution TEXT NOT NULL DEFAULT ''
);

CREATE TABLE IF NOT EXISTS tombstones (
	repo_id TEXT NOT NULL,
	kind TEXT NOT NULL,
	uid TEXT NOT NULL,
	delete_version TEXT NOT NULL,
	epoch INTEGER NOT NULL,
	PRIMARY KEY (repo_id, kind, uid)
);

CREATE TABLE IF NOT EXISTS sync_history (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	repo_id TEXT NOT NULL,
	timestamp_ms INTEGER NOT NULL,
	duration_ms INTEGER NOT NULL DEFAULT 0,
	pushed_txs INTEGER NOT NULL DEFAULT 0,
	pulled_txs INTEGER NOT NULL DEFAULT 0,
	objects_uploaded INTEGER NOT NULL DEFAULT 0,
	objects_downloaded INTEGER NOT NULL DEFAULT 0,
	bytes_up INTEGER NOT NULL DEFAULT 0,
	bytes_down INTEGER NOT NULL DEFAULT 0,
	requests INTEGER NOT NULL DEFAULT 0,
	ok INTEGER NOT NULL DEFAULT 1,
	error_code TEXT NOT NULL DEFAULT '',
	error_summary TEXT NOT NULL DEFAULT ''
);
`

type SyncStore struct {
	db     *sql.DB
	dbPath string
}

func OpenStore(dbPath string) (*SyncStore, error) {
	if err := os.MkdirAll(filepath.Dir(dbPath), 0o755); err != nil {
		return nil, fmt.Errorf("mkdir sync db dir: %w", err)
	}
	db, err := sql.Open("sqlite", dbPath)
	if err != nil {
		return nil, fmt.Errorf("open sync db: %w", err)
	}
	db.SetMaxOpenConns(1)
	for _, pragma := range []string{
		"PRAGMA auto_vacuum=INCREMENTAL;",
		"PRAGMA journal_mode=WAL;",
		"PRAGMA synchronous=NORMAL;",
		"PRAGMA foreign_keys=ON;",
		"PRAGMA busy_timeout=5000;",
	} {
		if _, err := db.Exec(pragma); err != nil {
			_ = db.Close()
			return nil, fmt.Errorf("exec %s: %w", pragma, err)
		}
	}
	if _, err := db.Exec(schemaSQL); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("init sync schema: %w", err)
	}
	return &SyncStore{db: db, dbPath: dbPath}, nil
}

func (s *SyncStore) Close() error { return s.db.Close() }
