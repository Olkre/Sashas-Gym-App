import ActivityKit
import Foundation

struct FastGymWorkoutAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var startedAt: Date
        var exerciseName: String
        var sets: Int
        var breakEnd: Date?
        var expiresAt: Date
        var exerciseCount: Int = 0
        var breakDurationSeconds: Double = 180
        var sessionEndDate: Date? = nil
        var inactivityDeadline: Date? = nil
        /// Shows "Check in" in place of "Open App" until the first exercise.
        var offersCheckIn: Bool? = nil

        var sessionStartDate: Date { startedAt }
        var setCount: Int { sets }
        var breakEndDate: Date? { breakEnd }
        var isOnBreak: Bool { breakEnd != nil }
        var activeBreakEndDate: Date? {
            guard let breakEnd, breakEnd > Date() else { return nil }
            return breakEnd
        }
        var isCompleted: Bool { sessionEndDate != nil }
        var isBreakOver: Bool {
            breakEnd != nil && activeBreakEndDate == nil
        }
    }

    var sessionId: String
    var workoutName: String = "SGym"
    var startedAt: Date
}
