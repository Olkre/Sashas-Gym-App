import SwiftUI

struct Toast {
    private(set) var id: String = UUID().uuidString
    var symbol: String
    var symbolFont: Font
    var symbolForegroundStyle: (Color, Color)
    var title: String
    var message: String

    static func personalRecord(
        weight: String,
        reps: String,
        previousWeight: Double,
        previousReps: Int,
        previousAchievedAt: Date
    ) -> Toast {
        let when = previousAchievedAt.formatted(.relative(presentation: .named, unitsStyle: .wide))
        let previousLabel = "\(Int(previousWeight)) lbs × \(previousReps) reps · \(when)"

        return Toast(
            symbol: "trophy.fill",
            symbolFont: .system(size: 32),
            symbolForegroundStyle: (.white, .orange),
            title: "New PR · \(weight) lbs × \(reps)",
            message: "Last PR was \(previousLabel)"
        )
    }

    static func streakContinuation(days: Int) -> Toast {
        Toast(
            symbol: "flame.fill",
            symbolFont: .system(size: 32),
            symbolForegroundStyle: (.orange, .yellow),
            title: "\(days)-day streak!",
            message: "Congrats on keeping it going!"
        )
    }

    static func personalRecord(value: String, previousBest: String) -> Toast {
        Toast(
            symbol: "trophy.fill",
            symbolFont: .system(size: 32),
            symbolForegroundStyle: (.white, .orange),
            title: "You beat your PR!",
            message: "\(value) · Previous best: \(previousBest)"
        )
    }

    static var editModeRequired: Toast {
        Toast(
            symbol: "pencil.circle.fill",
            symbolFont: .system(size: 32),
            symbolForegroundStyle: (.white, .accentColor),
            title: "Session needs to be in edit mode",
            message: "Tap Edit Session to make changes."
        )
    }
}

extension PersonalRecordBenchmark {
    func toast(weight: String, reps: String) -> Toast {
        Toast.personalRecord(
            weight: weight,
            reps: reps,
            previousWeight: self.weight,
            previousReps: self.reps,
            previousAchievedAt: achievedAt
        )
    }
}
