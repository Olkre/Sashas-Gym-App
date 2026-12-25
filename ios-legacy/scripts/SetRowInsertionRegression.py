"""Run the production explicit accept path, including immediate ruler insertion."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
actions = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerActions.swift').read_text()
accept = actions[actions.index('    func acceptSuggestion('):actions.index('    func commitSuggestionAccept(')]
models = (root / 'ios-legacy/SGym/Other/Workout/WorkoutModels.swift').read_text()
workout_set = models[models.index('struct WorkoutSet:'):models.index('    var liftScore:')] + '}\n'
fixture = 'import Foundation\n' + workout_set + '''
struct Focus { var rowID: UUID }
struct SuggestionBurst { var isReject: Bool }
enum WorkoutHaptics { static func success() {} }
struct Storage {
    var suggestedSet: WorkoutSet
    var isSuggestionVisible = true
}
@MainActor final class Editor {
    var storage: Storage
    var usesRulerSets = true
    var isRapidRowMutation = false
    var isSuggestionAcceptCollapsing = false
    var suggestionBurst: SuggestionBurst?
    var focusedWorkoutField: Focus?
    var acceptSuggestionTask: Task<Void, Never>?
    var accepted: [WorkoutSet] = []
    init(_ set: WorkoutSet) { storage = Storage(suggestedSet: set) }
    func commitSuggestionAccept(_ set: WorkoutSet) {
        accepted.append(set)
        storage.isSuggestionVisible = false
        isSuggestionAcceptCollapsing = false
    }
ACCEPT
}
@main struct Regression {
    @MainActor static func main() async throws {
        let set = WorkoutSet(reps: "9", weight: "35")
        let ruler = Editor(set)
        ruler.acceptSuggestion(set)
        precondition(ruler.accepted == [set], "Ruler acceptance waited for a nonexistent collapse")
        precondition(!ruler.isSuggestionAcceptCollapsing && ruler.acceptSuggestionTask == nil)
        ruler.acceptSuggestion(set)
        precondition(ruler.accepted.count == 1, "Repeated tap inserted a duplicate")
        let legacy = Editor(set)
        legacy.usesRulerSets = false
        legacy.acceptSuggestion(set)
        precondition(legacy.accepted.isEmpty && legacy.isSuggestionAcceptCollapsing)
        try await Task.sleep(for: .milliseconds(350))
        precondition(legacy.accepted == [set], "Legacy collapse failed to commit")
        let rapid = Editor(set)
        rapid.usesRulerSets = false
        rapid.isRapidRowMutation = true
        rapid.acceptSuggestion(set)
        precondition(rapid.accepted == [set], "Rapid legacy acceptance stalled")
        print("PASS: immediate ruler insertion, stable set identity, repeated tap and legacy acceptance")
    }
}
'''.replace('ACCEPT', accept)
with tempfile.TemporaryDirectory(prefix='sgym-insertion-') as directory:
    file = Path(directory) / 'Fixture.swift'
    binary = Path(directory) / 'Fixture'
    file.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(file), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
