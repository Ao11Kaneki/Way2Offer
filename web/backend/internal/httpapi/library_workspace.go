package httpapi

import (
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unicode/utf8"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

func (s *Server) handleDocOptions(w http.ResponseWriter, r *http.Request) {
	var req struct{ LinkQuestions bool }
	if !decodeBody(w, r, &req) {
		return
	}
	var err error
	if r.PathValue("kind") == "project" {
		_, err = s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error { reg.LinkQuestions = req.LinkQuestions; return nil })
	} else if r.PathValue("kind") == "experience" {
		_, err = s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error { reg.LinkQuestions = req.LinkQuestions; return nil })
	} else {
		err = errors.New("文档类型无效")
	}
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

// Browser file inputs cannot disclose a server path. Linking uses an explicit absolute server path.
func (s *Server) handleLinkDoc(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	var req struct{ EntityID, SourcePath, ID string }
	if !decodeBody(w, r, &req) {
		return
	}
	source := strings.TrimSpace(req.SourcePath)
	if !filepath.IsAbs(source) || (strings.ToLower(filepath.Ext(source)) != ".md" && strings.ToLower(filepath.Ext(source)) != ".markdown") {
		writeJSON(w, 400, map[string]string{"error": "请输入服务端 Markdown 文件的绝对路径"})
		return
	}
	source, err := filepath.EvalSymlinks(filepath.Clean(source))
	if err == nil {
		var info os.FileInfo
		info, err = os.Stat(source)
		if err == nil && (!info.Mode().IsRegular() || info.Size() > 16<<20) {
			err = errors.New("请选择 16 MiB 以内的 Markdown 文件")
		}
	}
	if err == nil {
		var raw []byte
		raw, err = os.ReadFile(source)
		if err == nil && !utf8.Valid(raw) {
			err = errors.New("Markdown 文件须使用 UTF-8 编码")
		}
	}
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	bank, err := s.store.LoadBank()
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	entityKey := "projects"
	if kind == "experience" {
		entityKey = "experiences"
	} else if kind != "project" {
		writeJSON(w, 400, map[string]string{"error": "文档类型无效"})
		return
	}
	found := false
	for _, e := range bank.Records(entityKey) {
		found = found || e.Str("id") == req.EntityID
	}
	if !found {
		writeJSON(w, 400, map[string]string{"error": "请先登记对应项目或经历"})
		return
	}
	id := strings.ToLower(quota.NewUUID())
	title := strings.TrimSuffix(filepath.Base(source), filepath.Ext(source))
	at := time.Now().Format(time.RFC3339)
	var oldStoredFile string
	if kind == "project" {
		_, err = s.store.MutateProjectDocs(func(reg *library.ProjectDocsRegistry) error {
			if req.ID != "" {
				for i := range reg.Documents {
					if reg.Documents[i].ID == req.ID && reg.Documents[i].ProjectID == req.EntityID {
						if reg.Documents[i].Mode == "copied" && reg.Documents[i].StoredFile != nil {
							oldStoredFile = *reg.Documents[i].StoredFile
						}
						reg.Documents[i].Title = title
						reg.Documents[i].SourcePath = &source
						reg.Documents[i].StoredFile = nil
						reg.Documents[i].Mode = "linked"
						return nil
					}
				}
				return errors.New("文档不存在")
			}
			for _, d := range reg.Documents {
				if d.ProjectID == req.EntityID && d.Mode == "linked" && d.SourcePath != nil && *d.SourcePath == source {
					return nil
				}
			}
			reg.Documents = append(reg.Documents, library.ProjectDoc{ID: id, ProjectID: req.EntityID, Title: title, Mode: "linked", SourcePath: &source, AddedAt: at})
			return nil
		})
	} else {
		_, err = s.store.MutateExperienceDocs(func(reg *library.ExperienceDocsRegistry) error {
			if req.ID != "" {
				for i := range reg.Documents {
					if reg.Documents[i].ID == req.ID && reg.Documents[i].ExperienceID == req.EntityID {
						if reg.Documents[i].Mode == "copied" && reg.Documents[i].StoredFile != nil {
							oldStoredFile = *reg.Documents[i].StoredFile
						}
						reg.Documents[i].Title = title
						reg.Documents[i].SourcePath = &source
						reg.Documents[i].StoredFile = nil
						reg.Documents[i].Mode = "linked"
						return nil
					}
				}
				return errors.New("文档不存在")
			}
			for _, d := range reg.Documents {
				if d.ExperienceID == req.EntityID && d.Mode == "linked" && d.SourcePath != nil && *d.SourcePath == source {
					return nil
				}
			}
			reg.Documents = append(reg.Documents, library.ExperienceDoc{ID: id, ExperienceID: req.EntityID, Title: title, Mode: "linked", SourcePath: &source, AddedAt: at})
			return nil
		})
	}
	if err == nil && oldStoredFile != "" {
		if oldPath, joinErr := storage.SafeJoin(s.store.DocStorageDir(kind), oldStoredFile); joinErr == nil {
			_ = os.Remove(oldPath)
		}
	}
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}
func (s *Server) handleRelocateEntity(w http.ResponseWriter, r *http.Request) {
	kind := r.PathValue("kind")
	key := "projects"
	field := "source_root"
	if kind == "experience" {
		key = "experiences"
		field = "workspace_root"
	} else if kind != "project" {
		writeJSON(w, 400, map[string]string{"error": "类型无效"})
		return
	}
	var req struct{ Path string }
	if !decodeBody(w, r, &req) {
		return
	}
	_, err := s.store.MutateBank(func(bank library.Record) error {
		for _, e := range bank.Records(key) {
			if e.Str("id") == r.PathValue("id") {
				e[field] = strings.TrimSpace(req.Path)
				return nil
			}
		}
		return errors.New("未找到对应项目或经历")
	})
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

// Initialize the same workspace layout as the macOS registration sheet.
func (s *Server) handleInitializeExperienceWorkspace(w http.ResponseWriter, r *http.Request) {
	var req struct{ Path string }
	if !decodeBody(w, r, &req) {
		return
	}
	path := strings.TrimSpace(req.Path)
	if !filepath.IsAbs(path) {
		writeJSON(w, 400, map[string]string{"error": "请输入服务端工作区目录的绝对路径"})
		return
	}
	dirs := []string{"01_简历与总结", "02_方案与设计", "03_代码与脚本", "04_数据与复盘", "05_图表与素材"}
	for _, dir := range dirs {
		if err := os.MkdirAll(filepath.Join(path, dir), 0755); err != nil {
			writeJSON(w, 400, map[string]string{"error": err.Error()})
			return
		}
	}
	guide, err := os.OpenFile(filepath.Join(path, "放入素材说明.md"), os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0644)
	if err == nil {
		_, err = guide.WriteString("# 实习/正职素材工作区指南\n\n本目录仅供外部 Agent 只读扫描，请放入已脱敏的素材。\n\n- 01_简历与总结：简历、答辩稿、周报或阶段总结\n- 02_方案与设计：脱敏的 RFC、PRD、架构和接口说明\n- 03_代码与脚本：允许保存的脱敏代码片段、脚本和 Demo\n- 04_数据与复盘：压测、指标对比、故障复盘和取舍笔记\n- 05_图表与素材：脱敏架构图、流程图和监控曲线\n")
		if closeErr := guide.Close(); err == nil {
			err = closeErr
		}
	} else if errors.Is(err, os.ErrExist) {
		err = nil
	}
	if err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, 200, map[string]string{"message": "已初始化 5 个标准素材目录与说明文件。"})
}

func (s *Server) handleRemoveLibraryEntity(w http.ResponseWriter, r *http.Request) {
	if err := s.store.RemoveLibraryEntity(r.PathValue("kind"), r.PathValue("id")); err != nil {
		writeJSON(w, 400, map[string]string{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}
