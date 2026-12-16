package syncengine

import (
	"encoding/json"
	"fmt"
	"os"

	"way2offer-web/internal/syncproto"
)

type libraryApplyResult struct {
	Files       []walFileWrite
	DeletePaths []string
	Entities    []EntityRow
	Conflicts   []ConflictRow
	Superseded  []string
	Tombstones  []tombstoneRow
}

func ledgerCreatorDevice(l *recordLedger) string {
	if l.CreatorDevice != "" {
		return l.CreatorDevice
	}
	bestDev := ""
	var bestSeq uint64 = ^uint64(0)
	for _, ws := range l.Fields {
		for _, w := range ws {
			if bestDev == "" || w.Seq < bestSeq || (w.Seq == bestSeq && w.DeviceID < bestDev) {
				bestDev = w.DeviceID
				bestSeq = w.Seq
			}
		}
	}
	return bestDev
}

func (e *Engine) applyLibraryOps(ops []Operation, tx Transaction, txEnts map[string]EntityRow) (libraryApplyResult, error) {
	var res libraryApplyResult
	docs := map[string]any{}
	if e.libraryDir != "" {
		if _, statErr := os.Stat(e.libraryDir); statErr == nil {
			canon, _, _, err := syncproto.CanonicalizeLibraryDir(e.libraryDir)
			if err != nil {
				return res, fmt.Errorf("%w: %v", ErrLibraryValidationFailed, err)
			}
			if d, ok := canon["documents"].(map[string]any); ok {
				docs = d
			}
		}
	}

	// Load existing bank_question & personal_interview metadata if any bank op is present.
	qFieldsByUID := map[string]map[string]any{}
	qCreatorByUID := map[string]string{}
	qRowsByUID := map[string]EntityRow{}
	piCreatorByID := map[string]string{}
	needBankReconcile := false
	for _, op := range ops {
		if op.EntityKind == "bank_question" || op.EntityKind == "personal_interview" ||
			op.EntityKind == "interview_plan" || op.EntityKind == "interview_memorization" || op.EntityKind == "interview_session" {
			needBankReconcile = true
			break
		}
	}
	if needBankReconcile {
		if rows, err := e.store.ListEntitiesByKind(e.store.db, e.repoID, "bank_question"); err == nil {
			for _, r := range rows {
				var l recordLedger
				if json.Unmarshal([]byte(r.FieldVersions), &l) == nil {
					m, del, _, _ := l.evaluate(e.repoID, "bank_question", r.UID, e.epoch)
					if !del {
						qFieldsByUID[r.UID] = m
						qCreatorByUID[r.UID] = ledgerCreatorDevice(&l)
						qRowsByUID[r.UID] = r
					}
				}
			}
		}
		if rows, err := e.store.ListEntitiesByKind(e.store.db, e.repoID, "personal_interview"); err == nil {
			for _, r := range rows {
				var l recordLedger
				if json.Unmarshal([]byte(r.FieldVersions), &l) == nil {
					piCreatorByID[r.UID] = ledgerCreatorDevice(&l)
				}
			}
		}
	}

	touchedDocs := map[string]bool{}
	touchedPerFile := map[string]string{}
	deletedPerFile := map[string]string{}
	touchedFileWrites := map[string]walFileWrite{}
	deletedFiles := map[string]bool{}

	for _, op := range ops {
		if !isLibraryEntityKind(op.EntityKind) {
			continue
		}
		origin := opOrigin{OpID: op.OpID, DeviceID: tx.DeviceID, Seq: uint64(tx.Seq), DependsOn: tx.DependsOn}
		kind, uid := op.EntityKind, op.UID
		ledger, err := e.loadRecordLedger(kind, uid, nil, txEnts)
		if err != nil {
			return res, err
		}
		switch op.Kind {
		case OpRecordCreate:
			if ledger.hasActiveDeleteDominatedBy(origin) {
				ledger.addDelete(origin, true)
			}
			ledger.addPatch(origin, op.Fields)
		case OpRecordPatch:
			ledger.addPatch(origin, op.Fields)
		case OpRecordDelete:
			ledger.addDelete(origin, false)
		case OpConflictResolve:
			if restore, _ := op.Resolution["restore"].(bool); restore {
				ledger.addDelete(origin, true)
			}
			if fields, ok := op.Resolution["fields"].(map[string]any); ok && len(fields) > 0 {
				ledger.addPatch(origin, fields)
			}
			if del, _ := op.Resolution["keepDeleted"].(bool); del {
				ledger.addDelete(origin, false)
			}
		}

		var (
			merged    map[string]any
			deleted   bool
			tomb      *tombstoneRow
			conflicts []ConflictRow
		)
		if kind == "library_file" {
			var plain []byte
			merged, deleted, tomb, conflicts, plain, err = e.evaluateLibraryFileLedger(uid, &ledger)
			if err != nil {
				return res, err
			}
			absPath, perr := e.libraryFileAbsPath(uid)
			if perr != nil {
				return res, perr
			}
			if deleted {
				delete(touchedFileWrites, absPath)
				deletedFiles[absPath] = true
			} else if plain != nil {
				delete(deletedFiles, absPath)
				bh, _ := fileSHA256(absPath)
				touchedFileWrites[absPath] = walFileWrite{TargetPath: absPath, BeforeHash: bh, AfterBytes: plain}
			}
		} else {
			merged, deleted, tomb, conflicts = ledger.evaluate(e.repoID, kind, uid, e.epoch)
			if kind == "bank_question" {
				if deleted {
					delete(qFieldsByUID, uid)
				} else {
					qFieldsByUID[uid] = merged
					qCreatorByUID[uid] = ledgerCreatorDevice(&ledger)
				}
				touchedDocs["data/bank.json"] = true
			} else {
				applyLibraryDocEntity(docs, kind, uid, merged, deleted)
				if kind == "personal_interview" {
					piCreatorByID[uid] = ledgerCreatorDevice(&ledger)
				}
				markTouchedLibraryDoc(kind, uid, deleted, touchedDocs, touchedPerFile, deletedPerFile)
			}
		}

		recPrefix, delCID := conflictIDPrefix(kind, uid)
		active := map[string]bool{}
		for _, c := range conflicts {
			if c.Resolution == "" {
				active[c.ConflictID] = true
			}
		}
		for k := range ledger.Fields {
			if cid := recPrefix + k; !active[cid] {
				res.Superseded = append(res.Superseded, cid)
			}
		}
		if !active[delCID] {
			res.Superseded = append(res.Superseded, delCID)
		}
		if op.Kind == OpConflictResolve && op.ConflictID != "" && !active[op.ConflictID] {
			res.Superseded = append(res.Superseded, op.ConflictID)
		}
		ledger.compact(kind)
		fvBytes, _ := json.Marshal(ledger)
		baseBytes, _ := syncproto.CanonicalJSON(ledger.Base)
		localID := uid
		if kind == "bank_question" && !deleted {
			if qid := fmt.Sprint(merged["id"]); qid != "" && qid != "<nil>" {
				localID = qid
			}
		}
		er := EntityRow{
			RepoID: e.repoID, Kind: kind, UID: uid, LocalID: localID,
			BaseHash: syncproto.SHA256Hex(baseBytes), BaseValue: string(baseBytes), FieldVersions: string(fvBytes),
		}
		res.Entities = append(res.Entities, er)
		txEnts[entKey(kind, uid)] = er
		if kind == "bank_question" {
			qRowsByUID[uid] = er
		}
		res.Conflicts = append(res.Conflicts, conflicts...)
		if tomb != nil {
			res.Tombstones = append(res.Tombstones, *tomb)
		}
	}

	if needBankReconcile {
		bank, _ := docs["data/bank.json"].(map[string]any)
		if bank == nil {
			bank = map[string]any{"schema_version": 1}
			docs["data/bank.json"] = bank
		}
		reassigned := reconcileBankQuestionIDs(qFieldsByUID, qCreatorByUID, piCreatorByID, bank)
		if touchedDocs["data/bank.json"] || len(reassigned) > 0 {
			rebuildBankQuestionsSlice(bank, qFieldsByUID)
			if len(reassigned) > 0 {
				touchedDocs["data/bank.json"] = true
			}
		}
		devRewrite := map[string]map[string]string{}
		for _, ra := range reassigned {
			if row, ok := qRowsByUID[ra.UID]; ok {
				row.LocalID = ra.NewID
				res.Entities = append(res.Entities, row)
			}
			if ra.CreatorDevice != "" {
				if devRewrite[ra.CreatorDevice] == nil {
					devRewrite[ra.CreatorDevice] = map[string]string{}
				}
				devRewrite[ra.CreatorDevice][ra.OldID] = ra.NewID
			}
		}
		if len(devRewrite) > 0 {
			for _, ivKind := range []string{"interview_plan", "interview_memorization", "interview_session"} {
				rows, _ := e.store.ListEntitiesByKind(e.store.db, e.repoID, ivKind)
				seen := map[string]bool{}
				for _, r := range rows {
					if ov, ok := txEnts[entKey(ivKind, r.UID)]; ok {
						r = ov
					}
					seen[r.UID] = true
					var l recordLedger
					if json.Unmarshal([]byte(r.FieldVersions), &l) == nil {
						if rw := devRewrite[ledgerCreatorDevice(&l)]; len(rw) > 0 {
							if doc, ok := docs[r.UID].(map[string]any); ok && rewriteInterviewDocQuestionRefs(ivKind, doc, rw) {
								touchedPerFile[r.UID] = ivKind
							}
						}
					}
				}
				for _, er := range txEnts {
					if er.Kind != ivKind || seen[er.UID] {
						continue
					}
					var l recordLedger
					if json.Unmarshal([]byte(er.FieldVersions), &l) == nil {
						if rw := devRewrite[ledgerCreatorDevice(&l)]; len(rw) > 0 {
							if doc, ok := docs[er.UID].(map[string]any); ok && rewriteInterviewDocQuestionRefs(ivKind, doc, rw) {
								touchedPerFile[er.UID] = ivKind
							}
						}
					}
				}
			}
		}
	}

	if err := e.materializeTouchedLibraryDocs(docs, touchedDocs, touchedPerFile, deletedPerFile, &res); err != nil {
		return res, err
	}
	for _, fw := range touchedFileWrites {
		res.Files = append(res.Files, fw)
	}
	for p := range deletedFiles {
		res.DeletePaths = append(res.DeletePaths, p)
	}
	return res, nil
}
