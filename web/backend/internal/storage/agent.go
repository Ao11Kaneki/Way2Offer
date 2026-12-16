package storage

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"
	"way2offer-web/assets"
)

type AgentWorkspace struct {
	Root     string            `json:"root"`
	Pending  bool              `json:"pending"`
	Outdated bool              `json:"outdated"`
	Skills   map[string]string `json:"skills"`
}

func (s *Store) pendingImport() (bool, error) {
	_, err := os.Stat(filepath.Join(s.LibraryDir(), "data", ".export-pending.json"))
	if errors.Is(err, os.ErrNotExist) {
		return false, nil
	}
	return err == nil, err
}

// Install missing resources without replacing local edits. Explicit updates back up changed files.
func (s *Store) AgentWorkspace(update bool) (AgentWorkspace, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	result := AgentWorkspace{Root: s.LibraryDir(), Skills: map[string]string{}}
	pending, err := s.pendingImport()
	if err != nil {
		return result, err
	}
	result.Pending = pending
	if update && pending {
		return result, errors.New("请先完成 finalize 再更新规则")
	}
	if _, err = s.loadOrInitBankLocked(); err != nil {
		return result, err
	}
	backup := filepath.Join(s.BackupsDir(), "agent-"+time.Now().Format("20060102-150405.000000000"))
	root, err := os.OpenRoot(s.LibraryDir())
	if err != nil {
		return result, err
	}
	defer root.Close()
	err = fs.WalkDir(assets.InterviewAgent, "interview-agent", func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if path == "interview-agent" {
			return nil
		}
		rel := filepath.FromSlash(strings.TrimPrefix(path, "interview-agent/"))
		info, e := root.Lstat(rel)
		if e != nil && !errors.Is(e, fs.ErrNotExist) {
			return e
		}
		if e == nil && info.Mode()&os.ModeSymlink != 0 {
			return errors.New("规则路径不能使用符号链接：" + rel)
		}
		if d.IsDir() {
			if e != nil {
				return root.Mkdir(rel, 0755)
			}
			return nil
		}
		data, err := assets.InterviewAgent.ReadFile(path)
		if err != nil {
			return err
		}
		target := filepath.Join(result.Root, rel)
		if e == nil {
			old, err := os.ReadFile(target)
			if err != nil {
				return err
			}
			if !bytes.Equal(old, data) {
				if update {
					if err := WriteFileAtomic(filepath.Join(backup, rel), old, 0600); err != nil {
						return err
					}
					if err := WriteFileAtomic(target, data, 0644); err != nil {
						return err
					}
				} else {
					result.Outdated = true
					data = old
				}
			}
		} else if err := WriteFileAtomic(target, data, 0644); err != nil {
			return err
		}
		if strings.HasSuffix(path, "/SKILL.md") {
			result.Skills[filepath.Base(filepath.Dir(rel))] = string(data)
		}
		return nil
	})
	return result, err
}
