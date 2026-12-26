package httpapi

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"io/fs"
	"net/http"
	"strings"
	"way2offer-web/assets"
	"way2offer-web/internal/storage"
)

func (s *Server) handleAgentWorkspace(w http.ResponseWriter, r *http.Request) {
	workspace, err := s.store.AgentWorkspace(r.Method == http.MethodPut)
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, 200, workspace)
}

func (s *Server) handlePacket(w http.ResponseWriter, r *http.Request) {
	var req storage.PacketRequest
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16<<20)).Decode(&req); err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	result, err := s.store.RunPacket(r.Context(), req)
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	s.notifyLibraryMutated()
	writeJSON(w, 200, result)
}

// Export the complete bundled skills, including prompts and profiles beside SKILL.md.
func (s *Server) handleDownloadSkills(w http.ResponseWriter, r *http.Request) {
	const base = "interview-agent/.agents/skills"
	selected := r.URL.Query().Get("skill")
	var output bytes.Buffer
	archive := zip.NewWriter(&output)
	count := 0
	err := fs.WalkDir(assets.InterviewAgent, base, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		rel := strings.TrimPrefix(path, base+"/")
		if selected != "" && strings.SplitN(rel, "/", 2)[0] != selected {
			return nil
		}
		data, err := assets.InterviewAgent.ReadFile(path)
		if err != nil {
			return err
		}
		file, err := archive.Create(rel)
		if err != nil {
			return err
		}
		if _, err := file.Write(data); err != nil {
			return err
		}
		count++
		return nil
	})
	if closeErr := archive.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "无法打包内置 Skills"})
		return
	}
	if count == 0 {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "application/zip")
	w.Header().Set("Content-Disposition", `attachment; filename="Way2Offer-Skills.zip"`)
	_, _ = output.WriteTo(w)
}
