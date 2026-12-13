import SwiftUI

struct CalendarCell: View {
    let date: Date
    let status: DayStatus
    let selected: Bool
    var compact = false
    let action: () -> Void
    @State private var hovering = false
    static func label(_ status: DayStatus, on date: Date, language: AppLanguage) -> String {
        if Calendar.current.isDateInToday(date), status == .missed { return language.text("进行中", "In progress") }
        return status.label(language: language)
    }
    static func color(_ status: DayStatus) -> Color {
        status.color
    }
    private var isToday: Bool { Calendar.current.isDateInToday(date) }
    private var isFuture: Bool { date > Date() && !isToday }
    private var displayStatus: DayStatus { isToday && status == .missed ? .neutral : status }
    var body: some View {
        Button(action: action) {
            Text("\(Calendar.current.component(.day, from: date))")
                .font(.system(size: compact ? 10 : 12, weight: isToday ? .bold : .medium)).monospacedDigit()
                .foregroundStyle(isToday && displayStatus == .neutral ? DQStyle.accent
                                 : displayStatus == .neutral ? DQStyle.ink.opacity(isFuture ? 0.4 : 1) : Self.color(displayStatus))
                .frame(maxWidth: .infinity).frame(height: compact ? 22 : 30)
                .background(displayStatus == .neutral ? (hovering ? DQStyle.hover : DQStyle.canvas)
                            : Self.color(displayStatus).opacity(displayStatus.fillOpacity + (hovering ? 0.1 : 0)))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5)
                    .stroke(displayStatus == .leave ? Self.color(.leave).opacity(0.42) : .clear,
                            style: StrokeStyle(lineWidth: 0.7, dash: [2, 2])))
                .overlay(RoundedRectangle(cornerRadius: 5)
                    .stroke(selected ? DQStyle.accent.opacity(0.65) : (isToday ? DQStyle.accent.opacity(0.35) : .clear), lineWidth: 1))
                .overlay(alignment: .bottom) {
                    if isToday { Circle().fill(DQStyle.accent).frame(width: 3, height: 3).padding(.bottom, 2) }
                }
                .scaleEffect(hovering ? 1.06 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
