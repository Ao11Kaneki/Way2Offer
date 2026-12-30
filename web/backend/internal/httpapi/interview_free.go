package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

type freePromptBuildReq struct {
	ProfileID           string   `json:"profileId"`
	ModelOverride       string   `json:"modelOverride"`
	Company             string   `json:"company"`
	Role                string   `json:"role"`
	Round               string   `json:"round"`
	Topics              []string `json:"topics"`
	QuestionCount       int      `json:"questionCount"`
	FollowupDepth       string   `json:"followupDepth"`
	FeedbackMode        string   `json:"feedbackMode"`
	ExtraFocus          string   `json:"extraFocus"`
	PressureVerify      bool     `json:"pressureVerify"`
	ResumeID            string   `json:"resumeId"`
	JobDescriptionID    string   `json:"jobDescriptionId"`
	JobDescription      string   `json:"jobDescription"`
	ProjectIDs          []string `json:"projectIds"`
	ExperienceIDs       []string `json:"experienceIds"`
	PreviousSessionID   string   `json:"previousSessionId"`
	CompanyHintsContext string   `json:"companyHintsContext"`
	RealInterviewTitle  string   `json:"realInterviewTitle"`
	RealInterviewScript string   `json:"realInterviewScript"`
}

func (s *Server) buildPromptFromReq(req freePromptBuildReq) (prompt string, resumeTitle string, topicsSummary string) {
	bank, _ := s.store.LoadBank()
	resumes, _ := s.store.LoadResumes()
	projDocs, _ := s.store.LoadProjectDocs()
	expDocs, _ := s.store.LoadExperienceDocs()

	var resumeText string
	if req.ResumeID != "" {
		for _, res := range resumes.Resumes {
			if res.ID == req.ResumeID {
				resumeTitle = res.Title
				ext := strings.ToLower(res.FileExtension)
				if ext == "md" || ext == "markdown" || ext == "txt" {
					if p, err := storage.SafeJoin(s.store.ResumesDir(), res.StoredFile); err == nil {
						if b, err := os.ReadFile(p); err == nil {
							resumeText = string(b)
						}
					}
				} else {
					resumeText = fmt.Sprintf("（已选择 %s 格式简历：%s）", strings.ToUpper(ext), res.Title)
				}
				break
			}
		}
	}

	var projContexts []string
	for _, pid := range req.ProjectIDs {
		var pName string
		for _, p := range bank.Records("projects") {
			if p.Str("id") == pid {
				pName = p.Str("name")
				break
			}
		}
		var docExcerpt string
		for _, d := range projDocs.Documents {
			if d.ProjectID == pid && d.StoredFile != nil {
				if fp, err := s.resolveDocFilePath("project", *d.StoredFile, d.SourcePath, d.Mode); err == nil {
					if b, err := os.ReadFile(fp); err == nil {
						docExcerpt = string(b)
						break
					}
				}
			}
		}
		if docExcerpt != "" {
			r := []rune(docExcerpt)
			if len(r) > 3500 {
				docExcerpt = string(r[:3500])
			}
			projContexts = append(projContexts, fmt.Sprintf("### 项目：%s\n%s", pName, docExcerpt))
		} else {
			var lines []string
			for _, q := range bank.Records("questions") {
				if library.IsDeprecated(q) {
					continue
				}
				if q.Str("section") == "项目" && q.Str("project_id") == pid && strings.TrimSpace(q.Str("answer")) != "" {
					ans := []rune(strings.TrimSpace(q.Str("answer")))
					if len(ans) > 280 {
						ans = ans[:280]
					}
					lines = append(lines, fmt.Sprintf("- %s：%s", q.Str("title"), string(ans)))
					if len(lines) >= 6 {
						break
					}
				}
			}
			if len(lines) > 0 {
				projContexts = append(projContexts, fmt.Sprintf("### 项目：%s\n%s", pName, strings.Join(lines, "\n")))
			}
		}
	}

	var expContexts []string
	for _, eid := range req.ExperienceIDs {
		for _, e := range bank.Records("experiences") {
			if e.Str("id") == eid {
				header := fmt.Sprintf("### 经历：%s（%s · %s）", e.Str("name"), e.Str("role"), e.Str("period"))
				var docExcerpt string
				for _, d := range expDocs.Documents {
					if d.ExperienceID == eid && d.StoredFile != nil {
						if fp, err := s.resolveDocFilePath("experience", *d.StoredFile, d.SourcePath, d.Mode); err == nil {
							if b, err := os.ReadFile(fp); err == nil {
								r := []rune(string(b))
								if len(r) > 2000 {
									r = r[:2000]
								}
								docExcerpt = string(r)
								break
							}
						}
					}
				}
				expContexts = append(expContexts, strings.TrimSpace(header+"\n"+docExcerpt))
				break
			}
		}
	}

	topicLabels := map[string]string{
		"project": "项目深挖", "fundamentals": "八股基础", "systemDesign": "场景与系统设计", "algorithm": "手撕算法",
	}
	var tNames []string
	for _, t := range req.Topics {
		if l, ok := topicLabels[t]; ok {
			tNames = append(tNames, l)
		}
	}
	topicsSummary = strings.Join(tNames, " / ")
	if rt := strings.TrimSpace(req.RealInterviewTitle); rt != "" {
		topicsSummary = "真题整场 · " + rt
	}

	var prevContext string
	if prevID := strings.TrimSpace(req.PreviousSessionID); prevID != "" {
		if allFree, err := s.store.LoadFreeSessions(); err == nil {
			passScore := 60
			if cfg, err := s.store.LoadCoachConfig(); err == nil {
				if ps, ok := cfg.Int("pass_score"); ok && ps > 0 {
					passScore = ps
				}
			}
			chain := interview.PreviousFreeSessionChain(allFree, prevID, 2)
			prevContext = interview.BuildPreviousRoundContext(chain, passScore, 3500)
		}
	}

	prompt = interview.BuildExternalPrompt(interview.ExternalPromptConfig{
		Company:              req.Company,
		Role:                 req.Role,
		Round:                req.Round,
		Topics:               req.Topics,
		QuestionCount:        req.QuestionCount,
		FollowupDepth:        req.FollowupDepth,
		FeedbackMode:         req.FeedbackMode,
		ExtraFocus:           req.ExtraFocus,
		PressureVerify:       req.PressureVerify,
		ResumeText:           resumeText,
		ResumeTitle:          resumeTitle,
		JobDescription:       req.JobDescription,
		ProjectIDs:           req.ProjectIDs,
		ExperienceIDs:        req.ExperienceIDs,
		ProjectContexts:      projContexts,
		ExpContexts:          expContexts,
		PreviousRoundContext: prevContext,
		CompanyHintsContext:  req.CompanyHintsContext,
		RealInterviewTitle:   req.RealInterviewTitle,
		RealInterviewScript:  req.RealInterviewScript,
		Bank:                 bank,
	})
	return prompt, resumeTitle, topicsSummary
}

func (s *Server) handleBuildFreePrompt(w http.ResponseWriter, r *http.Request) {
	var req freePromptBuildReq
	if !decodeBody(w, r, &req) {
		return
	}
	prompt, resumeTitle, topicsSummary := s.buildPromptFromReq(req)
	writeJSON(w, http.StatusOK, map[string]any{
		"prompt":        prompt,
		"charCount":     len([]rune(prompt)),
		"resumeTitle":   resumeTitle,
		"topicsSummary": topicsSummary,
	})
}

func (s *Server) handleCreateFreeSession(w http.ResponseWriter, r *http.Request) {
	var req freePromptBuildReq
	if !decodeBody(w, r, &req) {
		return
	}
	prof, _, err := s.aiProfileAndKey(req.ProfileID)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	prompt, resumeTitle, topicsSummary := s.buildPromptFromReq(req)

	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = "后端工程师"
	}
	roundTitle := map[string]string{
		"firstRound": "技术一面", "secondRound": "技术二面", "thirdRound": "技术三面", "pressure": "压力深挖", "coaching": "温和引导",
	}[req.Round]
	if roundTitle == "" {
		roundTitle = "技术一面"
	}
	qCount := req.QuestionCount
	if qCount < 3 || qCount > 30 {
		qCount = 8
	}

	jdID := strings.TrimSpace(req.JobDescriptionID)
	if strings.TrimSpace(req.JobDescription) != "" {
		if savedJD, err := s.upsertJobDescription(jdID, req.Company, role, req.JobDescription); err == nil {
			jdID = savedJD.ID
		}
	}

	modelName := strings.TrimSpace(req.ModelOverride)
	if modelName == "" {
		modelName = prof.Model
	}
	now := time.Now()
	fs := interview.FreeSession{
		ID:               newSessionID("free", now),
		CreatedAt:        now.Format(time.RFC3339),
		Role:             role,
		RoundTitle:       roundTitle,
		QuestionCount:    qCount,
		TopicsSummary:    topicsSummary,
		ResumeTitle:      resumeTitle,
		ProfileID:        prof.ID,
		ProviderName:     prof.Name,
		ModelName:        modelName,
		SystemPrompt:     prompt,
		Messages:         []interview.FreeTurn{},
		Active:           true,
		CompanyName:      strings.TrimSpace(req.Company),
		JobDescriptionID: jdID,
		JobDescription:    strings.TrimSpace(req.JobDescription),
		Source:            "inApp",
		PreviousSessionID: strings.TrimSpace(req.PreviousSessionID),
	}
	if err := s.store.SaveFreeSession(fs); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, map[string]any{"freeSession": fs})
}

func writeSSEEvent(w http.ResponseWriter, flusher http.Flusher, event string, payload any) {
	b, _ := json.Marshal(payload)
	fmt.Fprintf(w, "event: %s\ndata: %s\n\n", event, string(b))
	flusher.Flush()
}

// handleStreamFreeSession streams assistant responses via Server-Sent Events (SSE).
func (s *Server) handleStreamFreeSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Message                string `json:"message"`
		MessageID              string `json:"messageId"`
		MarkFinishedAfterReply bool   `json:"markFinishedAfterReply"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	fs, err := s.store.LoadFreeSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "自由面试会话不存在"})
		return
	}
	if !fs.Active || fs.Source == "externalReceipt" {
		writeJSON(w, 400, map[string]string{"error": "该场次已结束"})
		return
	}
	prof, key, err := s.aiProfileAndKey(fs.ProfileID)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}

	if fs.ModelName != "" {
		prof.Model = fs.ModelName
	}
	msgText := strings.TrimSpace(req.Message)
	if msgText != "" {
		msgID := strings.TrimSpace(req.MessageID)
		alreadySaved := false
		if msgID != "" {
			for _, m := range fs.Messages {
				if m.Role == "user" && m.ID == msgID {
					alreadySaved = true
					break
				}
			}
		} else {
			msgID = quota.NewUUID()
		}
		if !alreadySaved {
			fs.Messages = append(fs.Messages, interview.FreeTurn{
				ID:        msgID,
				Role:      "user",
				Content:   msgText,
				CreatedAt: time.Now().Format(time.RFC3339),
			})
			_ = s.store.SaveFreeSession(fs)
			s.notifyInterviewMutated()
		}
	}

	rawTurns := fs.Messages
	if len(rawTurns) == 0 {
		rawTurns = []interview.FreeTurn{{
			ID:        quota.NewUUID(),
			Role:      "user",
			Content:   "请开始面试，直接提出第 1 题。",
			CreatedAt: time.Now().Format(time.RFC3339),
		}}
	}
	coalesced := interview.CoalesceUserMessages(rawTurns, fs.SystemPrompt)
	chatMsgs := make([]ai.ChatMessage, len(coalesced))
	for i, c := range coalesced {
		chatMsgs[i] = ai.ChatMessage{Role: c.Role, Content: c.Content}
	}

	flusher, ok := w.(http.Flusher)
	if !ok {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "streaming unsupported"})
		return
	}
	w.Header().Set("Content-Type", "text/event-stream; charset=utf-8")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no")
	w.WriteHeader(http.StatusOK)
	flusher.Flush()

	full, streamErr := ai.StreamChat(r.Context(), prof, key, chatMsgs, func(delta string) {
		writeSSEEvent(w, flusher, "delta", map[string]string{"delta": delta})
	})
	if streamErr != nil && strings.TrimSpace(full) == "" {
		writeSSEEvent(w, flusher, "error", map[string]string{"error": streamErr.Error()})
		return
	}

	if strings.TrimSpace(full) != "" {
		fs.Messages = append(fs.Messages, interview.FreeTurn{
			ID:        quota.NewUUID(),
			Role:      "assistant",
			Content:   full,
			CreatedAt: time.Now().Format(time.RFC3339),
		})
	}
	userTurns := 0
	for _, m := range fs.Messages {
		if m.Role == "user" {
			userTurns++
		}
	}
	if interview.ShouldAutoFinishFreeSession(full, userTurns, req.MarkFinishedAfterReply) {
		fs.Active = false
		fs.FinishedAt = time.Now().Format(time.RFC3339)
		parsed := interview.ParseReceipt(full)
		fs.ResultSummary = &parsed.Summary
	}
	_ = s.store.SaveFreeSession(fs)
	if !fs.Active {
		s.scheduleObsidianAutoSync()
	}
	rev := s.notifyInterviewMutated()
	writeSSEEvent(w, flusher, "done", map[string]any{"session": fs, "revision": strconv.FormatUint(rev, 10)})
}

func (s *Server) handleSetFreeQuestionMastered(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		QuestionID string `json:"questionId"`
		Mastered   bool   `json:"mastered"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	fs, err := s.store.LoadFreeSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "会话不存在"})
		return
	}
	if fs.ResultSummary != nil {
		for i := range fs.ResultSummary.Questions {
			if fs.ResultSummary.Questions[i].ID == req.QuestionID {
				m := req.Mastered
				fs.ResultSummary.Questions[i].Mastered = &m
			}
		}
	}
	if err := s.store.SaveFreeSession(fs); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondInterviewMutated(w, r, nil)
}

func (s *Server) handleFinishFreeSession(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	fs, err := s.store.LoadFreeSession(id)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "会话不存在"})
		return
	}
	if fs.Active {
		fs.Active = false
		if fs.FinishedAt == "" {
			fs.FinishedAt = time.Now().Format(time.RFC3339)
		}
		if fs.ResultSummary == nil {
			for i := len(fs.Messages) - 1; i >= 0; i-- {
				if fs.Messages[i].Role == "assistant" {
					parsed := interview.ParseReceipt(fs.Messages[i].Content)
					if parsed.Format != "rawTranscript" {
						fs.ResultSummary = &parsed.Summary
					}
					break
				}
			}
		}
		if err := s.store.SaveFreeSession(fs); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		s.scheduleObsidianAutoSync()
	}
	s.respondInterviewMutated(w, r, map[string]any{"freeSession": fs})
}

func (s *Server) handleDeleteFreeSession(w http.ResponseWriter, r *http.Request) {
	if err := s.store.DeleteFreeSession(r.PathValue("id")); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, nil)
}

// --- External AI Receipt Live Preview & Import ---

func (s *Server) handlePreviewExternalReceipt(w http.ResponseWriter, r *http.Request) {
	var req struct {
		RawText string `json:"rawText"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"parsed": interview.ParseReceipt(req.RawText)})
}

func (s *Server) handleImportExternalReceipt(w http.ResponseWriter, r *http.Request) {
	var req struct {
		ProviderName     string `json:"providerName"`
		Company          string `json:"company"`
		Role             string `json:"role"`
		RoundTitle       string `json:"roundTitle"`
		QuestionCount    int    `json:"questionCount"`
		TopicsSummary    string `json:"topicsSummary"`
		ResumeTitle      string `json:"resumeTitle"`
		JobDescriptionID string `json:"jobDescriptionId"`
		JobDescription    string `json:"jobDescription"`
		PreviousSessionID string `json:"previousSessionId"`
		RawText           string `json:"rawText"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.RawText) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请粘贴外部 AI 的复盘报告或回执内容"})
		return
	}
	parsed := interview.ParseReceipt(req.RawText)
	company := strings.TrimSpace(req.Company)
	if company == "" {
		company = parsed.Company
	}
	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = parsed.Role
	}
	if role == "" {
		role = "后端工程师"
	}
	roundTitle := strings.TrimSpace(req.RoundTitle)
	if roundTitle == "" {
		roundTitle = parsed.Round
	}
	if roundTitle == "" {
		roundTitle = "技术一面"
	}
	qCount := req.QuestionCount
	if qCount <= 0 {
		if parsed.QuestionCount > 0 {
			qCount = parsed.QuestionCount
		} else if len(parsed.Summary.Questions) > 0 {
			qCount = len(parsed.Summary.Questions)
		} else {
			qCount = 8
		}
	}
	provider := strings.TrimSpace(req.ProviderName)
	if provider == "" {
		provider = "外部 AI"
	}
	jdID := strings.TrimSpace(req.JobDescriptionID)
	if strings.TrimSpace(req.JobDescription) != "" {
		if savedJD, err := s.upsertJobDescription(jdID, company, role, req.JobDescription); err == nil {
			jdID = savedJD.ID
		}
	}

	now := time.Now()
	fs := interview.FreeSession{
		ID:               newSessionID("ext", now),
		CreatedAt:        now.Format(time.RFC3339),
		FinishedAt:       now.Format(time.RFC3339),
		Role:             role,
		RoundTitle:       roundTitle,
		QuestionCount:    qCount,
		TopicsSummary:    strings.TrimSpace(req.TopicsSummary),
		ResumeTitle:      strings.TrimSpace(req.ResumeTitle),
		ProfileID:        "external",
		ProviderName:     provider,
		ModelName:        provider,
		SystemPrompt:     "",
		Messages:         []interview.FreeTurn{{ID: quota.NewUUID(), Role: "assistant", Content: parsed.CleanMarkdown, CreatedAt: now.Format(time.RFC3339)}},
		Active:           false,
		CompanyName:      company,
		JobDescriptionID: jdID,
		JobDescription:   strings.TrimSpace(req.JobDescription),
		ResultSummary:     &parsed.Summary,
		Source:            "externalReceipt",
		PreviousSessionID: strings.TrimSpace(req.PreviousSessionID),
	}
	if err := s.store.SaveFreeSession(fs); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.scheduleObsidianAutoSync()
	s.respondInterviewMutated(w, r, map[string]any{"importedSessionId": fs.ID, "freeSession": fs})
}

// Keep unused library import clean if needed
var _ library.Record
