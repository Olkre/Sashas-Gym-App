"""Execute production delete/commit paths during rapid edits and lifecycle persistence."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
actions = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerActions.swift').read_text()
delete = actions[actions.index('    func delete('):actions.index('    var movingRowTransition:')]
source = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift').read_text()
commit = source[source.index('    var isRapidRowMutation:'):source.index('    func scheduleBreakTimer(')]
picker = (root / 'ios-legacy/SGym/Components/FitnessRuler/SetRulerPicker.swift').read_text()
expansion = picker[picker.index('    static func expansionAnimation('):picker.index('    /// A new set slides out')]
models = (root / 'ios-legacy/SGym/Other/Workout/WorkoutModels.swift').read_text()
set_source = models[models.index('struct WorkoutSet:'):models.index('    var liftScore:')] + '}\n'
fixture = 'import Foundation\n' + set_source + '''
struct Animation: Equatable {
    var response: Double
    var damping: Double
    static func spring(response: Double, dampingFraction: Double) -> Animation { Animation(response: response, damping: dampingFraction) }
    static func spring(duration: Double, bounce: Double) -> Animation { Animation(response: duration, damping: 1 - bounce) }
    static func easeOut(duration: Double) -> Animation { Animation(response: duration, damping: 1) }
}
enum SetRulerPicker {
EXPANSION
}
struct Focus { var rowID: UUID }
enum WorkoutHaptics { static func warning() {} }
struct Storage { var sets: [WorkoutSet] }
typealias WorkoutRowsStorage = Storage
final class Editor {
    var storage: Storage
    var usesRulerSets = true
    var reduceMotion = false
    var lastRowMutationAt = Date.distantPast
    var focusedWorkoutField: Focus?
    var acceptedRowIDs: Set<UUID> = []
    var pendingPRRowIDs: Set<UUID> = []
    var rulerRecordStates: [UUID: Int] = [:]
    var rulerRecordToasts: [UUID: Int] = [:]
    var movingRowIDs: Set<UUID> = []
    var dissolveBurst: Int?
    var duplicateBurst: Int?
    var saves: [[WorkoutSet]] = []
    var animations: [Animation?] = []
    var delays: [Duration] = []
    var ghostRequests = 0
    init(_ sets: [WorkoutSet]) { storage = Storage(sets: sets) }
    func applyingPositionalSuggestion(to storage: Storage) -> Storage { storage }
    func commitStorage(_ value: Storage, animation: Animation?, saveDelay: Duration) {
        storage = value; saves.append(value.sets); animations.append(animation); delays.append(saveDelay)
    }
    func scheduleBreakTimer(after delay: Duration) {}
    func clearEffects(after: UInt64, update: () -> Void) { update() }
    func requestDeleteGhostExercise() { ghostRequests += 1 }
DELETE
COMMIT
}
@main struct Regression {
    static func main() {
        let sets = (1...8).map { WorkoutSet(reps: "\\($0)", weight: "40", remoteSetID: "remote-\\($0)", comment: "Keep \\($0)") }
        let ghost = WorkoutSet(isGhostDraft: true)
        let editor = Editor(sets + [ghost])
        editor.pendingPRRowIDs.insert(sets[0].id)
        editor.rulerRecordStates[sets[0].id] = 1
        editor.rulerRecordToasts[sets[0].id] = 1
        editor.delete(sets[0].id)
        precondition(editor.animations.last! != nil)
        precondition(editor.pendingPRRowIDs.isEmpty && editor.rulerRecordStates.isEmpty && editor.rulerRecordToasts.isEmpty)
        let initialResponse = editor.animations.last!!.response
        for set in sets.dropFirst() {
            editor.delete(set.id)
            precondition(editor.animations.last! != nil && editor.animations.last!!.response <= initialResponse, "Rapid removal snapped or slowed layout")
            precondition(!editor.storage.sets.contains { $0.id == set.id }, "Removal waited for an animation")
            precondition(editor.storage.sets.last == ghost, "Removal replaced the draft identity")
        }
        precondition(editor.saves.count == 8 && editor.delays.last == .milliseconds(450))
        precondition(editor.storage.sets == [ghost])
        editor.delete(sets[0].id)
        precondition(editor.saves.count == 8, "Stale callback mutated a new row")
        editor.delete(ghost.id)
        precondition(editor.ghostRequests == 1)
        let reduced = Editor(sets + [ghost]); reduced.reduceMotion = true
        reduced.delete(sets[0].id)
        precondition(reduced.animations.last! == nil)
        precondition(reduced.storage.sets == Array(sets.dropFirst()) + [ghost], "Removal lost surviving values/metadata")
        print("PASS: immediate rapid removal, spring retargeting, stable survivors, draft, stale callback and Reduce Motion policy")
    }
}
'''.replace('DELETE', delete).replace('COMMIT', commit).replace('EXPANSION', expansion)
with tempfile.TemporaryDirectory(prefix='sgym-removal-') as directory:
    file = Path(directory) / 'Fixture.swift'; binary = Path(directory) / 'Fixture'
    file.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(file), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
