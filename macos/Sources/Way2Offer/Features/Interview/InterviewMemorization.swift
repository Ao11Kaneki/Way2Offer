import Foundation
import AppKit

/// A reading selection has no answers, grades or effect on interview scheduling.
struct InterviewMemorization: Identifiable, Sendable {
    let raw: InterviewRecord
    var id: String { raw.text("memorization_id", raw.text("day")) }
    var day: String { raw.text("day") }
    var createdAt: String { raw.text("created_at") }
    var questions: [InterviewQuestion] { raw.records("questions").map { InterviewQuestion(raw: $0) } }
    var reviews: Set<String> { Set(raw.strings("reviews")) }
}

extension InterviewStore {
    func hasDailyMemorization(on date: Date = Date()) -> Bool {
        let day = InterviewClock.day(date)
        return memorizationLists.contains { $0.day == day } || sessions.contains { !$0.active && !$0.isDailyQuiz && InterviewDocuments.sessionDay($0) == day && !$0.events.isEmpty }
    }

    /// Background repeat requests reuse the daily selection; setup can explicitly replace it.
    func generateDailyMemorization(role: String, projects: [String], experiences: [String]? = nil, sections: [String], total: Int,
                                  reviews: Int, fresh: Int? = nil, ratio: Double? = nil,
                                  plan: InterviewPlan? = nil, date: Date = Date()) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        try reload()
        let day = InterviewClock.day(date)
        do {
            guard !sections.isEmpty, !sections.contains("项目") || !projects.isEmpty else {
                throw InterviewError.message("请选择分区；包含项目题时请至少选择一个项目。")
            }
            guard !sections.contains("实习/正职") || (experiences ?? self.experiences.map { $0.text("id") }).isEmpty == false else {
                throw InterviewError.message("包含实习/正职题时请至少选择一段经历。")
            }
            guard (1...100).contains(total), (0...200).contains(reviews), fresh.map({ (0...100).contains($0) }) ?? true,
                  ratio.map({ $0.isFinite && (0...1).contains($0) }) ?? true else {
                throw InterviewError.message("题量或项目占比不正确。")
            }
            let askedBefore = Set(memorizationLists.flatMap { $0.questions.map(\.id) })
                .union(sessions.filter { !$0.active }.flatMap { $0.events.map(\.questionID) })
            let selection = plan ?? engine.makePlan(role: role, projects: projects, experiences: experiences, sections: sections, date: date,
                                                   total: total, reviews: fresh == nil ? min(total, reviews) : reviews,
                                                   newCount: fresh, ratio: ratio, avoid: askedBefore, includeAlgorithms: true, allowRecycle: true)
            try engine.validate(selection, projects: projects, experiences: experiences, sections: sections, includeAlgorithms: true)
            let lookup = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let recordID = InterviewClock.identifier()
            var raw: InterviewRecord = ["record_version": .number(1), "memorization_id": .string(recordID), "day": .string(day),
                "created_at": .string(InterviewClock.timestamp()), "role": .string(role),
                "projects": .strings(projects), "sections": .strings(sections),
                "total": .number(Double(total)), "review_limit": .number(Double(reviews)),
                "fresh": fresh.map { .number(Double($0)) } ?? .null,
                "ratio": ratio.map { .number($0) } ?? .null,
                "plan_id": .string(plan?.id ?? ""),
                "reviews": .strings(selection.items.filter { selection.reviews.contains($0) }),
                "questions": .array(selection.items.compactMap { lookup[$0].map { .object($0.raw) } })]
            if let experiences { raw["experiences"] = .strings(experiences) }
            let list = InterviewMemorization(raw: raw)
            try saveMemorization(list)
            try exportMemorizeDoc(for: list)
        }
        selectedMemorizationDay = memorizationLists.first(where: { $0.day == day })?.id
        scheduleSync(message: "背诵记录已生成到复盘，并保存到背诵清单目录。")
    }

    func dailyMemorizationQuestions(on date: Date = Date()) -> [InterviewQuestion] {
        InterviewDocuments.dailyQuestions(day: InterviewClock.day(date), sessions: sessions, questions: questions, lists: memorizationLists)
    }

    /// Newest sitting document of the day (each sitting exports as its own file).
    func dailyMemorizationURL(on date: Date = Date()) -> URL? {
        let day = InterviewClock.day(date)
        func finishedAt(_ s: InterviewSession) -> String { s.raw.text("finished_at").isEmpty ? s.raw.text("created_at") : s.raw.text("finished_at") }
        let newestSession = sessions.filter { !$0.active && !$0.isDailyQuiz && InterviewDocuments.sessionDay($0) == day }
            .max { finishedAt($0) < finishedAt($1) }
        let newestList = memorizationLists.filter { $0.day == day }.max { $0.createdAt < $1.createdAt }
        guard let folder = outputFolder ?? localOutputFolder else { return nil }
        switch (newestSession, newestList) {
        case let (s?, l?):
            let name = finishedAt(s) > l.createdAt ? memorizeDocName(for: s) : memorizeDocName(for: l)
            return folder.appendingPathComponent("\(InterviewBankExport.listsDirectory)/\(name)")
        case let (s?, nil): return folder.appendingPathComponent("\(InterviewBankExport.listsDirectory)/\(memorizeDocName(for: s))")
        case let (nil, l?): return folder.appendingPathComponent("\(InterviewBankExport.listsDirectory)/\(memorizeDocName(for: l))")
        default: return nil
        }
    }

    func revealDailyMemorization(on date: Date = Date()) {
        perform {
            try exportDailyMemorize(day: InterviewClock.day(date))
            if let file = dailyMemorizationURL(on: date) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
    }
}
