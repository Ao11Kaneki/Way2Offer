import SwiftUI

private enum MergeSectionSource: Hashable {
    case primary, secondary, combined, fresh
}

struct MergeTasksSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss

    let primary: LearningTask
    let secondary: LearningTask

    @State private var draft: TaskDraft
    @State private var identitySource: MergeSectionSource = .primary
    @State private var scheduleSource: MergeSectionSource = .primary
    @State private var optionsSource: MergeSectionSource
    @State private var historySource: TaskMergeHistorySource = .combineBoth
    @State private var creatingCategory = false
    @State private var categoryName = ""
    @State private var categoryError = false
    @FocusState private var nameFocused: Bool

    private let mergedOptionsCandidate: [TaskOption]?

    init(primary: LearningTask, secondary: LearningTask) {
        self.primary = primary
        self.secondary = secondary
        let combined = WorkspaceData.mergedOptions(primary: primary.options, secondary: secondary.options)
        self.mergedOptionsCandidate = combined
        var initial = TaskDraft(task: primary)
        let pPhases = primary.phaseIDs ?? []
        let sPhases = secondary.phaseIDs ?? []
        initial.phaseIDs = (!pPhases.isEmpty && !sPhases.isEmpty) ? Set(pPhases).union(sPhases) : []
        if combined != nil {
            initial.optionsEnabled = true
            initial.options = combined!
            _optionsSource = State(initialValue: .combined)
        } else if !(primary.options ?? []).isEmpty {
            _optionsSource = State(initialValue: .primary)
        } else if !(secondary.options ?? []).isEmpty {
            initial.optionsEnabled = true
            initial.options = secondary.options!
            _optionsSource = State(initialValue: .secondary)
        } else {
            _optionsSource = State(initialValue: .primary)
        }
        _draft = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    FormHeading(title: store.text("合并待办", "Merge tasks"))
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .buttonStyle(DQIconButtonStyle())
                        .accessibilityLabel(store.text("关闭", "Close"))
                }
                sourceHeaderBar
            }
            .frame(maxWidth: 660)
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    identitySection
                    Divider()
                    scheduleSection
                    Divider()
                    optionsSection
                    Divider()
                    historySection
                }
                .frame(maxWidth: 660)
                .padding(.horizontal, 20).padding(.vertical, 8)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)

            Divider()
            actions
                .padding(.horizontal, 20).padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(DQStyle.surface)
        }
        .background(DQStyle.canvas)
        .animation(DQStyle.spring, value: draft.isValid)
        .animation(DQStyle.spring, value: categoryError)
        .onAppear { nameFocused = true }
    }

    private var sourceHeaderBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                taskBadge("A", color: DQStyle.accent)
                Text(primary.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DQStyle.ink)
                    .lineLimit(1)
                    .help(primary.title)
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DQStyle.secondary)
                taskBadge("B", color: DQStyle.success)
                Text(secondary.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DQStyle.ink)
                    .lineLimit(1)
                    .help(secondary.title)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Button(store.text("全选 A", "All A")) { applyAll(.primary) }
                    .buttonStyle(DQIconButtonStyle(active: allSectionsMatch(.primary)))
                Button(store.text("全选 B", "All B")) { applyAll(.secondary) }
                    .buttonStyle(DQIconButtonStyle(active: allSectionsMatch(.secondary)))
                Button(store.text("全新", "Fresh")) { applyAll(.fresh) }
                    .buttonStyle(DQIconButtonStyle(active: allSectionsMatch(.fresh)))
            }
            .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line).allowsHitTesting(false))
    }

    private func taskBadge(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(color, in: RoundedRectangle(cornerRadius: 5))
    }

    private func sectionHeader(
        title: String,
        selection: Binding<MergeSectionSource>,
        allowCombined: Bool = false
    ) -> some View {
        var opts: [(value: MergeSectionSource, title: String)] = [
            (.primary, "A"),
            (.secondary, "B")
        ]
        if allowCombined {
            opts.append((.combined, store.text("合并", "Both")))
        }
        opts.append((.fresh, store.text("新建", "New")))
        return HStack(spacing: 12) {
            FieldLabel(title: title)
            Spacer(minLength: 8)
            DQSegmented(selection: selection, options: opts)
        }
    }

    private var identitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: store.text("名称与集合", "Name & collection"),
                selection: Binding(get: { identitySource }, set: { applyIdentity($0) })
            )
            TextField(store.text("任务名称", "Task name"), text: $draft.title)
                .focused($nameFocused).dqInput()
                .accessibilityLabel(store.text("任务名称", "Task name"))
            HStack(spacing: 12) {
                FieldLabel(title: store.text("集合", "Collection"))
                Picker(store.text("集合", "Collection"), selection: $draft.categoryID) {
                    Text(store.text("未分类", "Uncategorized")).tag(nil as UUID?)
                    ForEach(store.categories) { Text($0.name).tag(Optional($0.id)) }
                }.labelsHidden().pickerStyle(.menu).frame(maxWidth: 180)
                Button { withAnimation(DQStyle.spring) { creatingCategory.toggle() } } label: {
                    Image(systemName: creatingCategory ? "xmark" : "plus").frame(width: 12, height: 12)
                }.buttonStyle(DQIconButtonStyle(active: creatingCategory))
                    .help(store.text("新建集合", "New collection"))
                    .accessibilityLabel(store.text("新建集合", "New collection"))
                Spacer(minLength: 0)
            }
            if creatingCategory {
                HStack(spacing: 10) {
                    TextField(store.text("集合名称", "Collection name"), text: $categoryName).dqInput()
                        .onSubmit {
                            guard !categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                            if let id = store.addCategory(categoryName) {
                                draft.categoryID = id; categoryName = ""; creatingCategory = false; categoryError = false
                            } else { categoryError = true }
                        }
                    Button(store.text("添加", "Add")) {
                        if let id = store.addCategory(categoryName) {
                            draft.categoryID = id; categoryName = ""; creatingCategory = false; categoryError = false
                        } else { categoryError = true }
                    }.buttonStyle(DQButtonStyle()).disabled(categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if categoryError { FieldError(message: store.text("该集合已存在", "Collection already exists")) }
            }
        }
    }

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: store.text("计量与安排", "Measure & schedule"),
                selection: Binding(get: { scheduleSource }, set: { applySchedule($0) })
            )
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    FieldLabel(title: store.text("计量", "Measure"))
                    DQSegmented(
                        selection: Binding(get: { draft.unit }, set: { draft.selectUnit($0) }),
                        options: [(.count, store.text("数量", "Count")), (.minutes, store.text("时长", "Time"))],
                        fill: true
                    )
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 7) {
                    FieldLabel(title: store.text("安排", "Schedule"))
                    DQSegmented(
                        selection: $draft.daily.animation(DQStyle.spring),
                        options: [(true, store.text("每天", "Daily")), (false, store.text("指定日期", "On a date"))],
                        fill: true
                    )
                }.frame(maxWidth: .infinity)
            }
            HStack(spacing: 12) {
                quotaField(store.text("基本量 *", "Baseline *"), value: $draft.amount, placeholder: String(draft.unit.defaultTarget), editUnit: true)
                quotaField(store.text("目标量", "Goal"), value: $draft.goalAmount, placeholder: store.text("选填", "Optional"))
            }
            if !draft.countUnitIsValid {
                FieldError(message: store.text("单位最多 12 个字符，不能换行。", "Use up to 12 characters without line breaks."))
            }
            if draft.validTarget == nil || !draft.goalIsValid {
                FieldError(message: store.text("基本量须大于 0，目标量不能低于基本量。", "Baseline must be positive; goal must be at least the baseline."))
            }
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Text(store.text("计入每日达标", "Count toward daily achievement"))
                        .font(.system(size: 12, weight: .medium))
                    Toggle(store.text("计入每日达标", "Count toward daily achievement"), isOn: $draft.completionRequired)
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                Spacer(minLength: 0)
                if !draft.daily {
                    DatePicker(store.text("日期", "Date"), selection: $draft.date,
                               in: earliestDate..., displayedComponents: .date).datePickerStyle(.field)
                }
            }
            if !store.goalPhases.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel(title: store.text("所属状态", "Applicable phases"))
                    DQFlowLayout(spacing: 6, lineSpacing: 6) {
                        Button(store.text("全部通用", "All phases")) { draft.phaseIDs.removeAll() }
                            .buttonStyle(DQIconButtonStyle(active: draft.phaseIDs.isEmpty))
                            .font(.system(size: 11, weight: draft.phaseIDs.isEmpty ? .semibold : .regular))
                        ForEach(store.goalPhases) { phase in
                            let on = draft.phaseIDs.contains(phase.id)
                            Button(phase.name) {
                                if on { draft.phaseIDs.remove(phase.id) } else { draft.phaseIDs.insert(phase.id) }
                            }
                            .buttonStyle(DQIconButtonStyle(active: on))
                            .font(.system(size: 11, weight: on ? .semibold : .regular))
                        }
                    }
                }
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(
                title: store.text("内部选项", "Task options"),
                selection: Binding(get: { optionsSource }, set: { applyOptions($0) }),
                allowCombined: mergedOptionsCandidate != nil
            )
            HStack {
                Text(store.text("启用内部选项", "Enable task options"))
                    .font(.system(size: 12, weight: .medium))
                Spacer(minLength: 6)
                Toggle(store.text("内部选项", "Task options"), isOn: $draft.optionsEnabled)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if draft.optionsEnabled {
                TaskOptionsEditor(draft: $draft)
                    .frame(minHeight: 112, maxHeight: 180)
                if !draft.optionsAreValid {
                    FieldError(message: store.text("需保留 2–8 个不重复且非空的选项名称（≤ 30 字）。", "Keep 2–8 unique, non-empty options (up to 30 characters each)."))
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                FieldLabel(title: store.text("历史每日记录与数据", "History & daily records"))
                Spacer(minLength: 8)
                DQSegmented(selection: $historySource, options: [
                    (.keepPrimary, "A"),
                    (.keepSecondary, "B"),
                    (.combineBoth, store.text("合并", "Both")),
                    (.fresh, store.text("新建", "New"))
                ])
            }
            Text(historySummary)
                .font(.system(size: 11))
                .foregroundStyle(DQStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let mismatchNotice = unitMismatchNotice {
                Label(mismatchNotice, systemImage: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(DQStyle.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(DQStyle.line).allowsHitTesting(false))
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Spacer()
            Button(store.text("取消", "Cancel")) { dismiss() }
                .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
            Button(store.text("合并", "Merge")) {
                if store.mergeTasks(primary.id, with: secondary.id, draft: draft, historySource: historySource) != nil {
                    dismiss()
                }
            }
            .buttonStyle(DQButtonStyle(prominent: true))
            .disabled(!draft.isValid)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var earliestDate: Date {
        Calendar.current.startOfDay(for: min(primary.scheduledDate, secondary.scheduledDate, Date()))
    }

    private func quotaField(_ label: String, value: Binding<String>, placeholder: String, editUnit: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            FieldLabel(title: label)
            HStack(spacing: 8) {
                TextField(placeholder, text: value).textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .medium)).monospacedDigit().accessibilityLabel(label)
                if editUnit && draft.unit == .count {
                    TextField(store.text("个", "items"), text: $draft.countUnit)
                        .textFieldStyle(.plain).font(.system(size: 11))
                        .padding(.horizontal, 5).frame(width: 38, height: 24)
                        .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(DQStyle.line).allowsHitTesting(false))
                        .accessibilityLabel(store.text("数量单位", "Count unit"))
                } else {
                    Text(store.unitLabel(draft.unit, countUnit: draft.normalizedCountUnit))
                        .font(.system(size: 11)).foregroundStyle(DQStyle.secondary).lineLimit(1)
                }
            }.padding(.horizontal, 12).frame(height: 40).background(DQStyle.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(DQStyle.line).allowsHitTesting(false))
        }.frame(maxWidth: .infinity)
    }

    private func allSectionsMatch(_ source: MergeSectionSource) -> Bool {
        let historyMatches: Bool = switch source {
        case .primary: historySource == .keepPrimary
        case .secondary: historySource == .keepSecondary
        case .fresh: historySource == .fresh
        case .combined: historySource == .combineBoth
        }
        return identitySource == source && scheduleSource == source && optionsSource == source && historyMatches
    }

    private func applyAll(_ source: MergeSectionSource) {
        applyIdentity(source)
        applySchedule(source)
        applyOptions(source)
        switch source {
        case .primary: historySource = .keepPrimary
        case .secondary: historySource = .keepSecondary
        case .fresh: historySource = .fresh
        case .combined: historySource = .combineBoth
        }
    }

    private func applyIdentity(_ source: MergeSectionSource) {
        identitySource = source
        switch source {
        case .primary:
            draft.title = primary.title
            draft.categoryID = primary.categoryID
        case .secondary:
            draft.title = secondary.title
            draft.categoryID = secondary.categoryID
        case .fresh:
            draft.title = ""
            draft.categoryID = nil
        case .combined:
            break
        }
    }

    private func applySchedule(_ source: MergeSectionSource) {
        scheduleSource = source
        switch source {
        case .primary:
            applyTaskSchedule(primary)
        case .secondary:
            applyTaskSchedule(secondary)
        case .fresh:
            draft.unit = .count
            draft.countUnit = ""
            draft.amount = String(TaskUnit.count.defaultTarget)
            draft.goalAmount = ""
            draft.daily = true
            draft.completionRequired = true
            draft.date = Date()
        case .combined:
            break
        }
    }

    private func applyTaskSchedule(_ task: LearningTask) {
        draft.unit = task.unit
        draft.countUnit = task.countUnit ?? ""
        draft.amount = String(task.target)
        draft.goalAmount = task.goalTarget.map(String.init) ?? ""
        draft.daily = task.daily
        draft.completionRequired = task.isRequired
        draft.date = task.scheduledDate
    }

    private func applyOptions(_ source: MergeSectionSource) {
        optionsSource = source
        switch source {
        case .primary:
            applyTaskOptions(primary.options)
        case .secondary:
            applyTaskOptions(secondary.options)
        case .combined:
            if let merged = mergedOptionsCandidate {
                draft.optionsEnabled = true
                draft.options = merged
            }
        case .fresh:
            draft.optionsEnabled = false
            draft.options = [TaskOption(title: ""), TaskOption(title: "")]
        }
    }

    private func applyTaskOptions(_ options: [TaskOption]?) {
        if let options, !options.isEmpty {
            draft.optionsEnabled = true
            draft.options = options
        } else {
            draft.optionsEnabled = false
            draft.options = [TaskOption(title: ""), TaskOption(title: "")]
        }
    }

    private var historySummary: String {
        let daysA = store.accumulatedWork(for: primary.id).days.count
        let daysB = store.accumulatedWork(for: secondary.id).days.count
        let notesA = store.taskNotes.filter { $0.taskID == primary.id }.count
        let notesB = store.taskNotes.filter { $0.taskID == secondary.id }.count
        switch historySource {
        case .keepPrimary:
            return store.text(
                "继承 A（\(daysA) 天记录、\(notesA) 条备注、今日已完成 \(primary.completed)）；B 的今日进度会保留在今日记录中。",
                "Keep A (\(daysA) recorded days, \(notesA) notes, \(primary.completed) done today); B's progress stays in today's record."
            )
        case .keepSecondary:
            return store.text(
                "继承 B（\(daysB) 天记录、\(notesB) 条备注、今日已完成 \(secondary.completed)）；A 的今日进度会保留在今日记录中。",
                "Keep B (\(daysB) recorded days, \(notesB) notes, \(secondary.completed) done today); A's progress stays in today's record."
            )
        case .combineBoth:
            return store.text(
                "合并 A（\(daysA) 天、\(notesA) 备注）与 B（\(daysB) 天、\(notesB) 备注）：同单位历史与今日进度累加，备注按天合并，原始学习状态不变。",
                "Combine A (\(daysA) days, \(notesA) notes) and B (\(daysB) days, \(notesB) notes): matching-unit totals and today's progress add up; notes merge per day."
            )
        case .fresh:
            return store.text(
                "以全新待办开始（今日进度与结转清零）；A 与 B 的历史及今日已记录进度均会在学习记录中保留。",
                "Start fresh with 0 progress and carryover; A and B's past and today's recorded progress remain in learning history."
            )
        }
    }

    private var unitMismatchNotice: String? {
        let matches: (LearningTask) -> Bool = { task in
            task.unit == draft.unit && (draft.unit != .count || task.countUnit == draft.normalizedCountUnit)
        }
        switch historySource {
        case .keepPrimary where !matches(primary):
            return store.text("所选计量单位与 A 不同，A 今日已有进度会保留在历史记录中，新待办从 0 开始。",
                              "The selected unit differs from A. A's progress today will be kept in history and the merged task starts at 0.")
        case .keepSecondary where !matches(secondary):
            return store.text("所选计量单位与 B 不同，B 今日已有进度会保留在历史记录中，新待办从 0 开始。",
                              "The selected unit differs from B. B's progress today will be kept in history and the merged task starts at 0.")
        case .combineBoth where !matches(primary) || !matches(secondary):
            return store.text("部分待办的计量单位与当前设置不同，不同单位的今日与历史记录将按原单位保留。",
                              "Some source tasks use a different unit; mismatched today and historical records are preserved under their original units.")
        default:
            return nil
        }
    }
}
