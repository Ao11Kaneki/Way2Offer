package httpapi

import (
	"encoding/json"
	"io/fs"
	"net/http"
	"path"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/storage"
	"way2offer-web/internal/syncengine"
)

const AppVersion = "1.5.2"

// Server exposes REST endpoints and serves the embedded React SPA.
type Server struct {
	vaultMu         sync.Mutex
	store           *storage.Store
	secrets         *ai.SecretStore
	events          *changeBroker
	syncMgr         *syncengine.Manager
	accessToken     string
	mux             *http.ServeMux
	stopCh          chan struct{}
	libWatchMu       sync.Mutex
	libLastStatFP    string
	libLastCanonSHA  string
	updateMu         sync.Mutex
	updateETag       string
	updateCheckedAt  time.Time
	updateCached        *AppUpdateInfo
	githubReleaseURL    string
	githubWebReleaseURL string
}

func NewServer(store *storage.Store, accessToken string) (*Server, error) {
	secrets := ai.NewSecretStore(store.DataDir)
	events := newChangeBroker()
	syncMgr, err := syncengine.NewManager(syncengine.ManagerOptions{
		DataDir:    store.DataDir,
		LibraryDir: store.LibraryDir(),
		StateDir:   filepath.Join(store.DataDir, ".sync-state"),
		Secrets:    secrets,
		OnRemoteApplied: func(scopes []string, ids []string) {
			events.Publish(scopes, ids)
		},
	})
	if err != nil {
		return nil, err
	}
	syncMgr.StartScheduler(30 * time.Second)
	s := &Server{
		store:       store,
		secrets:     secrets,
		events:      events,
		syncMgr:     syncMgr,
		accessToken: strings.TrimSpace(accessToken),
		mux:         http.NewServeMux(),
		stopCh:      make(chan struct{}),
	}
	s.registerRoutes()
	s.startLibraryWatcher(2 * time.Second)
	return s, nil
}

func (s *Server) Close() error {
	select {
	case <-s.stopCh:
	default:
		close(s.stopCh)
	}
	if s.syncMgr != nil {
		return s.syncMgr.Close()
	}
	return nil
}

func (s *Server) Handler() http.Handler {
	return s.mux
}

func (s *Server) registerRoutes() {
	s.mux.HandleFunc("GET /api/health", s.handleHealth)
	s.mux.HandleFunc("GET /api/auth/status", s.handleAuthStatus)
	s.mux.HandleFunc("POST /api/auth/unlock", s.handleAuthUnlock)
	s.mux.HandleFunc("POST /api/auth/logout", s.handleAuthLogout)
	s.mux.HandleFunc("GET /api/bootstrap", s.requireAuth(s.handleBootstrap))
	s.mux.HandleFunc("GET /api/app/update-check", s.requireAuth(s.handleUpdateCheck))
	s.mux.HandleFunc("PATCH /api/preferences", s.requireAuth(s.handleUpdatePreferences))

	// Workspace, Goals, Phases, Categories, Tasks
	s.mux.HandleFunc("GET /api/workspace", s.requireAuth(s.handleGetWorkspace))
	s.mux.HandleFunc("POST /api/workspace/settle", s.requireAuth(s.handleGetWorkspace))
	s.mux.HandleFunc("POST /api/goals", s.requireAuth(s.handleAddGoal))
	s.mux.HandleFunc("PATCH /api/goals/{id}", s.requireAuth(s.handleRenameGoal))
	s.mux.HandleFunc("POST /api/goals/{id}/select", s.requireAuth(s.handleSelectGoal))
	s.mux.HandleFunc("POST /api/goals/{id}/complete", s.requireAuth(s.handleCompleteGoal))
	s.mux.HandleFunc("DELETE /api/goals/{id}", s.requireAuth(s.handleDeleteGoal))
	s.mux.HandleFunc("POST /api/goals/{id}/notes", s.requireAuth(s.handleAddGoalNote))
	s.mux.HandleFunc("DELETE /api/goals/{id}/notes/{recordId}", s.requireAuth(s.handleDeleteGoalNote))

	s.mux.HandleFunc("POST /api/phases", s.requireAuth(s.handleAddPhase))
	s.mux.HandleFunc("PATCH /api/phases/{id}", s.requireAuth(s.handleUpdatePhase))
	s.mux.HandleFunc("POST /api/phases/{id}/activate", s.requireAuth(s.handleActivatePhase))
	s.mux.HandleFunc("POST /api/phases/{id}/end", s.requireAuth(s.handleEndPhase))
	s.mux.HandleFunc("POST /api/phases/{id}/reopen", s.requireAuth(s.handleReopenPhase))
	s.mux.HandleFunc("DELETE /api/phases/{id}", s.requireAuth(s.handleDeletePhase))

	s.mux.HandleFunc("POST /api/categories", s.requireAuth(s.handleAddCategory))
	s.mux.HandleFunc("PATCH /api/categories/{id}", s.requireAuth(s.handleRenameCategory))
	s.mux.HandleFunc("DELETE /api/categories/{id}", s.requireAuth(s.handleDeleteCategory))
	s.mux.HandleFunc("POST /api/categories/reorder", s.requireAuth(s.handleReorderCategories))

	s.mux.HandleFunc("POST /api/tasks", s.requireAuth(s.handleAddTask))
	s.mux.HandleFunc("PATCH /api/tasks/{id}", s.requireAuth(s.handleUpdateTask))
	s.mux.HandleFunc("DELETE /api/tasks/{id}", s.requireAuth(s.handleDeleteTask))
	s.mux.HandleFunc("POST /api/tasks/{id}/progress", s.requireAuth(s.handleSetProgress))
	s.mux.HandleFunc("POST /api/tasks/{id}/option-progress", s.requireAuth(s.handleSetOptionProgress))
	s.mux.HandleFunc("POST /api/tasks/{id}/select-option", s.requireAuth(s.handleSelectTaskOption))
	s.mux.HandleFunc("POST /api/tasks/{id}/toggle", s.requireAuth(s.handleToggleComplete))
	s.mux.HandleFunc("POST /api/tasks/{id}/increment", s.requireAuth(s.handleIncrementTask))
	s.mux.HandleFunc("POST /api/tasks/{id}/advance", s.requireAuth(s.handleAdvanceTask))
	s.mux.HandleFunc("POST /api/tasks/{id}/stop", s.requireAuth(s.handleStopTask))
	s.mux.HandleFunc("POST /api/tasks/{id}/resume", s.requireAuth(s.handleResumeTask))
	s.mux.HandleFunc("POST /api/tasks/{id}/note", s.requireAuth(s.handleTaskNote))
	s.mux.HandleFunc("POST /api/tasks/{id}/allocations", s.requireAuth(s.handleTaskAllocations))
	s.mux.HandleFunc("POST /api/tasks/{id}/convert-units", s.requireAuth(s.handleConvertWorkUnits))
	s.mux.HandleFunc("POST /api/tasks/reorder", s.requireAuth(s.handleReorderTasks))
	s.mux.HandleFunc("POST /api/tasks/merge", s.requireAuth(s.handleMergeTasks))
	s.mux.HandleFunc("DELETE /api/archive/tasks/{id}", s.requireAuth(s.handleDeleteArchivedTask))
	s.mux.HandleFunc("DELETE /api/archive/records/{id}", s.requireAuth(s.handleDeleteLifecycleRecord))

	// Leave, Rest, History, Backfill, Statistics
	s.mux.HandleFunc("POST /api/leaves", s.requireAuth(s.handleAddLeave))
	s.mux.HandleFunc("POST /api/leaves/cancel-day", s.requireAuth(s.handleCancelLeaveDay))
	s.mux.HandleFunc("DELETE /api/leaves/{id}/remaining", s.requireAuth(s.handleCancelRemainingLeave))
	s.mux.HandleFunc("POST /api/rest/today", s.requireAuth(s.handleTakeRestToday))
	s.mux.HandleFunc("POST /api/rest/dismiss", s.requireAuth(s.handleDismissRestPrompt))
	s.mux.HandleFunc("POST /api/rest", s.requireAuth(s.handleAddRest))
	s.mux.HandleFunc("POST /api/rest/cancel-day", s.requireAuth(s.handleCancelRestDay))
	s.mux.HandleFunc("GET /api/history/day", s.requireAuth(s.handleHistoryDay))
	s.mux.HandleFunc("GET /api/history/summary", s.requireAuth(s.handleHistorySummary))
	s.mux.HandleFunc("POST /api/history/backfill", s.requireAuth(s.handleBackfill))
	s.mux.HandleFunc("POST /api/history/delete-record", s.requireAuth(s.handleDeleteHistoryRecord))

	// Quick Notes
	s.mux.HandleFunc("GET /api/quick-notes", s.requireAuth(s.handleGetQuickNotes))
	s.mux.HandleFunc("POST /api/quick-notes", s.requireAuth(s.handleCreateQuickNote))
	s.mux.HandleFunc("PATCH /api/quick-notes/{id}", s.requireAuth(s.handleUpdateQuickNote))
	s.mux.HandleFunc("DELETE /api/quick-notes/{id}", s.requireAuth(s.handleDeleteQuickNote))
	s.mux.HandleFunc("POST /api/quick-notes/batch-delete", s.requireAuth(s.handleBatchDeleteQuickNotes))

	// Knowledge Library: Bank, Questions, Topics, Entities, Personal Interviews
	s.mux.HandleFunc("POST /api/library/packet", s.requireAuth(s.handlePacket))
	s.mux.HandleFunc("POST /api/library/agent", s.requireAuth(s.handleAgentWorkspace))
	s.mux.HandleFunc("PUT /api/library/agent", s.requireAuth(s.handleAgentWorkspace))
	s.mux.HandleFunc("GET /api/library/agent/skills", s.requireAuth(s.handleDownloadSkills))
	s.mux.HandleFunc("GET /api/library", s.requireAuth(s.handleGetLibrary))
	s.mux.HandleFunc("GET /api/library/duplicates", s.requireAuth(s.handleCheckDuplicates))
	s.mux.HandleFunc("POST /api/library/questions", s.requireAuth(s.handleCreateQuestion))
	s.mux.HandleFunc("POST /api/library/questions/generate-answer", s.requireAuth(s.handleGenerateQuestionAnswer))
	s.mux.HandleFunc("PUT /api/library/questions/{id}", s.requireAuth(s.handleUpdateQuestion))
	s.mux.HandleFunc("DELETE /api/library/questions/{id}", s.requireAuth(s.handleDeleteQuestion))
	s.mux.HandleFunc("POST /api/library/memorization/toggle", s.requireAuth(s.handleToggleMemorization))
	s.mux.HandleFunc("POST /api/library/star/toggle", s.requireAuth(s.handleToggleStarred))
	s.mux.HandleFunc("PUT /api/library/order", s.requireAuth(s.handleUpdateOrder))
	s.mux.HandleFunc("PUT /api/library/topics", s.requireAuth(s.handleUpdateTopics))
	s.mux.HandleFunc("POST /api/library/projects", s.requireAuth(s.handleCreateProject))
	s.mux.HandleFunc("POST /api/library/experiences", s.requireAuth(s.handleCreateExperience))
	s.mux.HandleFunc("POST /api/library/personal-interviews", s.requireAuth(s.handleUpsertPersonalInterview))
	s.mux.HandleFunc("PUT /api/library/personal-interviews/{id}", s.requireAuth(s.handleUpsertPersonalInterview))
	s.mux.HandleFunc("DELETE /api/library/personal-interviews/{id}", s.requireAuth(s.handleDeletePersonalInterview))
	s.mux.HandleFunc("PUT /api/library/personal-interview-categories", s.requireAuth(s.handleUpdatePersonalInterviewCategories))
	s.mux.HandleFunc("POST /api/library/personal-interviews/extract", s.requireAuth(s.handleExtractPersonalInterview))
	s.mux.HandleFunc("POST /api/library/personal-interviews/rematch", s.requireAuth(s.handleRematchPersonalInterview))
	s.mux.HandleFunc("POST /api/library/personal-interviews/generate-answer", s.requireAuth(s.handleGeneratePersonalAnswer))
	s.mux.HandleFunc("GET /api/library/external-interviews", s.requireAuth(s.handleListExternalInterviews))
	s.mux.HandleFunc("GET /api/library/external-interviews/{id}", s.requireAuth(s.handleGetExternalInterview))
	s.mux.HandleFunc("POST /api/library/external-interviews/{id}/practice", s.requireAuth(s.handleAdjustExternalInterviewPractice))

	// Panoramic Docs & Assets + Personal Resumes
	s.mux.HandleFunc("PUT /api/library/doc-options/{kind}", s.requireAuth(s.handleDocOptions))
	s.mux.HandleFunc("POST /api/library/doc-link/{kind}", s.requireAuth(s.handleLinkDoc))
	s.mux.HandleFunc("POST /api/library/experience-workspace", s.requireAuth(s.handleInitializeExperienceWorkspace))
	s.mux.HandleFunc("PUT /api/library/entities/{kind}/{id}", s.requireAuth(s.handleRelocateEntity))
	s.mux.HandleFunc("DELETE /api/library/entities/{kind}/{id}", s.requireAuth(s.handleRemoveLibraryEntity))
	s.mux.HandleFunc("GET /api/library/docs/{kind}/{id}", s.requireAuth(s.handleGetDoc))
	s.mux.HandleFunc("POST /api/library/docs/{kind}", s.requireAuth(s.handleCreateDoc))
	s.mux.HandleFunc("PUT /api/library/docs/{kind}/reorder", s.requireAuth(s.handleReorderDocs))
	s.mux.HandleFunc("PUT /api/library/docs/{kind}/{id}", s.requireAuth(s.handleUpdateDoc))
	s.mux.HandleFunc("DELETE /api/library/docs/{kind}/{id}", s.requireAuth(s.handleDeleteDoc))
	s.mux.HandleFunc("POST /api/library/docs/{kind}/{id}/assets", s.requireAuth(s.handleUploadDocAsset))
	s.mux.HandleFunc("GET /api/library/docs/{kind}/{id}/asset/{filepath...}", s.requireAuth(s.handleServeLinkedDocAsset))
	s.mux.HandleFunc("GET /api/library/doc-assets/{kind}/{filepath...}", s.requireAuth(s.handleServeDocAsset))
	s.mux.HandleFunc("POST /api/library/question-assets", s.requireAuth(s.handleUploadQuestionAsset))
	s.mux.HandleFunc("GET /api/library/question-assets/{filepath...}", s.requireAuth(s.handleServeQuestionAsset))
	s.mux.HandleFunc("POST /api/library/resumes", s.requireAuth(s.handleUploadResume))
	s.mux.HandleFunc("PATCH /api/library/resumes/{id}", s.requireAuth(s.handleRenameResume))
	s.mux.HandleFunc("PUT /api/library/resumes/reorder", s.requireAuth(s.handleReorderResumes))
	s.mux.HandleFunc("DELETE /api/library/resumes/{id}", s.requireAuth(s.handleDeleteResume))
	s.mux.HandleFunc("GET /api/library/resumes/{id}/file", s.requireAuth(s.handleServeResumeFile))

	// Algorithms (CodeTop / Hot 100 / LeetCode Descriptions)
	s.mux.HandleFunc("POST /api/library/algorithms/codetop/apply", s.requireAuth(s.handleApplyCodeTop))
	s.mux.HandleFunc("POST /api/library/algorithms/codetop/refresh", s.requireAuth(s.handleRefreshCodeTop))
	s.mux.HandleFunc("GET /api/library/algorithms/codetop/company/{companyId}", s.requireAuth(s.handleGetCodeTopCompany))
	s.mux.HandleFunc("POST /api/library/algorithms/hot100/toggle", s.requireAuth(s.handleToggleHot100))
	s.mux.HandleFunc("POST /api/library/algorithms/hot100/refresh", s.requireAuth(s.handleRefreshHot100))
	s.mux.HandleFunc("GET /api/library/algorithms/leetcode/{slug}", s.requireAuth(s.handleGetLeetCodeDescription))

	// AI Multi-Provider Proxy & Encrypted Secrets
	s.mux.HandleFunc("GET /api/ai/profiles", s.requireAuth(s.handleGetAIProfiles))
	s.mux.HandleFunc("POST /api/ai/profiles", s.requireAuth(s.handleCreateAIProfile))
	s.mux.HandleFunc("PUT /api/ai/profiles/{id}", s.requireAuth(s.handleUpdateAIProfile))
	s.mux.HandleFunc("POST /api/ai/profiles/{id}/activate", s.requireAuth(s.handleActivateAIProfile))
	s.mux.HandleFunc("DELETE /api/ai/profiles/{id}", s.requireAuth(s.handleDeleteAIProfile))
	s.mux.HandleFunc("POST /api/ai/profiles/{id}/models", s.requireAuth(s.handleFetchAIModels))
	s.mux.HandleFunc("POST /api/ai/profiles/{id}/test", s.requireAuth(s.handleTestAIProfile))
	s.mux.HandleFunc("POST /api/ai/generate-acm", s.requireAuth(s.handleGenerateACMCode))

	// Daily Quiz (pinned daily task + spaced-repetition active recall)
	s.mux.HandleFunc("GET /api/daily-quiz/overview", s.requireAuth(s.handleGetDailyQuizOverview))
	s.mux.HandleFunc("PUT /api/daily-quiz/config", s.requireAuth(s.handleUpdateDailyQuizConfig))
	s.mux.HandleFunc("POST /api/daily-quiz/start", s.requireAuth(s.handleStartDailyQuiz))
	s.mux.HandleFunc("POST /api/daily-quiz/sessions/{id}/answer", s.requireAuth(s.handleAnswerDailyQuiz))

	// Mock Interview Center, Direct Memorization, JDs, Free AI SSE & External Receipts
	s.mux.HandleFunc("GET /api/interview/overview", s.requireAuth(s.handleGetInterviewOverview))
	s.mux.HandleFunc("PUT /api/interview/config", s.requireAuth(s.handleUpdateCoachConfig))
	s.mux.HandleFunc("POST /api/interview/jds", s.requireAuth(s.handleCreateJD))
	s.mux.HandleFunc("PUT /api/interview/jds/{id}", s.requireAuth(s.handleUpdateJD))
	s.mux.HandleFunc("DELETE /api/interview/jds/{id}", s.requireAuth(s.handleDeleteJD))
	s.mux.HandleFunc("PUT /api/interview/job-board", s.requireAuth(s.handleUpdateJobBoard))
	s.mux.HandleFunc("POST /api/interview/job-applications", s.requireAuth(s.handleCreateJobApplication))
	s.mux.HandleFunc("PUT /api/interview/job-applications/{id}", s.requireAuth(s.handleUpdateJobApplication))
	s.mux.HandleFunc("DELETE /api/interview/job-applications/{id}", s.requireAuth(s.handleDeleteJobApplication))
	s.mux.HandleFunc("DELETE /api/interview/plans/{id}", s.requireAuth(s.handleDeletePlan))

	s.mux.HandleFunc("POST /api/interview/sessions", s.requireAuth(s.handleStartBankSession))
	s.mux.HandleFunc("POST /api/interview/sessions/{id}/answer", s.requireAuth(s.handleAnswerBankSession))
	s.mux.HandleFunc("POST /api/interview/sessions/{id}/next", s.requireAuth(s.handleNextBankQuestion))
	s.mux.HandleFunc("POST /api/interview/sessions/{id}/followup", s.requireAuth(s.handleAddBankFollowup))
	s.mux.HandleFunc("POST /api/interview/sessions/{id}/finish", s.requireAuth(s.handleFinishBankSession))
	s.mux.HandleFunc("DELETE /api/interview/sessions/{id}", s.requireAuth(s.handleDeleteBankSession))

	s.mux.HandleFunc("POST /api/interview/memorizations", s.requireAuth(s.handleCreateMemorization))
	s.mux.HandleFunc("POST /api/interview/memorizations/jd", s.requireAuth(s.handleCreateJDMemorization))
	s.mux.HandleFunc("POST /api/interview/memorizations/jd/prompt", s.requireAuth(s.handleBuildJDExternalPrompt))
	s.mux.HandleFunc("POST /api/interview/memorizations/jd/import", s.requireAuth(s.handleImportJDExternalMemorization))
	s.mux.HandleFunc("POST /api/interview/memorizations/custom", s.requireAuth(s.handleCreateCustomMemorization))
	s.mux.HandleFunc("POST /api/interview/memorizations/custom/prompt", s.requireAuth(s.handleBuildCustomExternalPrompt))
	s.mux.HandleFunc("POST /api/interview/memorizations/custom/import", s.requireAuth(s.handleImportCustomExternalMemorization))
	s.mux.HandleFunc("DELETE /api/interview/memorizations/{id}", s.requireAuth(s.handleDeleteMemorization))

	s.mux.HandleFunc("POST /api/interview/free/prompt", s.requireAuth(s.handleBuildFreePrompt))
	s.mux.HandleFunc("POST /api/interview/free/sessions", s.requireAuth(s.handleCreateFreeSession))
	s.mux.HandleFunc("POST /api/interview/free/sessions/{id}/stream", s.requireAuth(s.handleStreamFreeSession))
	s.mux.HandleFunc("POST /api/interview/free/sessions/{id}/finish", s.requireAuth(s.handleFinishFreeSession))
	s.mux.HandleFunc("POST /api/interview/free/sessions/{id}/mastered", s.requireAuth(s.handleSetFreeQuestionMastered))
	s.mux.HandleFunc("DELETE /api/interview/free/sessions/{id}", s.requireAuth(s.handleDeleteFreeSession))
	s.mux.HandleFunc("POST /api/interview/external/preview-receipt", s.requireAuth(s.handlePreviewExternalReceipt))
	s.mux.HandleFunc("POST /api/interview/external/import-receipt", s.requireAuth(s.handleImportExternalReceipt))

	// Unified .w2obackup Backup/Restore, Obsidian Sync/ZIP, and Standalone Import Workbench
	s.mux.HandleFunc("GET /api/backup/content", s.requireAuth(s.handleBackupContent))
	s.mux.HandleFunc("GET /api/backup/export", s.requireAuth(s.handleExportBackup))
	s.mux.HandleFunc("POST /api/backup/inspect", s.requireAuth(s.handleInspectBackup))
	s.mux.HandleFunc("POST /api/backup/import", s.requireAuth(s.handleImportBackup))
	s.mux.HandleFunc("GET /api/backup/snapshots", s.requireAuth(s.handleListBackupSnapshots))
	s.mux.HandleFunc("GET /api/obsidian/content", s.requireAuth(s.handleObsidianContent))
	s.mux.HandleFunc("PUT /api/obsidian/directory", s.requireAuth(s.handleSetObsidianDirectory))
	s.mux.HandleFunc("POST /api/obsidian/pick-directory", s.requireAuth(s.handlePickObsidianDirectory))
	s.mux.HandleFunc("GET /api/obsidian/export-zip", s.requireAuth(s.handleExportObsidianZIP))
	s.mux.HandleFunc("POST /api/obsidian/sync", s.requireAuth(s.handleSyncObsidian))
	s.mux.HandleFunc("POST /api/library/import-bundle", s.requireAuth(s.handleImportBundle))
	s.mux.HandleFunc("POST /api/library/import-markdown", s.requireAuth(s.handleImportMarkdownBundle))

	// Realtime Change Stream (SSE + incremental catch-up) & Multi-Device Sync (M2)
	s.mux.HandleFunc("GET /api/events", s.requireAuth(s.handleEvents))
	s.mux.HandleFunc("GET /api/changes", s.requireAuth(s.handleChanges))
	s.mux.HandleFunc("GET /api/sync/status", s.requireAuth(s.handleSyncStatus))
	s.mux.HandleFunc("POST /api/sync/test", s.requireSyncAdmin(s.handleSyncTest))
	s.mux.HandleFunc("POST /api/sync/preview", s.requireSyncAdmin(s.handleSyncPreview))
	s.mux.HandleFunc("POST /api/sync/connect", s.requireSyncAdmin(s.handleSyncConnect))
	s.mux.HandleFunc("POST /api/sync/run", s.requireSyncAdmin(s.handleSyncRun))
	s.mux.HandleFunc("POST /api/sync/pause", s.requireSyncAdmin(s.handleSyncPause))
	s.mux.HandleFunc("POST /api/sync/resume", s.requireSyncAdmin(s.handleSyncResume))
	s.mux.HandleFunc("POST /api/sync/disconnect", s.requireSyncAdmin(s.handleSyncDisconnect))
	s.mux.HandleFunc("GET /api/sync/devices", s.requireSyncAdmin(s.handleSyncDevices))
	s.mux.HandleFunc("GET /api/sync/history", s.requireSyncAdmin(s.handleSyncHistory))
	s.mux.HandleFunc("GET /api/sync/conflicts", s.requireSyncAdmin(s.handleSyncConflicts))
	s.mux.HandleFunc("POST /api/sync/conflicts/{id}/resolve", s.requireSyncAdmin(s.handleSyncResolveConflict))
	s.mux.HandleFunc("POST /api/sync/recovery-drill", s.requireSyncAdmin(s.handleSyncRecoveryDrill))
	s.mux.HandleFunc("POST /api/sync/snapshot", s.requireSyncAdmin(s.handleSyncSnapshot))
	s.mux.HandleFunc("POST /api/sync/rebuild-epoch", s.requireSyncAdmin(s.handleSyncRebuildEpoch))
	s.mux.HandleFunc("POST /api/sync/rejoin-epoch", s.requireSyncAdmin(s.handleSyncRejoinEpoch))

	s.mux.Handle("/", s.spaHandler())
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":                 true,
		"version":            AppVersion,
		"authRequired":       s.authRequired(),
		"obsidianConfigured": s.store.EffectiveObsidianDir() != "",
	})
}

func (s *Server) handleBootstrap(w http.ResponseWriter, r *http.Request) {
	pref, err := s.store.LoadPreferences()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"version":            AppVersion,
		"dataDir":            s.store.DataDir,
		"obsidianConfigured": s.store.EffectiveObsidianDir() != "",
		"preferences":        pref,
	})
}

func (s *Server) handleUpdatePreferences(w http.ResponseWriter, r *http.Request) {
	var patch struct {
		Language                   *string `json:"language"`
		Appearance                 *string `json:"appearance"`
		DefaultLibraryMemorization *bool   `json:"defaultLibraryMemorization"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&patch); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid json"})
		return
	}
	pref, err := s.store.LoadPreferences()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if patch.Language != nil {
		if *patch.Language != "zh" && *patch.Language != "en" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid language"})
			return
		}
		pref.Language = *patch.Language
	}
	if patch.Appearance != nil {
		if *patch.Appearance != "light" && *patch.Appearance != "dark" && *patch.Appearance != "system" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid appearance"})
			return
		}
		pref.Appearance = *patch.Appearance
	}
	if patch.DefaultLibraryMemorization != nil {
		pref.DefaultLibraryMemorization = *patch.DefaultLibraryMemorization
	}
	if err := s.store.SavePreferences(pref); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"preferences": pref})
}

func (s *Server) spaHandler() http.Handler {
	sub, err := frontendFS()
	if err != nil {
		return http.NotFoundHandler()
	}
	fileServer := http.FileServer(http.FS(sub))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/api/") {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "not found"})
			return
		}
		clean := strings.TrimPrefix(path.Clean("/"+r.URL.Path), "/")
		if clean == "" {
			clean = "index.html"
		}
		if info, err := fs.Stat(sub, clean); err == nil && !info.IsDir() {
			fileServer.ServeHTTP(w, r)
			return
		}
		// SPA history fallback
		data, err := fs.ReadFile(sub, "index.html")
		if err != nil {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			_, _ = w.Write([]byte("<!doctype html><title>Way2Offer Dev</title><p>Run Vite dev server or make build.</p>"))
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		_, _ = w.Write(data)
	})
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}
