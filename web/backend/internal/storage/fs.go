package storage

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sync"
)

// Preferences stores UI appearance, language, and optional Obsidian sync path persisted across restarts.
type Preferences struct {
	Language                   string `json:"language"`
	Appearance                 string `json:"appearance"`
	ActiveAIProfile            string `json:"activeAIProfileID,omitempty"`
	ObsidianDir                string `json:"obsidianDir,omitempty"`
	DefaultLibraryMemorization bool   `json:"defaultLibraryMemorization,omitempty"`
}

// Store manages thread-safe atomic file persistence under dataDir.
type Store struct {
	DataDir     string
	ObsidianDir string
	mu          sync.RWMutex
}

// New creates a Store and initializes the standalone data directory layout.
func New(dataDir, obsidianDir string) (*Store, error) {
	if dataDir == "" {
		return nil, errors.New("data directory must not be empty")
	}
	absData, err := filepath.Abs(dataDir)
	if err != nil {
		return nil, fmt.Errorf("resolve data dir: %w", err)
	}
	s := &Store{DataDir: absData, ObsidianDir: obsidianDir}
	if err := s.initLayout(); err != nil {
		return nil, err
	}
	return s, nil
}

func (s *Store) initLayout() error {
	dirs := []string{
		s.DataDir,
		filepath.Join(s.DataDir, "backups"),
		filepath.Join(s.DataDir, "library", "data", "plans"),
		filepath.Join(s.DataDir, "library", "练习记录", "sessions"),
		filepath.Join(s.DataDir, "library", "练习记录", "memorization"),
		filepath.Join(s.DataDir, "library", "练习记录", "free_sessions"),
		filepath.Join(s.DataDir, "library", "项目文档"),
		filepath.Join(s.DataDir, "library", "实习正职文档"),
		filepath.Join(s.DataDir, "library", "个人简历"),
		filepath.Join(s.DataDir, "library", "面经", "原文"),
		filepath.Join(s.DataDir, "library", "面经", "导入记录"),
	}
	for _, dir := range dirs {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return fmt.Errorf("create dir %s: %w", dir, err)
		}
	}
	prefPath := s.PreferencesPath()
	if _, err := os.Stat(prefPath); errors.Is(err, os.ErrNotExist) {
		def := Preferences{Language: "zh", Appearance: "system"}
		if err := WriteJSONAtomic(prefPath, def); err != nil {
			return fmt.Errorf("init preferences: %w", err)
		}
	}
	return nil
}

func (s *Store) PreferencesPath() string {
	return filepath.Join(s.DataDir, "preferences.json")
}

func (s *Store) LoadPreferences() (Preferences, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	pref := Preferences{Language: "zh", Appearance: "system"}
	data, err := os.ReadFile(s.PreferencesPath())
	if errors.Is(err, os.ErrNotExist) {
		return pref, nil
	}
	if err != nil {
		return pref, err
	}
	if err := json.Unmarshal(data, &pref); err != nil {
		return pref, err
	}
	if pref.Language != "zh" && pref.Language != "en" {
		pref.Language = "zh"
	}
	if pref.Appearance != "light" && pref.Appearance != "dark" && pref.Appearance != "system" {
		pref.Appearance = "system"
	}
	return pref, nil
}

func (s *Store) SavePreferences(pref Preferences) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	return WriteJSONAtomic(s.PreferencesPath(), pref)
}

// EffectiveObsidianDir returns the user-configured Obsidian directory (from preferences.json),
// falling back to the startup env/flag WAY2OFFER_OBSIDIAN_DIR if unset.
func (s *Store) EffectiveObsidianDir() string {
	if pref, err := s.LoadPreferences(); err == nil && pref.ObsidianDir != "" {
		return pref.ObsidianDir
	}
	return s.ObsidianDir
}

// SetObsidianDir updates the persisted Obsidian directory in preferences.json.
func (s *Store) SetObsidianDir(dir string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	pref := Preferences{Language: "zh", Appearance: "system"}
	if raw, err := os.ReadFile(s.PreferencesPath()); err == nil {
		_ = json.Unmarshal(raw, &pref)
	}
	pref.ObsidianDir = dir
	return WriteJSONAtomic(s.PreferencesPath(), pref)
}

func (s *Store) BackupsDir() string {
	return filepath.Join(s.DataDir, "backups")
}

// WithReadLock executes fn under the store's shared read lock (for consistent snapshots).
func (s *Store) WithReadLock(fn func() error) error {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return fn()
}

// WithWriteLock executes fn under the store's exclusive write lock (for atomic backup restores).
func (s *Store) WithWriteLock(fn func() error) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	return fn()
}

// EnsureLayout ensures all standard subdirectories exist (useful after backup restore).
func (s *Store) EnsureLayout() error {
	return s.initLayout()
}
