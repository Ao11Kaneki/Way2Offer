package httpapi

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
)

func newSessionID(prefix string, now time.Time) string {
	b := make([]byte, 3)
	_, _ = rand.Read(b)
	if prefix != "" {
		return fmt.Sprintf("%s-%s-%s", prefix, now.Format("20060102"), hex.EncodeToString(b))
	}
	return fmt.Sprintf("%s-%s", now.Format("2006-01-02-150405"), hex.EncodeToString(b))
}

func (s *Server) buildInterviewOverview(r *http.Request) (map[string]any, error) {
	loc := clientLocation(r)
	now := time.Now().In(loc)

	bank, err := s.store.LoadBank()
	if err != nil {
		return nil, err
	}
	cfg, err := s.store.LoadCoachConfig()
	if err != nil {
		return nil, err
	}
	plans, err := s.store.LoadPlans()
	if err != nil {
		return nil, err
	}
	sessions, err := s.store.LoadSessions()
	if err != nil {
		return nil, err
	}
	mems, err := s.store.LoadMemorizations()
	if err != nil {
		return nil, err
	}
	freeSessions, err := s.store.LoadFreeSessions()
	if err != nil {
		return nil, err
	}
	jds, err := s.store.LoadJobDescriptions()
	if err != nil {
		return nil, err
	}
	jobBoard, err := s.store.LoadJobBoard()
	if err != nil {
		return nil, err
	}

	passScore, ok := cfg.Int("pass_score")
	if !ok || passScore <= 0 {
		passScore = 60
	}
	due := interview.DueQuestions(bank, sessions, now, loc)
	if due == nil {
		due = []interview.DueItem{}
	}
	weak := interview.WeakQuestions(bank, sessions, freeSessions, passScore)
	if weak == nil {
		weak = []interview.WeakItem{}
	}

	// Compute memorization progress by section (exact mirror of InterviewOverviewPanel)
	hist := interview.ComputeHistory(sessions)
	practiced := map[string]bool{}
	for qid, ph := range hist {
		if len(ph.Records) > 0 {
			practiced[qid] = true
		}
	}
	for _, m := range mems {
		for _, q := range m.Records("questions") {
			if id := q.Str("id"); id != "" {
				practiced[id] = true
			}
		}
	}
	memoIDs := bank.Strings("memorization_bank_ids")
	memoSet := map[string]bool{}
	for _, id := range memoIDs {
		memoSet[id] = true
	}
	useAll := len(memoSet) == 0
	type secProgress struct {
		Section   string `json:"section"`
		Practiced int    `json:"practiced"`
		Total     int    `json:"total"`
	}
	secTotals := map[string]*secProgress{
		"实习/正职": {Section: "实习/正职"},
		"项目":    {Section: "项目"},
		"八股":    {Section: "八股"},
		"算法":    {Section: "算法"},
	}
	totalScope, practicedScope := 0, 0
	for _, q := range bank.Records("questions") {
		id := q.Str("id")
		if !useAll && !memoSet[id] {
			continue
		}
		if strings.EqualFold(q.Str("status"), "deprecated") {
			continue
		}
		sec := q.Str("section")
		sp := secTotals[sec]
		if sp != nil {
			sp.Total++
			if practiced[id] {
				sp.Practiced++
			}
		}
		totalScope++
		if practiced[id] {
			practicedScope++
		}
	}
	sectionsList := []secProgress{*secTotals["实习/正职"], *secTotals["项目"], *secTotals["八股"], *secTotals["算法"]}

	return map[string]any{
		"config":          cfg,
		"plans":           plans,
		"sessions":        sessions,
		"memorizations":   mems,
		"freeSessions":    freeSessions,
		"jobDescriptions": jds,
		"jobBoard":        jobBoard,
		"due":             due,
		"weak":            weak,
		"progress": map[string]any{
			"usingMemorizationBank": !useAll,
			"practiced":             practicedScope,
			"total":                 totalScope,
			"sections":              sectionsList,
		},
	}, nil
}

func (s *Server) respondInterviewOverview(w http.ResponseWriter, r *http.Request, extra map[string]any) {
	ov, err := s.buildInterviewOverview(r)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	for k, v := range extra {
		ov[k] = v
	}
	if _, hasRev := ov["revision"]; !hasRev {
		ov["revision"] = strconv.FormatUint(s.events.CurrentRevision(), 10)
	}
	writeJSON(w, http.StatusOK, ov)
}

func (s *Server) respondInterviewMutated(w http.ResponseWriter, r *http.Request, extra map[string]any) {
	rev := s.notifyInterviewMutated()
	merged := map[string]any{"revision": strconv.FormatUint(rev, 10)}
	for k, v := range extra {
		merged[k] = v
	}
	s.respondInterviewOverview(w, r, merged)
}

func (s *Server) handleGetInterviewOverview(w http.ResponseWriter, r *http.Request) {
	s.respondInterviewOverview(w, r, nil)
}

func (s *Server) handleUpdateCoachConfig(w http.ResponseWriter, r *http.Request) {
	var patch library.Record
	if !decodeBody(w, r, &patch) {
		return
	}
	if _, err := s.store.SaveCoachConfig(patch); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewOverview(w, r, nil)
}

// --- Job Descriptions ---

type jdPayload struct {
	Company           string            `json:"company"`
	Role              string            `json:"role"`
	Content           string            `json:"content"`
	SheetID           string            `json:"sheetId"`
	Department        string            `json:"department"`
	JobType           string            `json:"jobType"`
	Location          string            `json:"location"`
	Status            string            `json:"status"`
	AppliedDate       string            `json:"appliedDate"`
	NextInterviewDate string            `json:"nextInterviewDate"`
	Channel           string            `json:"channel"`
	URL               string            `json:"url"`
	Notes             string            `json:"notes"`
	CustomFields      map[string]string `json:"customFields"`
}

func cleanCustomFields(in map[string]string) map[string]string {
	if len(in) == 0 {
		return nil
	}
	out := map[string]string{}
	for k, v := range in {
		ck := strings.TrimSpace(k)
		cv := strings.TrimSpace(v)
		if ck != "" && cv != "" {
			out[ck] = cv
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

func normalizeJDContent(content string) string {
	content = strings.TrimSpace(content)
	if r := []rune(content); len(r) > 20000 {
		content = string(r[:20000])
	}
	return content
}

func (s *Server) upsertJobDescription(existingID, company, role, content string) (interview.JobDescription, error) {
	existingID = strings.TrimSpace(existingID)
	company = strings.TrimSpace(company)
	role = strings.TrimSpace(role)
	content = normalizeJDContent(content)
	nowStr := time.Now().Format(time.RFC3339)
	var saved interview.JobDescription
	_, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		if existingID != "" {
			for i := range *list {
				if (*list)[i].ID == existingID {
					if company != "" {
						(*list)[i].Company = company
					}
					if role != "" {
						(*list)[i].Role = role
					}
					if content != "" {
						(*list)[i].Content = content
					}
					(*list)[i].UpdatedAt = nowStr
					saved = (*list)[i]
					return nil
				}
			}
		}
		for i := range *list {
			if (*list)[i].Company == company && (*list)[i].Role == role && ((*list)[i].Content == content || (*list)[i].Content == "") {
				if content != "" {
					(*list)[i].Content = content
				}
				(*list)[i].UpdatedAt = nowStr
				saved = (*list)[i]
				return nil
			}
		}
		saved = interview.JobDescription{
			ID:        newSessionID("jd", time.Now()),
			Company:   company,
			Role:      role,
			Content:   content,
			CreatedAt: nowStr,
			UpdatedAt: nowStr,
		}
		*list = append([]interview.JobDescription{saved}, *list...)
		return nil
	})
	return saved, err
}

func (s *Server) handleCreateJD(w http.ResponseWriter, r *http.Request) {
	var req jdPayload
	if !decodeBody(w, r, &req) {
		return
	}
	company := strings.TrimSpace(req.Company)
	role := strings.TrimSpace(req.Role)
	if company == "" && role == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写目标公司或目标岗位"})
		return
	}
	nowStr := time.Now().Format(time.RFC3339)
	saved := interview.JobDescription{
		ID:                newSessionID("jd", time.Now()),
		Company:           company,
		Role:              role,
		Content:           normalizeJDContent(req.Content),
		SheetID:           strings.TrimSpace(req.SheetID),
		Department:        strings.TrimSpace(req.Department),
		JobType:           strings.TrimSpace(req.JobType),
		Location:          strings.TrimSpace(req.Location),
		Status:            strings.TrimSpace(req.Status),
		AppliedDate:       strings.TrimSpace(req.AppliedDate),
		NextInterviewDate: strings.TrimSpace(req.NextInterviewDate),
		Channel:           strings.TrimSpace(req.Channel),
		URL:               strings.TrimSpace(req.URL),
		Notes:             strings.TrimSpace(req.Notes),
		CustomFields:      cleanCustomFields(req.CustomFields),
		CreatedAt:         nowStr,
		UpdatedAt:         nowStr,
	}
	if _, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		*list = append([]interview.JobDescription{saved}, *list...)
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"savedJdId": saved.ID})
}

func (s *Server) handleUpdateJD(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req jdPayload
	if !decodeBody(w, r, &req) {
		return
	}
	company := strings.TrimSpace(req.Company)
	role := strings.TrimSpace(req.Role)
	if company == "" && role == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写目标公司或目标岗位"})
		return
	}
	nowStr := time.Now().Format(time.RFC3339)
	if _, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		for i := range *list {
			if (*list)[i].ID == id {
				(*list)[i].Company = company
				(*list)[i].Role = role
				(*list)[i].Content = normalizeJDContent(req.Content)
				(*list)[i].SheetID = strings.TrimSpace(req.SheetID)
				(*list)[i].Department = strings.TrimSpace(req.Department)
				(*list)[i].JobType = strings.TrimSpace(req.JobType)
				(*list)[i].Location = strings.TrimSpace(req.Location)
				(*list)[i].Status = strings.TrimSpace(req.Status)
				(*list)[i].AppliedDate = strings.TrimSpace(req.AppliedDate)
				(*list)[i].NextInterviewDate = strings.TrimSpace(req.NextInterviewDate)
				(*list)[i].Channel = strings.TrimSpace(req.Channel)
				(*list)[i].URL = strings.TrimSpace(req.URL)
				(*list)[i].Notes = strings.TrimSpace(req.Notes)
				(*list)[i].CustomFields = cleanCustomFields(req.CustomFields)
				(*list)[i].UpdatedAt = nowStr
				return nil
			}
		}
		return errMsg("岗位记录不存在")
	}); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

func (s *Server) handleUpdateJobBoard(w http.ResponseWriter, r *http.Request) {
	var req interview.JobBoard
	if !decodeBody(w, r, &req) {
		return
	}
	nowStr := time.Now().Format(time.RFC3339)
	if _, err := s.store.MutateJobBoard(func(b *interview.JobBoard) error {
		b.SchemaVersion = req.SchemaVersion
		if len(req.Sheets) > 0 {
			b.Sheets = req.Sheets
		}
		if len(req.StatusOptions) > 0 {
			b.StatusOptions = req.StatusOptions
		}
		if len(req.ChannelOptions) > 0 {
			b.ChannelOptions = req.ChannelOptions
		}
		if len(req.LocationOptions) > 0 {
			b.LocationOptions = req.LocationOptions
		}
		if len(req.JobTypeOptions) > 0 {
			b.JobTypeOptions = req.JobTypeOptions
		}
		b.CustomFields = req.CustomFields
		b.ColumnLabels = cleanCustomFields(req.ColumnLabels)
		b.HiddenColumns = req.HiddenColumns
		if len(req.ColumnWidths) > 0 {
			cleanWidths := make(map[string]int, len(req.ColumnWidths))
			for k, v := range req.ColumnWidths {
				if v >= 56 && v <= 640 {
					cleanWidths[k] = v
				}
			}
			b.ColumnWidths = cleanWidths
		} else {
			b.ColumnWidths = nil
		}
		b.ColumnOrder = req.ColumnOrder
		b.RowDensity = strings.TrimSpace(req.RowDensity)
		b.SortKey = strings.TrimSpace(req.SortKey)
		if b.SortKey == "" || b.SortKey == "updated" {
			if req.SortAscending != nil && *req.SortAscending {
				b.SortKey = "updated"
				v := true
				b.SortAscending = &v
			} else {
				b.SortKey = ""
				b.SortAscending = nil
			}
		} else {
			b.SortAscending = req.SortAscending
		}
		b.Filters = cleanJobBoardFilters(req.Filters)
		if req.Records != nil {
			b.Records = req.Records
		}
		b.UpdatedAt = nowStr
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

func cleanJobBoardFilters(in []interview.JobBoardFilter) []interview.JobBoardFilter {
	if len(in) == 0 {
		return nil
	}
	out := make([]interview.JobBoardFilter, 0, len(in))
	for _, f := range in {
		col := strings.TrimSpace(f.Column)
		op := strings.TrimSpace(f.Op)
		if col == "" || op == "" {
			continue
		}
		id := strings.TrimSpace(f.ID)
		if id == "" {
			id = fmt.Sprintf("flt-%d", len(out)+1)
		}
		switch op {
		case "is_empty", "is_not_empty":
			out = append(out, interview.JobBoardFilter{ID: id, Column: col, Op: op})
		case "in", "not_in":
			seen := make(map[string]struct{}, len(f.Values))
			vals := make([]string, 0, len(f.Values))
			for _, raw := range f.Values {
				v := strings.TrimSpace(raw)
				if v == "" {
					continue
				}
				if _, dup := seen[v]; !dup {
					seen[v] = struct{}{}
					vals = append(vals, v)
				}
			}
			if len(vals) > 0 {
				out = append(out, interview.JobBoardFilter{ID: id, Column: col, Op: op, Values: vals})
			}
		case "contains", "not_contains", "equals", "gte", "lte":
			v := strings.TrimSpace(f.Value)
			if v != "" {
				out = append(out, interview.JobBoardFilter{ID: id, Column: col, Op: op, Value: v})
			}
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

type jobApplicationPayload struct {
	SheetID           string                                 `json:"sheetId"`
	Company           string                                 `json:"company"`
	Department        string                                 `json:"department"`
	Role              string                                 `json:"role"`
	Location          string                                 `json:"location"`
	Status            string                                 `json:"status"`
	AppliedDate       string                                 `json:"appliedDate"`
	NextInterviewDate string                                 `json:"nextInterviewDate"`
	Channel           string                                 `json:"channel"`
	URL               string                                 `json:"url"`
	Notes             string                                 `json:"notes"`
	JDID              string                                 `json:"jdId"`
	CustomFields      map[string]string                      `json:"customFields"`
	Timeline          *[]interview.JobApplicationTimelineEntry `json:"timeline"`
}

func cleanTimelineEntries(in []interview.JobApplicationTimelineEntry) []interview.JobApplicationTimelineEntry {
	if len(in) == 0 {
		return nil
	}
	out := make([]interview.JobApplicationTimelineEntry, 0, len(in))
	for i, e := range in {
		label := strings.TrimSpace(e.Label)
		date := strings.TrimSpace(e.Date)
		if label == "" && date == "" {
			continue
		}
		id := strings.TrimSpace(e.ID)
		if id == "" {
			id = fmt.Sprintf("tl-%d-%d", time.Now().UnixMilli(), i)
		}
		outcome := strings.TrimSpace(e.Outcome)
		if outcome != "pending" && outcome != "pass" && outcome != "fail" && outcome != "declined" {
			outcome = ""
		}
		out = append(out, interview.JobApplicationTimelineEntry{
			ID:                  id,
			Date:                date,
			Label:               label,
			StatusID:            strings.TrimSpace(e.StatusID),
			Outcome:             outcome,
			Note:                strings.TrimSpace(e.Note),
			PersonalInterviewID: strings.TrimSpace(e.PersonalInterviewID),
		})
	}
	out = sortTimelineEntries(out)
	if len(out) == 0 {
		return nil
	}
	return out
}

func timelineEntryRank(e interview.JobApplicationTimelineEntry) (int, bool) {
	sid := strings.TrimSpace(e.StatusID)
	l := strings.ToLower(strings.TrimSpace(e.Label))
	switch {
	case sid == "planned" || strings.Contains(l, "待投递"):
		return 0, true
	case sid == "applied" || strings.Contains(l, "投递"):
		return 10, true
	case sid == "written_test" || strings.Contains(l, "笔试") || strings.Contains(l, "测评") || strings.Contains(l, "机试"):
		return 25, true
	case strings.Contains(l, "初筛") || strings.Contains(l, "评估"):
		return 20, true
	case sid == "interview_1" || strings.Contains(l, "一面"):
		return 31, true
	case sid == "interview_2" || strings.Contains(l, "二面") || strings.Contains(l, "复试"):
		return 32, true
	case sid == "interview_3" || strings.Contains(l, "三面") || strings.Contains(l, "终面"):
		return 33, true
	case sid == "hr" || strings.Contains(l, "hr"):
		return 34, true
	case strings.Contains(l, "面试") || strings.Contains(l, "技术面") || strings.Contains(l, "主管面") || strings.Contains(l, "加面"):
		return 35, true
	case sid == "offer" || strings.Contains(l, "offer") || strings.Contains(l, "录用") || strings.Contains(l, "意向"):
		return 50, true
	case sid == "rejected" || strings.Contains(l, "已结束") || strings.Contains(l, "未通过") || strings.Contains(l, "淘汰"):
		return 60, true
	default:
		return 0, false
	}
}

func sortTimelineEntries(in []interview.JobApplicationTimelineEntry) []interview.JobApplicationTimelineEntry {
	if len(in) <= 1 {
		return in
	}
	type meta struct {
		entry interview.JobApplicationTimelineEntry
		day   string
		mins  float64
		timed bool
		rank  int
		known bool
	}
	metas := make([]meta, len(in))
	daySet := make(map[string]struct{}, len(in))
	for i, e := range in {
		s := strings.TrimSpace(e.Date)
		day := s
		if len(s) >= 10 {
			day = s[:10]
		}
		var mins float64
		var timed bool
		if len(s) > 10 {
			if idx := strings.IndexByte(s, ' '); idx >= 0 {
				var h, m int
				if n, err := fmt.Sscanf(strings.TrimSpace(s[idx+1:]), "%d:%d", &h, &m); err == nil && n == 2 && h >= 0 && h <= 23 && m >= 0 && m <= 59 {
					mins = float64(h*60 + m)
					timed = true
				}
			}
		}
		rk, ok := timelineEntryRank(e)
		metas[i] = meta{entry: e, day: day, mins: mins, timed: timed, rank: rk, known: ok}
		daySet[day] = struct{}{}
	}
	days := make([]string, 0, len(daySet))
	for d := range daySet {
		days = append(days, d)
	}
	slices.Sort(days)
	res := make([]interview.JobApplicationTimelineEntry, 0, len(in))
	for _, d := range days {
		var group []meta
		hasTimed := false
		for _, m := range metas {
			if m.day == d {
				group = append(group, m)
				if m.timed {
					hasTimed = true
				}
			}
		}
		if len(group) <= 1 || !hasTimed {
			for _, m := range group {
				res = append(res, m.entry)
			}
			continue
		}
		v := make([]float64, len(group))
		for i, m := range group {
			if m.timed {
				v[i] = m.mins
				continue
			}
			if m.known && m.rank <= 20 {
				v[i] = -100 + float64(m.rank)
				continue
			}
			if m.known && m.rank >= 50 {
				v[i] = 1500 + float64(m.rank)
				continue
			}
			var hasAfter, hasBefore bool
			var afterMax, beforeMin float64
			if m.known {
				for _, t := range group {
					if !t.timed || !t.known {
						continue
					}
					if t.rank < m.rank && (!hasAfter || t.mins > afterMax) {
						hasAfter, afterMax = true, t.mins
					}
					if t.rank > m.rank && (!hasBefore || t.mins < beforeMin) {
						hasBefore, beforeMin = true, t.mins
					}
				}
			}
			switch {
			case hasAfter && hasBefore && afterMax < beforeMin:
				v[i] = (afterMax + beforeMin) / 2
			case hasAfter:
				v[i] = afterMax + 0.5
			case hasBefore:
				v[i] = beforeMin - 0.5
			default:
				placed := false
				for p := i - 1; p >= 0; p-- {
					if group[p].timed {
						v[i] = group[p].mins + 0.5
						placed = true
						break
					}
				}
				if !placed {
					for f := i + 1; f < len(group); f++ {
						if group[f].timed {
							v[i] = group[f].mins - 0.5
							placed = true
							break
						}
					}
				}
				if !placed {
					v[i] = 720
				}
			}
		}
		idxs := make([]int, len(group))
		for i := range idxs {
			idxs[i] = i
		}
		slices.SortStableFunc(idxs, func(a, b int) int {
			if v[a] < v[b] {
				return -1
			}
			if v[a] > v[b] {
				return 1
			}
			return 0
		})
		for _, idx := range idxs {
			res = append(res, group[idx].entry)
		}
	}
	return res
}

func (s *Server) handleCreateJobApplication(w http.ResponseWriter, r *http.Request) {
	var req jobApplicationPayload
	if !decodeBody(w, r, &req) {
		return
	}
	company := strings.TrimSpace(req.Company)
	role := strings.TrimSpace(req.Role)
	if company == "" && role == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写目标公司或目标岗位"})
		return
	}
	now := time.Now()
	nowStr := now.Format(time.RFC3339)
	todayStr := now.Format("2006-01-02")
	var saved interview.JobApplication
	if _, err := s.store.MutateJobBoard(func(b *interview.JobBoard) error {
		sheetID := strings.TrimSpace(req.SheetID)
		if sheetID == "" && len(b.Sheets) > 0 {
			sheetID = b.Sheets[0].ID
		}
		statusID := strings.TrimSpace(req.Status)
		appliedDate := strings.TrimSpace(req.AppliedDate)
		var timeline []interview.JobApplicationTimelineEntry
		if req.Timeline != nil {
			timeline = cleanTimelineEntries(*req.Timeline)
		} else if statusID != "" {
			label := statusID
			for _, o := range b.StatusOptions {
				if o.ID == statusID {
					label = o.Label
					break
				}
			}
			d := appliedDate
			if d == "" {
				d = todayStr
			}
			timeline = []interview.JobApplicationTimelineEntry{{
				ID:       newSessionID("tl", now),
				Date:     d,
				Label:    label,
				StatusID: statusID,
			}}
		}
		saved = interview.JobApplication{
			ID:                newSessionID("app", now),
			SheetID:           sheetID,
			Company:           company,
			Department:        strings.TrimSpace(req.Department),
			Role:              role,
			Location:          strings.TrimSpace(req.Location),
			Status:            statusID,
			AppliedDate:       appliedDate,
			NextInterviewDate: strings.TrimSpace(req.NextInterviewDate),
			Channel:           strings.TrimSpace(req.Channel),
			URL:               strings.TrimSpace(req.URL),
			Notes:             strings.TrimSpace(req.Notes),
			JDID:              strings.TrimSpace(req.JDID),
			CustomFields:      cleanCustomFields(req.CustomFields),
			Timeline:          timeline,
			CreatedAt:         nowStr,
			UpdatedAt:         nowStr,
		}
		b.Records = append([]interview.JobApplication{saved}, b.Records...)
		b.UpdatedAt = nowStr
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"savedApplicationId": saved.ID})
}

func (s *Server) handleUpdateJobApplication(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req jobApplicationPayload
	if !decodeBody(w, r, &req) {
		return
	}
	company := strings.TrimSpace(req.Company)
	role := strings.TrimSpace(req.Role)
	if company == "" && role == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请填写目标公司或目标岗位"})
		return
	}
	nowStr := time.Now().Format(time.RFC3339)
	if _, err := s.store.MutateJobBoard(func(b *interview.JobBoard) error {
		for i := range b.Records {
			if b.Records[i].ID == id {
				if sid := strings.TrimSpace(req.SheetID); sid != "" {
					b.Records[i].SheetID = sid
				}
				b.Records[i].Company = company
				b.Records[i].Department = strings.TrimSpace(req.Department)
				b.Records[i].Role = role
				b.Records[i].Location = strings.TrimSpace(req.Location)
				b.Records[i].Status = strings.TrimSpace(req.Status)
				b.Records[i].AppliedDate = strings.TrimSpace(req.AppliedDate)
				b.Records[i].NextInterviewDate = strings.TrimSpace(req.NextInterviewDate)
				b.Records[i].Channel = strings.TrimSpace(req.Channel)
				b.Records[i].URL = strings.TrimSpace(req.URL)
				b.Records[i].Notes = strings.TrimSpace(req.Notes)
				b.Records[i].JDID = strings.TrimSpace(req.JDID)
				b.Records[i].CustomFields = cleanCustomFields(req.CustomFields)
				if req.Timeline != nil {
					b.Records[i].Timeline = cleanTimelineEntries(*req.Timeline)
				}
				b.Records[i].UpdatedAt = nowStr
				b.UpdatedAt = nowStr
				return nil
			}
		}
		return errMsg("投递记录不存在")
	}); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

func (s *Server) handleDeleteJobApplication(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	nowStr := time.Now().Format(time.RFC3339)
	if _, err := s.store.MutateJobBoard(func(b *interview.JobBoard) error {
		b.Records = slices.DeleteFunc(b.Records, func(x interview.JobApplication) bool { return x.ID == id })
		b.UpdatedAt = nowStr
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

func (s *Server) handleDeleteJD(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if _, err := s.store.MutateJobDescriptions(func(list *[]interview.JobDescription) error {
		*list = slices.DeleteFunc(*list, func(x interview.JobDescription) bool { return x.ID == id })
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

func (s *Server) handleDeletePlan(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeletePlan(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

// --- Bank Interview Sessions ---

func buildQuestionEvent(index int, q library.Record, now time.Time) library.Record {
	return library.Record{
		"event_id":           fmt.Sprintf("Q%03d", index),
		"question_id":        q.Str("id"),
		"title":              q.Str("title"),
		"section":            q.Str("section"),
		"topic":              q.StrFallback("topic", "未分类"),
		"project_id":         q.Str("project_id"),
		"asked_at":           now.Format(time.RFC3339Nano),
		"reference_snapshot": map[string]any(q.Clone()),
		"disposition":        "",
		"answer_text":        "",
	}
}

func validPracticeScope(w http.ResponseWriter, bank library.Record, plan interview.Plan, sections, projects, experiences []string, memo bool) bool {
	ids := bank.Strings("memorization_bank_ids")
	if len(ids) == 0 || len(sections) == 0 {
		writeJSON(w, 400, map[string]string{"error": "请先加入背诵题库并选择至少一个分区"})
		return false
	}
	if len(plan.Items) == 0 {
		return true
	}
	allowed := map[string]bool{}
	selected := map[string]bool{}
	for _, id := range ids {
		selected[id] = true
	}
	for _, q := range bank.Records("questions") {
		if library.IsDeprecated(q) {
			continue
		}
		sec, id := q.Str("section"), q.Str("id")
		allowed[id] = selected[id] && slices.Contains(sections, sec) && (memo || sec != "算法") &&
			(sec != "项目" || slices.Contains(projects, q.Str("project_id"))) &&
			(sec != "实习/正职" || slices.Contains(experiences, q.Str("experience_id")))
	}
	for _, id := range plan.Items {
		if !allowed[id] {
			writeJSON(w, 400, map[string]string{"error": "试卷含当前范围外的题目，请重新选择"})
			return false
		}
	}
	return true
}

func (s *Server) handleStartBankSession(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Role           string   `json:"role"`
		Mode           string   `json:"mode"` // "daily" | "plan" | "review"
		PlanID         string   `json:"planId"`
		CustomItems    []string `json:"customItems"`
		Sections       []string `json:"sections"`
		ProjectIDs     []string `json:"projectIds"`
		ExperienceIDs  []string `json:"experienceIds"`
		Total          int      `json:"total"`
		ReviewLimit    int      `json:"reviewLimit"`
		NewCount       *int     `json:"newCount"`
		PracticalRatio *float64 `json:"practicalRatio"`
		StudyDay       int      `json:"studyDay"`
		SavePlan       bool     `json:"savePlan"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	loc := clientLocation(r)
	now := time.Now().In(loc)
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	sessions, _ := s.store.LoadSessions()
	cfg, _ := s.store.LoadCoachConfig()
	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = cfg.StrFallback("default_role", "后端工程师")
	}

	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	var plan interview.Plan
	mode := req.Mode
	if mode == "" {
		mode = "daily"
	}

	if len(req.CustomItems) > 0 {
		var valid []string
		for _, id := range req.CustomItems {
			if _, ok := qMap[id]; ok {
				valid = append(valid, id)
			}
		}
		plan = interview.Plan{
			Title:   fmt.Sprintf("%s 专项复习 · %d 题", now.Format("2006-01-02"), len(valid)),
			Items:   valid,
			Reviews: valid,
		}
		mode = "plan"
	} else if req.PlanID != "" {
		plans, _ := s.store.LoadPlans()
		for _, p := range plans {
			if p.ID == req.PlanID {
				plan = p
				mode = "plan"
				break
			}
		}
	}

	if len(req.CustomItems) == 0 && !validPracticeScope(w, bank, plan, req.Sections, req.ProjectIDs, req.ExperienceIDs, false) {
		return
	}
	if (req.PlanID != "" || len(req.CustomItems) > 0) && len(plan.Items) == 0 {
		writeJSON(w, 400, map[string]string{"error": "试卷已不存在，请重新选择"})
		return
	}
	if len(plan.Items) == 0 {
		ratio := 0.5
		if req.PracticalRatio != nil {
			ratio = *req.PracticalRatio
		}
		total := req.Total
		if total <= 0 {
			if v, ok := cfg.Int("questions_per_session"); ok && v > 0 {
				total = v
			} else {
				total = 24
			}
		}
		plan = interview.MakePlan(bank, sessions, interview.PlanOptions{
			Role:              role,
			Sections:          req.Sections,
			ProjectIDs:        req.ProjectIDs,
			ExperienceIDs:     req.ExperienceIDs,
			Total:             total,
			ReviewLimit:       req.ReviewLimit,
			NewCount:          req.NewCount,
			PracticalRatio:    ratio,
			IncludeAlgorithms: false,
			AllowRecycle:      true,
		}, now, loc)
	}
	if len(plan.Items) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "当前筛选条件下没有可用的已准备题目，请先补充题目答案或放宽范围"})
		return
	}

	sessionID := newSessionID("", now)
	if req.SavePlan || (mode == "daily" && req.PlanID == "") {
		_ = s.store.SavePlan(sessionID, plan)
	}

	firstQ := qMap[plan.Items[0]]
	firstEvent := buildQuestionEvent(1, firstQ, now)
	sess := library.Record{
		"record_version": float64(1),
		"session_id":     sessionID,
		"status":         "active",
		"created_at":     now.Format(time.RFC3339Nano),
		"role":           role,
		"study_day":      float64(min(365, max(1, req.StudyDay))),
		"project_ids":    toStrAnySlice(req.ProjectIDs),
		"experience_ids": toStrAnySlice(req.ExperienceIDs),
		"sections":       toStrAnySlice(req.Sections),
		"mode":           mode,
		"plan": map[string]any{
			"title":   plan.Title,
			"items":   toStrAnySlice(plan.Items),
			"reviews": toStrAnySlice(plan.Reviews),
		},
		"events": []any{map[string]any(firstEvent)},
	}
	if err := s.store.SaveSession(sessionID, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"sessionId": sessionID, "session": sess})
}

func (s *Server) handleAnswerBankSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Disposition string `json:"disposition"` // answered | known | unknown | skipped
		AnswerText  string `json:"answerText"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	if sess.Str("status") != "active" {
		writeJSON(w, 400, map[string]string{"error": "场次已结束"})
		return
	}
	events := sess.Records("events")
	idx := -1
	for i, ev := range events {
		if ev.Str("disposition") == "" {
			idx = i
			break
		}
	}
	if idx < 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "当前没有待回答的题目"})
		return
	}
	nowStr := time.Now().Format(time.RFC3339Nano)
	ev := events[idx]
	switch req.Disposition {
	case "known":
		ev["disposition"] = "known"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
	case "unknown":
		ev["disposition"] = "unknown"
		ev["assessed_at"] = nowStr
		ev["grading_source"] = "self_assessment"
		ev["score"] = float64(0)
	case "skipped":
		ev["disposition"] = "skipped"
	default:
		if strings.TrimSpace(req.AnswerText) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请输入回答内容"})
			return
		}
		ev["disposition"] = "answered"
		ev["answer_text"] = strings.TrimSpace(req.AnswerText)
	}
	events[idx] = ev
	sess["events"] = toAnySlice(events)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"session": sess})
}

func (s *Server) handleNextBankQuestion(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	if sess.Str("status") != "active" {
		writeJSON(w, 400, map[string]string{"error": "场次已结束"})
		return
	}
	events := sess.Records("events")
	for _, ev := range events {
		if ev.Str("disposition") == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请先回答或跳过当前题目"})
			return
		}
	}
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	asked := map[string]bool{}
	for _, ev := range events {
		if qid := ev.Str("question_id"); qid != "" {
			asked[qid] = true
		}
	}

	var nextQ library.Record
	if planMap, ok := sess["plan"].(map[string]any); ok && r.URL.Query().Get("extra") != "1" {
		planRec := library.Record(planMap)
		for _, qid := range planRec.Strings("items") {
			if !asked[qid] {
				if q, ok := qMap[qid]; ok {
					nextQ = q
					break
				}
			}
		}
	}
	if nextQ == nil {
		allSessions, _ := s.store.LoadSessions()
		if q, ok := interview.NextUnplannedQuestion(bank, allSessions, sess); ok {
			nextQ = q
		}
	}
	if nextQ == nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "本场已无更多未提问题目，请结束并评分"})
		return
	}

	ev := buildQuestionEvent(len(events)+1, nextQ, time.Now())
	events = append(events, ev)
	sess["events"] = toAnySlice(events)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"session": sess})
}

func (s *Server) handleAddBankFollowup(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Question        string `json:"question"`
		ReferenceAnswer string `json:"referenceAnswer"`
		ParentQuestion  string `json:"parentQuestionId"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Question) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "追问内容不能为空"})
		return
	}
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	if sess.Str("status") != "active" {
		writeJSON(w, 400, map[string]string{"error": "场次已结束"})
		return
	}
	events := sess.Records("events")
	for _, event := range events {
		if event.Str("disposition") == "" {
			writeJSON(w, 400, map[string]string{"error": "请先完成当前题目"})
			return
		}
	}
	now := time.Now()
	ev := library.Record{
		"event_id":           fmt.Sprintf("Q%03d", len(events)+1),
		"question_id":        "",
		"parent_question_id": req.ParentQuestion,
		"title":              strings.TrimSpace(req.Question),
		"section":            "追问",
		"topic":              "追问",
		"asked_at":           now.Format(time.RFC3339Nano),
		"reference_answer":   req.ReferenceAnswer,
		"disposition":        "",
		"answer_text":        "",
	}
	events = append(events, ev)
	sess["events"] = toAnySlice(events)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"session": sess})
}

func (s *Server) handleFinishBankSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		GradeWithAI bool `json:"gradeWithAI"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	sess, err := s.store.LoadSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "面试场次不存在"})
		return
	}
	if sess.Str("status") != "active" {
		writeJSON(w, 400, map[string]string{"error": "场次已结束"})
		return
	}
	events := sess.Records("events")
	// Drop trailing unanswered pending event if user clicks finish directly
	if len(events) > 0 && events[len(events)-1].Str("disposition") == "" {
		if req.GradeWithAI {
			writeJSON(w, 400, map[string]string{"error": "请先回答或跳过当前问题"})
			return
		}
		events = events[:len(events)-1]
	}

	if len(events) == 0 {
		writeJSON(w, 400, map[string]string{"error": "尚未作答，请暂存或放弃本场"})
		return
	}
	if req.GradeWithAI {
		var toGrade []map[string]any
		var expectedIDs []string
		reviewSet := map[string]bool{}
		if pm, ok := sess["plan"].(map[string]any); ok {
			for _, rid := range library.Record(pm).Strings("reviews") {
				reviewSet[rid] = true
			}
		}
		for _, ev := range events {
			if ev.Str("disposition") == "answered" {
				if _, hasScore := ev.Int("score"); !hasScore {
					eid := ev.Str("event_id")
					expectedIDs = append(expectedIDs, eid)
					item := map[string]any{
						"event_id":    eid,
						"title":       ev.Str("title"),
						"section":     ev.Str("section"),
						"answer_text": ev.Str("answer_text"),
						"is_review":   reviewSet[ev.Str("question_id")],
						"reference":   ev["reference_snapshot"],
					}
					if ra := ev.Str("reference_answer"); ra != "" {
						item["reference_answer"] = ra
					}
					toGrade = append(toGrade, item)
				}
			}
		}

		if len(expectedIDs) > 0 {
			prof, key, err := s.activeAIProfileAndKey()
			if err != nil {
				writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
				return
			}
			payloadBytes, _ := json.Marshal(toGrade)
			raw, err := ai.Request(r.Context(), prof, key, interview.GradingSystemPrompt(), string(payloadBytes), 2)
			if err != nil {
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": "AI 评分请求失败：" + err.Error()})
				return
			}
			pkt, err := interview.ParseAndValidateGradePacket(raw, expectedIDs)
			if err != nil {
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
				return
			}
			gradeMap := map[string]interview.EventGrade{}
			for _, g := range pkt.Grades {
				gradeMap[g.EventID] = g
			}
			gradedAt := time.Now().Format(time.RFC3339Nano)
			for i, ev := range events {
				if g, ok := gradeMap[ev.Str("event_id")]; ok {
					ev["score"] = float64(g.Score)
					ev["feedback"] = g.Feedback
					ev["missed"] = toStrAnySlice(g.Missed)
					ev["improved"] = g.Improved
					ev["graded_at"] = gradedAt
					ev["grading_rubric"] = interview.GradingRubricVersion
					ev["grading_model"] = prof.Model
					events[i] = ev
				}
			}
			if strings.TrimSpace(pkt.Summary) != "" {
				sess["summary"] = strings.TrimSpace(pkt.Summary)
			}
		}
	}

	sess["events"] = toAnySlice(events)
	sess["status"] = "finished"
	sess["finished_at"] = time.Now().Format(time.RFC3339Nano)
	if err := s.store.SaveSession(id, sess); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, map[string]any{"session": sess})
}

func (s *Server) handleDeleteBankSession(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeleteSession(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, nil)
}

// --- Direct Memorization Lists ---

func (s *Server) handleCreateMemorization(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Role           string   `json:"role"`
		PlanID         string   `json:"planId"`
		Sections       []string `json:"sections"`
		ProjectIDs     []string `json:"projectIds"`
		ExperienceIDs  []string `json:"experienceIds"`
		Total          int      `json:"total"`
		ReviewLimit    int      `json:"reviewLimit"`
		NewCount       *int     `json:"newCount"`
		PracticalRatio *float64 `json:"practicalRatio"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	loc := clientLocation(r)
	now := time.Now().In(loc)
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	sessions, _ := s.store.LoadSessions()
	existingMems, _ := s.store.LoadMemorizations()
	cfg, _ := s.store.LoadCoachConfig()
	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = cfg.StrFallback("default_role", "后端工程师")
	}

	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}

	var plan interview.Plan
	if req.PlanID != "" {
		plans, _ := s.store.LoadPlans()
		for _, p := range plans {
			if p.ID == req.PlanID {
				plan = p
				break
			}
		}
	}
	if !validPracticeScope(w, bank, plan, req.Sections, req.ProjectIDs, req.ExperienceIDs, true) {
		return
	}
	if req.PlanID != "" && len(plan.Items) == 0 {
		writeJSON(w, 400, map[string]string{"error": "试卷已不存在，请重新选择"})
		return
	}
	if len(plan.Items) == 0 {
		avoid := map[string]bool{}
		for _, m := range existingMems {
			for _, q := range m.Records("questions") {
				avoid[q.Str("id")] = true
			}
		}
		ratio := 0.5
		if req.PracticalRatio != nil {
			ratio = *req.PracticalRatio
		}
		total := req.Total
		if total <= 0 {
			total = 24
		}
		plan = interview.MakePlan(bank, sessions, interview.PlanOptions{
			Role:              role,
			Sections:          req.Sections,
			ProjectIDs:        req.ProjectIDs,
			ExperienceIDs:     req.ExperienceIDs,
			Total:             total,
			ReviewLimit:       req.ReviewLimit,
			NewCount:          req.NewCount,
			PracticalRatio:    ratio,
			IncludeAlgorithms: true,
			AllowRecycle:      true,
			AvoidIDs:          avoid,
		}, now, loc)
	}

	var qSnaps []library.Record
	for _, id := range plan.Items {
		if q, ok := qMap[id]; ok {
			qSnaps = append(qSnaps, q.Clone())
		}
	}
	if len(qSnaps) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "没有符合条件的背诵题目"})
		return
	}

	memID := newSessionID("", now)
	rec := library.Record{
		"record_version":  float64(1),
		"memorization_id": memID,
		"day":             quota.DayKey(now, loc),
		"created_at":      now.Format(time.RFC3339Nano),
		"role":            role,
		"projects":        toStrAnySlice(req.ProjectIDs),
		"experiences":     toStrAnySlice(req.ExperienceIDs),
		"sections":        toStrAnySlice(req.Sections),
		"total":           float64(len(qSnaps)),
		"review_limit":    float64(req.ReviewLimit),
		"plan_id":         req.PlanID,
		"reviews":         toStrAnySlice(plan.Reviews),
		"questions":       toAnySlice(qSnaps),
	}
	if req.NewCount != nil {
		rec["fresh"] = float64(*req.NewCount)
	}
	if req.PracticalRatio != nil {
		rec["ratio"] = *req.PracticalRatio
	}
	if err := s.store.SaveMemorization(memID, rec); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, map[string]any{"memorizationId": memID})
}

type jdMemorizationRequest struct {
	JDID           string   `json:"jdId"`
	Company        string   `json:"company"`
	Role           string   `json:"role"`
	JobDescription string   `json:"jobDescription"`
	Sections       []string `json:"sections"`
	ProjectIDs     []string `json:"projectIds"`
	ExperienceIDs  []string `json:"experienceIds"`
	MaxTotal       int      `json:"maxTotal"`
	RawResponse    string   `json:"rawResponse"`
}

func (s *Server) resolveJDSelectionInput(req jdMemorizationRequest) (interview.JDSelectionInput, library.Record, string, string, string, int, int, error) {
	bank, err := s.store.LoadBank()
	if err != nil {
		return interview.JDSelectionInput{}, nil, "", "", "", 0, http.StatusInternalServerError, err
	}
	cfg, _ := s.store.LoadCoachConfig()
	company := strings.TrimSpace(req.Company)
	role := strings.TrimSpace(req.Role)
	jdContent := strings.TrimSpace(req.JobDescription)
	if req.JDID != "" {
		jds, _ := s.store.LoadJobDescriptions()
		for _, j := range jds {
			if j.ID == req.JDID {
				if company == "" {
					company = j.Company
				}
				if role == "" {
					role = j.Role
				}
				if jdContent == "" {
					jdContent = j.Content
				}
				break
			}
		}
	}
	if role == "" {
		role = cfg.StrFallback("default_role", "后端工程师")
	}
	if jdContent == "" {
		return interview.JDSelectionInput{}, nil, "", "", "", 0, http.StatusBadRequest, fmt.Errorf("请先选择或粘贴岗位 JD 内容。")
	}
	if len(req.Sections) == 0 {
		return interview.JDSelectionInput{}, nil, "", "", "", 0, http.StatusBadRequest, fmt.Errorf("请至少选择一个分区。")
	}
	for _, sec := range req.Sections {
		if sec == "项目" && len(req.ProjectIDs) == 0 {
			return interview.JDSelectionInput{}, nil, "", "", "", 0, http.StatusBadRequest, fmt.Errorf("包含项目题时请至少选择一个项目。")
		}
		if sec == "实习/正职" && len(req.ExperienceIDs) == 0 && len(bank.Records("experiences")) > 0 {
			return interview.JDSelectionInput{}, nil, "", "", "", 0, http.StatusBadRequest, fmt.Errorf("包含实习/正职题时请至少选择一段经历。")
		}
	}
	maxTotal := req.MaxTotal
	if maxTotal <= 0 {
		maxTotal = 20
	}
	input := interview.JDSelectionInput{
		Company:        company,
		Role:           role,
		JobDescription: jdContent,
		Bank:           bank,
		Sections:       req.Sections,
		ProjectIDs:     req.ProjectIDs,
		ExperienceIDs:  req.ExperienceIDs,
		HasExperiences: len(req.ExperienceIDs) > 0,
		MaxCount:       maxTotal,
	}
	return input, bank, company, role, jdContent, maxTotal, http.StatusOK, nil
}

func (s *Server) persistJDMemorization(
	w http.ResponseWriter, r *http.Request,
	bank library.Record, req jdMemorizationRequest,
	company, role, jdContent string, maxTotal int,
	sel interview.JDSelectionResult,
) {
	loc := clientLocation(r)
	now := time.Now().In(loc)
	savedJD, _ := s.upsertJobDescription(req.JDID, company, role, jdContent)
	jdTitle := role
	if company != "" {
		jdTitle = company + " · " + role
	}
	qMap := map[string]library.Record{}
	for _, q := range bank.Records("questions") {
		qMap[q.Str("id")] = q
	}
	var qSnaps []library.Record
	for _, id := range sel.QuestionIDs {
		if q, ok := qMap[id]; ok {
			qSnaps = append(qSnaps, q.Clone())
		}
	}
	if len(qSnaps) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未能从当前知识库加载所选题目。"})
		return
	}
	matchesObj := map[string]any{}
	for id, m := range sel.Matches {
		matchesObj[id] = map[string]any{
			"score":       float64(m.Score),
			"requirement": m.Requirement,
			"reason":      m.Reason,
		}
	}
	memID := newSessionID("", now)
	rec := library.Record{
		"record_version":  float64(1),
		"memorization_id": memID,
		"day":             quota.DayKey(now, loc),
		"created_at":      now.Format(time.RFC3339Nano),
		"source_mode":     "jd",
		"title":           jdTitle + " · JD 背诵试卷",
		"role":            role,
		"jd_id":           savedJD.ID,
		"jd_title":        jdTitle,
		"jd_summary":      sel.JDSummary,
		"jd_requirements": toStrAnySlice(sel.CoreRequirements),
		"jd_gaps":         toStrAnySlice(sel.Gaps),
		"jd_matches":      matchesObj,
		"projects":        toStrAnySlice(req.ProjectIDs),
		"experiences":     toStrAnySlice(req.ExperienceIDs),
		"sections":        toStrAnySlice(req.Sections),
		"total":           float64(len(qSnaps)),
		"max_total":       float64(maxTotal),
		"candidate_count": float64(sel.CandidateCount),
		"review_limit":    float64(0),
		"plan_id":         "",
		"reviews":         []any{},
		"questions":       toAnySlice(qSnaps),
	}
	if err := s.store.SaveMemorization(memID, rec); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, map[string]any{"memorizationId": memID})
}

func (s *Server) handleCreateJDMemorization(w http.ResponseWriter, r *http.Request) {
	var req jdMemorizationRequest
	if !decodeBody(w, r, &req) {
		return
	}
	input, bank, company, role, jdContent, maxTotal, status, err := s.resolveJDSelectionInput(req)
	if err != nil {
		writeJSON(w, status, map[string]any{"error": err.Error()})
		return
	}
	prof, key, err := s.activeAIProfileAndKey()
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	sel, err := interview.SelectJDQuestions(r.Context(), input, func(ctx context.Context, system, payload string) (string, error) {
		return ai.Request(ctx, prof, key, system, payload, 2)
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.persistJDMemorization(w, r, bank, req, company, role, jdContent, maxTotal, sel)
}

func (s *Server) handleBuildJDExternalPrompt(w http.ResponseWriter, r *http.Request) {
	var req jdMemorizationRequest
	if !decodeBody(w, r, &req) {
		return
	}
	input, _, _, _, _, _, status, err := s.resolveJDSelectionInput(req)
	if err != nil {
		writeJSON(w, status, map[string]any{"error": err.Error()})
		return
	}
	built, err := interview.BuildJDExternalPrompt(input)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, built)
}

func (s *Server) handleImportJDExternalMemorization(w http.ResponseWriter, r *http.Request) {
	var req jdMemorizationRequest
	if !decodeBody(w, r, &req) {
		return
	}
	input, bank, company, role, jdContent, maxTotal, status, err := s.resolveJDSelectionInput(req)
	if err != nil {
		writeJSON(w, status, map[string]any{"error": err.Error()})
		return
	}
	sel, err := interview.ParseJDExternalResponse(req.RawResponse, input)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.persistJDMemorization(w, r, bank, req, company, role, jdContent, maxTotal, sel)
}

type customMemorizationRequest struct {
	GenerationMode string   `json:"generationMode"`
	Title          string   `json:"title"`
	JDID           string   `json:"jdId"`
	Company        string   `json:"company"`
	Role           string   `json:"role"`
	JobDescription string   `json:"jobDescription"`
	Requirement    string   `json:"requirement"`
	CandidatePool  string   `json:"candidatePool"`
	Sections       []string `json:"sections"`
	ProjectIDs     []string `json:"projectIds"`
	ExperienceIDs  []string `json:"experienceIds"`
	MaxTotal       int      `json:"maxTotal"`
	RawResponse    string   `json:"rawResponse"`
}

func (s *Server) resolveCustomSelectionInput(req customMemorizationRequest, requireIntent bool) (interview.JDSelectionInput, library.Record, string, string, string, string, string, int, int, error) {
	bank, err := s.store.LoadBank()
	if err != nil {
		return interview.JDSelectionInput{}, nil, "", "", "", "", "", 0, http.StatusInternalServerError, err
	}
	cfg, _ := s.store.LoadCoachConfig()
	title := strings.TrimSpace(req.Title)
	company := strings.TrimSpace(req.Company)
	role := strings.TrimSpace(req.Role)
	jdContent := strings.TrimSpace(req.JobDescription)
	if req.JDID != "" {
		jds, _ := s.store.LoadJobDescriptions()
		for _, j := range jds {
			if j.ID == req.JDID {
				if company == "" {
					company = j.Company
				}
				if role == "" {
					role = j.Role
				}
				if jdContent == "" {
					jdContent = j.Content
				}
				break
			}
		}
	}
	if role == "" {
		role = cfg.StrFallback("default_role", "后端工程师")
	}
	requirement := strings.TrimSpace(req.Requirement)
	if requireIntent && jdContent == "" && requirement == "" {
		return interview.JDSelectionInput{}, nil, "", "", "", "", "", 0, http.StatusBadRequest, fmt.Errorf("请至少选择岗位 JD 或填写个性化需求。")
	}
	genMode := strings.TrimSpace(req.GenerationMode)
	if genMode != "generate" {
		genMode = "select"
	}
	if !requireIntent {
		genMode = interview.DetectJDExternalGenerationMode(req.RawResponse, genMode)
	}
	skipCatalog := genMode == "generate" && strings.TrimSpace(req.CandidatePool) == "none"
	if (requireIntent && !skipCatalog) || genMode != "generate" {
		if len(req.Sections) == 0 {
			return interview.JDSelectionInput{}, nil, "", "", "", "", "", 0, http.StatusBadRequest, fmt.Errorf("请至少选择一个分区。")
		}
		for _, sec := range req.Sections {
			if sec == "项目" && len(req.ProjectIDs) == 0 {
				return interview.JDSelectionInput{}, nil, "", "", "", "", "", 0, http.StatusBadRequest, fmt.Errorf("包含项目题时请至少选择一个项目。")
			}
			if sec == "实习/正职" && len(req.ExperienceIDs) == 0 && len(bank.Records("experiences")) > 0 {
				return interview.JDSelectionInput{}, nil, "", "", "", "", "", 0, http.StatusBadRequest, fmt.Errorf("包含实习/正职题时请至少选择一段经历。")
			}
		}
	}
	maxTotal := req.MaxTotal
	if maxTotal <= 0 {
		if genMode == "generate" {
			maxTotal = 8
		} else {
			maxTotal = 20
		}
	}
	selKind := "jd"
	if requirement != "" {
		selKind = "custom"
	}
	input := interview.JDSelectionInput{
		Company:           company,
		Role:              role,
		JobDescription:    jdContent,
		CustomRequirement: requirement,
		Bank:              bank,
		Sections:          req.Sections,
		ProjectIDs:        req.ProjectIDs,
		ExperienceIDs:     req.ExperienceIDs,
		HasExperiences:    len(req.ExperienceIDs) > 0,
		MaxCount:          maxTotal,
		SelectionKind:     selKind,
		GenerationMode:    genMode,
		CustomTitle:       title,
		CandidatePool:     strings.TrimSpace(req.CandidatePool),
	}
	return input, bank, title, company, role, jdContent, requirement, maxTotal, http.StatusOK, nil
}

func (s *Server) persistCustomMemorization(
	w http.ResponseWriter, r *http.Request,
	bank library.Record, req customMemorizationRequest,
	title, company, role, jdContent, requirement string, maxTotal int,
	sel interview.JDSelectionResult,
) {
	loc := clientLocation(r)
	now := time.Now().In(loc)
	isGen := len(sel.GeneratedQuestions) > 0 || strings.TrimSpace(req.GenerationMode) == "generate"
	savedJDID := ""
	if jdContent != "" {
		if savedJD, err := s.upsertJobDescription(req.JDID, company, role, jdContent); err == nil {
			savedJDID = savedJD.ID
		}
	}
	jdLabel := role
	if company != "" {
		jdLabel = company + " · " + role
	}
	shortTitle := title
	if shortTitle == "" {
		shortTitle = strings.TrimSpace(sel.PaperTitle)
	}
	if shortTitle == "" && jdContent != "" {
		shortTitle = jdLabel
	}
	if shortTitle == "" {
		cleaned := strings.ReplaceAll(strings.TrimSpace(requirement), "\n", " ")
		runes := []rune(cleaned)
		if len(runes) > 18 {
			shortTitle = string(runes[:18])
		} else if len(runes) > 0 {
			shortTitle = cleaned
		} else if isGen {
			shortTitle = "AI 联动试卷"
		} else {
			shortTitle = "AI 精选试卷"
		}
	}
	fullTitle := shortTitle
	if title == "" && strings.TrimSpace(sel.PaperTitle) == "" {
		if isGen {
			fullTitle = shortTitle + " · AI 联动试卷"
		} else {
			fullTitle = shortTitle + " · AI 精选试卷"
		}
	}

	var qSnaps []library.Record
	if isGen {
		qSnaps = sel.GeneratedQuestions
	} else {
		qMap := map[string]library.Record{}
		for _, q := range bank.Records("questions") {
			qMap[q.Str("id")] = q
		}
		for _, id := range sel.QuestionIDs {
			if q, ok := qMap[id]; ok {
				qSnaps = append(qSnaps, q.Clone())
			}
		}
	}
	if len(qSnaps) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未能加载所选题目，请刷新后重试。"})
		return
	}
	matchesObj := map[string]any{}
	for id, m := range sel.Matches {
		matchesObj[id] = map[string]any{
			"score":       float64(m.Score),
			"requirement": m.Requirement,
			"reason":      m.Reason,
		}
	}
	sourceMode := "ai_select"
	if isGen {
		sourceMode = "ai_generate"
	}
	memID := newSessionID("", now)
	if len(qSnaps) > maxTotal {
		maxTotal = len(qSnaps)
	}
	rec := library.Record{
		"record_version":  float64(1),
		"memorization_id": memID,
		"day":             quota.DayKey(now, loc),
		"created_at":      now.Format(time.RFC3339Nano),
		"source_mode":     sourceMode,
		"title":           fullTitle,
		"role":            role,
		"jd_id":           savedJDID,
		"jd_title":        shortTitle,
		"jd_summary":      sel.JDSummary,
		"jd_requirements": toStrAnySlice(sel.CoreRequirements),
		"jd_gaps":         toStrAnySlice(sel.Gaps),
		"jd_matches":      matchesObj,
		"projects":        toStrAnySlice(req.ProjectIDs),
		"experiences":     toStrAnySlice(req.ExperienceIDs),
		"sections":        toStrAnySlice(req.Sections),
		"total":           float64(len(qSnaps)),
		"max_total":       float64(maxTotal),
		"candidate_count": float64(sel.CandidateCount),
		"review_limit":    float64(0),
		"plan_id":         "",
		"reviews":         []any{},
		"questions":       toAnySlice(qSnaps),
	}
	if err := s.store.SaveMemorization(memID, rec); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, map[string]any{"memorizationId": memID})
}

func (s *Server) handleCreateCustomMemorization(w http.ResponseWriter, r *http.Request) {
	var req customMemorizationRequest
	if !decodeBody(w, r, &req) {
		return
	}
	input, bank, title, company, role, jdContent, requirement, maxTotal, status, err := s.resolveCustomSelectionInput(req, true)
	if err != nil {
		writeJSON(w, status, map[string]any{"error": err.Error()})
		return
	}
	prof, key, err := s.activeAIProfileAndKey()
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	sel, err := interview.SelectJDQuestions(r.Context(), input, func(ctx context.Context, system, payload string) (string, error) {
		return ai.Request(ctx, prof, key, system, payload, 2)
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.persistCustomMemorization(w, r, bank, req, title, company, role, jdContent, requirement, maxTotal, sel)
}

func (s *Server) handleBuildCustomExternalPrompt(w http.ResponseWriter, r *http.Request) {
	var req customMemorizationRequest
	if !decodeBody(w, r, &req) {
		return
	}
	input, _, _, _, _, _, _, _, status, err := s.resolveCustomSelectionInput(req, true)
	if err != nil {
		writeJSON(w, status, map[string]any{"error": err.Error()})
		return
	}
	built, err := interview.BuildJDExternalPrompt(input)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, built)
}

func (s *Server) handleImportCustomExternalMemorization(w http.ResponseWriter, r *http.Request) {
	var req customMemorizationRequest
	if !decodeBody(w, r, &req) {
		return
	}
	input, bank, title, company, role, jdContent, requirement, maxTotal, status, err := s.resolveCustomSelectionInput(req, false)
	if err != nil {
		writeJSON(w, status, map[string]any{"error": err.Error()})
		return
	}
	sel, err := interview.ParseJDExternalResponse(req.RawResponse, input)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.persistCustomMemorization(w, r, bank, req, title, company, role, jdContent, requirement, maxTotal, sel)
}

func (s *Server) handleDeleteMemorization(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeleteMemorization(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, nil)
}
