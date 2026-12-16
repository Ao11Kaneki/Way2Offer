package httpapi

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncengine"
)

func writeTestFile(t *testing.T, path string, data []byte) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, data, 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestM4WebExternalAgentRefreshAndCrossDeviceEncryptedLibraryT07T10(t *testing.T) {
	davSrv, _ := newE2EMockDAV(t, "u4", "p4")
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	srv, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	webSrv := httptest.NewServer(srv.Handler())
	defer webSrv.Close()

	// 1. Even with remote sync OFF, external Agent import refreshes PWA via SSE ONLY after .export-pending.json clears!
	sseCh, closeSSE := startSSEClient(t, webSrv.URL+"/api/events")
	defer closeSSE()
	waitSSE(t, sseCh, "connected")

	libDir := store.LibraryDir()
	writeTestFile(t, filepath.Join(libDir, "data", ".export-pending.json"), []byte(`{"pending":true}`))
	writeTestFile(t, filepath.Join(libDir, "data", "bank.json"), []byte(`{"schema_version":1,"questions":[{"id":"BG-201","section":"bagu","title":"外部Agent导入题"}]}`))
	if srv.pollLibraryExternalChanges() {
		t.Fatalf("watcher must NOT publish while .export-pending.json exists")
	}
	_ = os.Remove(filepath.Join(libDir, "data", ".export-pending.json"))
	if !srv.pollLibraryExternalChanges() {
		t.Fatalf("watcher should detect finalized external Agent import with sync OFF")
	}
	if msg := waitSSE(t, sseCh, "data.changed"); !strings.Contains(msg.data, `"library"`) {
		t.Fatalf("expected library SSE event after external Agent finalize, got %s", msg.data)
	}

	// 2. Add shared 64 KiB PNG + Markdown doc, connect Web to encrypted WebDAV, join Mac.
	imgBytes := bytes.Repeat([]byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A}, 8192)
	writeTestFile(t, filepath.Join(libDir, "项目文档", "w2o", "guide.md"), []byte("V1\n![arch](arch.png)"))
	writeTestFile(t, filepath.Join(libDir, "项目文档", "w2o", "arch.png"), imgBytes)
	_, _ = e2eCall(t, http.MethodGet, webSrv.URL+"/api/workspace", nil)

	connIn := syncengine.ConnectInput{
		Provider: "webdav", BaseURL: davSrv.URL, Username: "u4", Password: "p4",
		RemoteDir: "/w2o-m4/", Passphrase: "m4-strong-pass-1", DeviceName: "Web-M4",
	}
	_, prevRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/preview", connIn)
	var prevResp struct{ Preview syncengine.ConnectPreview `json:"preview"` }
	_ = json.Unmarshal(prevRaw, &prevResp)
	autoOff := false
	if c, b := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/connect", syncengine.ConnectConfirm{
		PreviewID: prevResp.Preview.PreviewID, Strategy: "merge", AutoSync: &autoOff,
	}); c != http.StatusOK {
		t.Fatalf("web connect failed %d: %s", c, b)
	}
	waitSSE(t, sseCh, "data.changed")

	macData, macLib, macState := t.TempDir(), t.TempDir(), t.TempDir()
	writeTestFile(t, filepath.Join(macData, "workspace.json"), []byte(`{"version":2,"language":"en","tasks":[]}`))
	macMgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir: macData, LibraryDir: macLib, StateDir: macState, Secrets: &e2eMemKV{m: map[string]string{}}, ForSwift: true,
	})
	if err != nil {
		t.Fatal(err)
	}
	defer macMgr.Close()
	ctx := context.Background()
	macIn := connIn
	macIn.DeviceName = "Mac-M4"
	macPrev, err := macMgr.PreviewConnect(ctx, macIn)
	if err != nil {
		t.Fatalf("mac preview: %v", err)
	}
	if _, err := macMgr.Connect(ctx, syncengine.ConnectConfirm{PreviewID: macPrev.PreviewID, Strategy: "replace_local", AutoSync: &autoOff}); err != nil {
		t.Fatalf("mac connect: %v", err)
	}
	gotImg, err := os.ReadFile(filepath.Join(macLib, "项目文档", "w2o", "arch.png"))
	if err != nil || !bytes.Equal(gotImg, imgBytes) {
		t.Fatalf("mac did not receive exact synced PNG: err=%v len=%d", err, len(gotImg))
	}

	// 3. T10: Edit ONLY guide.md on Web -> sync MUST upload ONLY 1 object (zero PNG re-upload!), Mac pulls!
	writeTestFile(t, filepath.Join(libDir, "项目文档", "w2o", "guide.md"), []byte("V2\n![arch](arch.png)"))
	code, runRaw := e2eCall(t, http.MethodPost, webSrv.URL+"/api/sync/run?wait=1", nil)
	if code != http.StatusOK {
		t.Fatalf("web sync run failed %d: %s", code, runRaw)
	}
	var runResp struct{ Result syncengine.SyncResult `json:"result"` }
	_ = json.Unmarshal(runRaw, &runResp)
	if runResp.Result.ObjectsUploaded != 1 {
		t.Fatalf("T10 violated: expected 1 object uploaded for markdown edit (zero PNG re-upload), got %d", runResp.Result.ObjectsUploaded)
	}
	if res, err := macMgr.RunSync(ctx); err != nil || !res.LibraryChanged {
		t.Fatalf("mac pull updated guide failed: res=%+v err=%v", res, err)
	}
	gotMD, _ := os.ReadFile(filepath.Join(macLib, "项目文档", "w2o", "guide.md"))
	if string(gotMD) != "V2\n![arch](arch.png)" {
		t.Fatalf("mac guide.md mismatch: %q", string(gotMD))
	}
}
