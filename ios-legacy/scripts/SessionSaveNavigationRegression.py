"""Exercise production save routing with a suspended remote write and cover dismissal."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift').read_text()

def method(name):
    start = source.index('    private func ' + name)
    end = source.index('\n    }', start) + len('\n    }')
    return source[start:end].replace('private func ', 'func ', 1)

methods = '\n'.join(method(name) for name in [
    'openStartedSession', 'openCurrentSession', 'resetCurrentSessionPresentation',
    'finishCurrentSessionView',
])
fixture = r'''
import Foundation
struct SessionSummaryData { let id = UUID() }
struct AppCardItem {}
struct WorkoutExercise {}
enum SessionPresentationRoute { case session; case summary(SessionSummaryData) }
struct PostHogSDK {
    static let shared = PostHogSDK()
    func capture(_ name: String, properties: [String: Any]) {}
}
struct PostHogExportLogger {
    static func info(_ name: String, attributes: [String: Any]) {}
}
@MainActor final class FakeViewModel {
    var isEditingCompletedSession = false
    var sessionStartDate: Date? = Date()
    var sessionEndDate: Date?
    var workoutExercises = [WorkoutExercise()]
    var errorMessage: String? = "Offline"
    var gate: CheckedContinuation<Bool, Never>?
    var writes = 0
    func endSession(authToken: String?) async -> Bool {
        writes += 1
        let success = await withCheckedContinuation { gate = $0 }
        gate = nil
        if success { sessionStartDate = nil; workoutExercises = [] }
        return success
    }
    func saveEditedCompletedSession(authToken: String?) async -> Bool {
        await endSession(authToken: authToken)
    }
}
@MainActor final class Home {
    let viewModel = FakeViewModel()
    var sessionPresentationRoute: SessionPresentationRoute? = .session
    var isStartingNewSession = false
    var isEndingCurrentSession = false
    var showStreakToast = false
    var sessionSaveError: String?
    var pendingSaveSummary: SessionSummaryData?
    var endingSessionStartDate: Date?
    var endingSessionEndDate: Date?
    var endingSessionCards: [AppCardItem]?
    var endingSessionExercises: [WorkoutExercise]?
    let authToken: String? = "fixture"
    var currentSessionCards: [AppCardItem] { [AppCardItem()] }
    func refreshAuthToken() async -> String? { authToken }
''' + methods + r'''
}
@main struct Regression {
    @MainActor static func waitForWrite(_ home: Home) async {
        for _ in 0..<1000 {
            if home.viewModel.gate != nil { return }
            await Task.yield()
        }
        fatalError("save did not start")
    }
    @MainActor static func main() async {
        // A view dismissal must neither cancel saving nor clear its snapshot.
        let home = Home()
        let summary = SessionSummaryData()
        let save = Task { await home.finishCurrentSessionView(summary) }
        await waitForWrite(home)
        guard case .summary = home.sessionPresentationRoute else { fatalError("summary missing") }
        home.sessionPresentationRoute = nil
        home.resetCurrentSessionPresentation() // fullScreenCover.onDismiss
        precondition(home.isEndingCurrentSession)
        precondition(home.pendingSaveSummary?.id == summary.id)
        precondition(home.endingSessionExercises?.count == 1)
        await home.finishCurrentSessionView(summary)
        precondition(home.viewModel.writes == 1, "dismissal allowed duplicate saving")
        home.openStartedSession()
        guard case .summary = home.sessionPresentationRoute else { fatalError("pending workout became editable") }
        precondition(!home.isStartingNewSession)
        home.sessionPresentationRoute = nil
        home.resetCurrentSessionPresentation()
        home.viewModel.gate!.resume(returning: true)
        await save.value
        precondition(home.sessionPresentationRoute == nil, "save reopened dismissed summary")
        precondition(!home.isEndingCurrentSession && home.pendingSaveSummary == nil)
        precondition(home.endingSessionExercises == nil)
        home.openStartedSession()
        guard case .session = home.sessionPresentationRoute else { fatalError("new session unavailable after save") }
        precondition(home.isStartingNewSession)

        // Failed saves remain recoverable even when the summary is gone.
        let failed = Home()
        let first = Task { await failed.finishCurrentSessionView(summary) }
        await waitForWrite(failed)
        failed.sessionPresentationRoute = nil
        failed.resetCurrentSessionPresentation()
        failed.viewModel.gate!.resume(returning: false)
        await first.value
        precondition(failed.sessionSaveError == "Offline")
        precondition(failed.pendingSaveSummary?.id == summary.id)
        failed.resetCurrentSessionPresentation()
        precondition(failed.endingSessionExercises?.count == 1)
        precondition(failed.viewModel.workoutExercises.count == 1)
        let retry = Task { await failed.finishCurrentSessionView(failed.pendingSaveSummary) }
        await waitForWrite(failed)
        precondition(failed.sessionSaveError == nil)
        precondition(failed.viewModel.writes == 2)
        precondition(failed.sessionPresentationRoute == nil, "retry reopened dismissed summary")
        failed.sessionPresentationRoute = nil
        failed.viewModel.gate!.resume(returning: true)
        await retry.value
        precondition(failed.sessionPresentationRoute == nil)
        precondition(failed.pendingSaveSummary == nil)

        // Keeping the summary open preserves the restart snapshot after saving.
        let visible = Home()
        let visibleSave = Task { await visible.finishCurrentSessionView(summary) }
        await waitForWrite(visible)
        visible.viewModel.gate!.resume(returning: true)
        await visibleSave.value
        guard case .summary = visible.sessionPresentationRoute else { fatalError("visible summary dismissed") }
        precondition(visible.endingSessionExercises?.count == 1)
        print("PASS: saving survives summary dismissal, duplicate protection, failure/retry, and visible summary")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-save-navigation-') as directory:
    swift = Path(directory) / 'Regression.swift'
    binary = Path(directory) / 'Regression'
    swift.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
