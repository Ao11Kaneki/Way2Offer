package httpapi

import (
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

type externalInterviewSummaryDTO struct {
	ID                string   `json:"id"`
	Name              string   `json:"name"`
	Company           string   `json:"company"`
	Role              string   `json:"role"`
	Round             string   `json:"round"`
	InterviewDate     string   `json:"interviewDate"`
	LinkedQuestionIDs []string `json:"linkedQuestionIds"`
	SearchText        string   `json:"searchText"`
	PracticeCount     int      `json:"practiceCount"`
}

type externalInterviewDetailDTO struct {
	externalInterviewSummaryDTO
	RawFile string `json:"rawFile"`
	RawText string `json:"rawText"`
}

type rawImportRecordFile struct {
	Source struct {
		Name          string `json:"name"`
		Company       string `json:"company"`
		Role          string `json:"role"`
		Round         string `json:"round"`
		InterviewDate string `json:"interview_date"`
		Date          string `json:"date"`
		Kind          string `json:"kind"`
		IsPersonal    bool   `json:"is_personal"`
		RawFile       string `json:"raw_file"`
	} `json:"source"`
	QuestionIDs []string `json:"question_ids"`
	Coverage    []struct {
		Text            string `json:"text"`
		QuestionIndexes []int  `json:"question_indexes"`
	} `json:"coverage"`
	Reviews []struct {
		QuestionID string `json:"question_id"`
	} `json:"reviews"`
	PracticeCount int `json:"practice_count"`
}

var nonInterviewNameMarkers = []string{"项目事实维护", "工程资料", "面经汇总", "场景合集"}
var deprecatedMergeRe = regexp.MustCompile(`(?:并入|合并(?:到|至|入))\s*([A-Z][A-Z0-9]*-\d+)`)

func (s *Server) deprecatedQuestionRedirects() map[string]string {
	bank, err := s.store.LoadBank()
	if err != nil {
		return nil
	}
	activeIDs := map[string]bool{}
	rawTarget := map[string]string{}
	for _, q := range bank.Records("questions") {
		id := q.Str("id")
		if id == "" {
			continue
		}
		if !library.IsDeprecated(q) {
			activeIDs[id] = true
			continue
		}
		if m := deprecatedMergeRe.FindStringSubmatch(q.Str("deprecated_reason")); len(m) > 1 {
			rawTarget[id] = m[1]
		}
	}
	resolved := map[string]string{}
	for src, cur := range rawTarget {
		visited := map[string]bool{src: true}
		for !activeIDs[cur] {
			next, ok := rawTarget[cur]
			if !ok || visited[next] {
				break
			}
			visited[next] = true
			cur = next
		}
		if activeIDs[cur] {
			resolved[src] = cur
		}
	}
	return resolved
}

func normalizeExtDate(raw string) string {
	s := strings.TrimSpace(raw)
	if s == "" || strings.HasPrefix(s, "未知") {
		return ""
	}
	if len(s) == 8 {
		allDigits := true
		for i := 0; i < 8; i++ {
			if s[i] < '0' || s[i] > '9' {
				allDigits = false
				break
			}
		}
		if allDigits {
			return s[0:4] + "-" + s[4:6] + "-" + s[6:8]
		}
	}
	return s
}

func extSortKey(s externalInterviewSummaryDTO) string {
	d := normalizeExtDate(s.InterviewDate)
	if d == "" {
		d = "0000-00-00"
	} else if len(d) == 7 {
		d += "-00"
	}
	return d + "|" + s.Name
}

func (s *Server) parseExternalRecordFile(path string, loadRaw bool, redirects map[string]string) (externalInterviewDetailDTO, bool) {
	fname := filepath.Base(path)
	if strings.HasPrefix(fname, "export-pending-cleared-") {
		return externalInterviewDetailDTO{}, false
	}
	b, err := os.ReadFile(path)
	if err != nil {
		return externalInterviewDetailDTO{}, false
	}
	var rec rawImportRecordFile
	if err := json.Unmarshal(b, &rec); err != nil {
		return externalInterviewDetailDTO{}, false
	}
	name := strings.TrimSpace(rec.Source.Name)
	if rec.Source.IsPersonal || name == "" {
		return externalInterviewDetailDTO{}, false
	}
	kind := strings.ToLower(strings.TrimSpace(rec.Source.Kind))
	if kind != "" && kind != "interview" {
		return externalInterviewDetailDTO{}, false
	}
	for _, marker := range nonInterviewNameMarkers {
		if strings.Contains(name, marker) {
			return externalInterviewDetailDTO{}, false
		}
	}
	rawRel := strings.TrimSpace(rec.Source.RawFile)
	if rawRel == "" {
		return externalInterviewDetailDTO{}, false
	}

	var reviewQIDs []string
	for _, rv := range rec.Reviews {
		if qid := strings.TrimSpace(rv.QuestionID); qid != "" {
			reviewQIDs = append(reviewQIDs, qid)
		}
	}
	var recordQIDs []string
	for _, qid := range rec.QuestionIDs {
		if qid = strings.TrimSpace(qid); qid != "" {
			recordQIDs = append(recordQIDs, qid)
		}
	}
	indexTarget := reviewQIDs
	if len(indexTarget) == 0 {
		indexTarget = recordQIDs
	}

	orderedQIDs := []string{}
	seenQ := map[string]bool{}
	var searchParts []string
	for _, cov := range rec.Coverage {
		if t := strings.TrimSpace(cov.Text); t != "" && len(searchParts) < 24 {
			searchParts = append(searchParts, t)
		}
		for _, qi := range cov.QuestionIndexes {
			if qi >= 0 && qi < len(indexTarget) {
				qid := indexTarget[qi]
				if target, ok := redirects[qid]; ok {
					qid = target
				}
				if !seenQ[qid] {
					seenQ[qid] = true
					orderedQIDs = append(orderedQIDs, qid)
				}
			}
		}
	}
	for _, qid := range recordQIDs {
		if target, ok := redirects[qid]; ok {
			qid = target
		}
		if !seenQ[qid] {
			seenQ[qid] = true
			orderedQIDs = append(orderedQIDs, qid)
		}
	}

	company := strings.TrimSpace(rec.Source.Company)
	if company == "" {
		company = "未知"
	}
	idate := strings.TrimSpace(rec.Source.InterviewDate)
	if idate == "" {
		idate = strings.TrimSpace(rec.Source.Date)
	}
	searchSnippet := strings.Join(searchParts, " ")
	if runes := []rune(searchSnippet); len(runes) > 400 {
		searchSnippet = string(runes[:400])
	}

	rawText := ""
	if loadRaw {
		rawRoot := filepath.Join(s.store.LibraryDir(), "面经", "原文")
		relUnderRaw := strings.TrimPrefix(filepath.ToSlash(rawRel), "面经/原文/")
		if p, err := storage.SafeJoin(rawRoot, relUnderRaw); err == nil {
			if rb, err := os.ReadFile(p); err == nil {
				rawText = string(rb)
			}
		}
	}

	practiceCount := rec.PracticeCount
	if practiceCount < 0 {
		practiceCount = 0
	}
	id := strings.TrimSuffix(fname, filepath.Ext(fname))
	return externalInterviewDetailDTO{
		externalInterviewSummaryDTO: externalInterviewSummaryDTO{
			ID:                id,
			Name:              name,
			Company:           company,
			Role:              strings.TrimSpace(rec.Source.Role),
			Round:             strings.TrimSpace(rec.Source.Round),
			InterviewDate:     normalizeExtDate(idate),
			LinkedQuestionIDs: orderedQIDs,
			SearchText:        searchSnippet,
			PracticeCount:     practiceCount,
		},
		RawFile: rawRel,
		RawText: rawText,
	}, true
}

func (s *Server) handleListExternalInterviews(w http.ResponseWriter, r *http.Request) {
	recDir := filepath.Join(s.store.LibraryDir(), "面经", "导入记录")
	entries, err := os.ReadDir(recDir)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"interviews": []externalInterviewSummaryDTO{}})
		return
	}
	redirects := s.deprecatedQuestionRedirects()
	byName := map[string]externalInterviewSummaryDTO{}
	for _, ent := range entries {
		if ent.IsDir() || !strings.HasSuffix(strings.ToLower(ent.Name()), ".json") {
			continue
		}
		detail, ok := s.parseExternalRecordFile(filepath.Join(recDir, ent.Name()), false, redirects)
		if !ok {
			continue
		}
		if prev, exists := byName[detail.Name]; exists {
			if len(prev.LinkedQuestionIDs) >= len(detail.LinkedQuestionIDs) {
				if detail.PracticeCount > prev.PracticeCount {
					prev.PracticeCount = detail.PracticeCount
					byName[detail.Name] = prev
				}
				continue
			}
			if prev.PracticeCount > detail.PracticeCount {
				detail.PracticeCount = prev.PracticeCount
			}
		}
		byName[detail.Name] = detail.externalInterviewSummaryDTO
	}
	out := make([]externalInterviewSummaryDTO, 0, len(byName))
	for _, item := range byName {
		out = append(out, item)
	}
	sort.Slice(out, func(i, j int) bool {
		return extSortKey(out[i]) > extSortKey(out[j])
	})
	writeJSON(w, http.StatusOK, map[string]any{"interviews": out})
}

func (s *Server) handleGetExternalInterview(w http.ResponseWriter, r *http.Request) {
	id := strings.TrimSpace(r.PathValue("id"))
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "缺少面经 ID"})
		return
	}
	recDir := filepath.Join(s.store.LibraryDir(), "面经", "导入记录")
	target, err := storage.SafeJoin(recDir, id+".json")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "非法面经 ID"})
		return
	}
	detail, ok := s.parseExternalRecordFile(target, true, s.deprecatedQuestionRedirects())
	if !ok {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "未找到该场外部面经"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"interview": detail})
}

func (s *Server) handleAdjustExternalInterviewPractice(w http.ResponseWriter, r *http.Request) {
	id := strings.TrimSpace(r.PathValue("id"))
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "缺少面经 ID"})
		return
	}
	var req struct {
		Delta int  `json:"delta"`
		Count *int `json:"count"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	recDir := filepath.Join(s.store.LibraryDir(), "面经", "导入记录")
	target, err := storage.SafeJoin(recDir, id+".json")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "非法面经 ID"})
		return
	}
	raw, err := os.ReadFile(target)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "未找到该场外部面经"})
		return
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "外部面经记录格式异常"})
		return
	}
	current := 0
	switch v := obj["practice_count"].(type) {
	case float64:
		if int(v) > 0 {
			current = int(v)
		}
	case int:
		if v > 0 {
			current = v
		}
	}
	next := current + req.Delta
	if req.Count != nil {
		next = *req.Count
	}
	if next < 0 {
		next = 0
	}
	if next > 0 {
		obj["practice_count"] = next
	} else {
		delete(obj, "practice_count")
	}
	if err := storage.WriteJSONAtomic(target, obj); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	rev := s.notifyLibraryMutated()
	writeJSON(w, http.StatusOK, map[string]any{
		"id":            id,
		"practiceCount": next,
		"revision":      strconv.FormatUint(rev, 10),
	})
}
