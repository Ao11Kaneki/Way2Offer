package syncengine

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/syncproto"
)

const maxObjectsPerLibraryTx = 20

func libraryFileSyncPriority(rel string) int {
	switch {
	case strings.HasPrefix(rel, "个人简历/"):
		return 0
	case strings.HasPrefix(rel, "项目文档/"), strings.HasPrefix(rel, "实习正职文档/"), strings.HasPrefix(rel, "题目图片/"):
		return 1
	case strings.HasPrefix(rel, "面经/应用草稿/"):
		return 2
	default:
		return 3
	}
}

var allLibraryEntityKinds = []string{
	"bank_meta", "bank_project", "bank_experience", "bank_question", "personal_interview",
	"project_doc", "experience_doc", "resume", "job_description", "job_board", "job_application",
	"batch_draft", "import_record", "library_file",
	"interview_plan", "interview_session", "interview_memorization", "free_session",
}

// CommitLibraryScan scans LibraryDir under .bank-write.lock, validates schema & pending gates,
// stages only new/modified content-addressed blobs, and commits all semantic diffs atomically
// in ONE transaction (Section 6.2 / T07 / T10).
func (e *Engine) CommitLibraryScan(allowMassDelete bool) (retTx Transaction, retCommitted bool, retErr error) {
	if e.libraryDir == "" {
		return Transaction{}, false, nil
	}
	unlock, err := CheckLibraryReady(e.libraryDir)
	if err != nil {
		e.mu.Lock()
		e.lastScannedLibFP = ""
		e.mu.Unlock()
		return Transaction{}, false, err
	}
	defer unlock()

	fp, maxMtime := libraryStatFingerprint(e.libraryDir)
	e.mu.Lock()
	if !allowMassDelete && fp != "" && fp == e.lastScannedLibFP && !e.lastScanAt.IsZero() && maxMtime.Before(e.lastScanAt.Add(-time.Second)) {
		e.mu.Unlock()
		return Transaction{}, false, nil
	}
	e.mu.Unlock()

	scanStarted := time.Now()
	defer func() {
		e.mu.Lock()
		if retErr == nil && fp != "" {
			e.lastScannedLibFP = fp
			e.lastScanAt = scanStarted
		} else {
			e.lastScannedLibFP = ""
		}
		e.mu.Unlock()
	}()

	beforeEnts, localIDToUID, prevQCount := e.loadLibraryBaselineEntities()
	if _, statErr := os.Stat(e.libraryDir); os.IsNotExist(statErr) {
		if prevQCount > 0 && !allowMassDelete {
			return Transaction{}, false, ErrLibraryMassDeletionGuard
		}
		return Transaction{}, false, nil
	}

	canon, _, _, err := syncproto.CanonicalizeLibraryDir(e.libraryDir)
	if err != nil {
		return Transaction{}, false, fmt.Errorf("%w: %v", ErrLibraryValidationFailed, err)
	}
	docs, _ := canon["documents"].(map[string]any)
	blobs, _ := canon["blobs"].(map[string]any)
	if err := validateLibraryDocs(docs); err != nil {
		return Transaction{}, false, err
	}

	// Mass-deletion safety guard (Section 6.2 L194).
	curQCount := 0
	if bank, ok := docs["data/bank.json"].(map[string]any); ok {
		if qs, ok := bank["questions"].([]any); ok {
			curQCount = len(qs)
		}
	}
	if !allowMassDelete && prevQCount >= 10 && (curQCount == 0 || curQCount*2 < prevQCount) {
		return Transaction{}, false, ErrLibraryMassDeletionGuard
	}

	afterEnts := extractLibraryDocEntities(docs, func(localID, section, title string) string {
		if uid, ok := localIDToUID[localID]; ok {
			return uid
		}
		// Derive deterministic UID from (id, section, title) so peers initialized from the same backup
		// merge cleanly without duplicating questions, while distinct offline questions colliding on ID
		// still get distinct UIDs and renumber deterministically (T08).
		uid := "q-" + syncproto.SHA256Hex([]byte(localID+"\x00"+section+"\x00"+title))[:24]
		localIDToUID[localID] = uid
		return uid
	})

	var stagedObjects []string
	seenObj := map[string]bool{}
	for rel, rawMeta := range blobs {
		meta, ok := rawMeta.(map[string]any)
		if !ok {
			continue
		}
		sha := fmt.Sprint(meta["sha256"])
		size := toInt64Any(meta["size"])
		// Reuse existing objectID without touching disk bytes when sha256 is unchanged (T10).
		if prev, hasPrev := beforeEnts[entKey("library_file", rel)]; hasPrev && fmt.Sprint(prev.Fields["sha256"]) == sha {
			afterEnts[entKey("library_file", rel)] = prev
			continue
		}
		absPath, perr := e.libraryFileAbsPath(rel)
		if perr != nil {
			return Transaction{}, false, perr
		}
		plain, rerr := os.ReadFile(absPath)
		if rerr != nil {
			return Transaction{}, false, rerr
		}
		objID, gotSHA, serr := e.stageObjectBytes(plain)
		if serr != nil {
			return Transaction{}, false, serr
		}
		if !seenObj[objID] {
			seenObj[objID] = true
			stagedObjects = append(stagedObjects, objID)
		}
		afterEnts[entKey("library_file", rel)] = entityRef{
			Kind: "library_file", UID: rel,
			Fields: map[string]any{
				"path": rel, "isText": isTextLibraryPath(rel),
				"size": size, "sha256": gotSHA, "objectID": objID,
			},
		}
	}

	if !allowMassDelete {
		prevProjects, curProjects := 0, 0
		prevFiles, curFiles := 0, 0
		prevImports, curImports := 0, 0
		prevJobApps, curJobApps := 0, 0
		hadBeforeJobBoard, hasAfterJobBoard := false, false
		for _, ref := range beforeEnts {
			switch ref.Kind {
			case "bank_project":
				prevProjects++
			case "library_file":
				prevFiles++
			case "import_record":
				prevImports++
			case "job_application":
				prevJobApps++
			case "job_board":
				hadBeforeJobBoard = true
			}
		}
		for _, ref := range afterEnts {
			switch ref.Kind {
			case "bank_project":
				curProjects++
			case "library_file":
				curFiles++
			case "import_record":
				curImports++
			case "job_application":
				curJobApps++
			case "job_board":
				hasAfterJobBoard = true
			}
		}
		if (prevProjects > 0 && curProjects == 0 && curQCount > 0) ||
			(prevFiles >= 10 && curFiles == 0) ||
			(prevImports >= 20 && curImports*2 < prevImports) ||
			(hadBeforeJobBoard && !hasAfterJobBoard && prevJobApps > 0) ||
			(prevJobApps >= 10 && curJobApps == 0) ||
			(len(beforeEnts) >= 20 && len(afterEnts)*2 < len(beforeEnts)) {
			return Transaction{}, false, ErrLibraryMassDeletionGuard
		}
	}

	ops := diffEntityMaps(beforeEnts, afterEnts, nil)
	if len(ops) == 0 {
		return Transaction{}, false, nil
	}
	if len(stagedObjects) <= maxObjectsPerLibraryTx {
		tx, err := e.commitLocalOpsWithOpts(ops, stagedObjects, true)
		return tx, err == nil, err
	}
	// Large initial/bulk scan: publish structured docs (bank, JDs, resumes, records) first with 0 blobs,
	// then prioritize resumes/docs ahead of bulk raw-interview attachments in small object chunks.
	var docOps, fileOps []Operation
	for _, op := range ops {
		if op.EntityKind == "library_file" {
			fileOps = append(fileOps, op)
		} else {
			docOps = append(docOps, op)
		}
	}
	var lastTx Transaction
	committed := false
	if len(docOps) > 0 {
		tx, err := e.commitLocalOpsWithOpts(docOps, nil, true)
		if err != nil {
			return Transaction{}, committed, err
		}
		lastTx, committed = tx, true
	}
	sort.Slice(fileOps, func(i, j int) bool {
		pi, pj := libraryFileSyncPriority(fileOps[i].UID), libraryFileSyncPriority(fileOps[j].UID)
		if pi != pj {
			return pi < pj
		}
		return fileOps[i].UID < fileOps[j].UID
	})
	for i := 0; i < len(fileOps); {
		var chunkOps []Operation
		var chunkObjs []string
		chunkSeen := map[string]bool{}
		for i < len(fileOps) {
			op := fileOps[i]
			oid, _ := op.Fields["objectID"].(string)
			needNew := oid != "" && seenObj[oid] && !chunkSeen[oid]
			if len(chunkOps) > 0 && needNew && len(chunkObjs) >= maxObjectsPerLibraryTx {
				break
			}
			chunkOps = append(chunkOps, op)
			if needNew {
				chunkSeen[oid] = true
				chunkObjs = append(chunkObjs, oid)
			}
			i++
		}
		tx, err := e.commitLocalOpsWithOpts(chunkOps, chunkObjs, true)
		if err != nil {
			return lastTx, committed, err
		}
		lastTx, committed = tx, true
	}
	return lastTx, committed, nil
}

func (e *Engine) loadLibraryBaselineEntities() (map[string]entityRef, map[string]string, int) {
	e.mu.Lock()
	defer e.mu.Unlock()
	ents := map[string]entityRef{}
	localIDToUID := map[string]string{}
	qCount := 0
	for _, kind := range allLibraryEntityKinds {
		rows, err := e.store.ListEntitiesByKind(e.store.db, e.repoID, kind)
		if err != nil {
			continue
		}
		for _, r := range rows {
			var l recordLedger
			if json.Unmarshal([]byte(r.FieldVersions), &l) != nil {
				continue
			}
			merged, del, _, _ := l.evaluate(e.repoID, kind, r.UID, e.epoch)
			if del {
				continue
			}
			ents[entKey(kind, r.UID)] = entityRef{Kind: kind, UID: r.UID, Fields: merged}
			if kind == "bank_question" {
				qCount++
				if r.LocalID != "" {
					localIDToUID[r.LocalID] = r.UID
				} else if id := fmt.Sprint(merged["id"]); id != "" && id != "<nil>" {
					localIDToUID[id] = r.UID
				}
			}
		}
	}
	return ents, localIDToUID, qCount
}

func libraryStatFingerprint(libDir string) (string, time.Time) {
	if _, err := os.Stat(libDir); err != nil {
		return "", time.Time{}
	}
	var lines []string
	var maxMtime time.Time
	record := func(rel string, fi os.FileInfo) {
		mt := fi.ModTime()
		if mt.After(maxMtime) {
			maxMtime = mt
		}
		lines = append(lines, fmt.Sprintf("%s|%d|%d", rel, fi.Size(), mt.UnixNano()))
	}
	singleFiles := []string{
		"data/bank.json", "data/project-docs.json", "data/experience-docs.json",
		"data/resumes.json", "data/job_descriptions.json", "data/job_board.json", "面经/批量草稿.json",
	}
	for _, rel := range singleFiles {
		if fi, err := os.Stat(filepath.Join(libDir, filepath.FromSlash(rel))); err == nil && !fi.IsDir() {
			record(rel, fi)
		}
	}
	jsonDirs := []string{"data/plans", "练习记录/sessions", "练习记录/memorization", "练习记录/free_sessions", "面经/导入记录"}
	for _, sub := range jsonDirs {
		entries, err := os.ReadDir(filepath.Join(libDir, filepath.FromSlash(sub)))
		if err != nil {
			continue
		}
		for _, de := range entries {
			if de.IsDir() || !strings.HasSuffix(de.Name(), ".json") {
				continue
			}
			if fi, err := de.Info(); err == nil {
				record(sub+"/"+de.Name(), fi)
			}
		}
	}
	blobDirs := []string{"项目文档", "实习正职文档", "个人简历", "面经/原文", "面经/应用草稿", "面经/.待识别图片", "题目图片"}
	for _, sub := range blobDirs {
		root := filepath.Join(libDir, filepath.FromSlash(sub))
		_ = filepath.WalkDir(root, func(p string, d fs.DirEntry, walkErr error) error {
			if walkErr != nil {
				return nil
			}
			name := d.Name()
			if name == ".DS_Store" || name == "__pycache__" || strings.HasSuffix(strings.ToLower(name), ".pyc") {
				if d.IsDir() {
					return filepath.SkipDir
				}
				return nil
			}
			if d.IsDir() || d.Type()&os.ModeSymlink != 0 {
				return nil
			}
			if fi, err := d.Info(); err == nil {
				if rel, err := filepath.Rel(libDir, p); err == nil {
					record(filepath.ToSlash(rel), fi)
				}
			}
			return nil
		})
	}
	sort.Strings(lines)
	return syncproto.SHA256Hex([]byte(strings.Join(lines, "\n"))), maxMtime
}
