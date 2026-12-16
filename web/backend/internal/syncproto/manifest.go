package syncproto

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"sort"
	"sync"
)

//go:embed field_manifest.json
var fieldManifestJSON []byte

type Category string

const (
	CategoryBusiness         Category = "business"
	CategoryDeviceConfig     Category = "device_config"
	CategoryRebuildableCache Category = "rebuildable_cache"
	CategoryRuntimeState     Category = "runtime_state"
)

type FileRule struct {
	Scope    string   `json:"scope"`
	Category Category `json:"category"`
	Notes    string   `json:"notes,omitempty"`
}

type FieldManifest struct {
	SchemaVersion int                            `json:"schema_version"`
	Categories    []Category                     `json:"categories"`
	Files         map[string]FileRule            `json:"files"`
	Entities      map[string]map[string]Category `json:"entities"`
}

// UnknownFieldError blocks lossy sync write-back when an unclassified field is encountered.
type UnknownFieldError struct {
	Entity string
	Field  string
	Path   string
}

func (e *UnknownFieldError) Error() string {
	return fmt.Sprintf("unclassified field %q on %s (%s): upgrade Way2Offer before syncing this type", e.Field, e.Entity, e.Path)
}

var (
	manifestOnce sync.Once
	manifestData FieldManifest
	manifestErr  error
)

func DefaultManifest() (FieldManifest, error) {
	manifestOnce.Do(func() {
		if err := json.Unmarshal(fieldManifestJSON, &manifestData); err != nil {
			manifestErr = fmt.Errorf("parse field_manifest.json: %w", err)
			return
		}
		valid := map[Category]bool{
			CategoryBusiness:         true,
			CategoryDeviceConfig:     true,
			CategoryRebuildableCache: true,
			CategoryRuntimeState:     true,
		}
		for entity, fields := range manifestData.Entities {
			for k, cat := range fields {
				if !valid[cat] {
					manifestErr = fmt.Errorf("invalid category %q for %s.%s", cat, entity, k)
					return
				}
			}
		}
	})
	return manifestData, manifestErr
}

// ValidateAndFilterObject checks every key in obj against the manifest for entity.
// Any unclassified key triggers UnknownFieldError so lossy sync write-back is blocked.
// Returns a new map containing only "business" fields.
func (m FieldManifest) ValidateAndFilterObject(entity, path string, obj map[string]any) (map[string]any, error) {
	rules, ok := m.Entities[entity]
	if !ok {
		return nil, fmt.Errorf("unknown manifest entity %q at %s", entity, path)
	}
	keys := make([]string, 0, len(obj))
	for k := range obj {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	out := make(map[string]any, len(obj))
	for _, k := range keys {
		cat, known := rules[k]
		if !known {
			return nil, &UnknownFieldError{Entity: entity, Field: k, Path: path}
		}
		if cat == CategoryBusiness {
			out[k] = obj[k]
		}
	}
	return out, nil
}
