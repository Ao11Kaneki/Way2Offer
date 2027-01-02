import SwiftUI

struct TaskListView: View {
    @EnvironmentObject private var store: QuotaStore
    @EnvironmentObject private var interview: InterviewStore
    @Environment(\.isPaneVisible) private var isPaneVisible
    @State private var incompleteOnly = false
    @State private var query = ""
    @State private var viewingDate = Calendar.current.startOfDay(for: Date())
    @State private var backfillDraft: InlineBackfillDraft?
    @State private var pendingDateChange: Date?
    @State private var confirmCancelBackfill = false
    @State private var lastTaskScopeKey = ""
    @State private var showQuizConfig = false
    @State private var showQuizAnalytics = false
    @State private var activeQuizSession: InterviewSession?
    @AppStorage("dailyQuiz.inviteDismissed") private var quizInviteDismissed = false
    @FocusState private var searchFocused: Bool
    private var today: Date { store.data.currentDay }
    private var isViewingToday: Bool { store.route != .workspace || Calendar.current.isDate(viewingDate, inSameDayAs: today) }
    private var historyDay: LearningHistoryDay { store.data.recordedLearningDay(on: viewingDate) }
    private var collectionTasks: [LearningTask] {
        switch store.route {
        case .category(let id): store.tasks.filter { $0.categoryID == id && $0.isLearningActive }
        default: store.todayTasks()
        }
    }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shownTasks: [LearningTask] {
        collectionTasks.filter { task in
            (!incompleteOnly || !task.isDone)
                && (trimmedQuery.isEmpty || task.title.localizedCaseInsensitiveContains(trimmedQuery))
        }
    }
    private var regularShownTasks: [LearningTask] {
        guard store.route == .workspace else { return shownTasks }
        return shownTasks.filter { !$0.isDailyQuiz }
    }
    private var pinnedDailyQuizTask: LearningTask? {
        guard store.route == .workspace else { return nil }
        return collectionTasks.first(where: \.isDailyQuiz)
    }
    private var shouldShowPinnedQuizCard: Bool {
        guard store.route == .workspace else { return false }
        if let dq = pinnedDailyQuizTask {
            return (!incompleteOnly || !dq.isDone)
                && (trimmedQuery.isEmpty || dq.title.localizedCaseInsensitiveContains(trimmedQuery))
        }
        return !quizInviteDismissed && store.pausedDailyQuizTask == nil && !incompleteOnly && trimmedQuery.isEmpty
    }
    private var primaryShownTasks: [LearningTask] {
        guard store.route == .workspace, store.activePhase != nil else { return regularShownTasks }
        return regularShownTasks.filter { store.data.isTaskActiveInCurrentPhase($0) }
    }
    private var offPhaseShownTasks: [LearningTask] {
        guard store.route == .workspace, store.activePhase != nil else { return [] }
        return regularShownTasks.filter { !store.data.isTaskActiveInCurrentPhase($0) }
    }
    private var historyRows: [DayTaskRecord] { historyDay.record?.tasks ?? [] }
    private var shownHistoryRows: [DayTaskRecord] {
        let record = historyDay.record
        return historyRows.filter { row in
            let done = record.map { $0.hasProgress(for: row) && row.completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0) } ?? false
            return (!incompleteOnly || !done)
                && (trimmedQuery.isEmpty || row.title.localizedCaseInsensitiveContains(trimmedQuery))
        }
    }
    private var totalListCount: Int {
        if isViewingToday { return collectionTasks.count }
        if let draft = backfillDraft { return draft.record.tasks.count }
        return historyRows.count
    }
    private var incompleteListCount: Int {
        if isViewingToday { return collectionTasks.filter { !$0.isDone }.count }
        if let draft = backfillDraft {
            return draft.record.tasks.filter { row in
                let done = draft.currentCompleted(for: row) >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0)
                return !done
            }.count
        }
        let record = historyDay.record
        return historyRows.filter { row in
            let done = record.map { $0.hasProgress(for: row) && row.completed >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0) } ?? false
            return !done
        }.count
    }
    private var currentTaskScopeKey: String {
        switch store.route {
        case .workspace: "workspace:\(store.activeGoal?.id.uuidString ?? "")"
        case .category(let id): "category:\(id.uuidString):\(store.activeGoal?.id.uuidString ?? "")"
        default: ""
        }
    }
    private var orphanHistoryNotes: [TaskNote] {
        let ids = Set(historyRows.map(\.id))
        return historyDay.notes.filter {
            !ids.contains($0.taskID)
                && (trimmedQuery.isEmpty || $0.title.localizedCaseInsensitiveContains(trimmedQuery) || $0.content.localizedCaseInsensitiveContains(trimmedQuery))
        }
    }

    private var title: String {
        switch store.route {
        case .category(let id): store.categoryName(id)
        default: store.text("每日任务", "Daily tasks")
        }
    }

    var body: some View {
        let visibleTasks = shownTasks
        VStack(alignment: .leading, spacing: 10) {
            taskHeader
            if store.route == .workspace {
                GoalPhasesBar()
                HStack(alignment: .center, spacing: 10) {
                    StudyDaysSummary()
                    BaselineSummary(
                        dayRecord: isViewingToday ? nil : historyDay,
                        backfillDraft: isViewingToday ? nil : backfillDraft
                    ).fixedSize()
                }
                if isViewingToday {
                    if let leave = store.leave(on: today) {
                        activeLeaveBanner(leave)
                    }
                    if store.shouldOfferRestToday {
                        restPromptBanner
                    } else if store.isRestDay(on: today) {
                        activeRestBanner
                    }
                }
            }
            VStack(spacing: 8) {
                listToolbar
                if isViewingToday {
                    if collectionTasks.isEmpty {
                        ScrollView {
                            VStack(spacing: 8) {
                                if shouldShowPinnedQuizCard {
                                    DailyQuizTaskCardView(
                                        task: pinnedDailyQuizTask,
                                        onOpenConfig: { showQuizConfig = true },
                                        onOpenAnalytics: { showQuizAnalytics = true },
                                        onStartQuiz: { extra, reviewSess in
                                            launchDailyQuiz(extra: extra, reviewSession: reviewSess)
                                        },
                                        onDismissInvite: { quizInviteDismissed = true }
                                    )
                                    .padding(.horizontal, 6)
                                }
                                EmptyState(icon: "square.and.pencil", title: store.text("暂无任务", "No tasks"),
                                           subtitle: store.text("设定一个每日基本量，坚持完成就能点亮日历。",
                                                                "Set a daily baseline. Each day you meet it lights up the calendar."),
                                           button: store.text("新建待办", "New task")) { store.sheet = .newTask }
                            }
                        }
                        .scrollIndicators(.automatic)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if visibleTasks.isEmpty {
                        ScrollView {
                            VStack(spacing: 6) {
                                if shouldShowPinnedQuizCard {
                                    DailyQuizTaskCardView(
                                        task: pinnedDailyQuizTask,
                                        onOpenConfig: { showQuizConfig = true },
                                        onOpenAnalytics: { showQuizAnalytics = true },
                                        onStartQuiz: { extra, reviewSess in
                                            launchDailyQuiz(extra: extra, reviewSession: reviewSess)
                                        },
                                        onDismissInvite: { quizInviteDismissed = true }
                                    )
                                }
                                filteredEmpty
                                AddTaskRow()
                            }.padding(.horizontal, 6).padding(.vertical, 2)
                        }
                        .scrollIndicators(.automatic)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        let primaryIDs = primaryShownTasks.map(\.id)
                        let offPhaseIDs = offPhaseShownTasks.map(\.id)
                        List {
                            if shouldShowPinnedQuizCard {
                                DailyQuizTaskCardView(
                                    task: pinnedDailyQuizTask,
                                    alignWithReorderHandle: primaryIDs.count > 1,
                                    onOpenConfig: { showQuizConfig = true },
                                    onOpenAnalytics: { showQuizAnalytics = true },
                                    onStartQuiz: { extra, reviewSess in
                                        launchDailyQuiz(extra: extra, reviewSession: reviewSess)
                                    },
                                    onDismissInvite: { quizInviteDismissed = true }
                                )
                                .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                            }
                            ForEach(primaryShownTasks) { task in
                                TaskRow(task: task, visibleIDs: primaryIDs)
                                    .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                            }
                            .onMove { source, dest in
                                guard primaryIDs.count > 1 else { return }
                                var ids = primaryIDs
                                ids.move(fromOffsets: source, toOffset: dest)
                                guard ids != primaryIDs else { return }
                                _ = store.reorderTasks(ids)
                            }
                            if !offPhaseShownTasks.isEmpty {
                                HStack(spacing: 8) {
                                    Text(store.text("其他阶段 · 免结转", "Other phases · No carryover"))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(DQStyle.secondary)
                                    Rectangle().fill(DQStyle.line).frame(height: 1)
                                }
                                .padding(.top, 8).padding(.bottom, 2).padding(.horizontal, 4)
                                .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)

                                ForEach(offPhaseShownTasks) { task in
                                    TaskRow(task: task, isOffPhase: true, visibleIDs: offPhaseIDs)
                                        .listRowInsets(EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6))
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(Color.clear)
                                }
                                .onMove { source, dest in
                                    guard offPhaseIDs.count > 1 else { return }
                                    var ids = offPhaseIDs
                                    ids.move(fromOffsets: source, toOffset: dest)
                                    guard ids != offPhaseIDs else { return }
                                    _ = store.reorderTasks(ids)
                                }
                            }
                            AddTaskRow()
                                .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .environment(\.defaultMinListRowHeight, 10)
                        // List (NSTableView) re-lays out every row under animated transactions, which stutters on +1/-1.
                        .transaction { $0.animation = nil }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ScrollView {
                        historyListContent
                    }
                    .scrollIndicators(.automatic)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(maxHeight: .infinity)
            if store.route == .workspace {
                CalendarStrip(selectedDate: $viewingDate) { target in
                    requestDateChange(to: target)
                }
            }
        }.padding(.horizontal, 22).padding(.vertical, 16).frame(maxWidth: 1080, alignment: .leading).frame(maxWidth: .infinity)
            .onAppear {
                viewingDate = today
                if !currentTaskScopeKey.isEmpty { lastTaskScopeKey = currentTaskScopeKey }
            }
            .onChange(of: viewingDate) { _, _ in backfillDraft = nil }
            .onChange(of: currentTaskScopeKey) { _, nextKey in
                guard !nextKey.isEmpty else { return }
                if !lastTaskScopeKey.isEmpty && lastTaskScopeKey != nextKey {
                    incompleteOnly = false
                    query = ""
                    viewingDate = today
                    backfillDraft = nil
                }
                lastTaskScopeKey = nextKey
            }
            .onChange(of: store.data.currentDay) { oldDay, newDay in
                if Calendar.current.isDate(viewingDate, inSameDayAs: oldDay) { viewingDate = newDay }
            }
            .confirmationDialog(
                store.text("放弃未保存的补记修改？", "Discard unsaved backfill changes?"),
                isPresented: Binding(get: { pendingDateChange != nil || confirmCancelBackfill },
                                     set: { if !$0 { pendingDateChange = nil; confirmCancelBackfill = false } }),
                titleVisibility: .visible
            ) {
                Button(store.text("放弃并继续", "Discard"), role: .destructive) {
                    let next = pendingDateChange
                    pendingDateChange = nil
                    confirmCancelBackfill = false
                    withAnimation(.easeOut(duration: 0.15)) {
                        backfillDraft = nil
                        if let next { viewingDate = next }
                    }
                }
                Button(store.text("继续编辑", "Keep editing"), role: .cancel) {
                    pendingDateChange = nil
                    confirmCancelBackfill = false
                }
            } message: {
                Text(store.text("当前补记内容尚未保存，离开后将丢失已填写的完成量与备注。", "Unsaved backfill edits will be lost if you leave."))
            }
            .background {
                TaskShortcutsOverlay(
                    sheetState: store.sheetState,
                    isPaneVisible: isPaneVisible,
                    canUndo: backfillDraft == nil && !searchFocused,
                    isWorkspace: store.route == .workspace,
                    onSearch: { searchFocused = true },
                    onUndo: { _ = store.performUndo() },
                    onPrevDay: { shiftViewingDay(-1) },
                    onNextDay: { shiftViewingDay(1) },
                    onToday: { requestDateChange(to: today) }
                )
            }
            .sheet(isPresented: $showQuizConfig) {
                DailyQuizConfigSheet()
                    .environmentObject(store)
                    .environmentObject(interview)
            }
            .sheet(isPresented: $showQuizAnalytics) {
                DailyQuizAnalyticsSheet(
                    onOpenConfig: { showQuizConfig = true },
                    onDrillTopic: { qids, drillTitle in
                        launchDailyQuiz(extra: true, reviewSession: nil, questionIDs: qids, customTitle: drillTitle)
                    }
                )
                .environmentObject(store)
                .environmentObject(interview)
            }
            .sheet(item: $activeQuizSession) { sess in
                DailyQuizSessionSheet(
                    session: sess,
                    onStartExtra: {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            launchDailyQuiz(extra: true, reviewSession: nil)
                        }
                    }
                )
                .environmentObject(store)
                .environmentObject(interview)
            }
            .onChange(of: store.showDailyQuizConfigRequest) { _, requested in
                guard requested else { return }
                store.showDailyQuizConfigRequest = false
                if store.route != .workspace { store.route = .workspace }
                showQuizConfig = true
            }
    }

    private func launchDailyQuiz(
        extra: Bool,
        reviewSession: InterviewSession?,
        questionIDs: [String] = [],
        customTitle: String? = nil
    ) {
        if let reviewSession {
            activeQuizSession = reviewSession
            return
        }
        if store.dailyQuizTask == nil {
            if let paused = store.pausedDailyQuizTask {
                _ = store.resumeLearning(paused.id)
            } else {
                _ = store.configureDailyQuiz(spec: DailyQuizSpec(), enabled: true, completionRequired: true)
            }
        }
        let spec = store.dailyQuizTask?.dailyQuiz ?? DailyQuizSpec()
        let dayKey = WorkspaceData.dayKey(store.data.currentDay)
        do {
            let sess = try interview.startOrResumeDailyQuiz(
                spec: spec,
                dayKey: dayKey,
                extra: extra,
                questionIDs: questionIDs,
                customTitle: customTitle
            )
            store.syncDailyQuizProgress(interview.todayDailyQuizCounts(dayKey: dayKey))
            activeQuizSession = sess
        } catch {
            store.postToast(error.localizedDescription)
        }
    }

    private var taskHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    taskHeading
                    dateLabel
                }
                .fixedSize(horizontal: true, vertical: false)

                VStack(alignment: .leading, spacing: 3) {
                    taskHeading
                    dateLabel
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                QuickNoteEntryButton()
                if isViewingToday {
                    TaskHeaderActions()
                } else {
                    historyHeaderActions
                }
            }
        }
    }

    private var taskHeading: some View {
        HStack(spacing: 10) {
            GoalContextPicker()
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .tracking(-0.5)
                .lineLimit(1)
                .layoutPriority(1)
                .help(title)
        }
    }

    @ViewBuilder private var dateLabel: some View {
        let shownDate = isViewingToday ? today : viewingDate
        let formatted = shownDate.formatted(.dateTime.month().day().weekday(.wide).locale(store.language.locale))
        if store.route == .workspace {
            HStack(spacing: 4) {
                Button { shiftViewingDay(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold)).frame(width: 14, height: 18)
                }.buttonStyle(DQIconButtonStyle())
                    .help(store.text("查看前一天 (⌘[)", "Previous day (⌘[)"))
                    .accessibilityLabel(store.text("查看前一天", "Previous day"))
                if isViewingToday {
                    Text(formatted)
                        .font(.system(size: 12))
                        .foregroundStyle(DQStyle.secondary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                } else {
                    let status = historyDay.status
                    let statusText = CalendarCell.label(status, on: viewingDate, today: today, language: store.language)
                    HStack(spacing: 5) {
                        Text(formatted)
                        Text("·")
                        Text(statusText).fontWeight(.medium)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(status == .neutral ? DQStyle.secondary : status.color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((status == .neutral ? DQStyle.secondary : status.color).opacity(0.10), in: Capsule())
                    .lineLimit(1)
                    .contentTransition(.numericText())
                }
                Button { shiftViewingDay(1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).frame(width: 14, height: 18)
                }.buttonStyle(DQIconButtonStyle())
                    .disabled(isViewingToday)
                    .help(store.text("查看后一天", "Next day"))
                    .accessibilityLabel(store.text("查看后一天", "Next day"))
            }
        } else {
            Text(formatted)
                .font(.system(size: 12))
                .foregroundStyle(DQStyle.secondary)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
    }

    private func startBackfill() {
        guard store.activeGoal?.isComplete != true else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            backfillDraft = InlineBackfillDraft.load(on: viewingDate, from: store)
        }
    }

    private var historyHeaderActions: some View {
        HStack(spacing: 10) {
            if let draft = backfillDraft {
                Button(store.text("取消", "Cancel")) {
                    if draft.dirty {
                        confirmCancelBackfill = true
                    } else {
                        withAnimation(.easeOut(duration: 0.15)) { backfillDraft = nil }
                    }
                }
                .buttonStyle(DQButtonStyle())
                Button {
                    if draft.save(to: store) {
                        let key = WorkspaceData.dayKey(draft.date)
                        store.postToast(store.text("已保存 \(key) 的补记", "Backfill saved for \(key)"))
                        withAnimation(.easeOut(duration: 0.15)) { backfillDraft = nil }
                    }
                } label: {
                    Label(store.text("保存补记", "Save backfill"), systemImage: "checkmark")
                }
                .buttonStyle(DQButtonStyle(prominent: true))
                .disabled(!draft.valid || !draft.dirty)
                .keyboardShortcut("s", modifiers: .command)
            } else {
                if let leave = store.leave(on: viewingDate) {
                    Button { store.cancelLeave(on: viewingDate) } label: {
                        Label(store.text("撤销当天请假", "Cancel leave"), systemImage: "arrow.uturn.backward")
                    }.buttonStyle(DQButtonStyle())
                        .help(leave.reason)
                } else if store.isRestDay(on: viewingDate) {
                    Button { store.cancelRest(on: viewingDate) } label: {
                        Label(store.text("撤销当天休息", "Cancel rest"), systemImage: "arrow.uturn.backward")
                    }.buttonStyle(DQButtonStyle())
                } else {
                    Button { store.sheet = .leaveOn(viewingDate) } label: {
                        Label(store.text("请假/休息", "Leave / Rest"), systemImage: "cup.and.saucer")
                    }.buttonStyle(DQButtonStyle())
                }
                Button { startBackfill() } label: {
                    Label(store.text("补记", "Backfill"), systemImage: "calendar.badge.clock")
                }.buttonStyle(DQButtonStyle())
                    .disabled(store.activeGoal?.isComplete == true)
                Button { requestDateChange(to: today) } label: {
                    Label(store.text("回到今天", "Back to today"), systemImage: "arrow.uturn.right")
                }.buttonStyle(DQButtonStyle(prominent: true))
                    .help(store.text("回到今天 (⌘T)", "Back to today (⌘T)"))
            }
        }
        .fixedSize()
    }

    @ViewBuilder private var historyListContent: some View {
        let day = historyDay
        let rows = shownHistoryRows
        let orphans = orphanHistoryNotes
        VStack(alignment: .leading, spacing: 8) {
            if let leave = store.leave(on: viewingDate) {
                HStack(spacing: 8) {
                    Label(store.text("请假原因：\(leave.reason)", "Leave reason: \(leave.reason)"), systemImage: "cup.and.saucer")
                        .font(.system(size: 12)).foregroundStyle(DayStatus.leave.color)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(DayStatus.leave.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            } else if store.isRestDay(on: viewingDate) {
                HStack(spacing: 8) {
                    Label(store.text("当天休息", "Rest day"), systemImage: "moon.stars")
                        .font(.system(size: 12)).foregroundStyle(DayStatus.rest.color)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(DayStatus.rest.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            }

            if backfillDraft != nil {
                let draftBinding = Binding<InlineBackfillDraft>(
                    get: { backfillDraft ?? InlineBackfillDraft.load(on: viewingDate, from: store) },
                    set: { backfillDraft = $0 }
                )
                let draft = draftBinding.wrappedValue
                let editableRows = draft.record.tasks.filter { row in
                    let done = draft.currentCompleted(for: row) >= row.totalTarget && (row.baseline > 0 || row.totalTarget > 0)
                    return (!incompleteOnly || !done) && (trimmedQuery.isEmpty || row.title.localizedCaseInsensitiveContains(trimmedQuery))
                }
                if draft.record.inferred && !draft.record.skipFreshQuota {
                    HStack(spacing: 8) {
                        Toggle(store.text("抵扣已有结转", "Offset carryover"), isOn: Binding(
                            get: { draftBinding.wrappedValue.creditLegacyCarry },
                            set: { draftBinding.wrappedValue.creditLegacyCarry = $0; draftBinding.wrappedValue.dirty = true }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(DQStyle.soft.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
                }
                if editableRows.isEmpty {
                    if !trimmedQuery.isEmpty || (incompleteOnly && !draft.record.tasks.isEmpty) {
                        filteredEmpty
                    } else {
                        EmptyState(icon: "calendar.badge.clock",
                                   title: store.text("当天没有可补记的任务", "No tasks to backfill on this day"),
                                   subtitle: "",
                                   button: store.text("退出补记", "Exit backfill")) {
                            backfillDraft = nil
                        }
                    }
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(editableRows) { row in
                            InlineBackfillTaskRow(row: row, draft: draftBinding)
                        }
                    }
                    .padding(.horizontal, 1).padding(.vertical, 2)
                }
            } else if historyRows.isEmpty && day.notes.isEmpty {
                EmptyState(icon: "calendar.badge.clock", title: store.text("这一天没有学习记录", "No records on this day"),
                           subtitle: store.text("如有遗漏，可以直接补记当天的完成情况。", "If you studied on this day, you can backfill your progress."),
                           button: store.text("补记这一天", "Backfill this day")) {
                    startBackfill()
                }
            } else if rows.isEmpty && orphans.isEmpty {
                filteredEmpty
            } else if let record = day.record {
                LazyVStack(spacing: 6) {
                    ForEach(rows) { row in
                        HistoryTaskRow(row: row, record: record, date: viewingDate,
                                       notes: day.notes.filter { $0.taskID == row.id },
                                       onBackfill: { startBackfill() })
                    }
                    ForEach(orphans) { note in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(note.title).font(.system(size: 14, weight: .semibold))
                            InterviewMarkdownView(text: note.content, fontSize: 12)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .dqCard(radius: 12)
                    }
                }.padding(.horizontal, 1).padding(.vertical, 2)
            }
        }
    }

    private func requestDateChange(to target: Date) {
        let start = Calendar.current.startOfDay(for: target)
        guard start <= today, !Calendar.current.isDate(start, inSameDayAs: viewingDate) else { return }
        if backfillDraft?.dirty == true {
            pendingDateChange = start
        } else {
            viewingDate = start
        }
    }

    private func shiftViewingDay(_ delta: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: delta, to: viewingDate) else { return }
        requestDateChange(to: next)
    }

    private func activeLeaveBanner(_ leave: LeaveRecord) -> some View {
        HStack(spacing: 10) {
            Label(store.text("今日请假 · \(leave.reason)", "On leave today · \(leave.reason)"), systemImage: "cup.and.saucer")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DayStatus.leave.color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(DayStatus.leave.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DayStatus.leave.color.opacity(0.28)))
    }

    @ViewBuilder private var filteredEmpty: some View {
        VStack(spacing: 8) {
            if trimmedQuery.isEmpty {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 26)).foregroundStyle(DQStyle.success)
                    .symbolEffect(.bounce, value: incompleteOnly)
                Text(store.text("当前清单已全部完成。", "Everything in this list is complete."))
                Button(store.text("显示全部", "Show all")) { incompleteOnly = false }
                    .buttonStyle(DQIconButtonStyle(active: true))
            } else {
                Image(systemName: "magnifyingglass").font(.system(size: 20)).foregroundStyle(DQStyle.secondary)
                Text(store.text("没有匹配「\(trimmedQuery)」的待办", "No tasks match “\(trimmedQuery)”"))
                Button(store.text("清除搜索", "Clear search")) { query = "" }
                    .buttonStyle(DQIconButtonStyle(active: true))
            }
        }.font(.system(size: 13)).foregroundStyle(DQStyle.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 32)
    }

    private var listToolbar: some View {
        HStack(spacing: 8) {
            searchField
            DQSegmented(selection: $incompleteOnly, options: [
                (false, store.text("全部 \(totalListCount)", "All \(totalListCount)")),
                (true, store.text("未完成 \(incompleteListCount)", "Open \(incompleteListCount)"))
            ])
                .help(store.text("筛选未完成的待办", "Show only incomplete tasks"))
            Spacer(minLength: 0)
            toolbarButton(store.text("任务归档", "Archive"), icon: "archivebox",
                          help: store.text("暂停和已学完的任务", "Paused and finished tasks")) { store.sheet = .taskArchive }
        }.font(.system(size: 12))
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
            TextField(store.text("搜索 (⌘F)", "Search (⌘F)"), text: $query)
                .textFieldStyle(.plain).focused($searchFocused).frame(width: 150)
                .onExitCommand { query = ""; searchFocused = false }
                .accessibilityLabel(store.text("搜索待办", "Search tasks"))
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(DQStyle.secondary)
                    .accessibilityLabel(store.text("清除搜索", "Clear search"))
            }
        }.font(.system(size: 12)).padding(.horizontal, 9).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8).fill(DQStyle.surface))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(searchFocused ? DQStyle.accent.opacity(0.6) : DQStyle.line).allowsHitTesting(false))
            .animation(.easeOut(duration: 0.12), value: searchFocused)
    }

    private func toolbarButton(_ title: String, icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon) }
            .buttonStyle(DQIconButtonStyle()).help(help)
    }

    private var restPromptBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 16))
                .foregroundStyle(DayStatus.rest.color)
            Text(store.text("已连续达标 \(store.restStreakDays) 天，今天要休息一天吗？",
                            "You've met your goal \(store.restStreakDays) days in a row. Take a rest day today?"))
                .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 8)
            Button(store.text("继续学习", "Keep studying")) { store.dismissRestPromptToday() }
                .buttonStyle(DQButtonStyle())
            Button(store.text("休息一天", "Take a rest")) { store.takeRestToday() }
                .buttonStyle(DQButtonStyle(prominent: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(DayStatus.rest.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DayStatus.rest.color.opacity(0.28), lineWidth: 1))
    }

    private var activeRestBanner: some View {
        HStack(spacing: 10) {
            Label(store.text("今日休息", "Rest day today"),
                  systemImage: "moon.stars")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(DayStatus.rest.color)
            Spacer(minLength: 8)
            Button(store.text("撤销今日休息", "Cancel today's rest")) { store.cancelRest(on: today) }
                .buttonStyle(DQButtonStyle())
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(DayStatus.rest.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DayStatus.rest.color.opacity(0.25), lineWidth: 1))
    }
}

/// Dashed "add" affordance at the end of the list.
private struct AddTaskRow: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var hovering = false
    var body: some View {
        Button { store.sheet = .newTask } label: {
            Label(store.text("添加待办", "Add a task"), systemImage: "plus")
                .font(.system(size: 13, weight: hovering ? .medium : .regular))
                .foregroundStyle(hovering ? DQStyle.accent : DQStyle.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(hovering ? DQStyle.soft.opacity(0.6) : .clear))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(hovering ? DQStyle.accent.opacity(0.4) : DQStyle.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
            .onHover { hovering = $0 }
    }
}

private struct TaskShortcutsOverlay: View {
    @ObservedObject var sheetState: PresentedSheetState
    let isPaneVisible: Bool
    let canUndo: Bool
    let isWorkspace: Bool
    let onSearch: () -> Void
    let onUndo: () -> Void
    let onPrevDay: () -> Void
    let onNextDay: () -> Void
    let onToday: () -> Void

    var body: some View {
        if isPaneVisible && sheetState.sheet == nil {
            Group {
                Button("") { onSearch() }.keyboardShortcut("f")
                if canUndo {
                    Button("") { onUndo() }.keyboardShortcut("z", modifiers: .command)
                }
                if isWorkspace {
                    Button("") { onPrevDay() }.keyboardShortcut("[", modifiers: .command)
                    Button("") { onNextDay() }.keyboardShortcut("]", modifiers: .command)
                    Button("") { onToday() }.keyboardShortcut("t", modifiers: .command)
                }
            }
            .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }
}
