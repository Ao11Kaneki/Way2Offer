import SwiftUI

struct DailyQuizSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    @State var session: InterviewSession
    let onStartExtra: () -> Void

    @State private var cursor = 0
    @State private var showSummary = false
    @State private var revealed = false
    @State private var typingMode = false
    @State private var draftAnswer = ""

    private var mainEvents: [InterviewEvent] {
        session.events.filter { !$0.isFollowup }
    }

    private func tone(for ev: InterviewEvent) -> String {
        guard !ev.disposition.isEmpty, ev.disposition != "skipped" else { return "pending" }
        switch ev.disposition {
        case "known": return "known"
        case "vague": return "vague"
        case "unknown": return "unknown"
        default:
            let sc = ev.score ?? 80
            return sc >= 80 ? "known" : (sc >= 60 ? "vague" : "unknown")
        }
    }

    private func questionSnapshot(for ev: InterviewEvent) -> InterviewQuestion? {
        if case .object(let snap) = ev.raw["reference_snapshot"], !snap.isEmpty {
            return InterviewQuestion(raw: snap)
        }
        return interview.questions.first { $0.id == ev.questionID }
    }

    private func submitAssessment(_ disp: String, answerText: String = "") {
        guard cursor < mainEvents.count else { return }
        let ev = mainEvents[cursor]
        do {
            let updated = try interview.assessDailyQuizEvent(
                sessionID: session.id,
                eventID: ev.id,
                disposition: disp,
                answerText: answerText,
                now: Date()
            )
            session = updated
            let dayKey = WorkspaceData.dayKey(store.data.currentDay)
            store.syncDailyQuizProgress(interview.todayDailyQuizCounts(dayKey: dayKey))
            let nextList = updated.events.filter { !$0.isFollowup }
            if let nextIdx = nextList.enumerated().first(where: { $0.offset > cursor && $0.element.disposition.isEmpty })?.offset
                ?? nextList.firstIndex(where: { $0.disposition.isEmpty }) {
                cursor = nextIdx
                revealed = false
                typingMode = false
                draftAnswer = ""
            } else {
                showSummary = true
            }
        } catch {
            store.postToast(error.localizedDescription)
        }
    }

    var body: some View {
        let events = mainEvents
        let pendingCount = events.filter { tone(for: $0) == "pending" }.count
        let knownCount = events.filter { tone(for: $0) == "known" }.count
        let vagueCount = events.filter { tone(for: $0) == "vague" }.count
        let unknownCount = events.filter { tone(for: $0) == "unknown" }.count
        let answeredTotal = events.count - pendingCount
        let masteryPct = answeredTotal > 0 ? Int((Double(knownCount) * 100.0 / Double(answeredTotal)).rounded()) : 0
        let reviews = session.plan?.reviews ?? []

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: session.plan?.title ?? store.text("每日小测", "Daily Quiz"))
                Spacer()
                if pendingCount == 0 {
                    Button(showSummary ? store.text("返回看题", "Cards") : store.text("本场总结", "Summary")) {
                        showSummary.toggle()
                    }.buttonStyle(DQButtonStyle())
                }
                DQSheetCloseButton(action: { dismiss() }, label: store.text("关闭", "Close"))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { idx, ev in
                        let t = tone(for: ev)
                        let col: Color = t == "known" ? DQStyle.success : (t == "vague" ? .orange : (t == "unknown" ? .red : DQStyle.secondary))
                        Button("\(idx + 1)") {
                            cursor = idx
                            showSummary = false
                        }
                        .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(col.opacity(t == "pending" ? 0.08 : 0.16), in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(t == "pending" ? DQStyle.secondary : col)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(!showSummary && cursor == idx ? DQStyle.accent : col.opacity(0.35), lineWidth: !showSummary && cursor == idx ? 1.6 : 1))
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            if showSummary {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill").font(.system(size: 30)).foregroundStyle(DQStyle.success)
                            Text(store.text("本场小测已完成", "Quiz Completed")).font(.system(size: 16, weight: .semibold))
                            Text(store.text("熟练 \(knownCount) · 模糊 \(vagueCount) · 不会 \(unknownCount)（熟练率 \(masteryPct)%）",
                                            "Mastered \(knownCount) · Fuzzy \(vagueCount) · Unknown \(unknownCount) (\(masteryPct)%)"))
                                .font(.system(size: 12.5)).foregroundStyle(DQStyle.secondary).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 12))

                        ForEach(Array(events.enumerated()).filter { tone(for: $0.element) != "known" }, id: \.element.id) { idx, ev in
                            Button {
                                cursor = idx
                                showSummary = false
                            } label: {
                                HStack {
                                    Text("\(idx + 1). [\(ev.raw.text("section"))] \(ev.title)")
                                        .font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                    Spacer()
                                    Text(tone(for: ev) == "unknown" ? store.text("不会", "Unknown") : store.text("模糊", "Fuzzy"))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(tone(for: ev) == "unknown" ? .red : .orange)
                                }
                                .padding(10).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(DQStyle.line))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                        onStartExtra()
                    } label: {
                        Label(store.text("再加练一组", "Extra Round"), systemImage: "plus")
                    }.buttonStyle(DQButtonStyle())
                    Button(store.text("完成并返回待办", "Done")) { dismiss() }
                        .buttonStyle(DQButtonStyle(prominent: true))
                }
            } else if cursor < events.count {
                cardBody(ev: events[cursor], isReview: reviews.contains(events[cursor].questionID), totalCount: events.count)
            }
        }
        .padding(20)
        .frame(width: 720, height: 590)
        .background(DQStyle.canvas)
        .onAppear {
            if let firstPending = mainEvents.firstIndex(where: { $0.disposition.isEmpty }) {
                cursor = firstPending
                showSummary = false
                revealed = false
            } else {
                cursor = 0
                showSummary = true
                revealed = true
            }
        }
        .onChange(of: cursor) { _, newIdx in
            guard newIdx < mainEvents.count else { return }
            let ev = mainEvents[newIdx]
            revealed = !ev.disposition.isEmpty
            typingMode = ev.disposition == "answered"
            draftAnswer = ev.answer
        }
        .onDisappear {
            if session.mode == "daily_quiz_extra" && session.active
                && session.events.filter({ !$0.isFollowup }).allSatisfy({ $0.disposition.isEmpty }) {
                try? interview.deleteSession(session)
            }
        }
    }

    @ViewBuilder
    private func cardBody(ev: InterviewEvent, isReview: Bool, totalCount: Int) -> some View {
        let snap = questionSnapshot(for: ev)
        let sec = ev.raw.text("section")
        let isAlgo = sec == "算法"

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(sec).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(DQStyle.soft, in: RoundedRectangle(cornerRadius: 5))
                    let topic = ev.raw.text("topic")
                    if !topic.isEmpty { Text(topic).font(.system(size: 11.5)).foregroundStyle(DQStyle.secondary) }
                    if let snap { Text(snap.displayID).font(.system(size: 11)).foregroundStyle(DQStyle.secondary).monospacedDigit() }
                    if isReview {
                        Text(store.text("到期/错题复测", "Review")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.orange)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    if let snap, !snap.algorithmMetaLabel.isEmpty {
                        Text(snap.algorithmMetaLabel).font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                    }
                    Spacer()
                    Button { if cursor > 0 { cursor -= 1 } } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(DQIconButtonStyle()).disabled(cursor <= 0)
                    Button { if cursor + 1 < totalCount { cursor += 1 } } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(DQIconButtonStyle()).disabled(cursor + 1 >= totalCount)
                }
                Text(ev.title).font(.system(size: 15.5, weight: .semibold)).textSelection(.enabled)
            }
            .padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(DQStyle.line))

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if isAlgo, let snap, !snap.leetcodeSlug.isEmpty {
                        InterviewAlgorithmDescriptionSection(question: snap, store: interview)
                            .padding(10).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line))
                            .task(id: snap.leetcodeSlug) {
                                await interview.ensureAlgorithmDescription(for: snap.leetcodeSlug, force: false)
                            }
                    }

                    if !revealed {
                        if typingMode {
                            VStack(alignment: .leading, spacing: 8) {
                                TextEditor(text: $draftAnswer)
                                    .font(.system(size: 13)).frame(minHeight: 84)
                                    .scrollContentBackground(.hidden)
                                    .padding(8).background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 8))
                                HStack {
                                    Button(store.text("改用直接翻卡自评", "Use flashcard flip")) { typingMode = false }
                                        .buttonStyle(DQButtonStyle())
                                    Spacer()
                                    Button(store.text("提交并对照答案", "Save & Reveal")) {
                                        submitAssessment("answered", answerText: draftAnswer)
                                    }.buttonStyle(DQButtonStyle(prominent: true))
                                        .disabled(draftAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                            .padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(DQStyle.line))
                        } else {
                            HStack(spacing: 10) {
                                Button { revealed = true } label: {
                                    Label(store.text("揭晓答案 (Space)", "Reveal Answer"), systemImage: "eye")
                                }
                                .buttonStyle(DQButtonStyle(prominent: true))
                                .keyboardShortcut(.space, modifiers: [])
                                if !isAlgo {
                                    Button { typingMode = true } label: {
                                        Label(store.text("先写简答", "Type Answer"), systemImage: "keyboard")
                                    }.buttonStyle(DQButtonStyle())
                                }
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 28)
                            .background(DQStyle.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(DQStyle.line))
                        }
                    } else if let snap {
                        if !ev.answer.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.text("你的作答", "Your Answer")).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                Text(ev.answer).font(.system(size: 13)).textSelection(.enabled)
                            }.padding(10).background(DQStyle.soft.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            if isAlgo {
                                ForEach(snap.solutions) { sol in
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(sol.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                        if !sol.note.isEmpty { InterviewMarkdownView(text: sol.note, fontSize: 13, libraryRoot: interview.root) }
                                        if !sol.code.isEmpty { InterviewMarkdownView(text: "```\n\(sol.code)\n```", fontSize: 12.5, libraryRoot: interview.root) }
                                    }
                                }
                            } else {
                                if !snap.memorizationAnswer.isEmpty {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(store.text("口述背诵精要", "Oral Key Points")).font(.system(size: 11, weight: .semibold)).foregroundStyle(DQStyle.accent)
                                        InterviewMarkdownView(text: snap.memorizationAnswer, fontSize: 13.5, libraryRoot: interview.root)
                                    }.padding(10).background(DQStyle.soft.opacity(0.4), in: RoundedRectangle(cornerRadius: 9))
                                }
                                if !snap.answer.isEmpty {
                                    DisclosureGroup(store.text("完整参考答案", "Full Reference Answer")) {
                                        InterviewMarkdownView(text: snap.answer, fontSize: 13.5, libraryRoot: interview.root).padding(.top, 6)
                                    }
                                }
                            }
                        }
                        .padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 11))
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(DQStyle.line))
                    }
                }
            }

            if revealed {
                HStack(spacing: 10) {
                    assessBtn(title: store.text("1 · 不会", "1 · Unknown"), icon: "exclamationmark.circle", color: .red, key: "1") {
                        submitAssessment("unknown")
                    }
                    assessBtn(title: store.text("2 · 模糊", "2 · Fuzzy"), icon: "questionmark.circle", color: .orange, key: "2") {
                        submitAssessment("vague")
                    }
                    assessBtn(title: store.text("3 · 熟练", "3 · Mastered"), icon: "checkmark.circle", color: DQStyle.success, key: "3") {
                        submitAssessment("known")
                    }
                }
            }
        }
    }

    private func assessBtn(title: String, icon: String, color: Color, key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.38)))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: [])
    }
}
