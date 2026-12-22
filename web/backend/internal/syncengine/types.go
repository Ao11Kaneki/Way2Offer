package syncengine

import (
	"encoding/json"
	"errors"
	"fmt"
	"strconv"

	"way2offer-web/internal/syncproto"
)

const ProtocolVersion = 1

var (
	ErrNotFound                 = errors.New("remote object not found")
	ErrNotModified              = errors.New("remote object not modified")
	ErrPreconditionFailed       = errors.New("remote precondition failed")
	ErrRateLimited              = errors.New("remote rate limited")
	ErrUnauthorized             = errors.New("remote unauthorized")
	ErrTemporary                = errors.New("remote temporary error")
	ErrOpDigestMismatch         = errors.New("operation id reused with different digest")
	ErrPeerForkDetected         = errors.New("peer fork or rollback detected")
	ErrDeviceForkDetected       = errors.New("cloned device fork detected on own head")
	ErrUpgradeRequired          = errors.New("unsupported protocol or operation kind: upgrade required")
	ErrCorruptedPack            = errors.New("corrupted or truncated pack")
	ErrExternalConflictRecovery = errors.New("external file modification detected during WAL recovery")
	ErrConflictStale            = errors.New("conflict candidate changed since viewed")
)

const (
	OpTaskProgressAdd  = "task.progress.add"
	OpTaskProgressSet  = "task.progress.set"
	OpTaskCompleteSet  = "task.complete.set"
	OpTaskProgressUndo = "task.progress.undo"
	OpDaySettle        = "day.settle"
	OpRecordCreate     = "record.create"
	OpRecordPatch      = "record.patch"
	OpRecordDelete     = "record.delete"
	OpConflictResolve  = "conflict.resolve"
)

// SeqNum serializes uint64 sequence numbers as decimal JSON strings (Section 3.3 / 5.2).
type SeqNum uint64

func (s SeqNum) MarshalJSON() ([]byte, error) {
	return json.Marshal(strconv.FormatUint(uint64(s), 10))
}

func (s *SeqNum) UnmarshalJSON(b []byte) error {
	var str string
	if err := json.Unmarshal(b, &str); err == nil {
		v, err := strconv.ParseUint(str, 10, 64)
		if err != nil {
			return err
		}
		*s = SeqNum(v)
		return nil
	}
	var n uint64
	if err := json.Unmarshal(b, &n); err != nil {
		return err
	}
	*s = SeqNum(n)
	return nil
}

type Operation struct {
	OpID          string         `json:"opID"`
	Kind          string         `json:"kind"`
	EntityKind    string         `json:"entityKind,omitempty"`
	GoalID        string         `json:"goalID,omitempty"`
	UID           string         `json:"uid,omitempty"`
	Day           string         `json:"day,omitempty"`
	TimeZone      string         `json:"timeZone,omitempty"`
	Delta         int            `json:"delta,omitempty"`
	Value         *int           `json:"value,omitempty"`
	Completed     *bool          `json:"completed,omitempty"`
	OptionID      string         `json:"optionID,omitempty"`
	TargetOpID    string         `json:"targetOpID,omitempty"`
	Fields        map[string]any `json:"fields,omitempty"`
	BaseHashes    map[string]string `json:"baseHashes,omitempty"`
	SeenVersion   string         `json:"seenVersion,omitempty"`
	ConflictID    string         `json:"conflictID,omitempty"`
	Resolution    map[string]any `json:"resolution,omitempty"`
}

func (o Operation) Digest() (string, error) {
	raw, err := json.Marshal(o)
	if err != nil {
		return "", err
	}
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		return "", err
	}
	canon, err := syncproto.CanonicalJSON(v)
	if err != nil {
		return "", err
	}
	return syncproto.SHA256Hex(canon), nil
}

type Transaction struct {
	Protocol   int               `json:"protocol"`
	RepoID     string            `json:"repoID"`
	Epoch      int64             `json:"epoch"`
	DeviceID   string            `json:"deviceID"`
	Seq        SeqNum            `json:"seq"`
	TxID       string            `json:"txID"`
	DependsOn  map[string]SeqNum `json:"dependsOn"`
	Operations []Operation       `json:"operations"`
	Objects    []string          `json:"objects"`
}

type Pack struct {
	Protocol     int           `json:"protocol"`
	RepoID       string        `json:"repoID"`
	Epoch        int64         `json:"epoch"`
	DeviceID     string        `json:"deviceID"`
	FirstSeq     SeqNum        `json:"firstSeq"`
	LastSeq      SeqNum        `json:"lastSeq"`
	PrevPackPath string        `json:"prevPackPath"`
	PrevPackHash string        `json:"prevPackHash"`
	BodyHash     string        `json:"bodyHash"`
	Transactions []Transaction `json:"transactions"`
}

type Head struct {
	Protocol     int    `json:"protocol"`
	RepoID       string `json:"repoID"`
	Epoch        int64  `json:"epoch"`
	DeviceID     string `json:"deviceID"`
	Seq          SeqNum `json:"seq"`
	LastPackPath string `json:"lastPackPath"`
	LastPackHash string `json:"lastPackHash"`
	PrevHeadHash string `json:"prevHeadHash"`
	UpdatedAtMs  int64  `json:"updatedAtMs"`
}

func PackBodyHash(txs []Transaction) (string, error) {
	raw, err := json.Marshal(txs)
	if err != nil {
		return "", err
	}
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		return "", err
	}
	canon, err := syncproto.CanonicalJSON(v)
	if err != nil {
		return "", err
	}
	return syncproto.SHA256Hex(canon), nil
}

func KnownOpKind(kind string) bool {
	switch kind {
	case OpTaskProgressAdd, OpTaskProgressSet, OpTaskCompleteSet, OpTaskProgressUndo,
		OpDaySettle, OpRecordCreate, OpRecordPatch, OpRecordDelete, OpConflictResolve:
		return true
	default:
		return false
	}
}

func KnownEntityKind(kind string) bool {
	if isLibraryEntityKind(kind) {
		return true
	}
	switch kind {
	case "quick_note",
		"goal", "goal_record", "goal_state", "category", "goal_phase",
		"task", "leave", "task_note", "task_lifecycle", "rest_day",
		"history_day", "day_record", "task_work_conversion", "task_option_allocation",
		"task_record", "task_progress":
		return true
	default:
		return false
	}
}

func formatPackPath(epoch int64, deviceID string, firstSeq, lastSeq uint64, bodyHash string) string {
	shortHash := bodyHash
	if len(shortHash) > 12 {
		shortHash = shortHash[:12]
	}
	return fmt.Sprintf("v1/%d/changes/%s/%d-%d-%s.pack", epoch, deviceID, firstSeq, lastSeq, shortHash)
}

func formatHeadPath(epoch int64, deviceID string) string {
	return fmt.Sprintf("v1/%d/heads/%s", epoch, deviceID)
}
