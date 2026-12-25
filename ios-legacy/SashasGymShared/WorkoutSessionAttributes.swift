import ActivityKit
import Foundation

nonisolated struct WorkoutSessionAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var sessionStartDate: Date
        var sessionEndDate: Date?
        var exerciseCount: Int
        var setCount: Int
        var breakEndDate: Date?
        var breakDurationSeconds: Double
        var inactivityDeadline: Date? = nil
    }

    var workoutName: String
}

extension WorkoutSessionAttributes.ContentState {
    var isOnBreak: Bool {
        breakEndDate != nil
    }

    var activeBreakEndDate: Date? {
        guard let breakEndDate, breakEndDate > Date() else { return nil }
        return breakEndDate
    }

    var isCompleted: Bool {
        sessionEndDate != nil
    }

    var isBreakOver: Bool {
        breakEndDate != nil && activeBreakEndDate == nil
    }
}
