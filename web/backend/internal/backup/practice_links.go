package backup

import (
	"regexp"
	"strings"

	"way2offer-web/internal/domain/library"
)

var (
	legacyProjectLinkParaRe = regexp.MustCompile(`(?m)^(?:\*\*|###?\s*)?(?:项目实战联动|项目联动)(?:[（(][^）)\n]+[）)])?(?:\*\*)?[：:]`)
	legacyExpLinkParaRe     = regexp.MustCompile(`(?m)^(?:\*\*|###?\s*)?(?:实习/正职实战联动|实习实战联动|正职实战联动|经历实战联动|实习/正职联动|经历联动)(?:[（(][^）)\n]+[）)])?(?:\*\*)?[：:]`)
)

// ExportBankStats reports linkage counts for UI hints before export.
type ExportBankStats struct {
	ProjectLinkedQuestions    int `json:"projectLinkedQuestions"`
	ExperienceLinkedQuestions int `json:"experienceLinkedQuestions"`
	PersonalSeenQuestions     int `json:"personalSeenQuestions"`
}

func cloneAnyValue(v any) any {
	switch node := v.(type) {
	case map[string]any:
		out := make(map[string]any, len(node))
		for k, val := range node {
			out[k] = cloneAnyValue(val)
		}
		return out
	case library.Record:
		out := make(map[string]any, len(node))
		for k, val := range node {
			out[k] = cloneAnyValue(val)
		}
		return out
	case []any:
		out := make([]any, len(node))
		for i, item := range node {
			out[i] = cloneAnyValue(item)
		}
		return out
	default:
		return v
	}
}

func questionHasPracticeLinkKind(q library.Record, kind string) bool {
	if arr, ok := q["practice_links"].([]any); ok {
		for _, item := range arr {
			if m, ok := item.(map[string]any); ok {
				k := strings.TrimSpace(library.Record(m).Str("kind"))
				if k == "" {
					k = "project"
				}
				if k == kind {
					return true
				}
			}
		}
	}
	if kind == "project" {
		if len(q.Strings("linked_project_ids")) > 0 || legacyProjectLinkParaRe.MatchString(q.Str("answer")) {
			return true
		}
	} else if kind == "experience" {
		if len(q.Strings("linked_experience_ids")) > 0 || legacyExpLinkParaRe.MatchString(q.Str("answer")) {
			return true
		}
	}
	return false
}

// ComputeBankLinkageStats counts active non-project/exp questions that carry practice linkages or personal_seen_in.
func ComputeBankLinkageStats(bank library.Record) ExportBankStats {
	var stats ExportBankStats
	for _, q := range bank.Records("questions") {
		if strings.EqualFold(q.Str("status"), "deprecated") {
			continue
		}
		if len(q.Strings("personal_seen_in")) > 0 {
			stats.PersonalSeenQuestions++
		}
		if q.Str("section") == "八股" || q.Str("section") == "业务" {
			if questionHasPracticeLinkKind(q, "project") {
				stats.ProjectLinkedQuestions++
			}
			if questionHasPracticeLinkKind(q, "experience") {
				stats.ExperienceLinkedQuestions++
			}
		}
	}
	return stats
}

// StripLegacyLinkageParagraphs removes inline **项目实战联动（...）** / **实习/正职实战联动（...）** paragraphs.
func StripLegacyLinkageParagraphs(answer string, stripProjects, stripExperiences bool, onlyMatchingNames map[string]bool) string {
	if answer == "" || (!stripProjects && !stripExperiences) {
		return answer
	}
	paras := strings.Split(answer, "\n\n")
	kept := make([]string, 0, len(paras))
	for _, p := range paras {
		trimmed := strings.TrimSpace(p)
		isProj := stripProjects && legacyProjectLinkParaRe.MatchString(trimmed)
		isExp := stripExperiences && legacyExpLinkParaRe.MatchString(trimmed)
		if isProj || isExp {
			if len(onlyMatchingNames) > 0 && !containsAnyName(trimmed, onlyMatchingNames) {
				kept = append(kept, p)
				continue
			}
			continue
		}
		kept = append(kept, p)
	}
	return strings.TrimSpace(strings.Join(kept, "\n\n"))
}

// StripLegacyOralTrailingMention removes the trailing paragraph or final sentence of memorization_answer
// when it explicitly references one of the excluded entity names (only used for unmigrated questions).
func StripLegacyOralTrailingMention(mem string, excludedNames map[string]bool) string {
	mem = strings.TrimSpace(mem)
	if mem == "" || len(excludedNames) == 0 || !containsAnyName(mem, excludedNames) {
		return mem
	}
	paras := strings.Split(mem, "\n\n")
	lastIdx := len(paras) - 1
	last := strings.TrimSpace(paras[lastIdx])
	if !containsAnyName(last, excludedNames) {
		return mem
	}
	// If the entire last paragraph is a single sentence mentioning the excluded entity, drop that paragraph.
	if trimmedLast := stripTrailingSentenceWithNames(last, excludedNames); trimmedLast == "" {
		if len(paras) > 1 {
			return strings.TrimSpace(strings.Join(paras[:lastIdx], "\n\n"))
		}
		return mem
	} else if trimmedLast != last {
		paras[lastIdx] = trimmedLast
		return strings.TrimSpace(strings.Join(paras, "\n\n"))
	}
	return mem
}

func stripTrailingSentenceWithNames(para string, names map[string]bool) string {
	// Split on Chinese/English sentence terminators while keeping terminators attached.
	var sents []string
	var cur strings.Builder
	for _, r := range para {
		cur.WriteRune(r)
		if r == '。' || r == '！' || r == '？' || r == '!' || r == '?' {
			sents = append(sents, strings.TrimSpace(cur.String()))
			cur.Reset()
		}
	}
	if rest := strings.TrimSpace(cur.String()); rest != "" {
		sents = append(sents, rest)
	}
	if len(sents) == 0 {
		return para
	}
	if containsAnyName(sents[len(sents)-1], names) {
		sents = sents[:len(sents)-1]
		return strings.TrimSpace(strings.Join(sents, ""))
	}
	return para
}

func containsAnyName(text string, names map[string]bool) bool {
	for n := range names {
		if len([]rune(n)) >= 2 && strings.Contains(text, n) {
			return true
		}
	}
	return false
}

func filterOutStrings(arr any, drop map[string]bool) ([]any, bool) {
	list, ok := arr.([]any)
	if !ok {
		return nil, false
	}
	out := make([]any, 0, len(list))
	for _, item := range list {
		if s, ok := item.(string); ok && s != "" && !drop[s] {
			out = append(out, s)
		}
	}
	return out, true
}

func intersectStrings(arr any, keep map[string]bool) ([]any, bool) {
	list, ok := arr.([]any)
	if !ok {
		return nil, false
	}
	out := make([]any, 0, len(list))
	for _, item := range list {
		if s, ok := item.(string); ok && keep[s] {
			out = append(out, s)
		}
	}
	return out, true
}

func collectPersonalEntityRefs(bank library.Record) (projIDs, expIDs, sourceNames map[string]bool) {
	projIDs, expIDs, sourceNames = map[string]bool{}, map[string]bool{}, map[string]bool{}
	for _, pi := range bank.Records("personal_interviews") {
		if s := strings.TrimSpace(pi.Str("source_name")); s != "" {
			sourceNames[s] = true
		}
		if s := strings.TrimSpace(pi.Str("name")); s != "" {
			sourceNames[s] = true
		}
		for _, id := range pi.Strings("project_ids") {
			if id != "" {
				projIDs[id] = true
			}
		}
		for _, id := range pi.Strings("experience_ids") {
			if id != "" {
				expIDs[id] = true
			}
		}
		for _, it := range pi.Records("items") {
			for _, id := range it.Strings("project_ids") {
				if id != "" {
					projIDs[id] = true
				}
			}
			for _, id := range it.Strings("experience_ids") {
				if id != "" {
					expIDs[id] = true
				}
			}
		}
	}
	return projIDs, expIDs, sourceNames
}

func stripPersonalSeenOnQuestion(cp library.Record, personalSourceNames map[string]bool) {
	localDrop := map[string]bool{}
	for s := range personalSourceNames {
		localDrop[s] = true
	}
	for _, s := range cp.Strings("personal_seen_in") {
		localDrop[s] = true
	}
	delete(cp, "personal_seen_in")
	if len(localDrop) > 0 {
		if filtered, ok := filterOutStrings(cp["seen_in"], localDrop); ok {
			cp["seen_in"] = filtered
		}
	}
	fups, ok := cp["followups"].([]any)
	if !ok {
		return
	}
	for _, entry := range fups {
		fm, ok := entry.(map[string]any)
		if !ok {
			continue
		}
		for _, s := range library.Record(fm).Strings("personal_seen_in") {
			localDrop[s] = true
		}
		delete(fm, "personal_seen_in")
		if len(localDrop) > 0 {
			if filtered, ok := filterOutStrings(fm["seen_in"], localDrop); ok {
				if len(filtered) > 0 {
					fm["seen_in"] = filtered
				} else {
					delete(fm, "seen_in")
				}
			}
		}
	}
}

type exportSanitizeCtx struct {
	exportedQIDs           map[string]bool
	pruneRelatedIDs        bool
	stripPersonalSeen      bool
	shareMode              bool
	sanitized              bool
	includeUnexportedLinks bool
	hasProjectContent      bool
	hasExpContent          bool
	includedProjIDs        map[string]bool
	includedExpIDs         map[string]bool
	strictExpIDs           map[string]bool
	excludedProjNames      map[string]bool
	excludedExpNames       map[string]bool
	strictExpNames         map[string]bool
	personalSourceNames    map[string]bool
}

func sanitizeExportQuestion(q library.Record, ctx exportSanitizeCtx) library.Record {
	cp := library.Record(cloneAnyValue(map[string]any(q)).(map[string]any))
	if ctx.pruneRelatedIDs {
		if filtered, ok := intersectStrings(cp["related_ids"], ctx.exportedQIDs); ok {
			if len(filtered) > 0 {
				cp["related_ids"] = filtered
			} else {
				delete(cp, "related_ids")
			}
		}
	}
	if ctx.stripPersonalSeen {
		stripPersonalSeenOnQuestion(cp, ctx.personalSourceNames)
	}
	if ctx.shareMode {
		delete(cp, "archived_seen_in")
	}

	hasStructuredPL := false
	if rawPLs, ok := cp["practice_links"].([]any); ok && len(rawPLs) > 0 {
		hasStructuredPL = true
		kept := make([]any, 0, len(rawPLs))
		for _, entry := range rawPLs {
			pl, ok := entry.(map[string]any)
			if !ok {
				continue
			}
			rec := library.Record(pl)
			kind := strings.TrimSpace(rec.Str("kind"))
			if kind == "" {
				kind = "project"
			}
			eid := strings.TrimSpace(rec.Str("entity_id"))
			if ctx.sanitized && kind == "experience" && ctx.strictExpIDs[eid] {
				continue
			}
			if !ctx.includeUnexportedLinks {
				if kind == "project" && (!ctx.hasProjectContent || (eid != "" && !ctx.includedProjIDs[eid])) {
					continue
				}
				if kind == "experience" && (!ctx.hasExpContent || (eid != "" && !ctx.includedExpIDs[eid])) {
					continue
				}
			}
			if ctx.pruneRelatedIDs {
				if qids, ok := intersectStrings(pl["question_ids"], ctx.exportedQIDs); ok {
					if len(qids) > 0 {
						pl["question_ids"] = qids
					} else {
						delete(pl, "question_ids")
					}
				}
			}
			kept = append(kept, pl)
		}
		if len(kept) > 0 {
			cp["practice_links"] = kept
		} else {
			delete(cp, "practice_links")
		}
	}
	syncLinkedEntityIDs(cp, ctx)
	stripLegacyInlineIfUnmigrated(cp, hasStructuredPL, ctx)
	return cp
}

func syncLinkedEntityIDs(cp library.Record, ctx exportSanitizeCtx) {
	if !ctx.includeUnexportedLinks {
		for key, keep := range map[string]map[string]bool{"linked_project_ids": ctx.includedProjIDs, "linked_experience_ids": ctx.includedExpIDs} {
			if filtered, ok := intersectStrings(cp[key], keep); ok {
				if len(filtered) > 0 {
					cp[key] = filtered
				} else {
					delete(cp, key)
				}
			}
		}
	} else if ctx.sanitized && len(ctx.strictExpIDs) > 0 {
		if filtered, ok := filterOutStrings(cp["linked_experience_ids"], ctx.strictExpIDs); ok {
			if len(filtered) > 0 {
				cp["linked_experience_ids"] = filtered
			} else {
				delete(cp, "linked_experience_ids")
			}
		}
	}
}

func stripLegacyInlineIfUnmigrated(cp library.Record, hasStructuredPL bool, ctx exportSanitizeCtx) {
	sec := cp.Str("section")
	if hasStructuredPL || (sec != "八股" && sec != "业务") {
		return
	}
	ans := cp.Str("answer")
	stripProj := !ctx.includeUnexportedLinks && !ctx.hasProjectContent
	stripExp := !ctx.includeUnexportedLinks && !ctx.hasExpContent
	if stripProj || stripExp {
		ans = StripLegacyLinkageParagraphs(ans, stripProj, stripExp, nil)
	}
	if ctx.sanitized && len(ctx.strictExpNames) > 0 {
		ans = StripLegacyLinkageParagraphs(ans, false, true, ctx.strictExpNames)
	}
	if ans != cp.Str("answer") {
		cp["answer"] = ans
	}
	oralExcluded := map[string]bool{}
	if stripProj {
		for n := range ctx.excludedProjNames {
			oralExcluded[n] = true
		}
	}
	if stripExp {
		for n := range ctx.excludedExpNames {
			oralExcluded[n] = true
		}
	}
	if ctx.sanitized {
		for n := range ctx.strictExpNames {
			oralExcluded[n] = true
		}
	}
	if len(oralExcluded) > 0 {
		if mem := cp.Str("memorization_answer"); mem != "" {
			if cleaned := StripLegacyOralTrailingMention(mem, oralExcluded); cleaned != mem {
				cp["memorization_answer"] = cleaned
			}
		}
	}
}
