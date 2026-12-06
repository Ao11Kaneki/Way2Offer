import SwiftUI

struct LeaveSheet: View {
    private enum Mode: Hashable { case leave, rest }
    @EnvironmentObject private var store: QuotaStore
    @Environment(\.dismissSubwindow) private var dismiss
    @State private var mode: Mode = .leave
    @State private var start: Date
    @State private var days = "1"
    @State private var reason = ""
    @State private var carry = true
    @State private var overlapping = false
    private let onSaved: ((Date) -> Void)?
    private var isBackdated: Bool { start < Calendar.current.startOfDay(for: Date()) }

    init(start: Date = Date(), onSaved: ((Date) -> Void)? = nil) {
        _start = State(initialValue: Calendar.current.startOfDay(for: start))
        self.onSaved = onSaved
    }

    private var scheduledLeaves: [LeaveRecord] {
        store.data.leaves.filter {
            let end = Calendar.current.date(byAdding: .day, value: $0.days, to: $0.start)!
            return end > Calendar.current.startOfDay(for: Date())
        }.sorted { $0.start < $1.start }
    }

    private var scheduledRestDates: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return (store.data.restDays ?? []).compactMap { key in
            guard let date = formatter.date(from: key), WorkspaceData.dayKey(date) == key else { return nil }
            return date >= today ? date : nil
        }.sorted()
    }

    private var valid: Bool {
        guard Int(days).map({ (1...365).contains($0) }) == true else { return false }
        if mode == .rest { return true }
        return !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var headingTitle: String {
        switch mode {
        case .leave: isBackdated ? store.text("补请假", "Record past leave") : store.text("请假", "Take leave")
        case .rest: isBackdated ? store.text("补记休息", "Record past rest") : store.text("安排休息", "Schedule rest")
        }
    }

    private var confirmTitle: String {
        switch mode {
        case .leave: isBackdated ? store.text("确认补请假", "Record leave") : store.text("确认请假", "Schedule leave")
        case .rest: isBackdated ? store.text("确认补记休息", "Record rest") : store.text("确认休息", "Schedule rest")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 12) {
                        FormHeading(title: headingTitle)
                        Spacer(minLength: 8)
                        DQSegmented(selection: $mode, options: [
                            (.leave, store.text("请假", "Leave")),
                            (.rest, store.text("休息", "Rest"))
                        ])
                    }
                    if mode == .leave {
                        ForEach(scheduledLeaves) { leave in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(leave.start.formatted(.dateTime.month().day().locale(store.language.locale)) + " · " + store.text("\(leave.days) 天", "\(leave.days) days"))
                                        .font(.system(size: 12, weight: .medium))
                                    Text(leave.reason).font(.system(size: 12)).foregroundStyle(DQStyle.secondary).lineLimit(2)
                                }
                                Spacer(minLength: 0)
                                Button(leave.contains(Calendar.current.startOfDay(for: Date())) && leave.days > 1
                                       ? store.text("撤销剩余", "Cancel remaining") : store.text("撤销请假", "Cancel leave")) {
                                    if store.cancelRemainingLeave(leave.id) { overlapping = false }
                                }.buttonStyle(DQButtonStyle())
                            }.padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                    } else {
                        ForEach(scheduledRestDates, id: \.self) { date in
                            HStack(spacing: 12) {
                                Label(date.formatted(.dateTime.year().month().day().weekday(.abbreviated).locale(store.language.locale)),
                                      systemImage: "moon.zzz")
                                    .font(.system(size: 12, weight: .medium))
                                Spacer(minLength: 0)
                                Button(store.text("撤销休息", "Cancel rest")) {
                                    if store.cancelRest(on: date) { overlapping = false }
                                }.buttonStyle(DQButtonStyle())
                            }.padding(12).background(DQStyle.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            FieldLabel(title: store.text("开始日期", "START DATE"))
                            DatePicker(store.text("开始日期", "Start date"), selection: $start, displayedComponents: .date)
                                .labelsHidden().datePickerStyle(.field).controlSize(.large)
                            HStack(spacing: 8) {
                                Button(store.text("昨天", "Yesterday")) { start = QuotaStore.yesterday() }
                                    .buttonStyle(DQButtonStyle())
                                Button(store.text("今天", "Today")) { start = Calendar.current.startOfDay(for: Date()) }
                                    .buttonStyle(DQButtonStyle())
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel(title: mode == .leave ? store.text("请假天数", "DAYS AWAY") : store.text("休息天数", "REST DAYS"))
                            HStack(spacing: 6) {
                                TextField("1", text: $days).dqInput().monospacedDigit()
                                Stepper("", value: Binding(get: { Int(days) ?? 1 }, set: { days = String(min(max($0, 1), 365)) }),
                                        in: 1...365).labelsHidden()
                            }
                        }.frame(width: 130)
                    }
                    if mode == .leave {
                        Text(store.text("可选择过去日期补请假，也可提前安排请假。", "Choose a past date to record missed leave, or schedule leave ahead."))
                            .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel(title: store.text("原因 *", "Reason *"))
                            TextField(store.text("记录这次请假的原因", "What are you taking time off for?"), text: $reason, axis: .vertical)
                                .lineLimit(2...3).dqInput()
                        }
                        VStack(alignment: .leading, spacing: 11) {
                            FieldLabel(title: store.text("请假期间的基本量", "BASELINE DURING LEAVE"))
                            HStack(spacing: 9) {
                                ChoiceButton(title: store.text("往后结转", "Carry forward"), icon: "arrow.turn.down.right", selected: carry) { carry = true }
                                ChoiceButton(title: store.text("直接跳过", "Skip"), icon: "leaf", selected: !carry) { carry = false }
                            }
                        }
                    } else {
                        Text(store.text("休息日自动跳过当日新增基本量（原有结转保留），可选择过去日期补记或提前安排多天休息。",
                                        "Rest days skip fresh daily quotas while keeping older carryover. Choose past dates to backfill or schedule ahead."))
                            .font(.system(size: 12)).foregroundStyle(DQStyle.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if overlapping {
                        FieldError(message: mode == .leave
                                   ? store.text("请假日期与已有记录重叠。", "These dates overlap an existing leave.")
                                   : store.text("所选日期包含已有请假或休息记录。", "Selected dates overlap existing leave or rest days."))
                    }
                }.padding(24).frame(maxWidth: 620, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .top)
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            actions.padding(.horizontal, 24).padding(.vertical, 20)
                .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }.background(DQStyle.canvas)
            .onChange(of: mode) { _, _ in overlapping = false }
            .onChange(of: start) { _, _ in overlapping = false }
            .onChange(of: days) { _, _ in overlapping = false }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Spacer()
            Button(store.text("取消", "Cancel")) { dismiss() }.buttonStyle(DQButtonStyle()).keyboardShortcut(.cancelAction)
            Button(confirmTitle) {
                let count = Int(days) ?? 1
                let ok: Bool
                switch mode {
                case .leave: ok = store.addLeave(start: start, days: count, reason: reason, carryForward: carry)
                case .rest: ok = store.addRest(start: start, days: count)
                }
                if ok {
                    if let onSaved { onSaved(start) } else { dismiss() }
                } else { overlapping = store.errorMessage == nil }
            }.buttonStyle(DQButtonStyle(prominent: true)).disabled(!valid).keyboardShortcut(.defaultAction)
        }
    }
}
