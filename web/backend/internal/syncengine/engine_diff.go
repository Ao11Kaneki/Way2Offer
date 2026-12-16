package syncengine

import (
	"fmt"
	"os"
	"strings"

	"way2offer-web/internal/domain/quota"
)

// CommitWorkspaceDiff computes minimal canonical business ops between disk workspace.json
// and afterRaw, committing them atomically through the 4-stage WAL. Pure device-config
// changes (language, selectedGoalID, etc.) produce zero ops and return committed=false.
func (e *Engine) CommitWorkspaceDiff(afterRaw []byte, tz string) (Transaction, bool, error) {
	return e.CommitWorkspaceDiffWithBefore(nil, afterRaw, tz)
}

func (e *Engine) CommitWorkspaceDiffWithBefore(beforeRaw, afterRaw []byte, tz string) (Transaction, bool, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	var err error
	if len(beforeRaw) == 0 {
		beforeRaw, err = os.ReadFile(e.WorkspacePath())
		if err != nil {
			return Transaction{}, false, fmt.Errorf("read baseline workspace: %w", err)
		}
	}
	ops, err := diffWorkspaceRaw(beforeRaw, afterRaw, tz)
	if err != nil {
		return Transaction{}, false, err
	}
	if len(ops) == 0 {
		return Transaction{}, false, nil
	}
	for i := range ops {
		if ops[i].OpID == "" {
			ops[i].OpID = "op-" + strings.ToLower(quota.NewUUID())
		}
	}
	vec, err := e.KnownVector()
	if err != nil {
		return Transaction{}, false, err
	}
	tx := Transaction{
		Protocol: ProtocolVersion, RepoID: e.repoID, Epoch: e.epoch, DeviceID: e.deviceID,
		TxID: "tx-" + e.deviceID + "-" + strings.ToLower(quota.NewUUID())[:8],
		DependsOn: vec, Operations: ops, Objects: []string{},
	}
	out, err := e.applyTxLockedWithSettings(tx, "local", nil, afterRaw)
	return out, err == nil, err
}

// CommitQuickNotesDiff computes minimal quick_note ops between disk quick-notes.json
// and afterRaw, committing them atomically through the 4-stage WAL.
func (e *Engine) CommitQuickNotesDiff(afterRaw []byte) (Transaction, bool, error) {
	return e.CommitQuickNotesDiffWithBefore(nil, afterRaw)
}

func (e *Engine) CommitQuickNotesDiffWithBefore(beforeRaw, afterRaw []byte) (Transaction, bool, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	var err error
	if len(beforeRaw) == 0 {
		beforeRaw, err = os.ReadFile(e.QuickNotesPath())
		if os.IsNotExist(err) {
			beforeRaw = []byte(`{"version":1,"notes":[]}`)
		} else if err != nil {
			return Transaction{}, false, fmt.Errorf("read baseline quick-notes: %w", err)
		}
	}
	ops, err := diffQuickNotesRaw(beforeRaw, afterRaw)
	if err != nil {
		return Transaction{}, false, err
	}
	if len(ops) == 0 {
		return Transaction{}, false, nil
	}
	for i := range ops {
		if ops[i].OpID == "" {
			ops[i].OpID = "op-" + strings.ToLower(quota.NewUUID())
		}
	}
	vec, err := e.KnownVector()
	if err != nil {
		return Transaction{}, false, err
	}
	tx := Transaction{
		Protocol: ProtocolVersion, RepoID: e.repoID, Epoch: e.epoch, DeviceID: e.deviceID,
		TxID: "tx-" + e.deviceID + "-" + strings.ToLower(quota.NewUUID())[:8],
		DependsOn: vec, Operations: ops, Objects: []string{},
	}
	out, err := e.applyTxLocked(tx, "local", nil)
	return out, err == nil, err
}
