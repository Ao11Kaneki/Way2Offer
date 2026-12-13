import Foundation

/// One wakeup at the next local midnight; no repeating minute polling.
@MainActor
final class DayBoundaryMonitor {
    private var timer: Timer?
    func start(onBoundary: @escaping @MainActor () -> Void) {
        stop()
        guard let next = Calendar.current.dateInterval(of: .day, for: Date())?.end else { return }
        let timer = Timer(fire: next.addingTimeInterval(1), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                onBoundary()
                self?.start(onBoundary: onBoundary)
            }
        }
        timer.tolerance = 2
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func stop() { timer?.invalidate(); timer = nil }
}
