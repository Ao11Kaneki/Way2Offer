package syncengine_test

import (
	"encoding/json"
	"errors"
	"os"
	"strings"
	"testing"

	"way2offer-web/internal/syncengine"
	"way2offer-web/internal/syncproto"
)

func readQuickNotesMap(t *testing.T, path string) map[string]map[string]any {
	t.Helper()
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read quick-notes: %v", err)
	}
	var doc struct {
		Notes []map[string]any `json:"notes"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatalf("unmarshal quick-notes: %v", err)
	}
	out := map[string]map[string]any{}
	for _, n := range doc.Notes {
		out[strings.ToLower(n["id"].(string))] = n
	}
	return out
}

func TestM3QuickNotesDisjointMergeConflictResolveAndDeleteRestore(t *testing.T) {
	rem := syncengine.NewMemoryRemote()
	a := newPeerWithRemote(t, rem, "devA", "zh", testGoal1, 3)
	b := newPeerWithRemote(t, rem, "devB", "en", testGoal1, 3)

	noteID := "77777777-7777-4777-8777-777777777771"
	qn := func(title, content string) []byte {
		b, _ := json.Marshal(map[string]any{
			"version": 1,
			"notes": []map[string]any{{
				"id": noteID, "title": title, "content": content,
				"dayKey": "2026-12-14", "createdAt": "2026-12-14T10:00:00Z", "updatedAt": "2026-12-14T10:00:00Z",
			}},
		})
		return b
	}

	// 1. Create on A -> syncs to B.
	if _, committed, err := a.eng.CommitQuickNotesDiff(qn("面经笔记", "Line1\nLine2\nLine3")); err != nil || !committed {
		t.Fatalf("create quicknote failed: committed=%v err=%v", committed, err)
	}
	syncAll(t, a, b)
	if got := readQuickNotesMap(t, b.eng.QuickNotesPath())[noteID]["title"]; got != "面经笔记" {
		t.Fatalf("expected note synced to B, got %v", got)
	}

	// 2. Disjoint 3-way text merge: A edits Line1, B edits Line3 -> auto-merge with 0 conflicts!
	_, _, _ = a.eng.CommitQuickNotesDiff(qn("面经笔记", "Line1-A\nLine2\nLine3"))
	_, _, _ = b.eng.CommitQuickNotesDiff(qn("面经笔记", "Line1\nLine2\nLine3-B"))
	syncAll(t, a, b)
	gotA := readQuickNotesMap(t, a.eng.QuickNotesPath())[noteID]["content"]
	gotB := readQuickNotesMap(t, b.eng.QuickNotesPath())[noteID]["content"]
	if gotA != "Line1-A\nLine2\nLine3-B" || gotB != "Line1-A\nLine2\nLine3-B" {
		t.Fatalf("disjoint text merge failed: A=%q B=%q", gotA, gotB)
	}
	if cs, _ := a.eng.Conflicts(true); len(cs) != 0 {
		t.Fatalf("expected 0 conflicts after disjoint text merge, got %+v", cs)
	}

	// 2b. Disjoint pin toggle on A + title edit on B merges cleanly without conflict!
	qnPinned := func(title, content string, pinned bool) []byte {
		raw, _ := json.Marshal(map[string]any{
			"version": 1,
			"notes": []map[string]any{{
				"id": noteID, "title": title, "content": content, "pinned": pinned,
				"dayKey": "2026-12-14", "createdAt": "2026-12-14T10:00:00Z", "updatedAt": "2026-12-14T10:00:00Z",
			}},
		})
		return raw
	}
	_, _, _ = a.eng.CommitQuickNotesDiff(qnPinned("面经笔记", "Line1-A\nLine2\nLine3-B", true))
	_, _, _ = b.eng.CommitQuickNotesDiff(qnPinned("面经置顶笔记", "Line1-A\nLine2\nLine3-B", false))
	syncAll(t, a, b)
	if readQuickNotesMap(t, b.eng.QuickNotesPath())[noteID]["pinned"] != true || readQuickNotesMap(t, a.eng.QuickNotesPath())[noteID]["title"] != "面经置顶笔记" {
		t.Fatalf("disjoint pin+title merge failed: A=%v B=%v", readQuickNotesMap(t, a.eng.QuickNotesPath())[noteID], readQuickNotesMap(t, b.eng.QuickNotesPath())[noteID])
	}
	if cs, _ := a.eng.Conflicts(true); len(cs) != 0 {
		t.Fatalf("expected 0 conflicts after pin+title merge, got %+v", cs)
	}
	// Reset title back for subsequent steps
	_, _, _ = a.eng.CommitQuickNotesDiff(qnPinned("面经笔记", "Line1-A\nLine2\nLine3-B", true))
	syncAll(t, a, b)

	// 3. Overlapping edit on Line2 -> conflict + stale digest 409 check + resolve!
	_, _, _ = a.eng.CommitQuickNotesDiff(qn("面经笔记", "Line1-A\nLine2-A\nLine3-B"))
	_, _, _ = b.eng.CommitQuickNotesDiff(qn("面经笔记", "Line1-A\nLine2-B\nLine3-B"))
	syncAll(t, a, b)
	cs, _ := a.eng.Conflicts(true)
	if len(cs) != 1 {
		t.Fatalf("expected 1 overlapping text conflict, got %+v", cs)
	}
	if _, err := a.eng.ResolveConflict(syncengine.ConflictResolveInput{
		ConflictID: cs[0].ConflictID, ExpectedVariantsDigest: "wrong-digest",
	}); !errors.Is(err, syncengine.ErrConflictStale) {
		t.Fatalf("expected ErrConflictStale on mismatched digest, got %v", err)
	}
	digest := syncproto.SHA256Hex([]byte(cs[0].Variants))
	if _, err := a.eng.ResolveConflict(syncengine.ConflictResolveInput{
		ConflictID: cs[0].ConflictID, ExpectedVariantsDigest: digest,
		ChosenFields: map[string]any{"content": "Line1-A\nLine2-Final\nLine3-B"},
	}); err != nil {
		t.Fatalf("ResolveConflict failed: %v", err)
	}
	syncAll(t, a, b)
	if readQuickNotesMap(t, b.eng.QuickNotesPath())[noteID]["content"] != "Line1-A\nLine2-Final\nLine3-B" {
		t.Fatalf("resolved content did not sync to B")
	}
	if cs, _ := b.eng.Conflicts(true); len(cs) != 0 {
		t.Fatalf("expected 0 conflicts on B after resolve, got %+v", cs)
	}

	// 4. Delete on A vs edit on B -> tombstone + conflict -> explicit restore revives on both!
	_, _, _ = a.eng.CommitQuickNotesDiff([]byte(`{"version":1,"notes":[]}`))
	_, _, _ = b.eng.CommitQuickNotesDiff(qn("恢复版标题", "Line1-A\nLine2-Final\nLine3-B"))
	syncAll(t, a, b)
	if len(readQuickNotesMap(t, a.eng.QuickNotesPath())) != 0 || len(readQuickNotesMap(t, b.eng.QuickNotesPath())) != 0 {
		t.Fatalf("deleted note must not silently resurrect")
	}
	cs, _ = b.eng.Conflicts(true)
	if len(cs) != 1 || !strings.HasPrefix(cs[0].ConflictID, "delete:quick_note:") {
		t.Fatalf("expected delete:quick_note conflict, got %+v", cs)
	}
	if _, err := b.eng.ResolveConflict(syncengine.ConflictResolveInput{
		ConflictID: cs[0].ConflictID, Restore: true,
	}); err != nil {
		t.Fatalf("restore conflict failed: %v", err)
	}
	syncAll(t, a, b)
	if got := readQuickNotesMap(t, a.eng.QuickNotesPath())[noteID]["title"]; got != "恢复版标题" {
		t.Fatalf("restored note did not propagate to A, got %v", got)
	}
}
