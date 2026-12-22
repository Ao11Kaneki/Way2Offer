package storage

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"time"

	"way2offer-web/internal/domain/library"
)

func (s *Store) RemoveLibraryEntity(kind, id string) error {
	entityKey, relation, plural, section, group := "projects", "project_id", "project_ids", "项目", "project:"
	if kind == "experience" {
		entityKey, relation, plural, section, group = "experiences", "experience_id", "experience_ids", "实习/正职", "experience:"
	} else if kind != "project" {
		return errors.New("无效的登记类型")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	unlock, err := s.lockBank()
	if err != nil {
		return err
	}
	defer unlock()
	if pending, err := s.pendingImport(); err != nil {
		return err
	} else if pending {
		return errors.New("请先完成待核验导入")
	}
	bank, err := s.loadOrInitBankLocked()
	if err != nil {
		return err
	}
	entities := bank.Records(entityKey)
	remaining := slices.DeleteFunc(entities, func(item library.Record) bool { return item.Str("id") == id })
	if len(remaining) == len(entities) {
		return errors.New("登记不存在")
	}
	removed := map[string]bool{}
	for _, q := range bank.Records("questions") {
		if q.Str("section") == section && q.Str(relation) == id {
			removed[q.Str("id")] = true
		}
	}
	sessions, err := s.loadRecordsInDirLocked(s.SessionsDir(), "session_id")
	if err != nil {
		return err
	}
	for _, session := range sessions {
		if session.Str("status") != "active" {
			continue
		}
		plan, _ := session["plan"].(map[string]any)
		if slices.ContainsFunc(library.Record(plan).Strings("items"), func(qid string) bool { return removed[qid] }) ||
			slices.ContainsFunc(session.Records("events"), func(event library.Record) bool { return removed[event.Str("question_id")] }) {
			return errors.New("关联题目正在面试中使用，请先结束该场面试")
		}
	}
	removeQuestionIDs := func(r library.Record, key string) {
		if _, exists := r[key]; exists {
			r[key] = slices.DeleteFunc(append([]string{}, r.Strings(key)...), func(qid string) bool { return removed[qid] })
		}
	}
	bank[entityKey] = remaining
	questions := slices.DeleteFunc(bank.Records("questions"), func(q library.Record) bool { return removed[q.Str("id")] })
	for _, q := range questions {
		removeQuestionIDs(q, "related_ids")
		key := "linked_" + plural
		if _, exists := q[key]; exists {
			q[key] = slices.DeleteFunc(append([]string{}, q.Strings(key)...), func(entityID string) bool { return entityID == id })
		}
	}
	bank["questions"] = questions
	removeQuestionIDs(bank, "memorization_bank_ids")
	removeQuestionIDs(bank, "pinned_question_ids")
	removeQuestionIDs(bank, "starred_question_ids")
	bank["group_order"] = slices.DeleteFunc(append([]string{}, bank.Strings("group_order")...), func(groupID string) bool { return groupID == group+id })
	if order, ok := bank["question_order"].(map[string]any); ok {
		delete(order, group+id)
		for key := range order {
			removeQuestionIDs(library.Record(order), key)
		}
	}
	for _, review := range bank.Records("personal_interviews") {
		if _, exists := review[plural]; exists {
			review[plural] = slices.DeleteFunc(append([]string{}, review.Strings(plural)...), func(entityID string) bool { return entityID == id })
		}
		if _, exists := review["items"]; exists {
			items := review.Records("items")
			for idx, item := range items {
				if _, has := item[plural]; has {
					item[plural] = slices.DeleteFunc(append([]string{}, item.Strings(plural)...), func(entityID string) bool { return entityID == id })
				}
				links := slices.DeleteFunc(append([]string{}, item.Strings("linked_question_ids")...), func(qid string) bool { return removed[qid] })
				if single := item.Str("question_id"); single != "" && !removed[single] && !slices.Contains(links, single) {
					links = append([]string{single}, links...)
				}
				if len(links) > 0 {
					item["question_id"] = links[0]
					item["linked_question_ids"] = links
				} else {
					item["question_id"] = ""
					delete(item, "linked_question_ids")
				}
				items[idx] = item
			}
			review["items"] = items
		}
		removeQuestionIDs(review, "question_ids")
	}

	var registry any
	registryPath := s.ProjectDocsRegistryPath()
	if kind == "project" {
		reg, err := s.loadProjectDocsLocked()
		if err != nil {
			return err
		}
		reg.Documents = slices.DeleteFunc(reg.Documents, func(doc library.ProjectDoc) bool { return doc.ProjectID == id })
		registry = reg
	} else {
		registryPath = s.ExperienceDocsRegistryPath()
		reg, err := s.loadExperienceDocsLocked()
		if err != nil {
			return err
		}
		reg.Documents = slices.DeleteFunc(reg.Documents, func(doc library.ExperienceDoc) bool { return doc.ExperienceID == id })
		registry = reg
	}

	backup := filepath.Join(s.BackupsDir(), "entity-"+time.Now().Format("20060102-150405.000000000"))
	originalBank, err := os.ReadFile(s.BankPath())
	if err != nil {
		return err
	}
	if err := WriteFileAtomic(filepath.Join(backup, "bank.json"), originalBank, 0600); err != nil {
		return err
	}
	originalRegistry, err := os.ReadFile(registryPath)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	if err == nil {
		if err := WriteFileAtomic(filepath.Join(backup, filepath.Base(registryPath)), originalRegistry, 0600); err != nil {
			return err
		}
	}
	if err := WriteJSONAtomic(s.BankPath(), bank); err != nil {
		return err
	}
	if err := WriteJSONAtomic(registryPath, registry); err != nil {
		if restoreErr := WriteFileAtomic(s.BankPath(), originalBank, 0644); restoreErr != nil {
			return fmt.Errorf("无法保存文档登记或恢复题库，备份位于 %s: %w", backup, errors.Join(err, restoreErr))
		}
		return err
	}
	// Keep copied source files on disk so the backup registry can restore their links.
	return nil
}
