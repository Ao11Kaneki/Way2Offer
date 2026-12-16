package httpapi

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"way2offer-web/internal/syncengine"
	"way2offer-web/internal/syncproto"
)

func (s *Server) startLibraryWatcher(interval time.Duration) {
	if interval <= 0 {
		interval = 2 * time.Second
	}
	// Seed initial fingerprint/digest so startup does not emit a spurious SSE event.
	s.libWatchMu.Lock()
	s.libLastStatFP = computeLibraryStatFingerprint(s.store.LibraryDir())
	if unlock, err := syncengine.CheckLibraryReady(s.store.LibraryDir()); err == nil {
		if _, _, sha, cerr := syncproto.CanonicalizeLibraryDir(s.store.LibraryDir()); cerr == nil {
			s.libLastCanonSHA = sha
		}
		unlock()
	}
	s.libWatchMu.Unlock()

	go func() {
		ticker := time.NewTicker(interval)
		defer ticker.Stop()
		for {
			select {
			case <-s.stopCh:
				return
			case <-ticker.C:
				s.pollLibraryExternalChanges()
			}
		}
	}()
}

// pollLibraryExternalChanges detects external Agent / editor changes under LibraryDir.
// Works even when remote sync is OFF (Section 6.2 L193), while gating on .export-pending.json (T07).
func (s *Server) pollLibraryExternalChanges() bool {
	libDir := s.store.LibraryDir()
	fp := computeLibraryStatFingerprint(libDir)
	s.libWatchMu.Lock()
	prevFP := s.libLastStatFP
	prevSHA := s.libLastCanonSHA
	s.libWatchMu.Unlock()
	if fp == prevFP {
		return false
	}

	unlock, err := syncengine.CheckLibraryReady(libDir)
	if err != nil {
		// Pending verification or active lock: do NOT advance prevFP so we re-check once cleared!
		if s.syncMgr.IsActive() {
			_, _ = s.syncMgr.ScanLibraryChanges(false)
		}
		return false
	}
	_, _, sha, cerr := syncproto.CanonicalizeLibraryDir(libDir)
	unlock()
	if cerr != nil {
		return false
	}

	s.libWatchMu.Lock()
	s.libLastStatFP = fp
	changed := sha != prevSHA
	if changed {
		s.libLastCanonSHA = sha
	}
	s.libWatchMu.Unlock()

	if !changed {
		return false
	}
	if s.syncMgr.IsActive() {
		_, _ = s.syncMgr.ScanLibraryChanges(false)
	}
	s.events.Publish([]string{"library", "interview"}, nil)
	return true
}

func (s *Server) notifyLibraryMutated() uint64 {
	return s.notifyLibraryScopes([]string{"library"})
}

func (s *Server) notifyInterviewMutated() uint64 {
	return s.notifyLibraryScopes([]string{"interview"})
}

func (s *Server) notifyLibraryScopes(scopes []string) uint64 {
	libDir := s.store.LibraryDir()
	if s.syncMgr.IsActive() {
		_, _ = s.syncMgr.ScanLibraryChanges(true)
	}
	fp := computeLibraryStatFingerprint(libDir)
	s.libWatchMu.Lock()
	s.libLastStatFP = fp
	if _, _, sha, err := syncproto.CanonicalizeLibraryDir(libDir); err == nil {
		s.libLastCanonSHA = sha
	}
	s.libWatchMu.Unlock()
	return s.events.Publish(scopes, nil)
}

func computeLibraryStatFingerprint(libDir string) string {
	targets := []string{
		"data/bank.json", "data/project-docs.json", "data/experience-docs.json",
		"data/resumes.json", "data/job_descriptions.json", "data/.export-pending.json",
		"data/.app-import-journal.json", "面经/批量草稿.json",
	}
	dirs := []string{
		"项目文档", "实习正职文档", "个人简历",
		"面经/原文", "面经/导入记录", "面经/应用草稿", "面经/.待识别图片",
		"data/plans", "练习记录/sessions", "练习记录/memorization", "练习记录/free_sessions",
	}
	var lines []string
	for _, rel := range targets {
		if fi, err := os.Stat(filepath.Join(libDir, filepath.FromSlash(rel))); err == nil {
			lines = append(lines, fmt.Sprintf("%s|%d|%d", rel, fi.Size(), fi.ModTime().UnixNano()))
		}
	}
	for _, d := range dirs {
		root := filepath.Join(libDir, filepath.FromSlash(d))
		_ = filepath.WalkDir(root, func(p string, de fs.DirEntry, err error) error {
			if err != nil || de.IsDir() || strings.HasPrefix(de.Name(), ".") {
				return nil
			}
			if fi, serr := de.Info(); serr == nil {
				rel, _ := filepath.Rel(libDir, p)
				lines = append(lines, fmt.Sprintf("%s|%d|%d", filepath.ToSlash(rel), fi.Size(), fi.ModTime().UnixNano()))
			}
			return nil
		})
	}
	sort.Strings(lines)
	sum := sha256.Sum256([]byte(strings.Join(lines, "\n")))
	return hex.EncodeToString(sum[:])
}
