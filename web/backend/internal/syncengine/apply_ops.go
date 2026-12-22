package syncengine

import (
	"fmt"
	"os"
	"strings"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

// CommitLocalOps applies a batch of local business intent ops through the 4-stage WAL.
func (e *Engine) CommitLocalOps(ops []Operation) (Transaction, error) {
	return e.commitLocalOpsWithObjects(ops, nil)
}

func (e *Engine) commitLocalOpsWithObjects(ops []Operation, objects []string) (Transaction, error) {
	return e.commitLocalOpsWithOpts(ops, objects, false)
}

func (e *Engine) commitLocalOpsWithOpts(ops []Operation, objects []string, skipLibFileWrite bool) (Transaction, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	if len(ops) == 0 {
		return Transaction{}, fmt.Errorf("empty operations")
	}
	for i := range ops {
		if !KnownOpKind(ops[i].Kind) {
			return Transaction{}, fmt.Errorf("%w: %s", ErrUpgradeRequired, ops[i].Kind)
		}
		if ops[i].EntityKind != "" && !KnownEntityKind(ops[i].EntityKind) {
			return Transaction{}, fmt.Errorf("%w: unknown entity kind %q", ErrUpgradeRequired, ops[i].EntityKind)
		}
		if ops[i].OpID == "" {
			ops[i].OpID = "op-" + strings.ToLower(quota.NewUUID())
		}
	}
	vec, err := e.KnownVector()
	if err != nil {
		return Transaction{}, err
	}
	if objects == nil {
		objects = []string{}
	}
	tx := Transaction{
		Protocol:   ProtocolVersion,
		RepoID:     e.repoID,
		Epoch:      e.epoch,
		DeviceID:   e.deviceID,
		Seq:        0, // assigned atomically in commitMetadataTx
		TxID:       "tx-" + e.deviceID + "-" + strings.ToLower(quota.NewUUID())[:8],
		DependsOn:  vec,
		Operations: ops,
		Objects:    objects,
	}
	return e.applyTxLockedFull(tx, "local", nil, nil, skipLibFileWrite)
}

func (e *Engine) applyTxLocked(tx Transaction, origin string, peerUpdate *PeerState) (Transaction, error) {
	return e.applyTxLockedFull(tx, origin, peerUpdate, nil, false)
}

func (e *Engine) applyTxLockedWithSettings(tx Transaction, origin string, peerUpdate *PeerState, localSettingsRaw []byte) (Transaction, error) {
	return e.applyTxLockedFull(tx, origin, peerUpdate, localSettingsRaw, false)
}

func (e *Engine) applyTxLockedFull(tx Transaction, origin string, peerUpdate *PeerState, localSettingsRaw []byte, skipLibFileWrite bool) (Transaction, error) {
	if tx.Protocol > ProtocolVersion {
		return tx, fmt.Errorf("%w: tx protocol %d > %d", ErrUpgradeRequired, tx.Protocol, ProtocolVersion)
	}
	var appliedRows []appliedOpRow
	var freshOps []Operation
	for _, op := range tx.Operations {
		if !KnownOpKind(op.Kind) {
			return tx, fmt.Errorf("%w: unknown op kind %q", ErrUpgradeRequired, op.Kind)
		}
		if op.EntityKind != "" && !KnownEntityKind(op.EntityKind) {
			return tx, fmt.Errorf("%w: unknown entity kind %q", ErrUpgradeRequired, op.EntityKind)
		}
		digest, err := op.Digest()
		if err != nil {
			return tx, err
		}
		already, err := e.store.CheckApplied(e.store.db, e.repoID, op.OpID, digest)
		if err != nil {
			return tx, err
		}
		if already {
			continue
		}
		appliedRows = append(appliedRows, appliedOpRow{OpID: op.OpID, Digest: digest})
		freshOps = append(freshOps, op)
	}

	// All ops already applied idempotently: advance peer cursor if remote and return.
	if len(freshOps) == 0 {
		if peerUpdate != nil {
			if err := e.store.UpsertPeer(e.store.db, *peerUpdate); err != nil {
				return tx, err
			}
		}
		return tx, nil
	}

	var touchWS, touchQN, touchLib bool
	for _, op := range freshOps {
		switch {
		case op.EntityKind == "quick_note":
			touchQN = true
		case isLibraryEntityKind(op.EntityKind):
			touchLib = true
		default:
			touchWS = true
		}
	}

	wsPath := e.WorkspacePath()
	qnPath := e.QuickNotesPath()
	var beforeWSRaw, beforeQNRaw []byte
	var beforeWSHash, beforeQNHash string
	var wsCanon, qnCanon map[string]any
	var err error

	if touchWS {
		beforeWSRaw, err = os.ReadFile(wsPath)
		if err != nil {
			return tx, fmt.Errorf("read workspace: %w", err)
		}
		beforeWSHash = syncproto.SHA256Hex(beforeWSRaw)
		wsCanon, _, _, err = syncproto.CanonicalizeWorkspace(beforeWSRaw)
		if err != nil {
			return tx, fmt.Errorf("canonicalize workspace: %w", err)
		}
	}
	if touchQN {
		beforeQNRaw, err = os.ReadFile(qnPath)
		if os.IsNotExist(err) {
			beforeQNRaw = []byte(`{"version":1,"notes":[]}`)
			beforeQNHash = ""
		} else if err != nil {
			return tx, fmt.Errorf("read quick-notes: %w", err)
		} else {
			beforeQNHash = syncproto.SHA256Hex(beforeQNRaw)
		}
		qnCanon, _, _, err = syncproto.CanonicalizeQuickNotes(beforeQNRaw)
		if err != nil {
			return tx, fmt.Errorf("canonicalize quick-notes: %w", err)
		}
	}

	var entities []EntityRow
	txEnts := map[string]EntityRow{}
	var conflicts []ConflictRow
	var superseded []string
	var tombstones []tombstoneRow
	for _, op := range freshOps {
		if isLibraryEntityKind(op.EntityKind) {
			continue
		}
		er, cs, sup, ts, err := e.applyOpInTx(wsCanon, beforeWSRaw, qnCanon, tx, op, txEnts)
		if err != nil {
			return tx, err
		}
		if er != nil {
			entities = append(entities, *er)
			txEnts[entKey(er.Kind, er.UID)] = *er
		}
		conflicts = append(conflicts, cs...)
		superseded = append(superseded, sup...)
		if ts != nil {
			tombstones = append(tombstones, *ts)
		}
	}

	var files []walFileWrite
	var deletePaths []string
	if touchWS {
		settingsBase := beforeWSRaw
		if origin == "local" && len(localSettingsRaw) > 0 {
			settingsBase = localSettingsRaw
		}
		afterWSRaw, err := syncproto.ApplyCanonicalWorkspace(wsCanon, settingsBase, e.forSwift)
		if err != nil {
			return tx, fmt.Errorf("materialize workspace: %w", err)
		}
		files = append(files, walFileWrite{TargetPath: wsPath, BeforeHash: beforeWSHash, AfterBytes: afterWSRaw})
	}
	if touchQN {
		afterQNRaw, err := syncproto.ApplyCanonicalQuickNotes(qnCanon, e.forSwift)
		if err != nil {
			return tx, fmt.Errorf("materialize quick-notes: %w", err)
		}
		files = append(files, walFileWrite{TargetPath: qnPath, BeforeHash: beforeQNHash, AfterBytes: afterQNRaw})
	}
	if touchLib {
		e.lastScannedLibFP = ""
		libRes, lerr := e.applyLibraryOps(freshOps, tx, txEnts)
		if lerr != nil {
			return tx, lerr
		}
		if !skipLibFileWrite {
			files = append(files, libRes.Files...)
			deletePaths = append(deletePaths, libRes.DeletePaths...)
		}
		entities = append(entities, libRes.Entities...)
		conflicts = append(conflicts, libRes.Conflicts...)
		superseded = append(superseded, libRes.Superseded...)
		tombstones = append(tombstones, libRes.Tombstones...)
	}

	payload := walCommitPayload{
		Origin:              origin,
		Tx:                  tx,
		PeerUpdate:          peerUpdate,
		EntityRows:          entities,
		Conflicts:           conflicts,
		SupersededConflicts: superseded,
		Tombstones:          tombstones,
		AppliedOps:          appliedRows,
		EnqueueLocal:        origin == "local",
	}
	committedTx, err := e.executeWALCommitFiles(files, payload)
	if err == nil {
		for _, p := range deletePaths {
			_ = os.Remove(p)
		}
	}
	return committedTx, err
}
