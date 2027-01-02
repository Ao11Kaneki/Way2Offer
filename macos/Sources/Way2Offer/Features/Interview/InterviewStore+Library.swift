import Foundation
import AppKit

enum InterviewProjectBootstrapMode: String, CaseIterable, Sendable {
    case docsAndBank
    case bankOnly
    case docsOnly

    var title: String {
        switch self {
        case .docsAndBank: "文档 + 题库"
        case .bankOnly: "仅题库"
        case .docsOnly: "仅文档"
        }
    }
}

extension InterviewStore {
    var bankGroups: [InterviewBankGroup] { cachedBankGroups }
    var memorizationBank: [InterviewQuestion] { cachedMemorizationBank }
    func bankQuestions(in group: InterviewBankGroup) -> [InterviewQuestion] {
        InterviewBankCatalog.ranked(
            questions.filter { InterviewBankCatalog.group($0, projects: projects, experiences: experiences, catalog: topicCatalog) == group },
            customOrder: questionOrder[group.id] ?? [],
            pinnedIDs: pinnedQuestionIDs
        )
    }
    func editableBank() throws -> (InterviewRepository, InterviewRecord) {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        guard !hasPendingExternalExport(in: repo) else { throw InterviewError.message("Agent 尚有待核验变更，请完成 finalize 后再编辑题库。") }
        let bank = try repo.read(AppStoragePaths.interviewBankPath)
        try InterviewLibrary.validate(bank)
        return (repo, bank)
    }
    func saveBank(_ bank: InterviewRecord, reason: InterviewBackupManager.Reason, repository repo: InterviewRepository) throws {
        try InterviewLibrary.validate(bank)
        try repo.write(bank, path: AppStoragePaths.interviewBankPath, beforeReplace: { existing, _ in
            guard let existing else { return }
            _ = try InterviewBackupManager.backupBytes(existing, root: repo.root, reason: reason)
        })
    }
    func setMemorizationBank(_ ids: Set<String>, included: Bool) throws {
        let (repo, original) = try editableBank()
        let lookup = Dictionary(uniqueKeysWithValues: original.records("questions").map { ($0.text("id"), $0) })
        guard !ids.isEmpty, ids.allSatisfy({ id in lookup[id] != nil && lookup[id] == questions.first { $0.id == id }?.raw }) else { throw InterviewError.message("题库已变化，请刷新后重新选择。") }
        var selected = Set(original.strings("memorization_bank_ids"))
        if included { selected.formUnion(ids) } else { selected.subtract(ids) }
        if selected == Set(original.strings("memorization_bank_ids")) { return }
        var bank = original; bank["memorization_bank_ids"] = .strings(selected.sorted())
        try saveBank(bank, reason: .memorization, repository: repo)
        applyLightweightBankMutation(
            bank: bank,
            repo: repo,
            message: included ? "已加入背诵题库，分类目录已更新。" : "已从背诵题库移出，原题仍保留。",
            recomputeMemorization: true
        )
    }
    @discardableResult
    func createQuestion(draft: InterviewQuestionDraft, addToMemorization: Bool = false) throws -> String {
        let (repo, original) = try editableBank()
        var records = original.records("questions")
        let projects = original.records("projects")
        let experiences = original.records("experiences")
        let catalog = InterviewBankCatalog.catalog(in: original)
        var card = try draft.newRecord(projects: projects, experiences: experiences, catalog: catalog)
        let normalizedTitle = InterviewImportIndex.normalized(card.text("title"))
        let projectID = card.text("project_id")
        let experienceID = card.text("experience_id")
        if records.contains(where: { old in
            old.text("status").lowercased() != "deprecated" &&
            old.text("section") == card.text("section") &&
            old.text("project_id") == projectID &&
            old.text("experience_id") == experienceID &&
            InterviewImportIndex.normalized(old.text("title")) == normalizedTitle
        }) {
            throw InterviewError.message("已存在相同标题的题目，请直接编辑原题或修改标题。")
        }
        let id = try InterviewImport.allocateID(for: &card, bank: original, cards: records)
        card["id"] = .string(id)
        records.append(card)
        var bank = original
        bank["questions"] = .array(records.map(InterviewValue.object))
        if addToMemorization {
            var mem = Set(bank.strings("memorization_bank_ids"))
            mem.insert(id)
            bank["memorization_bank_ids"] = .strings(mem.sorted())
        }
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: addToMemorization ? "新题 \(id) 已创建并加入背诵题库。" : "新题 \(id) 已创建。")
        return id
    }
    func updateQuestion(_ originalQuestion: InterviewQuestion, draft: InterviewQuestionDraft) throws {
        let (repo, original) = try editableBank()
        var records = original.records("questions")
        guard let index = records.firstIndex(where: { $0.text("id") == originalQuestion.id }), records[index] == originalQuestion.raw else { throw InterviewError.message("题目已被修改，请刷新后重新编辑；当前草稿仍保留。") }
        guard !sessions.contains(where: { $0.active && ($0.events.contains { $0.questionID == originalQuestion.id } || $0.plan?.items.contains(originalQuestion.id) == true) }) else { throw InterviewError.message("这道题正在面试中使用，请结束本场后编辑。") }
        records[index] = try draft.record(from: originalQuestion, projects: original.records("projects"), experiences: original.records("experiences"), catalog: InterviewBankCatalog.catalog(in: original))
        if records[index] == originalQuestion.raw { return }
        var bank = original; bank["questions"] = .array(records.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "题目已保存，关联题库与背诵题库已更新。")
    }
    static func retargetedTopic(from currentTopic: String, toBaseTopic targetBase: String) -> String {
        let base = targetBase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return currentTopic }
        let parts = currentTopic.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return base }
        let suffix = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !suffix.isEmpty, InterviewBankCatalog.topicKey(suffix) != InterviewBankCatalog.topicKey(base) else { return base }
        return "\(base)/\(suffix)"
    }
    func moveQuestionClassification(
        _ originalQuestion: InterviewQuestion,
        toTopic targetTopic: String? = nil,
        toProject targetProjectID: String? = nil,
        toExperience targetExperienceID: String? = nil
    ) throws {
        let (repo, original) = try editableBank()
        var records = original.records("questions")
        guard let index = records.firstIndex(where: { $0.text("id") == originalQuestion.id }),
              records[index] == originalQuestion.raw else {
            throw InterviewError.message("题目已被修改，请刷新后再移动。")
        }
        guard !sessions.contains(where: { $0.active && ($0.events.contains { $0.questionID == originalQuestion.id } || $0.plan?.items.contains(originalQuestion.id) == true) }) else {
            throw InterviewError.message("这道题正在面试中使用，请结束本场后再移动分类。")
        }
        var record = records[index]
        let destinationLabel: String
        if let targetTopic {
            guard originalQuestion.section == "八股" else { throw InterviewError.message("仅八股题支持快捷移动技术主题。") }
            let catalog = InterviewBankCatalog.catalog(in: original)
            let wantedKey = InterviewBankCatalog.topicKey(targetTopic)
            guard let match = catalog.first(where: { $0.value.contains(where: { InterviewBankCatalog.topicKey($0) == wantedKey }) }),
                  let canonicalTopic = match.value.first(where: { InterviewBankCatalog.topicKey($0) == wantedKey }) else {
                throw InterviewError.message("目标技术主题不存在，请刷新分类后重试。")
            }
            let resolved = Self.retargetedTopic(from: originalQuestion.topic, toBaseTopic: canonicalTopic)
            if record.text("topic") == resolved { return }
            record["topic"] = .string(resolved)
            destinationLabel = "\(match.key) / \(canonicalTopic)"
        } else if let targetProjectID {
            guard originalQuestion.section == "项目" else { throw InterviewError.message("仅项目题支持快捷切换所属项目。") }
            guard let project = original.records("projects").first(where: { $0.text("id") == targetProjectID }) else {
                throw InterviewError.message("目标项目不存在，请刷新后重试。")
            }
            if record.text("project_id") == targetProjectID { return }
            record["project_id"] = .string(targetProjectID)
            record.removeValue(forKey: "interview_rank")
            record.removeValue(forKey: "display_number")
            destinationLabel = project.text("name", targetProjectID)
        } else if let targetExperienceID {
            guard originalQuestion.section == "实习/正职" else { throw InterviewError.message("仅实习/正职题支持快捷切换所属经历。") }
            guard let exp = original.records("experiences").first(where: { $0.text("id") == targetExperienceID }) else {
                throw InterviewError.message("目标经历不存在，请刷新后重试。")
            }
            if record.text("experience_id") == targetExperienceID { return }
            record["experience_id"] = .string(targetExperienceID)
            record.removeValue(forKey: "interview_rank")
            record.removeValue(forKey: "display_number")
            destinationLabel = exp.text("name", targetExperienceID)
        } else {
            return
        }
        records[index] = record
        var bank = original
        bank["questions"] = .array(records.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已移至「\(destinationLabel)」。")
    }
    func moveGroup(_ group: InterviewBankGroup, direction: Int, within sectionGroups: [InterviewBankGroup]) throws {
        var ids = sectionGroups.map(\.id)
        guard let idx = ids.firstIndex(of: group.id) else { return }
        let target = idx + direction
        guard ids.indices.contains(target) else { return }
        ids.swapAt(idx, target)
        try saveGroupOrder(ids)
    }
    func saveGroupOrder(_ orderedIDs: [String]) throws {
        let (repo, original) = try editableBank()
        let sectionSet = Set(orderedIDs)
        var merged = InterviewBankCatalog.groupOrder(in: original).filter { !sectionSet.contains($0) }
        merged.append(contentsOf: orderedIDs)
        var bank = original
        bank["group_order"] = .strings(merged)
        if bank == original { return }
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "分类顺序已更新。")
    }
    func resetGroupOrder() throws {
        let (repo, original) = try editableBank()
        guard original["group_order"] != nil else { return }
        var bank = original
        bank.removeValue(forKey: "group_order")
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已恢复默认分类顺序。")
    }
    func saveQuestionOrder(_ orderedIDs: [String], in group: InterviewBankGroup) throws {
        let (repo, original) = try editableBank()
        var orderMap = InterviewBankCatalog.questionOrder(in: original)
        if orderMap[group.id] == orderedIDs { return }
        orderMap[group.id] = orderedIDs
        var bank = original
        bank["question_order"] = .object(orderMap.mapValues(InterviewValue.strings))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "「\(group.title)」题目顺序已更新。")
    }
    func resetQuestionOrder(in group: InterviewBankGroup) throws {
        let (repo, original) = try editableBank()
        var orderMap = InterviewBankCatalog.questionOrder(in: original)
        guard orderMap.removeValue(forKey: group.id) != nil else { return }
        var bank = original
        if orderMap.isEmpty { bank.removeValue(forKey: "question_order") }
        else { bank["question_order"] = .object(orderMap.mapValues(InterviewValue.strings)) }
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已恢复「\(group.title)」默认题目顺序。")
    }
    func togglePinned(_ question: InterviewQuestion) throws {
        try setQuestionPinned(question, pinned: !pinnedQuestionIDSet.contains(question.id))
    }
    func setQuestionPinned(_ question: InterviewQuestion, pinned: Bool) throws {
        let (repo, original) = try editableBank()
        let knownIDs = Set(original.records("questions").map { $0.text("id") })
        var next = InterviewBankCatalog.pinnedQuestionIDs(in: original).filter { knownIDs.contains($0) && $0 != question.id }
        if pinned {
            guard knownIDs.contains(question.id) else { throw InterviewError.message("题目不存在，请刷新后重试。") }
            next.insert(question.id, at: 0)
        }
        var bank = original
        if next.isEmpty { bank.removeValue(forKey: "pinned_question_ids") }
        else { bank["pinned_question_ids"] = .strings(next) }
        if bank == original { return }
        try saveBank(bank, reason: .edit, repository: repo)
        applyLightweightBankMutation(
            bank: bank,
            repo: repo,
            message: pinned ? "已置顶题目。" : "已取消置顶。",
            recomputeOrder: true
        )
    }
    func reorderPinnedQuestions(_ orderedSubsetIDs: [String]) throws {
        let (repo, original) = try editableBank()
        let knownIDs = Set(original.records("questions").map { $0.text("id") })
        let current = InterviewBankCatalog.pinnedQuestionIDs(in: original).filter { knownIDs.contains($0) }
        let validSubset = orderedSubsetIDs.filter { knownIDs.contains($0) }
        let next = InterviewBankCatalog.reorderSubset(validSubset, in: current)
        guard next != current else { return }
        var bank = original
        bank["pinned_question_ids"] = .strings(next)
        try saveBank(bank, reason: .edit, repository: repo)
        applyLightweightBankMutation(bank: bank, repo: repo, message: "置顶顺序已更新。", recomputeOrder: true)
    }
    func toggleStarred(_ question: InterviewQuestion) throws {
        try setQuestionStarred(question, starred: !starredQuestionIDs.contains(question.id))
    }
    func setQuestionStarred(_ question: InterviewQuestion, starred: Bool) throws {
        let (repo, original) = try editableBank()
        let knownIDs = Set(original.records("questions").map { $0.text("id") })
        var next = InterviewBankCatalog.starredQuestionIDs(in: original).filter { knownIDs.contains($0) }
        if starred {
            guard knownIDs.contains(question.id) else { throw InterviewError.message("题目不存在，请刷新后重试。") }
            next.insert(question.id)
        } else {
            next.remove(question.id)
        }
        var bank = original
        if next.isEmpty { bank.removeValue(forKey: "starred_question_ids") }
        else { bank["starred_question_ids"] = .strings(next.sorted()) }
        if bank == original { return }
        try saveBank(bank, reason: .edit, repository: repo)
        applyLightweightBankMutation(bank: bank, repo: repo, message: starred ? "已标记题目。" : "已取消标记。")
    }
    static func reconcilePersonalSeenIn(for sourceName: String, in bank: inout InterviewRecord) {
        let cleanSource = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSource.isEmpty else { return }
        var linkedIDs = Set<String>()
        var linkedFollowupsByQID: [String: Set<String>] = [:]
        for iv in bank.records("personal_interviews") {
            let pi = PersonalInterview(raw: iv)
            guard pi.sourceName == cleanSource else { continue }
            for entry in pi.items {
                for qid in entry.linkedQuestionIDs where !qid.isEmpty {
                    linkedIDs.insert(qid)
                }
                for fref in entry.linkedFollowups where !fref.questionID.isEmpty && !fref.q.isEmpty {
                    linkedIDs.insert(fref.questionID)
                    linkedFollowupsByQID[fref.questionID, default: []].insert(fref.q.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                }
            }
        }
        var records = bank.records("questions")
        for i in records.indices {
            let q = InterviewQuestion(raw: records[i])
            if q.isAlgorithm { continue }
            let pSeen = records[i].strings("personal_seen_in")
            let hadPersonal = pSeen.contains(cleanSource)
            if linkedIDs.contains(q.id) {
                if !hadPersonal {
                    records[i]["personal_seen_in"] = .strings(pSeen + [cleanSource])
                }
                let seen = records[i].strings("seen_in")
                if !seen.contains(cleanSource) {
                    records[i]["seen_in"] = .strings(seen + [cleanSource])
                }
            } else if hadPersonal {
                let nextP = pSeen.filter { $0 != cleanSource }
                if nextP.isEmpty { records[i].removeValue(forKey: "personal_seen_in") }
                else { records[i]["personal_seen_in"] = .strings(nextP) }
                let nextSeen = records[i].strings("seen_in").filter { $0 != cleanSource }
                records[i]["seen_in"] = .strings(nextSeen)
            }
            if let fList = records[i]["followups"]?.list, !fList.isEmpty {
                let hitQs = linkedFollowupsByQID[q.id] ?? []
                var mutatedFollowups = false
                let nextFollowups: [InterviewValue] = fList.map { val in
                    var obj = val.object
                    let fq = val.text.isEmpty ? obj.text("q") : val.text
                    guard !fq.isEmpty else { return val }
                    let normQ = fq.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let fpSeen = obj.strings("personal_seen_in")
                    let fHad = fpSeen.contains(cleanSource)
                    if hitQs.contains(normQ) {
                        if !fHad {
                            obj["personal_seen_in"] = .strings(fpSeen + [cleanSource])
                            mutatedFollowups = true
                        }
                        let fSeen = obj.strings("seen_in")
                        if !fSeen.contains(cleanSource) {
                            obj["seen_in"] = .strings(fSeen + [cleanSource])
                            mutatedFollowups = true
                        }
                        return .object(obj)
                    } else if fHad {
                        mutatedFollowups = true
                        let nextFP = fpSeen.filter { $0 != cleanSource }
                        if nextFP.isEmpty { obj.removeValue(forKey: "personal_seen_in") }
                        else { obj["personal_seen_in"] = .strings(nextFP) }
                        let nextFS = obj.strings("seen_in").filter { $0 != cleanSource }
                        if nextFS.isEmpty { obj.removeValue(forKey: "seen_in") }
                        else { obj["seen_in"] = .strings(nextFS) }
                        return .object(obj)
                    }
                    return val
                }
                if mutatedFollowups {
                    records[i]["followups"] = .array(nextFollowups)
                }
            }
        }
        bank["questions"] = .array(records.map(InterviewValue.object))
    }

    @discardableResult
    func createPersonalInterview(
        company: String,
        role: String,
        round: String,
        date: String,
        result: String,
        notes: String,
        rawText: String,
        items: [PersonalInterviewItem],
        projectReviewStatus: String = "confirmed",
        jdID: String = "",
        previousInterviewID: String = "",
        category: String = ""
    ) throws -> PersonalInterview {
        let cleanItems = items.compactMap { item -> PersonalInterviewItem? in
            let rq = item.rawQuestion.importTrimmed
            guard !rq.isEmpty else { return nil }
            var copy = item
            copy.rawQuestion = rq
            var dedupFups: [PersonalInterviewFollowup] = []
            var seenQ: Set<String> = []
            for f in item.followups {
                let cq = f.q.importTrimmed
                if !cq.isEmpty && seenQ.insert(cq).inserted {
                    dedupFups.append(PersonalInterviewFollowup(q: cq, a: f.a.importTrimmed))
                }
            }
            copy.followups = dedupFups
            copy.note = item.note.importTrimmed
            return copy
        }
        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRawText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanItems.isEmpty || !cleanRawText.isEmpty || !cleanNotes.isEmpty else {
            throw InterviewError.message("请填写原始面经原文、整体复盘笔记，或至少保留一道题目。")
        }
        let (repo, bankOriginal) = try editableBank()
        let qByID = Dictionary(uniqueKeysWithValues: bankOriginal.records("questions").map { ($0.text("id"), InterviewQuestion(raw: $0)) })
        let validatedItems = cleanItems.map { item -> PersonalInterviewItem in
            var copy = item
            var pSet = Set(item.projectIDs)
            var eSet = Set(item.experienceIDs)
            var validLinks: [String] = []
            for qid in item.linkedQuestionIDs {
                guard let q = qByID[qid] else { continue }
                if q.section == "项目" && !q.project.isEmpty { pSet.insert(q.project) }
                if q.section == "实习/正职" && !q.experience.isEmpty { eSet.insert(q.experience) }
                if !validLinks.contains(qid) { validLinks.append(qid) }
            }
            copy.linkedQuestionIDs = validLinks
            copy.questionID = validLinks.first ?? ""
            copy.projectIDs = storeOrderedIDs(pSet, from: bankOriginal.records("projects"))
            copy.experienceIDs = storeOrderedIDs(eSet, from: bankOriginal.records("experiences"))
            return copy
        }
        let cleanCompany = company.importTrimmed
        let cleanRole = role.importTrimmed
        let cleanRound = round.importTrimmed
        let cleanDate = date.importTrimmed
        let cleanResult = result.importTrimmed.isEmpty ? "待结果" : result.importTrimmed
        let titleBits = [cleanDate, cleanCompany, cleanRound].filter { !$0.isEmpty }
        var sourceName = titleBits.isEmpty ? "个人面经 \(InterviewClock.day())" : titleBits.joined(separator: " ")
        var interviews = bankOriginal.records("personal_interviews")
        let existingSources = Set(interviews.map { PersonalInterview(raw: $0).sourceName })
        if existingSources.contains(sourceName) {
            sourceName += " (\(String(InterviewClock.identifier().suffix(4))))"
        }
        let allProjectIDs = storeOrderedIDs(Set(validatedItems.flatMap(\.projectIDs)), from: bankOriginal.records("projects"))
        let allExperienceIDs = storeOrderedIDs(Set(validatedItems.flatMap(\.experienceIDs)), from: bankOriginal.records("experiences"))
        let cleanPrevID = previousInterviewID.importTrimmed
        var resolvedJDID = jdID.importTrimmed
        var resolvedCategory = category.importTrimmed
        if !cleanPrevID.isEmpty {
            let parsedExisting = interviews.map(PersonalInterview.init(raw:))
            guard let parent = parsedExisting.first(where: { $0.id == cleanPrevID }) else {
                throw InterviewError.message("所选上一轮面试不存在。")
            }
            if resolvedJDID.isEmpty && !parent.jdID.isEmpty {
                resolvedJDID = parent.jdID
            }
            if resolvedCategory.isEmpty && !parent.category.isEmpty {
                resolvedCategory = parent.category
            }
        }
        let newID = "PI-" + InterviewClock.identifier()
        let record: InterviewRecord = [
            "id": .string(newID),
            "source_name": .string(sourceName),
            "company": .string(cleanCompany),
            "role": .string(cleanRole),
            "round": .string(cleanRound),
            "date": .string(cleanDate),
            "category": .string(resolvedCategory),
            "result": .string(cleanResult),
            "jd_id": .string(resolvedJDID),
            "previous_interview_id": .string(cleanPrevID),
            "project_ids": .strings(allProjectIDs),
            "experience_ids": .strings(allExperienceIDs),
            "project_review_status": .string(projectReviewStatus == "pending" ? "pending" : "confirmed"),
            "notes": .string(notes.trimmingCharacters(in: .whitespacesAndNewlines)),
            "raw_text": .string(rawText.trimmingCharacters(in: .whitespacesAndNewlines)),
            "created_at": .string(InterviewClock.timestamp()),
            "items": .array(validatedItems.map { .object($0.record) })
        ]
        interviews.append(record)
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        Self.ensurePersonalCategoryRegistered(resolvedCategory, in: &bank)
        Self.reconcilePersonalSeenIn(for: sourceName, in: &bank)
        try saveBank(bank, reason: .edit, repository: repo)
        let linkedCount = Set(validatedItems.flatMap(\.linkedQuestionIDs)).count
        let toast = validatedItems.isEmpty
            ? "已保存个人面经记录。"
            : "已导入个人面经（保留 \(validatedItems.count) 题，关联知识库 \(linkedCount) 题）。"
        bankDidChange(message: toast)
        return PersonalInterview(raw: record)
    }

    private func storeOrderedIDs(_ set: Set<String>, from records: [InterviewRecord]) -> [String] {
        records.map { $0.text("id") }.filter { set.contains($0) }
    }

    func updatePersonalInterviewItems(
        _ original: PersonalInterview,
        items: [PersonalInterviewItem],
        projectReviewStatus: String? = nil
    ) throws {
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        guard let index = interviews.firstIndex(where: { PersonalInterview(raw: $0).id == original.id }),
              interviews[index] == original.raw else {
            throw InterviewError.message("个人面经已被修改，请刷新后重试。")
        }
        let qByID = Dictionary(uniqueKeysWithValues: bankOriginal.records("questions").map { ($0.text("id"), InterviewQuestion(raw: $0)) })
        let validatedItems = items.compactMap { item -> PersonalInterviewItem? in
            let rq = item.rawQuestion.importTrimmed
            guard !rq.isEmpty else { return nil }
            var copy = item
            copy.rawQuestion = rq
            var dedupFups: [PersonalInterviewFollowup] = []
            var seenQ: Set<String> = []
            for f in item.followups {
                let cq = f.q.importTrimmed
                if !cq.isEmpty && seenQ.insert(cq).inserted {
                    dedupFups.append(PersonalInterviewFollowup(q: cq, a: f.a.importTrimmed))
                }
            }
            copy.followups = dedupFups
            copy.note = item.note.importTrimmed
            var pSet = Set(item.projectIDs)
            var eSet = Set(item.experienceIDs)
            var validLinks: [String] = []
            for qid in item.linkedQuestionIDs {
                guard let q = qByID[qid] else { continue }
                if q.section == "项目" && !q.project.isEmpty { pSet.insert(q.project) }
                if q.section == "实习/正职" && !q.experience.isEmpty { eSet.insert(q.experience) }
                if !validLinks.contains(qid) { validLinks.append(qid) }
            }
            copy.linkedQuestionIDs = validLinks
            copy.questionID = validLinks.first ?? ""
            copy.projectIDs = storeOrderedIDs(pSet, from: bankOriginal.records("projects"))
            copy.experienceIDs = storeOrderedIDs(eSet, from: bankOriginal.records("experiences"))
            return copy
        }
        var updated = interviews[index]
        updated["items"] = .array(validatedItems.map { .object($0.record) })
        updated["project_ids"] = .strings(storeOrderedIDs(Set(validatedItems.flatMap(\.projectIDs)), from: bankOriginal.records("projects")))
        updated["experience_ids"] = .strings(storeOrderedIDs(Set(validatedItems.flatMap(\.experienceIDs)), from: bankOriginal.records("experiences")))
        if let status = projectReviewStatus {
            updated["project_review_status"] = .string(status == "pending" ? "pending" : "confirmed")
        }
        interviews[index] = updated
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        Self.reconcilePersonalSeenIn(for: original.sourceName, in: &bank)
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已更新个人面经题目关联与项目标记。")
    }

    func updatePersonalInterview(_ original: PersonalInterview, company: String, role: String, round: String, date: String, result: String, notes: String, rawText: String? = nil, jdID: String? = nil, previousInterviewID: String? = nil, category: String? = nil) throws {
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        guard let index = interviews.firstIndex(where: { PersonalInterview(raw: $0).id == original.id }),
              interviews[index] == original.raw else {
            throw InterviewError.message("个人面经已被修改，请刷新后重试。")
        }
        var updated = interviews[index]
        updated["company"] = .string(company.importTrimmed)
        updated["role"] = .string(role.importTrimmed)
        updated["round"] = .string(round.importTrimmed)
        updated["date"] = .string(date.importTrimmed)
        if let category {
            updated["category"] = .string(category.importTrimmed)
        }
        updated["result"] = .string(result.importTrimmed.isEmpty ? "待结果" : result.importTrimmed)
        updated["notes"] = .string(notes.trimmingCharacters(in: .whitespacesAndNewlines))
        if let rawText {
            updated["raw_text"] = .string(rawText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let jdID {
            updated["jd_id"] = .string(jdID.importTrimmed)
        }
        if let previousInterviewID {
            let cleanPrev = previousInterviewID.importTrimmed
            if !cleanPrev.isEmpty {
                let parsed = interviews.map(PersonalInterview.init(raw:))
                guard let parent = parsed.first(where: { $0.id == cleanPrev }) else {
                    throw InterviewError.message("所选上一轮面试不存在。")
                }
                if PersonalInterview.wouldCreateCycle(selfID: original.id, previousID: cleanPrev, in: parsed) {
                    throw InterviewError.message("不能形成循环串联，请选择更早的面试轮次。")
                }
                if jdID == nil && updated.text("jd_id").isEmpty && !parent.jdID.isEmpty {
                    updated["jd_id"] = .string(parent.jdID)
                }
            }
            updated["previous_interview_id"] = .string(cleanPrev)
        }
        if updated == interviews[index] { return }
        interviews[index] = updated
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        if let category {
            Self.ensurePersonalCategoryRegistered(category.importTrimmed, in: &bank)
        }
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "个人面经复盘已保存。")
    }

    func updatePersonalInterviewCategory(_ original: PersonalInterview, category: String) throws {
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        guard let index = interviews.firstIndex(where: { PersonalInterview(raw: $0).id == original.id }),
              interviews[index] == original.raw else {
            throw InterviewError.message("个人面经已被修改，请刷新后重试。")
        }
        var updated = interviews[index]
        let cleanCat = category.importTrimmed
        updated["category"] = .string(cleanCat)
        if updated == interviews[index] { return }
        interviews[index] = updated
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        Self.ensurePersonalCategoryRegistered(cleanCat, in: &bank)
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: cleanCat.isEmpty ? "已移出分类。" : "已归入分类「\(cleanCat)」。")
    }

    func addPersonalInterviewCategory(_ name: String) throws {
        let clean = name.importTrimmed
        guard !clean.isEmpty else { throw InterviewError.message("分类名称不能为空。") }
        let (repo, bankOriginal) = try editableBank()
        let parsed = bankOriginal.records("personal_interviews").map(PersonalInterview.init(raw:))
        var cats = PersonalInterview.resolvedCategories(in: bankOriginal, interviews: parsed)
        if cats.contains(clean) { throw InterviewError.message("分类「\(clean)」已存在。") }
        cats.append(clean)
        var bank = bankOriginal
        bank["personal_interview_categories"] = .strings(cats)
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已新建分类「\(clean)」。")
    }

    func renamePersonalInterviewCategory(from oldName: String, to newName: String) throws {
        let from = oldName.importTrimmed
        let to = newName.importTrimmed
        guard !from.isEmpty, !to.isEmpty else { throw InterviewError.message("分类名称不能为空。") }
        if from == to { return }
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        let parsed = interviews.map(PersonalInterview.init(raw:))
        let existing = PersonalInterview.resolvedCategories(in: bankOriginal, interviews: parsed)
        var nextCats: [String] = []
        for c in existing {
            let mapped = (c == from) ? to : c
            if !nextCats.contains(mapped) { nextCats.append(mapped) }
        }
        if !nextCats.contains(to) { nextCats.append(to) }
        for i in interviews.indices where interviews[i].text("category").importTrimmed == from {
            interviews[i]["category"] = .string(to)
        }
        var bank = bankOriginal
        bank["personal_interview_categories"] = .strings(nextCats)
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已将分类「\(from)」重命名为「\(to)」。")
    }

    func deletePersonalInterviewCategory(_ name: String) throws {
        let target = name.importTrimmed
        guard !target.isEmpty else { return }
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        let parsed = interviews.map(PersonalInterview.init(raw:))
        let nextCats = PersonalInterview.resolvedCategories(in: bankOriginal, interviews: parsed).filter { $0 != target }
        for i in interviews.indices where interviews[i].text("category").importTrimmed == target {
            interviews[i]["category"] = .string("")
        }
        var bank = bankOriginal
        bank["personal_interview_categories"] = .strings(nextCats)
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已删除分类「\(target)」，原分类下的面经已保留为未分类。")
    }

    private static func ensurePersonalCategoryRegistered(_ category: String, in bank: inout InterviewRecord) {
        let clean = category.importTrimmed
        guard !clean.isEmpty else { return }
        let parsed = bank.records("personal_interviews").map(PersonalInterview.init(raw:))
        var cats = PersonalInterview.resolvedCategories(in: bank, interviews: parsed)
        if !cats.contains(clean) {
            cats.append(clean)
            bank["personal_interview_categories"] = .strings(cats)
        } else if bank["personal_interview_categories"] == nil {
            bank["personal_interview_categories"] = .strings(cats)
        }
    }

    func updatePersonalInterviewJD(_ original: PersonalInterview, jdID: String) throws {
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        guard let index = interviews.firstIndex(where: { PersonalInterview(raw: $0).id == original.id }),
              interviews[index] == original.raw else {
            throw InterviewError.message("个人面经已被修改，请刷新后重试。")
        }
        var updated = interviews[index]
        let cleanJD = jdID.importTrimmed
        updated["jd_id"] = .string(cleanJD)
        if updated == interviews[index] { return }
        interviews[index] = updated
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: cleanJD.isEmpty ? "已取消关联岗位 JD。" : "已更新关联岗位 JD。")
    }

    func updatePersonalInterviewLink(_ original: PersonalInterview, previousInterviewID: String) throws {
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        guard let index = interviews.firstIndex(where: { PersonalInterview(raw: $0).id == original.id }),
              interviews[index] == original.raw else {
            throw InterviewError.message("个人面经已被修改，请刷新后重试。")
        }
        var updated = interviews[index]
        let cleanPrev = previousInterviewID.importTrimmed
        if !cleanPrev.isEmpty {
            let parsed = interviews.map(PersonalInterview.init(raw:))
            guard let parent = parsed.first(where: { $0.id == cleanPrev }) else {
                throw InterviewError.message("所选上一轮面试不存在。")
            }
            if PersonalInterview.wouldCreateCycle(selfID: original.id, previousID: cleanPrev, in: parsed) {
                throw InterviewError.message("不能形成循环串联，请选择更早的面试轮次。")
            }
            if updated.text("jd_id").isEmpty && !parent.jdID.isEmpty {
                updated["jd_id"] = .string(parent.jdID)
            }
        }
        updated["previous_interview_id"] = .string(cleanPrev)
        if updated == interviews[index] { return }
        interviews[index] = updated
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: cleanPrev.isEmpty ? "已取消上一轮面试串联。" : "已串联上一轮面试。")
    }

    func deletePersonalInterview(_ interview: PersonalInterview) throws {
        let (repo, bankOriginal) = try editableBank()
        var interviews = bankOriginal.records("personal_interviews")
        guard let index = interviews.firstIndex(where: { PersonalInterview(raw: $0).id == interview.id }),
              interviews[index] == interview.raw else {
            throw InterviewError.message("个人面经已被修改，请刷新后重试。")
        }
        let parentID = interview.previousInterviewID
        interviews.remove(at: index)
        for i in interviews.indices where interviews[i].text("previous_interview_id") == interview.id {
            interviews[i]["previous_interview_id"] = .string(parentID)
        }
        var bank = bankOriginal
        bank["personal_interviews"] = .array(interviews.map(InterviewValue.object))
        Self.reconcilePersonalSeenIn(for: interview.sourceName, in: &bank)
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "个人面经已删除，相关题目计数已同步更新。")
    }
    func saveAlgorithmSolutions(for originalQuestion: InterviewQuestion, solutions: [InterviewAlgorithmSolution]) throws {
        guard originalQuestion.isAlgorithm else { throw InterviewError.message("仅算法题支持保存解题代码笔记。") }
        let cleaned = solutions.map { item -> InterviewAlgorithmSolution in
            var copy = item
            copy.name = item.name.importTrimmed
            return copy
        }
        guard cleaned.allSatisfy({ !$0.name.isEmpty }) else {
            throw InterviewError.message("每种解法都需要填写方法名称。")
        }
        let (repo, original) = try editableBank()
        var records = original.records("questions")
        guard let index = records.firstIndex(where: { $0.text("id") == originalQuestion.id }) else {
            throw InterviewError.message("未找到该算法题，请刷新题库。")
        }
        var updated = records[index]
        updated["solutions"] = .array(cleaned.map { .object($0.record) })
        for field in ["seen_in", "archived_seen_in", "frequency_reset_at"] {
            updated.removeValue(forKey: field)
        }
        if updated == records[index] { return }
        records[index] = updated
        var bank = original
        bank["questions"] = .array(records.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "解题笔记已保存。")
    }
    var codetopCatalogCount: Int {
        cachedCodeTopCatalogCount > 0 ? cachedCodeTopCatalogCount : InterviewLibrary.loadCodeTopCatalog().count
    }
    var activeCodeTopUpdatedAt: String {
        selectedCodeTopCompany == nil ? codetopUpdatedAt : (codetopCompanyCatalog?.updatedAt ?? "")
    }
    var activeCodeTopCatalogCount: Int {
        selectedCodeTopCompany == nil ? codetopCatalogCount : (codetopCompanyCatalog?.totalCount ?? 0)
    }
    var activeCodeTopCachedCount: Int {
        selectedCodeTopCompany == nil ? codetopCatalogCount : (codetopCompanyCatalog?.questions.count ?? 0)
    }
    func savedCodeTopCompanyTopN(_ companyID: Int) -> Int {
        max(0, preferences.integer(forKey: "interview.codetop.companyTopN.\(companyID)"))
    }
    private func saveCodeTopCompanyTopN(_ topN: Int, for companyID: Int) {
        preferences.set(max(0, topN), forKey: "interview.codetop.companyTopN.\(companyID)")
    }
    func refreshCodeTopCompanyState(root libraryRoot: URL?) {
        codetopCompanies = InterviewLibrary.loadCodeTopCompanies(libraryRoot: libraryRoot)
        guard let company = selectedCodeTopCompany else {
            codetopCompanyCatalog = nil
            codetopCompanyRankByID = [:]
            codetopCompanyTopN = 0
            return
        }
        let catalog = InterviewLibrary.loadCodeTopCompanyCatalogInfo(companyID: company.id, libraryRoot: libraryRoot)
        codetopCompanyCatalog = catalog.questions.isEmpty ? nil : catalog
        codetopCompanyRankByID = InterviewLibrary.companyRankLookup(catalog: catalog.questions, questions: questions)
        codetopCompanyTopN = savedCodeTopCompanyTopN(company.id)
    }
    func selectCodeTopCompany(_ company: InterviewLibrary.CodeTopCompany?) async {
        selectedCodeTopCompany = company
        refreshCodeTopCompanyState(root: root)
        if let company, codetopCompanyCatalog == nil {
            await refreshCodeTop(company: company)
        }
    }
    func clearCodeTopCompanyTopNCap() {
        guard let company = selectedCodeTopCompany else { return }
        saveCodeTopCompanyTopN(0, for: company.id)
        codetopCompanyTopN = 0
    }
    func setCodeTopTopN(_ topN: Int) throws {
        let (repo, original) = try editableBank()
        let activeIDs = Set(sessions.filter(\.active).flatMap { session in
            session.events.map(\.questionID) + (session.plan?.items ?? [])
        })
        let result = try InterviewLibrary.applyCodeTopSelection(to: original, topN: topN, activeSessionQuestionIDs: activeIDs, libraryRoot: repo.root)
        if result.bank == original {
            return
        }
        try saveBank(result.bank, reason: .edit, repository: repo)
        var parts = ["已调整为 CodeTop 前 \(topN) 名"]
        if result.added > 0 { parts.append("新增 \(result.added) 题") }
        if result.removed > 0 { parts.append("移除未写笔记的 \(result.removed) 题") }
        if result.keptWithNotes > 0 { parts.append("保留已有笔记/收藏的 \(result.keptWithNotes) 题") }
        bankDidChange(message: parts.joined(separator: "，") + "。")
    }
    func setCodeTopCompanyTopN(_ topN: Int, for company: InterviewLibrary.CodeTopCompany) async throws {
        let repo = try requireRepository()
        var catalogInfo = InterviewLibrary.loadCodeTopCompanyCatalogInfo(companyID: company.id, libraryRoot: repo.root)
        if topN > 0 && (catalogInfo.questions.isEmpty || (catalogInfo.questions.count < topN && catalogInfo.questions.count < catalogInfo.totalCount)) {
            guard !updatingCodeTop, !busy, !syncing else { return }
            updatingCodeTop = true
            defer { updatingCodeTop = false }
            _ = try await fetchAndCacheCodeTop(company: company, targetCount: topN, repo: repo)
            catalogInfo = InterviewLibrary.loadCodeTopCompanyCatalogInfo(companyID: company.id, libraryRoot: repo.root)
        }
        let effectiveTopN = min(max(0, topN), catalogInfo.questions.count)
        let (_, original) = try editableBank()
        let activeIDs = Set(sessions.filter(\.active).flatMap { session in
            session.events.map(\.questionID) + (session.plan?.items ?? [])
        })
        let result = try InterviewLibrary.applyCodeTopCompanySelection(
            to: original,
            company: company,
            topN: effectiveTopN,
            catalog: catalogInfo.questions,
            activeSessionQuestionIDs: activeIDs
        )
        saveCodeTopCompanyTopN(effectiveTopN, for: company.id)
        if result.bank != original {
            try saveBank(result.bank, reason: .edit, repository: repo)
            var parts = effectiveTopN > 0 ? ["已同步 \(company.name) 前 \(effectiveTopN) 名"] : ["已清理 \(company.name) 未标注题目"]
            if result.added > 0 { parts.append("新增 \(result.added) 题") }
            if result.reused > 0 { parts.append("复用已有 \(result.reused) 题") }
            if result.removed > 0 { parts.append("移除未写笔记的 \(result.removed) 题") }
            if result.keptWithNotes > 0 { parts.append("保留已有笔记/收藏的 \(result.keptWithNotes) 题") }
            bankDidChange(message: parts.joined(separator: "，") + "。")
        } else {
            refreshCodeTopCompanyState(root: repo.root)
            notice = effectiveTopN > 0 ? "已切换为 \(company.name) 前 \(effectiveTopN) 名（题库已全部覆盖）。" : "已显示 \(company.name) 全部已入库题目。"
        }
    }
    func refreshCodeTopFromGitHub() async {
        await refreshCodeTop(company: nil)
    }
    func refreshCodeTop(company: InterviewLibrary.CodeTopCompany?, targetCount: Int? = nil) async {
        guard !updatingCodeTop, !busy, !syncing else { return }
        updatingCodeTop = true
        defer { updatingCodeTop = false }
        do {
            let repo = try requireRepository()
            let defaultTarget = company == nil ? max(300, codetopTopN) : max(200, savedCodeTopCompanyTopN(company!.id))
            let parsed = try await fetchAndCacheCodeTop(company: company, targetCount: targetCount ?? defaultTarget, repo: repo)
            let updatedAt = parsed.text("updated_at", "最新")
            let count = parsed.records("questions").count
            let total = parsed.integer("total_count", count)
            if let company {
                let summary = "已从 CodeTop 官网同步 \(company.name) 排名（版本 \(updatedAt)，已拉取 \(count)/\(total) 题）。"
                if selectedCodeTopCompany?.id == company.id {
                    refreshCodeTopCompanyState(root: repo.root)
                    let activeTopN = savedCodeTopCompanyTopN(company.id)
                    if activeTopN > 0 {
                        let (_, original) = try editableBank()
                        let activeIDs = Set(sessions.filter(\.active).flatMap { $0.events.map(\.questionID) + ($0.plan?.items ?? []) })
                        let result = try InterviewLibrary.applyCodeTopCompanySelection(
                            to: original,
                            company: company,
                            topN: min(activeTopN, count),
                            catalog: parsed.records("questions"),
                            activeSessionQuestionIDs: activeIDs
                        )
                        if result.bank != original {
                            try saveBank(result.bank, reason: .edit, repository: repo)
                            bankDidChange(message: summary)
                            return
                        }
                    }
                }
                notice = summary
            } else {
                codetopUpdatedAt = updatedAt
                if codetopTopN > 0 {
                    try setCodeTopTopN(min(codetopTopN, count))
                }
                notice = "已从 CodeTop 官网同步最新排名（版本 \(updatedAt)，共 \(count) 题）。"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
    private func fetchAndCacheCodeTop(
        company: InterviewLibrary.CodeTopCompany?,
        targetCount: Int,
        repo: InterviewRepository
    ) async throws -> InterviewRecord {
        let existing = InterviewLibrary.loadCodeTopCatalog(libraryRoot: repo.root)
        var topicLookup: [String: String] = [:]
        for item in existing {
            let topic = item.text("topic").importTrimmed
            guard !topic.isEmpty else { continue }
            let lcid = item.text("leetcode_id").importTrimmed
            if !lcid.isEmpty { topicLookup[lcid] = topic }
            let title = item.text("title").importTrimmed
            if !title.isEmpty { topicLookup[title] = topic }
        }

        if company != nil {
            let companiesURL = repo.url(InterviewLibrary.codetopCompaniesCachePath)
            if !FileManager.default.fileExists(atPath: companiesURL.path),
               let url = URL(string: InterviewLibrary.codetopCompaniesAPIBase) {
                var req = URLRequest(url: url, timeoutInterval: 10)
                req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
                req.setValue("https://codetop.cc/home", forHTTPHeaderField: "Referer")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                   let parsedCompanies = try? InterviewLibrary.parseCodeTopCompanies(data),
                   let encoded = try? JSONEncoder().encode(parsedCompanies) {
                    try? FileManager.default.createDirectory(at: companiesURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? encoded.write(to: companiesURL, options: .atomic)
                    codetopCompanies = parsedCompanies
                }
            }
        }

        let pageLimit = max(1, min(30, (targetCount + 19) / 20))
        func fetchPage(_ page: Int) async throws -> [String: Any] {
            var query = "\(InterviewLibrary.codetopOfficialAPIBase)?page=\(page)&ordering=-frequency"
            if let company { query += "&company=\(company.id)" }
            let url = URL(string: query)!
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            request.setValue("https://codetop.cc/home", forHTTPHeaderField: "Referer")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw InterviewError.message("无法从 CodeTop 官网获取最新排名，请检查网络后重试。")
            }
            return obj
        }

        var pages: [[String: Any]] = []
        pages.reserveCapacity(pageLimit)
        var fetched = 0
        var totalAvailable: Int? = nil
        for page in 1...pageLimit {
            let payload = try await fetchPage(page)
            if totalAvailable == nil {
                totalAvailable = (payload["count"] as? Int) ?? (payload["count"] as? Double).map(Int.init)
            }
            let list = payload["list"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            pages.append(payload)
            fetched += list.count
            if let totalAvailable, fetched >= totalAvailable { break }
        }

        let parsed = try InterviewLibrary.parseOfficialCodeTopPages(pages, existingTopics: topicLookup, company: company)
        let cachePath = company.map { InterviewLibrary.codetopCompanyCachePath($0.id) } ?? InterviewLibrary.codetopCachePath
        let cacheURL = repo.url(cachePath)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(parsed).write(to: cacheURL, options: .atomic)
        return parsed
    }
    func setHot100Enabled(_ enabled: Bool) throws {
        let (repo, original) = try editableBank()
        let activeIDs = Set(sessions.filter(\.active).flatMap { session in
            session.events.map(\.questionID) + (session.plan?.items ?? [])
        })
        let result = try InterviewLibrary.applyHot100Selection(
            to: original,
            enabled: enabled,
            activeSessionQuestionIDs: activeIDs,
            libraryRoot: repo.root
        )
        if result.bank == original { return }
        try saveBank(result.bank, reason: .edit, repository: repo)
        if enabled {
            var parts = ["已引入 LeetCode Hot 100"]
            if result.added > 0 { parts.append("新增 \(result.added) 题") }
            if result.linked > 0 { parts.append("复用已有 \(result.linked) 题") }
            bankDidChange(message: parts.joined(separator: "，") + "。")
        } else {
            var parts = ["已移除 LeetCode Hot 100"]
            if result.removed > 0 { parts.append("移除未写笔记的 \(result.removed) 题") }
            if result.keptWithNotes > 0 { parts.append("保留已有笔记/收藏的 \(result.keptWithNotes) 题") }
            bankDidChange(message: parts.joined(separator: "，") + "。")
        }
    }
    func refreshHot100FromLeetCode() async {
        guard !updatingHot100, !busy, !syncing else { return }
        updatingHot100 = true
        defer { updatingHot100 = false }
        do {
            let repo = try requireRepository()
            guard let url = URL(string: "https://leetcode.cn/graphql/") else { return }
            let body: [String: Any] = [
                "operationName": "studyPlanDetail",
                "variables": ["slug": "top-100-liked"],
                "query": "query studyPlanDetail($slug: String!) { studyPlanV2Detail(planSlug: $slug) { name planSubGroups { slug name questions { questionFrontendId titleSlug translatedTitle difficulty } } } }"
            ]
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("https://leetcode.cn", forHTTPHeaderField: "Origin")
            request.setValue("https://leetcode.cn/studyplan/top-100-liked/", forHTTPHeaderField: "Referer")
            request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw InterviewError.message("无法连接力扣官网，请检查网络后重试。")
            }
            let parsed = try InterviewLibrary.parseHot100GraphQL(raw)
            let cacheURL = repo.url(InterviewLibrary.hot100CachePath)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(parsed).write(to: cacheURL, options: .atomic)
            let updatedAt = parsed.text("updated_at", "最新")
            hot100UpdatedAt = updatedAt
            if hot100Enabled {
                try setHot100Enabled(true)
            }
            notice = "已同步 LeetCode Hot 100 题单（版本 \(updatedAt)）。"
        } catch {
            self.error = error.localizedDescription
        }
    }
    func ensureAlgorithmDescription(for slug: String, force: Bool = false) async {
        let cleanSlug = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSlug.isEmpty else { return }
        if algorithmDescriptionsLoadedRoot != root {
            algorithmDescriptionsLoadedRoot = root
            let cached = InterviewLeetCodeDescriptions.loadCache(libraryRoot: root)
            algorithmDescriptions = cached
        }
        if !force, let existing = algorithmDescriptions[cleanSlug], !existing.isEmpty {
            return
        }
        guard !loadingAlgorithmSlugs.contains(cleanSlug) else { return }
        loadingAlgorithmSlugs.insert(cleanSlug)
        algorithmDescriptionErrors.removeValue(forKey: cleanSlug)
        defer { loadingAlgorithmSlugs.remove(cleanSlug) }
        do {
            let html = try await InterviewLeetCodeDescriptions.fetchHTML(slug: cleanSlug)
            algorithmDescriptions[cleanSlug] = html
            InterviewLeetCodeDescriptions.saveCache(algorithmDescriptions, libraryRoot: root)
        } catch {
            algorithmDescriptionErrors[cleanSlug] = error.localizedDescription
        }
    }
    func addTopicFamily(_ name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard topicCatalog[name] == nil else { throw InterviewError.message("这个八股大类已存在。") }
        var catalog = topicCatalog; catalog[name] = []
        try saveTopicCatalog(catalog)
    }
    func renameTopicFamily(_ family: String, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let values = topicCatalog[family] else { throw InterviewError.message("大类已变化，请刷新分类。") }
        if name == family { return }
        guard topicCatalog[name] == nil else { throw InterviewError.message("这个八股大类已存在。") }
        var catalog = topicCatalog; catalog.removeValue(forKey: family); catalog[name] = values
        try saveTopicCatalog(catalog)
    }
    func deleteTopicFamily(_ family: String) throws {
        guard topicCatalog[family]?.isEmpty == true,
              !questions.contains(where: { $0.section == "八股" && InterviewDocuments.topicFamily($0.topic, catalog: topicCatalog) == family }) else {
            throw InterviewError.message("请先调整本大类下的主题和题目，仅可删除空大类。")
        }
        var catalog = topicCatalog; catalog.removeValue(forKey: family)
        try saveTopicCatalog(catalog)
    }
    func addTechnicalTopic(_ name: String, to family: String) throws {
        guard topicCatalog[family] != nil else { throw InterviewError.message("请选择已有的八股大类。") }
        var catalog = topicCatalog; catalog[family]!.append(name.trimmingCharacters(in: .whitespacesAndNewlines))
        try saveTopicCatalog(catalog)
    }
    func updateTechnicalTopic(_ topic: String, in family: String, name: String, family destination: String) throws {
        guard topicCatalog[family]?.contains(topic) == true, topicCatalog[destination] != nil else { throw InterviewError.message("主题或所属大类已变化，请刷新分类。") }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var catalog = topicCatalog; catalog[family]!.removeAll { $0 == topic }; catalog[destination]!.append(name)
        try saveTopicCatalog(catalog, renamingTopic: (topic, name))
    }
    func deleteTechnicalTopic(_ topic: String, in family: String) throws {
        guard topicCatalog[family]?.contains(topic) == true else { throw InterviewError.message("主题已变化，请刷新分类。") }
        guard !questions.contains(where: { $0.section == "八股" && InterviewBankCatalog.topicKey($0.topic.components(separatedBy: "/")[0]) == InterviewBankCatalog.topicKey(topic) }) else {
            throw InterviewError.message("这个主题下还有题目，请先调整题目主题。")
        }
        var catalog = topicCatalog; catalog[family]!.removeAll { $0 == topic }
        try saveTopicCatalog(catalog)
    }
    private func saveTopicCatalog(_ catalog: [String: [String]], renamingTopic rename: (String, String)? = nil) throws {
        let (repo, original) = try editableBank()
        guard InterviewBankCatalog.catalog(in: original) == topicCatalog else { throw InterviewError.message("分类已被修改，请刷新后再编辑。") }
        try InterviewBankCatalog.validateCatalog(catalog)
        var records = original.records("questions"), changedIDs = Set<String>()
        if let (old, new) = rename, old != new {
            for i in records.indices where records[i].text("section") == "八股" {
                let parts = records[i].text("topic").components(separatedBy: "/")
                if InterviewBankCatalog.topicKey(parts[0]) == InterviewBankCatalog.topicKey(old) {
                    records[i]["topic"] = .string(([new] + parts.dropFirst()).joined(separator: "/"))
                    changedIDs.insert(records[i].text("id"))
                }
            }
        }
        guard !sessions.contains(where: { $0.active && ($0.events.contains { changedIDs.contains($0.questionID) } || $0.plan?.items.contains(where: changedIDs.contains) == true) }) else {
            throw InterviewError.message("相关题目正在面试中使用，请结束本场后修改主题名称。")
        }
        if catalog == topicCatalog && changedIDs.isEmpty { return }
        var bank = original
        bank["topic_catalog"] = .object(catalog.mapValues(InterviewValue.strings))
        bank["questions"] = .array(records.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "八股分类已保存，关联题目与同步目录已更新。")
    }
    var sourceCount: Int {
        externalInterviews.isEmpty ? cachedSourceCount : (personalInterviews.count + externalInterviews.count)
    }
    func revealDeleted() { if let root { let folder = root.appendingPathComponent("已删除"); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); NSWorkspace.shared.open(folder) } }
    func revealBackups() { if let root { let folder = root.appendingPathComponent(AppStoragePaths.interviewBackupsFolderPath); try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); NSWorkspace.shared.open(folder) } }
    func clearHistory() throws {
        guard !busy, !syncing, let root else { throw InterviewError.message("请等待评分或同步完成。") }
        var files = try InterviewArchive.recordFiles(in: root.appendingPathComponent("练习记录"))
        files += [root.appendingPathComponent("data/plans"), root.appendingPathComponent("legacy/复习记录"), root.appendingPathComponent("legacy/模拟记录")]
        if let outputFolder { files += try InterviewArchive.recordFiles(in: outputFolder) }
        _ = try InterviewArchive.move(files, library: root, cloud: outputFolder)
        for key in preferences.dictionaryRepresentation().keys where key.hasPrefix("interview.draft.") { preferences.removeObject(forKey: key) }
        try reload(); notice = "面试记录、试卷和旧背诵已清空，原文件保存在已删除资料中。"
    }
    func deleteSession(_ session: InterviewSession) throws {
        guard !busy, !syncing, let root else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        guard try repo.read("练习记录/sessions/\(session.id).json") == session.raw else { throw InterviewError.message("记录已被修改，请刷新后再删除。") }
        let day = InterviewDocuments.sessionDay(session)
        var files = [repo.url("练习记录/sessions/\(session.id).json")]
        for folder in [repo.url("练习记录"), outputFolder].compactMap({ $0 }) {
            if FileManager.default.fileExists(atPath: folder.path) {
                files += try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix(session.id) && $0.pathExtension == "md" }
            }
            files.append(folder.appendingPathComponent("\(InterviewBankExport.listsDirectory)/\(memorizeDocName(for: session))"))
        }
        _ = try InterviewArchive.move(files, library: root, cloud: outputFolder)
        for key in preferences.dictionaryRepresentation().keys where key.contains(".\(session.id).") && key.hasPrefix("interview.draft.") { preferences.removeObject(forKey: key) }
        try reload()
        onLibraryMutated?()
        if memorizationLists.contains(where: { $0.day == day }) || sessions.contains(where: { !$0.active && InterviewDocuments.sessionDay($0) == day }) {
            try exportDailyMemorize(day: day)
            scheduleSync(message: "记录已删除，当日背诵与复盘已更新。")
        } else {
            scheduleSync(message: "记录已删除，可在已删除资料中找回。")
        }
    }
    func deleteMemorization(_ list: InterviewMemorization) throws {
        guard !busy, !syncing, let root else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        let path = "练习记录/memorization/\(list.id).json"
        guard try repo.read(path) == list.raw else { throw InterviewError.message("背诵记录已修改，请刷新后再删除。") }
        var files = [repo.url(path)]
        for folder in [localOutputFolder, outputFolder].compactMap({ $0 }) {
            files.append(folder.appendingPathComponent("\(InterviewBankExport.listsDirectory)/\(memorizeDocName(for: list))"))
        }
        _ = try InterviewArchive.move(files, library: root, cloud: outputFolder)
        try reload()
        onLibraryMutated?()
        if selectedMemorizationDay == list.id { selectedMemorizationDay = nil }
        if sessions.contains(where: { !$0.active && InterviewDocuments.sessionDay($0) == list.day }) || memorizationLists.contains(where: { $0.day == list.day }) {
            try exportDailyMemorize(day: list.day)
            scheduleSync(message: "背诵记录已归档，当日背诵与复盘已更新。")
        } else {
            scheduleSync(message: "背诵记录已归档，可在已删除资料中找回。")
        }
    }
    func deletePlan(_ plan: InterviewPlan) throws {
        guard !busy, !syncing, let root else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        guard try repo.read("data/plans/" + plan.id) == plan.raw else { throw InterviewError.message("试卷已修改，请刷新后再删除。") }
        var files = [repo.url("data/plans/" + plan.id)]
        let prefix = plan.id.replacingOccurrences(of: ".json", with: "")
        for folder in [repo.url("练习记录"), outputFolder].compactMap({ $0 }) where FileManager.default.fileExists(atPath: folder.path) {
            files += try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix(prefix) && $0.lastPathComponent.contains("背诵") }
        }
        _ = try InterviewArchive.move(files, library: root, cloud: outputFolder)
        try reload()
        onLibraryMutated?()
        notice = "试卷已删除，已开始的面试不受影响。"
    }
    func deleteQuestion(_ question: InterviewQuestion) throws {
        let (repo, original) = try editableBank()
        guard !sessions.contains(where: { $0.active && ($0.events.contains { $0.questionID == question.id } || $0.plan?.items.contains(question.id) == true) }) else { throw InterviewError.message("这道题正在面试中使用，结束该场后再删除。") }
        var bank = original
        guard bank.records("questions").first(where: { $0.text("id") == question.id }) == question.raw else { throw InterviewError.message("题目已被 Agent 修改，请刷新后再删除。") }
        Self.removeQuestions(ids: [question.id], from: &bank)
        try saveBank(bank, reason: .delete, repository: repo)
        bankDidChange(message: "题目已删除，背诵题库与同步目录已更新。")
    }

    static func removeQuestions(ids removedIDs: Set<String>, from bank: inout InterviewRecord) {
        guard !removedIDs.isEmpty else { return }
        bank["questions"] = .array(bank.records("questions").filter { !removedIDs.contains($0.text("id")) }.map { rec in
            var copy = rec
            let rel = copy.strings("related_ids")
            if rel.contains(where: { removedIDs.contains($0) }) {
                copy["related_ids"] = .strings(rel.filter { !removedIDs.contains($0) })
            }
            return .object(copy)
        })
        if bank["memorization_bank_ids"] != nil {
            bank["memorization_bank_ids"] = .strings(bank.strings("memorization_bank_ids").filter { !removedIDs.contains($0) })
        }
        if bank["pinned_question_ids"] != nil {
            let remaining = bank.strings("pinned_question_ids").filter { !removedIDs.contains($0) }
            if remaining.isEmpty { bank.removeValue(forKey: "pinned_question_ids") }
            else { bank["pinned_question_ids"] = .strings(remaining) }
        }
        if bank["starred_question_ids"] != nil {
            let remaining = bank.strings("starred_question_ids").filter { !removedIDs.contains($0) }
            if remaining.isEmpty { bank.removeValue(forKey: "starred_question_ids") }
            else { bank["starred_question_ids"] = .strings(remaining) }
        }
        if case .object(var qOrder) = bank["question_order"] {
            for (k, v) in qOrder {
                let filtered = v.list.map(\.text).filter { !removedIDs.contains($0) }
                qOrder[k] = .strings(filtered)
            }
            bank["question_order"] = .object(qOrder)
        }
        if case .array = bank["personal_interviews"] {
            let cleanedInterviews = bank.records("personal_interviews").map { iv -> InterviewValue in
                var copy = iv
                let items = copy.records("items").map { itemRec -> InterviewValue in
                    var item = PersonalInterviewItem(raw: itemRec)
                    item.linkedQuestionIDs.removeAll { removedIDs.contains($0) }
                    item.questionID = item.linkedQuestionIDs.first ?? ""
                    return .object(item.record)
                }
                copy["items"] = .array(items)
                return .object(copy)
            }
            bank["personal_interviews"] = .array(cleanedInterviews)
        }
    }
    @discardableResult
    func registerProject(name: String, prefix: String, sourceRoot: String) throws -> String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let trimmedSource = sourceRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw InterviewError.message("请输入项目名称。") }
        guard !trimmedName.contains("/") && !trimmedName.contains(":") else {
            throw InterviewError.message("项目名称不能包含 / 或 : 字符。")
        }
        guard normalizedPrefix.range(of: #"^[A-Z][A-Z0-9]*$"#, options: .regularExpression) != nil else {
            throw InterviewError.message("题号前缀必须以大写字母开头，仅含大写字母和数字（如 MP、OF）。")
        }
        let (repo, original) = try editableBank()
        var registered = original.records("projects")
        let allPrefixes = Set(
            registered.map { $0.text("prefix").uppercased() }
            + original.records("experiences").map { $0.text("prefix").uppercased() }
            + ["BG", "ALG", "CT", "PI"]
        )
        guard !allPrefixes.contains(normalizedPrefix) else {
            throw InterviewError.message("题号前缀「\(normalizedPrefix)」已被占用或为系统保留前缀，请换一个前缀。")
        }
        guard !registered.contains(where: { $0.text("name").caseInsensitiveCompare(trimmedName) == .orderedSame }) else {
            throw InterviewError.message("同名项目「\(trimmedName)」已登记。")
        }
        let slugBase = trimmedName.lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        var projectID = slugBase.isEmpty ? normalizedPrefix.lowercased() : slugBase
        let existingIDs = Set(registered.map { $0.text("id") } + original.records("experiences").map { $0.text("id") })
        if existingIDs.contains(projectID) {
            projectID += "-" + normalizedPrefix.lowercased()
        }
        let entry: InterviewRecord = [
            "id": .string(projectID),
            "name": .string(trimmedName),
            "prefix": .string(normalizedPrefix),
            "source_root": .string(trimmedSource)
        ]
        registered.append(entry)
        var bank = original
        bank["projects"] = .array(registered.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "项目「\(trimmedName)」已登记，现在可复制源码建库指令交给 Agent。")
        return projectID
    }

    func updateProject(id: String, name: String? = nil, sourceRoot: String? = nil) throws {
        let (repo, original) = try editableBank()
        var registered = original.records("projects")
        guard let idx = registered.firstIndex(where: { $0.text("id") == id }) else {
            throw InterviewError.message("未找到该项目。")
        }
        if let name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(":") else {
                throw InterviewError.message("项目名称不能为空且不能包含 / 或 : 字符。")
            }
            guard !registered.enumerated().contains(where: { $0.offset != idx && $0.element.text("name").caseInsensitiveCompare(trimmed) == .orderedSame }) else {
                throw InterviewError.message("同名项目「\(trimmed)」已存在。")
            }
            registered[idx]["name"] = .string(trimmed)
        }
        if let sourceRoot {
            registered[idx]["source_root"] = .string(sourceRoot.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var bank = original
        bank["projects"] = .array(registered.map(InterviewValue.object))
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "项目信息已更新。")
    }

    func deleteProject(id: String, removeAssociatedQuestions: Bool = true) throws {
        let (repo, original) = try editableBank()
        let activeIDs = Set(original.records("questions").filter { $0.text("section") == "项目" && $0.text("project_id") == id }.map { $0.text("id") })
        guard !sessions.contains(where: { $0.active && ($0.events.contains { activeIDs.contains($0.questionID) } || $0.plan?.items.contains(where: { activeIDs.contains($0) }) == true) }) else {
            throw InterviewError.message("该项目有题目正在面试中使用，请先结束该场面试。")
        }
        var bank = original
        let remainingProjects = original.records("projects").filter { $0.text("id") != id }
        guard remainingProjects.count != original.records("projects").count else { return }
        bank["projects"] = .array(remainingProjects.map(InterviewValue.object))
        if removeAssociatedQuestions {
            Self.removeQuestions(ids: activeIDs, from: &bank)
        }
        if case .array = bank["personal_interviews"] {
            bank["personal_interviews"] = .array(bank.records("personal_interviews").map { iv -> InterviewValue in
                var copy = iv
                let pids = copy.strings("project_ids")
                if pids.contains(id) { copy["project_ids"] = .strings(pids.filter { $0 != id }) }
                if case .array = copy["items"] {
                    let updatedItems = copy.records("items").map { itemRec -> InterviewValue in
                        var item = PersonalInterviewItem(raw: itemRec)
                        item.projectIDs.removeAll { $0 == id }
                        return .object(item.record)
                    }
                    copy["items"] = .array(updatedItems)
                }
                return .object(copy)
            })
        }
        try saveBank(bank, reason: .delete, repository: repo)
        var docRegistry = (try? InterviewProjectDocs.load(from: repo.root)) ?? InterviewProjectDocsRegistry()
        let removedDocs = docRegistry.documents.filter { $0.projectID == id }
        if !removedDocs.isEmpty {
            for doc in removedDocs { removeCopiedProjectDocFiles(for: doc, libraryRoot: repo.root) }
            docRegistry.documents.removeAll { $0.projectID == id }
            try InterviewProjectDocs.save(docRegistry, to: repo.root)
        }
        bankDidChange(message: "项目及关联文档已移除。")
    }

    func projectDocs(for projectID: String) -> [InterviewProjectDoc] {
        projectDocs.documents.filter { $0.projectID == projectID }
    }

    func addProjectDocs(projectID: String, urls: [URL], mode: InterviewProjectDocMode) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        guard projects.contains(where: { $0.text("id") == projectID }) else {
            throw InterviewError.message("未找到目标项目，请刷新后重试。")
        }
        guard !urls.isEmpty else { return }

        var registry = try InterviewProjectDocs.load(from: repo.root)
        let fm = FileManager.default
        let storageDir = repo.root.appendingPathComponent(AppStoragePaths.interviewProjectDocsStorageFolder)
        var addedCount = 0

        for url in urls {
            let standardized = url.resolvingSymlinksInPath().standardizedFileURL
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir), !isDir.boolValue else {
                throw InterviewError.message("找不到文档文件：\(url.lastPathComponent)")
            }
            _ = try String(contentsOf: standardized, encoding: .utf8)

            if mode == .linked,
               registry.documents.contains(where: { $0.projectID == projectID && $0.mode == .linked && $0.sourcePath == standardized.path }) {
                continue
            }

            let docID = UUID().uuidString.lowercased()
            let title = standardized.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTitle = title.isEmpty ? "项目文档" : title
            var storedFile: String?
            var sourcePath: String?
            switch mode {
            case .linked:
                sourcePath = standardized.path
            case .copied:
                try fm.createDirectory(at: storageDir, withIntermediateDirectories: true)
                let filename = "\(docID).md"
                let destination = storageDir.appendingPathComponent(filename)
                let rawText = try String(contentsOf: standardized, encoding: .utf8)
                let projectSourceRoot: URL? = {
                    guard let rawRoot = projects.first(where: { $0.text("id") == projectID })?.text("source_root").trimmingCharacters(in: .whitespacesAndNewlines),
                          !rawRoot.isEmpty else { return nil }
                    let url = URL(fileURLWithPath: (rawRoot as NSString).expandingTildeInPath).resolvingSymlinksInPath().standardizedFileURL
                    return standardized.path.hasPrefix(url.path + "/") ? url : nil
                }()
                let rewritten = InterviewProjectDocs.rewriteLocalImages(in: rawText, sourceFileURL: standardized, docFolder: docID, allowedRoot: projectSourceRoot)
                for (assetRel, assetURL) in rewritten.assets {
                    let assetSuffix = assetRel.replacingOccurrences(of: "\(InterviewBankExport.projectDocsDirectory)/", with: "")
                    let destAsset = storageDir.appendingPathComponent(assetSuffix)
                    try fm.createDirectory(at: destAsset.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data(contentsOf: assetURL).write(to: destAsset, options: .atomic)
                }
                try Data(rewritten.markdown.utf8).write(to: destination, options: .atomic)
                storedFile = filename
            }

            registry.documents.append(InterviewProjectDoc(
                id: docID,
                projectID: projectID,
                title: safeTitle,
                mode: mode,
                sourcePath: sourcePath,
                storedFile: storedFile,
                addedAt: InterviewClock.timestamp()
            ))
            addedCount += 1
        }

        guard addedCount > 0 else {
            notice = "所选文档已关联到该项目。"
            return
        }
        try InterviewProjectDocs.save(registry, to: repo.root)
        try syncProjectDocsAfterRegistryEdit(registry: registry, repo: repo, message: "已登记 \(addedCount) 份项目文档。")
    }

    func relocateProjectDoc(id: String, to newURL: URL) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        var registry = try InterviewProjectDocs.load(from: repo.root)
        guard let idx = registry.documents.firstIndex(where: { $0.id == id }) else {
            throw InterviewError.message("未找到该项目文档记录。")
        }
        let standardized = newURL.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir), !isDir.boolValue else {
            throw InterviewError.message("所选文档不存在：\(newURL.lastPathComponent)")
        }
        _ = try String(contentsOf: standardized, encoding: .utf8)

        if registry.documents[idx].mode == .copied {
            removeCopiedProjectDocFiles(for: registry.documents[idx], libraryRoot: repo.root)
        }
        registry.documents[idx].mode = .linked
        registry.documents[idx].sourcePath = standardized.path
        registry.documents[idx].storedFile = nil
        let newTitle = standardized.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !newTitle.isEmpty { registry.documents[idx].title = newTitle }

        try InterviewProjectDocs.save(registry, to: repo.root)
        try syncProjectDocsAfterRegistryEdit(registry: registry, repo: repo, message: "已更新项目文档源文件位置。")
    }

    func removeProjectDoc(id: String) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        var registry = try InterviewProjectDocs.load(from: repo.root)
        guard let idx = registry.documents.firstIndex(where: { $0.id == id }) else { return }
        let removed = registry.documents.remove(at: idx)
        if removed.mode == .copied {
            removeCopiedProjectDocFiles(for: removed, libraryRoot: repo.root)
        }
        try InterviewProjectDocs.save(registry, to: repo.root)
        try syncProjectDocsAfterRegistryEdit(registry: registry, repo: repo, message: "已移除项目文档「\(removed.title)」，源文件未改动。")
    }

    private func removeCopiedProjectDocFiles(for doc: InterviewProjectDoc, libraryRoot: URL) {
        let fm = FileManager.default
        let storageDir = libraryRoot.appendingPathComponent(AppStoragePaths.interviewProjectDocsStorageFolder)
        if let fileURL = InterviewProjectDocs.resolvedSourceURL(for: doc, libraryRoot: libraryRoot) {
            try? fm.removeItem(at: fileURL)
        }
        let assetFolders = Set([doc.id, InterviewProjectDocs.assetFolderName(for: doc)])
        for folder in assetFolders where !folder.isEmpty {
            let dir = storageDir
                .appendingPathComponent(InterviewProjectDocs.assetsDirectory)
                .appendingPathComponent(folder)
            if fm.fileExists(atPath: dir.path) {
                try? fm.removeItem(at: dir)
            }
        }
    }

    func setProjectDocsLinkQuestions(_ enabled: Bool) throws {
        guard !busy, !syncing else { throw InterviewError.message("请等待评分或同步完成。") }
        let repo = try requireRepository()
        var registry = try InterviewProjectDocs.load(from: repo.root)
        if registry.linkQuestions == enabled { return }
        registry.linkQuestions = enabled
        try InterviewProjectDocs.save(registry, to: repo.root)
        try syncProjectDocsAfterRegistryEdit(
            registry: registry,
            repo: repo,
            message: enabled ? "已开启同步时自动将题号转为 Obsidian 双链。" : "已关闭同步时题号自动转双链。"
        )
    }

    private func syncProjectDocsAfterRegistryEdit(registry: InterviewProjectDocsRegistry, repo: InterviewRepository, message: String) throws {
        try reload()
        if outputFolder == nil {
            let localTarget = repo.exportFolder(config: config)
            _ = try InterviewProjectDocs.sync(
                registry: registry,
                libraryRoot: repo.root,
                destination: localTarget,
                questions: questions,
                projects: projects,
                catalog: topicCatalog,
                groupOrder: groupOrder
            )
            for s in sessions where !s.active { try exportMemorizeDoc(for: s) }
            for l in memorizationLists { try exportMemorizeDoc(for: l) }
        }
        scheduleSync(message: message)
    }

    func loadDemoBank(templates: URL? = InterviewLibrary.templatesURL) throws {
        let (repo, original) = try editableBank()
        guard original.records("questions").isEmpty else {
            throw InterviewError.message("当前题库已有内容，为保护你的数据，示例题库仅可在空题库时加载。")
        }
        guard let url = InterviewLibrary.demoBankURL(templates: templates) else {
            throw InterviewError.message("未找到内置示例题库模板。")
        }
        let demo = try JSONDecoder().decode(InterviewRecord.self, from: Data(contentsOf: url))
        try InterviewLibrary.validate(demo)
        var bank = original
        if bank.records("projects").isEmpty {
            bank["projects"] = demo["projects"]
        } else {
            let existingIDs = Set(bank.records("projects").map { $0.text("id") })
            let merged = bank.records("projects") + demo.records("projects").filter { !existingIDs.contains($0.text("id")) }
            bank["projects"] = .array(merged.map(InterviewValue.object))
        }
        bank["questions"] = demo["questions"]
        try saveBank(bank, reason: .edit, repository: repo)
        bankDidChange(message: "已加载 6 道示例题目，可以立即体验模拟面试与同步。")
    }

    var hasOutdatedImportTemplates: Bool {
        root.map { InterviewLibrary.hasOutdatedImportTemplates(in: $0) } ?? false
    }

    func refreshAgentTemplates(templates: URL? = InterviewLibrary.templatesURL) throws {
        let repo = try requireRepository()
        let count = try InterviewLibrary.refreshAgentTemplates(in: repo.root, templates: templates)
        notice = count == 0 ? "内置 Agent 规则与 Skill 已是最新版本。" : "已更新 \(count) 个内置 Agent 规则与 Skill 文件，个人题库与记录未受影响。"
    }

    func bundledSkills(templates: URL? = InterviewLibrary.templatesURL) -> [InterviewBundledSkill] {
        InterviewLibrary.bundledSkills(libraryRoot: root, templates: templates)
    }

    func copyBundledSkillContent(_ skill: InterviewBundledSkill) {
        guard let content = try? String(contentsOf: skill.skillFileURL, encoding: .utf8) else {
            error = "无法读取内置 Skill 文件。"
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
        notice = "已复制「\(skill.name)」完整 Skill 内容，可直接粘贴给任意 AI Agent 使用。"
    }

    @discardableResult
    func installBundledSkill(_ skill: InterviewBundledSkill, intoSkillsDirectory directory: URL) throws -> URL {
        let installed = try InterviewLibrary.installBundledSkill(skill, intoSkillsDirectory: directory)
        notice = "已将内置 Skill「\(skill.name)」安装到 \(installed.path)"
        return installed
    }

    @discardableResult
    func installAllBundledSkills(intoSkillsDirectory directory: URL, templates: URL? = InterviewLibrary.templatesURL) throws -> Int {
        let skills = bundledSkills(templates: templates)
        guard !skills.isEmpty else { throw InterviewError.message("应用包内未找到内置 Skill 资源。") }
        for skill in skills {
            _ = try InterviewLibrary.installBundledSkill(skill, intoSkillsDirectory: directory)
        }
        notice = "已将 \(skills.count) 个内置 Skill 安装到 \(directory.path)"
        return skills.count
    }

    func defaultBootstrapMode(projectID: String? = nil) -> InterviewProjectBootstrapMode {
        let targetIDs: [String]
        if let projectID {
            targetIDs = [projectID]
        } else {
            targetIDs = projects.map { $0.text("id") }
        }
        guard !targetIDs.isEmpty else { return .docsAndBank }
        let hasMissingDocs = targetIDs.contains { id in
            !projectDocs.documents.contains(where: { $0.projectID == id })
        }
        return hasMissingDocs ? .docsAndBank : .bankOnly
    }

    func projectBootstrapPrompt(
        projectID: String? = nil,
        mode: InterviewProjectBootstrapMode? = nil,
        options: InterviewBootstrapOptions = .init()
    ) -> String? {
        guard let root else { return nil }
        let selectedMode = mode ?? defaultBootstrapMode(projectID: projectID)
        let targetProjects: [InterviewRecord] = projectID.map { id in
            projects.filter { $0.text("id") == id }
        } ?? projects

        let projectSummary: String
        if targetProjects.isEmpty {
            projectSummary = "（尚未登记项目，请先向我确认项目名称、题号前缀与本地源码目录并登记。）"
        } else {
            projectSummary = targetProjects.map { p in
                let pid = p.text("id")
                let src = p.text("source_root").isEmpty ? "（未填写，请先确认）" : p.text("source_root")
                let docs = projectDocs.documents.filter { $0.projectID == pid }
                let docNote = docs.isEmpty
                    ? "未登记文档"
                    : "已登记文档：" + docs.map(\.title).joined(separator: "、")
                return "- \(p.text("name"))（id: \(pid)，前缀: \(p.text("prefix"))，源码: \(src)，\(docNote)）"
            }.joined(separator: "\n")
        }

        let skillDir = root.appendingPathComponent(".agents/skills/way2offer-project-bootstrap")
        let skillPath = skillDir.appendingPathComponent("SKILL.md").path
        let profilePath = skillDir.appendingPathComponent("profiles/\(options.domain.profileFileName)").path
        let agentRulePath = root.appendingPathComponent("AGENT.md").path
        let formatRulePath = root.appendingPathComponent("资料格式.md").path
        let bankSchemaPath = root.appendingPathComponent("schemas/bank.schema.json").path
        let projectDocsSchemaPath = root.appendingPathComponent("schemas/project-docs.schema.json").path
        let count = min(max(options.questionCount, 5), 30)
        let focus = options.extraFocus.trimmingCharacters(in: .whitespacesAndNewlines)
        let svgLine = options.includeSVG
            ? "开启（按旅程小批手写纯标准循环动画 SVG，存同级 assets/）"
            : "关闭（仅用纵向 Mermaid 链路图与文字说明，加快执行）"

        let existingContext: String = targetProjects.compactMap { p -> String? in
            let pid = p.text("id")
            let pQuestions = questions.filter { $0.section == "项目" && $0.project == pid }
            guard !pQuestions.isEmpty || !p.text("last_synced_commit").isEmpty else { return nil }
            let maxDisp = pQuestions.compactMap(\.displayNumber).max() ?? pQuestions.count
            let commit = p.text("last_synced_commit")
            let commitText = commit.isEmpty ? "未记录（请全量比对源码与既有题库）" : commit
            let idsList = pQuestions.prefix(30).map { "\($0.id)(\($0.title.prefix(24)))" }.joined(separator: "；")
            return "  - \(p.text("name"))：上次同步 commit=\(commitText)，现有 \(pQuestions.count) 题（最大展示编号 \(maxDisp)，新题须从 \(maxDisp + 1) 起分配）；已有题号：\(idsList)"
        }.joined(separator: "\n")

        let stageGoal: String = switch options.stage {
        case .outline:
            "仅执行「阶段 1 · 源码测绘与考点大纲」：通读真实源码与现有压测/评测/复盘文档，输出端到端主链路与 \(count) 个核心面试考点规划（一次性兼顾微观主链路专精题与业务 Leader 面宏观/高阶通用题：立项需求分析、调研与方案选型、核心踩坑防线、量化结果口径、架构权衡、扩容演进、项目复盘方法论与 AI 工程兜底）并保存至「项目文档/<项目名>-测绘大纲.md」，本步不改 bank.json，等我确认后再进入下一步。"
        case .docs:
            "仅执行「阶段 2 · 系统全景学习文档」：结合测绘大纲（如有）与真实源码撰写全景学习文档——开篇写一句话核心价值与「内外相看」导读，第一部分绑定贯穿全程的具体一号业务案例与代号、落点精确到文件路径/方法/行号、核心状态流转/关键算法/并发原子控制或 SQL 摘录 3–8 行真实代码并配单行注释、每段旅程末尾附核心数据/状态/存储速查小表；第二部分固定 5 节：1. 模块边界表、2. 核心机制/状态机对比、3. 全局排障速查表、4. 宏观视角与业务 Leader 面复盘（4.1 立项背景与主动需求分析、4.2 竞品调研与技术方案选型、4.3 核心踩坑与长效防线复盘、4.4 量化结果与统计口径总览、4.5 项目复盘与方法论沉淀）、5. 项目通用与高阶问题（集中排列标准 `> 📌 **面试呼应**` 卡片，确保所有活跃题号 100% 覆盖），按 schemas/project-docs.schema.json 登记到 data/project-docs.json（copied 模式 stored_file 仅填相对项目文档/的文件名且必含 added_at），动画 SVG：\(svgLine)。"
        case .bank:
            "仅执行「阶段 3 · 源码取证写入题库与验收」：严格依据真实源码与文档，按 AGENT.md 双层答案规范（详细解析 300–900 字、推荐配齐 220–320 字自然口述速答 `memorization_answer`，宏观题以「痛点目标 → 调研决策 → 量化口径 → 复盘沉淀」作答并坦诚工程边界）生成 \(count) 道项目题写入 data/bank.json（先备份，不写 .export-pending.json）；若已登记文档缺少新增或宏观/高阶题，主链路题补对应旅程 `📌 面试呼应` 卡片、宏观/高阶题同步补入「宏观视角与业务 Leader 面复盘」及末节「项目通用与高阶问题」`> 📌 **面试呼应**` 卡片，最后运行 python3 tools/library.py validate --check-doc-coverage 校验通过。"
        case .allInOne:
            "执行「一步全流程（\(selectedMode.title)）」：按顺序完成源码测绘、\(selectedMode == .bankOnly ? "按 AGENT.md 双层答案规范（兼顾微观主链路与业务 Leader 面宏观题）写入 \(count) 道项目题" : selectedMode == .docsOnly ? "生成/对齐全景学习文档（开篇内外相看导读 + 贯穿全程一号案例 + 行号级源码落点 + 3–8 行关键代码摘录 + 旅程尾核心数据/状态/存储小表；第二部分含 1–3、4. 宏观视角与业务 Leader 面复盘及 5. 项目通用与高阶问题 `📌 面试呼应` 卡片，100% 覆盖活跃题）" : "生成全景学习文档（开篇内外相看导读 + 贯穿全程一号案例 + 行号级源码落点 + 3–8 行关键代码摘录 + 旅程尾核心数据/状态/存储小表 + 第二部分宏观视角与业务 Leader 面复盘）+ 按 AGENT.md 双层答案规范（兼顾微观主链路与宏观 Leader 面题型）写入 \(count) 道互嵌题号项目题（主链路与第二部分末节均以 `📌 面试呼应` 卡片 100% 覆盖）")（动画 SVG：\(svgLine)），写入前备份（不写 .export-pending.json）并运行 python3 tools/library.py validate --check-doc-coverage 验收。"
        case .incrementalUpdate:
            "执行「项目更新后的增量同步（严禁覆盖重跑）」：先对照 last_synced_commit 做 git diff 评估受影响模块；复用已有文档 id 按受影响章节增量修订（清理废弃 SVG，并同步更新第二部分「宏观视角与业务 Leader 面复盘」中的选型、踩坑、量化与复盘结论，仅架构推倒重写才备份后重绘）；题库严格四分类处理——未受影响旧题保留原样、实现变化旧题保原 id 与历史（user_edited 题先列 diff 确认）、新增考点从 max+1 分配 id 与 display_number 并同步补入对应旅程或末节「项目通用与高阶问题」的 `> 📌 **面试呼应**` 卡片、已删除代码对应旧题标 status:\"deprecated\" 绝不硬删并移除文档卡片；同时按 linked_project_ids 复核受影响的联动八股（含已标 answer_optimized 的题）；更新 last_synced_commit / updated_at 后运行 python3 tools/library.py validate --check-doc-coverage。"
        }
        let existingBlock = (options.stage == .incrementalUpdate && !existingContext.isEmpty) ? "\n\n现有建库基线（增量同步严禁覆写旧 ID）：\n\(existingContext)" : ""
        let focusLine = focus.isEmpty ? "" : "\n- 额外考察重点：\(focus)"

        return """
        请在 Way2Offer 资料库「\(root.path)」内完成项目源码建库/同步任务。

        请严格按以下 Skill、领域专精指南与库内规范执行（无需额外安装，直接读取文件即可）：
        - 主流程 Skill：\(skillPath)
        - 领域专精指南（\(options.domain.title)）：\(profilePath)
        - 业务与单答案排版规范：\(agentRulePath)
        - 数据格式与 Schema：\(formatRulePath)、\(bankSchemaPath)、\(projectDocsSchemaPath)

        目标项目：
        \(projectSummary)\(existingBlock)

        本次执行参数：
        - 执行阶段：\(options.stage.title)
        - 目标题量：\(count) 题
        - 具体任务：\(stageGoal)\(focusLine)
        """
    }

    func copyProjectBootstrapPrompt(
        projectID: String? = nil,
        mode: InterviewProjectBootstrapMode? = nil,
        options: InterviewBootstrapOptions = .init()
    ) {
        if let root {
            _ = InterviewLibrary.syncMissingAgentTemplates(in: root)
        }
        guard let text = projectBootstrapPrompt(projectID: projectID, mode: mode, options: options) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = "已复制「\(options.domain.title) · \(options.stage.title)」指令，可直接粘贴给任意 Coding Agent。"
    }

    var externalImportPrompt: String? {
        guard let root else { return nil }
        return """
        在 Way2Offer 资料库目录「\(root.path)」内，按库内规则执行一次面经导入。指令后附面经原文。

        自动使用 way2offer-import Skill，无需再让我手动调用或逐步确认。
        先完整读取资料库内 .agents/skills/way2offer-import/SKILL.md，并按其中流程执行；
        若你的工具没有原生 Skill 调用功能，直接读取该文件并执行同一流程。
        业务规则以库内 AGENT.md 为准，数据格式以 资料格式.md 为准，不自行另拟导入规则。

        完成原文覆盖、逐题检索去重、项目源码核验与背诵版单答案后，使用 v2 导入包，
        按 Skill 完成预览、携带 preview_token 正式入库、validate、逐题读回审查及 finalize。
        无法判断或核验的项目保留待处理，并如实报告；不得伪报完成。
        导入仅更新资料库，完成后告诉我回 Way2Offer 点刷新即可。

        以下是本次面经：
        """
    }

    func externalInterviewImportPrompt(
        isPersonal: Bool,
        projectIDs: [String] = [],
        experienceIDs: [String] = [],
        previewBeforeCommit: Bool = true,
        linkProjects: Bool = true,
        generatePersonalSpokenAnswers: Bool = true
    ) -> String? {
        guard var base = externalImportPrompt else { return nil }
        var extras: [String] = []
        if isPersonal {
            var lines: [String] = [
                "本次面经为「我的真实面经（个人面经）」，请严格按以下独立逻辑执行：",
                "1. **问题全部单独保留，只关联知识库已有题（严禁新建或改写题库题）**：先从面经原文中逐条提取面试官问过的全部问题，全部保留在个人面经 `items[]` 中；知识库中暂无对应题的问题也照常保留（`linked_question_ids: []`），绝不新建题库卡、绝不改写旧题答案。",
                "2. **提取题目后，必须先让我逐题标记项目关联**：把提取出的编号题单和下方已登记项目/经历列表发给我，等我明确标记「哪些题关联了哪些项目/经历」后，再对标记了项目/经历的题检索对应项目的题库题并写入该题的 `project_ids` / `experience_ids` 和 `linked_question_ids`。"
            ]
            if generatePersonalSpokenAnswers {
                lines.append("3. **导入时直接逐题写好第一人称口述参考回答（写入 `items[].note`）**：结合本场原问及追问、已关联的八股题卡与追问、已标记项目的题卡/全景文档（必要时核对 `source_root` 源码）和 `个人简历/`，为每道题撰写上场可直接开口说的第一人称自然口语短段回答（单点题 250–450 字、多追问/项目+八股综合题 450–800 字，忌僵硬「一、二、三」模板大纲与清单体；**必须像八股答案一样用 `**加粗**` 精准标出每段核心结论、关键机制与量化指标**，每题约 4–9 处短词组方便扫读，类名/命令/复杂度用反引号，中文引号与括号放 `**` 外防裸星号；若原文含现场失分复盘，直接将纠偏后的正确说法写成口述稿，需要记住的坑放末尾 1 句 `**复盘提醒**：...`；算法手撕题 `note` 写解题思路 + 边界/并发追问口述；严禁编造或硬凑未涉及项目）。")
                lines.append("4. **仅累计被关联题的个人面经次数（最高优先级）**：使用个人面经 v2 导入包格式（`source.is_personal: true`、`company`、`role`、`round`、`interview_date`、`project_review_status: \"confirmed\"` 与 `items[]`），依次运行 `python3 tools/library.py import <包路径> --personal --dry-run` -> `--personal --preview-token <令牌>` -> `validate` -> `finalize`。")
            } else {
                lines.append("3. **仅累计被关联题的个人面经次数（最高优先级）**：使用个人面经 v2 导入包格式（`source.is_personal: true`、`company`、`role`、`round`、`interview_date`、`project_review_status: \"confirmed\"` 与 `items[]`），依次运行 `python3 tools/library.py import <包路径> --personal --dry-run` -> `--personal --preview-token <令牌>` -> `validate` -> `finalize`。")
            }
            if !projects.isEmpty {
                let list = projects.map { "「\($0.text("name"))」（id: \($0.text("id"))）" }.joined(separator: "、")
                lines.append("当前已登记项目：\(list)")
            }
            if !experiences.isEmpty {
                let list = experiences.map { e -> String in
                    let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                    return "[\(kind)] 「\(e.text("name"))」（id: \(e.text("id"))）"
                }.joined(separator: "、")
                lines.append("当前已登记实习/正职：\(list)")
            }
            extras.append(lines.joined(separator: "\n"))
        } else {
            extras.append("本次为「他人面经（通用八股）」：仅提炼通用八股与算法考点；严禁新增、匹配或累计任何已登记项目题或实习/正职题，预览与正式入库命令不要传入 `--project-interview`、`--experience-interview` 或 `--personal`。")
            if previewBeforeCommit {
                extras.append("请先给我看拆分与匹配预览（复用哪些旧题、拟新增哪些题、哪些跳过不建卡），等我批准后再正式入库。")
            }
            if linkProjects && (!projects.isEmpty || !experiences.isEmpty) {
                extras.append("本次导入产生的八股题，保持通用 `answer` 与 `memorization_answer` 纯净；若命中已登记项目或实习/正职的真实落点，按 AGENT.md 写入结构化 `practice_links`（含 `kind`/`entity_id`/`entity_name`/`content`/`oral_hook`/`question_ids`）并同步 `linked_project_ids`/`linked_experience_ids`（未命中不硬凑，不改变原分类）。")
            }
        }
        if !extras.isEmpty, let range = base.range(of: "以下是本次面经：") {
            base.insert(contentsOf: extras.joined(separator: "\n\n") + "\n\n", at: range.lowerBound)
        }
        return base
    }

    func externalPersonalBatchAnswerPrompt(for interview: PersonalInterview) -> String? {
        guard let root else { return nil }
        let projNames = Dictionary(projects.map { ($0.text("id"), $0.text("name")) }, uniquingKeysWith: { first, _ in first })
        let expNames = Dictionary(experiences.map { ($0.text("id"), $0.text("name")) }, uniquingKeysWith: { first, _ in first })
        let qMap = cachedQuestionsByID
        var lines: [String] = [
            "请在 Way2Offer 资料库目录「\(root.path)」内，为已入库的个人真实面经「\(interview.sourceName.isEmpty ? interview.displayTitle : interview.sourceName)」（id: `\(interview.id)`）逐题编写/升级第一人称口述参考回答，写入每题的 `items[].note` 并保留原有 `raw_text`、逐题 `project_ids` / `experience_ids` 与 `linked_question_ids`。",
            "",
            "写作与入库要求：",
            "1. 先读取 `.agents/skills/way2offer-import/SKILL.md`、`个人简历/`、`项目文档/` 以及 `data/bank.json` 中下方关联的八股与项目题卡（必要时核对 `source_root` 源码），严禁编造数字、组件或硬凑未涉及项目；",
            "2. 每道题严格采用「面试现场第一人称口述直答风」：先 1–2 句直给核心结论，再用 2–4 个自然连贯的口语短段逐个接住面试官原问与追问，深度融合八股原理与涉及项目真实实战（单点题 250–450 字，多追问或八股+项目综合题 450–800 字；忌「一、二、三」大纲与 `- **关键词**：` 清单体）；**必须像八股答案一样强化视觉重点**——每段用 `**加粗**` 精准标出核心结论、关键机制、区分点与量化指标（每题约 4–9 处短词组方便扫读，忌通篇无加粗或整句大段加粗），类名/命令/复杂度用反引号（忌 `$...$` LaTeX，中文引号与括号放 `**` 外防裸星号）；若原有 `note` 含现场失分诊断，请直接融成正确口述说法并在末尾用 1 句 `**复盘提醒**：...` 标注；算法手撕题 `note` 写解题思路 + 边界/并发追问口述；",
            "3. 写完后使用个人面经 v2 导入包原地覆盖重导（严禁新建或改写题库题）：依次执行 `python3 tools/library.py import <包路径> --personal --dry-run` -> `--personal --preview-token <令牌>` -> `validate` -> `finalize`。",
            "",
            "本场题目与关联清单（共 \(interview.items.count) 题）："
        ]
        for (idx, it) in interview.items.enumerated() {
            var meta: [String] = []
            if !it.projectIDs.isEmpty {
                meta.append("项目：\(it.projectIDs.map { projNames[$0] ?? $0 }.joined(separator: "、"))")
            }
            if !it.experienceIDs.isEmpty {
                meta.append("经历：\(it.experienceIDs.map { expNames[$0] ?? $0 }.joined(separator: "、"))")
            }
            if !it.linkedQuestionIDs.isEmpty {
                let ids = it.linkedQuestionIDs.map { qMap[$0]?.displayID ?? $0 }.joined(separator: ", ")
                meta.append("关联题：\(ids)")
            }
            let suffix = meta.isEmpty ? "" : "（\(meta.joined(separator: "｜"))）"
            lines.append("\(idx + 1). \(it.rawQuestion)\(suffix)")
        }
        return lines.joined(separator: "\n")
    }

    func externalBulkBankImportPrompt(
        projectIDs: [String] = [],
        experienceIDs: [String] = [],
        preserveExistingAnswers: Bool = true,
        batchSize: Int = 20,
        linkProjects: Bool = true
    ) -> String? {
        guard let root else { return nil }
        let safeBatch = min(max(batchSize, 10), 40)
        let projectSet = Set(projectIDs)
        let experienceSet = Set(experienceIDs)
        let matchedProjects = projects.filter { projectSet.contains($0.text("id")) }
        let matchedExperiences = experiences.filter { experienceSet.contains($0.text("id")) }
        var scopeHints: [String] = []
        if !matchedProjects.isEmpty {
            let list = matchedProjects.map { p -> String in
                let src = p.text("source_root").isEmpty ? "（未填写源码目录）" : p.text("source_root")
                return "\(p.text("name"))（id: \(p.text("id"))，前缀: \(p.text("prefix"))，源码: \(src)）"
            }.joined(separator: "；")
            scopeHints.append("优先归属项目：\(list)")
        } else if projects.isEmpty {
            scopeHints.append("当前尚未登记项目；若导入材料包含项目题，请先向我确认项目名称、题号前缀与可选源码路径并登记到 bank.json 的 projects。")
        } else {
            let list = projects.map { "\($0.text("name"))（id: \($0.text("id"))，前缀: \($0.text("prefix"))）" }.joined(separator: "、")
            scopeHints.append("已登记项目：\(list)；若材料涉及未登记项目，先向我确认后再登记，严禁产生孤儿 project_id。")
        }
        if !matchedExperiences.isEmpty {
            let list = matchedExperiences.map { e -> String in
                let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                let ws = e.text("workspace_root").isEmpty ? "（未填写工作区目录）" : e.text("workspace_root")
                return "[\(kind)] \(e.text("name"))（id: \(e.text("id"))，前缀: \(e.text("prefix"))，工作区: \(ws)）"
            }.joined(separator: "；")
            scopeHints.append("优先归属实习/正职（section 写 \"实习/正职\" 并填 experience_id）：\(list)")
        } else if !experiences.isEmpty {
            let list = experiences.map { e -> String in
                let kind = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
                return "[\(kind)] \(e.text("name"))（id: \(e.text("id"))，前缀: \(e.text("prefix"))）"
            }.joined(separator: "、")
            scopeHints.append("已登记实习/正职：\(list)；如材料含对应经历题请按需匹配，严禁产生孤儿 experience_id。")
        }
        let projectHint = scopeHints.joined(separator: "\n- ")
        let answerRule = preserveExistingAnswers
            ? "原笔记已有答案时，保留其正确核心内容，按 Way2Offer 单一背诵版 Markdown（结论先行、结构化分点、末尾 1 句 **注意/边界**；项目题与实习/正职题至少附 2 条深挖追问，八股题按需配置无上限追问以承接相关但主答案未直接覆盖的延伸问题）清洗整理；缺失答案时再补全。"
            : "统一按 Way2Offer 单一背诵版 Markdown 口径重写精炼答案（结论先行、结构化分点、末尾 1 句 **注意/边界**；项目题与实习/正职题至少附 2 条深挖追问，八股题按需配置无上限追问以承接相关但主答案未直接覆盖的延伸问题）。"
        let linkageRule = linkProjects
            ? "\n7. **八股项目实战联动与实习/正职联动（结构化 `practice_links`）**：先盘点已登记项目的 `source_root`、实习/正职工作区与已登记文档/题目；保持通用 `answer` 与 `memorization_answer` 纯净，仅当某经历真实落地了该技术点时，写入结构化 `practice_links`（含 `kind`/`entity_id`/`entity_name`/`content`/`oral_hook`/`question_ids`，真实类/配置用行内代码）并同步 `linked_project_ids`/`linked_experience_ids`，严禁硬凑或编造，且不改变八股的 `section`/`topic`。"
            : ""
        return """
        请在 Way2Offer 资料库目录「\(root.path)」内，帮我把已有的存量题库（八股题 / 项目题 / 笔记）批量导入到 data/bank.json。

        执行前先读取库内规范：
        - 业务规则与八股项目联动规范：\(root.appendingPathComponent("AGENT.md").path)
        - 资料格式与字段要求：\(root.appendingPathComponent("资料格式.md").path)
        - 题库 Schema：\(root.appendingPathComponent("schemas/bank.schema.json").path)
        - 现有题库与主题目录：\(root.appendingPathComponent("data/bank.json").path)

        项目与归属说明：
        - \(projectHint)

        必须严格遵守以下边界与防错铁律：
        1. **先备份再分批入库**：写入前先在 data/backups/ 备份原 bank.json（本流程不写 `.export-pending.json`）；若题目超过 \(safeBatch) 道，按主题每批 \(safeBatch) 题分批写入，每批结束后运行 `python3 tools/library.py validate` 确认零报错再继续，严禁一次塞爆输出导致截断。
        2. **绝不伪造面经次数**：存量整理题不是真实面试场次，`seen_in` 必须置为空数组 `[]`，严禁虚构公司名或面经次数。
        3. **跨库语义去重**：逐题比对现有 bank.json 的 `title` 与 `aliases`；语义相同的不重复新建，仅按需合并有价值的别名或补充缺失要点，并在报告中列出「新增 / 复用合并 / 跳过」明细。
        4. **答案清洗与项目事实底线**：\(answerRule) 若为项目题且缺少源码依据，必须先核验对应 `source_root` 真实代码；无源码可查时仅忠于我提供的原文，严禁编造实现细节。
        5. **适配任意技术方向的分类目录**：八股题 `topic` 须命中 `bank.json` 的 `topic_catalog`（未设置时库内脚本会回退到默认 `topics.json`）；若你的技术方向（如前端、客户端、C++、嵌入式、数据/算法等）不在当前分类中，**注意 `topic_catalog` 一旦存在将完全取代默认 `topics.json`**，必须先保留现有题库依赖的大类与主题（从 `topics.json` 复制合并），再追加新方向的大类与主题数组，确保 `library.py validate` 100% 通过。同时保留原有 `memorization_bank_ids`、其他项目与历史记录；自动跳过目录、纯链接、待办或乱码等非题目内容并向我汇报。
        6. **题干无剧透**：项目题 `title` 须为真实面试官提问口径，不在题干提前泄露内部实现/表名/文件名（带技术词问法放 `aliases`）。\(linkageRule)

        完成后汇总导入结果（新增/合并/跳过题数及 validate 校验状态），提示我回 Way2Offer 点「刷新」。
        以下是我要导入的存量题库（或本地文件路径）：
        """
    }

    func externalKnowledgeBankPrompt(
        mode: InterviewKnowledgeBankMode,
        role: String,
        projectID: String? = nil,
        questionCount: Int = 30,
        extraFocus: String = "",
        memorizationOnly: Bool = false,
        skipOptimized: Bool = true
    ) -> String? {
        guard let root else { return nil }
        let safeCount = min(max(questionCount, 10), 80)
        let roleText = role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "（请根据已登记项目技术栈推断目标岗位，或先向我确认）"
            : role.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetProjects: [InterviewRecord] = projectID.map { id in
            projects.filter { $0.text("id") == id }
        } ?? projects
        let projectSummary: String
        let expSummaryLines = experiences.map { e -> String in
            let eid = e.text("id")
            let kindTitle = (InterviewExperienceKind(rawValue: e.text("kind")) ?? .internship).title
            let ws = e.text("workspace_root").isEmpty ? "（未填写工作区目录）" : e.text("workspace_root")
            let docs = experienceDocs.documents.filter { $0.experienceID == eid }
            let docNote = docs.isEmpty ? "未登记文档" : "已登记文档：" + docs.map(\.title).joined(separator: "、")
            return "- [\(kindTitle)] \(e.text("name"))（id: \(eid)，前缀: \(e.text("prefix"))，工作区: \(ws)，\(docNote)）"
        }
        if targetProjects.isEmpty && expSummaryLines.isEmpty {
            projectSummary = "（当前未登记项目或实习/正职：仅生成/优化高质量通用八股；若希望联动实战，建议先登记项目或实习/正职。）"
        } else {
            let projLines = targetProjects.map { p -> String in
                let pid = p.text("id")
                let src = p.text("source_root").isEmpty ? "（未填写源码目录）" : p.text("source_root")
                let docs = projectDocs.documents.filter { $0.projectID == pid }
                let docNote = docs.isEmpty ? "未登记文档" : "已登记文档：" + docs.map(\.title).joined(separator: "、")
                return "- [项目] \(p.text("name"))（id: \(pid)，前缀: \(p.text("prefix"))，源码: \(src)，\(docNote)）"
            }
            projectSummary = (projLines + expSummaryLines).joined(separator: "\n")
        }
        let focus = extraFocus.trimmingCharacters(in: .whitespacesAndNewlines)
        let focusLine = focus.isEmpty ? "" : "\n- 额外侧重点 / 指定重写题号：\(focus)"

        switch mode {
        case .optimizeAndLinkProjects:
            let scopeLine = memorizationOnly
                ? "**仅优化已加入背诵题库（`data/bank.json` 的 `memorization_bank_ids`）的八股题**；未加入背诵题库的题目保持不动。"
                : "覆盖全部八股题库（`section == \"八股\"`）。"
            let skipLine = skipOptimized
                ? "**默认跳过已标记 `\"answer_optimized\": true`（或非空 `\"answer_optimized_at\"`）的题目**，避免重复改写；但若我在上方「额外侧重点 / 指定重写题号」或后续对话中单独点名了某题，则强制重新优化该题。"
                : "本次不跳过已优化标记，对范围内全部八股重新审阅优化。"
            return """
            请在 Way2Offer 资料库目录「\(root.path)」内，对我现有的八股题库进行「答案润色 + 项目实战联动」批量优化。

            执行前先完整读取库内规范：
            - 业务规则与八股项目联动规范：\(root.appendingPathComponent("AGENT.md").path)
            - 资料格式与字段要求：\(root.appendingPathComponent("资料格式.md").path)
            - 现有题库：\(root.appendingPathComponent("data/bank.json").path)

            本次优化范围与过滤规则：
            - 范围：\(scopeLine)
            - 去重跳过：\(skipLine)\(focusLine)
            - 可联动的已登记项目：
            \(projectSummary)

            执行步骤与防错铁律：
            1. **先盘点项目真实技术落点**：只读上述项目的 `source_root` 源码、已登记项目文档及已有项目题，整理一份「项目技术栈与真实落点清单」（例如线程池参数配置、Kafka 分区与防消息堆积、Redis 缓存/分布式锁、状态机/幂等、RAG/Agent 调度等具体落点与真实代码符号）。
            2. **按单答案规范润色、精准联动并打标**：逐批审阅范围内的目标八股题（每批建议 15–25 题）：
               - 严格按 `AGENT.md`「双层答案规范」同步写齐 `answer`（详细解析）与 `memorization_answer`（口述速答）：`answer` 保持通俗讲透、篇幅克制（单点小题 250–450 字、综合大题 600–950 字、含项目联动可至约 1100 字）、覆盖题干与 `aliases` 全部子问、分点限 1–2 句、抽象机制配极简小例子并讲清高频“为什么”、末尾 1 句 `**避坑**`/`**注意**` 收口（移除旧 `boundaries`）；同时基于 `answer` 提炼 220–320 字口语当量（约 55–75 秒说完）的第一人称自然口语短段写入 `memorization_answer`（1 句总括 + 自然串联关键机制/核心参数与因果细节 + 1 句收口/留追问钩子，忌“一、二、三”大纲体），均严格遵守 CommonMark 防裸星号铁律。
               - **仅当**某已登记项目在真实源码/文档中确实落地了该八股考点时，保持通用 `answer` 与 `memorization_answer` 纯净，并将 2–4 句实战落点写入结构化 `practice_links`（含 `kind: "project"`、`entity_id`、`entity_name`、`content`、1 句 `oral_hook` 口述收口与可选 `question_ids`），同时维护 `linked_project_ids`（若为历史内联联动，可先运行 `python3 tools/library.py migrate-practice-links`）。
               - **严禁硬凑与编造**：项目未用到的技术点坚决不加联动段；所有参数、类名与配置必须有源码/文档依据。
               - **写入优化状态标记**：每完成一道题的优化（无论是否命中项目联动），均在该题写入 `"answer_optimized": true` 与 `"answer_optimized_at": "<今天日期 YYYY-MM-DD>"`，以便后续全局优化自动跳过。
               - **分类不串味**：保留原题 `id`、`seen_in`、`section: "八股"`、`project_id: null`、`topic` 与用户 `memorization_bank_ids`。
            3. **备份、原子写入与校验**：写库前在 `data/backups/` 备份 `data/bank.json`，采用临时文件原子替换，完成后运行 `python3 tools/library.py validate` 确认零报错。

            完成后汇总：本次实际优化题数、自动跳过的已优化题数、新增项目实战联动的题号与对应项目清单，并提示我回 Way2Offer 点「刷新」。
            """
        case .addOralAnswers:
            let scopeLine = memorizationOnly
                ? "**仅处理已加入背诵题库（`data/bank.json` 的 `memorization_bank_ids`）的八股题**；未加入背诵题库的题目保持不动。"
                : "覆盖全部八股题库（`section == \"八股\"`）。"
            let skipLine = skipOptimized
                ? "**默认跳过已有非空 `memorization_answer` 的题目**，仅增量补齐缺失口述速答的题；但若我在上方「额外侧重点 / 指定重写题号」中单独点名了某题，则强制重写该题的 `memorization_answer`。"
                : "本次不跳过已有口述速答，对范围内全部八股重新打磨 `memorization_answer`。"
            return """
            请在 Way2Offer 资料库目录「\(root.path)」内，为我现有的八股题库增量补齐「口述速答（`memorization_answer`）」，用于面试现场约 1 分钟开口直答。

            执行前先完整读取库内规范：
            - 双层答案规范（重点看 `memorization_answer` 口述速答要求）：\(root.appendingPathComponent("AGENT.md").path)
            - 资料格式与字段要求：\(root.appendingPathComponent("资料格式.md").path)
            - 现有题库：\(root.appendingPathComponent("data/bank.json").path)

            本次范围与过滤规则：
            - 范围：\(scopeLine)
            - 去重跳过：\(skipLine)\(focusLine)

            执行步骤与防错铁律：
            1. **只补口述层、不动现有详解**：按每批 15–25 题审阅目标八股题的 `title`、`aliases` 与现有 `answer`，只提炼并写入 `memorization_answer` 字段；**严格保留原题 `answer`、`answer_optimized`、`seen_in`、`topic`、`followups`、`memorization_bank_ids` 及全部其他字段原样不变**。
            2. **口述速答写作标准**：
               - 控制在 **220–320 字口语当量**（约 55–75 秒说完，短题适当收紧），**第一人称自然口语短段（2–3 段）**，拿到即可直接张嘴讲给面试官听；
               - 固定节奏：1 句大白话总括结论 → 自然串联最提分的底层机制、关键参数/命令/数据结构与因果细节（严禁“一、二、三”模板大纲、条列百科或干瘪电报体）→ 1 句自然收口（含避坑、原答案已验证的项目落点或引追问钩子）；
               - 事实严格以该题现有 `answer` 为准，绝不编造新指标或未涉及的项目经历；代码/命令/类名用反引号 `` `...` ``，核心得分词适度 `**加粗**`（遵守 CommonMark 防裸星号铁律）。
            3. **备份、原子写入与校验**：写库前在 `data/backups/` 备份 `data/bank.json`，采用临时文件原子替换（不写 `.export-pending.json`），每批完成后运行 `python3 tools/library.py validate` 确认零报错。

            完成后汇总：本次补齐/重写口述速答的题数、自动跳过的题数，并展示 2–3 道代表性口述样例，提示我回 Way2Offer 点「刷新」。
            """
        case .bootstrapFromScratch:
            return """
            请在 Way2Offer 资料库目录「\(root.path)」内，帮我从 0 建立一份面向目标岗位的八股题库，并与已登记项目的真实技术落点做深度联动。

            执行前先完整读取库内规范：
            - 业务规则与八股项目联动规范：\(root.appendingPathComponent("AGENT.md").path)
            - 资料格式与字段要求：\(root.appendingPathComponent("资料格式.md").path)
            - 现有题库与主题目录：\(root.appendingPathComponent("data/bank.json").path)

            建库参数：
            - 目标岗位/方向：\(roleText)
            - 目标题量：约 \(safeCount) 道高频核心八股\(focusLine)
            - 可联动的已登记项目：
            \(projectSummary)

            执行步骤与防错铁律：
            1. **确认分类与项目落点**：先盘点已登记项目的源码/文档提炼真实技术落点清单；同时检查 `data/bank.json` 的 `topic_catalog`（无该字段时参考 `topics.json`）。若目标岗位方向不在默认目录中，**注意 `topic_catalog` 一旦存在将完全取代 `topics.json`**，须先复制保留现有题库依赖的大类再追加新方向，然后再建题。
            2. **先出大纲再分批写入**：围绕「岗位高频主线 + 项目真实用到的中间件/并发/框架底层」规划约 \(safeCount) 道题（与现有题库语义去重），按每批 15–20 题分批写入 `data/bank.json`（先备份到 `data/backups/`，不写 `.export-pending.json`），每批结束后运行 `python3 tools/library.py validate`。
            3. **双层答案（口述速答 + 详细解析）+ 项目实战联动 + 优化标记**：
               - 通用部分严格按 `AGENT.md`「双层答案规范」同步编写 `answer`（详细解析）与 `memorization_answer`（220–320 字口语当量的第一人称口述速答，约 1 分钟说完、带关键机制细节、忌大纲体）。
               - 命中已登记项目真实落点的题目，保持通用 `answer` 与 `memorization_answer` 纯净，将 2–4 句实战落点与 1 句 `oral_hook` 写入结构化 `practice_links` 并同步 `linked_project_ids`（写清场景、真实配置/选型与兜底，绝不硬凑或编造）。
               - 所有初次生成的八股题 `section` 为 `"八股"`、`project_id` 为 `null`、`seen_in` 固定为 `[]`（绝不伪造面经次数），并写入 `"answer_optimized": true` 与 `"answer_optimized_at": "<今天日期 YYYY-MM-DD>"`。

            完成后汇总：新增题数、分类分布、含项目实战联动的题号清单及 `validate` 结果，并提示我回 Way2Offer 点「刷新」。
            """
        }
    }

    func copyKnowledgeBankPrompt(
        mode: InterviewKnowledgeBankMode,
        role: String,
        projectID: String? = nil,
        questionCount: Int = 30,
        extraFocus: String = "",
        memorizationOnly: Bool = false,
        skipOptimized: Bool = true
    ) {
        guard let text = externalKnowledgeBankPrompt(
            mode: mode,
            role: role,
            projectID: projectID,
            questionCount: questionCount,
            extraFocus: extraFocus,
            memorizationOnly: memorizationOnly,
            skipOptimized: skipOptimized
        ) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notice = "已复制「\(mode.title)」指令，可直接粘贴给任意外部 Coding Agent。"
    }

    func externalDocRefactorPrompt(
        projectID: String? = nil,
        includeSVG: Bool = false,
        syncMissingQuestions: Bool = true
    ) -> String? {
        guard let root else { return nil }
        let projectHint: String
        if let projectID, let p = projects.first(where: { $0.text("id") == projectID }) {
            let src = p.text("source_root").isEmpty ? "（未填写源码目录）" : p.text("source_root")
            projectHint = "目标项目：\(p.text("name"))（id: \(projectID)，前缀: \(p.text("prefix"))，源码: \(src)）"
        } else {
            projectHint = "请先在 bank.json 的 projects 中确认目标项目（若尚未登记，先向我确认项目名、题号前缀与可选源码路径）。"
        }
        let svgRule = includeSVG
            ? "开启：核心机制单元手写纯标准循环动画 SVG（禁 <foreignObject>/<script>，存同级 assets/ 并用 ./assets/xxx.svg 引用）。"
            : "关闭：优先保留/优化原文档图示，链路图统一用纵向 Mermaid flowchart TD（不强行手写动画 SVG，加快改造速度）。"
        let questionRule = syncMissingQuestions
            ? "若原文档包含题库里尚未收录的核心考点，先列出拟新增清单并一并按规范补写入 bank.json（先备份，seen_in 为 []），再与文档内 `📌 面试呼应` 题号 1:1 对齐。"
            : "仅对齐 bank.json 中该项目已存在的题号，本次不新增题目；文档里暂无对应题号的考点标注「待补题」供我后续处理。"
        return """
        请在 Way2Offer 资料库目录「\(root.path)」内，帮我把已有的项目学习文档按 Way2Offer 全景学习文档结构进行改造，并登记支持 Obsidian 双链同步。

        执行前先读取以下参考规范：
        - 建库与文档规范：\(root.appendingPathComponent(".agents/skills/way2offer-project-bootstrap/SKILL.md").path)
        - 学习文档结构模板：\(root.appendingPathComponent("templates/项目学习文档模板.md").path)
        - Mermaid 图示规范：\(root.appendingPathComponent("templates/mermaid-examples.md").path)

        目标项目：
        - \(projectHint)

        改造边界与防错铁律：
        1. **绝不覆盖原文件**：只读我提供的原始文档，默认在资料库「\(AppStoragePaths.interviewProjectDocsStorageFolder)/<项目名>系统全景学习文档.md」输出改造稿，并原子更新 `data/project-docs.json`（`mode: "copied"`，保留其他已登记文档）。
        2. **零有效信息丢失 + 事实核验**：完整保留原文档中的有效架构、代码符号、压测数据与排障经验；若项目配置了 `source_root` 且原文档存在过时描述，以真实源码为准并在汇报中列出「已修正的过时点」；无源码目录时严格忠于原文档，绝不脑补。
        3. **结构重构与 Obsidian 双链兼容**：按「开头 `## 目录`（使用 `[[#完整标题|显示名]]`）+ 第一部分置身之内（主链路旅程，每节写透源码落点/反问思考/边界兜底，末尾嵌 `📌 面试呼应 <前缀>-00X`）+ 第二部分置身事外（固定只留 1. 模块边界表、2. 核心机制对比、3. 排障速查表、4. 项目通用问题——第 4 节直接排列高阶/评测/通用题的标准 `> 📌 **面试呼应**` 卡片，不写冗长复盘大段）」重组，确保该项目全部活跃题号 100% 覆盖；**所有正文标题（# ~ ####）严禁使用行内反引号**，避免 Obsidian 锚点跳转失效。
        4. **图片与图表防断链**：原文档引用的本地图片必须拷贝到输出文档同级 `assets/` 并改为相对路径 `![图注](./assets/xxx)`，防止同步 Obsidian 后断图；Mermaid 链路图统一用纵向 `flowchart TD`、换行用 `<br/>`、含特殊符号的边标签用双引号 `|"..."|`。动画 SVG：\(svgRule)
        5. **题号对齐策略**：\(questionRule)

        完成后运行 `python3 tools/library.py validate --check-doc-coverage`，汇报改造后的文档路径、保留/修正要点、题号覆盖情况与图片检查结果，提示我回 Way2Offer 点「刷新」。
        以下是我要改造的原文档路径或正文内容：
        """
    }

    @discardableResult
    func importResumes(urls: [URL]) throws -> [InterviewResume] {
        let repo = try requireRepository()
        guard !urls.isEmpty else { return [] }
        var registry = try InterviewResumes.load(from: repo.root)
        let fm = FileManager.default
        let storageDir = repo.root.appendingPathComponent(AppStoragePaths.interviewResumesStorageFolder)
        try fm.createDirectory(at: storageDir, withIntermediateDirectories: true)

        var added: [InterviewResume] = []
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let standardized = url.resolvingSymlinksInPath().standardizedFileURL
            let ext = standardized.pathExtension.lowercased()
            guard InterviewResumes.allowedExtensions.contains(ext) else {
                throw InterviewError.message("不支持的简历格式（.\(ext.isEmpty ? "无扩展名" : ext)），请导入 PDF、Markdown、TXT 或图片。")
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir), !isDir.boolValue else {
                throw InterviewError.message("找不到简历文件：\(standardized.lastPathComponent)")
            }
            let id = UUID().uuidString.lowercased()
            let storedFile = "\(id).\(ext)"
            let dest = storageDir.appendingPathComponent(storedFile)
            try Data(contentsOf: standardized).write(to: dest, options: .atomic)
            let rawTitle = standardized.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            let item = InterviewResume(
                id: id,
                title: rawTitle.isEmpty ? "个人简历" : rawTitle,
                storedFile: storedFile,
                fileExtension: ext,
                addedAt: InterviewClock.timestamp()
            )
            added.append(item)
        }
        registry.resumes.insert(contentsOf: added, at: 0)
        try InterviewResumes.save(registry, to: repo.root)
        resumes = registry.resumes
        notice = "已导入 \(added.count) 份简历。"
        return added
    }

    func renameResume(id: String, to newTitle: String) throws {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw InterviewError.message("简历名称不能为空。") }
        let repo = try requireRepository()
        var registry = try InterviewResumes.load(from: repo.root)
        guard let idx = registry.resumes.firstIndex(where: { $0.id == id }) else { return }
        guard registry.resumes[idx].title != trimmed else { return }
        registry.resumes[idx].title = trimmed
        try InterviewResumes.save(registry, to: repo.root)
        resumes = registry.resumes
        notice = "简历已重命名。"
    }

    func deleteResume(id: String) throws {
        let repo = try requireRepository()
        var registry = try InterviewResumes.load(from: repo.root)
        guard let idx = registry.resumes.firstIndex(where: { $0.id == id }) else { return }
        let removed = registry.resumes.remove(at: idx)
        if let fileURL = InterviewResumes.resolvedFileURL(for: removed, libraryRoot: repo.root) {
            try? FileManager.default.removeItem(at: fileURL)
        }
        try InterviewResumes.save(registry, to: repo.root)
        resumes = registry.resumes
        notice = "已删除简历「\(removed.title)」。"
    }

    func reorderResumes(_ orderedIDs: [String]) throws {
        let repo = try requireRepository()
        var registry = try InterviewResumes.load(from: repo.root)
        let byID = Dictionary(uniqueKeysWithValues: registry.resumes.map { ($0.id, $0) })
        let reordered = orderedIDs.compactMap { byID[$0] }
        guard reordered.count == registry.resumes.count, reordered != registry.resumes else { return }
        registry.resumes = reordered
        try InterviewResumes.save(registry, to: repo.root)
        resumes = registry.resumes
    }

    func reorderProjectDocs(_ orderedIDs: [String]) throws {
        let repo = try requireRepository()
        var registry = try InterviewProjectDocs.load(from: repo.root)
        let byID = Dictionary(uniqueKeysWithValues: registry.documents.map { ($0.id, $0) })
        let reordered = orderedIDs.compactMap { byID[$0] }
        guard reordered.count == registry.documents.count, reordered != registry.documents else { return }
        registry.documents = reordered
        try InterviewProjectDocs.save(registry, to: repo.root)
        try reload()
        onLibraryMutated?()
    }

    func reorderExperienceDocs(_ orderedIDs: [String]) throws {
        let repo = try requireRepository()
        var registry = try InterviewExperienceDocs.load(from: repo.root)
        let byID = Dictionary(uniqueKeysWithValues: registry.documents.map { ($0.id, $0) })
        let reordered = orderedIDs.compactMap { byID[$0] }
        guard reordered.count == registry.documents.count, reordered != registry.documents else { return }
        registry.documents = reordered
        try InterviewExperienceDocs.save(registry, to: repo.root)
        try reload()
        onLibraryMutated?()
    }
}


enum InterviewProjectDomain: String, CaseIterable, Identifiable, Sendable {
    case backend
    case aiAgent
    case frontend
    case client
    case general

    var id: Self { self }

    var title: String {
        switch self {
        case .backend: "后端 / 分布式"
        case .aiAgent: "AI / Agent"
        case .frontend: "前端 / Web"
        case .client: "客户端 / 移动端"
        case .general: "通用项目"
        }
    }

    var profileFileName: String {
        switch self {
        case .backend: "backend.md"
        case .aiAgent: "ai-agent.md"
        case .frontend: "frontend.md"
        case .client: "client.md"
        case .general: "general.md"
        }
    }
}

enum InterviewBootstrapStage: String, CaseIterable, Identifiable, Sendable {
    case outline
    case docs
    case bank
    case allInOne
    case incrementalUpdate

    var id: Self { self }

    var title: String {
        switch self {
        case .outline: "1. 测绘大纲"
        case .docs: "2. 生成文档"
        case .bank: "3. 写入题库"
        case .allInOne: "一步全流程"
        case .incrementalUpdate: "增量同步更新"
        }
    }

    var hint: String {
        switch self {
        case .outline: "先梳理源码主链路与考点大纲，不改题库。"
        case .docs: "按确认后的大纲生成全景学习文档。"
        case .bank: "逐题核验源码并写入题库与追问。"
        case .allInOne: "一次性完成测绘、文档与题库入库。"
        case .incrementalUpdate: "按最新变更增量更新文档与题库，保留原有题号与练习记录。"
        }
    }
}

struct InterviewBootstrapOptions: Equatable, Sendable {
    var domain: InterviewProjectDomain = .backend
    var stage: InterviewBootstrapStage = .outline
    var questionCount: Int = 15
    var includeSVG: Bool = true
    var extraFocus: String = ""
}

enum InterviewKnowledgeBankMode: String, CaseIterable, Identifiable, Sendable {
    case optimizeAndLinkProjects
    case addOralAnswers
    case bootstrapFromScratch

    var id: Self { self }

    var title: String {
        switch self {
        case .optimizeAndLinkProjects: "优化已有八股 · 联动项目"
        case .addOralAnswers: "补齐口述速答"
        case .bootstrapFromScratch: "从 0 生成岗位八股"
        }
    }

    var hint: String {
        switch self {
        case .optimizeAndLinkProjects:
            "按规范润色现有八股并同步补齐口述速答与项目实战联动。"
        case .addOralAnswers:
            "保留现有详细解析，增量补齐约 1 分钟说完的第一人称面试口述速答。"
        case .bootstrapFromScratch:
            "按目标岗位与已登记项目从 0 生成高频八股题库。"
        }
    }
}
