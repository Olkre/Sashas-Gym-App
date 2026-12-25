import Foundation

@main
struct SessionSummaryRoutingRegression {
    static var failures: [String] = []

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard !condition() else { return }
        failures.append(message)
    }

    static func source(_ relativePath: String) -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            fputs("FAIL: could not read \(relativePath)\n", stderr)
            exit(1)
        }
        return text
    }

    static func main() {
        let home = source("ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift")
        let viewModel = source("ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift")

        expect(
            home.contains("private enum SessionPresentationRoute"),
            "the session and its summary must be represented by one explicit presentation route"
        )
        expect(
            home.contains("case summary(SessionSummaryData)"),
            "the summary must be a first-class route instead of transient child/view-model state"
        )
        expect(
            home.contains("guard sessionPresentationRoute == nil else { return }"),
            "background active-session restoration must not replace an existing session or summary route"
        )
        expect(
            !home.contains("viewModel.dismissCompletedSessionSummary()"),
            "opening a workout must not implicitly clear summary state on the shared view model"
        )
        let finish = home.components(separatedBy: "private func finishCurrentSessionView").last ?? ""
        let summaryRoute = finish.range(of: "sessionPresentationRoute = .summary(summary)")
        let authRefresh = finish.range(of: "await refreshAuthToken()")
        expect(
            summaryRoute != nil && authRefresh != nil && summaryRoute!.lowerBound < authRefresh!.lowerBound,
            "the summary must open before authentication and remote saving"
        )
        expect(
            home.contains("isSummaryRestartEnabled: !isEndingCurrentSession && sessionSaveError == nil"),
            "restarting must wait until the pending workout has saved"
        )
        expect(
            home.contains("Task { await finishCurrentSessionView(summary) }") && home.contains("sessionSaveError = viewModel.errorMessage"),
            "failed saves must retain their error and offer a retry"
        )
        let summary = source("ios-legacy/SGym/Features/SessionSummary/SessionSummaryView.swift")
        let doneButton = summary.components(separatedBy: "Button(\"Done\")").last?.components(separatedBy: "private var bodyMap").first ?? ""
        expect(!doneButton.contains(".disabled("), "Done must remain available during saving and errors")
        expect(home.contains(".glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))"), "the saving toast must use native glass")
        expect(
            home.contains("sessionSaveSnackbar") && home.contains("Saving workout…"),
            "saving must be visible in a snackbar on the summary"
        )
        expect(
            home.contains("sessionPresentationRoute = .summary(summary)"),
            "a successful completion with a summary must still present the summary route"
        )
        expect(
            !home.contains("case .session, nil:"),
            "dismissing the summary must not fall back to the live session view"
        )
        expect(
            home.contains("case nil:"),
            "a nil presentation route must be handled explicitly while the cover dismisses"
        )
        expect(
            home.contains("title: \"Complete without summary\""),
            "session settings must include complete without summary"
        )
        expect(
            home.contains("pendingSessionCompletion = .withoutSummary"),
            "complete without summary must finish the workout without presenting a summary"
        )
        expect(
            viewModel.contains("@discardableResult"),
            "endSession must report whether the workout actually completed"
        )
        expect(
            viewModel.contains("func endSession(authToken: String? = nil) async -> Bool"),
            "endSession must return success or failure to the session cover"
        )

        guard failures.isEmpty else {
            for failure in failures {
                fputs("FAIL: \(failure)\n", stderr)
            }
            exit(1)
        }

        print("Session summary routing regression passed")
    }
}
