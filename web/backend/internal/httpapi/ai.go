package httpapi

import (
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"

	"way2offer-web/internal/ai"
	"way2offer-web/internal/domain/quota"
)

type aiProfileView struct {
	ai.Profile
	HasAPIKey bool   `json:"hasApiKey"`
	MaskedKey string `json:"maskedKey,omitempty"`
}

func (s *Server) respondAIProfiles(w http.ResponseWriter) {
	doc, err := s.store.LoadAIProfiles()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	masked, err := s.secrets.AllMasked()
	if err != nil {
		masked = map[string]string{}
	}
	views := make([]aiProfileView, len(doc.Profiles))
	for i, p := range doc.Profiles {
		mk := masked[p.ID]
		views[i] = aiProfileView{
			Profile:   p,
			HasAPIKey: mk != "",
			MaskedKey: mk,
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"presets":  ai.DefaultPresets(),
		"profiles": views,
		"activeID": doc.ActiveID,
	})
}

func (s *Server) activeAIProfileAndKey() (ai.Profile, string, error) {
	return s.aiProfileAndKey("")
}

func (s *Server) aiProfileAndKey(id string) (ai.Profile, string, error) {
	doc, err := s.store.LoadAIProfiles()
	if err != nil {
		return ai.Profile{}, "", err
	}
	var chosen *ai.Profile
	for i := range doc.Profiles {
		if doc.Profiles[i].ID == id || (id == "" && doc.Profiles[i].ID == doc.ActiveID) {
			chosen = &doc.Profiles[i]
			break
		}
	}
	if chosen == nil && id != "" {
		return ai.Profile{}, "", errMsg("本场使用的模型配置已移除，请检查设置")
	}
	if chosen == nil && len(doc.Profiles) > 0 {
		chosen = &doc.Profiles[0]
	}
	if chosen == nil {
		return ai.Profile{}, "", errMsg("尚未配置 AI 模型服务商，请先在「设置 → AI 模型配置」中添加")
	}
	key, err := s.secrets.Get(chosen.ID)
	if err != nil {
		return ai.Profile{}, "", err
	}
	return *chosen, key, nil
}

func (s *Server) handleGetAIProfiles(w http.ResponseWriter, _ *http.Request) {
	s.respondAIProfiles(w)
}

func (s *Server) handleCreateAIProfile(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name        string         `json:"name"`
		Endpoint    string         `json:"endpoint"`
		Model       string         `json:"model"`
		APIProtocol ai.APIProtocol `json:"apiProtocol"`
		UseFullURL  bool           `json:"useFullURL"`
		APIKey      string         `json:"apiKey"`
		Activate    bool           `json:"activate"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Name) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "配置名称不能为空"})
		return
	}
	if strings.TrimSpace(req.Endpoint) != "" {
		if _, err := ai.ValidateEndpoint(req.Endpoint, req.UseFullURL); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
	}
	proto := req.APIProtocol
	if proto != ai.ProtocolResponses && proto != ai.ProtocolChatCompletions && proto != ai.ProtocolAnthropicMessages {
		proto = ai.ProtocolChatCompletions
	}
	id := "ai-" + strings.ToLower(quota.NewUUID()[:8])
	prof := ai.Profile{
		ID:           id,
		Name:         strings.TrimSpace(req.Name),
		Endpoint:     strings.TrimSpace(req.Endpoint),
		Model:        strings.TrimSpace(req.Model),
		APIProtocol:  proto,
		UseFullURL:   req.UseFullURL,
		CachedModels: []string{},
	}
	if _, err := s.store.MutateAIProfiles(func(doc *ai.ProfilesDocument) error {
		doc.Profiles = append(doc.Profiles, prof)
		if req.Activate || doc.ActiveID == "" {
			doc.ActiveID = id
		}
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if strings.TrimSpace(req.APIKey) != "" {
		if err := s.secrets.Set(id, req.APIKey); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}
	s.respondAIProfiles(w)
}

func (s *Server) handleUpdateAIProfile(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var req struct {
		Name        *string         `json:"name"`
		Endpoint    *string         `json:"endpoint"`
		Model       *string         `json:"model"`
		APIProtocol *ai.APIProtocol `json:"apiProtocol"`
		UseFullURL  *bool           `json:"useFullURL"`
		APIKey      *string         `json:"apiKey"`
		ClearAPIKey bool            `json:"clearApiKey"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	if _, err := s.store.MutateAIProfiles(func(doc *ai.ProfilesDocument) error {
		for i := range doc.Profiles {
			if doc.Profiles[i].ID == id {
				p := doc.Profiles[i]
				if req.Name != nil && strings.TrimSpace(*req.Name) != "" {
					p.Name = strings.TrimSpace(*req.Name)
				}
				if req.Endpoint != nil {
					p.Endpoint = strings.TrimSpace(*req.Endpoint)
				}
				if req.Model != nil {
					p.Model = strings.TrimSpace(*req.Model)
				}
				if req.APIProtocol != nil {
					p.APIProtocol = *req.APIProtocol
				}
				if req.UseFullURL != nil {
					p.UseFullURL = *req.UseFullURL
				}
				if p.Endpoint != "" {
					if _, err := ai.ValidateEndpoint(p.Endpoint, p.UseFullURL); err != nil {
						return err
					}
				}
				doc.Profiles[i] = p
				return nil
			}
		}
		return errMsg("AI 配置不存在")
	}); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	if req.ClearAPIKey {
		_ = s.secrets.Delete(id)
	} else if req.APIKey != nil && strings.TrimSpace(*req.APIKey) != "" {
		if err := s.secrets.Set(id, *req.APIKey); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}
	s.respondAIProfiles(w)
}

func (s *Server) handleActivateAIProfile(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if _, err := s.store.MutateAIProfiles(func(doc *ai.ProfilesDocument) error {
		for _, p := range doc.Profiles {
			if p.ID == id {
				doc.ActiveID = id
				return nil
			}
		}
		return errMsg("AI 配置不存在")
	}); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	s.respondAIProfiles(w)
}

func (s *Server) handleDeleteAIProfile(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if _, err := s.store.MutateAIProfiles(func(doc *ai.ProfilesDocument) error {
		doc.Profiles = slices.DeleteFunc(doc.Profiles, func(p ai.Profile) bool { return p.ID == id })
		if doc.ActiveID == id {
			if len(doc.Profiles) > 0 {
				doc.ActiveID = doc.Profiles[0].ID
			} else {
				doc.ActiveID = ""
			}
		}
		return nil
	}); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	_ = s.secrets.Delete(id)
	s.respondAIProfiles(w)
}

func (s *Server) handleFetchAIModels(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	doc, err := s.store.LoadAIProfiles()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	var prof *ai.Profile
	for i := range doc.Profiles {
		if doc.Profiles[i].ID == id {
			prof = &doc.Profiles[i]
			break
		}
	}
	if prof == nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "AI 配置不存在"})
		return
	}
	key, _ := s.secrets.Get(id)
	models, err := ai.FetchModels(r.Context(), *prof, key)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
		return
	}
	_, _ = s.store.MutateAIProfiles(func(d *ai.ProfilesDocument) error {
		for i := range d.Profiles {
			if d.Profiles[i].ID == id {
				d.Profiles[i].CachedModels = models
			}
		}
		return nil
	})
	writeJSON(w, http.StatusOK, map[string]any{"models": models})
}

func (s *Server) handleTestAIProfile(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	doc, err := s.store.LoadAIProfiles()
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	var prof *ai.Profile
	for i := range doc.Profiles {
		if doc.Profiles[i].ID == id {
			prof = &doc.Profiles[i]
			break
		}
	}
	if prof == nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "AI 配置不存在"})
		return
	}
	testProf := *prof
	var req struct {
		ModelOverride string `json:"modelOverride"`
	}
	if r.Body != nil {
		_ = json.NewDecoder(r.Body).Decode(&req)
		if m := strings.TrimSpace(req.ModelOverride); m != "" {
			testProf.Model = m
		}
	}
	key, _ := s.secrets.Get(id)
	reply, ms, err := ai.TestConnection(r.Context(), testProf, key)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error(), "latencyMs": ms})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "reply": strings.TrimSpace(reply), "latencyMs": ms})
}

// handleGenerateACMCode generates standalone ACM stdin/stdout code from a core algorithm solution.
func (s *Server) handleGenerateACMCode(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Title       string `json:"title"`
		MethodName  string `json:"methodName"`
		CoreCode    string `json:"coreCode"`
		Description string `json:"description"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	prof, key, err := s.activeAIProfileAndKey()
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	sys := "你是资深算法竞赛与笔试教练。请将给定的力扣核心代码改写为完整可编译运行的 ACM 标准输入输出模式代码（保留同一编程语言），只输出代码本体（不要附加多余解释）。"
	payload := fmt.Sprintf("题目：%s\n方法：%s\n题目描述摘要：%s\n\n核心代码：\n%s",
		req.Title, req.MethodName, req.Description, req.CoreCode)
	out, err := ai.Request(r.Context(), prof, key, sys, payload, 1)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
		return
	}
	cleaned := strings.TrimSpace(out)
	if strings.HasPrefix(cleaned, "```") {
		if nl := strings.Index(cleaned, "\n"); nl >= 0 {
			cleaned = cleaned[nl+1:]
		}
		cleaned = strings.TrimSuffix(strings.TrimSpace(cleaned), "```")
	}
	writeJSON(w, http.StatusOK, map[string]any{"acmCode": strings.TrimSpace(cleaned)})
}
