import Foundation

/// The stopwatch behind a timed set's Start button. It adds the running time
/// to whatever the set already holds, so a hold can be timed, then trimmed
/// with the scrubber or the wheel, then timed again.
struct TimedSetStopwatch: Equatable {
    /// The wheel and the scrubber stop at 23:59:59.
    static let maximumSeconds = 86_399

    private(set) var seconds: Int
    private(set) var startedAt: Date?

    init(seconds: Int = 0) {
        self.seconds = min(max(0, seconds), Self.maximumSeconds)
    }

    var isRunning: Bool { startedAt != nil }

    /// Whole seconds since Start; zero when stopped.
    func elapsed(at now: Date = Date()) -> Int {
        guard let startedAt else { return 0 }
        return max(0, Int(now.timeIntervalSince(startedAt)))
    }

    /// What the set reads right now: its saved time plus the running time.
    func total(at now: Date = Date()) -> Int {
        seconds + elapsed(at: now)
    }

    /// The same, to the fraction of a second, for the stopwatch readout.
    func preciseTotal(at now: Date = Date()) -> TimeInterval {
        let running = startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return min(TimeInterval(seconds) + running, TimeInterval(Self.maximumSeconds))
    }

    /// A stopwatch readout like the Clock app's: "0:45.32", "12:05.70",
    /// "1:02:05.70" past an hour.
    static func readout(_ interval: TimeInterval) -> String {
        let hundredths = Int((max(0, interval) * 100).rounded(.down))
        let total = hundredths / 100, fraction = hundredths % 100
        let hours = total / 3600, minutes = total / 60 % 60, seconds = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d.%02d", hours, minutes, seconds, fraction) }
        return String(format: "%d:%02d.%02d", minutes, seconds, fraction)
    }

    /// Sets the saved time (a scrub or the wheel). The running time keeps adding.
    mutating func set(seconds: Int) {
        self.seconds = min(max(0, seconds), Self.maximumSeconds)
    }

    mutating func start(at now: Date = Date()) {
        guard startedAt == nil else { return }
        startedAt = now
    }

    /// Folds the running time into the set and returns the new total.
    @discardableResult
    mutating func stop(at now: Date = Date()) -> Int {
        guard startedAt != nil else { return seconds }
        seconds = min(total(at: now), Self.maximumSeconds)
        startedAt = nil
        return seconds
    }
}
