package syncipc

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"

	_ "modernc.org/sqlite"

	"way2offer-web/internal/syncproto"
)

// ServeStdio handles length-prefixed JSON RPC requests until EOF or "shutdown".
func ServeStdio(r io.Reader, w io.Writer) error {
	sess := &helperSession{}
	defer sess.close()
	for {
		frame, err := ReadFrame(r)
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return err
		}
		var req Request
		if err := json.Unmarshal(frame, &req); err != nil {
			resp := Response{OK: false, Error: &ErrorBody{Code: "INVALID_JSON", Message: err.Error()}}
			raw, _ := json.Marshal(resp)
			if werr := WriteFrame(w, raw); werr != nil {
				return werr
			}
			continue
		}
		resp, shouldExit := dispatch(sess, req)
		raw, err := json.Marshal(resp)
		if err != nil {
			return err
		}
		if err := WriteFrame(w, raw); err != nil {
			return err
		}
		if shouldExit {
			return nil
		}
	}
}

func dispatch(sess *helperSession, req Request) (Response, bool) {
	switch req.Method {
	case "hello":
		var p struct {
			ClientProtocol int `json:"protocol"`
		}
		_ = json.Unmarshal(req.Payload, &p)
		if p.ClientProtocol != 0 && p.ClientProtocol != ProtocolVersion {
			return errResp(req.ID, "PROTOCOL_MISMATCH", fmt.Sprintf("unsupported protocol %d (helper supports %d)", p.ClientProtocol, ProtocolVersion)), false
		}
		return okResp(req.ID, map[string]any{
			"protocol":      ProtocolVersion,
			"helperVersion": HelperVersion,
			"goos":          runtime.GOOS,
			"goarch":        runtime.GOARCH,
			"sqliteDriver":  "modernc.org/sqlite",
		}), false
	case "sqlite_probe":
		return handleSQLiteProbe(req), false
	case "canonicalize_workspace":
		return handleCanonicalizeWorkspace(req), false
	case "apply_workspace":
		return handleApplyWorkspace(req), false
	case "canonicalize_quick_notes":
		return handleCanonicalizeQuickNotes(req), false
	case "canonicalize_library":
		return handleCanonicalizeLibrary(req), false
	case "validate_document":
		return handleValidateDocument(req), false
	case "sync_init":
		return sess.handleSyncInit(req), false
	case "sync_test":
		return sess.handleSyncTest(req), false
	case "sync_preview":
		return sess.handleSyncPreview(req), false
	case "sync_connect":
		return sess.handleSyncConnect(req), false
	case "sync_commit_intent":
		return sess.handleSyncCommitIntent(req), false
	case "sync_diff_workspace":
		return sess.handleSyncDiffWorkspace(req), false
	case "sync_diff_quicknotes":
		return sess.handleSyncDiffQuickNotes(req), false
	case "sync_scan_library":
		return sess.handleSyncScanLibrary(req), false
	case "sync_conflicts":
		return sess.handleSyncConflicts(req), false
	case "sync_resolve_conflict":
		return sess.handleSyncResolveConflict(req), false
	case "sync_devices":
		return sess.handleSyncDevices(req), false
	case "sync_history":
		return sess.handleSyncHistory(req), false
	case "sync_recovery_drill":
		return sess.handleSyncRecoveryDrill(req), false
	case "sync_snapshot":
		return sess.handleSyncSnapshot(req), false
	case "sync_rebuild_epoch":
		return sess.handleSyncRebuildEpoch(req), false
	case "sync_rejoin_epoch":
		return sess.handleSyncRejoinEpoch(req), false
	case "sync_run":
		return sess.handleSyncRun(req), false
	case "sync_status", "sync_pause", "sync_resume", "sync_disconnect":
		return sess.handleSyncControl(req), false
	case "shutdown":
		return okResp(req.ID, map[string]any{"bye": true}), true
	default:
		return errResp(req.ID, "UNKNOWN_METHOD", "unknown method: "+req.Method), false
	}
}

func okResp(id string, payload any) Response {
	return Response{ID: id, OK: true, Payload: payload}
}

func errResp(id, code, msg string) Response {
	return Response{ID: id, OK: false, Error: &ErrorBody{Code: code, Message: msg}}
}

func classifyErr(id string, err error) Response {
	var ufe *syncproto.UnknownFieldError
	if errors.As(err, &ufe) {
		return errResp(id, "UNCLASSIFIED_FIELD", ufe.Error())
	}
	return errResp(id, "ERROR", err.Error())
}

func handleSQLiteProbe(req Request) Response {
	var p struct {
		DBPath string `json:"dbPath"`
	}
	if err := json.Unmarshal(req.Payload, &p); err != nil || p.DBPath == "" {
		return errResp(req.ID, "INVALID_PAYLOAD", "dbPath is required")
	}
	if err := os.MkdirAll(filepath.Dir(p.DBPath), 0o755); err != nil {
		return errResp(req.ID, "IO_ERROR", err.Error())
	}
	db, err := sql.Open("sqlite", p.DBPath)
	if err != nil {
		return errResp(req.ID, "SQLITE_OPEN_ERROR", err.Error())
	}
	defer db.Close()

	var journalMode, version string
	if err := db.QueryRow("PRAGMA journal_mode=WAL;").Scan(&journalMode); err != nil {
		return errResp(req.ID, "SQLITE_PRAGMA_ERROR", err.Error())
	}
	if err := db.QueryRow("SELECT sqlite_version();").Scan(&version); err != nil {
		return errResp(req.ID, "SQLITE_QUERY_ERROR", err.Error())
	}
	if _, err := db.Exec(`CREATE TABLE IF NOT EXISTS m0_probe (k TEXT PRIMARY KEY, v TEXT NOT NULL);
		INSERT OR REPLACE INTO m0_probe(k, v) VALUES ('probe', 'ok');`); err != nil {
		return errResp(req.ID, "SQLITE_WRITE_ERROR", err.Error())
	}
	var got string
	if err := db.QueryRow(`SELECT v FROM m0_probe WHERE k='probe';`).Scan(&got); err != nil || got != "ok" {
		return errResp(req.ID, "SQLITE_READ_ERROR", fmt.Sprintf("probe read failed: %v (%q)", err, got))
	}
	return okResp(req.ID, map[string]any{
		"sqliteVersion": version,
		"journalMode":   journalMode,
		"dbPath":        p.DBPath,
	})
}
