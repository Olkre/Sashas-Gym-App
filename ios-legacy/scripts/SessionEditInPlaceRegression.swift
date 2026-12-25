import Foundation

@main
struct SessionEditInPlaceRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let sessionsPath = root.appendingPathComponent("convex/sessions.ts")
        let viewModelPath = root.appendingPathComponent("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift")
        let remoteModelsPath = root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutRemoteModels.swift")
        let previousSessionPath = root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/PreviousSessionCurrentView.swift")
        let controlStripPath = root.appendingPathComponent("ios-legacy/SGym/Features/CurrentSession/Views/WorkoutSessionControlStrip.swift")

        guard let sessions = try? String(contentsOf: sessionsPath, encoding: .utf8),
              let viewModel = try? String(contentsOf: viewModelPath, encoding: .utf8),
              let remoteModels = try? String(contentsOf: remoteModelsPath, encoding: .utf8),
              let previousSession = try? String(contentsOf: previousSessionPath, encoding: .utf8),
              let controlStrip = try? String(contentsOf: controlStripPath, encoding: .utf8) else {
            fputs("FAIL: could not read session edit sources\n", stderr)
            exit(1)
        }

        let requirements: [(String, String, String)] = [
            (sessions, "function assertSessionCanEditEntries", "completed sessions must allow entry edits"),
            (sessions, "export const updateSessionTimes = mutation", "server must support updating start and end times"),
            (sessions, "session.status === \"active\" &&", "ghost sets must stay limited to live workouts"),
            (viewModel, "func saveEditedCompletedSession", "client must save history edits without re-ending"),
            (viewModel, "sessions:commitWorkoutSnapshot", "client must save workout edits in one request"),
            (viewModel, "endedAt: editedEndDate", "client must persist edited session times"),
            (viewModel, "sessionStartDate: session.startedAtDate", "edit must keep the original start time"),
            (viewModel, "sessionEndDate: session.endedAtDate", "edit must keep the original end time"),
            (viewModel, "pruneMissingExercises: false", "finishing a live workout must not delete exercises the phone has not loaded"),
            (remoteModels, "struct ConvexUpdateSessionTimesArgs", "client must encode session time updates"),
            (previousSession, "The workout stays in your history", "edit copy must describe in-place editing"),
            (controlStrip, "isEditingCompletedSession", "control strip must support history edit mode"),
            (controlStrip, "\"Save Changes\"", "history edit mode must offer a dedicated Save Changes button"),
            (
                controlStrip,
                "Color.clear\n                .frame(height: 36)\n                .frame(maxWidth: .infinity)\n                .overlay",
                "edit-mode DatePickers must be width-contained so they cannot widen the session layout"
            ),
            (
                controlStrip,
                "EditSessionSaveButtonStyle",
                "edit-mode Save Changes must use a distinct full-width button style"
            ),
        ]

        for (source, requirement, message) in requirements where !source.contains(requirement) {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }

        if controlStrip.contains(".scaleEffect(0.86)\n            .frame(maxWidth: .infinity, maxHeight: 36)") {
            fputs("FAIL: scaled DatePicker must not size the layout from its intrinsic width\n", stderr)
            exit(1)
        }

        if controlStrip.contains(".frame(width: isEditingCompletedSession ? 92 : nil)") {
            fputs("FAIL: edit-mode Save must be a full-width button, not a cramped 92pt strip control\n", stderr)
            exit(1)
        }

        // Edit must not reopen the finished workout into an active session.
        let editFunctionMarker = "func editCompletedSession"
        guard let editRange = viewModel.range(of: editFunctionMarker) else {
            fputs("FAIL: missing editCompletedSession\n", stderr)
            exit(1)
        }
        let afterEdit = viewModel[editRange.lowerBound...]
        let nextFunc = afterEdit.range(of: "\n    func ", options: [], range: afterEdit.index(after: editRange.lowerBound)..<afterEdit.endIndex)
        let editBody = nextFunc.map { afterEdit[..<$0.lowerBound] } ?? afterEdit.prefix(2500)
        if editBody.contains("sessions:reopenSession") {
            fputs("FAIL: editCompletedSession must not reopen the session\n", stderr)
            exit(1)
        }

        print("Session edit-in-place regression passed.")
    }
}
