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
        let note = QuickNote(id: UUID(), title: "t", content: "c", dayKey: "2026-12-14", createdAt: Date(), updatedAt: Date())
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

        let jd = InterviewJobDescription(id: "jd1", company: "c", role: "r", content: "x", createdAt: "2026-12-14T00:00:00Z", updatedAt: "2026-12-14T00:00:00Z")
        try assertClassified(jd, entity: "JobDescription", rules: rules)

        let turn = FreeAIInterviewTurn(id: "t1", role: "user", content: "hi", createdAt: "2026-12-14T00:00:00Z")
        let fupAns = FreeAIInterviewFollowUpAnswer(question: "f", answer: "fa")
        let qRev = FreeAIInterviewQuestionReview(id: "q1", title: "t", topic: "Redis", score: 80, askedQuestion: "q", followUps: ["f"], followUpAnswers: [fupAns], coveredPoints: ["c"], answerSummary: "a", feedback: "fb", missed: ["m"], referenceAnswer: "r", improved: "i", mastered: false)
        let weak = FreeAIInterviewWeakNote(id: "w1", question: "q", keyPoints: "k")
        let sum = FreeAIInterviewResultSummary(overallScore: 80, jdMatchScore: 85, hireRecommendation: "ok", summary: "s", jdMatchedHighlights: ["h"], jdGapItems: ["g"], questions: [qRev], weakNotes: [weak])
        let free = FreeAIInterviewSession(id: "f1", createdAt: "2026-12-14T00:00:00Z", finishedAt: "2026-12-14T01:00:00Z", role: "BE", roundTitle: "一面", questionCount: 1, topicsSummary: "Redis", resumeTitle: "R", profileID: "p1", providerName: "OpenAI", modelName: "m", systemPrompt: "sp", messages: [turn], active: false, companyName: "C", jobDescriptionID: "jd1", jobDescription: "jd", resultSummary: sum, source: .inApp)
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
        try assertClassified(ExternalInterviewDraftContext(companyName: "c", role: "r", round: "1", questionCount: 5, topicsSummary: "t", resumeTitle: "rt", jobDescriptionID: "j1", jobDescription: "jd", copiedAt: "2026-12-14T00:00:00Z"), entity: "ExternalInterviewDraftContext", rules: rules)

        let jdMatch = InterviewJDQuestionMatch(score: 95, requirement: "Redis", reason: "高相关")
        try assertClassified(jdMatch, entity: "JDQuestionMatch", rules: rules)
        let memAllowed = try #require(rules["InterviewMemorization"], "Missing entity InterviewMemorization")
        for key in ["record_version", "memorization_id", "day", "created_at", "source_mode", "title", "role", "jd_id", "jd_title", "jd_summary", "jd_requirements", "jd_gaps", "jd_matches", "projects", "experiences", "sections", "total", "max_total", "candidate_count", "review_limit", "fresh", "ratio", "plan_id", "reviews", "questions"] {
            #expect(memAllowed[key] != nil, "Unclassified InterviewMemorization.\(key) — add to field_manifest.json")
        }
    }
}
