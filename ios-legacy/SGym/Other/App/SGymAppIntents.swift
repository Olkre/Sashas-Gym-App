import AppIntents
import Combine

enum SGymAppIntentAction: Equatable {
    case startWorkout
    case openExercises
    case openCoach
}

/// Bridges App Intents into the authenticated SwiftUI navigation tree.
@MainActor
final class SGymAppIntentCenter: ObservableObject {
    static let shared = SGymAppIntentCenter()

    @Published private(set) var generation = 0
    private(set) var pendingAction: SGymAppIntentAction?

    func send(_ action: SGymAppIntentAction) {
        pendingAction = action
        generation += 1
    }

    func clear(_ action: SGymAppIntentAction) {
        guard pendingAction == action else { return }
        pendingAction = nil
    }
}

private protocol SGymNavigationIntent: AppIntent {
    static var action: SGymAppIntentAction { get }
}

extension SGymNavigationIntent {
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        SGymAppIntentCenter.shared.send(Self.action)
        return .result()
    }
}

struct StartSGymWorkoutIntent: SGymNavigationIntent {
    static let title: LocalizedStringResource = "Start a Workout"
    static let description = IntentDescription("Open SGym and start a workout.")
    static let action = SGymAppIntentAction.startWorkout
}

struct OpenSGymExercisesIntent: SGymNavigationIntent {
    static let title: LocalizedStringResource = "Open Exercise Library"
    static let description = IntentDescription("Browse exercises in SGym.")
    static let action = SGymAppIntentAction.openExercises
}

struct OpenSGymCoachIntent: SGymNavigationIntent {
    static let title: LocalizedStringResource = "Open SGym Coach"
    static let description = IntentDescription("Open the Coach chat in SGym.")
    static let action = SGymAppIntentAction.openCoach
}

struct SGymAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartSGymWorkoutIntent(),
            phrases: [
                "Start a workout with \(.applicationName)",
                "Start my workout in \(.applicationName)"
            ],
            shortTitle: "Start Workout",
            systemImageName: "dumbbell.fill"
        )
        AppShortcut(
            intent: OpenSGymExercisesIntent(),
            phrases: [
                "Open exercises in \(.applicationName)",
                "Browse exercises with \(.applicationName)"
            ],
            shortTitle: "Exercises",
            systemImageName: "figure.strengthtraining.traditional"
        )
        AppShortcut(
            intent: OpenSGymCoachIntent(),
            phrases: [
                "Open Coach in \(.applicationName)",
                "Ask Coach in \(.applicationName)"
            ],
            shortTitle: "Coach",
            systemImageName: "message.fill"
        )
    }
}
