"""Exercise production draft methods across gestures, debounce and lifecycle flushes."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift").read_text()
editor = source[source.index("private struct WorkoutRulerDraftEditor"):]
methods = editor[editor.index("    private func editWeight"):editor.rfind("}")]
methods = methods.replace("private func", "func")
models = (root / "ios-legacy/SGym/Other/Workout/WorkoutModels.swift").read_text()
workout_set = models[models.index("struct WorkoutSet:"):models.index("    var liftScore:")] + "}\n"
picker = (root / "ios-legacy/SGym/Components/WeightRuler/WeightRulerPicker.swift").read_text()
formatting = picker[picker.index("    static func numberString"):picker.index("    static func weightString")]
fixture = "import Foundation\n" + workout_set + "enum WeightRulerPicker {\n" + formatting + "}\n" + '''
@MainActor final class DraftHarness {
    var set: WorkoutSet { didSet { commits.append(set) } }
    let setID: WorkoutSet.ID
    var weight: Double
    var reps: Int
    var weightChanged = false
    var repsChanged = false
    var interacting = false
    var pendingTask: Task<Void, Never>?
    var isVisible = true
    var persisted: WorkoutSet?
    func flushSave() { persisted = set }
    var commits: [WorkoutSet] = []
    init(_ set: WorkoutSet) {
        self.set = set
        setID = set.id
        weight = Double(set.weight) ?? 0
        reps = Int(set.reps) ?? 1
    }
METHODS
}
@main struct Regression {
    @MainActor static func main() async throws {
        let original = WorkoutSet(reps: "12", weight: "135", comment: "Original note")
        let editor = DraftHarness(original)
        editor.interactionChanged(true)
        for value in 136...175 { editor.editWeight(Double(value)) }
        editor.editReps(15)
        try await Task.sleep(for: .milliseconds(450))
        precondition(editor.commits.isEmpty, "A paused gesture rebuilt the workout container")
        precondition(editor.weight == 175 && editor.reps == 15, "Live labels lagged behind selection")
        // Parent updates during editing must survive the combined metric commit.
        editor.set.remoteSetID = "new-remote-id"
        editor.set.comment = "Updated note"
        editor.commits.removeAll()
        editor.interactionChanged(false)
        precondition(editor.commits.count == 1)
        precondition(editor.set.weight == "175" && editor.set.reps == "15")
        precondition(editor.set.id == original.id && editor.set.remoteSetID == "new-remote-id")
        precondition(editor.set.comment == "Updated note")
        editor.editWeight(180)
        editor.editWeight(185)
        try await Task.sleep(for: .milliseconds(450))
        precondition(editor.commits.count == 2 && editor.set.weight == "185")
        // Starting another gesture cancels a pending preset/keyboard debounce.
        editor.editReps(20)
        editor.interactionChanged(true)
        try await Task.sleep(for: .milliseconds(450))
        precondition(editor.commits.count == 2)
        editor.interactionChanged(false)
        precondition(editor.commits.count == 3 && editor.set.reps == "20")
        editor.editWeight(190.5)
        editor.isVisible = false
        editor.flushAndSave()
        try await Task.sleep(for: .milliseconds(450))
        precondition(editor.commits.count == 4 && editor.set.weight == "190.5")
        precondition(editor.persisted == editor.set, "Lifecycle flush persisted an older parent snapshot")
        // Late text-field callbacks after disappearance must also commit.
        editor.editReps(22)
        precondition(editor.commits.count == 5 && editor.set.reps == "22")
        precondition(editor.persisted == editor.set)
        // A change reverted before settlement should produce no parent edit.
        editor.isVisible = true
        editor.editWeight(200)
        editor.editWeight(190.5)
        editor.flush()
        precondition(editor.commits.count == 5)
        editor.editWeight(210)
        let replacement = WorkoutSet(reps: "8", weight: "225")
        editor.set = replacement
        editor.commits.removeAll()
        editor.flush()
        precondition(editor.set == replacement && editor.commits.isEmpty,
                     "A retired suggestion overwrote its replacement")
        print("PASS: ruler drafts settle once, debounce, preserve metadata and flush on exit")
    }
}
'''.replace("METHODS", methods)

if not shutil.which("swiftc"):
    raise SystemExit("BLOCKED: WorkoutRulerDraftRegression requires swiftc")
with tempfile.TemporaryDirectory(prefix="sgym-ruler-draft-") as directory:
    swift = Path(directory) / "Regression.swift"
    binary = Path(directory) / "Regression"
    swift.write_text(fixture)
    subprocess.run(["swiftc", "-parse-as-library", str(swift), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
