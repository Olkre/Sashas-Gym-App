import Foundation

/// Launch eligibility only; never mutates the server's session lifecycle.
enum WorkoutLaunchPolicy {
    static let resumeWindow: TimeInterval = 5 * 60 * 60

    static func canResume(startedAt: Date?, savedAt: Date, now: Date = Date()) -> Bool {
        guard let startedAt, startedAt <= now, savedAt >= startedAt,
              savedAt <= now.addingTimeInterval(60) else { return false }
        return now.timeIntervalSince(savedAt) <= resumeWindow
    }
}
