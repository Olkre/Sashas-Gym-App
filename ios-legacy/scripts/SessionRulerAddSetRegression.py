"""Run the production Add set action, suggestion policy, saver and timer scheduling.

SwiftUI transactions are represented by a small shim; this checks state and
persistence ordering, not device rendering performance.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift').read_text()
models = (root / 'ios-legacy/SGym/Other/Workout/WorkoutModels.swift').read_text()
rows = (root / 'ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsModels.swift').read_text()
weight = (root / 'ios-legacy/SGym/Components/WeightRuler/WeightRulerPicker.swift').read_text()
workout_set = models[models.index('struct WorkoutSet:'):models.index('    var liftScore:')] + '}\n'
history = rows[rows.index('struct HistoricalSet:'):rows.index('extension Array where Element == ExerciseProgressSession')]
unique_start = rows.index('    func uniqueSuggestedSet(')
unique_end = rows.index('\n    }', unique_start) + len('\n    }')
storage = (rows[rows.index('struct WorkoutRowsStorage:'):rows.index('    static var preview:')]
           + rows[unique_start:unique_end] + '\n}\n')
saver = source[source.index('@MainActor\nprivate final class WorkoutRowsSaver'):source.index('struct WorkoutRowsContainer: View')]
add = source[source.index('    private func addRulerSet()'):source.index('    private func finishRulerKeyboardEditing()')].replace('private func', 'func')
commit = source[source.index('    func commitStorage('):source.index('    func rowMutationAnimation(')]
timer = source[source.index('    func scheduleBreakTimer('):source.index('    /// Fire-and-forget')]
position = source[source.index('    private func suggestionSetIndex('):source.index('    /// Suggestions are offered')]
suggestion = source[source.index('    func applyingPositionalSuggestion('):source.index('    func refreshPositionalSuggestion(')]
formatting = weight[weight.index('    static func numberString'):weight.index('    static func weightString')]
policy = (root / 'ios-legacy/SGym/Other/Workout/PersonalRecordPolicy.swift').read_text()
fixture = 'import Foundation\n' + workout_set + history + storage + policy + saver + '\nenum WeightRulerPicker {\n' + formatting + '}\n' + '''
struct Animation {}
struct Transaction { var disablesAnimations = false }
func withTransaction(_ transaction: Transaction, _ body: () -> Void) {
    precondition(transaction.disablesAnimations, "Insertion inherited a layout animation")
    body()
}
func withAnimation(_ animation: Animation, _ body: () -> Void) { body() }
enum WorkoutHaptics { static func lightImpact() {} }
@MainActor final class Editor {
    var storage: WorkoutRowsStorage
    private let saver: WorkoutRowsSaver
    var expandedRulerSetID: UUID?
    var isSessionActive = true
    var activeSuggestionSetIndex: Int?
    var dismissedSuggestionSetIndex: Int?
    var lastRowMutationAt = Date.distantPast
    var breakTimerTask: Task<Void, Never>?
    var saves: [WorkoutRowsStorage] = []
    var timerStarts = 0
    var finishKeyboard: (() -> Void)?
    init(_ storage: WorkoutRowsStorage) {
        self.storage = storage
        saver = WorkoutRowsSaver(initialStorage: storage)
    }
    func finishRulerKeyboardEditing() { finishKeyboard?() }
    func save(_ value: WorkoutRowsStorage) { saves.append(value) }
    func startBreakTimer() { timerStarts += 1 }
    var animations: [Bool] = []
    func rowMutationAnimation(animated: Bool, rapid: Bool) -> Animation? {
        animations.append(animated && !rapid)
        return animated && !rapid ? Animation() : nil
    }
    func flush() { saver.flush(storage, save: save) }
ADD
COMMIT
TIMER
POSITION
SUGGESTION
}
@main struct Regression {
    @MainActor static func main() async throws {
        let history = [HistoricalSet(weight: 125, reps: 8)]
        let draft = WorkoutSet(isGhostDraft: true)
        let planned = WorkoutSet(reps: "15", weight: "50", comment: "Plan")
        let initial = WorkoutRowsStorage(sets: [draft], suggestedSet: WorkoutSet(),
            isSuggestionVisible: false, areSuggestionsEnabled: false,
            historicalSets: history, plannedSuggestions: [planned])
        let editor = Editor(initial)
        editor.addRulerSet()
        precondition(editor.storage.sets[0].id == draft.id)
        precondition(!editor.storage.sets[0].isGhostDraft)
        precondition(editor.storage.sets[0].weight == "125" && editor.storage.sets[0].reps == "8")
        precondition(editor.expandedRulerSetID == draft.id, "New set did not expand immediately")
        precondition(editor.saves.isEmpty && editor.timerStarts == 0, "Side effects ran on the input path")
        precondition(editor.animations.contains(true), "The first Add set did not get its arrival spring")
        editor.animations = []
        // Execute several taps before a view render, with no captured ghost row.
        for _ in 0..<8 { editor.addRulerSet() }
        precondition(!editor.animations.contains(true), "Rapid Add set taps animated the whole editor")
        let working = editor.storage.sets.filter { !$0.isGhostDraft }
        precondition(working.count == 9 && Set(working.map(\\.id)).count == 9)
        precondition(editor.storage.sets.filter(\\.isGhostDraft).count == 1)
        precondition(editor.storage.sets.last!.isGhostDraft)
        precondition(editor.expandedRulerSetID == working.last!.id)
        precondition(working.allSatisfy { $0.weight == "125" && $0.reps == "8" })
        precondition(editor.storage.plannedSuggestions == [planned])
        precondition(!editor.storage.areSuggestionsEnabled && !editor.storage.isSuggestionVisible)
        try await Task.sleep(for: .milliseconds(220))
        precondition(editor.saves == [editor.storage], "Rapid additions did not coalesce to the latest snapshot")
        try await Task.sleep(for: .milliseconds(200))
        precondition(editor.timerStarts == 1, "Rapid taps restarted the timer more than once")
        let first = WorkoutSet(reps: "10", weight: "135.5", remoteSetID: "remote", comment: "Keep", isCommentVisible: true)
        var populated = initial
        populated.sets = [first, draft]
        let copy = Editor(populated)
        // Finishing keyboard editing can change storage; copy the final values.
        copy.finishKeyboard = { copy.storage.sets[0].weight = "142.5" }
        copy.addRulerSet()
        precondition(copy.storage.sets[0].remoteSetID == "remote" && copy.storage.sets[0].comment == "Keep")
        precondition(copy.storage.sets[1].weight == "142.5" && copy.storage.sets[1].reps == "10")
        precondition(copy.storage.sets[1].remoteSetID == nil, "New set reused a remote identity")
        copy.flush()
        await Task.yield()
        try await Task.sleep(for: .milliseconds(20))
        precondition(copy.saves.last == copy.storage, "Leaving immediately lost the new set")
        let readOnly = Editor(initial)
        readOnly.isSessionActive = false
        readOnly.addRulerSet()
        precondition(readOnly.storage == initial && readOnly.expandedRulerSetID == nil)
        var empty = initial
        empty.historicalSets = []
        let fresh = Editor(empty)
        fresh.addRulerSet()
        precondition(fresh.storage.sets[0].weight == "0" && fresh.storage.sets[0].reps == "1")
        print("PASS: animated first insertion, instant rapid insertion, rapid taps, stable IDs, defaults, notes, planned sets, deferred saves/timer, flush and read-only guard")
    }
}
'''.replace('ADD', add).replace('COMMIT', commit).replace('TIMER', timer).replace('POSITION', position).replace('SUGGESTION', suggestion)
with tempfile.TemporaryDirectory(prefix='sgym-add-set-') as directory:
    swift = Path(directory) / 'Regression.swift'
    binary = Path(directory) / 'Regression'
    swift.write_text(fixture)
    subprocess.run(['swiftc', '-parse-as-library', str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
