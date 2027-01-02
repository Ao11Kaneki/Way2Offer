import SwiftUI
import UniformTypeIdentifiers

struct InterviewQuestionDraft {
    var title: String
    var section: String
    var project: String
    var experience: String
    var topic: String
    var algorithmSet: String
    var answer: String
    var summary: String
    var points: String
    var boundaries: String
    var aliases: String
    struct FollowupDraft: Identifiable, Equatable {
        var id = UUID()
        var question: String = ""
        var answer: String = ""
        var seenIn: [String] = []
        var personalSeenIn: [String] = []
        var seen: Int { Set(seenIn).count }
        var personalSeen: Int { Set(personalSeenIn).count }
        var frequencyLabel: String {
            InterviewFollowup(question: question, answer: answer, seenIn: seenIn, personalSeenIn: personalSeenIn).frequencyLabel
        }
        func rawValue(trimmedQuestion: String, trimmedAnswer: String) -> InterviewValue {
            InterviewFollowup(question: trimmedQuestion, answer: trimmedAnswer, seenIn: seenIn, personalSeenIn: personalSeenIn).rawValue
        }
    }
    struct PracticeLinkDraft: Identifiable, Equatable {
        var id = UUID()
        var kind: String = "project"
        var entityID: String = ""
        var entityName: String = ""
        var content: String = ""
        var oralHook: String = ""
        var questionIDsText: String = ""

        var toModel: InterviewPracticeLink? {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let sep = CharacterSet(charactersIn: " ,，、;；\n\t")
            let qids = questionIDsText.components(separatedBy: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return InterviewPracticeLink(kind: kind, entityID: entityID, entityName: entityName, content: trimmed, oralHook: oralHook, questionIDs: qids)
        }
    }
    var followups: [FollowupDraft]
    var practiceLinks: [PracticeLinkDraft] = []
    var answerStatus: String = ""
    var followup1: String {
        get { followups.indices.contains(0) ? followups[0].question : "" }
        set { ensureFollowupSlot(0); followups[0].question = newValue }
    }
    var followupAnswer1: String {
        get { followups.indices.contains(0) ? followups[0].answer : "" }
        set { ensureFollowupSlot(0); followups[0].answer = newValue }
    }
    var followup2: String {
        get { followups.indices.contains(1) ? followups[1].question : "" }
        set { ensureFollowupSlot(1); followups[1].question = newValue }
    }
    var followupAnswer2: String {
        get { followups.indices.contains(1) ? followups[1].answer : "" }
        set { ensureFollowupSlot(1); followups[1].answer = newValue }
    }
    private mutating func ensureFollowupSlot(_ index: Int) {
        while followups.count <= index { followups.append(FollowupDraft()) }
    }
    init(_ q: InterviewQuestion) {
        title = q.title; section = q.section; project = q.project; experience = q.experience; topic = q.topic
        algorithmSet = q.algorithmSet
        answer = q.raw.text("answer"); summary = q.memorizationAnswer
        points = q.points.joined(separator: "\n"); boundaries = q.boundaries.joined(separator: "\n"); aliases = q.raw.strings("aliases").joined(separator: "\n")
        var loaded = q.rawFollowups.map { FollowupDraft(question: $0.question, answer: $0.answer, seenIn: $0.seenIn, personalSeenIn: $0.personalSeenIn) }
        if q.isScopedEntity {
            while loaded.count < 2 { loaded.append(FollowupDraft()) }
        }
        followups = loaded
        practiceLinks = q.practiceLinks.map {
            PracticeLinkDraft(kind: $0.kind, entityID: $0.entityID, entityName: $0.entityName, content: $0.content, oralHook: $0.oralHook, questionIDsText: $0.questionIDs.joined(separator: ", "))
        }
    }
    init(section: String = "八股", project: String = "", experience: String = "", topic: String = "", title: String = "", answer: String = "") {
        self.title = title; self.section = section; self.project = project; self.experience = experience; self.topic = topic
        self.algorithmSet = ""; self.answer = answer; self.summary = ""
        self.points = ""; self.boundaries = ""; self.aliases = ""
        self.followups = (section == "项目" || section == "实习/正职") ? [FollowupDraft(), FollowupDraft()] : []
        self.practiceLinks = []
    }
    func newRecord(projects: [InterviewRecord], experiences: [InterviewRecord] = [], catalog: [String: [String]] = InterviewBankCatalog.topics) throws -> InterviewRecord {
        let cleanedTitle = title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty, InterviewBankCatalog.sections.contains(section) else {
            throw InterviewError.message("请填写标题并选择有效题型。")
        }
        guard !cleanedTopic.isEmpty else { throw InterviewError.message("主题不能为空。") }
        if section == "八股", !catalog.values.flatMap({ $0 }).contains(cleanedTopic.components(separatedBy: "/")[0]) {
            throw InterviewError.message("请选择八股大类下的有效技术主题。")
        }
        if section == "项目", !projects.contains(where: { $0.text("id") == project }) {
            throw InterviewError.message("请选择题目所属的项目。")
        }
        if section == "实习/正职", !experiences.contains(where: { $0.text("id") == experience }) {
            throw InterviewError.message("请选择题目所属的实习/正职经历。")
        }
        var seen = Set<String>()
        let uniqueAliases = lines(aliases).filter { seen.insert($0).inserted }
        if section == "算法" {
            guard algorithmSet.importTrimmed.count <= 80 else {
                throw InterviewError.message("题单名称最多 80 字。")
            }
            var raw: InterviewRecord = [
                "title": .string(cleanedTitle),
                "section": .string("算法"),
                "topic": .string(cleanedTopic),
                "project_id": .null,
                "solutions": .array([]),
                "aliases": .strings(uniqueAliases)
            ]
            if !algorithmSet.importTrimmed.isEmpty {
                raw["algorithm_set"] = .string(algorithmSet.importTrimmed)
            }
            return raw
        }
        let cleanedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedAnswer.isEmpty else {
            throw InterviewError.message("请填写答案，或点击「AI 用内置 Skill 写答案」自动生成。")
        }
        var raw: InterviewRecord = [
            "title": .string(cleanedTitle),
            "section": .string(section),
            "topic": .string(cleanedTopic),
            "project_id": section == "项目" ? .string(project) : .null,
            "answer": .string(cleanedAnswer),
            "aliases": .strings(uniqueAliases),
            "seen_in": .strings([]),
            "answer_status": .string(answerStatus.isEmpty ? "手动新建" : answerStatus)
        ]
        if section == "实习/正职" {
            raw["experience_id"] = .string(experience)
        }
        if !summary.importTrimmed.isEmpty {
            raw["memorization_answer"] = .string(summary.importTrimmed)
        }
        let isScoped = section == "项目" || section == "实习/正职"
        let trimmedFollowups = followups.map { ($0, $0.question.importTrimmed, $0.answer.importTrimmed) }
        let nonEmptyFollowups = trimmedFollowups.filter { !$0.1.isEmpty || !$0.2.isEmpty }
        if nonEmptyFollowups.contains(where: { $0.1.isEmpty || $0.2.isEmpty }) {
            throw InterviewError.message("每条追问的问题与回答都需要填写完整。")
        }
        if isScoped {
            guard nonEmptyFollowups.count >= 2 else {
                throw InterviewError.message("\(section)题需要至少两条完整的追问与回答（可点 AI 自动生成）。")
            }
            raw["followups"] = .array(nonEmptyFollowups.map { $0.0.rawValue(trimmedQuestion: $0.1, trimmedAnswer: $0.2) })
        } else if !nonEmptyFollowups.isEmpty {
            raw["followups"] = .array(nonEmptyFollowups.map { $0.0.rawValue(trimmedQuestion: $0.1, trimmedAnswer: $0.2) })
        }
        let cleanedLinks = practiceLinks.compactMap(\.toModel)
        if !cleanedLinks.isEmpty {
            raw["practice_links"] = .array(cleanedLinks.map(\.rawValue))
            let linkedProj = Array(Set(cleanedLinks.filter { !$0.isExperience && !$0.entityID.isEmpty }.map(\.entityID))).sorted()
            let linkedExp = Array(Set(cleanedLinks.filter { $0.isExperience && !$0.entityID.isEmpty }.map(\.entityID))).sorted()
            if !linkedProj.isEmpty { raw["linked_project_ids"] = .strings(linkedProj) }
            if !linkedExp.isEmpty { raw["linked_experience_ids"] = .strings(linkedExp) }
        }
        return raw
    }
    private func lines(_ text: String) -> [String] { text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    func record(from q: InterviewQuestion, projects: [InterviewRecord], experiences: [InterviewRecord] = [], catalog: [String: [String]] = InterviewBankCatalog.topics) throws -> InterviewRecord {
        let title = title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines), topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, InterviewBankCatalog.sections.contains(section) else { throw InterviewError.message("请填写标题并选择有效题型。") }
        let classificationChanged = section != q.section || project != q.project || experience != q.experience || topic != q.topic
        if classificationChanged {
            guard !topic.isEmpty else { throw InterviewError.message("主题不能为空。") }
            if section == "八股", !catalog.values.flatMap({ $0 }).contains(topic.components(separatedBy: "/")[0]) { throw InterviewError.message("请选择八股大类下的有效技术主题。") }
            if section == "项目", !projects.contains(where: { $0.text("id") == project }) { throw InterviewError.message("请选择题目所属的项目。") }
            if section == "实习/正职", !experiences.contains(where: { $0.text("id") == experience }) { throw InterviewError.message("请选择题目所属的实习/正职经历。") }
        }
        if section == "算法" {
            guard algorithmSet.importTrimmed.count <= 80 else {
                throw InterviewError.message("题单名称最多 80 字。")
            }
            var raw = q.raw
            raw["title"] = .string(title)
            raw["section"] = .string(section)
            raw["topic"] = .string(topic)
            raw["project_id"] = .null
            raw.removeValue(forKey: "experience_id")
            raw["algorithm_set"] = algorithmSet.importTrimmed.isEmpty ? nil : .string(algorithmSet.importTrimmed)
            for field in ["method_summary", "answer", "memorization_answer", "key_points", "boundaries", "followups", "interview_rank", "display_number", "answer_status", "seen_in", "archived_seen_in", "frequency_reset_at"] {
                raw.removeValue(forKey: field)
            }
            var seen = Set<String>()
            raw["aliases"] = .strings(lines(aliases).filter { seen.insert($0).inserted })
            return raw
        }
        let contentChanged = answer != q.answer || summary != q.memorizationAnswer || lines(points) != q.points || lines(boundaries) != q.boundaries
        if contentChanged || q.isAlgorithm {
            guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw InterviewError.message("修改内容时，答案不能为空。") }
        }
        let originalPairs = q.rawFollowups.map { ($0.question, $0.answer) }
        let currentItems = followups.map { ($0, $0.question.importTrimmed, $0.answer.importTrimmed) }
        let nonEmptyItems = currentItems.filter { !$0.1.isEmpty || !$0.2.isEmpty }
        let followupsChanged = originalPairs.count != nonEmptyItems.count || zip(originalPairs, nonEmptyItems).contains { $0.0 != $1.1 || $0.1 != $1.2 }
        let isScoped = section == "项目" || section == "实习/正职"
        if nonEmptyItems.contains(where: { $0.1.isEmpty || $0.2.isEmpty }) {
            throw InterviewError.message("每条追问的问题与回答都需要填写完整。")
        }
        if isScoped, contentChanged || followupsChanged || !q.isScopedEntity {
            guard nonEmptyItems.count >= 2 else {
                throw InterviewError.message("\(section)题需要至少两条完整的问题与回答。")
            }
        }
        var raw = q.raw
        if q.isAlgorithm {
            raw.removeValue(forKey: "method_summary")
            raw.removeValue(forKey: "algorithm_set")
        }
        if title != q.title { raw["title"] = .string(title) }
        if answer != q.raw.text("answer") { raw["answer"] = .string(answer) }
        if summary.importTrimmed != q.memorizationAnswer {
            if summary.importTrimmed.isEmpty {
                raw.removeValue(forKey: "memorization_answer")
            } else {
                raw["memorization_answer"] = .string(summary.importTrimmed)
            }
        }
        if lines(points) != q.points { raw["key_points"] = .strings(lines(points)) }
        if lines(boundaries) != q.boundaries { raw["boundaries"] = .strings(lines(boundaries)) }
        if lines(aliases) != q.raw.strings("aliases") { var seen = Set<String>(); raw["aliases"] = .strings(lines(aliases).filter { seen.insert($0).inserted }) }
        if classificationChanged {
            raw["section"] = .string(section); raw["topic"] = .string(topic)
            raw["project_id"] = section == "项目" ? .string(project) : .null
            if section == "实习/正职" { raw["experience_id"] = .string(experience) } else { raw.removeValue(forKey: "experience_id") }
            if !isScoped || section != q.section || (section == "项目" && project != q.project) || (section == "实习/正职" && experience != q.experience) {
                raw.removeValue(forKey: "interview_rank")
                raw.removeValue(forKey: "display_number")
            }
        }
        if followupsChanged || (isScoped && !q.isScopedEntity) {
            raw["followups"] = .array(nonEmptyItems.map { $0.0.rawValue(trimmedQuestion: $0.1, trimmedAnswer: $0.2) })
        }
        let cleanedLinks = practiceLinks.compactMap(\.toModel)
        if cleanedLinks != q.practiceLinks {
            if cleanedLinks.isEmpty {
                raw.removeValue(forKey: "practice_links")
                raw.removeValue(forKey: "linked_project_ids")
                raw.removeValue(forKey: "linked_experience_ids")
            } else {
                raw["practice_links"] = .array(cleanedLinks.map(\.rawValue))
                let linkedProj = Array(Set(cleanedLinks.filter { !$0.isExperience && !$0.entityID.isEmpty }.map(\.entityID))).sorted()
                let linkedExp = Array(Set(cleanedLinks.filter { $0.isExperience && !$0.entityID.isEmpty }.map(\.entityID))).sorted()
                if linkedProj.isEmpty { raw.removeValue(forKey: "linked_project_ids") } else { raw["linked_project_ids"] = .strings(linkedProj) }
                if linkedExp.isEmpty { raw.removeValue(forKey: "linked_experience_ids") } else { raw["linked_experience_ids"] = .strings(linkedExp) }
            }
        }
        return raw
    }

    struct DuplicateCandidate: Identifiable {
        let question: InterviewQuestion
        let isExact: Bool
        let score: Double
        var id: String { question.id }
    }

    static func findDuplicates(title: String, in questions: [InterviewQuestion], limit: Int = 3) -> [DuplicateCandidate] {
        let normInput = InterviewImportIndex.normalized(title)
        guard normInput.count >= 2 else { return [] }
        let inputBigrams = bigrams(normInput)
        var hits: [DuplicateCandidate] = []
        for q in questions where !q.isDeprecated {
            let candidates = [q.title] + q.raw.strings("aliases")
            var bestScore = 0.0
            var exact = false
            for text in candidates {
                let norm = InterviewImportIndex.normalized(text)
                guard !norm.isEmpty else { continue }
                if norm == normInput {
                    exact = true
                    bestScore = 1.0
                    break
                }
                if normInput.count >= 4 && norm.count >= 4 && (norm.contains(normInput) || normInput.contains(norm)) {
                    let ratio = Double(min(normInput.count, norm.count)) / Double(max(normInput.count, norm.count))
                    bestScore = max(bestScore, max(0.72, ratio))
                } else if !inputBigrams.isEmpty {
                    let other = bigrams(norm)
                    if !other.isEmpty {
                        let inter = inputBigrams.intersection(other).count
                        let union = inputBigrams.count + other.count - inter
                        if union > 0 {
                            bestScore = max(bestScore, Double(inter) / Double(union))
                        }
                    }
                }
            }
            if exact || bestScore >= 0.42 {
                hits.append(DuplicateCandidate(question: q, isExact: exact, score: bestScore))
            }
        }
        return Array(hits.sorted {
            if $0.isExact != $1.isExact { return $0.isExact }
            return $0.score > $1.score
        }.prefix(limit))
    }

    private static func bigrams(_ text: String) -> Set<String> {
        let chars = Array(text)
        guard chars.count >= 2 else { return chars.isEmpty ? [] : [String(chars)] }
        var set = Set<String>()
        set.reserveCapacity(chars.count - 1)
        for i in 0..<(chars.count - 1) {
            set.insert(String([chars[i], chars[i + 1]]))
        }
        return set
    }
}

struct InterviewQuestionEditor: View {
    @ObservedObject var store: InterviewStore
    @State private var question: InterviewQuestion?
    @State private var draft: InterviewQuestionDraft
    @State private var family: String
    @State private var addToMemorization: Bool
    @State private var generatingAI = false
    @State private var aiNotice: String?
    @State private var error: String?
    @State private var showTopics = false
    @State private var previewAnswer = false
    @State private var pickingImage = false
    @State private var draggingFollowupID: String?
    @State private var draggingFollowupSection: String?
    @State private var dropTargetFollowupID: String?
    @State private var duplicateMatches: [InterviewQuestionDraft.DuplicateCandidate] = []
    var onCreated: ((String) -> Void)?
    var onOpenExisting: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss

    private var isCreating: Bool { question == nil }
    private func refreshDuplicateMatches() {
        guard isCreating else {
            if !duplicateMatches.isEmpty { duplicateMatches = [] }
            return
        }
        duplicateMatches = InterviewQuestionDraft.findDuplicates(title: draft.title, in: store.questions)
    }

    init(store: InterviewStore, question: InterviewQuestion) {
        self.store = store
        _question = State(initialValue: question)
        _draft = State(initialValue: InterviewQuestionDraft(question))
        _family = State(initialValue: InterviewDocuments.topicFamily(question.topic, catalog: store.topicCatalog))
        _addToMemorization = State(initialValue: false)
        self.onCreated = nil
        self.onOpenExisting = nil
    }

    init(
        store: InterviewStore,
        initialSection: String = "八股",
        initialProject: String = "",
        initialExperience: String = "",
        initialFamily: String? = nil,
        initialTopic: String = "",
        initialTitle: String = "",
        initialAnswer: String = "",
        initialAddToMemorization: Bool = false,
        onCreated: ((String) -> Void)? = nil,
        onOpenExisting: ((String) -> Void)? = nil
    ) {
        self.store = store
        let resolvedFamily = initialFamily ?? store.topicCatalog.keys.sorted().first ?? "其他"
        let resolvedTopic: String = {
            if !initialTopic.isEmpty { return initialTopic }
            if initialSection == "八股" { return store.topicCatalog[resolvedFamily]?.first ?? store.topicCatalog.values.flatMap { $0 }.sorted().first ?? "" }
            return ""
        }()
        let resolvedProject = initialSection == "项目" && initialProject.isEmpty
            ? (store.projects.first?.text("id") ?? "")
            : initialProject
        let resolvedExperience = initialSection == "实习/正职" && initialExperience.isEmpty
            ? (store.experiences.first?.text("id") ?? "")
            : initialExperience
        _question = State(initialValue: nil)
        _draft = State(initialValue: InterviewQuestionDraft(
            section: initialSection,
            project: resolvedProject,
            experience: resolvedExperience,
            topic: resolvedTopic,
            title: initialTitle,
            answer: initialAnswer
        ))
        _family = State(initialValue: initialSection == "八股" ? InterviewDocuments.topicFamily(resolvedTopic, catalog: store.topicCatalog) : resolvedFamily)
        _addToMemorization = State(initialValue: initialAddToMemorization)
        self.onCreated = onCreated
        self.onOpenExisting = onOpenExisting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: isCreating ? "新建题目" : "编辑题目")
                Spacer()
                if let question {
                    Text(question.displayID).foregroundStyle(DQStyle.secondary)
                } else {
                    Text("自动分配题号").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
                DQSheetCloseButton(action: { dismiss() })
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("标题") { TextField("题目标题", text: $draft.title, axis: .vertical) }
                    if isCreating, !duplicateMatches.isEmpty {
                        let hasExact = duplicateMatches.contains(where: \.isExact)
                        let tint: Color = hasExact ? Color(nsColor: .systemRed) : Color(nsColor: .systemOrange)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: hasExact ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(tint)
                                Text(hasExact ? "题库中已存在完全相同的题目，建议直接查看原题：" : "题库中发现相似题目，建议先核对避免重复录入：")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(tint)
                            }
                            ForEach(duplicateMatches) { hit in
                                HStack(spacing: 8) {
                                    Text(hit.question.displayID)
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(tint)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(tint.opacity(0.12), in: Capsule())
                                    Text(hit.question.title)
                                        .font(.system(size: 12))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 4)
                                    Text(hit.isExact ? "完全重复" : "相似")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(DQStyle.secondary)
                                    if let onOpenExisting {
                                        Button("查看原题") {
                                            onOpenExisting(hit.question.id)
                                            dismiss()
                                        }
                                        .font(.system(size: 11, weight: .medium))
                                        .buttonStyle(.plain)
                                        .foregroundStyle(DQStyle.accent)
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.3)))
                    }
                    HStack(alignment: .top, spacing: 16) {
                        field("题型") { Picker("题型", selection: $draft.section) { ForEach(InterviewBankCatalog.sections, id: \.self) { Text($0).tag($0) } }.labelsHidden() }.frame(width: 130)
                        if draft.section == "实习/正职" {
                            field("所属实习/正职") {
                                Picker("所属实习/正职", selection: $draft.experience) {
                                    Text("请选择实习/正职").tag("")
                                    ForEach(Array(store.experiences.enumerated()), id: \.offset) { _, exp in
                                        let kind = (InterviewExperienceKind(rawValue: exp.text("kind")) ?? .internship).title
                                        Text("[\(kind)] \(exp.text("name"))").tag(exp.text("id"))
                                    }
                                }.labelsHidden()
                            }
                        } else if draft.section == "项目" {
                            field("所属项目") { Picker("所属项目", selection: $draft.project) { Text("请选择项目").tag(""); ForEach(Array(store.projects.enumerated()), id: \.offset) { _, project in Text(project.text("name")).tag(project.text("id")) } }.labelsHidden() }
                        } else if draft.section == "八股" {
                            field("八股大类") {
                                Picker("八股大类", selection: Binding(get: { family }, set: { family = $0; draft.topic = store.topicCatalog[$0]?.first ?? "" })) {
                                    Text("其他").tag("其他")
                                    ForEach(store.topicCatalog.keys.sorted(), id: \.self) { Text($0).tag($0) }
                                }.labelsHidden()
                            }
                        }
                    }
                    if draft.section == "八股" {
                        HStack {
                            Spacer()
                            Button("管理八股分类…") { showTopics = true }.font(.system(size: 12))
                        }
                        field("八股小类") {
                            Picker("八股小类", selection: Binding(get: { draft.topic.components(separatedBy: "/")[0] }, set: { draft.topic = $0 })) {
                                let values = store.topicCatalog[family] ?? []
                                let current = draft.topic.components(separatedBy: "/")[0]
                                if !values.contains(current) { Text(current).tag(current) }
                                ForEach(values, id: \.self) { Text($0).tag($0) }
                            }.labelsHidden()
                        }
                        field("细分考点") {
                            TextField("例如：索引失效", text: Binding(get: { draft.topic.split(separator: "/", maxSplits: 1).dropFirst().first.map(String.init) ?? "" }, set: { value in draft.topic = draft.topic.components(separatedBy: "/")[0] + (value.isEmpty ? "" : "/" + value) }))
                        }
                    } else if draft.section == "算法" {
                        field("分类") { TextField("例如：回溯", text: $draft.topic) }
                        field("题单") { TextField("例如：LeetCode Hot 100", text: $draft.algorithmSet) }
                    } else { field("主题") { TextField("核心考点或项目章节", text: $draft.topic) } }
                    if draft.section != "算法" {
                        textArea("口述速答（可选，约 1 分钟面试口语版）", text: $draft.summary, height: 95)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("详细解析").font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                                Spacer()
                                Button {
                                    pickingImage = true
                                } label: {
                                    Label("插图", systemImage: "photo.badge.plus")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .buttonStyle(DQButtonStyle())
                                .disabled(store.root == nil)
                                .help("选择图片并插入到答案（也支持在编辑框直接 ⌘V 粘贴截图或拖入图片）")
                                Button {
                                    previewAnswer.toggle()
                                } label: {
                                    Label(previewAnswer ? "编辑" : "预览", systemImage: previewAnswer ? "pencil" : "eye")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .buttonStyle(DQButtonStyle(prominent: previewAnswer))
                                .help(previewAnswer ? "返回 Markdown 编辑" : "预览答案排版与图片显示效果")
                                Button {
                                    generateAnswerWithSkill()
                                } label: {
                                    HStack(spacing: 5) {
                                        if generatingAI {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Image(systemName: "sparkles").font(.system(size: 11))
                                        }
                                        Text(generatingAI ? "正在按内置 Skill 生成…" : "AI 写答案")
                                            .font(.system(size: 11.5, weight: .medium))
                                    }
                                }
                                .buttonStyle(DQButtonStyle())
                                .disabled(generatingAI || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .help("AI 用内置 Skill 生成答案")
                                Button {
                                    let prompt = InterviewQuestionAnswerGenerator.externalSkillPrompt(
                                        draft: draft,
                                        libraryRoot: store.root,
                                        projects: store.projects,
                                        experiences: store.experiences
                                    )
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(prompt, forType: .string)
                                    aiNotice = "已复制内置 Skill 写题指令，可直接粘贴给外部 Agent。"
                                } label: {
                                    Image(systemName: "doc.on.doc").font(.system(size: 11))
                                }
                                .buttonStyle(DQIconButtonStyle())
                                .help("复制内置 Skill 写题指令（给 Claude Code / Cursor / Antigravity 用）")
                            }
                            if let aiNotice {
                                Text(aiNotice).font(.system(size: 11)).foregroundStyle(DQStyle.accent)
                            }
                            if previewAnswer {
                                ScrollView {
                                    InterviewMarkdownView(
                                        text: draft.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（答案为空）" : draft.answer,
                                        fontSize: 13.5,
                                        libraryRoot: store.root
                                    )
                                    .padding(10)
                                }
                                .frame(height: 250)
                                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
                            } else {
                                MarkdownImageTextEditor(
                                    text: $draft.answer,
                                    libraryRoot: store.root,
                                    fontSize: 13,
                                    onImageInserted: { count in
                                        aiNotice = "已粘贴 \(count) 张图片，可点击「预览」查看显示效果。"
                                        error = nil
                                    },
                                    onImageError: { msg in error = msg }
                                )
                                .frame(height: 250)
                                .padding(4)
                                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
                            }
                        }
                        if let question, question.hasLegacyBoundaries || !question.points.isEmpty {
                            DisclosureGroup("旧版字段") {
                                VStack(alignment: .leading, spacing: 12) {
                                    textArea("关键要点", text: $draft.points, height: 70)
                                    textArea("边界", text: $draft.boundaries, height: 70)
                                }.padding(.top, 8)
                            }.font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        }
                    }
                    textArea("别名", text: $draft.aliases, height: 65)
                    if draft.section != "算法" && (draft.section == "八股" || !draft.practiceLinks.isEmpty) {
                        practiceLinksSection
                    }
                    if draft.section != "算法" {
                        let isScoped = draft.section == "项目" || draft.section == "实习/正职"
                        let followupIDs = draft.followups.map { $0.id.uuidString }
                        let canDragFollowups = draft.followups.count > 1
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("追问")
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                                Spacer()
                                Button {
                                    draft.followups.append(InterviewQuestionDraft.FollowupDraft())
                                } label: {
                                    Label("添加追问", systemImage: "plus")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .buttonStyle(DQButtonStyle())
                            }
                            ForEach(Array(draft.followups.enumerated()), id: \.element.id) { idx, item in
                                let fid = item.id.uuidString
                                let dropEdge = RowReorderDropDelegate.dropEdge(
                                    for: fid,
                                    section: "editor-followups",
                                    orderedIDs: followupIDs,
                                    draggingID: draggingFollowupID,
                                    draggingSection: draggingFollowupSection,
                                    dropTargetID: dropTargetFollowupID
                                )
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        if canDragFollowups {
                                            Image(systemName: "line.3.horizontal")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(DQStyle.secondary.opacity(0.65))
                                                .help("拖动标题栏调整追问顺序")
                                        }
                                        Text("追问 \(idx + 1)").font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                                        if !item.frequencyLabel.isEmpty {
                                            Text(item.frequencyLabel)
                                                .font(.system(size: 10.5, weight: item.personalSeen > 0 ? .semibold : .medium))
                                                .foregroundStyle(item.personalSeen > 0 ? DQStyle.accent : DQStyle.secondary)
                                                .padding(.horizontal, 7).padding(.vertical, 2)
                                                .background(item.personalSeen > 0 ? DQStyle.soft : DQStyle.track, in: Capsule())
                                        }
                                        Spacer()
                                        if !isScoped || draft.followups.count > 2 {
                                            Button("移除") { draft.followups.remove(at: idx) }
                                                .buttonStyle(.plain)
                                                .font(.system(size: 11)).foregroundStyle(DQStyle.danger)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .onDrag {
                                        guard canDragFollowups else { return NSItemProvider() }
                                        draggingFollowupID = fid
                                        draggingFollowupSection = "editor-followups"
                                        return NSItemProvider(object: "fup:\(fid)" as NSString)
                                    }
                                    TextField("问题", text: $draft.followups[idx].question, axis: .vertical)
                                    textArea("追问 \(idx + 1) · 回答", text: $draft.followups[idx].answer, height: 86, supportsImages: true)
                                }
                                .padding(10)
                                .background(DQStyle.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line.opacity(0.7)))
                                .opacity(draggingFollowupID == fid && dropTargetFollowupID != nil ? 0.45 : 1)
                                .overlay(RowDropIndicatorOverlay(edge: dropEdge))
                                .onDrop(
                                    of: [.text],
                                    delegate: RowReorderDropDelegate(
                                        section: "editor-followups",
                                        targetID: fid,
                                        orderedIDs: followupIDs,
                                        draggingID: $draggingFollowupID,
                                        draggingSection: $draggingFollowupSection,
                                        dropTargetID: $dropTargetFollowupID
                                    ) { nextIDs in
                                        let byID = Dictionary(uniqueKeysWithValues: draft.followups.map { ($0.id.uuidString, $0) })
                                        let reordered = nextIDs.compactMap { byID[$0] }
                                        if reordered.count == draft.followups.count {
                                            draft.followups = reordered
                                        }
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(EdgeInsets(top: 4, leading: 5, bottom: 6, trailing: 10))
                .textFieldStyle(.roundedBorder)
            }
            if let error { FieldError(message: error) }
            HStack {
                if isCreating {
                    Toggle("同时加入背诵题库", isOn: $addToMemorization)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                }
                Spacer()
                Button(isCreating ? "创建题目" : "保存修改") {
                    do {
                        if let question {
                            try store.updateQuestion(question, draft: draft)
                        } else {
                            let newID = try store.createQuestion(draft: draft, addToMemorization: addToMemorization)
                            onCreated?(newID)
                        }
                        dismiss()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }.buttonStyle(DQButtonStyle(prominent: true)).keyboardShortcut(.return, modifiers: .command).disabled(store.busy || store.syncing || generatingAI)
            }
        }.padding(24).frame(width: 680, height: 740)
            .onAppear { refreshDuplicateMatches() }
            .onChange(of: draft.title) { _, _ in refreshDuplicateMatches() }
            .sheet(isPresented: $showTopics, onDismiss: {
                if let question, let current = store.questions.first(where: { $0.id == question.id }) {
                    var expected = question.raw; expected["topic"] = current.raw["topic"]
                    // Rebase only the taxonomy operation; external answer edits must still conflict.
                    if expected == current.raw {
                        let parts = draft.topic.components(separatedBy: "/")
                        if InterviewBankCatalog.topicKey(parts[0]) == InterviewBankCatalog.topicKey(question.topic.components(separatedBy: "/")[0]) {
                            draft.topic = ([current.topic.components(separatedBy: "/")[0]] + parts.dropFirst()).joined(separator: "/")
                        }
                        self.question = current
                    }
                }
                let currentFamily = InterviewDocuments.topicFamily(draft.topic, catalog: store.topicCatalog)
                if currentFamily != "其他" { family = currentFamily }
                else if store.topicCatalog[family] == nil { family = store.topicCatalog.keys.sorted().first ?? "其他" }
            }) { InterviewTopicManager(store: store) }
            .onChange(of: draft.section) { _, value in
                if value == "项目", draft.project.isEmpty { draft.project = store.projects.first?.text("id") ?? "" }
                if value == "实习/正职", draft.experience.isEmpty { draft.experience = store.experiences.first?.text("id") ?? "" }
                if value == "项目" || value == "实习/正职" {
                    while draft.followups.count < 2 { draft.followups.append(InterviewQuestionDraft.FollowupDraft()) }
                }
                if value == "八股" {
                    if InterviewDocuments.topicFamily(draft.topic, catalog: store.topicCatalog) == "其他" { draft.topic = store.topicCatalog.values.flatMap { $0 }.sorted().first ?? "" }
                    family = InterviewDocuments.topicFamily(draft.topic, catalog: store.topicCatalog)
                }
            }
            .fileImporter(
                isPresented: $pickingImage,
                allowedContentTypes: InterviewQuestionAssets.allowedContentTypes,
                allowsMultipleSelection: true
            ) { result in
                guard let root = store.root else { return }
                switch result {
                case .success(let urls):
                    do {
                        var inserted: [String] = []
                        for url in urls {
                            let scoped = url.startAccessingSecurityScopedResource()
                            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                            let rel = try InterviewQuestionAssets.saveImageFile(at: url, libraryRoot: root)
                            inserted.append("![图片](\(rel))")
                        }
                        if !inserted.isEmpty {
                            let prefix = draft.answer.isEmpty || draft.answer.hasSuffix("\n") ? "" : "\n"
                            draft.answer += prefix + inserted.joined(separator: "\n") + "\n"
                            aiNotice = "已插入 \(inserted.count) 张图片，可点击「预览」查看显示效果。"
                            error = nil
                        }
                    } catch {
                        self.error = error.localizedDescription
                    }
                case .failure(let err):
                    self.error = err.localizedDescription
                }
            }
    }
    private func generateAnswerWithSkill() {
        error = nil
        aiNotice = nil
        let client: InterviewAIClient
        do {
            client = try store.aiClient()
        } catch {
            self.error = error.localizedDescription
            return
        }
        generatingAI = true
        let snapshotDraft = draft
        let settings = client.settings
        let apiKey = client.key
        let root = store.root
        let projects = store.projects
        let docs = store.projectDocs.documents
        let experiences = store.experiences
        let expDocs = store.experienceDocs.documents
        Task {
            do {
                let generated = try await InterviewQuestionAnswerGenerator.generate(
                    draft: snapshotDraft,
                    settings: settings,
                    apiKey: apiKey,
                    libraryRoot: root,
                    projects: projects,
                    projectDocs: docs,
                    experiences: experiences,
                    experienceDocs: expDocs
                )
                await MainActor.run {
                    draft.answer = generated.answer
                    if let oral = generated.memorizationAnswer?.trimmingCharacters(in: .whitespacesAndNewlines), !oral.isEmpty {
                        draft.summary = oral
                    }
                    draft.answerStatus = "AI按内置Skill生成"
                    if draft.aliases.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       let aliases = generated.aliases, !aliases.isEmpty {
                        draft.aliases = aliases.joined(separator: "\n")
                    }
                    if draft.section == "项目" || draft.section == "实习/正职" {
                        if let q1 = generated.followup1, !q1.isEmpty { draft.followup1 = q1 }
                        if let a1 = generated.followupAnswer1, !a1.isEmpty { draft.followupAnswer1 = a1 }
                        if let q2 = generated.followup2, !q2.isEmpty { draft.followup2 = q2 }
                        if let a2 = generated.followupAnswer2, !a2.isEmpty { draft.followupAnswer2 = a2 }
                    }
                    if draft.practiceLinks.isEmpty, let genLinks = generated.practiceLinks, !genLinks.isEmpty {
                        draft.practiceLinks = genLinks.compactMap { gl in
                            let content = gl.content.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !content.isEmpty else { return nil }
                            let kind = gl.kind == "experience" ? "experience" : "project"
                            let name = gl.entityName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            let pool = kind == "experience" ? experiences : projects
                            let rawID = gl.entityID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            let matchedID = !rawID.isEmpty ? rawID : (pool.first(where: { $0.text("name") == name })?.text("id") ?? "")
                            return InterviewQuestionDraft.PracticeLinkDraft(
                                kind: kind,
                                entityID: matchedID,
                                entityName: name,
                                content: content,
                                oralHook: gl.oralHook ?? "",
                                questionIDsText: (gl.questionIDs ?? []).joined(separator: ", ")
                            )
                        }
                    }
                    aiNotice = "已按内置 Skill 生成答案，请核对后保存。"
                    generatingAI = false
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    generatingAI = false
                }
            }
        }
    }
    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary); content() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder
    private var practiceLinksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实战联动（可选，按需随项目/经历导出）")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Button {
                    let defaultKind = !store.projects.isEmpty ? "project" : (!store.experiences.isEmpty ? "experience" : "project")
                    let firstEnt = defaultKind == "experience" ? store.experiences.first : store.projects.first
                    draft.practiceLinks.append(InterviewQuestionDraft.PracticeLinkDraft(
                        kind: defaultKind,
                        entityID: firstEnt?.text("id") ?? "",
                        entityName: firstEnt?.text("name") ?? ""
                    ))
                } label: {
                    Label("添加实战联动", systemImage: "plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(DQButtonStyle())
            }
            ForEach(Array(draft.practiceLinks.enumerated()), id: \.element.id) { idx, _ in
                practiceLinkRow(index: idx)
            }
        }
    }
    @ViewBuilder
    private func practiceLinkRow(index idx: Int) -> some View {
        let isExp = draft.practiceLinks[idx].kind == "experience"
        let pool: [(id: String, name: String)] = (isExp ? store.experiences : store.projects).map { ($0.text("id"), $0.text("name")) }
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { draft.practiceLinks[idx].kind },
                    set: { nextKind in
                        draft.practiceLinks[idx].kind = nextKind
                        let first = (nextKind == "experience" ? store.experiences : store.projects).first
                        draft.practiceLinks[idx].entityID = first?.text("id") ?? ""
                        draft.practiceLinks[idx].entityName = first?.text("name") ?? ""
                    }
                )) {
                    Text("项目").tag("project")
                    Text("实习/正职").tag("experience")
                }
                .labelsHidden().frame(width: 92)
                if !pool.isEmpty {
                    Picker("", selection: Binding(
                        get: { draft.practiceLinks[idx].entityID },
                        set: { eid in
                            draft.practiceLinks[idx].entityID = eid
                            if let hit = pool.first(where: { $0.id == eid })?.name, !hit.isEmpty {
                                draft.practiceLinks[idx].entityName = hit
                            }
                        }
                    )) {
                        Text("自定义").tag("")
                        ForEach(pool, id: \.id) { ent in
                            Text(ent.name).tag(ent.id)
                        }
                    }
                    .labelsHidden().frame(maxWidth: 160)
                }
                TextField("展示名称", text: $draft.practiceLinks[idx].entityName)
                Button("移除") { draft.practiceLinks.remove(at: idx) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11)).foregroundStyle(DQStyle.danger)
            }
            textArea("详细实战联动（2–4 句：业务场景 + 配置/参数 + 兜底）", text: $draft.practiceLinks[idx].content, height: 78, supportsImages: true)
            HStack(spacing: 8) {
                TextField("口述实战收口（可选，1 句口语衔接）", text: $draft.practiceLinks[idx].oralHook)
                TextField("关联题号（如 OF-003）", text: $draft.practiceLinks[idx].questionIDsText)
                    .frame(width: 170)
            }
        }
        .padding(10)
        .background(DQStyle.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line.opacity(0.7)))
    }
    private func textArea(_ title: String, text: Binding<String>, height: CGFloat, supportsImages: Bool = false) -> some View {
        field(title) {
            if supportsImages {
                MarkdownImageTextEditor(
                    text: text,
                    libraryRoot: store.root,
                    fontSize: 13,
                    onImageInserted: { count in
                        aiNotice = "已粘贴 \(count) 张图片并保存至题库。"
                        error = nil
                    },
                    onImageError: { msg in error = msg }
                )
                .frame(height: height)
                .padding(4)
                .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            } else {
                TextEditor(text: text).font(.system(size: 13)).frame(height: height).padding(6).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(DQStyle.line))
            }
        }
    }
}

struct InterviewTopicManager: View {
    @ObservedObject var store: InterviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var family: String?
    @State private var familyName = ""
    @State private var newFamily = ""
    @State private var selectedTopic: String?
    @State private var topicName = ""
    @State private var destination = ""
    @State private var newTopic = ""
    @State private var error: String?
    @State private var saved: String?
    private var families: [String] { store.topicCatalog.keys.sorted() }
    private var locked: Bool { store.busy || store.syncing }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: "管理八股分类")
                Spacer()
                DQSheetCloseButton(action: { dismiss() })
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("八股大类").font(.headline)
                    List(families, id: \.self, selection: $family) { name in
                        HStack { Text(name); Spacer(); Text("\(store.topicCatalog[name]?.count ?? 0)").foregroundStyle(DQStyle.secondary) }.tag(name)
                    }.frame(minHeight: 240)
                    TextField("新大类名称", text: $newFamily)
                    Button("新增大类") {
                        apply {
                            let name = newFamily.trimmingCharacters(in: .whitespacesAndNewlines)
                            try store.addTopicFamily(name); newFamily = ""; family = name
                        }
                    }.disabled(newFamily.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || locked)
                }.frame(width: 210)
                VStack(alignment: .leading, spacing: 14) {
                    if let family {
                        HStack {
                            TextField("大类名称", text: $familyName)
                            Button("保存大类名称") { apply { let name = familyName.trimmingCharacters(in: .whitespacesAndNewlines); try store.renameTopicFamily(family, to: name); self.family = name } }.disabled(locked || familyName == family)
                        }
                        HStack {
                            Text("下属小类").font(.headline)
                            Spacer()
                            Button("删除空大类", role: .destructive) { apply { try store.deleteTopicFamily(family); self.family = families.first } }.disabled(locked || store.topicCatalog[family]?.isEmpty != true)
                        }
                        List(store.topicCatalog[family] ?? [], id: \.self, selection: $selectedTopic) { name in
                            HStack { Text(name); Spacer(); Text("\(questionCount(name)) 题").foregroundStyle(DQStyle.secondary) }.tag(name)
                        }.frame(minHeight: 120)
                        if let selectedTopic {
                            TextField("小类名称", text: $topicName)
                            Picker("所属大类", selection: $destination) { ForEach(families, id: \.self) { Text($0).tag($0) } }
                            HStack {
                                Button("保存小类修改") {
                                    apply {
                                        let name = topicName.trimmingCharacters(in: .whitespacesAndNewlines)
                                        try store.updateTechnicalTopic(selectedTopic, in: family, name: name, family: destination)
                                        self.family = destination; self.selectedTopic = name
                                    }
                                }.disabled(locked || (topicName == selectedTopic && destination == family))
                                Spacer()
                                Button("删除空小类", role: .destructive) { apply { try store.deleteTechnicalTopic(selectedTopic, in: family); self.selectedTopic = nil } }.disabled(locked || questionCount(selectedTopic) > 0)
                            }
                        } else { Text("选择一个小类以编辑").font(.system(size: 12)).foregroundStyle(DQStyle.secondary) }
                        Divider()
                        HStack {
                            TextField("在本大类下新增具体小类（如 计算机网络、RocketMQ）", text: $newTopic)
                            Button("新增小类") { apply { let name = newTopic.trimmingCharacters(in: .whitespacesAndNewlines); try store.addTechnicalTopic(name, to: family); newTopic = ""; self.selectedTopic = name } }.disabled(locked || newTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    } else { Text("新增或选择一个八股大类。").foregroundStyle(DQStyle.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.textFieldStyle(.roundedBorder)
            if let error { FieldError(message: error) }
            else if let saved { Text(saved).font(.system(size: 12)).foregroundStyle(DQStyle.accent) }
            if locked {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在更新同步…").font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                }
            }
        }.padding(24).frame(width: 800, height: 660)
            .onAppear { family = families.first }
            .onChange(of: family) { _, value in familyName = value ?? ""; selectedTopic = nil; destination = value ?? ""; newTopic = "" }
            .onChange(of: selectedTopic) { _, value in topicName = value ?? ""; destination = family ?? "" }
    }
    private func questionCount(_ topic: String) -> Int {
        store.questions.filter { $0.section == "八股" && InterviewBankCatalog.topicKey($0.topic.components(separatedBy: "/")[0]) == InterviewBankCatalog.topicKey(topic) }.count
    }
    private func apply(_ action: () throws -> Void) {
        do { try action(); error = nil; saved = "已保存，关联题目与题库目录将自动同步。" }
        catch { self.error = error.localizedDescription; saved = nil }
    }
}
