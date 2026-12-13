package httpapi

import (
	"encoding/json"
	"io/fs"
	"net/http"
	"path"
	"strings"

	"way2offer-web/internal/storage"
)

const AppVersion = "0.4.0-step4"

// Server exposes REST endpoints and serves the embedded React SPA.
type Server struct {
	store       *storage.Store
	accessToken string
	mux         *http.ServeMux
}

func NewServer(store *storage.Store, accessToken string) (*Server, error) {
	s := &Server{
		store:       store,
		accessToken: strings.TrimSpace(accessToken),
		mux:         http.NewServeMux(),
	}
	s.registerRoutes()
	return s, nil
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
	s.mux.HandleFunc("GET /api/library", s.requireAuth(s.handleGetLibrary))
	s.mux.HandleFunc("GET /api/library/duplicates", s.requireAuth(s.handleCheckDuplicates))
	s.mux.HandleFunc("POST /api/library/questions", s.requireAuth(s.handleCreateQuestion))
	s.mux.HandleFunc("PUT /api/library/questions/{id}", s.requireAuth(s.handleUpdateQuestion))
	s.mux.HandleFunc("DELETE /api/library/questions/{id}", s.requireAuth(s.handleDeleteQuestion))
	s.mux.HandleFunc("POST /api/library/memorization/toggle", s.requireAuth(s.handleToggleMemorization))
	s.mux.HandleFunc("PUT /api/library/order", s.requireAuth(s.handleUpdateOrder))
	s.mux.HandleFunc("PUT /api/library/topics", s.requireAuth(s.handleUpdateTopics))
	s.mux.HandleFunc("POST /api/library/projects", s.requireAuth(s.handleCreateProject))
	s.mux.HandleFunc("POST /api/library/experiences", s.requireAuth(s.handleCreateExperience))
	s.mux.HandleFunc("POST /api/library/personal-interviews", s.requireAuth(s.handleUpsertPersonalInterview))
	s.mux.HandleFunc("PUT /api/library/personal-interviews/{id}", s.requireAuth(s.handleUpsertPersonalInterview))
	s.mux.HandleFunc("DELETE /api/library/personal-interviews/{id}", s.requireAuth(s.handleDeletePersonalInterview))

	// Panoramic Docs & Assets + Personal Resumes
	s.mux.HandleFunc("GET /api/library/docs/{kind}/{id}", s.requireAuth(s.handleGetDoc))
	s.mux.HandleFunc("POST /api/library/docs/{kind}", s.requireAuth(s.handleCreateDoc))
	s.mux.HandleFunc("PUT /api/library/docs/{kind}/{id}", s.requireAuth(s.handleUpdateDoc))
	s.mux.HandleFunc("DELETE /api/library/docs/{kind}/{id}", s.requireAuth(s.handleDeleteDoc))
	s.mux.HandleFunc("POST /api/library/docs/{kind}/{id}/assets", s.requireAuth(s.handleUploadDocAsset))
	s.mux.HandleFunc("GET /api/library/doc-assets/{kind}/{filepath...}", s.requireAuth(s.handleServeDocAsset))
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

	s.mux.Handle("/", s.spaHandler())
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":                 true,
		"version":            AppVersion,
		"authRequired":       s.authRequired(),
		"obsidianConfigured": s.store.ObsidianDir != "",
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
		"obsidianConfigured": s.store.ObsidianDir != "",
		"preferences":        pref,
	})
}

func (s *Server) handleUpdatePreferences(w http.ResponseWriter, r *http.Request) {
	var patch struct {
		Language   *string `json:"language"`
		Appearance *string `json:"appearance"`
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
