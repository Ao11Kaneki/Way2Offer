package httpapi

import (
	"net/http"
	"strconv"
	"strings"

	"way2offer-web/internal/domain/library"
)

func (s *Server) handleApplyCodeTop(w http.ResponseWriter, r *http.Request) {
	var req struct {
		TopN int `json:"topN"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	cat := s.store.LoadCodeTopCatalog()
	_, err := s.store.MutateBank(func(bank library.Record) error {
		library.ApplyCodeTopTopN(bank, req.TopN, cat)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleRefreshCodeTop(w http.ResponseWriter, r *http.Request) {
	var req struct {
		CompanyID   int    `json:"companyId"`
		CompanyName string `json:"companyName"`
	}
	_ = decodeBody(w, r, &req)
	maxPages := 25
	if req.CompanyID > 0 {
		maxPages = 15
	}
	cat, err := library.FetchCodeTopLive(r.Context(), req.CompanyID, req.CompanyName, maxPages)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": "刷新 CodeTop 失败：" + err.Error()})
		return
	}
	if err := s.store.SaveCodeTopCatalog(cat); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if req.CompanyID > 0 {
		writeJSON(w, http.StatusOK, map[string]any{"catalog": cat})
		return
	}
	_, _ = s.store.MutateBank(func(bank library.Record) error {
		if topN, ok := bank.Int("codetop_top_n"); ok && topN > 0 {
			library.ApplyCodeTopTopN(bank, topN, cat)
		}
		return nil
	})
	s.respondLibrary(w)
}

func (s *Server) handleGetCodeTopCompany(w http.ResponseWriter, r *http.Request) {
	companyID, err := strconv.Atoi(r.PathValue("companyId"))
	if err != nil || companyID <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid companyId"})
		return
	}
	forceRefresh := r.URL.Query().Get("refresh") == "1"
	if !forceRefresh {
		if cached, ok := s.store.LoadCodeTopCompanyCatalog(companyID); ok {
			writeJSON(w, http.StatusOK, map[string]any{"catalog": cached})
			return
		}
	}
	companyName := ""
	for _, c := range library.DefaultCodeTopCompanies() {
		if c.ID == companyID {
			companyName = c.Name
			break
		}
	}
	cat, err := library.FetchCodeTopLive(r.Context(), companyID, companyName, 12)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": "加载企业排名失败：" + err.Error()})
		return
	}
	_ = s.store.SaveCodeTopCatalog(cat)
	writeJSON(w, http.StatusOK, map[string]any{"catalog": cat})
}

func (s *Server) handleToggleHot100(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Enabled bool `json:"enabled"`
	}
	if !decodeBody(w, r, &req) {
		return
	}
	cat := s.store.LoadHot100Catalog()
	_, err := s.store.MutateBank(func(bank library.Record) error {
		library.ToggleHot100(bank, req.Enabled, cat)
		return nil
	})
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.respondLibrary(w)
}

func (s *Server) handleRefreshHot100(w http.ResponseWriter, r *http.Request) {
	cat, err := library.FetchHot100Live(r.Context())
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": "刷新 Hot 100 失败：" + err.Error()})
		return
	}
	if err := s.store.SaveHot100Catalog(cat); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	_, _ = s.store.MutateBank(func(bank library.Record) error {
		if bank.Bool("hot100_enabled") {
			library.ToggleHot100(bank, true, cat)
		}
		return nil
	})
	s.respondLibrary(w)
}

func (s *Server) handleGetLeetCodeDescription(w http.ResponseWriter, r *http.Request) {
	slug := strings.TrimSpace(r.PathValue("slug"))
	if slug == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "slug 不能为空"})
		return
	}
	force := r.URL.Query().Get("refresh") == "1"
	if !force {
		cached := s.store.LoadLeetCodeDescriptions()
		if html, ok := cached[slug]; ok && strings.TrimSpace(html) != "" {
			writeJSON(w, http.StatusOK, map[string]any{"slug": slug, "html": html, "cached": true})
			return
		}
	}
	html, err := library.FetchLeetCodeDescription(r.Context(), slug)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, map[string]any{"error": err.Error()})
		return
	}
	_ = s.store.SaveLeetCodeDescription(slug, html)
	writeJSON(w, http.StatusOK, map[string]any{"slug": slug, "html": html, "cached": false})
}
