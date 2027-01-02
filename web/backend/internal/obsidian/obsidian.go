package obsidian

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"way2offer-web/internal/domain/library"
	"way2offer-web/internal/storage"
)

const (
	RootName                 = "Way2Offer知识库"
	AllBankDir               = "01_总题库"
	ProjectDocsDir           = "02_项目文档"
	ProjectsDir              = "03_项目题库"
	KnowledgeDir             = "04_八股题库"
	MemorizationDir          = "05_背诵题库"
	ListsDir                 = "06_背诵与复盘"
	legacyListsDir           = "06_背诵清单"
	PersonalInterviewsDir    = "07_个人面经"
	ExperiencesDir           = "08_实习正职题库"
	ExperienceDocsDir        = "09_实习正职文档"
	ManifestFileName         = ".way2offer-web-manifest.json"
	generatedOwnershipMarker = "way2offer: true"
)

var (
	invalidPathChars = regexp.MustCompile(`[\\/:*?"<>|\r\n]+`)
	qTokenPattern    = regexp.MustCompile(`\b([A-Za-z][A-Za-z0-9]{0,11}-[A-Za-z0-9]{1,8}|[A-Za-z]{1,6}\d{1,4})\b`)
)

// Stats reports the outcome of an Obsidian ZIP export or direct vault sync.
type Stats struct {
	TotalFiles  int    `json:"totalFiles"`
	SyncedFiles int    `json:"syncedFiles"`
	PrunedFiles int    `json:"prunedFiles"`
	TargetDir   string `json:"targetDir,omitempty"`
}

func sanitizeSegment(s string) string {
	s = strings.TrimSpace(invalidPathChars.ReplaceAllString(s, "-"))
	s = strings.Trim(s, ". ")
	if s == "" {
		return "未命名"
	}
	return s
}

func yamlQuote(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `"`, `\"`)
	s = strings.ReplaceAll(s, "\n", " ")
	return `"` + s + `"`
}

func questionStem(q library.Record) string {
	display := strings.TrimSpace(q.Str("display_id"))
	if display == "" {
		display = strings.TrimSpace(q.Str("id"))
	}
	return sanitizeSegment(display)
}

// BuildVaultFiles generates all 9 Obsidian folders + assets relative to the vault root (without leading RootName/).
func BuildVaultFiles(store *storage.Store) (map[string][]byte, error) {
	return buildVaultFiles(store, nil)
}

type Selection map[string]bool

func (sel Selection) includes(dir string) bool {
	return sel == nil || sel[dir]
}

func buildVaultFiles(store *storage.Store, sel Selection) (map[string][]byte, error) {
	bank, err := store.LoadBank()
	if err != nil {
		return nil, err
	}
	projReg, _ := store.LoadProjectDocs()
	expReg, _ := store.LoadExperienceDocs()
	mems, _ := store.LoadMemorizations()
	sessions, _ := store.LoadSessions()
	freeSessions, _ := store.LoadFreeSessions()

	questions := bank.Records("questions")
	projects := bank.Records("projects")
	experiences := bank.Records("experiences")
	personalReviews := bank.Records("personal_interviews")

	projNames := map[string]string{}
	for _, p := range projects {
		projNames[p.Str("id")] = p.StrFallback("name", p.Str("id"))
	}
	expNames := map[string]string{}
	for _, e := range experiences {
		expNames[e.Str("id")] = e.StrFallback("name", e.Str("id"))
	}
	hasProjContext := sel.includes(AllBankDir) || sel.includes(ProjectsDir) || sel.includes(ProjectDocsDir)
	hasExpContext := sel.includes(AllBankDir) || sel.includes(ExperiencesDir) || sel.includes(ExperienceDocsDir)
	excludedNames := map[string]bool{}
	if !hasProjContext {
		for _, n := range projNames {
			if strings.TrimSpace(n) != "" {
				excludedNames[strings.TrimSpace(n)] = true
			}
		}
	}
	if !hasExpContext {
		for _, n := range expNames {
			if strings.TrimSpace(n) != "" {
				excludedNames[strings.TrimSpace(n)] = true
			}
		}
	}
	qRenderOpts := questionRenderOptions{
		includeProjectLinks:    hasProjContext,
		includeExperienceLinks: hasExpContext,
		projNames:              projNames,
		expNames:               expNames,
		excludedNames:          excludedNames,
	}
	memoSet := map[string]bool{}
	for _, id := range bank.Strings("memorization_bank_ids") {
		memoSet[id] = true
	}

	files := map[string][]byte{}
	wikilinkMap := map[string]string{}

	// 1. Export question banks: 01_总题库, 03_项目题库, 04_八股题库, 05_背诵题库, 08_实习正职题库
	type bankTarget struct {
		dir    string
		title  string
		filter func(q library.Record) bool
	}
	targets := []bankTarget{
		{AllBankDir, "总题库", func(library.Record) bool { return true }},
		{ProjectsDir, "项目题库", func(q library.Record) bool { return q.Str("section") == "项目" }},
		{KnowledgeDir, "八股题库", func(q library.Record) bool { return q.Str("section") == "八股" }},
		{MemorizationDir, "背诵题库", func(q library.Record) bool { return memoSet[q.Str("id")] }},
	}
	hasExp := false
	for _, q := range questions {
		if q.Str("section") == "实习/正职" {
			hasExp = true
			break
		}
	}
	if hasExp || len(experiences) > 0 {
		targets = append(targets, bankTarget{
			ExperiencesDir, "实习正职题库", func(q library.Record) bool { return q.Str("section") == "实习/正职" },
		})
	}

	catalog := library.TopicCatalog(bank)
	groupOrder := bank.Strings("group_order")
	for _, t := range targets {
		if !sel.includes(t.dir) {
			continue
		}
		pool := make([]library.Record, 0)
		for _, q := range questions {
			if strings.EqualFold(q.Str("status"), "deprecated") {
				continue
			}
			if t.filter(q) {
				pool = append(pool, q)
			}
		}
		groups := groupQuestions(pool, projects, experiences, catalog, groupOrder)
		var idx strings.Builder
		idx.WriteString("---\nway2offer: true\ntype: bank-index\n---\n\n")
		idx.WriteString(fmt.Sprintf("# %s\n\n共 %d 题。\n\n", t.title, len(pool)))
		if len(pool) == 0 {
			idx.WriteString("此题库暂无题目。\n")
		}
		for gIdx, g := range groups {
			folder := fmt.Sprintf("%02d_%s", gIdx+1, sanitizeSegment(g.folder))
			if g.section == "八股" {
				subs := groupSubcategories(g.items, g.title, catalog)
				idx.WriteString(fmt.Sprintf("## %s（%d 题 · %d 个小类）\n\n", g.title, len(g.items), len(subs)))
				for sIdx, sub := range subs {
					subFolder := fmt.Sprintf("%02d_%s", sIdx+1, sanitizeSegment(sub.name))
					idx.WriteString(fmt.Sprintf("### %s（%d 题）\n\n", sub.name, len(sub.items)))
					for _, q := range sub.items {
						stem := questionStem(q)
						relPath := fmt.Sprintf("%s/%s/%s/%s.md", t.dir, folder, subFolder, stem)
						files[relPath] = []byte(renderQuestionMarkdown(q, g.title+" / "+sub.name, qRenderOpts))
						idx.WriteString(fmt.Sprintf("- [[%s/%s/%s/%s|%s · %s]]\n", t.dir, folder, subFolder, stem, q.StrFallback("display_id", q.Str("id")), q.Str("title")))
						disp := strings.TrimSpace(q.StrFallback("display_id", q.Str("id")))
						if disp != "" && (t.dir == KnowledgeDir || wikilinkMap[disp] == "") {
							wikilinkMap[disp] = fmt.Sprintf("%s/%s/%s/%s", t.dir, folder, subFolder, stem)
						}
					}
					idx.WriteString("\n")
				}
				continue
			}
			idx.WriteString(fmt.Sprintf("## %s（%d 题）\n\n", g.title, len(g.items)))
			for _, q := range g.items {
				stem := questionStem(q)
				relPath := fmt.Sprintf("%s/%s/%s.md", t.dir, folder, stem)
				files[relPath] = []byte(renderQuestionMarkdown(q, g.title, qRenderOpts))
				idx.WriteString(fmt.Sprintf("- [[%s/%s/%s|%s · %s]]\n", t.dir, folder, stem, q.StrFallback("display_id", q.Str("id")), q.Str("title")))
				disp := strings.TrimSpace(q.StrFallback("display_id", q.Str("id")))
				if disp != "" {
					preferDir := AllBankDir
					switch q.Str("section") {
					case "项目":
						preferDir = ProjectsDir
					case "实习/正职":
						preferDir = ExperiencesDir
					}
					if t.dir == preferDir || wikilinkMap[disp] == "" {
						wikilinkMap[disp] = fmt.Sprintf("%s/%s/%s", t.dir, folder, stem)
					}
				}
			}
			idx.WriteString("\n")
		}
		files[t.dir+"/_目录.md"] = []byte(idx.String())
	}

	// 2. Export Panoramic Project Docs (02_项目文档) & Experience Docs (09_实习正职文档)
	if sel.includes(ProjectDocsDir) {
		links := wikilinkMap
		if !projReg.LinkQuestions {
			links = nil
		}
		exportPanoramicDocs(store, "project", ProjectDocsDir, projReg.Documents, projNames, links, files)
	}
	if sel.includes(ExperienceDocsDir) {
		links := wikilinkMap
		if !expReg.LinkQuestions {
			links = nil
		}
		exportPanoramicDocs(store, "experience", ExperienceDocsDir, expReg.Documents, expNames, links, files)
	}

	// 3. Export Memorization Lists & Finished Mock Interviews (06_背诵与复盘)
	if sel.includes(ListsDir) {
		exportMemorizations(mems, qRenderOpts, files)
		exportBankSessions(sessions, questions, files)
		exportFreeSessions(freeSessions, files)
	}

	// 4. Export Personal Interviews (07_个人面经)
	if sel.includes(PersonalInterviewsDir) {
		exportPersonalInterviews(personalReviews, questions, projNames, expNames, files)
	}

	// 5. Export pasted question images (题目图片/) so Markdown links resolve inside Obsidian
	assetsDir := store.QuestionAssetsDir()
	_ = filepath.WalkDir(assetsDir, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil || d.IsDir() || d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		sub, relErr := filepath.Rel(assetsDir, p)
		if relErr != nil {
			return nil
		}
		if b, readErr := os.ReadFile(p); readErr == nil {
			files["题目图片/"+filepath.ToSlash(sub)] = b
		}
		return nil
	})

	return files, nil
}
