import ActivityKit
import AppIntents
import Foundation

struct StartWorkoutBreakIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Start 3 Minute Break"
    static var description = IntentDescription("Starts a three minute workout break.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<WorkoutSessionAttributes>.activities {
            let duration = activity.content.state.breakDurationSeconds
            let breakEndDate = Date().addingTimeInterval(duration)
            var state = activity.content.state
            state.inactivityDeadline = Date().addingTimeInterval(25 * 60)
            state.breakEndDate = breakEndDate
            await activity.update(ActivityContent(state: state, staleDate: breakEndDate))
        }

        return .result()
    }
}

struct EndWorkoutBreakIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End Break"
    static var description = IntentDescription("Ends the current workout break.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<WorkoutSessionAttributes>.activities {
            var state = activity.content.state
            state.inactivityDeadline = Date().addingTimeInterval(25 * 60)
            state.breakEndDate = nil
            await activity.update(ActivityContent(state: state, staleDate: state.inactivityDeadline))
        }

        return .result()
    }
}

struct OpenAppIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Open App"
    static var description = IntentDescription("Opens the SashasGym application.")
    static var openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        return .result()
    }
}
