package syncengine

import (
	"fmt"
	"os"
	"path/filepath"

	"way2offer-web/internal/syncproto"
)

func (e *Engine) readObjectOrLibraryFallback(objectID, relPath string) ([]byte, error) {
	if plain, err := e.readCachedObject(objectID); err == nil {
		return plain, nil
	} else if !os.IsNotExist(err) {
		return nil, err
	}
	if e.libraryDir != "" && relPath != "" {
		if absPath, perr := e.libraryFileAbsPath(relPath); perr == nil {
			if diskBytes, rerr := os.ReadFile(absPath); rerr == nil {
				if oid, cerr := e.computeObjectID(diskBytes); cerr == nil && oid == objectID {
					return diskBytes, nil
				}
			}
		}
	}
	return nil, os.ErrNotExist
}

func (e *Engine) evaluateLibraryFileLedger(uid string, ledger *recordLedger) (map[string]any, bool, *tombstoneRow, []ConflictRow, []byte, error) {
	merged, deleted, tomb, conflicts := ledger.evaluate(e.repoID, "library_file", uid, e.epoch)
	if deleted {
		return merged, true, tomb, conflicts, nil, nil
	}

	// Attempt disjoint 3-way text merge if two concurrent text file edits produced an objectID conflict (T09).
	isText, _ := merged["isText"].(bool)
	recPrefix, _ := conflictIDPrefix("library_file", uid)
	objConflictID := recPrefix + "objectID"
	if isText && hasUnresolvedConflict(conflicts, objConflictID) {
		writes := ledger.Fields["objectID"]
		maxW := maximalFieldWrites(writes)
		if len(maxW) == 2 {
			id1, ok1 := maxW[0].Value.(string)
			id2, ok2 := maxW[1].Value.(string)
			baseID := commonAncestorStringBase(ledger.Base["objectID"], writes, maxW[0].opOrigin, maxW[1].opOrigin)
			if ok1 && ok2 {
				b1, err1 := e.readObjectOrLibraryFallback(id1, uid)
				b2, err2 := e.readObjectOrLibraryFallback(id2, uid)
				var bBase []byte
				if baseID != "" {
					bBase, _ = e.readObjectOrLibraryFallback(baseID, uid)
				}
				if err1 == nil && err2 == nil {
					if autoText, ok := tryDisjointTextMerge(string(bBase), string(b1), string(b2)); ok {
						plain := []byte(autoText)
						newObjID, newSHA, serr := e.stageObjectBytes(plain)
						if serr == nil {
							merged["objectID"] = newObjID
							merged["sha256"] = newSHA
							merged["size"] = int64(len(plain))
							conflicts = dropConflictByID(conflicts, objConflictID)
							return merged, false, tomb, conflicts, plain, nil
						}
					}
				}
			}
		}
	}

	objID := fmt.Sprint(merged["objectID"])
	if objID == "" || objID == "<nil>" {
		return merged, false, tomb, conflicts, nil, nil
	}
	plain, err := e.readObjectOrLibraryFallback(objID, uid)
	if err != nil {
		return merged, false, tomb, conflicts, nil, fmt.Errorf("missing cached object %s for %s: %w", objID, uid, err)
	}
	if wantSHA, ok := merged["sha256"].(string); ok && wantSHA != "" && syncproto.SHA256Hex(plain) != wantSHA {
		return merged, false, tomb, conflicts, nil, fmt.Errorf("%w: sha256 mismatch for %s", ErrCorruptedPack, uid)
	}
	return merged, false, tomb, conflicts, plain, nil
}

func maximalFieldWrites(writes []fieldWrite) []fieldWrite {
	var out []fieldWrite
	for _, w := range writes {
		dom := false
		for _, other := range writes {
			if other.dominates(w.opOrigin) {
				dom = true
				break
			}
		}
		if !dom {
			out = append(out, w)
		}
	}
	return out
}

func hasUnresolvedConflict(cs []ConflictRow, cid string) bool {
	for _, c := range cs {
		if c.ConflictID == cid && c.Resolution == "" {
			return true
		}
	}
	return false
}

func dropConflictByID(cs []ConflictRow, cid string) []ConflictRow {
	out := make([]ConflictRow, 0, len(cs))
	for _, c := range cs {
		if c.ConflictID != cid {
			out = append(out, c)
		}
	}
	return out
}

func (e *Engine) libraryFileAbsPath(rel string) (string, error) {
	if err := syncproto.VerifyNoSymlinkEscape(e.libraryDir, rel); err != nil {
		return "", err
	}
	cleaned, err := syncproto.ValidateSafeLibraryRelPath(rel)
	if err != nil {
		return "", err
	}
	return filepath.Join(e.libraryDir, filepath.FromSlash(cleaned)), nil
}
