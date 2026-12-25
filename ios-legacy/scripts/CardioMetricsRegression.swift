import Foundation

@main
struct CardioMetricsRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let models = try! String(
            contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutModels.swift"),
            encoding: .utf8
        )
        let remote = try! String(
            contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutRemoteModels.swift"),
            encoding: .utf8
        )
        let viewModel = try! String(
            contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift"),
            encoding: .utf8
        )
        let sessions = try! String(
            contentsOf: root.appendingPathComponent("convex/sessions.ts"),
            encoding: .utf8
        )

        let checks = [
            (models.contains("case \"activity\", \"cardio\": self = .activity"), "cardio must use the timed editor"),
            (remote.contains("case cardio(durationMinutes: Double, effort: Double)"), "cardio must have a wire metric"),
            (viewModel.contains("return .cardio("), "cardio sets must save as cardio"),
            (sessions.contains("reps = Math.round((m.durationMinutes ?? 0) * 60)"), "cardio history must return integral elapsed seconds"),
        ]
        for (passed, message) in checks where !passed {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
        print("Cardio metrics regression passed.")
    }
}
