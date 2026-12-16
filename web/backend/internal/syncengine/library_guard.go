package syncengine

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
)

var (
	ErrLibraryPendingVerification = errors.New("检测到外部导入待核验，已暂停资料库同步（待办与便签继续同步）")
	ErrLibraryLocked              = errors.New("题库写锁被外部进程占用，稍后自动重试")
	ErrLibraryValidationFailed    = errors.New("资料库校验失败，已暂停发布以防损坏扩散")
	ErrLibraryMassDeletionGuard   = errors.New("检测到资料库异常大批删除或根目录不可用，已暂停发布")
)

// CheckLibraryReady verifies no pending Agent export/import transaction is active
// and acquires the shared .bank-write.lock non-blockingly (Section 6.2 / T07).
func CheckLibraryReady(libDir string) (func(), error) {
	if libDir == "" {
		return func() {}, nil
	}
	if _, err := os.Stat(filepath.Join(libDir, "data", ".export-pending.json")); err == nil {
		return nil, ErrLibraryPendingVerification
	}
	if raw, err := os.ReadFile(filepath.Join(libDir, "data", ".app-import-journal.json")); err == nil && len(raw) > 0 {
		var j struct {
			Status string `json:"status"`
		}
		if json.Unmarshal(raw, &j) == nil && j.Status != "" && j.Status != "completed" && j.Status != "done" && j.Status != "aborted" {
			return nil, ErrLibraryPendingVerification
		}
	}
	return tryLockLibraryBank(libDir)
}

func validateLibraryDocs(docs map[string]any) error {
	bank, ok := docs["data/bank.json"].(map[string]any)
	if !ok {
		return nil
	}
	projIDs := map[string]bool{}
	if ps, ok := bank["projects"].([]any); ok {
		for _, item := range ps {
			if pm, ok := item.(map[string]any); ok {
				if pid := fmt.Sprint(pm["id"]); pid != "" && pid != "<nil>" {
					projIDs[pid] = true
				}
			}
		}
	}
	expIDs := map[string]bool{}
	if es, ok := bank["experiences"].([]any); ok {
		for _, item := range es {
			if em, ok := item.(map[string]any); ok {
				if eid := fmt.Sprint(em["id"]); eid != "" && eid != "<nil>" {
					expIDs[eid] = true
				}
			}
		}
	}
	qs, _ := bank["questions"].([]any)
	seen := map[string]bool{}
	for _, item := range qs {
		qm, ok := item.(map[string]any)
		if !ok {
			continue
		}
		id := fmt.Sprint(qm["id"])
		if id == "" || id == "<nil>" {
			return fmt.Errorf("%w: question missing id", ErrLibraryValidationFailed)
		}
		if seen[id] {
			return fmt.Errorf("%w: duplicate question id %q", ErrLibraryValidationFailed, id)
		}
		seen[id] = true
		sec := fmt.Sprint(qm["section"])
		if sec == "项目" {
			pid := fmt.Sprint(qm["project_id"])
			if pid == "" || pid == "<nil>" || !projIDs[pid] {
				return fmt.Errorf("%w: project question %q references unregistered project_id %q", ErrLibraryValidationFailed, id, pid)
			}
		}
		if sec == "实习/正职" {
			eid := fmt.Sprint(qm["experience_id"])
			if eid == "" || eid == "<nil>" || !expIDs[eid] {
				return fmt.Errorf("%w: experience question %q references unregistered experience_id %q", ErrLibraryValidationFailed, id, eid)
			}
		}
	}
	return nil
}
