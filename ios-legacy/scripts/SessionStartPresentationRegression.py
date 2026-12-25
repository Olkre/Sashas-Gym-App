"""Run from the repository root: python3 ios-legacy/scripts/SessionStartPresentationRegression.py."""

from pathlib import Path
import subprocess
import tempfile

source = Path('ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift').read_text()
start = source.index('    private func openStartedSession() {')
end = source.index('\n    private func openCurrentSession()', start)
method = source[start:end].replace('private func', 'func')
dashboard = Path('ios-legacy/SGym/Other/App/Views/HomeDashboardView.swift').read_text()
active_start = dashboard.index('    private var isSessionActive: Bool {')
active_end = dashboard.index('\n    var body:', active_start)
active_property = dashboard[active_start:active_end].replace('private var', 'var')
harness = '''
import Foundation
final class Model {
    var didStart = false
    func startSession() { didStart = true }
}
final class Harness {
    let viewModel = Model()
    var sessionPresentationRoute: Int?
    var isStartingNewSession = false
    var isEndingCurrentSession = false
    var sessionSaveError: String?
    var didOpen = false
    func openCurrentSession() { didOpen = true; sessionPresentationRoute = 1 }
METHOD
}
let harness = Harness()
harness.openStartedSession()
guard harness.didOpen, !harness.viewModel.didStart, harness.isStartingNewSession else {
    print("FAIL: Start tap must present before saving or changing its label")
    exit(1)
}
harness.isStartingNewSession = false
harness.openStartedSession()
guard !harness.isStartingNewSession else {
    print("FAIL: repeated taps must not restart presentation")
    exit(1)
}
for saving in [true, false] {
    let pending = Harness()
    pending.isEndingCurrentSession = saving
    pending.sessionSaveError = saving ? nil : "Save failed"
    pending.openStartedSession()
    assert(pending.didOpen && !pending.isStartingNewSession && !pending.viewModel.didStart,
           "A pending/failed save must return to the existing session")
}
struct Dashboard {
    var isStartingNewSession = false
    var sessionStartDate: Date?
    var workoutExercises: [Int] = []
ACTIVE_PROPERTY
}
var dashboard = Dashboard()
assert(!dashboard.isSessionActive)
dashboard.isStartingNewSession = true
dashboard.sessionStartDate = Date()
assert(!dashboard.isSessionActive, "Start label must survive session creation")
dashboard.workoutExercises = [1]
assert(!dashboard.isSessionActive, "Keep the start label behind the cover")
dashboard.isStartingNewSession = false
assert(dashboard.isSessionActive, "Returning home must offer Continue")
print("Session start tap and label regression passed")
'''.replace('METHOD', method).replace('ACTIVE_PROPERTY', active_property)
with tempfile.TemporaryDirectory(prefix="session-start-regression-") as directory:
    swift_file = Path(directory) / 'main.swift'
    swift_file.write_text(harness)
    subprocess.run(['swift', str(swift_file)], check=True)

assert 'guard !isStartingNewSession, isSessionStatusLoaded, let sessionStartDate' in dashboard
assert 'isStartingNewSession = false' in source.split('onDismiss: {', 1)[1].split('}', 1)[0]
assert 'guard !Task.isCancelled else { return }\n                    viewModel.startSession()' in source
print('PASS: session presentation and dashboard label regression')
