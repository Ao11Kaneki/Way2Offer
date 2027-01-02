import Foundation
import Testing
@testable import Way2Offer

struct SyncM0LibraryFieldAuditTests {
    private func assertClassified<T: Encodable>(_ value: T, entity: String, rules: [String: [String: String]]) throws {
        let allowed = try #require(rules[entity], "Missing entity \(entity)")
        let data = try JSONEncoder().encode(value)
        let dict = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in dict.keys {
            #expect(allowed[key] != nil, "Unclassified Swift field \(entity).\(key) — add to field_manifest.json")
        }
    }

    @Test func allSwiftNoteDocInterviewAndConfigStructsClassified() throws {
        let rules = try SyncM0FieldAuditTests.loadEntityRules()
        let note = QuickNote(id: UUID(), title: "t", content: "c", dayKey: "2026-12-14", pinned: true, createdAt: Date(), updatedAt: Date())
        try assertClassified(note, entity: "QuickNote", rules: rules)

        let pDoc = InterviewProjectDoc(id: "d1", projectID: "p1", title: "t", mode: .copied, sourcePath: "/a", storedFile: "a.md", addedAt: "2026-12-14T00:00:00Z", updatedAt: "2026-12-14T01:00:00Z", sourceCommit: "abc")
        try assertClassified(InterviewProjectDocsRegistry(schemaVersion: 1, linkQuestions: true, documents: [pDoc]), entity: "ProjectDocsRegistry", rules: rules)
        try assertClassified(pDoc, entity: "ProjectDoc", rules: rules)

        let eDoc = InterviewExperienceDoc(id: "e1", experienceID: "ex1", title: "t", mode: .copied, sourcePath: "/a", storedFile: "a.md", addedAt: "2026-12-14T00:00:00Z", updatedAt: "2026-12-14T01:00:00Z")
        try assertClassified(InterviewExperienceDocsRegistry(schemaVersion: 1, linkQuestions: false, documents: [eDoc]), entity: "ExperienceDocsRegistry", rules: rules)
        try assertClassified(eDoc, entity: "ExperienceDoc", rules: rules)

        let res = InterviewResume(id: "r1", title: "r", storedFile: "r.md", fileExtension: "md", addedAt: "2026-12-14T00:00:00Z")
        try assertClassified(InterviewResumesRegistry(schemaVersion: 1, resumes: [res]), entity: "ResumesRegistry", rules: rules)
        try assertClassified(res, entity: "Resume", rules: rules)

        let jd = InterviewJobDescription(
            id: "jd1", company: "小米", role: "后端开发实习生", content: "x",
            sheetId: "sheet-summer", department: "手机部", jobType: "summer_intern",
            location: "北京", status: "interview_1", appliedDate: "2026-12-14",
            nextInterviewDate: "2026-12-20 14:00", channel: "官网",
            url: "https://jobs.mi.com", notes: "内推", customFields: ["cf-1": "高"],
            createdAt: "2026-12-14T00:00:00Z", updatedAt: "2026-12-14T00:00:00Z"
        )
        try assertClassified(jd, entity: "JobDescription", rules: rules)

        let opt = JobBoardOption(id: "applied", label: "已投递", color: "blue", stage: "applied")
        let sheet = JobBoardSheet(id: "sheet-summer", name: "暑期实习", color: "blue", defaultJobType: "summer_intern", defaults: ["status": "applied"])
        let field = JobBoardField(id: "cf-1", name: "优先级", kind: "select", sheetId: "sheet-summer", defaultValue: "高", options: [opt])
        let tl = JobApplicationTimelineEntry(id: "tl-1", date: "2026-12-11", label: "初筛", statusId: "applied", outcome: "pass", note: "简历通过", personalInterviewId: "pi-1")
        let rec = JobApplicationRecord(
            id: "app-1", sheetId: "sheet-summer", company: "小米", department: "手机部",
            role: "后端开发实习生", location: "北京", status: "interview_1",
            appliedDate: "2026-12-14", nextInterviewDate: "2026-12-20 14:00",
            channel: "Boss直聘", url: "https://jobs.mi.com", notes: "内推",
            jdId: "jd1", customFields: ["cf-1": "高"], timeline: [tl],
            createdAt: "2026-12-14T00:00:00Z", updatedAt: "2026-12-14T00:00:00Z"
        )
        let flt = JobBoardFilter(id: "flt-1", column: "status", op: "in", values: ["interview_1"], value: nil)
        let board = JobBoardSchema(schemaVersion: 1, sheets: [sheet], statusOptions: [opt], channelOptions: [opt], locationOptions: [opt], jobTypeOptions: [opt], customFields: [field], records: [rec], columnLabels: ["location": "Base"], hiddenColumns: ["notes"], columnWidths: ["company": 200], columnOrder: ["status", "location"], rowDensity: "tall", sortKey: "appliedDate", sortAscending: false, filters: [flt], updatedAt: "2026-12-14T00:00:00Z")
        try assertClassified(opt, entity: "JobBoardOption", rules: rules)
        try assertClassified(sheet, entity: "JobBoardSheet", rules: rules)
        try assertClassified(field, entity: "JobBoardField", rules: rules)
        try assertClassified(flt, entity: "JobBoardFilter", rules: rules)
        try assertClassified(tl, entity: "JobApplicationTimelineEntry", rules: rules)
        try assertClassified(rec, entity: "JobApplication", rules: rules)
        try assertClassified(board, entity: "JobBoard", rules: rules)

        let turn = FreeAIInterviewTurn(id: "t1", role: "user", content: "hi", createdAt: "2026-12-14T00:00:00Z")
        let fupAns = FreeAIInterviewFollowUpAnswer(question: "f", answer: "fa")
        let qRev = FreeAIInterviewQuestionReview(id: "q1", title: "t", topic: "Redis", score: 80, askedQuestion: "q", followUps: ["f"], followUpAnswers: [fupAns], coveredPoints: ["c"], answerSummary: "a", feedback: "fb", missed: ["m"], referenceAnswer: "r", improved: "i", mastered: false)
        let weak = FreeAIInterviewWeakNote(id: "w1", question: "q", keyPoints: "k")
        let sum = FreeAIInterviewResultSummary(overallScore: 80, jdMatchScore: 85, hireRecommendation: "ok", summary: "s", jdMatchedHighlights: ["h"], jdGapItems: ["g"], questions: [qRev], weakNotes: [weak])
        let free = FreeAIInterviewSession(id: "f1", createdAt: "2026-12-14T00:00:00Z", finishedAt: "2026-12-14T01:00:00Z", role: "BE", roundTitle: "一面", questionCount: 1, topicsSummary: "Redis", resumeTitle: "R", profileID: "p1", providerName: "OpenAI", modelName: "m", systemPrompt: "sp", messages: [turn], active: false, companyName: "C", jobDescriptionID: "jd1", jobDescription: "jd", resultSummary: sum, source: .inApp, previousSessionID: "f0")
        try assertClassified(turn, entity: "FreeTurn", rules: rules)
        try assertClassified(fupAns, entity: "FreeFollowUpAnswer", rules: rules)
        try assertClassified(qRev, entity: "FreeQuestionReview", rules: rules)
        try assertClassified(weak, entity: "FreeWeakNote", rules: rules)
        try assertClassified(sum, entity: "FreeResultSummary", rules: rules)
        try assertClassified(free, entity: "FreeSession", rules: rules)

        let prof = InterviewAIProfile(id: "p1", name: "n", endpoint: "e", model: "m", apiProtocol: .responses, useFullURL: false, cachedModels: ["m"])
        try assertClassified(prof, entity: "AIProfile", rules: rules)
        try assertClassified(InterviewAISettings(endpoint: "e", model: "m", apiProtocol: .chatCompletions, useFullURL: false), entity: "InterviewAISettings", rules: rules)
        try assertClassified(UnifiedBackupPreferences(appearance: "dark", aiProfiles: [prof], activeAIProfileID: "p1"), entity: "BackupPreferences", rules: rules)
        try assertClassified(ExternalInterviewDraftContext(companyName: "c", role: "r", round: "1", questionCount: 5, topicsSummary: "t", resumeTitle: "rt", jobDescriptionID: "j1", jobDescription: "jd", copiedAt: "2026-12-14T00:00:00Z", previousSessionID: "f0"), entity: "ExternalInterviewDraftContext", rules: rules)

        let jdMatch = InterviewJDQuestionMatch(score: 95, requirement: "Redis", reason: "高相关")
        try assertClassified(jdMatch, entity: "JDQuestionMatch", rules: rules)
        let memAllowed = try #require(rules["InterviewMemorization"], "Missing entity InterviewMemorization")
        for key in ["record_version", "memorization_id", "day", "created_at", "source_mode", "title", "role", "jd_id", "jd_title", "jd_summary", "jd_requirements", "jd_gaps", "jd_matches", "projects", "experiences", "sections", "total", "max_total", "candidate_count", "review_limit", "fresh", "ratio", "plan_id", "reviews", "questions"] {
            #expect(memAllowed[key] != nil, "Unclassified InterviewMemorization.\(key) — add to field_manifest.json")
        }
        let piAllowed = try #require(rules["PersonalInterview"], "Missing entity PersonalInterview")
        for key in ["id", "source_name", "company", "role", "round", "date", "category", "result", "jd_id", "previous_interview_id", "project_ids", "experience_ids", "project_review_status", "notes", "raw_text", "created_at", "items"] {
            #expect(piAllowed[key] != nil, "Unclassified PersonalInterview.\(key) — add to field_manifest.json")
        }
        let fupAllowed = try #require(rules["BankFollowup"], "Missing entity BankFollowup")
        for key in ["q", "a", "seen_in", "personal_seen_in"] {
            #expect(fupAllowed[key] != nil, "Unclassified BankFollowup.\(key) — add to field_manifest.json")
        }
        let plAllowed = try #require(rules["BankPracticeLink"], "Missing entity BankPracticeLink")
        for key in ["kind", "entity_id", "entity_name", "content", "oral_hook", "question_ids"] {
            #expect(plAllowed[key] != nil, "Unclassified BankPracticeLink.\(key) — add to field_manifest.json")
        }
        let piItemAllowed = try #require(rules["PersonalInterviewItem"], "Missing entity PersonalInterviewItem")
        for key in ["id", "raw_question", "followups", "question_id", "linked_question_ids", "linked_followups", "project_ids", "experience_ids", "covered_points", "missed", "note"] {
            #expect(piItemAllowed[key] != nil, "Unclassified PersonalInterviewItem.\(key) — add to field_manifest.json")
        }
        let piFupAllowed = try #require(rules["PersonalInterviewFollowup"], "Missing entity PersonalInterviewFollowup")
        for key in ["q", "a"] {
            #expect(piFupAllowed[key] != nil, "Unclassified PersonalInterviewFollowup.\(key) — add to field_manifest.json")
        }
        let fupRefAllowed = try #require(rules["PersonalInterviewFollowupRef"], "Missing entity PersonalInterviewFollowupRef")
        for key in ["question_id", "q"] {
            #expect(fupRefAllowed[key] != nil, "Unclassified PersonalInterviewFollowupRef.\(key) — add to field_manifest.json")
        }
        let impAllowed = try #require(rules["ImportRecord"], "Missing entity ImportRecord")
        for key in ["workflow_version", "source", "new", "question_ids", "coverage", "reviews", "imported_at", "practice_count"] {
            #expect(impAllowed[key] != nil, "Unclassified ImportRecord.\(key) — add to field_manifest.json")
        }
    }
}
