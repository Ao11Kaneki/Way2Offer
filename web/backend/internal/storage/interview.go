package storage

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
)

func (s *Store) AIProfilesPath() string {
	return filepath.Join(s.DataDir, "ai-profiles.json")
}

func (s *Store) CoachConfigPath() string {
	return filepath.Join(s.LibraryDir(), "data", "coach-config.json")
}

func (s *Store) JobDescriptionsPath() string {
	return filepath.Join(s.LibraryDir(), "data", "job_descriptions.json")
}

func (s *Store) JobBoardPath() string {
	return filepath.Join(s.LibraryDir(), "data", "job_board.json")
}

func (s *Store) PlansDir() string {
	return filepath.Join(s.LibraryDir(), "data", "plans")
}

func (s *Store) SessionsDir() string {
	return filepath.Join(s.LibraryDir(), "练习记录", "sessions")
}

func (s *Store) MemorizationsDir() string {
	return filepath.Join(s.LibraryDir(), "练习记录", "memorization")
}

func (s *Store) FreeSessionsDir() string {
	return filepath.Join(s.LibraryDir(), "练习记录", "free_sessions")
}

// --- AI Profiles ---

func (s *Store) LoadAIProfiles() (ai.ProfilesDocument, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadAIProfilesLocked()
}

func (s *Store) loadAIProfilesLocked() (ai.ProfilesDocument, error) {
	doc := ai.ProfilesDocument{Profiles: []ai.Profile{}}
	raw, err := os.ReadFile(s.AIProfilesPath())
	if errors.Is(err, os.ErrNotExist) {
		return doc, nil
	}
	if err != nil {
		return doc, err
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		return doc, err
	}
	if doc.Profiles == nil {
		doc.Profiles = []ai.Profile{}
	}
	return doc, nil
}

func (s *Store) MutateAIProfiles(fn func(doc *ai.ProfilesDocument) error) (ai.ProfilesDocument, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	doc, err := s.loadAIProfilesLocked()
	if err != nil {
		return doc, err
	}
	if err := fn(&doc); err != nil {
		return doc, err
	}
	if err := WriteJSONAtomic(s.AIProfilesPath(), doc); err != nil {
		return doc, err
	}
	return doc, nil
}

// --- Coach Config (data/coach-config.json) ---

func (s *Store) LoadCoachConfig() (library.Record, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadCoachConfigLocked()
}

func (s *Store) loadCoachConfigLocked() (library.Record, error) {
	cfg := library.Record{
		"default_role":          "后端工程师",
		"questions_per_session": float64(24),
		"pass_score":            float64(60),
		"memorize_dir":          "",
	}
	raw, err := os.ReadFile(s.CoachConfigPath())
	if errors.Is(err, os.ErrNotExist) {
		return cfg, nil
	}
	if err != nil {
		return cfg, err
	}
	var disk library.Record
	if err := json.Unmarshal(raw, &disk); err != nil {
		return cfg, err
	}
	for k, v := range disk {
		cfg[k] = v
	}
	return cfg, nil
}

func (s *Store) SaveCoachConfig(patch library.Record) (library.Record, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	cfg, err := s.loadCoachConfigLocked()
	if err != nil {
		return nil, err
	}
	for k, v := range patch {
		cfg[k] = v
	}
	if err := WriteJSONAtomic(s.CoachConfigPath(), cfg); err != nil {
		return nil, err
	}
	return cfg, nil
}

// --- Job Descriptions (data/job_descriptions.json) ---

func (s *Store) LoadJobDescriptions() ([]interview.JobDescription, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadJobDescriptionsLocked()
}

func (s *Store) loadJobDescriptionsLocked() ([]interview.JobDescription, error) {
	raw, err := os.ReadFile(s.JobDescriptionsPath())
	if errors.Is(err, os.ErrNotExist) {
		return []interview.JobDescription{}, nil
	}
	if err != nil {
		return nil, err
	}
	var list []interview.JobDescription
	if err := json.Unmarshal(raw, &list); err != nil {
		return nil, err
	}
	if list == nil {
		list = []interview.JobDescription{}
	}
	sort.Slice(list, func(i, j int) bool { return list[i].UpdatedAt > list[j].UpdatedAt })
	return list, nil
}

func (s *Store) MutateJobDescriptions(fn func(list *[]interview.JobDescription) error) ([]interview.JobDescription, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	list, err := s.loadJobDescriptionsLocked()
	if err != nil {
		return nil, err
	}
	if err := fn(&list); err != nil {
		return nil, err
	}
	sort.Slice(list, func(i, j int) bool { return list[i].UpdatedAt > list[j].UpdatedAt })
	if err := WriteJSONAtomic(s.JobDescriptionsPath(), list); err != nil {
		return nil, err
	}
	return list, nil
}

// --- Job Board Schema (data/job_board.json) ---

func normalizeJobBoard(b interview.JobBoard) interview.JobBoard {
	def := interview.DefaultJobBoard()
	if b.SchemaVersion <= 0 {
		b.SchemaVersion = 1
	}
	if len(b.Sheets) == 0 {
		b.Sheets = def.Sheets
	}
	if len(b.StatusOptions) == 0 {
		b.StatusOptions = def.StatusOptions
	} else {
		for i := range b.StatusOptions {
			if b.StatusOptions[i].ID == "rejected" && b.StatusOptions[i].Label == "已结束" {
				b.StatusOptions[i].Label = "未通过"
			}
		}
	}
	if len(b.ChannelOptions) == 0 {
		b.ChannelOptions = def.ChannelOptions
	}
	if len(b.LocationOptions) == 0 {
		b.LocationOptions = def.LocationOptions
	}
	if len(b.JobTypeOptions) == 0 {
		b.JobTypeOptions = def.JobTypeOptions
	}
	if b.CustomFields == nil {
		b.CustomFields = []interview.JobBoardField{}
	}
	if b.Records == nil {
		b.Records = []interview.JobApplication{}
	}
	return b
}

func (s *Store) loadJobBoardLocked() (interview.JobBoard, error) {
	raw, err := os.ReadFile(s.JobBoardPath())
	if errors.Is(err, os.ErrNotExist) {
		return interview.DefaultJobBoard(), nil
	}
	if err != nil {
		return interview.DefaultJobBoard(), err
	}
	var b interview.JobBoard
	if err := json.Unmarshal(raw, &b); err != nil {
		return interview.DefaultJobBoard(), err
	}
	return normalizeJobBoard(b), nil
}

func (s *Store) LoadJobBoard() (interview.JobBoard, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadJobBoardLocked()
}

func (s *Store) SaveJobBoard(b interview.JobBoard) (interview.JobBoard, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	b = normalizeJobBoard(b)
	if err := WriteJSONAtomic(s.JobBoardPath(), b); err != nil {
		return b, err
	}
	return b, nil
}

func (s *Store) MutateJobBoard(fn func(b *interview.JobBoard) error) (interview.JobBoard, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	b, err := s.loadJobBoardLocked()
	if err != nil {
		return b, err
	}
	if err := fn(&b); err != nil {
		return b, err
	}
	b = normalizeJobBoard(b)
	if err := WriteJSONAtomic(s.JobBoardPath(), b); err != nil {
		return b, err
	}
	return b, nil
}

// --- Plans (data/plans/<id>-plan.json) ---

func (s *Store) LoadPlans() ([]interview.Plan, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	entries, err := os.ReadDir(s.PlansDir())
	if errors.Is(err, os.ErrNotExist) {
		return []interview.Plan{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := make([]interview.Plan, 0, len(entries))
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), "-plan.json") {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(s.PlansDir(), e.Name()))
		if err != nil {
			continue
		}
		var p interview.Plan
		if json.Unmarshal(raw, &p) == nil {
			p.ID = strings.TrimSuffix(e.Name(), "-plan.json")
			if p.Items == nil {
				p.Items = []string{}
			}
			if p.Reviews == nil {
				p.Reviews = []string{}
			}
			out = append(out, p)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].ID > out[j].ID })
	return out, nil
}

func (s *Store) SavePlan(id string, plan interview.Plan) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.PlansDir(), id+"-plan.json")
	if err != nil {
		return err
	}
	payload := map[string]any{
		"title":   plan.Title,
		"items":   plan.Items,
		"reviews": plan.Reviews,
	}
	return WriteJSONAtomic(p, payload)
}

func (s *Store) DeletePlan(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.PlansDir(), id+"-plan.json")
	if err != nil {
		return err
	}
	err = os.Remove(p)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

// --- Bank Interview Sessions (练习记录/sessions/<id>.json) ---

func (s *Store) LoadSessions() ([]library.Record, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadRecordsInDirLocked(s.SessionsDir(), "session_id")
}

func (s *Store) LoadSession(id string) (library.Record, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	p, err := SafeJoin(s.SessionsDir(), id+".json")
	if err != nil {
		return nil, err
	}
	raw, err := os.ReadFile(p)
	if err != nil {
		return nil, err
	}
	var rec library.Record
	if err := json.Unmarshal(raw, &rec); err != nil {
		return nil, err
	}
	return rec, nil
}

func (s *Store) SaveSession(id string, sess library.Record) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.SessionsDir(), id+".json")
	if err != nil {
		return err
	}
	return WriteJSONAtomic(p, sess)
}

func (s *Store) DeleteSession(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.SessionsDir(), id+".json")
	if err != nil {
		return err
	}
	err = os.Remove(p)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

// --- Direct Memorizations (练习记录/memorization/<id>.json) ---

func (s *Store) LoadMemorizations() ([]library.Record, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadRecordsInDirLocked(s.MemorizationsDir(), "memorization_id")
}

func (s *Store) SaveMemorization(id string, rec library.Record) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.MemorizationsDir(), id+".json")
	if err != nil {
		return err
	}
	return WriteJSONAtomic(p, rec)
}

func (s *Store) DeleteMemorization(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.MemorizationsDir(), id+".json")
	if err != nil {
		return err
	}
	err = os.Remove(p)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

func (s *Store) loadRecordsInDirLocked(dir, idField string) ([]library.Record, error) {
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return []library.Record{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := make([]library.Record, 0, len(entries))
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(dir, e.Name()))
		if err != nil {
			continue
		}
		var rec library.Record
		if json.Unmarshal(raw, &rec) == nil {
			stem := strings.TrimSuffix(e.Name(), ".json")
			if rec.Str(idField) == "" {
				rec[idField] = stem
			}
			out = append(out, rec)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		return out[i].StrFallback("created_at", out[i].Str(idField)) > out[j].StrFallback("created_at", out[j].Str(idField))
	})
	return out, nil
}

// --- Free AI & External Receipt Sessions (练习记录/free_sessions/<id>.json) ---

func (s *Store) LoadFreeSessions() ([]interview.FreeSession, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	entries, err := os.ReadDir(s.FreeSessionsDir())
	if errors.Is(err, os.ErrNotExist) {
		return []interview.FreeSession{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := make([]interview.FreeSession, 0, len(entries))
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
			continue
		}
		raw, err := os.ReadFile(filepath.Join(s.FreeSessionsDir(), e.Name()))
		if err != nil {
			continue
		}
		var fs interview.FreeSession
		if json.Unmarshal(raw, &fs) == nil {
			if fs.ID == "" {
				fs.ID = strings.TrimSuffix(e.Name(), ".json")
			}
			if fs.Messages == nil {
				fs.Messages = []interview.FreeTurn{}
			}
			out = append(out, fs)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].CreatedAt > out[j].CreatedAt })
	return out, nil
}

func (s *Store) LoadFreeSession(id string) (interview.FreeSession, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	p, err := SafeJoin(s.FreeSessionsDir(), id+".json")
	if err != nil {
		return interview.FreeSession{}, err
	}
	raw, err := os.ReadFile(p)
	if err != nil {
		return interview.FreeSession{}, err
	}
	var fs interview.FreeSession
	if err := json.Unmarshal(raw, &fs); err != nil {
		return fs, err
	}
	if fs.Messages == nil {
		fs.Messages = []interview.FreeTurn{}
	}
	return fs, nil
}

func (s *Store) SaveFreeSession(fs interview.FreeSession) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.FreeSessionsDir(), fs.ID+".json")
	if err != nil {
		return err
	}
	return WriteJSONAtomic(p, fs)
}

func (s *Store) DeleteFreeSession(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := SafeJoin(s.FreeSessionsDir(), id+".json")
	if err != nil {
		return err
	}
	err = os.Remove(p)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}
