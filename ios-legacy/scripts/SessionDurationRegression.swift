import Foundation

@main
struct SessionDurationRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let homePath = root.appendingPathComponent("convex/home.ts")
        let modelsPath = root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutModels.swift")
        let recentSessionPath = root.appendingPathComponent("ios-legacy/SGym/Other/Workout/RecentSessionModels.swift")
        let viewModelPath = root.appendingPathComponent("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift")
        let remoteModelsPath = root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutRemoteModels.swift")
        let summaryPath = root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift")
        guard let home = try? String(contentsOf: homePath, encoding: .utf8),
              let models = try? String(contentsOf: modelsPath, encoding: .utf8),
              let recentSession = try? String(contentsOf: recentSessionPath, encoding: .utf8),
              let viewModel = try? String(contentsOf: viewModelPath, encoding: .utf8),
              let remoteModels = try? String(contentsOf: remoteModelsPath, encoding: .utf8),
              let summary = try? String(contentsOf: summaryPath, encoding: .utf8) else {
            fputs("FAIL: could not read session duration sources\n", stderr)
            exit(1)
        }

        let requirements = [
            (home, "function recordedActivityDurationMinutes", "server must recognize recorded activity duration"),
            (home, "metrics?.kind !== \"activity\"", "server must restrict the override to activity metrics"),
            (home, "const durationMinutes = sessionDurationMinutes", "session completion must use the shared duration policy"),
            (models, "var recordedActivityDuration: TimeInterval?", "client must expose recorded activity duration"),
            (recentSession, "if let recordedActivityDuration = workoutExercises.recordedActivityDuration", "history must prefer recorded activity duration"),
            (viewModel, "sessionStartDate: session.startedAtDate", "restarting/editing must retain the stored start time locally"),
            (viewModel, "startedAt: sessionStartDate.map { $0.timeIntervalSince1970 * 1_000 }", "restarting must send the stored start time to the server"),
            (viewModel, "sessions:updateSessionTimes", "editing a completed session must update stored times without reopening"),
            (remoteModels, "struct ConvexCreateSessionArgs", "session creation must accept an optional stored start time"),
            (remoteModels, "struct ConvexUpdateSessionTimesArgs", "session time edits must be encodable for Convex"),
            (home, "args: { startedAt: v.optional(v.number()) }", "server session creation must accept a stored start time"),
            (home, "startedAt,", "server must persist the requested start time"),
            (summary, "exercises.recordedActivityDuration ??", "summary must prefer recorded activity duration"),
        ]
        for (source, requirement, message) in requirements where !source.contains(requirement) {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }

        print("Session duration regression passed.")
    }
}
