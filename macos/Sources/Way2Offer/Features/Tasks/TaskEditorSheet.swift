import SwiftUI

struct TaskEditorSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var draft = TaskDraft()
    @State private var initialDraft = TaskDraft()
    @State private var creatingCategory = false
    @State private var categoryName = ""
    @State private var categoryError = false
    @State private var conversionSources: [TaskWorkUnitTotal]?
    @State private var confirmDiscard = false
    @FocusState private var nameFocused: Bool
    private let task: LearningTask?
    private var unitLocked: Bool {
        task.map { $0.completed > 0 || $0.carryOver > 0 || ($0.activeAdvance ?? 0) > 0 || ($0.advanceCredit ?? 0) > 0 } ?? false
    }
    private var isDirty: Bool { draft != initialDraft }

    init(task: LearningTask? = nil) {
        self.task = task
        let initial = task.map(TaskDraft.init(task:)) ?? TaskDraft()
        _draft = State(initialValue: initial)
        _initialDraft = State(initialValue: initial)
    }

    private func attemptClose() {
        if isDirty { confirmDiscard = true } else { dismiss() }
    }

    var body: some View {
        editor
            .disabled(conversionSources != nil)
            .accessibilityHidden(conversionSources != nil)
            .overlay {
                if let conversionSources {
                    ZStack {
                        Color.black.opacity(0.12).ignoresSafeArea()
                        TaskWorkConversionPrompt(sources: conversionSources,
                                                 unit: draft.unit, countUnit: draft.normalizedCountUnit,
                                                 retainedTotal: retainedTotal,
                                                 cancel: { self.conversionSources = nil },
                                                 save: { save(workConversions: $0) })
                            .padding(20)
                    }
                }
            }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    FormHeading(title: task == nil ? store.text("新建待办", "New task") : store.text("编辑待办", "Edit task"))
                    Spacer()
                    Button { attemptClose() } label: { Image(systemName: "xmark") }
                        .buttonStyle(DQIconButtonStyle())
                        .accessibilityLabel(store.text("关闭", "Close"))
                }
                TextField(store.text("任务名称", "Task name"), text: $draft.title)
                    .focused($nameFocused).dqInput().accessibilityLabel(store.text("任务名称", "Task name"))
                settingsFields
            }.frame(maxWidth: 660).padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    settingToggle(store.text("计入每日达标", "Count toward daily achievement"), isOn: $draft.completionRequired,
                                  detail: draft.completionRequired
                                  ? store.text("基本量参与达标，未完成部分自动结转。", "The baseline counts toward daily achievement. Unfinished work carries over.")
                                  : store.text("按需完成，不影响达标，不新增结转。已有结转和学习记录保留。", "Work as needed without affecting achievement or adding carryover. Existing carryover and records are kept."))
                    if !store.goalPhases.isEmpty {
                        phaseSelector
                    }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 12) {
                    settingToggle(store.text("内部选项", "Task options"), isOn: $draft.optionsEnabled,
                                  detail: store.text("提供多种执行方式，共用完成进度。", "Different ways to work, sharing the same progress."))
                    if draft.optionsEnabled {
                        TaskOptionsEditor(draft: $draft)
                        if !draft.optionsAreValid {
                            FieldError(message: store.text("需填写 2–8 个不重复且不超过 30 字的选项。", "Enter 2–8 unique options (max 30 chars each)."))
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }.frame(maxWidth: 660, maxHeight: .infinity)
                .padding(.horizontal, 20).padding(.bottom, 16)
            Divider()
            actions.padding(.horizontal, 20).padding(.vertical, 14)
                .frame(maxWidth: .infinity).background(DQStyle.surface)
        }.background(DQStyle.canvas)
            .onAppear {
                if task == nil, case .category(let id) = store.route { draft.categoryID = id }
                initialDraft = draft
                nameFocused = true
            }
            .confirmationDialog(store.text("放弃未保存的修改？", "Discard unsaved changes?"),
                                isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(store.text("放弃修改", "Discard"), role: .destructive) { dismiss() }
                Button(store.text("继续编辑", "Keep editing"), role: .cancel) { }
            }
    }

    private var settingsFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    FieldLabel(title: store.text("计量", "Measure"))
                    DQSegmented(selection: Binding(get: { draft.unit }, set: { draft.selectUnit($0, resetDefaults: task == nil) }),
                                options: [(.count, store.text("数量", "Count")), (.minutes, store.text("时长", "Time"))], fill: true)
                        .disabled(unitLocked)
                        .help(unitLocked ? store.text("保留已完成量与结转，计量单位不可更改", "The unit is locked to preserve progress and carryover") : "")
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 7) {
                    FieldLabel(title: store.text("安排", "Schedule"))
                    DQSegmented(selection: $draft.daily,
                                options: [(true, store.text("每天", "Daily")), (false, store.text("指定日期", "On a date"))], fill: true)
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
                if !draft.daily {
                    DatePicker(store.text("日期", "Date"), selection: $draft.date,
                               in: earliestDate..., displayedComponents: .date).datePickerStyle(.field)
                }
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
            Divider()
        }
    }

    private var phaseSelector: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(title: store.text("所属状态", "Applicable phases"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], alignment: .leading, spacing: 6) {
                phasePill(title: store.text("全部通用", "All phases"), selected: draft.phaseIDs.isEmpty) {
                    draft.phaseIDs.removeAll()
                }
                ForEach(store.goalPhases) { phase in
                    let selected = draft.phaseIDs.contains(phase.id)
                    phasePill(title: phase.name, selected: selected) {
                        if selected { draft.phaseIDs.remove(phase.id) }
                        else { draft.phaseIDs.insert(phase.id) }
                    }
                }
            }
        }
    }

    private func phasePill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(selected ? DQStyle.accent : DQStyle.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(selected ? DQStyle.accent.opacity(0.12) : DQStyle.surface, in: Capsule())
                .overlay(Capsule().stroke(selected ? DQStyle.accent.opacity(0.45) : DQStyle.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func settingToggle(_ title: String, isOn: Binding<Bool>, detail: String) -> some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.frame(maxWidth: .infinity, alignment: .topLeading).help(detail)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if task == nil && store.dailyQuizTask == nil {
                Button {
                    dismiss()
                    store.showDailyQuizConfigRequest = true
                } label: {
                    Label(
                        store.text(store.pausedDailyQuizTask == nil ? "开启每日小测" : "配置每日小测",
                                   store.pausedDailyQuizTask == nil ? "Enable Daily Quiz" : "Configure Daily Quiz"),
                        systemImage: "sparkles"
                    )
                }
                .buttonStyle(DQButtonStyle())
            }
            Spacer()
            Button(store.text("取消", "Cancel")) { attemptClose() }.buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
            Button(task == nil ? store.text("创建", "Create") : store.text("保存", "Save")) {
                if let task {
                    guard let current = store.tasks.first(where: { $0.id == task.id }),
                          current.unit != draft.unit || current.countUnit != draft.normalizedCountUnit else {
                        save()
                        return
                    }
                    store.advanceDay(to: Date())
                    let sources = store.data.workConversionSources(for: task.id, unit: draft.unit, countUnit: draft.normalizedCountUnit)
                    if sources.isEmpty { save() }
                    else { conversionSources = sources }
                } else { store.addTask(draft); dismiss() }
            }.buttonStyle(DQButtonStyle(prominent: true)).disabled(!draft.isValid)
                .keyboardShortcut(.defaultAction)
        }
    }
    private var retainedTotal: Int {
        guard let task else { return 0 }
        let destination = TaskWorkUnitTotal(unit: draft.unit, countUnit: draft.normalizedCountUnit, total: 0).id
        var work = store.data.accumulatedWork(for: task.id)
        work.days.removeAll { $0.date >= store.data.currentDay }
        return (work.totalsByUnit.first { $0.id == destination }?.total ?? 0) +
            (store.tasks.first { $0.id == task.id }?.completed ?? 0)
    }
    private func save(workConversions: [TaskWorkConversionInput]? = nil) {
        guard let task else { return }
        if store.updateTask(task.id, draft: draft, workConversions: workConversions) { dismiss() }
    }
    private var earliestDate: Date {
        Calendar.current.startOfDay(for: min(task?.scheduledDate ?? Date(), Date()))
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
                        .disabled(unitLocked).opacity(unitLocked ? 0.55 : 1)
                        .help(unitLocked ? store.text("保留已完成量、结转与延顺，单位不可更改", "The unit is locked to preserve progress, carryover, and advance") : "")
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
}

private struct TaskWorkConversionPrompt: View {
    @EnvironmentObject private var store: QuotaStore
    @State private var choices: [TaskWorkConversionChoice]
    let unit: TaskUnit
    let countUnit: String?
    let retainedTotal: Int
    let cancel: () -> Void
    let save: ([TaskWorkConversionInput]?) -> Void

    init(sources: [TaskWorkUnitTotal], unit: TaskUnit, countUnit: String?, retainedTotal: Int,
         cancel: @escaping () -> Void, save: @escaping ([TaskWorkConversionInput]?) -> Void) {
        _choices = State(initialValue: sources.map { TaskWorkConversionChoice(source: $0, amount: String($0.total)) })
        self.unit = unit; self.countUnit = countUnit; self.retainedTotal = retainedTotal
        self.cancel = cancel; self.save = save
    }

    private var inputs: [TaskWorkConversionInput] { choices.compactMap(\.input) }
    private var isValid: Bool { inputs.count == choices.count }
    private var unitLabel: String { store.unitLabel(unit, countUnit: countUnit) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(store.text("换算历史累计", "Convert previous totals"))
                .font(.system(size: 17, weight: .semibold))
            ScrollView {
                VStack(spacing: 10) {
                    ForEach($choices) { $choice in
                        HStack(spacing: 10) {
                            Text("\(choice.source.total) \(store.unitLabel(choice.source.unit, countUnit: choice.source.countUnit))")
                                .font(.system(size: 13, weight: .medium)).monospacedDigit()
                                .lineLimit(1).help(store.unitLabel(choice.source.unit, countUnit: choice.source.countUnit))
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(DQStyle.secondary)
                            TextField(store.text("数量", "Amount"), text: $choice.amount)
                                .dqInput().monospacedDigit().frame(width: 76)
                                .accessibilityLabel(store.text("\(choice.source.total) \(store.unitLabel(choice.source.unit, countUnit: choice.source.countUnit)) 换算后的数量", "Converted amount for \(choice.source.total) \(store.unitLabel(choice.source.unit, countUnit: choice.source.countUnit))"))
                                .disabled(choice.discarded).opacity(choice.discarded ? 0.4 : 1)
                            Text(unitLabel).font(.system(size: 12)).lineLimit(1).frame(maxWidth: 72, alignment: .leading).help(unitLabel)
                            Toggle(store.text("舍弃", "Discard"), isOn: $choice.discarded)
                                .toggleStyle(.checkbox).font(.system(size: 12)).fixedSize()
                                .accessibilityLabel(store.text("舍弃 \(choice.source.total) \(store.unitLabel(choice.source.unit, countUnit: choice.source.countUnit)) 的累计", "Discard the total of \(choice.source.total) \(store.unitLabel(choice.source.unit, countUnit: choice.source.countUnit))"))
                        }
                    }
                }
                .padding(4)
            }.frame(maxHeight: 200).fixedSize(horizontal: false, vertical: true)
            if choices.contains(where: { !$0.discarded && !$0.amount.isEmpty && $0.input == nil }) {
                FieldError(message: store.text("请输入 0 ~ 1000000 的整数", "Enter a whole number from 0 to 1,000,000"))
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text(store.text("新累计", "New total")).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                Spacer()
                Text(isValid ? "\(retainedTotal + inputs.reduce(0) { $0 + $1.convertedTotal }) \(unitLabel)" : "—")
                    .font(.system(size: 16, weight: .semibold)).monospacedDigit()
            }
            HStack(spacing: 8) {
                Spacer()
                Button(store.text("返回", "Back"), action: cancel)
                    .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Button(store.text("换算并保存", "Convert and save")) { save(inputs) }
                    .buttonStyle(DQButtonStyle()).disabled(!isValid)
                Button(store.text("按原单位保存", "Keep original units")) { save(nil) }
                    .buttonStyle(DQButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(maxWidth: 460)
            .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(DQStyle.line))
            .shadow(color: .black.opacity(0.15), radius: 18, y: 6)
    }
}
