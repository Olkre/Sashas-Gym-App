import Foundation

@main
struct SessionDeletionUndoRegression {
    @MainActor
    static func main() async throws {
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        let deletion = SessionDeletionUndo(undoDuration: .milliseconds(30))
        var deleted: [String] = []
        deletion.schedule(sessionID: "undo") { deleted.append("undo") }
        expect(deletion.hiddenSessionIDs.contains("undo"), "swipe must hide the session immediately")
        expect(deleted.isEmpty, "swipe must not permanently delete during Undo window")
        deletion.undo()
        try await Task.sleep(for: .milliseconds(80))
        expect(deleted.isEmpty, "Undo must cancel permanent deletion")
        expect(!deletion.hiddenSessionIDs.contains("undo"), "Undo must restore the session")

        deletion.schedule(sessionID: "expires") { deleted.append("expires") }
        deletion.schedule(sessionID: "expires") { deleted.append("duplicate") }
        try await Task.sleep(for: .milliseconds(80))
        expect(deleted == ["expires"], "expiry must delete exactly once")
        expect(deletion.pendingSessionIDs.isEmpty, "expired toast must dismiss")
        expect(deletion.hiddenSessionIDs.contains("expires"), "refresh must not resurrect a deleted row")

        deletion.schedule(sessionID: "first") { deleted.append("first") }
        deletion.schedule(sessionID: "second") { deleted.append("second") }
        deletion.undo()
        expect(!deletion.hiddenSessionIDs.contains("second"), "Undo must restore the latest swipe")
        try await Task.sleep(for: .milliseconds(80))
        expect(deleted == ["expires", "first"], "rapid swipes must keep independent deletion windows")

        deletion.schedule(sessionID: "failure") {
            throw NSError(domain: "Regression", code: 1, userInfo: [NSLocalizedDescriptionKey: "Offline"])
        }
        try await Task.sleep(for: .milliseconds(80))
        expect(!deletion.hiddenSessionIDs.contains("failure"), "failed deletion must restore the session")
        expect(deletion.errorMessage == "Offline", "failed deletion must explain the error")

        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let source = try String(contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/Workout/SessionDeletionUndo.swift"), encoding: .utf8)
        expect(source.contains("undoDuration: Duration = .seconds(5)"), "production Undo window must be five seconds")
        let home = try String(contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/HomeDashboardView.swift"), encoding: .utf8)
        expect(home.contains("sessionDeletion.schedule(sessionID: session.id)"), "HomeDashboardView must delay swipe deletion")
        expect(home.contains("SessionDeletionToastBanner(deletion: sessionDeletion)"), "home Undo toast must sit above the session action button")
        expect(home.contains(".modifier(SessionDeletionToast(deletion: sessionDeletion, showsBanner: false))"), "home keeps deletion failure alerts without duplicating its toast")

        for path in ["HomeExtrasViews.swift"] {
            let view = try String(contentsOf: root.appendingPathComponent("ios-legacy/SGym/Other/App/Views/\(path)"), encoding: .utf8)
            expect(view.contains("sessionDeletion.schedule(sessionID: session.id)"), "\(path) must delay swipe deletion")
            expect(view.contains("SessionDeletionToast(deletion: sessionDeletion)"), "\(path) must show Undo")
        }
        print("PASS: session deletion Undo, expiry, rapid swipes, failure recovery, and five-second window")
    }
}
