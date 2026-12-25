"""Exercise production background error handling and remote identity assignment."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[2]
s = (root / 'ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift').read_text()
def method(start, end):
    return s[s.index(start):s.index(end, s.index(start))].replace('private func', 'func')
error = method('    private func recordBackgroundSyncError', '    private func scheduleSetUpdate')
assign = method('    private func assignRemoteSetIDs', '    private func removeRemoteSet')
fixture = '''
import Foundation
struct WorkoutExercise { typealias ID = Int; var id: Int; var sets: [WorkoutSet] }
struct WorkoutSet { typealias ID = Int; var id: Int; var remoteSetID: String? }
struct SavedExerciseSet { var id: String; var order: Double }
enum ConvexClientError { static func isTransient(_ error: Error) -> Bool { false } }
@MainActor final class Harness {
    var workoutExercises = [WorkoutExercise(id: 1, sets: [WorkoutSet(id: 10, remoteSetID: "kept")])]
    var errorMessage: String?
    func saveWorkoutDraft() {}
    func removeRemoteSet(_ id: String) async {}
ERROR
ASSIGN
}
@main struct Regression {
    @MainActor static func main() {
        let model = Harness()
        model.recordBackgroundSyncError(URLError(.cancelled))
        precondition(model.errorMessage == nil, "Cancelled saves must not show alerts")
        model.assignRemoteSetIDs(workoutExerciseID: 1, remoteSets: [SavedExerciseSet(id: "deleted", order: 0), SavedExerciseSet(id: "kept", order: 1)])
        precondition(model.workoutExercises[0].sets[0].remoteSetID == "kept", "Deleting a preceding row must not change a surviving set's remote ID")
        model.recordBackgroundSyncError(NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "Real failure"]))
        precondition(model.errorMessage == "Real failure", "Real sync errors must remain visible")
        print("PASS: cancellation stays silent and surviving sets retain remote identity")
    }
}
'''.replace('ERROR', error).replace('ASSIGN', assign)
with tempfile.TemporaryDirectory(prefix='set-sync-identity-') as d:
    path = Path(d) / 'main.swift'; path.write_text(fixture)
    binary = Path(d) / 'regression'
    subprocess.run(['swiftc', '-parse-as-library', str(root / 'ios-legacy/SGym/Other/Convex/ConvexRequestErrorPolicy.swift'), str(path), '-o', str(binary)], check=True)
    result = subprocess.run([str(binary)], capture_output=True, text=True)
    if result.returncode: raise SystemExit('FAIL: cancellation was surfaced or remote set identity changed')
    print(result.stdout.strip())
