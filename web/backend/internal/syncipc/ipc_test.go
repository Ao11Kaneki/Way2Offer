package syncipc_test

import (
	"bytes"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"testing"

	"way2offer-web/internal/syncipc"
)

func callIPC(t *testing.T, w io.Writer, r io.Reader, id, method string, payload any) syncipc.Response {
	t.Helper()
	var rawPayload json.RawMessage
	if payload != nil {
		b, err := json.Marshal(payload)
		if err != nil {
			t.Fatalf("marshal payload: %v", err)
		}
		rawPayload = b
	}
	reqBytes, err := json.Marshal(syncipc.Request{ID: id, Method: method, Payload: rawPayload})
	if err != nil {
		t.Fatalf("marshal req: %v", err)
	}
	if err := syncipc.WriteFrame(w, reqBytes); err != nil {
		t.Fatalf("WriteFrame(%s): %v", method, err)
	}
	respBytes, err := syncipc.ReadFrame(r)
	if err != nil {
		t.Fatalf("ReadFrame(%s): %v", method, err)
	}
	var resp syncipc.Response
	if err := json.Unmarshal(respBytes, &resp); err != nil {
		t.Fatalf("unmarshal resp(%s): %v", method, err)
	}
	return resp
}

func TestStdioHandshakeSQLiteAndCanonicalRPC(t *testing.T) {
	inR, inW := io.Pipe()
	outR, outW := io.Pipe()
	done := make(chan error, 1)
	go func() {
		done <- syncipc.ServeStdio(inR, outW)
		_ = outW.Close()
	}()

	// 1. Handshake
	hello := callIPC(t, inW, outR, "1", "hello", map[string]any{"protocol": 1})
	if !hello.OK {
		t.Fatalf("hello failed: %+v", hello.Error)
	}
	hm := hello.Payload.(map[string]any)
	if hm["sqliteDriver"] != "modernc.org/sqlite" {
		t.Fatalf("unexpected sqliteDriver: %v", hm["sqliteDriver"])
	}

	// 2. Protocol mismatch rejected
	badProto := callIPC(t, inW, outR, "2", "hello", map[string]any{"protocol": 99})
	if badProto.OK || badProto.Error == nil || badProto.Error.Code != "PROTOCOL_MISMATCH" {
		t.Fatalf("expected PROTOCOL_MISMATCH, got %+v", badProto)
	}

	// 3. Pure-Go SQLite WAL probe
	dbPath := filepath.Join(t.TempDir(), "sync-state", "probe.sqlite")
	probe := callIPC(t, inW, outR, "3", "sqlite_probe", map[string]any{"dbPath": dbPath})
	if !probe.OK {
		t.Fatalf("sqlite_probe failed: %+v", probe.Error)
	}
	pm := probe.Payload.(map[string]any)
	if pm["journalMode"] != "wal" {
		t.Fatalf("expected WAL mode, got %v", pm["journalMode"])
	}

	// 4. Canonicalize workspace & library fixtures
	fixtureDir := filepath.Join("..", "syncproto", "testdata", "m0-fixture")
	wsRaw, err := os.ReadFile(filepath.Join(fixtureDir, "workspace_swift.json"))
	if err != nil {
		t.Fatalf("read fixture: %v", err)
	}
	cw := callIPC(t, inW, outR, "4", "canonicalize_workspace", map[string]any{"workspaceJson": string(wsRaw)})
	if !cw.OK {
		t.Fatalf("canonicalize_workspace failed: %+v", cw.Error)
	}
	cl := callIPC(t, inW, outR, "5", "canonicalize_library", map[string]any{"libraryDir": filepath.Join(fixtureDir, "library")})
	if !cl.OK {
		t.Fatalf("canonicalize_library failed: %+v", cl.Error)
	}

	// 5. Unknown field returns UNCLASSIFIED_FIELD
	uf := callIPC(t, inW, outR, "6", "validate_document", map[string]any{
		"entity":       "ProjectDoc",
		"documentJson": `{"id":"d1","project_id":"p1","title":"t","mode":"copied","added_at":"","mystery_key":1}`,
	})
	if uf.OK || uf.Error == nil || uf.Error.Code != "UNCLASSIFIED_FIELD" {
		t.Fatalf("expected UNCLASSIFIED_FIELD, got %+v", uf)
	}

	// 6. Clean shutdown
	bye := callIPC(t, inW, outR, "7", "shutdown", nil)
	if !bye.OK {
		t.Fatalf("shutdown failed: %+v", bye.Error)
	}
	_ = inW.Close()
	if err := <-done; err != nil {
		t.Fatalf("ServeStdio returned error: %v", err)
	}

	// Verify framing round-trip error on empty payload
	var emptyBuf bytes.Buffer
	if err := syncipc.WriteFrame(&emptyBuf, nil); err == nil {
		t.Fatalf("expected WriteFrame to reject empty payload")
	}
}
