package syncengine

import (
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/syncproto"
)

type ConflictResolveInput struct {
	ConflictID             string         `json:"conflictID"`
	ExpectedVariantsDigest string         `json:"expectedVariantsDigest,omitempty"`
	VariantKey             string         `json:"variantKey,omitempty"`
	ChosenValue            *int           `json:"chosenValue,omitempty"`
	ChosenFields           map[string]any `json:"chosenFields,omitempty"`
	Restore                bool           `json:"restore,omitempty"`
	KeepDeleted            bool           `json:"keepDeleted,omitempty"`
	TimeZone               string         `json:"timeZone,omitempty"`
	OpID                   string         `json:"opID,omitempty"`
}

func (e *Engine) ResolveConflict(req ConflictResolveInput) (Transaction, error) {
	if req.ConflictID == "" {
		return Transaction{}, fmt.Errorf("conflictID is required")
	}
	rows, err := e.Conflicts(true)
	if err != nil {
		return Transaction{}, err
	}
	var target *ConflictRow
	for i := range rows {
		if rows[i].ConflictID == req.ConflictID {
			target = &rows[i]
			break
		}
	}
	if target == nil {
		return Transaction{}, ErrConflictStale
	}
	if req.ExpectedVariantsDigest != "" && syncproto.SHA256Hex([]byte(target.Variants)) != req.ExpectedVariantsDigest {
		return Transaction{}, ErrConflictStale
	}
	opID := req.OpID
	if opID == "" {
		opID = "resolve-" + strings.ToLower(quota.NewUUID())[:8]
	}
	tz := req.TimeZone
	if tz == "" {
		tz = time.Local.String()
	}

	if strings.HasPrefix(target.ConflictID, "progress:") {
		parts := strings.Split(strings.TrimPrefix(target.ConflictID, "progress:"), "|")
		if len(parts) != 3 {
			return Transaction{}, fmt.Errorf("invalid progress conflict id %q", target.ConflictID)
		}
		val := 0
		if req.ChosenValue != nil {
			val = *req.ChosenValue
		} else if req.VariantKey != "" {
			var vars map[string]any
			if json.Unmarshal([]byte(target.Variants), &vars) == nil {
				val = int(toInt64Any(vars[req.VariantKey]))
			}
		}
		return e.ResolveProgressConflict(parts[0], parts[1], parts[2], tz, val, opID)
	}

	kind, uid, field := parseRecordConflictID(target.ConflictID, target.UID)
	res := map[string]any{}
	if req.Restore {
		res["restore"] = true
	}
	if req.KeepDeleted {
		res["keepDeleted"] = true
	}
	fields := req.ChosenFields
	if len(fields) == 0 && req.VariantKey != "" {
		var vars map[string]any
		if json.Unmarshal([]byte(target.Variants), &vars) == nil {
			if chosen, ok := vars[req.VariantKey]; ok {
				if field != "" {
					fields = map[string]any{field: chosen}
				} else if cm, ok := chosen.(map[string]any); ok {
					fields = cm
				}
			}
		}
	}
	if len(fields) > 0 {
		res["fields"] = fields
	}
	goalID := ""
	if p := strings.SplitN(uid, "|", 2); len(p) == 2 && kind != "quick_note" && !isLibraryEntityKind(kind) {
		goalID = p[0]
	}
	// If resolving a library_file conflict with a chosen objectID, ensure tx.Objects carries it.
	var objects []string
	if kind == "library_file" {
		if oid, ok := fields["objectID"].(string); ok && oid != "" {
			objects = append(objects, oid)
			if plain, rerr := e.readCachedObject(oid); rerr == nil {
				fields["sha256"] = syncproto.SHA256Hex(plain)
				fields["size"] = int64(len(plain))
			}
		}
	}
	return e.commitLocalOpsWithObjects([]Operation{{
		OpID: opID, Kind: OpConflictResolve, EntityKind: kind,
		GoalID: goalID, UID: uid, ConflictID: target.ConflictID, Resolution: res,
	}}, objects)
}

func parseRecordConflictID(cid, fallbackUID string) (kind, uid, field string) {
	if strings.HasPrefix(cid, "delete:") {
		rest := strings.TrimPrefix(cid, "delete:")
		if idx := strings.IndexByte(rest, ':'); idx > 0 {
			return rest[:idx], rest[idx+1:], ""
		}
		return "task_record", rest, ""
	}
	if strings.HasPrefix(cid, "record:") {
		rest := strings.TrimPrefix(cid, "record:")
		last := strings.LastIndexByte(rest, ':')
		if last > 0 {
			field = rest[last+1:]
			head := rest[:last]
			if first := strings.IndexByte(head, ':'); first > 0 {
				return head[:first], head[first+1:], field
			}
			return "task_record", head, field
		}
	}
	return "task_record", fallbackUID, ""
}
