package httpapi

import (
	"encoding/json"
	"io/fs"
	"net/http"
	"path"
	"strings"

	"way2offer-web/internal/storage"
)

const AppVersion = "0.1.0-step1"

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
