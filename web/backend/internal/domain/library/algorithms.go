package library

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"way2offer-web/assets"
)

func DefaultCodeTopCompanies() []CodeTopCompany {
	return []CodeTopCompany{
		{ID: 1, Name: "字节跳动"}, {ID: 2, Name: "微软"}, {ID: 3, Name: "美团"},
		{ID: 4, Name: "阿里巴巴"}, {ID: 5, Name: "快手"}, {ID: 6, Name: "腾讯"},
		{ID: 7, Name: "猿辅导"}, {ID: 8, Name: "百度"}, {ID: 9, Name: "滴滴"},
		{ID: 10, Name: "京东"}, {ID: 11, Name: "华为"}, {ID: 13, Name: "拼多多"},
		{ID: 16, Name: "网易"}, {ID: 17, Name: "小米"}, {ID: 18, Name: "商汤"},
		{ID: 19, Name: "旷视"}, {ID: 20, Name: "亚马逊"}, {ID: 21, Name: "虾皮"},
		{ID: 22, Name: "图森"}, {ID: 23, Name: "携程"}, {ID: 24, Name: "bilibili"},
		{ID: 25, Name: "小红书"},
	}
}

func BundledCodeTop() CodeTopCatalog {
	var cat CodeTopCatalog
	if data, err := assets.InterviewAgent.ReadFile("interview-agent/codetop.json"); err == nil {
		_ = json.Unmarshal(data, &cat)
	}
	if cat.TotalCount < len(cat.Questions) {
		cat.TotalCount = len(cat.Questions)
	}
	return cat
}

func BundledHot100() Hot100Catalog {
	var cat Hot100Catalog
	if data, err := assets.InterviewAgent.ReadFile("interview-agent/hot100.json"); err == nil {
		_ = json.Unmarshal(data, &cat)
	}
	return cat
}

func matchExistingAlgoIndex(questions []Record, lcID, slug, title string) int {
	lcID = strings.TrimSpace(lcID)
	slug = strings.ToLower(strings.TrimSpace(slug))
	norm := NormalizeTitle(title)
	for i, q := range questions {
		if q.Str("section") != "算法" || IsDeprecated(q) {
			continue
		}
		if lcID != "" && strings.TrimSpace(q.Str("leetcode_id")) == lcID {
			return i
		}
		if slug != "" && strings.ToLower(strings.TrimSpace(q.Str("slug"))) == slug {
			return i
		}
		if norm != "" && NormalizeTitle(q.Str("title")) == norm {
			return i
		}
	}
	return -1
}

func algoProtectedSet(bank Record) map[string]bool {
	protected := map[string]bool{}
	for _, key := range []string{"memorization_bank_ids", "pinned_question_ids", "starred_question_ids"} {
		for _, id := range bank.Strings(key) {
			protected[id] = true
		}
	}
	return protected
}

func algoProtected(q Record, protectedSet map[string]bool) bool {
	if protectedSet[q.Str("id")] || q.Bool("user_edited") {
		return true
	}
	return len(q.Records("solutions")) > 0
}

func pruneRemovedAlgoRefs(bank Record, remaining map[string]bool) {
	for _, key := range []string{"pinned_question_ids", "starred_question_ids"} {
		ids := bank.Strings(key)
		if len(ids) == 0 {
			continue
		}
		var kept []any
		for _, id := range ids {
			if remaining[id] {
				kept = append(kept, id)
			}
		}
		bank[key] = kept
	}
	if qo, ok := bank["question_order"].(map[string]any); ok {
		for gid, raw := range qo {
			arr, ok := raw.([]any)
			if !ok {
				continue
			}
			var kept []any
			for _, item := range arr {
				if s, ok := item.(string); ok && remaining[s] {
					kept = append(kept, s)
				}
			}
			if len(kept) == 0 {
				delete(qo, gid)
			} else {
				qo[gid] = kept
			}
		}
	}
}

// ApplyCodeTopTopN seeds/updates CodeTop Top-N algorithm questions into bank while protecting user solutions & bookmarks.
func ApplyCodeTopTopN(bank Record, topN int, catalog CodeTopCatalog) int {
	if topN < 0 {
		topN = 0
	}
	if topN > len(catalog.Questions) {
		topN = len(catalog.Questions)
	}
	questions := bank.Records("questions")
	protectedSet := algoProtectedSet(bank)

	target := catalog.Questions[:topN]
	keptIDs := map[string]bool{}
	for _, entry := range target {
		idx := matchExistingAlgoIndex(questions, entry.LeetCodeID, entry.Slug, entry.Title)
		if idx >= 0 {
			q := questions[idx]
			q["codetop_rank"] = float64(entry.CodeTopRank)
			if q.Str("leetcode_id") == "" && entry.LeetCodeID != "" {
				q["leetcode_id"] = entry.LeetCodeID
			}
			if q.Str("slug") == "" && entry.Slug != "" {
				q["slug"] = entry.Slug
			}
			if q.Str("external_url") == "" && entry.ExternalURL != "" {
				q["external_url"] = entry.ExternalURL
			}
			if q.Str("difficulty") == "" && entry.Difficulty != "" {
				q["difficulty"] = entry.Difficulty
			}
			if q.Str("topic") == "" && entry.Topic != "" {
				q["topic"] = entry.Topic
			}
			questions[idx] = q
			keptIDs[q.Str("id")] = true
			continue
		}
		id := fmt.Sprintf("CT-%03d", entry.CodeTopRank)
		for _, q := range questions {
			if q.Str("id") == id {
				id = NextQuestionID("CT", questions)
				break
			}
		}
		rec := Record{
			"id":            id,
			"section":       "算法",
			"project_id":    nil,
			"title":         entry.Title,
			"topic":         entry.Topic,
			"algorithm_set": "CodeTop",
			"codetop_rank":  float64(entry.CodeTopRank),
			"leetcode_id":   entry.LeetCodeID,
			"difficulty":    entry.Difficulty,
			"solutions":     []any{},
		}
		if entry.Slug != "" {
			rec["slug"] = entry.Slug
		}
		if entry.ExternalURL != "" {
			rec["external_url"] = entry.ExternalURL
		}
		questions = append(questions, rec)
		keptIDs[id] = true
	}

	filtered := make([]Record, 0, len(questions))
	for _, q := range questions {
		if q.Str("section") == "算法" && q.Str("algorithm_set") == "CodeTop" && !keptIDs[q.Str("id")] {
			if _, hasHot := q.Int("hot100_rank"); hasHot {
				delete(q, "codetop_rank")
				filtered = append(filtered, q)
				continue
			}
			if algoProtected(q, protectedSet) {
				filtered = append(filtered, q)
				continue
			}
			continue
		}
		filtered = append(filtered, q)
	}

	rawList := make([]any, len(filtered))
	remaining := make(map[string]bool, len(filtered))
	for i, q := range filtered {
		rawList[i] = map[string]any(q)
		remaining[q.Str("id")] = true
	}
	bank["questions"] = rawList
	pruneRemovedAlgoRefs(bank, remaining)
	bank["codetop_top_n"] = float64(topN)
	bank["codetop_seeded_version"] = float64(max(1, catalog.Version))
	return len(target)
}

// ToggleHot100 enables/disables LeetCode Hot 100 in bank while preserving solved/bookmarked questions.
func ToggleHot100(bank Record, enabled bool, catalog Hot100Catalog) int {
	questions := bank.Records("questions")
	protectedSet := algoProtectedSet(bank)

	if enabled {
		for _, entry := range catalog.Questions {
			idx := matchExistingAlgoIndex(questions, entry.LeetCodeID, entry.Slug, entry.Title)
			if idx >= 0 {
				q := questions[idx]
				q["hot100_rank"] = float64(entry.Hot100Rank)
				q["hot100_group"] = entry.Hot100Group
				if q.Str("leetcode_id") == "" && entry.LeetCodeID != "" {
					q["leetcode_id"] = entry.LeetCodeID
				}
				if q.Str("slug") == "" && entry.Slug != "" {
					q["slug"] = entry.Slug
				}
				if q.Str("difficulty") == "" && entry.Difficulty != "" {
					q["difficulty"] = entry.Difficulty
				}
				questions[idx] = q
				continue
			}
			id := fmt.Sprintf("HOT-%03d", entry.Hot100Rank)
			for _, q := range questions {
				if q.Str("id") == id {
					id = NextQuestionID("HOT", questions)
					break
				}
			}
			rec := Record{
				"id":            id,
				"section":       "算法",
				"project_id":    nil,
				"title":         entry.Title,
				"topic":         entry.Hot100Group,
				"algorithm_set": "LeetCode Hot 100",
				"hot100_rank":   float64(entry.Hot100Rank),
				"hot100_group":  entry.Hot100Group,
				"leetcode_id":   entry.LeetCodeID,
				"difficulty":    entry.Difficulty,
				"slug":          entry.Slug,
				"solutions":     []any{},
			}
			questions = append(questions, rec)
		}
	} else {
		filtered := make([]Record, 0, len(questions))
		for _, q := range questions {
			if q.Str("section") == "算法" {
				_, hasHot := q.Int("hot100_rank")
				_, hasCT := q.Int("codetop_rank")
				if hasHot {
					if hasCT || algoProtected(q, protectedSet) {
						delete(q, "hot100_rank")
						delete(q, "hot100_group")
						filtered = append(filtered, q)
						continue
					}
					continue
				}
			}
			filtered = append(filtered, q)
		}
		questions = filtered
	}

	rawList := make([]any, len(questions))
	remaining := make(map[string]bool, len(questions))
	for i, q := range questions {
		rawList[i] = map[string]any(q)
		remaining[q.Str("id")] = true
	}
	bank["questions"] = rawList
	if !enabled {
		pruneRemovedAlgoRefs(bank, remaining)
	}
	bank["hot100_enabled"] = enabled
	return len(catalog.Questions)
}

func mapDifficulty(raw any) string {
	switch v := raw.(type) {
	case float64:
		switch int(v) {
		case 1:
			return "简单"
		case 2:
			return "中等"
		case 3:
			return "困难"
		}
	case string:
		switch strings.ToUpper(strings.TrimSpace(v)) {
		case "EASY", "1", "简单":
			return "简单"
		case "MEDIUM", "2", "中等":
			return "中等"
		case "HARD", "3", "困难":
			return "困难"
		}
	}
	return "中等"
}

// FetchCodeTopLive queries codetop.cc public JSON API (up to maxPages pages of 20 items).
func FetchCodeTopLive(ctx context.Context, companyID int, companyName string, maxPages int) (CodeTopCatalog, error) {
	if maxPages <= 0 || maxPages > 40 {
		maxPages = 25
	}
	client := &http.Client{Timeout: 15 * time.Second}
	var all []CodeTopEntry
	totalCount := 0
	for page := 1; page <= maxPages; page++ {
		url := fmt.Sprintf("https://codetop.cc/api/questions/?page=%d&ordering=-frequency", page)
		if companyID > 0 {
			url += fmt.Sprintf("&company=%d", companyID)
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		if err != nil {
			return CodeTopCatalog{}, err
		}
		req.Header.Set("User-Agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)")
		req.Header.Set("Referer", "https://codetop.cc/home")
		resp, err := client.Do(req)
		if err != nil {
			if len(all) > 0 {
				break
			}
			return CodeTopCatalog{}, err
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
		resp.Body.Close()
		if readErr != nil || resp.StatusCode != http.StatusOK {
			if len(all) > 0 {
				break
			}
			return CodeTopCatalog{}, fmt.Errorf("codetop status %d", resp.StatusCode)
		}
		var payload struct {
			Count int `json:"count"`
			List  []struct {
				Value   int `json:"value"`
				Leetcode struct {
					FrontendID string `json:"frontend_question_id"`
					Title      string `json:"title"`
					SlugTitle  string `json:"slug_title"`
					Level      any    `json:"level"`
				} `json:"leetcode"`
			} `json:"list"`
		}
		if err := json.Unmarshal(body, &payload); err != nil {
			return CodeTopCatalog{}, err
		}
		if payload.Count > totalCount {
			totalCount = payload.Count
		}
		if len(payload.List) == 0 {
			break
		}
		for _, item := range payload.List {
			if strings.TrimSpace(item.Leetcode.Title) == "" {
				continue
			}
			all = append(all, CodeTopEntry{
				CodeTopRank: len(all) + 1,
				LeetCodeID:  strings.TrimSpace(item.Leetcode.FrontendID),
				Title:       strings.TrimSpace(item.Leetcode.Title),
				Difficulty:  mapDifficulty(item.Leetcode.Level),
				Topic:       "算法基础",
				Slug:        strings.TrimSpace(item.Leetcode.SlugTitle),
				Frequency:   item.Value,
			})
		}
		if len(payload.List) < 20 || (totalCount > 0 && len(all) >= totalCount) {
			break
		}
	}
	if len(all) == 0 {
		return CodeTopCatalog{}, fmt.Errorf("未从 CodeTop 获取到题目")
	}
	return CodeTopCatalog{
		Version:     1,
		Source:      "CodeTop 官网 (codetop.cc)",
		UpdatedAt:   time.Now().Format("2006-01-02"),
		CompanyID:   companyID,
		CompanyName: companyName,
		TotalCount:  max(totalCount, len(all)),
		Questions:   all,
	}, nil
}

// FetchHot100Live queries leetcode.cn studyPlanV2Detail GraphQL endpoint.
func FetchHot100Live(ctx context.Context) (Hot100Catalog, error) {
	reqBody := map[string]any{
		"operationName": "studyPlanDetail",
		"variables":     map[string]any{"slug": "top-100-liked"},
		"query":         `query studyPlanDetail($slug: String!) { studyPlanV2Detail(planSlug: $slug) { name planSubGroups { slug name questions { questionFrontendId titleSlug translatedTitle difficulty } } } }`,
	}
	raw, _ := json.Marshal(reqBody)
	client := &http.Client{Timeout: 15 * time.Second}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://leetcode.cn/graphql/", bytes.NewReader(raw))
	if err != nil {
		return Hot100Catalog{}, err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", "https://leetcode.cn")
	req.Header.Set("Referer", "https://leetcode.cn/studyplan/top-100-liked/")
	resp, err := client.Do(req)
	if err != nil {
		return Hot100Catalog{}, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return Hot100Catalog{}, fmt.Errorf("leetcode.cn status %d", resp.StatusCode)
	}
	var payload struct {
		Data struct {
			StudyPlanV2Detail struct {
				PlanSubGroups []struct {
					Name      string `json:"name"`
					Questions []struct {
						FrontendID      string `json:"questionFrontendId"`
						TitleSlug       string `json:"titleSlug"`
						TranslatedTitle string `json:"translatedTitle"`
						Difficulty      string `json:"difficulty"`
					} `json:"questions"`
				} `json:"planSubGroups"`
			} `json:"studyPlanV2Detail"`
		} `json:"data"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(&payload); err != nil {
		return Hot100Catalog{}, err
	}
	var out []Hot100Entry
	for _, grp := range payload.Data.StudyPlanV2Detail.PlanSubGroups {
		for _, q := range grp.Questions {
			out = append(out, Hot100Entry{
				Hot100Rank:  len(out) + 1,
				Hot100Group: grp.Name,
				LeetCodeID:  q.FrontendID,
				Title:       q.TranslatedTitle,
				Difficulty:  mapDifficulty(q.Difficulty),
				Slug:        q.TitleSlug,
			})
		}
	}
	if len(out) == 0 {
		return Hot100Catalog{}, fmt.Errorf("未从力扣获取到 Hot 100 题目")
	}
	return Hot100Catalog{
		Version:   1,
		Source:    "LeetCode 热题 100 (leetcode.cn/studyplan/top-100-liked)",
		UpdatedAt: time.Now().Format("2006-01-02"),
		Questions: out,
	}, nil
}

// FetchLeetCodeDescription fetches problem HTML from leetcode.cn (translatedContent) with leetcode.com fallback.
func FetchLeetCodeDescription(ctx context.Context, slug string) (string, error) {
	slug = strings.TrimSpace(slug)
	if slug == "" {
		return "", fmt.Errorf("题目 slug 为空")
	}
	client := &http.Client{Timeout: 12 * time.Second}

	queryCN := map[string]any{
		"operationName": "questionData",
		"variables":     map[string]any{"titleSlug": slug},
		"query":         `query questionData($titleSlug: String!) { question(titleSlug: $titleSlug) { translatedContent content } }`,
	}
	if html, err := postLeetCodeGraphQL(ctx, client, "https://leetcode.cn/graphql/", "https://leetcode.cn", queryCN); err == nil && html != "" {
		return html, nil
	}
	queryCOM := map[string]any{
		"operationName": "questionData",
		"variables":     map[string]any{"titleSlug": slug},
		"query":         `query questionData($titleSlug: String!) { question(titleSlug: $titleSlug) { content } }`,
	}
	if html, err := postLeetCodeGraphQL(ctx, client, "https://leetcode.com/graphql/", "https://leetcode.com", queryCOM); err == nil && html != "" {
		return html, nil
	}
	return "", fmt.Errorf("无法从力扣获取题面描述（请检查网络或手动前往力扣查看）")
}

func postLeetCodeGraphQL(ctx context.Context, client *http.Client, endpoint, origin string, body map[string]any) (string, error) {
	raw, _ := json.Marshal(body)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(raw))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", origin)
	req.Header.Set("Referer", origin+"/")
	req.Header.Set("User-Agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)")
	resp, err := client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("status %d", resp.StatusCode)
	}
	var payload struct {
		Data struct {
			Question struct {
				TranslatedContent string `json:"translatedContent"`
				Content           string `json:"content"`
			} `json:"question"`
		} `json:"data"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 2<<20)).Decode(&payload); err != nil {
		return "", err
	}
	if s := strings.TrimSpace(payload.Data.Question.TranslatedContent); s != "" {
		return s, nil
	}
	return strings.TrimSpace(payload.Data.Question.Content), nil
}
