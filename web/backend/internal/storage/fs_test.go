package storage

import (
	"os"
	"path/filepath"
	"testing"
)

func TestStoreInitAndPreferences(t *testing.T) {
	dir := t.TempDir()
	s, err := New(dir, "")
	if err != nil {
		t.Fatalf("New store failed: %v", err)
	}
	for _, rel := range []string{
		"backups",
		"library/data/plans",
		"library/项目文档",
		"library/个人简历",
		"preferences.json",
	} {
		if _, err := os.Stat(filepath.Join(dir, rel)); err != nil {
			t.Fatalf("expected initialized path %s: %v", rel, err)
		}
	}

	pref, err := s.LoadPreferences()
	if err != nil {
		t.Fatalf("LoadPreferences failed: %v", err)
	}
	if pref.Language != "zh" || pref.Appearance != "system" {
		t.Fatalf("unexpected default preferences: %+v", pref)
	}

	pref.Language = "en"
	pref.Appearance = "dark"
	if err := s.SavePreferences(pref); err != nil {
		t.Fatalf("SavePreferences failed: %v", err)
	}
	reloaded, err := s.LoadPreferences()
	if err != nil {
		t.Fatalf("reload preferences failed: %v", err)
	}
	if reloaded.Language != "en" || reloaded.Appearance != "dark" {
		t.Fatalf("expected en/dark, got %+v", reloaded)
	}
}
