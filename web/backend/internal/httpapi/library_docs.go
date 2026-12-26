package httpapi

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"mime"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

var allowedResumeExts = map[string]bool{
	"pdf": true, "md": true, "markdown": true, "txt": true,
	"png": true, "jpg": true, "jpeg": true, "webp": true,
}

var allowedDocImageExts = map[string]bool{
	"svg": true, "png": true, "jpg": true, "jpeg": true, "webp": true, "gif": true,
}

func sanitizeBaseFilename(name string) string {
	base := filepath.Base(strings.ReplaceAll(strings.TrimSpace(name), "\\", "/"))
	base = strings.Trim(base, ". ")
	if base == "" || base == "." || base == ".." {
		return "file"
	}
	return base
}

func (s *Server) resolveDocFilePath(kind, storedFile string, sourcePath *string, mode string) (string, error) {
	if mode == "linked" && sourcePath != nil && strings.TrimSpace(*sourcePath) != "" {
		return strings.TrimSpace(*sourcePath), nil
	}
	prefix := "项目文档/"
	if kind == "experience" {
		prefix = "实习正职文档/"
	}
	rel := strings.TrimPrefix(strings.TrimSpace(storedFile), prefix)
	return storage.SafeJoin(s.store.DocStorageDir(kind), rel)
}

func (s *Server) handleGetDoc(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	id := r.PathValue("id")
	if kind != "project" && kind != "experience" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid doc kind"})
		return
	}
	var (
		docObj     any
		storedFile string
		sourcePath *string
		mode       string
		found      bool
	)
	if kind == "project" {
		reg, err := s.store.LoadProjectDocs()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		for _, d := range reg.Documents {
			if d.ID == id {
				docObj = d
				mode = d.Mode
				sourcePath = d.SourcePath
				if d.StoredFile != nil {
					storedFile = *d.StoredFile
				}
				found = true
				break
			}
		}
	} else {
		reg, err := s.store.LoadExperienceDocs()
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		for _, d := range reg.Documents {
			if d.ID == id {
				docObj = d
				mode = d.Mode
				sourcePath = d.SourcePath
				if d.StoredFile != nil {
					storedFile = *d.StoredFile
				}
				found = true
				break
			}
		}
	}
	if !found {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "文档不存在"})
		return
	}
	filePath, err := s.resolveDocFilePath(kind, storedFile, sourcePath, mode)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"doc": docObj, "content": "", "missing": true, "assetBase": ""})
		return
	}
	raw, err := os.ReadFile(filePath)
	if err != nil {
		writeJSON(w, http.StatusOK, map[string]any{"doc": docObj, "content": "", "missing": true, "assetBase": ""})
		return
	}
	// Compute assetBase relative to DocStorageDir, or expose a per-doc asset proxy URL for linked docs
	assetBase := ""
	assetBaseURL := ""
	if mode == "linked" {
		assetBaseURL = "/api/library/docs/" + kind + "/" + id + "/asset"
	} else {
		if rel, err := filepath.Rel(s.store.DocStorageDir(kind), filepath.Dir(filePath)); err == nil && rel != "." && !strings.HasPrefix(rel, "..") {
			assetBase = filepath.ToSlash(rel)
		}
		assetBaseURL = "/api/library/doc-assets/" + kind
		if assetBase != "" {
			assetBaseURL += "/" + assetBase
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"doc":          docObj,
		"content":      string(raw),
		"missing":      false,
		"assetBase":    assetBase,
		"assetBaseUrl": assetBaseURL,
	})
}

func (s *Server) handleCreateDoc(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	if kind != "project" && kind != "experience" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid doc kind"})
		return
	}
	var entityID, title, content string
	if strings.HasPrefix(r.Header.Get("Content-Type"), "multipart/form-data") {
		if err := r.ParseMultipartForm(24 << 20); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "上传解析失败"})
			return
		}
		entityID = strings.TrimSpace(r.FormValue("entityId"))
		title = strings.TrimSpace(r.FormValue("title"))
		content = r.FormValue("content")
		if file, header, err := r.FormFile("file"); err == nil {
			defer file.Close()
			b, err := io.ReadAll(io.LimitReader(file, (16<<20)+1))
			if err != nil {
				writeJSON(w, http.StatusBadRequest, map[string]any{"error": "读取文件失败"})
				return
			}
			if len(b) > 16<<20 {
				writeJSON(w, http.StatusRequestEntityTooLarge, map[string]any{"error": "文档文件不能超过 16 MB"})
				return
			}
			content = string(b)
			if title == "" {
				title = strings.TrimSuffix(sanitizeBaseFilename(header.Filename), filepath.Ext(header.Filename))
			}
		}
	} else {
		var req struct {
			EntityID string `json:"entityId"`
			Title    string `json:"title"`
			Content  string `json:"content"`
		}
		if err := json.NewDecoder(io.LimitReader(r.Body, 16<<20)).Decode(&req); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请求格式无效"})
			return
		}
		entityID = strings.TrimSpace(req.EntityID)
		title = strings.TrimSpace(req.Title)
		content = req.Content
	}
	if entityID == "" || title == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请选择归属项目/经历并填写文档标题"})
		return
	}
	docID := strings.ToLower(quota.NewUUID())
	relFile := docID + ".md"
	target, err := storage.SafeJoin(s.store.DocStorageDir(kind), relFile)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if err := storage.WriteFileAtomic(target, []byte(content), 0o644); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	nowStr := time.Now().Format(time.RFC3339)
	if kind == "project" {
		_, err = s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error {
			reg.Documents = append(reg.Documents, library.ProjectDoc{
				ID:         docID,
				ProjectID:  entityID,
				Title:      title,
				Mode:       "copied",
				StoredFile: &relFile,
				AddedAt:    nowStr,
			})
			return nil
		})
	} else {
		_, err = s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error {
			reg.Documents = append(reg.Documents, library.ExperienceDoc{
				ID:           docID,
				ExperienceID: entityID,
				Title:        title,
				Mode:         "copied",
				StoredFile:   &relFile,
				AddedAt:      nowStr,
			})
			return nil
		})
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibraryWithExtra(w, map[string]any{"createdDocId": docID})
}

func (s *Server) handleUpdateDoc(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	id := r.PathValue("id")
	if kind != "project" && kind != "experience" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid doc kind"})
		return
	}
	var req struct {
		Title   *string `json:"title"`
		Content *string `json:"content"`
	}
	if err := json.NewDecoder(io.LimitReader(r.Body, 16<<20)).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请求格式无效"})
		return
	}
	var storedFile string
	var sourcePath *string
	var mode string
	var err error
	nowStr := time.Now().Format(time.RFC3339)
	if kind == "project" {
		_, err = s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error {
			for i := range reg.Documents {
				if reg.Documents[i].ID == id {
					if req.Title != nil && strings.TrimSpace(*req.Title) != "" {
						reg.Documents[i].Title = strings.TrimSpace(*req.Title)
					}
					reg.Documents[i].UpdatedAt = nowStr
					mode = reg.Documents[i].Mode
					sourcePath = reg.Documents[i].SourcePath
					if reg.Documents[i].StoredFile != nil {
						storedFile = *reg.Documents[i].StoredFile
					} else if mode != "linked" {
						rel := id + ".md"
						reg.Documents[i].StoredFile = &rel
						storedFile = rel
					}
					return nil
				}
			}
			return errMsg("文档不存在")
		})
	} else {
		_, err = s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error {
			for i := range reg.Documents {
				if reg.Documents[i].ID == id {
					if req.Title != nil && strings.TrimSpace(*req.Title) != "" {
						reg.Documents[i].Title = strings.TrimSpace(*req.Title)
					}
					reg.Documents[i].UpdatedAt = nowStr
					mode = reg.Documents[i].Mode
					sourcePath = reg.Documents[i].SourcePath
					if reg.Documents[i].StoredFile != nil {
						storedFile = *reg.Documents[i].StoredFile
					} else if mode != "linked" {
						rel := id + ".md"
						reg.Documents[i].StoredFile = &rel
						storedFile = rel
					}
					return nil
				}
			}
			return errMsg("文档不存在")
		})
	}
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if req.Content != nil {
		target, err := s.resolveDocFilePath(kind, storedFile, sourcePath, mode)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
		if err := storage.WriteFileAtomic(target, []byte(*req.Content), 0o644); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}
	s.respondLibrary(w)
}

func (s *Server) handleDeleteDoc(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	id := r.PathValue("id")
	if kind != "project" && kind != "experience" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid doc kind"})
		return
	}
	var removeStored string
	var err error
	if kind == "project" {
		_, err = s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error {
			for _, d := range reg.Documents {
				if d.ID == id && d.Mode == "copied" && d.StoredFile != nil {
					removeStored = *d.StoredFile
				}
			}
			reg.Documents = slices.DeleteFunc(reg.Documents, func(d library.ProjectDoc) bool { return d.ID == id })
			return nil
		})
	} else {
		_, err = s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error {
			for _, d := range reg.Documents {
				if d.ID == id && d.Mode == "copied" && d.StoredFile != nil {
					removeStored = *d.StoredFile
				}
			}
			reg.Documents = slices.DeleteFunc(reg.Documents, func(d library.ExperienceDoc) bool { return d.ID == id })
			return nil
		})
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if removeStored != "" {
		if p, err := s.resolveDocFilePath(kind, removeStored, nil, "copied"); err == nil {
			_ = os.Remove(p)
		}
	}
	s.respondLibrary(w)
}

func (s *Server) handleUploadDocAsset(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	id := r.PathValue("id")
	if kind != "project" && kind != "experience" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid doc kind"})
		return
	}
	if err := r.ParseMultipartForm(16 << 20); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "图片上传失败"})
		return
	}
	file, header, err := r.FormFile("file")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未收到文件"})
		return
	}
	defer file.Close()
	raw, err := io.ReadAll(io.LimitReader(file, (16<<20)+1))
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "读取图片失败"})
		return
	}
	if len(raw) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "图片内容为空"})
		return
	}
	if len(raw) > 16<<20 {
		writeJSON(w, http.StatusRequestEntityTooLarge, map[string]any{"error": "单张图片不能超过 16 MB"})
		return
	}
	ext := imageExtFromNameOrContent(header.Filename, header.Header.Get("Content-Type"), raw)
	if !allowedDocImageExts[ext] {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "仅支持 svg/png/jpg/webp/gif 图片"})
		return
	}
	origBase := sanitizeBaseFilename(header.Filename)
	stem := strings.TrimSuffix(origBase, filepath.Ext(origBase))
	if stem == "" {
		stem = "image"
	}
	safeName := fmt.Sprintf("%s-%s.%s", stem, strings.ToLower(quota.NewUUID()[:8]), ext)
	relPath := filepath.ToSlash(filepath.Join("_assets", sanitizeBaseFilename(id), safeName))
	target, err := storage.SafeJoin(s.store.DocStorageDir(kind), relPath)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if err := storage.WriteFileAtomic(target, raw, 0o644); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"relativePath": relPath,
		"url":          "/api/library/doc-assets/" + kind + "/" + relPath,
		"filename":     safeName,
	})
}

func serveSafeDocImageFile(w http.ResponseWriter, r *http.Request, target string) {
	ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(target), "."))
	if !allowedDocImageExts[ext] {
		http.Error(w, "unsupported asset type", http.StatusForbidden)
		return
	}
	w.Header().Set("X-Content-Type-Options", "nosniff")
	if ext == "svg" {
		w.Header().Set("Content-Type", "image/svg+xml")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
	} else if ct := mime.TypeByExtension("." + ext); ct != "" {
		w.Header().Set("Content-Type", ct)
	}
	http.ServeFile(w, r, target)
}

func (s *Server) handleServeDocAsset(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	rel := r.PathValue("filepath")
	if kind != "project" && kind != "experience" {
		http.NotFound(w, r)
		return
	}
	target, err := storage.SafeJoin(s.store.DocStorageDir(kind), rel)
	if err != nil {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	serveSafeDocImageFile(w, r, target)
}

func (s *Server) handleServeLinkedDocAsset(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	id := r.PathValue("id")
	rel := r.PathValue("filepath")
	if kind != "project" && kind != "experience" {
		http.NotFound(w, r)
		return
	}
	var (
		storedFile string
		sourcePath *string
		mode       string
		found      bool
	)
	if kind == "project" {
		if reg, err := s.store.LoadProjectDocs(); err == nil {
			for _, d := range reg.Documents {
				if d.ID == id {
					mode, sourcePath, found = d.Mode, d.SourcePath, true
					if d.StoredFile != nil {
						storedFile = *d.StoredFile
					}
					break
				}
			}
		}
	} else {
		if reg, err := s.store.LoadExperienceDocs(); err == nil {
			for _, d := range reg.Documents {
				if d.ID == id {
					mode, sourcePath, found = d.Mode, d.SourcePath, true
					if d.StoredFile != nil {
						storedFile = *d.StoredFile
					}
					break
				}
			}
		}
	}
	if !found {
		http.NotFound(w, r)
		return
	}
	docPath, err := s.resolveDocFilePath(kind, storedFile, sourcePath, mode)
	if err != nil {
		http.NotFound(w, r)
		return
	}
	target, err := storage.SafeJoin(filepath.Dir(docPath), rel)
	if err != nil {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	serveSafeDocImageFile(w, r, target)
}

func imageExtFromNameOrContent(filename, headerCT string, raw []byte) string {
	ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(filename), "."))
	if ext == "jpeg" {
		ext = "jpg"
	}
	if allowedDocImageExts[ext] {
		return ext
	}
	for _, ct := range []string{headerCT, http.DetectContentType(raw)} {
		ct = strings.ToLower(strings.TrimSpace(strings.Split(ct, ";")[0]))
		switch ct {
		case "image/png":
			return "png"
		case "image/jpeg":
			return "jpg"
		case "image/webp":
			return "webp"
		case "image/gif":
			return "gif"
		case "image/svg+xml":
			return "svg"
		}
	}
	return ""
}

func (s *Server) handleUploadQuestionAsset(w http.ResponseWriter, r *http.Request) {
	if err := r.ParseMultipartForm(16 << 20); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "图片上传失败"})
		return
	}
	file, header, err := r.FormFile("file")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "未收到图片文件"})
		return
	}
	defer file.Close()
	raw, err := io.ReadAll(io.LimitReader(file, (16<<20)+1))
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "读取图片失败"})
		return
	}
	if len(raw) == 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "图片内容为空"})
		return
	}
	if len(raw) > 16<<20 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "单张图片不能超过 16 MB"})
		return
	}
	ext := imageExtFromNameOrContent(header.Filename, header.Header.Get("Content-Type"), raw)
	if !allowedDocImageExts[ext] {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "仅支持 png/jpg/webp/gif/svg 图片"})
		return
	}
	sum := sha256.Sum256(raw)
	filename := hex.EncodeToString(sum[:8]) + "." + ext
	target, err := storage.SafeJoin(s.store.QuestionAssetsDir(), filename)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if _, statErr := os.Stat(target); os.IsNotExist(statErr) {
		if err := storage.WriteFileAtomic(target, raw, 0o644); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}
	relPath := "题目图片/" + filename
	writeJSON(w, http.StatusOK, map[string]any{
		"relativePath": relPath,
		"url":          "/api/library/question-assets/" + filename,
		"filename":     filename,
	})
}

func (s *Server) handleServeQuestionAsset(w http.ResponseWriter, r *http.Request) {
	rel := r.PathValue("filepath")
	target, err := storage.SafeJoin(s.store.QuestionAssetsDir(), rel)
	if err != nil {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(target), "."))
	if !allowedDocImageExts[ext] {
		http.Error(w, "unsupported asset type", http.StatusForbidden)
		return
	}
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Cache-Control", "public, max-age=86400")
	if ext == "svg" {
		w.Header().Set("Content-Type", "image/svg+xml")
		w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
	} else if ct := mime.TypeByExtension("." + ext); ct != "" {
		w.Header().Set("Content-Type", ct)
	}
	http.ServeFile(w, r, target)
}

func (s *Server) handleReorderDocs(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	if kind != "project" && kind != "experience" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid doc kind"})
		return
	}
	var req struct {
		IDs []string `json:"ids"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	var err error
	if kind == "project" {
		_, err = s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error {
			byID := make(map[string]library.ProjectDoc, len(reg.Documents))
			for _, d := range reg.Documents {
				byID[d.ID] = d
			}
			next := make([]library.ProjectDoc, 0, len(reg.Documents))
			seen := map[string]bool{}
			for _, id := range req.IDs {
				if item, ok := byID[id]; ok && !seen[id] {
					next = append(next, item)
					seen[id] = true
				}
			}
			for _, item := range reg.Documents {
				if !seen[item.ID] {
					next = append(next, item)
				}
			}
			reg.Documents = next
			return nil
		})
	} else {
		_, err = s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error {
			byID := make(map[string]library.ExperienceDoc, len(reg.Documents))
			for _, d := range reg.Documents {
				byID[d.ID] = d
			}
			next := make([]library.ExperienceDoc, 0, len(reg.Documents))
			seen := map[string]bool{}
			for _, id := range req.IDs {
				if item, ok := byID[id]; ok && !seen[id] {
					next = append(next, item)
					seen[id] = true
				}
			}
			for _, item := range reg.Documents {
				if !seen[item.ID] {
					next = append(next, item)
				}
			}
			reg.Documents = next
			return nil
		})
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

// --- Personal Resumes ---

func (s *Server) handleUploadResume(w http.ResponseWriter, r *http.Request) {
	if err := r.ParseMultipartForm(32 << 20); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "简历上传解析失败"})
		return
	}
	file, header, err := r.FormFile("file")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "请选择要上传的简历文件"})
		return
	}
	defer file.Close()
	ext := strings.ToLower(strings.TrimPrefix(filepath.Ext(header.Filename), "."))
	if !allowedResumeExts[ext] {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "仅支持 PDF / Markdown / TXT / 图片格式"})
		return
	}
	raw, err := io.ReadAll(io.LimitReader(file, (32<<20)+1))
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "读取文件失败"})
		return
	}
	if len(raw) > 32<<20 {
		writeJSON(w, http.StatusRequestEntityTooLarge, map[string]any{"error": "简历文件不能超过 32 MB"})
		return
	}
	id := strings.ToLower(quota.NewUUID())
	storedFile := id + "." + ext
	target, err := storage.SafeJoin(s.store.ResumesDir(), storedFile)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if err := storage.WriteFileAtomic(target, raw, 0o644); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	title := strings.TrimSpace(r.FormValue("title"))
	if title == "" {
		base := sanitizeBaseFilename(header.Filename)
		title = strings.TrimSuffix(base, filepath.Ext(base))
	}
	rec := library.Resume{
		ID:            id,
		Title:         title,
		StoredFile:    storedFile,
		FileExtension: ext,
		AddedAt:       time.Now().Format(time.RFC3339),
	}
	_, err = s.store.MutateResumes(func(reg *library.ResumesRegistry) error {
		reg.Resumes = append([]library.Resume{rec}, reg.Resumes...)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibraryWithExtra(w, map[string]any{"createdResumeId": id})
}

func (s *Server) handleRenameResume(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Title string `json:"title"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	title := strings.TrimSpace(req.Title)
	if title == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "标题不能为空"})
		return
	}
	_, err := s.store.MutateResumes(func(reg *library.ResumesRegistry) error {
		for i := range reg.Resumes {
			if reg.Resumes[i].ID == id {
				reg.Resumes[i].Title = title
				return nil
			}
		}
		return errMsg("简历不存在")
	})
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleReorderResumes(w http.ResponseWriter, r *http.Request) {
	var req struct {
		IDs []string `json:"ids"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateResumes(func(reg *library.ResumesRegistry) error {
		byID := make(map[string]library.Resume, len(reg.Resumes))
		for _, r := range reg.Resumes {
			byID[r.ID] = r
		}
		next := make([]library.Resume, 0, len(reg.Resumes))
		seen := map[string]bool{}
		for _, id := range req.IDs {
			if item, ok := byID[id]; ok && !seen[id] {
				next = append(next, item)
				seen[id] = true
			}
		}
		for _, item := range reg.Resumes {
			if !seen[item.ID] {
				next = append(next, item)
			}
		}
		reg.Resumes = next
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleDeleteResume(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var stored string
	_, err := s.store.MutateResumes(func(reg *library.ResumesRegistry) error {
		for _, item := range reg.Resumes {
			if item.ID == id {
				stored = item.StoredFile
				break
			}
		}
		reg.Resumes = slices.DeleteFunc(reg.Resumes, func(item library.Resume) bool { return item.ID == id })
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if stored != "" {
		if p, err := storage.SafeJoin(s.store.ResumesDir(), stored); err == nil {
			_ = os.Remove(p)
		}
	}
	s.respondLibrary(w)
}

func (s *Server) handleServeResumeFile(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	reg, err := s.store.LoadResumes()
	if err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	var found *library.Resume
	for i := range reg.Resumes {
		if reg.Resumes[i].ID == id {
			found = &reg.Resumes[i]
			break
		}
	}
	if found == nil {
		http.NotFound(w, r)
		return
	}
	target, err := storage.SafeJoin(s.store.ResumesDir(), found.StoredFile)
	if err != nil {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Content-Disposition", "inline")
	switch strings.ToLower(found.FileExtension) {
	case "pdf":
		w.Header().Set("Content-Type", "application/pdf")
	case "md", "markdown", "txt":
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	default:
		if ct := mime.TypeByExtension("." + found.FileExtension); ct != "" {
			w.Header().Set("Content-Type", ct)
		}
	}
	http.ServeFile(w, r, target)
}
