package storage

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"way2offer-web/assets"
	"way2offer-web/internal/domain/library"
)

func (s *Store) LibraryDir() string {
	return filepath.Join(s.DataDir, "library")
}

func (s *Store) BankPath() string {
	return filepath.Join(s.LibraryDir(), "data", "bank.json")
}

func (s *Store) ProjectDocsRegistryPath() string {
	return filepath.Join(s.LibraryDir(), "data", "project-docs.json")
}

func (s *Store) ExperienceDocsRegistryPath() string {
	return filepath.Join(s.LibraryDir(), "data", "experience-docs.json")
}

func (s *Store) ResumesRegistryPath() string {
	return filepath.Join(s.LibraryDir(), "data", "resumes.json")
}

func (s *Store) DocStorageDir(kind string) string {
	if kind == "experience" {
		return filepath.Join(s.LibraryDir(), "实习正职文档")
	}
	return filepath.Join(s.LibraryDir(), "项目文档")
}

func (s *Store) ResumesDir() string {
	return filepath.Join(s.LibraryDir(), "个人简历")
}

func (s *Store) QuestionAssetsDir() string {
	return filepath.Join(s.LibraryDir(), "题目图片")
}

// SafeJoin resolves rel under base and rejects any path traversal outside base.
func SafeJoin(base, rel string) (string, error) {
	cleanBase := filepath.Clean(base)
	rel = strings.TrimSpace(strings.ReplaceAll(rel, "\\", "/"))
	rel = strings.TrimPrefix(rel, "/")
	if rel == "" || rel == "." {
		return "", errors.New("invalid relative path")
	}
	target := filepath.Clean(filepath.Join(cleanBase, rel))
	diff, err := filepath.Rel(cleanBase, target)
	if err != nil || diff == ".." || strings.HasPrefix(diff, ".."+string(filepath.Separator)) {
		return "", errors.New("path escapes storage root")
	}
	return target, nil
}

func (s *Store) LoadBank() (library.Record, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.loadOrInitBankLocked()
}

func (s *Store) loadOrInitBankLocked() (library.Record, error) {
	p := s.BankPath()
	raw, err := os.ReadFile(p)
	if errors.Is(err, os.ErrNotExist) {
		bank := defaultSeedBank()
		if err := WriteJSONAtomic(p, bank); err != nil {
			return nil, fmt.Errorf("init bank.json: %w", err)
		}
		return bank, nil
	}
	if err != nil {
		return nil, err
	}
	var bank library.Record
	if err := json.Unmarshal(raw, &bank); err != nil {
		return nil, err
	}
	ensureBankDefaults(bank)
	return bank, nil
}

func defaultSeedBank() library.Record {
	var bank library.Record
	if raw, err := assets.InterviewAgent.ReadFile("interview-agent/templates/demo-bank.json"); err == nil {
		_ = json.Unmarshal(raw, &bank)
	}
	if bank == nil {
		bank = library.Record{"schema_version": float64(1)}
	}
	ensureBankDefaults(bank)
	return bank
}

func ensureBankDefaults(bank library.Record) {
	// Older Web releases stored tech_stack as a single string. Persist the shared array on the next edit.
	for _, key := range []string{"projects", "experiences"} {
		for _, entity := range bank.Records(key) {
			if raw, ok := entity["tech_stack"].(string); ok {
				entity["tech_stack"] = library.TechStack(raw)
			}
		}
	}
	if _, ok := bank["schema_version"]; !ok {
		bank["schema_version"] = float64(1)
	}
	for _, k := range []string{"projects", "experiences", "questions", "interviews", "personal_interviews", "memorization_bank_ids", "pinned_question_ids", "starred_question_ids", "group_order"} {
		if _, ok := bank[k]; !ok || bank[k] == nil {
			bank[k] = []any{}
		}
	}
	if _, ok := bank["question_order"]; !ok || bank["question_order"] == nil {
		bank["question_order"] = map[string]any{}
	}
	if _, ok := bank["topic_catalog"]; !ok || bank["topic_catalog"] == nil {
		topics := library.DefaultTopics()
		cat := make(map[string]any, len(topics))
		for fam, list := range topics {
			arr := make([]any, len(list))
			for i, s := range list {
				arr[i] = s
			}
			cat[fam] = arr
		}
		bank["topic_catalog"] = cat
	}
}

func (s *Store) MutateBank(fn func(bank library.Record) error) (library.Record, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	unlock, err := s.lockBank()
	if err != nil {
		return nil, err
	}
	defer unlock()
	if pending, err := s.pendingImport(); err != nil {
		return nil, err
	} else if pending {
		return nil, errors.New("Agent 尚有待核验变更，请完成 finalize 后再编辑题库")
	}
	bank, err := s.loadOrInitBankLocked()
	if err != nil {
		return nil, err
	}
	if err := fn(bank); err != nil {
		return nil, err
	}
	if err := WriteJSONAtomic(s.BankPath(), bank); err != nil {
		return nil, err
	}
	return bank, nil
}

func (s *Store) LoadProjectDocs() (library.ProjectDocsRegistry, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadProjectDocsLocked()
}

func (s *Store) loadProjectDocsLocked() (library.ProjectDocsRegistry, error) {
	reg := library.ProjectDocsRegistry{SchemaVersion: 1, LinkQuestions: true, Documents: []library.ProjectDoc{}}
	raw, err := os.ReadFile(s.ProjectDocsRegistryPath())
	if errors.Is(err, os.ErrNotExist) {
		return reg, nil
	}
	if err != nil {
		return reg, err
	}
	if err := json.Unmarshal(raw, &reg); err != nil {
		return reg, err
	}
	if reg.Documents == nil {
		reg.Documents = []library.ProjectDoc{}
	}
	return reg, nil
}

func (s *Store) MutateProjectDocs(fn func(reg *library.ProjectDocsRegistry) error) (library.ProjectDocsRegistry, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	reg, err := s.loadProjectDocsLocked()
	if err != nil {
		return reg, err
	}
	if err := fn(&reg); err != nil {
		return reg, err
	}
	if err := WriteJSONAtomic(s.ProjectDocsRegistryPath(), reg); err != nil {
		return reg, err
	}
	return reg, nil
}

func (s *Store) LoadExperienceDocs() (library.ExperienceDocsRegistry, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadExperienceDocsLocked()
}

func (s *Store) loadExperienceDocsLocked() (library.ExperienceDocsRegistry, error) {
	reg := library.ExperienceDocsRegistry{SchemaVersion: 1, LinkQuestions: true, Documents: []library.ExperienceDoc{}}
	raw, err := os.ReadFile(s.ExperienceDocsRegistryPath())
	if errors.Is(err, os.ErrNotExist) {
		return reg, nil
	}
	if err != nil {
		return reg, err
	}
	if err := json.Unmarshal(raw, &reg); err != nil {
		return reg, err
	}
	if reg.Documents == nil {
		reg.Documents = []library.ExperienceDoc{}
	}
	return reg, nil
}

func (s *Store) MutateExperienceDocs(fn func(reg *library.ExperienceDocsRegistry) error) (library.ExperienceDocsRegistry, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	reg, err := s.loadExperienceDocsLocked()
	if err != nil {
		return reg, err
	}
	if err := fn(&reg); err != nil {
		return reg, err
	}
	if err := WriteJSONAtomic(s.ExperienceDocsRegistryPath(), reg); err != nil {
		return reg, err
	}
	return reg, nil
}

func (s *Store) LoadResumes() (library.ResumesRegistry, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadResumesLocked()
}

func (s *Store) loadResumesLocked() (library.ResumesRegistry, error) {
	reg := library.ResumesRegistry{SchemaVersion: 1, Resumes: []library.Resume{}}
	raw, err := os.ReadFile(s.ResumesRegistryPath())
	if errors.Is(err, os.ErrNotExist) {
		return reg, nil
	}
	if err != nil {
		return reg, err
	}
	if err := json.Unmarshal(raw, &reg); err != nil {
		return reg, err
	}
	if reg.Resumes == nil {
		reg.Resumes = []library.Resume{}
	}
	return reg, nil
}

func (s *Store) MutateResumes(fn func(reg *library.ResumesRegistry) error) (library.ResumesRegistry, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	reg, err := s.loadResumesLocked()
	if err != nil {
		return reg, err
	}
	if err := fn(&reg); err != nil {
		return reg, err
	}
	if err := WriteJSONAtomic(s.ResumesRegistryPath(), reg); err != nil {
		return reg, err
	}
	return reg, nil
}

// Cache helpers for CodeTop, Hot100, and LeetCode descriptions.
func (s *Store) LoadCodeTopCatalog() library.CodeTopCatalog {
	bundled := library.BundledCodeTop()
	p := filepath.Join(s.LibraryDir(), "data", "codetop-cache.json")
	if raw, err := os.ReadFile(p); err == nil {
		var cached library.CodeTopCatalog
		if json.Unmarshal(raw, &cached) == nil && len(cached.Questions) > 0 && cached.UpdatedAt >= bundled.UpdatedAt {
			return cached
		}
	}
	return bundled
}

func (s *Store) SaveCodeTopCatalog(cat library.CodeTopCatalog) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if cat.CompanyID > 0 {
		p := filepath.Join(s.LibraryDir(), "data", "codetop-companies", fmt.Sprintf("company-%d.json", cat.CompanyID))
		return WriteJSONAtomic(p, cat)
	}
	return WriteJSONAtomic(filepath.Join(s.LibraryDir(), "data", "codetop-cache.json"), cat)
}

func (s *Store) LoadCodeTopCompanyCatalog(companyID int) (library.CodeTopCatalog, bool) {
	p := filepath.Join(s.LibraryDir(), "data", "codetop-companies", fmt.Sprintf("company-%d.json", companyID))
	raw, err := os.ReadFile(p)
	if err != nil {
		return library.CodeTopCatalog{}, false
	}
	var cat library.CodeTopCatalog
	if err := json.Unmarshal(raw, &cat); err != nil || len(cat.Questions) == 0 {
		return library.CodeTopCatalog{}, false
	}
	return cat, true
}

func (s *Store) LoadHot100Catalog() library.Hot100Catalog {
	bundled := library.BundledHot100()
	p := filepath.Join(s.LibraryDir(), "data", "hot100-cache.json")
	if raw, err := os.ReadFile(p); err == nil {
		var cached library.Hot100Catalog
		if json.Unmarshal(raw, &cached) == nil && len(cached.Questions) > 0 && cached.UpdatedAt >= bundled.UpdatedAt {
			return cached
		}
	}
	return bundled
}

func (s *Store) SaveHot100Catalog(cat library.Hot100Catalog) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	return WriteJSONAtomic(filepath.Join(s.LibraryDir(), "data", "hot100-cache.json"), cat)
}

func (s *Store) LoadLeetCodeDescriptions() map[string]string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := map[string]string{}
	p := filepath.Join(s.LibraryDir(), "data", "leetcode-descriptions.json")
	if raw, err := os.ReadFile(p); err == nil {
		_ = json.Unmarshal(raw, &out)
	}
	return out
}

func (s *Store) SaveLeetCodeDescription(slug, html string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p := filepath.Join(s.LibraryDir(), "data", "leetcode-descriptions.json")
	out := map[string]string{}
	if raw, err := os.ReadFile(p); err == nil {
		_ = json.Unmarshal(raw, &out)
	}
	out[slug] = html
	return WriteJSONAtomic(p, out)
}
