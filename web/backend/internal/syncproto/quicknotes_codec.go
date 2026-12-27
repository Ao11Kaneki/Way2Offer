package syncproto

import "fmt"

// CanonicalizeQuickNotes validates and canonicalizes quick-notes.json.
func CanonicalizeQuickNotes(raw []byte) (map[string]any, []byte, string, error) {
	m, err := DefaultManifest()
	if err != nil {
		return nil, nil, "", err
	}
	obj, err := decodeJSONObject(raw)
	if err != nil {
		return nil, nil, "", fmt.Errorf("decode quick-notes: %w", err)
	}
	biz, err := m.ValidateAndFilterObject("QuickNoteDocument", "quick-notes", obj)
	if err != nil {
		return nil, nil, "", err
	}
	if err := canonicalizeList(m, biz, "notes", "QuickNote", "quick-notes", func(n map[string]any, p string) error {
		if s, ok := n["id"].(string); ok {
			n["id"] = normUUID(s)
		}
		if v, exists := n["pinned"]; !exists || v == nil {
			n["pinned"] = false
		} else if _, ok := v.(bool); !ok {
			return fmt.Errorf("%s.pinned: expected bool", p)
		}
		for _, k := range []string{"createdAt", "updatedAt"} {
			if v, exists := n[k]; exists {
				c, err := normISOField(v)
				if err != nil {
					return fmt.Errorf("%s.%s: %w", p, k, err)
				}
				n[k] = c
			}
		}
		return nil
	}); err != nil {
		return nil, nil, "", err
	}
	b, err := CanonicalJSON(biz)
	if err != nil {
		return nil, nil, "", err
	}
	return biz, b, SHA256Hex(b), nil
}

// ApplyCanonicalQuickNotes materializes canonical QuickNoteDocument into native Go or Swift JSON.
// Timestamps are formatted as RFC3339 (no fractional seconds) so Swift JSONDecoder(.iso8601) decodes cleanly.
func ApplyCanonicalQuickNotes(canonical map[string]any, forSwift bool) ([]byte, error) {
	out := map[string]any{"version": 1}
	if v, ok := canonical["version"]; ok && v != nil {
		out["version"] = v
	}
	rawNotes, _ := canonical["notes"].([]any)
	notesOut := make([]any, 0, len(rawNotes))
	for _, item := range rawNotes {
		nm, ok := item.(map[string]any)
		if !ok {
			continue
		}
		cp := cloneMap(nm)
		delete(cp, "_order")
		if forSwift {
			cp["id"] = upperUUIDIfNeeded(cp["id"])
		} else if s, ok := cp["id"].(string); ok {
			cp["id"] = normUUID(s)
		}
		if v, ok := cp["pinned"].(bool); ok {
			cp["pinned"] = v
		} else {
			cp["pinned"] = false
		}
		for _, tsKey := range []string{"createdAt", "updatedAt"} {
			if v, exists := cp[tsKey]; exists && v != nil {
				if ms, err := toInt64(v); err == nil {
					cp[tsKey] = formatUTCMillisRFC3339(ms)
				}
			}
		}
		notesOut = append(notesOut, cp)
	}
	out["notes"] = notesOut
	b, err := marshalPrettyJSON(out)
	if err != nil {
		return nil, err
	}
	return b, nil
}
