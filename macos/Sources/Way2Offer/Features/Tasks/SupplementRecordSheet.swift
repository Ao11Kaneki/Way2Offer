import SwiftUI

struct SupplementRecordSheet: View {
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var date: Date
    @State private var record: DayLearningRecord?
    @State private var inputs: [UUID: String] = [:]
    @State private var optionInputs: [UUID: OptionInputs] = [:]
    @State private var notes: [UUID: String] = [:]
    @State private var dirty = false
    @State private var previousDate: Date
    @State private var pendingDate: Date?
    @State private var confirmDateChange = false
    @State private var creditLegacyCarry = false
    private let onSaved: ((Date) -> Void)?

    init(date: Date = QuotaStore.yesterday(), onSaved: ((Date) -> Void)? = nil) {
        self.onSaved = onSaved
        _date = State(initialValue: date)
        _previousDate = State(initialValue: date)
    }
    private var valid: Bool {
        guard let record, !record.tasks.isEmpty else { return false }
        return notes.values.allSatisfy { $0.count <= 10_000 } &&
            inputs.values.allSatisfy { Self.amount(from: $0) != nil } &&
            optionInputs.values.allSatisfy {
                guard $0.edited else { return true }
                return $0.total.map { $0 <= 1_000_000 } ?? false
            }
    }

    private struct OptionInputs {
        let options: [TaskOption]
        var amounts: [UUID: String]
        var unassigned: String?
        var edited = false

        var values: [UUID: Int] { amounts.compactMapValues(SupplementRecordSheet.amount(from:)) }

        var total: Int? {
            let values = values
            guard values.count == amounts.count,
                  let remainder = SupplementRecordSheet.amount(from: unassigned ?? "") else { return nil }
            return values.values.reduce(remainder, +)
        }
    }

    nonisolated private static func amount(from text: String) -> Int? {
        if text.isEmpty { return 0 }
        guard let amount = Int(text), (0...1_000_000).contains(amount) else { return nil }
        return amount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                FormHeading(title: store.text("补记", "Backfill"))
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(DQIconButtonStyle())
                    .accessibilityLabel(store.text("关闭", "Close"))
            }
            HStack {
                DatePicker(store.text("日期", "Date"), selection: $date,
                           in: ...QuotaStore.yesterday(), displayedComponents: .date).datePickerStyle(.field)
                Spacer()
                Button(store.text("昨天", "Yesterday")) { date = QuotaStore.yesterday() }
                    .buttonStyle(DQButtonStyle())
            }
            if let record {
                if record.inferred {
                    if !record.skipFreshQuota {
                        Toggle(store.text("抵扣已有结转", "Offset carryover"), isOn: Binding(
                            get: { creditLegacyCarry }, set: { creditLegacyCarry = $0; dirty = true }))
                            .toggleStyle(.checkbox).font(.system(size: 11))
                    }
                }
                if record.onLeave {
                    Label(store.text("请假日", "Leave day"), systemImage: "cup.and.saucer")
                        .font(.system(size: 11)).foregroundStyle(DayStatus.leave.color)
                } else if record.isRestDay {
                    Label(store.text("休息日", "Rest day"), systemImage: "moon.stars")
                        .font(.system(size: 11)).foregroundStyle(DayStatus.rest.color)
                }
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(record.tasks) { row in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(row.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                        Text(quota(row)).font(.system(size: 10)).foregroundStyle(DQStyle.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    if let options = optionInputs[row.id] {
                                        let total = options.total.map(String.init) ?? "—"
                                        let display = options.edited || record.hasProgress(for: row) ? total : "—"
                                        let unit = store.unitLabel(row.unit, countUnit: row.countUnit)
                                        Text(store.text("合计 \(display) \(unit)", "Total \(display) \(unit)"))
                                            .font(.system(size: 12, weight: .medium)).monospacedDigit()
                                            .foregroundStyle(DQStyle.secondary)
                                    } else {
                                        progressField(
                                            record.hasProgress(for: row) ? "0" : store.text("未记录", "Unset"),
                                            label: store.text("\(row.title) 完成量", "\(row.title) progress"),
                                            text: Binding(get: { inputs[row.id] ?? "" }, set: {
                                                inputs[row.id] = $0; dirty = true
                                            })
                                        )
                                        fillButton(title: row.title) {
                                            inputs[row.id] = String(row.totalTarget); dirty = true
                                        }
                                    }
                                }
                                if let options = optionInputs[row.id] {
                                    optionFields(for: row, draft: options)
                                }
                                TextField(store.text("当天学到哪里了？", "What did you learn that day?"), text: Binding(
                                    get: { notes[row.id] ?? "" }, set: { notes[row.id] = $0; dirty = true }), axis: .vertical)
                                    .lineLimit(1...4).font(.system(size: 12)).textFieldStyle(.plain)
                                    .padding(8).background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
                                    .accessibilityLabel(store.text("\(row.title) 当天备注", "\(row.title) day note"))
                                if (notes[row.id]?.count ?? 0) > 10_000 {
                                    FieldError(message: store.text("备注不能超过 10000 字", "Notes are limited to 10,000 characters"))
                                }
                            }.padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                        if record.tasks.isEmpty {
                            Text(store.text("当天没有可补记的任务", "No tasks to backfill on this date"))
                                .font(.system(size: 12)).foregroundStyle(DQStyle.secondary).padding(.vertical, 30)
                        }
                    }
                }.frame(maxHeight: .infinity)
            }
            HStack {
                Button(store.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(store.text("保存", "Save")) {
                    var amounts: [UUID: Int] = [:]
                    for (id, rawText) in inputs {
                        if let val = Int(rawText) {
                            amounts[id] = val
                        } else if rawText.isEmpty,
                                  let record,
                                  let row = record.tasks.first(where: { $0.id == id }),
                                  record.hasProgress(for: row) {
                            amounts[id] = 0
                        }
                    }
                    var optionAmounts: [UUID: [UUID: Int]] = [:]
                    for (id, options) in optionInputs where options.edited {
                        amounts[id] = options.total
                        optionAmounts[id] = options.values
                    }
                    if store.supplementProgress(on: date, amounts: amounts, optionAmounts: optionAmounts,
                                                notes: notes, creditLegacyCarry: creditLegacyCarry) {
                        if let onSaved { onSaved(date) } else { dismiss() }
                    }
                }.buttonStyle(DQButtonStyle(prominent: true)).disabled(!valid || !dirty)
                    .keyboardShortcut("s", modifiers: .command)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(DQStyle.canvas)
            .onAppear { load(date) }
            .onChange(of: date) { _, newDate in
                guard !Calendar.current.isDate(newDate, inSameDayAs: previousDate) else { return }
                if dirty { pendingDate = newDate; date = previousDate; confirmDateChange = true }
                else { load(newDate) }
            }
            .confirmationDialog(store.text("放弃未保存的补记？", "Discard unsaved progress?"), isPresented: $confirmDateChange) {
                Button(store.text("切换日期", "Change date"), role: .destructive) {
                    if let pendingDate { dirty = false; previousDate = pendingDate; date = pendingDate; load(pendingDate) }
                }
            }
    }

    private func optionFields(for row: DayTaskRecord, draft: OptionInputs) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(draft.options) { option in
                HStack(spacing: 10) {
                    Text(option.title).font(.system(size: 12))
                    Spacer(minLength: 4)
                    progressField("0", label: store.text("\(row.title) · \(option.title) 完成量", "\(row.title) · \(option.title) progress"),
                                  text: Binding(get: { optionInputs[row.id]?.amounts[option.id] ?? "" },
                                                set: { setOptionAmount($0, optionID: option.id, taskID: row.id) }))
                    fillButton(title: option.title) {
                        guard let total = draft.total else { return }
                        let amount = draft.values[option.id, default: 0] + (row.totalTarget - total)
                        setOptionAmount(String(amount), optionID: option.id, taskID: row.id)
                    }
                    .disabled(draft.total.map { $0 >= row.totalTarget } ?? true)
                }
            }
            if draft.unassigned != nil {
                HStack(spacing: 10) {
                    Text(store.text("未归类", "Unassigned")).font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                    Spacer(minLength: 4)
                    progressField("0", label: store.text("\(row.title) 未归类完成量", "\(row.title) unassigned progress"),
                                  text: Binding(get: { optionInputs[row.id]?.unassigned ?? "" }, set: {
                                      optionInputs[row.id]?.unassigned = $0
                                      optionInputs[row.id]?.edited = true
                                      dirty = true
                                  }))
                }.padding(.trailing, 28)
            }
            if draft.edited, let total = draft.total, total > 1_000_000 {
                FieldError(message: store.text("合计不能超过 100 万", "Total cannot exceed 1,000,000"))
            }
        }
        .padding(.leading, 12)
    }

    private func setOptionAmount(_ value: String, optionID: UUID, taskID: UUID) {
        optionInputs[taskID]?.amounts[optionID] = value
        optionInputs[taskID]?.edited = true
        dirty = true
    }

    private func progressField(_ prompt: String, label: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text).textFieldStyle(.plain).multilineTextAlignment(.trailing)
            .font(.system(size: 14)).monospacedDigit().padding(8).frame(width: 76)
            .background(DQStyle.canvas, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(DQStyle.line).allowsHitTesting(false))
            .accessibilityLabel(label)
    }

    private func fillButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "checkmark.circle").font(.system(size: 18)) }
            .buttonStyle(.plain).foregroundStyle(DQStyle.accent)
            .help(store.text("补齐基本量", "Fill baseline"))
            .accessibilityLabel(store.text("补齐 \(title)", "Complete \(title)"))
    }

    private func load(_ date: Date) {
        store.advanceDay(to: Date())
        let record = store.learningRecord(on: date)
        self.record = record
        inputs = [:]
        optionInputs = [:]
        for row in record.tasks {
            let options = store.data.backfillOptions(for: row)
            guard !options.isEmpty else {
                inputs[row.id] = record.hasProgress(for: row) ? String(row.completed) : ""
                continue
            }
            let progress = row.optionProgress(upTo: row.completed)
            let amounts = Dictionary(progress.map { ($0.id, String($0.completed)) }, uniquingKeysWith: { _, last in last })
            let unassigned = row.completed - progress.reduce(0) { $0 + $1.completed }
            optionInputs[row.id] = OptionInputs(options: options, amounts: amounts,
                                                unassigned: unassigned > 0 ? String(unassigned) : nil)
        }
        notes = Dictionary(record.tasks.map { ($0.id, store.note(for: $0.id, on: date)?.content ?? "") }, uniquingKeysWith: { _, last in last })
        previousDate = date; dirty = false; creditLegacyCarry = false
    }
    private func quota(_ row: DayTaskRecord) -> String {
        let unit = store.unitLabel(row.unit, countUnit: row.countUnit)
        let prefix = row.isRequired ? "" : store.text("按需完成 · ", "Optional · ")
        let basic = prefix + store.text("基本 \(row.totalTarget) \(unit)", "Baseline \(row.totalTarget) \(unit)")
        return row.totalGoal.map { basic + store.text(" · 目标 \($0) \(unit)", " · Goal \($0) \(unit)") } ?? basic
    }
}
