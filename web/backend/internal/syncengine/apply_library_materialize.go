package syncengine

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"way2offer-web/internal/syncproto"
)

func markTouchedLibraryDoc(kind, uid string, deleted bool, touchedDocs map[string]bool, touchedPerFile, deletedPerFile map[string]string) {
	switch kind {
	case "bank_meta", "bank_project", "bank_experience", "bank_question", "personal_interview":
		touchedDocs["data/bank.json"] = true
	case "project_doc":
		touchedDocs["data/project-docs.json"] = true
	case "experience_doc":
		touchedDocs["data/experience-docs.json"] = true
	case "resume":
		touchedDocs["data/resumes.json"] = true
	case "job_description":
		touchedDocs["data/job_descriptions.json"] = true
	case "job_board", "job_application":
		touchedDocs["data/job_board.json"] = true
	case "batch_draft":
		touchedDocs["面经/批量草稿.json"] = true
	case "import_record", "interview_plan", "interview_session", "interview_memorization", "free_session":
		if deleted {
			deletedPerFile[uid] = kind
			delete(touchedPerFile, uid)
		} else {
			touchedPerFile[uid] = kind
			delete(deletedPerFile, uid)
		}
	}
}

func isSafePerFileDocPath(kind, rel string) bool {
	if rel == "" || strings.Contains(rel, "..") || strings.Contains(rel, "\\") || strings.HasPrefix(rel, "/") {
		return false
	}
	switch kind {
	case "import_record":
		return strings.HasPrefix(rel, "面经/导入记录/")
	case "interview_plan":
		return strings.HasPrefix(rel, "data/plans/")
	case "interview_session":
		return strings.HasPrefix(rel, "练习记录/sessions/")
	case "interview_memorization":
		return strings.HasPrefix(rel, "练习记录/memorization/")
	case "free_session":
		return strings.HasPrefix(rel, "练习记录/free_sessions/")
	default:
		return false
	}
}

func (e *Engine) materializeTouchedLibraryDocs(
	docs map[string]any,
	touchedDocs map[string]bool,
	touchedPerFile, deletedPerFile map[string]string,
	res *libraryApplyResult,
) error {
	stageDoc := func(rel string, raw []byte) {
		abs := filepath.Join(e.libraryDir, filepath.FromSlash(rel))
		bh, _ := fileSHA256(abs)
		res.Files = append(res.Files, walFileWrite{TargetPath: abs, BeforeHash: bh, AfterBytes: raw})
	}
	if touchedDocs["data/bank.json"] {
		if bank, ok := docs["data/bank.json"].(map[string]any); ok {
			localRaw, _ := os.ReadFile(filepath.Join(e.libraryDir, "data", "bank.json"))
			out, err := syncproto.ApplyCanonicalBank(bank, localRaw)
			if err != nil {
				return err
			}
			stageDoc("data/bank.json", out)
		}
	}
	for _, regPath := range []string{"data/project-docs.json", "data/experience-docs.json"} {
		if touchedDocs[regPath] {
			if reg, ok := docs[regPath].(map[string]any); ok {
				localRaw, _ := os.ReadFile(filepath.Join(e.libraryDir, filepath.FromSlash(regPath)))
				out, err := syncproto.ApplyCanonicalDocsRegistry(reg, localRaw)
				if err != nil {
					return err
				}
				stageDoc(regPath, out)
			}
		}
	}
	if touchedDocs["data/resumes.json"] {
		if reg, ok := docs["data/resumes.json"].(map[string]any); ok {
			out, err := syncproto.ApplyCanonicalResumes(reg)
			if err != nil {
				return err
			}
			stageDoc("data/resumes.json", out)
		}
	}
	if touchedDocs["data/job_descriptions.json"] {
		if arr, ok := docs["data/job_descriptions.json"].([]any); ok {
			out, err := syncproto.ApplyCanonicalJobDescriptions(arr)
			if err != nil {
				return err
			}
			stageDoc("data/job_descriptions.json", out)
		}
	}
	if touchedDocs["data/job_board.json"] {
		if jb, ok := docs["data/job_board.json"].(map[string]any); ok {
			out, err := syncproto.ApplyCanonicalJobBoard(jb)
			if err != nil {
				return err
			}
			stageDoc("data/job_board.json", out)
		} else {
			res.DeletePaths = append(res.DeletePaths, filepath.Join(e.libraryDir, "data", "job_board.json"))
		}
	}
	if touchedDocs["面经/批量草稿.json"] {
		if bd, ok := docs["面经/批量草稿.json"].(map[string]any); ok {
			out, err := syncproto.ApplyCanonicalBatchDraft(bd)
			if err != nil {
				return err
			}
			stageDoc("面经/批量草稿.json", out)
		} else {
			res.DeletePaths = append(res.DeletePaths, filepath.Join(e.libraryDir, "面经", "批量草稿.json"))
		}
	}
	for rel, kind := range touchedPerFile {
		if !isSafePerFileDocPath(kind, rel) {
			return fmt.Errorf("unsafe %s path %q", kind, rel)
		}
		m, ok := docs[rel].(map[string]any)
		if !ok {
			continue
		}
		var (
			out []byte
			err error
		)
		switch kind {
		case "import_record":
			out, err = syncproto.ApplyCanonicalImportRecord(m)
		case "interview_plan":
			out, err = syncproto.ApplyCanonicalPlan(m)
		case "interview_session":
			localRaw, _ := os.ReadFile(filepath.Join(e.libraryDir, filepath.FromSlash(rel)))
			out, err = syncproto.ApplyCanonicalSession(m, localRaw)
		case "interview_memorization":
			out, err = syncproto.ApplyCanonicalMemorization(m)
		case "free_session":
			localRaw, _ := os.ReadFile(filepath.Join(e.libraryDir, filepath.FromSlash(rel)))
			out, err = syncproto.ApplyCanonicalFreeSession(m, localRaw)
		}
		if err != nil {
			return err
		}
		stageDoc(rel, out)
	}
	for rel, kind := range deletedPerFile {
		if isSafePerFileDocPath(kind, rel) {
			res.DeletePaths = append(res.DeletePaths, filepath.Join(e.libraryDir, filepath.FromSlash(rel)))
		}
	}
	return nil
}
