import SwiftUI

struct CalendarCell: View {
    let date: Date
    let status: DayStatus
    let selected: Bool
    var compact = false
    var today: Date = Calendar.current.startOfDay(for: Date())
    var isWeekend = false
    let action: () -> Void
    @State private var hovering = false

    static func label(_ status: DayStatus, on date: Date, today: Date = Date(), language: AppLanguage) -> String {
        if Calendar.current.isDate(date, inSameDayAs: today), status == .missed {
            return language.text("进行中", "In progress")
        }
        return status.label(language: language)
    }
    static func color(_ status: DayStatus) -> Color {
        status.color
    }
    private var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: today) }
    private var isFuture: Bool { Calendar.current.startOfDay(for: date) > Calendar.current.startOfDay(for: today) && !isToday }
    private var displayStatus: DayStatus { isToday && status == .missed ? .neutral : status }
    var body: some View {
        Button(action: action) {
            Text("\(Calendar.current.component(.day, from: date))")
                .font(.system(size: compact ? 10.5 : 12, weight: isToday || selected ? .bold : .medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isToday && displayStatus == .neutral ? DQStyle.accent
                                 : displayStatus == .neutral ? DQStyle.ink.opacity(isFuture ? 0.52 : 1) : Self.color(displayStatus))
                .frame(maxWidth: .infinity).frame(height: compact ? 24 : 30)
                .background(
                    displayStatus == .neutral
                    ? (hovering ? DQStyle.hover : (isWeekend ? DQStyle.secondary.opacity(0.07) : DQStyle.canvas))
                    : Self.color(displayStatus).opacity(displayStatus.fillOpacity + (hovering ? 0.12 : 0.02))
                )
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5)
                    .stroke(displayStatus == .leave && !selected ? Self.color(.leave).opacity(0.58) : .clear,
                            style: StrokeStyle(lineWidth: 1, dash: [2.5, 2])))
                .overlay(RoundedRectangle(cornerRadius: 5)
                    .stroke(selected ? DQStyle.accent : (isToday ? DQStyle.accent.opacity(0.45) : .clear),
                            lineWidth: selected ? 1.6 : 1))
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
