package syncproto

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"regexp"
	"sort"
	"strings"
	"time"
)

const appleEpochUnixMilli int64 = 978307200000 // 2001-01-01T00:00:00Z

var uuidPattern = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

func decodeJSONValue(raw []byte) (any, error) {
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return nil, err
	}
	return v, nil
}

func decodeJSONObject(raw []byte) (map[string]any, error) {
	v, err := decodeJSONValue(raw)
	if err != nil {
		return nil, err
	}
	obj, ok := v.(map[string]any)
	if !ok {
		return nil, fmt.Errorf("expected JSON object, got %T", v)
	}
	return obj, nil
}

func normUUID(s string) string {
	if uuidPattern.MatchString(s) {
		return strings.ToLower(s)
	}
	return s
}

func normUUIDPtr(v any) any {
	if s, ok := v.(string); ok {
		return normUUID(s)
	}
	return v
}

func toUTCMillisFromAppleOrISO(v any) (any, error) {
	if v == nil {
		return nil, nil
	}
	switch x := v.(type) {
	case json.Number:
		f, err := x.Float64()
		if err != nil {
			return nil, err
		}
		return appleSecondsToUTCMillis(f), nil
	case float64:
		return appleSecondsToUTCMillis(x), nil
	case int64:
		return appleSecondsToUTCMillis(float64(x)), nil
	case string:
		if x == "" {
			return "", nil
		}
		return isoStringToUTCMillis(x)
	default:
		return nil, fmt.Errorf("unsupported timestamp value %T", v)
	}
}

func appleSecondsToUTCMillis(secs float64) int64 {
	return int64(math.Round(secs*1000)) + appleEpochUnixMilli
}

func utcMillisToAppleSeconds(ms int64) float64 {
	return float64(ms-appleEpochUnixMilli) / 1000.0
}

func isoStringToUTCMillis(s string) (int64, error) {
	for _, layout := range []string{time.RFC3339Nano, time.RFC3339} {
		if t, err := time.Parse(layout, s); err == nil {
			return t.UTC().UnixMilli(), nil
		}
	}
	return 0, fmt.Errorf("invalid ISO-8601 timestamp %q", s)
}

func normISOField(v any) (any, error) {
	if v == nil {
		return nil, nil
	}
	s, ok := v.(string)
	if !ok {
		if n, ok := v.(json.Number); ok {
			return n.Int64()
		}
		return nil, fmt.Errorf("expected ISO timestamp string, got %T", v)
	}
	if s == "" {
		return "", nil
	}
	return isoStringToUTCMillis(s)
}

func normUUIDIntMap(v any) (any, error) {
	if v == nil {
		return nil, nil
	}
	switch raw := v.(type) {
	case []any:
		if len(raw)%2 != 0 {
			return nil, fmt.Errorf("invalid Swift [UUID: Int] flat array length %d", len(raw))
		}
		out := make(map[string]any, len(raw)/2)
		for i := 0; i < len(raw); i += 2 {
			k, ok := raw[i].(string)
			if !ok {
				return nil, fmt.Errorf("expected UUID string key at index %d", i)
			}
			val, err := toInt64(raw[i+1])
			if err != nil {
				return nil, err
			}
			out[normUUID(k)] = val
		}
		return out, nil
	case map[string]any:
		out := make(map[string]any, len(raw))
		for k, val := range raw {
			n, err := toInt64(val)
			if err != nil {
				return nil, err
			}
			out[normUUID(k)] = n
		}
		return out, nil
	default:
		return nil, fmt.Errorf("unsupported UUIDIntMap value %T", v)
	}
}

func toInt64(v any) (int64, error) {
	switch x := v.(type) {
	case json.Number:
		if i, err := x.Int64(); err == nil {
			return i, nil
		}
		f, err := x.Float64()
		if err != nil {
			return 0, err
		}
		return int64(math.Round(f)), nil
	case int64:
		return x, nil
	case int:
		return int64(x), nil
	case float64:
		return int64(math.Round(x)), nil
	default:
		return 0, fmt.Errorf("expected integer, got %T", v)
	}
}

func sortStringList(v any, lowerUUID bool) any {
	arr, ok := v.([]any)
	if !ok {
		return v
	}
	strs := make([]string, 0, len(arr))
	for _, item := range arr {
		if s, ok := item.(string); ok {
			if lowerUUID {
				s = normUUID(s)
			}
			strs = append(strs, s)
		}
	}
	sort.Strings(strs)
	out := make([]any, len(strs))
	for i, s := range strs {
		out[i] = s
	}
	return out
}
