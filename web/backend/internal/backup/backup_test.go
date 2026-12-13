package backup

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

func TestBackupExportInspectImportRoundTripAndSecurity(t *testing.T) {
	loc := time.FixedZone("CST", 8*3600)
	now := time.Date(2026, 12, 14, 10, 0, 0, 0, loc)

	srcStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	// Populate workspace, notes, bank + strict experience + resume, and AI profile
	_, err = srcStore.MutateWorkspace(now, loc, func(w *quota.WorkspaceData) error {
		w.AddGoal("2026 秋招冲刺", now, loc)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_, err = srcStore.MutateQuickNotes(func(doc *library.QuickNoteDocument) error {
		doc.Notes = append(doc.Notes, library.QuickNote{ID: "n1", Title: "备份测试便签", Content: "内容 A", DayKey: "2026-12-14"})
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	_, err = srcStore.MutateBank(func(bank library.Record) error {
		exps := bank.Records("experiences")
		exps = append(exps, library.Record{
			"id": "exp-strict", "name": "核心交易实习", "prefix": "E01",
			"company": "机密大厂", "team": "核心架构组", "confidentiality": "strict",
		})
		arr := make([]any, len(exps))
		for i, e := range exps {
			arr[i] = map[string]any(e)
		}
		bank["experiences"] = arr
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteFileAtomic(filepath.Join(srcStore.ResumesDir(), "r1.md"), []byte("# 个人简历"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := storage.WriteJSONAtomic(srcStore.ResumesRegistryPath(), library.ResumesRegistry{
		SchemaVersion: 1,
		Resumes:       []library.Resume{{ID: "r1", Title: "后端简历", StoredFile: "r1.md", FileExtension: "md"}},
	}); err != nil {
		t.Fatal(err)
	}
	_, _ = srcStore.MutateAIProfiles(func(doc *ai.ProfilesDocument) error {
		doc.ActiveID = "p1"
		doc.Profiles = []ai.Profile{{ID: "p1", Name: "TestAI", Endpoint: "https://api.openai.com/v1", Model: "gpt-4o", APIProtocol: ai.ProtocolResponses}}
		return nil
	})

	// 1. Full export & inspect
	zipBytes, manifest, err := Export(srcStore, FullOptions(), "1.0.0")
	if err != nil {
		t.Fatalf("export full: %v", err)
	}
	if manifest.SchemaVersion != 1 || len(manifest.Checksums) < 4 {
		t.Fatalf("unexpected manifest: %+v", manifest)
	}
	insp, err := Inspect(zipBytes)
	if err != nil {
		t.Fatalf("inspect full: %v", err)
	}
	if !insp.ContainsWorkspace || !insp.ContainsQuickNotes || !insp.ContainsInterviewLibrary || !insp.ContainsPreferences {
		t.Fatalf("expected all 4 scopes, got %+v", insp)
	}

	// 2. Sanitized export omits resumes & redacts strict experience company/team
	sanOpts := FullOptions()
	sanOpts.ExcludeSensitive = true
	sanBytes, sanManifest, err := Export(srcStore, sanOpts, "1.0.0")
	if err != nil {
		t.Fatalf("export sanitized: %v", err)
	}
	if !sanManifest.SanitizedExport {
		t.Fatalf("expected sanitizedExport=true")
	}
	if _, hasResume := sanManifest.Checksums["interview/data/resumes.json"]; hasResume {
		t.Fatalf("sanitized export must omit resumes.json")
	}
	sanFiles, _, err := readAndValidateArchive(sanBytes)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(sanFiles["interview/data/bank.json"]), "机密大厂") {
		t.Fatalf("sanitized export leaked strict experience company")
	}

	// 3. Import full archive into a fresh store -> verify 100% restoration + rollback snapshot created
	dstStore, err := storage.New(t.TempDir(), "")
	if err != nil {
		t.Fatal(err)
	}
	res, err := Import(dstStore, zipBytes, FullOptions(), "1.0.0")
	if err != nil {
		t.Fatalf("import into fresh store: %v", err)
	}
	if len(res.RestoredScopes) != 4 || !res.RequiresAPIKeyReentry || res.RollbackBackupFile == "" {
		t.Fatalf("unexpected import result: %+v", res)
	}
	ws, err := dstStore.LoadWorkspace(now, loc)
	if err != nil {
		t.Fatal(err)
	}
	if len(ws.Goals) == 0 || ws.Goals[len(ws.Goals)-1].Title != "2026 秋招冲刺" {
		t.Fatalf("workspace goal not restored: %+v", ws.Goals)
	}
	notes, err := dstStore.LoadQuickNotes()
	if err != nil || len(notes.Notes) != 1 || notes.Notes[0].Title != "备份测试便签" {
		t.Fatalf("quick notes not restored: %+v %v", notes, err)
	}
	if _, err := os.Stat(filepath.Join(dstStore.ResumesDir(), "r1.md")); err != nil {
		t.Fatalf("resume file not restored: %v", err)
	}

	// 4. Reject tampered checksum
	tampered := makeTamperedZIP(t, zipBytes, "workspace/quick-notes.json", []byte(`{"version":1,"notes":[]}`))
	if _, err := Inspect(tampered); err == nil || !strings.Contains(err.Error(), "校验失败") {
		t.Fatalf("expected checksum mismatch error, got %v", err)
	}

	// 5. Reject path traversal ZIP entry
	var badBuf bytes.Buffer
	zw := zip.NewWriter(&badBuf)
	w, _ := zw.Create("../escape.txt")
	_, _ = w.Write([]byte("evil"))
	_ = zw.Close()
	if _, err := Inspect(badBuf.Bytes()); err == nil || !strings.Contains(err.Error(), "路径穿越") {
		t.Fatalf("expected path traversal rejection, got %v", err)
	}
}

func makeTamperedZIP(t *testing.T, orig []byte, targetName string, replacement []byte) []byte {
	t.Helper()
	zr, err := zip.NewReader(bytes.NewReader(orig), int64(len(orig)))
	if err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	zw := zip.NewWriter(&out)
	for _, f := range zr.File {
		w, err := zw.Create(f.Name)
		if err != nil {
			t.Fatal(err)
		}
		if f.Name == targetName {
			_, _ = w.Write(replacement)
			continue
		}
		rc, _ := f.Open()
		var buf bytes.Buffer
		_, _ = buf.ReadFrom(rc)
		_ = rc.Close()
		_, _ = w.Write(buf.Bytes())
	}
	_ = zw.Close()
	return out.Bytes()
}
