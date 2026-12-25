"""Exercise the production debounce with rapid edits and a pause during a gesture."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift').read_text()
start = source.index('    private func scheduleSetUpdate(')
end = source.index('    private func saveSetNow(', start)
method = source[start:end].replace('private func', 'func')
harness = '''
import Foundation
struct WorkoutExercise { typealias ID = Int }
struct WorkoutSet { typealias ID = Int }
@MainActor final class Harness {
    var dirtySetIDs: Set<Int> = []
    var isEndingSession = false
    var currentAuthToken: String? = "fixture"
    var setUpdateTasks: [Int: Task<Void, Never>] = [:]
    var setUpdateGenerations: [Int: UUID] = [:]
    var value = 0
    var saves: [Int] = []
    func saveSetNow(workoutExerciseID: Int, setID: Int, authToken: String) async throws { saves.append(value) }
    func recordBackgroundSyncError(_ error: Error) { fatalError("Unexpected sync failure: \\(error)") }
METHOD
}
@main struct Regression {
    @MainActor static func main() async throws {
        let model = Harness()
        for value in 1...10 {
            model.value = value
            model.scheduleSetUpdate(workoutExerciseID: 1, setID: 1)
            try await Task.sleep(for: .milliseconds(30))
        }
        try await Task.sleep(for: .milliseconds(700))
        guard model.saves.isEmpty else { fatalError("Saved during a short pause in ruler editing") }
        model.value = 99
        model.scheduleSetUpdate(workoutExerciseID: 1, setID: 1)
        let pending = model.setUpdateTasks[1]!
        await pending.value
        precondition(model.saves == [99], "Rapid edits must save only their final value")
        precondition(model.dirtySetIDs.isEmpty && model.setUpdateTasks.isEmpty)
        model.value = 100
        model.scheduleSetUpdate(workoutExerciseID: 1, setID: 1)
        model.setUpdateTasks[1]?.cancel()
        await model.setUpdateTasks[1]?.value
        precondition(model.saves == [99], "Cancelled debounce must not write")
        print("PASS: rapid edits coalesce, pauses do not save, and cancellation prevents writes")
    }
}
'''.replace('METHOD', method)
with tempfile.TemporaryDirectory(prefix='set-save-debounce-') as directory:
    swift = Path(directory) / 'main.swift'
    swift.write_text(harness)
    binary = Path(directory) / 'regression'
    subprocess.run(['swiftc', '-parse-as-library', str(swift), '-o', str(binary)], check=True)
    result = subprocess.run([str(binary)], capture_output=True, text=True)
    if result.returncode:
        raise SystemExit('FAIL: production debounce saved during a 700 ms editing pause')
    print(result.stdout.strip())
