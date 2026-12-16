package syncengine_test

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"way2offer-web/internal/syncengine"
)

func TestM4MarkdownMergeDeleteTombstoneT09AndZeroReuploadT10(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	kr, _, _, err := syncengine.CreateRepoCrypto("repo-m1", 1, "m4-pass-123")
	if err != nil {
		t.Fatal(err)
	}
	enc := syncengine.NewEncryptedRemote(rem, kr)
	a := newPeerWithRemote(t, enc, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, enc, "devB", "en", testGoal1, 3)

	// T10: Two docs reference the SAME 64 KiB PNG image; local source_path & link_questions preserved.
	imgBytes := bytes.Repeat([]byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A}, 8192)
	writeLibFile(t, a.eng.LibraryDir(), "data/project-docs.json", []byte(`{"schema_version":1,"link_questions":true,"documents":[{"id":"d1","project_id":"p1","title":"Doc1","mode":"linked","source_path":"/Users/a/repo/doc1.md","stored_file":"项目文档/p1/doc1.md"}]}`))
	writeLibFile(t, b.eng.LibraryDir(), "data/project-docs.json", []byte(`{"schema_version":1,"link_questions":false,"documents":[{"id":"d1","project_id":"p1","title":"Doc1","mode":"linked","source_path":"/Users/b/local/doc1.md","stored_file":"项目文档/p1/doc1.md"}]}`))
	writeLibFile(t, a.eng.LibraryDir(), "项目文档/p1/doc1.md", []byte("S1\nS2\nS3"))
	writeLibFile(t, a.eng.LibraryDir(), "项目文档/p1/doc2.md", []byte("Doc2 refs ![img](images/arch.png)"))
	writeLibFile(t, a.eng.LibraryDir(), "项目文档/p1/images/arch.png", imgBytes)
	writeLibFile(t, a.eng.LibraryDir(), "项目文档/p1/images/arch_copy.png", imgBytes) // identical bytes -> SAME HMAC objectID!

	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A initial library scan failed: %v", err)
	}
	res1, err := a.eng.SyncOnce(t.Context())
	if err != nil {
		t.Fatalf("A first sync failed: %v", err)
	}
	// 2 distinct markdown docs + 1 deduplicated PNG object (2 copies share 1 objectID!) = 3 objects uploaded!
	if res1.ObjectsUploaded != 3 {
		t.Fatalf("expected 3 deduplicated objects uploaded (2 docs + 1 shared PNG), got %d", res1.ObjectsUploaded)
	}
	// Edit doc1 ONLY -> MUST upload ONLY 1 object (new doc1), ZERO re-upload of unchanged PNG/doc2!
	writeLibFile(t, a.eng.LibraryDir(), "项目文档/p1/doc1.md", []byte("S1\nS2-v2\nS3"))
	if _, ok, err := a.eng.CommitLibraryScan(false); err != nil || !ok {
		t.Fatalf("A edit doc1 scan failed: %v", err)
	}
	res2, err := a.eng.SyncOnce(t.Context())
	if err != nil || res2.ObjectsUploaded != 1 {
		t.Fatalf("expected exactly 1 object uploaded when editing only doc1 (zero image re-upload), got %d err=%v", res2.ObjectsUploaded, err)
	}

	syncAll(t, a, b)
	// Verify peer B kept its own link_questions=false and local source_path while receiving synced images!
	rawB, _ := os.ReadFile(filepath.Join(b.eng.LibraryDir(), "data", "project-docs.json"))
	var regB map[string]any
	_ = json.Unmarshal(rawB, &regB)
	if regB["link_questions"] != false || regB["documents"].([]any)[0].(map[string]any)["source_path"] != "/Users/b/local/doc1.md" {
		t.Fatalf("peer B device config/source_path clobbered: %s", string(rawB))
	}
	gotImgB, _ := os.ReadFile(filepath.Join(b.eng.LibraryDir(), "项目文档/p1/images/arch.png"))
	if !bytes.Equal(gotImgB, imgBytes) {
		t.Fatalf("peer B image bytes mismatch")
	}

	// T09: Disjoint Markdown edits auto-merge; delete on A vs edit on B records delete conflict & explicit restore revives!
	writeLibFile(t, a.eng.LibraryDir(), "项目文档/p1/doc1.md", []byte("S1-A\nS2-v2\nS3"))
	writeLibFile(t, b.eng.LibraryDir(), "项目文档/p1/doc1.md", []byte("S1\nS2-v2\nS3-B"))
	_, _, _ = a.eng.CommitLibraryScan(false)
	_, _, _ = b.eng.CommitLibraryScan(false)
	syncAll(t, a, b)
	mdA, _ := os.ReadFile(filepath.Join(a.eng.LibraryDir(), "项目文档/p1/doc1.md"))
	mdB, _ := os.ReadFile(filepath.Join(b.eng.LibraryDir(), "项目文档/p1/doc1.md"))
	if string(mdA) != "S1-A\nS2-v2\nS3-B" || string(mdB) != "S1-A\nS2-v2\nS3-B" {
		t.Fatalf("disjoint markdown auto-merge failed: A=%q B=%q", string(mdA), string(mdB))
	}

	// Delete on A vs edit on B -> tombstone removes file on both + records delete conflict -> restore revives!
	_ = os.Remove(filepath.Join(a.eng.LibraryDir(), "项目文档/p1/doc1.md"))
	writeLibFile(t, b.eng.LibraryDir(), "项目文档/p1/doc1.md", []byte("S1-A\nS2-RESTORED\nS3-B"))
	_, _, _ = a.eng.CommitLibraryScan(false)
	_, _, _ = b.eng.CommitLibraryScan(false)
	syncAll(t, a, b)
	if _, err := os.Stat(filepath.Join(b.eng.LibraryDir(), "项目文档/p1/doc1.md")); !os.IsNotExist(err) {
		t.Fatalf("deleted markdown resurrected on B")
	}
	cs, _ := b.eng.Conflicts(true)
	if len(cs) != 1 || !strings.HasPrefix(cs[0].ConflictID, "delete:library_file:") {
		t.Fatalf("expected delete:library_file conflict, got %+v", cs)
	}
	if _, err := b.eng.ResolveConflict(syncengine.ConflictResolveInput{ConflictID: cs[0].ConflictID, Restore: true}); err != nil {
		t.Fatalf("restore markdown conflict failed: %v", err)
	}
	syncAll(t, a, b)
	restoredA, _ := os.ReadFile(filepath.Join(a.eng.LibraryDir(), "项目文档/p1/doc1.md"))
	if string(restoredA) != "S1-A\nS2-RESTORED\nS3-B" {
		t.Fatalf("restored markdown did not propagate to A: %q", string(restoredA))
	}
}
