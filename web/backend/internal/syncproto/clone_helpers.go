package syncproto

import (
	"strings"
)

func convertMillisFieldsToApple(obj map[string]any, keys ...string) {
	for _, k := range keys {
		v, exists := obj[k]
		if !exists || v == nil {
			continue
		}
		if ms, err := toInt64(v); err == nil {
			obj[k] = utcMillisToAppleSeconds(ms)
		}
	}
}

func upperKeyIfPresent(m map[string]any, keys ...string) {
	for _, k := range keys {
		if v, exists := m[k]; exists && v != nil {
			m[k] = upperUUIDIfNeeded(v)
		}
	}
}

func upperUUIDIfNeeded(v any) any {
	s, ok := v.(string)
	if !ok {
		return v
	}
	if uuidPattern.MatchString(s) {
		return strings.ToUpper(s)
	}
	return s
}

func mapToSwiftFlatArray(m map[string]any) []any {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	// deterministic order
	for i := 0; i < len(keys); i++ {
		for j := i + 1; j < len(keys); j++ {
			if keys[j] < keys[i] {
				keys[i], keys[j] = keys[j], keys[i]
			}
		}
	}
	flat := make([]any, 0, len(keys)*2)
	for _, k := range keys {
		flat = append(flat, upperUUIDIfNeeded(k), m[k])
	}
	return flat
}

func cloneMap(src map[string]any) map[string]any {
	if src == nil {
		return nil
	}
	dst := make(map[string]any, len(src))
	for k, v := range src {
		dst[k] = cloneValue(v)
	}
	return dst
}

func cloneValue(v any) any {
	switch x := v.(type) {
	case map[string]any:
		return cloneMap(x)
	case []any:
		out := make([]any, len(x))
		for i, it := range x {
			out[i] = cloneValue(it)
		}
		return out
	default:
		return v
	}
}
