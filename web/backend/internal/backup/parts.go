package backup

import (
	"encoding/json"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"way2offer-web/internal/domain/interview"
	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/domain/quota"
	"way2offer-web/internal/storage"
)

const (
	PartWorkspace          = "workspace"
	PartQuickNotes         = "quick_notes"
	PartKnowledgeBank      = "knowledge_bank"
	PartAlgorithmBank      = "algorithm_bank"
	PartProjectBank        = "project_bank"
	PartProjectDocs        = "project_docs"
	PartExperienceBank     = "experience_bank"
	PartExperienceDocs     = "experience_docs"
	PartPersonalInterviews = "personal_interviews"
	PartExternalInterviews = "external_interviews"
	PartInterviewSessions  = "interview_sessions"
	PartFreeSessions       = "free_sessions"
	PartMemorizationLists  = "memorization_lists"
	PartInterviewPlans     = "interview_plans"
	PartResumes            = "resumes"
	PartJobDescriptions    = "job_descriptions"
	PartJobBoard           = "job_board"
	PartPreferences        = "preferences"
	PartCoachConfig        = "coach_config"
)

var AllParts = []string{
	PartWorkspace, PartQuickNotes,
	PartKnowledgeBank, PartAlgorithmBank, PartProjectBank, PartProjectDocs,
	PartExperienceBank, PartExperienceDocs, PartPersonalInterviews, PartExternalInterviews,
	PartInterviewSessions, PartFreeSessions, PartMemorizationLists, PartInterviewPlans,
	PartResumes, PartJobDescriptions, PartJobBoard,
	PartPreferences, PartCoachConfig,
}

var InterviewParts = []string{
	PartKnowledgeBank, PartAlgorithmBank, PartProjectBank, PartProjectDocs,
	PartExperienceBank, PartExperienceDocs, PartPersonalInterviews, PartExternalInterviews,
	PartInterviewSessions, PartFreeSessions, PartMemorizationLists, PartInterviewPlans,
	PartResumes, PartJobDescriptions, PartJobBoard, PartCoachConfig,
}

var (
	allPartSet          = toSet(AllParts)
	interviewPartSet    = toSet(InterviewParts)
	questionBankPartSet = toSet([]string{PartKnowledgeBank, PartAlgorithmBank, PartProjectBank, PartExperienceBank})
	bankJSONPartSet     = toSet([]string{PartKnowledgeBank, PartAlgorithmBank, PartProjectBank, PartExperienceBank, PartPersonalInterviews, PartExternalInterviews})
	questionImgRefRe    = regexp.MustCompile(`(?:题目图片|%E9%A2%98%E7%9B%AE%E5%9B%BE%E7%89%87)/([^"'\s)\\?#]+)`)
)

func toSet(items []string) map[string]bool {
	out := make(map[string]bool, len(items))
	for _, s := range items {
		out[s] = true
	}
	return out
}

func IsValidPart(p string) bool        { return allPartSet[p] }
func IsInterviewPart(p string) bool    { return interviewPartSet[p] }
func IsQuestionBankPart(p string) bool { return questionBankPartSet[p] }
func IsBankJSONPart(p string) bool     { return bankJSONPartSet[p] }

func PartForQuestionSection(section string) string {
	switch section {
	case "八股", "业务":
		return PartKnowledgeBank
	case "算法":
		return PartAlgorithmBank
	case "项目":
		return PartProjectBank
	case "实习/正职":
		return PartExperienceBank
	default:
		return ""
	}
}

func PartForGroupID(groupID string) string {
	switch {
	case strings.HasPrefix(groupID, "八股:") || strings.HasPrefix(groupID, "业务:"):
		return PartKnowledgeBank
	case strings.HasPrefix(groupID, "算法:"):
		return PartAlgorithmBank
	case strings.HasPrefix(groupID, "project:"):
		return PartProjectBank
	case strings.HasPrefix(groupID, "experience:"):
		return PartExperienceBank
	default:
		return ""
	}
}

func ResolveOptionsParts(opts Options) map[string]bool {
	out := make(map[string]bool, len(AllParts))
	if len(opts.Parts) > 0 {
		for _, p := range opts.Parts {
			p = strings.TrimSpace(p)
			if IsValidPart(p) {
				out[p] = true
			}
		}
		return out
	}
	if opts.IncludeWorkspace {
		out[PartWorkspace] = true
	}
	if opts.IncludeQuickNotes {
		out[PartQuickNotes] = true
	}
	if opts.IncludeInterviewLibrary {
		for _, p := range InterviewParts {
			out[p] = true
		}
	}
	if opts.IncludePreferences {
		out[PartPreferences] = true
	}
	return out
}

func OrderedParts(set map[string]bool) []string {
	out := make([]string, 0, len(set))
	for _, p := range AllParts {
		if set[p] {
			out = append(out, p)
		}
	}
	return out
}

func isSuperset(set map[string]bool, required map[string]bool) bool {
	for k := range required {
		if !set[k] {
			return false
		}
	}
	return true
}

func hasAny(set map[string]bool, target map[string]bool) bool {
	for k := range target {
		if set[k] {
			return true
		}
	}
	return false
}

func filterBankForExport(bank library.Record, parts map[string]bool, opts Options, refProjIDs, refExpIDs, strictExpIDs map[string]bool) library.Record {
	sanitized := opts.ExcludeSensitive || opts.ShareMode
	piProjIDs, piExpIDs, personalSourceNames := collectPersonalEntityRefs(bank)

	out := library.Record{"schema_version": 1}
	if v, ok := bank["schema_version"]; ok {
		out["schema_version"] = v
	}

	rawKeptQs := make([]library.Record, 0)
	exportedQIDs := map[string]bool{}
	for _, q := range bank.Records("questions") {
		p := PartForQuestionSection(q.Str("section"))
		if p == "" || !parts[p] {
			continue
		}
		if sanitized && p == PartExperienceBank && strictExpIDs[q.Str("experience_id")] {
			continue
		}
		rawKeptQs = append(rawKeptQs, q)
		exportedQIDs[q.Str("id")] = true
	}

	hasProjectContent := parts[PartProjectBank] || parts[PartProjectDocs]
	hasExpContent := parts[PartExperienceBank] || parts[PartExperienceDocs]
	includedProjIDs := map[string]bool{}
	excludedProjNames := map[string]bool{}
	keptProjs := make([]any, 0)
	for _, proj := range bank.Records("projects") {
		pid := proj.Str("id")
		inContent := parts[PartProjectBank] || (parts[PartProjectDocs] && refProjIDs[pid])
		inPersonal := parts[PartPersonalInterviews] && piProjIDs[pid]
		if inContent {
			includedProjIDs[pid] = true
		} else if name := strings.TrimSpace(proj.Str("name")); name != "" {
			excludedProjNames[name] = true
		}
		if inContent || inPersonal {
			cp := library.Record(cloneAnyValue(map[string]any(proj)).(map[string]any))
			if opts.ShareMode || !parts[PartProjectBank] {
				delete(cp, "source_root")
			}
			keptProjs = append(keptProjs, map[string]any(cp))
		}
	}
	out["projects"] = keptProjs

	includedExpIDs := map[string]bool{}
	excludedExpNames := map[string]bool{}
	strictExpNames := map[string]bool{}
	keptExps := make([]any, 0)
	for _, exp := range bank.Records("experiences") {
		eid := exp.Str("id")
		isStrict := strictExpIDs[eid]
		if isStrict {
			if name := strings.TrimSpace(exp.Str("name")); name != "" {
				strictExpNames[name] = true
			}
		}
		inContent := (parts[PartExperienceBank] || (parts[PartExperienceDocs] && refExpIDs[eid])) && !(sanitized && isStrict)
		inPersonal := parts[PartPersonalInterviews] && piExpIDs[eid] && !(sanitized && isStrict)
		if inContent {
			includedExpIDs[eid] = true
		} else if name := strings.TrimSpace(exp.Str("name")); name != "" {
			excludedExpNames[name] = true
		}
		if inContent || inPersonal || (parts[PartExperienceBank] && isStrict) {
			cp := library.Record(cloneAnyValue(map[string]any(exp)).(map[string]any))
			if sanitized && isStrict {
				cp["company"] = ""
				cp["team"] = ""
			}
			if opts.ShareMode || !parts[PartExperienceBank] || (sanitized && isStrict) {
				delete(cp, "workspace_root")
			}
			keptExps = append(keptExps, map[string]any(cp))
		}
	}
	if len(keptExps) > 0 || parts[PartExperienceBank] {
		out["experiences"] = keptExps
	}

	ctx := exportSanitizeCtx{
		exportedQIDs:           exportedQIDs,
		pruneRelatedIDs:        !isSuperset(parts, questionBankPartSet) || (sanitized && len(strictExpIDs) > 0),
		stripPersonalSeen:      !parts[PartPersonalInterviews] || opts.ShareMode,
		shareMode:              opts.ShareMode,
		sanitized:              sanitized,
		includeUnexportedLinks: opts.IncludeUnexportedPracticeLinks,
		hasProjectContent:      hasProjectContent,
		hasExpContent:          hasExpContent,
		includedProjIDs:        includedProjIDs,
		includedExpIDs:         includedExpIDs,
		strictExpIDs:           strictExpIDs,
		excludedProjNames:      excludedProjNames,
		excludedExpNames:       excludedExpNames,
		strictExpNames:         strictExpNames,
		personalSourceNames:    personalSourceNames,
	}
	filteredQs := make([]any, 0, len(rawKeptQs))
	for _, q := range rawKeptQs {
		filteredQs = append(filteredQs, map[string]any(sanitizeExportQuestion(q, ctx)))
	}
	out["questions"] = filteredQs

	if parts[PartPersonalInterviews] {
		if v, ok := bank["personal_interviews"]; ok {
			out["personal_interviews"] = v
		}
		if v, ok := bank["personal_interview_categories"]; ok {
			out["personal_interview_categories"] = v
		}
	}
	if parts[PartExternalInterviews] {
		if v, ok := bank["interviews"]; ok {
			out["interviews"] = v
		} else {
			out["interviews"] = []any{}
		}
	} else {
		out["interviews"] = []any{}
	}
	if parts[PartKnowledgeBank] {
		if v, ok := bank["topic_catalog"]; ok {
			out["topic_catalog"] = v
		}
	}
	if parts[PartAlgorithmBank] {
		if v, ok := bank["codetop_top_n"]; ok {
			out["codetop_top_n"] = v
		}
		if v, ok := bank["hot100_enabled"]; ok {
			out["hot100_enabled"] = v
		}
	}
	if order := bank.Strings("group_order"); len(order) > 0 {
		kept := make([]any, 0, len(order))
		for _, gid := range order {
			if p := PartForGroupID(gid); p != "" && parts[p] {
				kept = append(kept, gid)
			}
		}
		if len(kept) > 0 {
			out["group_order"] = kept
		}
	}
	if qOrder, ok := bank["question_order"].(map[string]any); ok {
		keptOrder := map[string]any{}
		for gid, raw := range qOrder {
			if p := PartForGroupID(gid); p == "" || !parts[p] {
				continue
			}
			arr, ok := raw.([]any)
			if !ok {
				continue
			}
			ids := make([]any, 0, len(arr))
			for _, item := range arr {
				if id, ok := item.(string); ok && exportedQIDs[id] {
					ids = append(ids, id)
				}
			}
			if len(ids) > 0 {
				keptOrder[gid] = ids
			}
		}
		if len(keptOrder) > 0 {
			out["question_order"] = keptOrder
		}
	}
	if !opts.ShareMode {
		for _, key := range []string{"memorization_bank_ids", "pinned_question_ids", "starred_question_ids"} {
			ids := bank.Strings(key)
			if len(ids) == 0 {
				continue
			}
			kept := make([]any, 0, len(ids))
			for _, id := range ids {
				if exportedQIDs[id] {
					kept = append(kept, id)
				}
			}
			if len(kept) > 0 {
				out[key] = kept
			}
		}
	}
	return out
}

func mergeBank(target, incoming library.Record, parts map[string]bool) library.Record {
	out := make(library.Record, len(target)+len(incoming))
	for k, v := range target {
		out[k] = v
	}
	if _, ok := out["schema_version"]; !ok {
		if v, exists := incoming["schema_version"]; exists {
			out["schema_version"] = v
		} else {
			out["schema_version"] = 1
		}
	}

	if parts[PartProjectBank] {
		projs := incoming.Records("projects")
		arr := make([]any, len(projs))
		for i, p := range projs {
			arr[i] = map[string]any(p)
		}
		out["projects"] = arr
	} else if parts[PartProjectDocs] || parts[PartPersonalInterviews] {
		merged := target.Records("projects")
		existing := map[string]bool{}
		for _, p := range merged {
			existing[p.Str("id")] = true
		}
		for _, p := range incoming.Records("projects") {
			if id := p.Str("id"); id != "" && !existing[id] {
				merged = append(merged, p)
				existing[id] = true
			}
		}
		arr := make([]any, len(merged))
		for i, p := range merged {
			arr[i] = map[string]any(p)
		}
		out["projects"] = arr
	}

	if parts[PartExperienceBank] {
		exps := incoming.Records("experiences")
		arr := make([]any, len(exps))
		for i, e := range exps {
			arr[i] = map[string]any(e)
		}
		out["experiences"] = arr
	} else if parts[PartExperienceDocs] || parts[PartPersonalInterviews] {
		merged := target.Records("experiences")
		existing := map[string]bool{}
		for _, e := range merged {
			existing[e.Str("id")] = true
		}
		for _, e := range incoming.Records("experiences") {
			if id := e.Str("id"); id != "" && !existing[id] {
				merged = append(merged, e)
				existing[id] = true
			}
		}
		if len(merged) > 0 {
			arr := make([]any, len(merged))
			for i, e := range merged {
				arr[i] = map[string]any(e)
			}
			out["experiences"] = arr
		}
	}

	if hasAny(parts, questionBankPartSet) {
		incomingQs := make([]library.Record, 0)
		incomingIDs := map[string]bool{}
		for _, q := range incoming.Records("questions") {
			if p := PartForQuestionSection(q.Str("section")); p != "" && parts[p] {
				incomingQs = append(incomingQs, q)
				incomingIDs[q.Str("id")] = true
			}
		}
		replacedIDs := map[string]bool{}
		keptQs := make([]library.Record, 0)
		for _, q := range target.Records("questions") {
			id := q.Str("id")
			if p := PartForQuestionSection(q.Str("section")); p != "" && parts[p] {
				replacedIDs[id] = true
				continue
			}
			if incomingIDs[id] {
				continue
			}
			keptQs = append(keptQs, q)
		}
		allQs := append(keptQs, incomingQs...)
		validIDs := make(map[string]bool, len(allQs))
		qArr := make([]any, len(allQs))
		for i, q := range allQs {
			validIDs[q.Str("id")] = true
			qArr[i] = map[string]any(q)
		}
		out["questions"] = qArr

		for _, key := range []string{"memorization_bank_ids", "pinned_question_ids", "starred_question_ids"} {
			seen := map[string]bool{}
			merged := make([]any, 0)
			for _, id := range target.Strings(key) {
				if !replacedIDs[id] && !incomingIDs[id] && validIDs[id] && !seen[id] {
					seen[id] = true
					merged = append(merged, id)
				}
			}
			for _, id := range incoming.Strings(key) {
				if incomingIDs[id] && !seen[id] {
					seen[id] = true
					merged = append(merged, id)
				}
			}
			if len(merged) > 0 || target[key] != nil {
				out[key] = merged
			}
		}

		seenG := map[string]bool{}
		mergedG := make([]any, 0)
		for _, gid := range target.Strings("group_order") {
			if p := PartForGroupID(gid); p == "" || !parts[p] {
				if !seenG[gid] {
					seenG[gid] = true
					mergedG = append(mergedG, gid)
				}
			}
		}
		for _, gid := range incoming.Strings("group_order") {
			if p := PartForGroupID(gid); p != "" && parts[p] && !seenG[gid] {
				seenG[gid] = true
				mergedG = append(mergedG, gid)
			}
		}
		if len(mergedG) > 0 {
			out["group_order"] = mergedG
		}

		mergedQO := map[string]any{}
		if oldMap, ok := target["question_order"].(map[string]any); ok {
			for k, v := range oldMap {
				if p := PartForGroupID(k); p == "" || !parts[p] {
					mergedQO[k] = v
				}
			}
		}
		if newMap, ok := incoming["question_order"].(map[string]any); ok {
			for k, v := range newMap {
				if p := PartForGroupID(k); p != "" && parts[p] {
					mergedQO[k] = v
				}
			}
		}
		if len(mergedQO) > 0 {
			out["question_order"] = mergedQO
		}
	}

	if parts[PartKnowledgeBank] {
		if v, ok := incoming["topic_catalog"]; ok {
			out["topic_catalog"] = v
		}
	}
	if parts[PartAlgorithmBank] {
		if v, ok := incoming["codetop_top_n"]; ok {
			out["codetop_top_n"] = v
		}
		if v, ok := incoming["hot100_enabled"]; ok {
			out["hot100_enabled"] = v
		}
	}
	if parts[PartPersonalInterviews] {
		if v, ok := incoming["personal_interviews"]; ok {
			out["personal_interviews"] = v
		} else {
			out["personal_interviews"] = []any{}
		}
		if v, ok := incoming["personal_interview_categories"]; ok {
			out["personal_interview_categories"] = v
		}
	}
	if parts[PartExternalInterviews] {
		if v, ok := incoming["interviews"]; ok {
			out["interviews"] = v
		} else {
			out["interviews"] = []any{}
		}
	}
	return out
}

func referencedQuestionImages(bankBytes []byte) map[string]bool {
	out := map[string]bool{}
	for _, m := range questionImgRefRe.FindAllSubmatch(bankBytes, -1) {
		if len(m) < 2 {
			continue
		}
		raw := string(m[1])
		if dec, err := url.PathUnescape(raw); err == nil {
			raw = dec
		}
		if raw != "" && !strings.Contains(raw, "..") && !strings.Contains(raw, "/") {
			out[raw] = true
		}
	}
	return out
}

func workspaceCount(raw []byte) int {
	var ws quota.WorkspaceData
	if json.Unmarshal(raw, &ws) != nil {
		return 0
	}
	if len(ws.Goals) > 0 {
		return len(ws.Goals)
	}
	if len(ws.Tasks) > 0 {
		return len(ws.Tasks)
	}
	return len(ws.History)
}

func quickNotesCount(raw []byte) int {
	var doc library.QuickNoteDocument
	if json.Unmarshal(raw, &doc) != nil {
		return 0
	}
	return len(doc.Notes)
}

func countBankParts(bank library.Record, counts map[string]int) {
	for _, q := range bank.Records("questions") {
		if strings.EqualFold(q.Str("status"), "deprecated") {
			continue
		}
		if p := PartForQuestionSection(q.Str("section")); p != "" {
			counts[p]++
		}
	}
	counts[PartPersonalInterviews] = len(bank.Records("personal_interviews"))
	if n := len(bank.Records("interviews")); n > counts[PartExternalInterviews] {
		counts[PartExternalInterviews] = n
	}
}

func countDirFiles(dir, ext string) int {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return 0
	}
	n := 0
	for _, e := range entries {
		if e.IsDir() || strings.HasPrefix(e.Name(), ".") {
			continue
		}
		if ext != "" && !strings.HasSuffix(strings.ToLower(e.Name()), ext) {
			continue
		}
		n++
	}
	return n
}

// ComputeStoreCounts computes item counts for all 19 backup parts from a live Store.
func ComputeStoreCounts(store *storage.Store) map[string]int {
	counts := make(map[string]int, len(AllParts))
	_ = store.WithReadLock(func() error {
		if raw, err := os.ReadFile(store.WorkspacePath()); err == nil {
			counts[PartWorkspace] = workspaceCount(raw)
		}
		if raw, err := os.ReadFile(store.QuickNotesPath()); err == nil {
			counts[PartQuickNotes] = quickNotesCount(raw)
		}
		lib := store.LibraryDir()
		if raw, err := os.ReadFile(filepath.Join(lib, "data", "bank.json")); err == nil {
			var bank library.Record
			if json.Unmarshal(raw, &bank) == nil {
				countBankParts(bank, counts)
			}
		}
		if raw, err := os.ReadFile(filepath.Join(lib, "data", "project-docs.json")); err == nil {
			var reg library.ProjectDocsRegistry
			if json.Unmarshal(raw, &reg) == nil {
				counts[PartProjectDocs] = len(reg.Documents)
			}
		}
		if raw, err := os.ReadFile(filepath.Join(lib, "data", "experience-docs.json")); err == nil {
			var reg library.ExperienceDocsRegistry
			if json.Unmarshal(raw, &reg) == nil {
				counts[PartExperienceDocs] = len(reg.Documents)
			}
		}
		if n := countDirFiles(filepath.Join(lib, "面经", "导入记录"), ".json"); n > counts[PartExternalInterviews] {
			counts[PartExternalInterviews] = n
		}
		if n := countDirFiles(filepath.Join(lib, "面经", "原文"), ""); n > counts[PartExternalInterviews] {
			counts[PartExternalInterviews] = n
		}
		counts[PartInterviewSessions] = countDirFiles(filepath.Join(lib, "练习记录", "sessions"), ".json")
		counts[PartFreeSessions] = countDirFiles(filepath.Join(lib, "练习记录", "free_sessions"), ".json")
		counts[PartMemorizationLists] = countDirFiles(filepath.Join(lib, "练习记录", "memorization"), ".json")
		counts[PartInterviewPlans] = countDirFiles(filepath.Join(lib, "data", "plans"), ".json")
		if raw, err := os.ReadFile(filepath.Join(lib, "data", "resumes.json")); err == nil {
			var reg library.ResumesRegistry
			if json.Unmarshal(raw, &reg) == nil {
				counts[PartResumes] = len(reg.Resumes)
			}
		}
		if raw, err := os.ReadFile(filepath.Join(lib, "data", "job_descriptions.json")); err == nil {
			var list []interview.JobDescription
			if json.Unmarshal(raw, &list) == nil {
				counts[PartJobDescriptions] = len(list)
			}
		}
		if raw, err := os.ReadFile(filepath.Join(lib, "data", "job_board.json")); err == nil {
			var b interview.JobBoard
			if json.Unmarshal(raw, &b) == nil {
				counts[PartJobBoard] = len(b.Records)
			}
		}
		counts[PartPreferences] = 1
		if _, err := os.Stat(filepath.Join(lib, "data", "coach-config.json")); err == nil {
			counts[PartCoachConfig] = 1
		}
		return nil
	})
	return counts
}

// ComputeStoreLinkageStats returns linkage counts from bank.json for export UI hints.
func ComputeStoreLinkageStats(store *storage.Store) ExportBankStats {
	var stats ExportBankStats
	_ = store.WithReadLock(func() error {
		if raw, err := os.ReadFile(filepath.Join(store.LibraryDir(), "data", "bank.json")); err == nil {
			var bank library.Record
			if json.Unmarshal(raw, &bank) == nil {
				stats = ComputeBankLinkageStats(bank)
			}
		}
		return nil
	})
	return stats
}

func computeArchiveCounts(files map[string][]byte) map[string]int {
	counts := make(map[string]int, len(AllParts))
	if raw, ok := files["workspace/workspace.json"]; ok {
		counts[PartWorkspace] = workspaceCount(raw)
	}
	if raw, ok := files["workspace/quick-notes.json"]; ok {
		counts[PartQuickNotes] = quickNotesCount(raw)
	}
	if _, ok := files["preferences.json"]; ok {
		counts[PartPreferences] = 1
	}
	if raw, ok := files["interview/data/bank.json"]; ok {
		var bank library.Record
		if json.Unmarshal(raw, &bank) == nil {
			countBankParts(bank, counts)
		}
	}
	if raw, ok := files["interview/data/project-docs.json"]; ok {
		var reg library.ProjectDocsRegistry
		if json.Unmarshal(raw, &reg) == nil {
			counts[PartProjectDocs] = len(reg.Documents)
		}
	}
	if raw, ok := files["interview/data/experience-docs.json"]; ok {
		var reg library.ExperienceDocsRegistry
		if json.Unmarshal(raw, &reg) == nil {
			counts[PartExperienceDocs] = len(reg.Documents)
		}
	}
	if raw, ok := files["interview/data/resumes.json"]; ok {
		var reg library.ResumesRegistry
		if json.Unmarshal(raw, &reg) == nil {
			counts[PartResumes] = len(reg.Resumes)
		}
	}
	if raw, ok := files["interview/data/job_descriptions.json"]; ok {
		var list []interview.JobDescription
		if json.Unmarshal(raw, &list) == nil {
			counts[PartJobDescriptions] = len(list)
		}
	}
	if raw, ok := files["interview/data/job_board.json"]; ok {
		var b interview.JobBoard
		if json.Unmarshal(raw, &b) == nil {
			counts[PartJobBoard] = len(b.Records)
		}
	}
	if _, ok := files["interview/data/coach-config.json"]; ok {
		counts[PartCoachConfig] = 1
	}
	importRecs, rawFiles := 0, 0
	for rel := range files {
		switch {
		case strings.HasPrefix(rel, "interview/练习记录/sessions/") && strings.HasSuffix(rel, ".json"):
			counts[PartInterviewSessions]++
		case strings.HasPrefix(rel, "interview/练习记录/free_sessions/") && strings.HasSuffix(rel, ".json"):
			counts[PartFreeSessions]++
		case strings.HasPrefix(rel, "interview/练习记录/memorization/") && strings.HasSuffix(rel, ".json"):
			counts[PartMemorizationLists]++
		case strings.HasPrefix(rel, "interview/data/plans/") && strings.HasSuffix(rel, ".json"):
			counts[PartInterviewPlans]++
		case strings.HasPrefix(rel, "interview/面经/导入记录/") && strings.HasSuffix(rel, ".json"):
			importRecs++
		case strings.HasPrefix(rel, "interview/面经/原文/"):
			rawFiles++
		}
	}
	if importRecs > counts[PartExternalInterviews] {
		counts[PartExternalInterviews] = importRecs
	}
	if rawFiles > counts[PartExternalInterviews] {
		counts[PartExternalInterviews] = rawFiles
	}
	return counts
}
