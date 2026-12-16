package httpapi

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/obsidian"
	"way2offer-web/internal/storage"
)

func TestBuildWorkspaceDocumentLifecycle(t *testing.T) {
	store, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	server, err := NewServer(store, "")
	if err != nil {
		t.Fatal(err)
	}
	send := func(method, path string, payload any, status int) *httptest.ResponseRecorder {
		t.Helper()
		body, err := json.Marshal(payload)
		if err != nil {
			t.Fatal(err)
		}
		res := httptest.NewRecorder()
		server.Handler().ServeHTTP(res, httptest.NewRequest(method, path, bytes.NewReader(body)))
		if res.Code != status {
			t.Fatalf("%s %s: got %d, want %d: %s", method, path, res.Code, status, res.Body.String())
		}
		return res
	}
	folder, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	source := filepath.Join(folder, "项目全景.md")
	replacement := filepath.Join(folder, "更新后的项目全景.md")
	const markdown = "# 订单流\n\n对应考点 OF-001。\n"
	for _, path := range []string{source, replacement} {
		if err := os.WriteFile(path, []byte(markdown), 0600); err != nil {
			t.Fatal(err)
		}
	}
	const link = "/api/library/doc-link/project"
	send(http.MethodPost, link, map[string]string{"entityID": "missing", "sourcePath": source}, 400)
	send(http.MethodPost, link, map[string]string{"entityID": "demo-orderflow", "sourcePath": "relative.md"}, 400)
	payload := map[string]string{"entityID": "demo-orderflow", "sourcePath": source}
	send(http.MethodPost, link, payload, 200)
	send(http.MethodPost, link, payload, 200)
	registry, err := store.LoadProjectDocs()
	if err != nil || len(registry.Documents) != 1 {
		t.Fatalf("expected a single linked document, got %+v, %v", registry, err)
	}
	document := registry.Documents[0]
	if document.Mode != "linked" || document.StoredFile != nil {
		t.Fatalf("link must not create a copied document: %+v", document)
	}
	const option = "/api/library/doc-options/project"
	for _, enabled := range []bool{true, false} {
		send(http.MethodPut, option, map[string]bool{"linkQuestions": enabled}, 200)
		vault, err := obsidian.BuildVaultFiles(store)
		if err != nil {
			t.Fatal(err)
		}
		found := false
		for path, data := range vault {
			if filepath.Base(path) != "项目全景.md" {
				continue
			}
			found = true
			if strings.Contains(string(data), "|OF-001]]") != enabled || !bytes.Contains(data, []byte("# 订单流")) {
				t.Fatalf("export conversion enabled=%v: %s", enabled, data)
			}
		}
		if !found {
			t.Fatal("linked document was omitted from Obsidian export")
		}
	}

	if err := os.Remove(source); err != nil {
		t.Fatal(err)
	}
	snapshot := send(http.MethodGet, "/api/library", nil, 200)
	if !strings.Contains(snapshot.Body.String(), `"project/`+document.ID+`":{"available":false`) {
		t.Fatalf("missing document not marked in snapshot: %s", snapshot.Body.String())
	}
	payload["id"], payload["sourcePath"] = document.ID, replacement
	send(http.MethodPost, link, payload, 200)
	registry, err = store.LoadProjectDocs()
	if err != nil || len(registry.Documents) != 1 {
		t.Fatalf("read relocated registry: %+v, %v", registry, err)
	}
	moved := registry.Documents[0]
	if moved.ID != document.ID || moved.Title != "更新后的项目全景" || moved.SourcePath == nil || *moved.SourcePath != replacement {
		t.Fatalf("relocated document differs from the expected desktop record: %+v", moved)
	}
	send(http.MethodDelete, "/api/library/docs/project/"+document.ID, nil, 200)
	data, err := os.ReadFile(replacement)
	if err != nil || string(data) != markdown {
		t.Fatalf("unregistering the document modified its source: %q, %v", data, err)
	}

	workspace := filepath.Join(folder, "work")
	send(http.MethodPost, "/api/library/experience-workspace", map[string]string{"path": workspace}, 200)
	guide := filepath.Join(workspace, "放入素材说明.md")
	if err := os.WriteFile(guide, []byte("保留我的说明"), 0600); err != nil {
		t.Fatal(err)
	}
	send(http.MethodPost, "/api/library/experience-workspace", map[string]string{"path": workspace}, 200)
	if data, err := os.ReadFile(guide); err != nil || string(data) != "保留我的说明" {
		t.Fatalf("workspace initialization overwrote an existing guide: %q, %v", data, err)
	}
	project := send(http.MethodPost, "/api/library/projects", map[string]string{"name": "双端项目", "prefix": "sync1"}, 200)
	if !strings.Contains(project.Body.String(), `"createdId":"sync1"`) {
		t.Fatal("Web did not generate the desktop-style project ID")
	}
	send(http.MethodPost, "/api/library/projects", map[string]string{"name": "双端项目", "prefix": "sync2"}, 400)

	const demoEntity = "/api/library/entities/project/demo-orderflow"
	if err := store.SaveSession("test-session", library.Record{
		"session_id": "test-session", "status": "active", "plan": map[string]any{"items": []string{"OF-001"}},
	}); err != nil {
		t.Fatal(err)
	}
	send(http.MethodDelete, demoEntity, nil, 400)
	if err := store.DeleteSession("test-session"); err != nil {
		t.Fatal(err)
	}
	payload = map[string]string{"entityID": "demo-orderflow", "sourcePath": replacement}
	send(http.MethodPost, link, payload, 200)
	send(http.MethodDelete, demoEntity, nil, 200)
	bank, err := store.LoadBank()
	if err != nil {
		t.Fatal(err)
	}
	for _, q := range bank.Records("questions") {
		if q.Str("project_id") == "demo-orderflow" {
			t.Fatal("associated project question was not removed")
		}
	}
	registry, err = store.LoadProjectDocs()
	if err != nil || len(registry.Documents) != 0 {
		t.Fatalf("associated document registration was not removed: %+v, %v", registry, err)
	}
	backups, err := filepath.Glob(filepath.Join(store.BackupsDir(), "entity-*", "bank.json"))
	if err != nil || len(backups) != 1 {
		t.Fatalf("expected a recovery snapshot before removing the entity: %v, %v", backups, err)
	}

	skills := send(http.MethodGet, "/api/library/agent/skills?skill=way2offer-project-bootstrap", nil, 200)
	reader, err := zip.NewReader(bytes.NewReader(skills.Body.Bytes()), int64(skills.Body.Len()))
	if err != nil || len(reader.File) < 2 {
		t.Fatalf("skill archive is missing its bundled files: %v", err)
	}
	for _, file := range reader.File {
		if !strings.HasPrefix(file.Name, "way2offer-project-bootstrap/") {
			t.Fatalf("unexpected entry in single-skill export: %s", file.Name)
		}
	}
}
