"""Exercise the set mutations shared by the ruler and legacy session editors."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
models = (root / "ios-legacy/SGym/Other/Workout/WorkoutModels.swift").read_text()
# Use the production set fields, initializers and metric parsing.
workout_set = models[models.index("struct WorkoutSet:"):models.index("    var liftScore:")] + "}\n"
row_item = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerModels.swift").read_text()
actions = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerActions.swift").read_text()
mutations = actions[actions.index("    func materializeGhost"):actions.index("    func resetTransientState")]
acceptance = actions[actions.index("    func commitSuggestionAccept"):actions.index("    func acceptFocusedSuggestion")]
rows = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsModels.swift").read_text()
history = rows[rows.index("struct HistoricalSet:"):rows.index("extension Array where Element == ExerciseProgressSession")]
suppression = rows[rows.index("    mutating func suppressContextualSuggestionsForPlan()"):rows.index("    static var preview:")]
unique_start = rows.index("    func uniqueSuggestedSet(")
unique = rows[unique_start:rows.index("\n    }", unique_start) + len("\n    }")]
container = (root / "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift").read_text()
position = container[container.index("    private func suggestionSetIndex("):container.index("    /// Suggestions are offered")]
suggestion_policy = container[container.index("    func applyingPositionalSuggestion("):container.index("    func refreshPositionalSuggestion(")]
store = (root / "ios-legacy/SGym/Models/WorkoutSessionStore.swift").read_text()
install_plan = store[store.index("    func setPlannedSuggestions("):store.index("    func removeStorage(")]
refresh_history = store[store.index("    func updateSuggestion("):store.index("    static func suggestion(")]
fixture = """
import Foundation
""" + workout_set + row_item + history + """
struct Animation {
    static func spring(response: Double, dampingFraction: Double) -> Animation { Animation() }
}
struct WorkoutRowsStorage: Equatable {
    var sets: [WorkoutSet]
    var suggestedSet: WorkoutSet
    var isSuggestionVisible = true
    var areSuggestionsEnabled = true
    var historicalSets: [HistoricalSet] = []
    var personalRecordBenchmark: Int?
    var plannedSuggestions: [WorkoutSet] = []
""" + suppression + unique + """
}
enum WorkoutHaptics {
    static func success() {}
    static func warning() {}
}
struct FocusField { var rowID: UUID }
final class WorkoutRowsContainer {
    var storage: WorkoutRowsStorage
    var saved: WorkoutRowsStorage?
    var acceptedRowIDs: Set<WorkoutSet.ID> = []
    var movingRowIDs: Set<WorkoutSet.ID> = []
    var activeSuggestionSetIndex: Int?
    var dismissedSuggestionSetIndex: Int?
    var isSuggestionAcceptCollapsing = false
    var suggestionBurst: Int?
    var focusedWorkoutField: FocusField?
    var isRapidRowMutation = false
    var lastRowMutationAt = Date.distantPast
    init(_ storage: WorkoutRowsStorage) { self.storage = storage }
    func commitStorage(_ value: WorkoutRowsStorage, animation: Animation? = nil) {
        storage = value; saved = value
    }
    func commitRowMutation(_ value: WorkoutRowsStorage, animated: Bool) {
        commitStorage(applyingPositionalSuggestion(to: value))
    }
    func celebratePersonalRecordIfNeeded(rowID: WorkoutSet.ID, weight: String, reps: String) {}
    func finalizeRowIfNeeded(_ rowID: WorkoutSet.ID) { acceptedRowIDs.insert(rowID) }
    func clearEffects(after delay: Int, _ action: () -> Void) { action() }
""" + mutations + acceptance + position + suggestion_policy + """
}
struct AppCardItem { var exerciseID: String? = "exercise" }
struct PreviousExerciseEntry {}
struct ExerciseProgressResponse {
    var repHistory: [HistoricalSet]
    var personalRecordBenchmark: Int? = 1
}
extension Array where Element == HistoricalSet {
    var historicalSetsByRecency: [HistoricalSet] { self }
}
final class HistoryStore {
    var current: WorkoutRowsStorage
    var exerciseHistory: Int?
    var progressByExerciseID: [String: ExerciseProgressResponse] = [:]
    init(_ value: WorkoutRowsStorage) { current = value }
    func storage(for card: AppCardItem) -> WorkoutRowsStorage { current }
    func save(_ value: WorkoutRowsStorage, for card: AppCardItem) { current = value }
    static func suggestion(from entries: [PreviousExerciseEntry]) -> WorkoutSet { WorkoutSet(reps: "8", weight: "95") }
    static func suggestion(from history: [HistoricalSet]) -> WorkoutSet { WorkoutSet(reps: "8", weight: "95") }
""" + install_plan + refresh_history + """
}
@main struct Regression {
    static func main() {
        let original = WorkoutSet(reps: "12", weight: "135.5", remoteSetID: "remote-set", comment: "Keep this note", isCommentVisible: true)
        let ghost = WorkoutSet(isGhostDraft: true)
        let suggestion = WorkoutSet(reps: "8", weight: "140")
        let editor = WorkoutRowsContainer(WorkoutRowsStorage(sets: [original, ghost], suggestedSet: suggestion))
        let row = WorkoutRowsRowItem(setID: original.id, isSuggested: false, set: original, previousWeight: nil)
        var edited = original
        edited.reps = "15"
        editor.commitEditedSet(edited, for: row)
        // A second value change must read the current set, not the compact row's old snapshot.
        edited = editor.storage.sets.first { $0.id == row.setID }!
        edited.weight = "142.5"
        editor.commitEditedSet(edited, for: row)
        let saved = editor.saved!.sets[0]
        precondition(saved.reps == "15" && saved.weight == "142.5")
        precondition(saved.id == original.id && saved.remoteSetID == original.remoteSetID)
        precondition(saved.comment == original.comment && saved.isCommentVisible)
        precondition(!editor.storage.isSuggestionVisible)
        let suggestedRow = WorkoutRowsRowItem(setID: suggestion.id, isSuggested: true, set: suggestion, previousWeight: nil)
        var editedSuggestion = suggestion
        editedSuggestion.reps = "9"
        editor.commitEditedSet(editedSuggestion, for: suggestedRow)
        precondition(editor.storage.suggestedSet.reps == "9")
        precondition(editor.storage.sets[0] == saved)
        // Add set converts the existing ghost once, preserving its identity.
        var added = ghost
        added.isGhostDraft = false
        added.weight = saved.weight
        added.reps = saved.reps
        editor.materializeGhost(added, for: WorkoutRowsRowItem(setID: ghost.id, isSuggested: false, set: ghost, previousWeight: nil))
        precondition(editor.storage.sets.filter { !$0.isGhostDraft }.count == 2)
        precondition(editor.storage.sets.filter { $0.isGhostDraft }.count == 1)
        precondition(editor.storage.sets[1].id == ghost.id && editor.storage.sets[1].remoteSetID == nil)
        precondition(editor.saved == editor.storage)
        let rulerEditor = WorkoutRowsContainer(WorkoutRowsStorage(sets: [ghost], suggestedSet: suggestion))
        rulerEditor.commitRulerEditedSet(suggestion, for: suggestedRow)
        precondition(rulerEditor.storage.sets == [ghost], "Unchanged suggestion was accepted")
        var noteOnly = suggestion
        noteOnly.comment = "Suggestion note"
        rulerEditor.commitRulerEditedSet(noteOnly, for: suggestedRow)
        precondition(rulerEditor.storage.isSuggestionVisible, "A note edit accepted the metrics")
        var rulerEdit = rulerEditor.storage.suggestedSet
        rulerEdit.reps = "11"
        rulerEdit.weight = "145.5"
        rulerEditor.commitRulerEditedSet(rulerEdit, for: suggestedRow)
        precondition(!rulerEditor.storage.isSuggestionVisible)
        precondition(rulerEditor.storage.sets[0] == rulerEdit)
        precondition(rulerEditor.storage.sets[1] == ghost)
        precondition(rulerEditor.acceptedRowIDs.contains(suggestion.id))
        let acceptedRow = WorkoutRowsRowItem(setID: suggestion.id, isSuggested: false, set: rulerEdit, previousWeight: nil)
        precondition(acceptedRow.rulerID == suggestedRow.rulerID, "Acceptance recreated the ruler")
        // A late callback from the suggested row edits the accepted set once.
        rulerEdit.reps = "13"
        rulerEditor.commitRulerEditedSet(rulerEdit, for: suggestedRow)
        precondition(rulerEditor.storage.sets.count == 2 && rulerEditor.storage.sets[0].reps == "13")
        let weightEditor = WorkoutRowsContainer(WorkoutRowsStorage(sets: [ghost], suggestedSet: suggestion))
        var weightOnly = suggestion
        weightOnly.weight = "150"
        weightEditor.commitRulerEditedSet(weightOnly, for: suggestedRow)
        precondition(weightEditor.storage.sets[0] == weightOnly && !weightEditor.storage.isSuggestionVisible)
        let plannedA = WorkoutSet(reps: "8", weight: "100")
        let plannedB = WorkoutSet(reps: "6", weight: "110")
        let historical = WorkoutSet(reps: "5", weight: "90")
        let plannedEditor = WorkoutRowsContainer(WorkoutRowsStorage(
            sets: [ghost],
            suggestedSet: historical,
            plannedSuggestions: [plannedA, plannedB]
        ))
        plannedEditor.rejectPlannedSuggestion(plannedA.id)
        precondition(!plannedEditor.storage.isSuggestionVisible && !plannedEditor.storage.areSuggestionsEnabled)
        precondition(plannedEditor.storage.suggestedSet == historical)
        precondition(plannedEditor.storage.plannedSuggestions == [plannedB])
        precondition(plannedEditor.storage.sets == [ghost])
        plannedEditor.acceptPlannedSuggestion(plannedB)
        precondition(plannedEditor.storage.sets.count == 2)
        precondition(plannedEditor.storage.sets[0].id == plannedB.id)
        precondition(plannedEditor.storage.sets[0].reps == "6" && plannedEditor.storage.sets[0].weight == "110")
        precondition(plannedEditor.storage.sets[1] == ghost)
        precondition(plannedEditor.storage.plannedSuggestions.isEmpty)
        precondition(!plannedEditor.storage.isSuggestionVisible && !plannedEditor.storage.areSuggestionsEnabled)
        let history = (0..<3).map { HistoricalSet(weight: 90, reps: 5, setIndex: $0) }
        let store = HistoryStore(WorkoutRowsStorage(sets: [ghost], suggestedSet: WorkoutSet(), historicalSets: history))
        let card = AppCardItem()
        store.setPlannedSuggestions([plannedA, plannedB], for: card)
        precondition(!store.current.isSuggestionVisible && !store.current.areSuggestionsEnabled)
        for pending in [[plannedA], []] {
            store.setPlannedSuggestions(pending, for: card)
            store.updateSuggestion(for: card, previousEntries: [PreviousExerciseEntry()])
            store.updateProgress(for: card, progress: ExerciseProgressResponse(repHistory: history))
            precondition(!store.current.isSuggestionVisible && !store.current.areSuggestionsEnabled,
                         "A late store history refresh restored a contextual row")
            precondition(store.current.historicalSets == history && store.current.personalRecordBenchmark == 1,
                         "Suppressing suggestions discarded progress/record data")
        }
        // Test all-accept, all-decline and mixed decisions, including the last row.
        for decisions in [[true, true], [false, false], [true, false], [false, true]] {
            let editor = WorkoutRowsContainer(WorkoutRowsStorage(
                sets: [ghost], suggestedSet: historical, historicalSets: history,
                plannedSuggestions: [plannedA, plannedB]
            ))
            editor.storage = editor.applyingPositionalSuggestion(to: editor.storage)
            precondition(!editor.storage.isSuggestionVisible && !editor.storage.areSuggestionsEnabled)
            for (set, accept) in zip([plannedA, plannedB], decisions) {
                if accept { editor.acceptPlannedSuggestion(set) }
                else { editor.rejectPlannedSuggestion(set.id) }
                // Late history updates must not restore a contextual suggestion.
                editor.storage = editor.applyingPositionalSuggestion(to: editor.storage, historicalSets: history)
                precondition(!editor.storage.isSuggestionVisible && !editor.storage.areSuggestionsEnabled)
            }
            precondition(editor.storage.plannedSuggestions.isEmpty)
            precondition(editor.storage.sets.filter { !$0.isGhostDraft }.count == decisions.filter { $0 }.count)
            let reopened = WorkoutRowsContainer(editor.saved!)
            reopened.storage = reopened.applyingPositionalSuggestion(to: reopened.storage, historicalSets: history)
            precondition(!reopened.storage.isSuggestionVisible && !reopened.storage.areSuggestionsEnabled)
        }
        let normal = WorkoutRowsContainer(WorkoutRowsStorage(
            sets: [ghost], suggestedSet: historical, isSuggestionVisible: false, historicalSets: history
        ))
        normal.storage = normal.applyingPositionalSuggestion(to: normal.storage)
        precondition(normal.storage.isSuggestionVisible && normal.storage.areSuggestionsEnabled,
                     "An ordinary exercise lost contextual suggestions")
        normal.commitSuggestionAccept(normal.storage.suggestedSet)
        precondition(normal.storage.isSuggestionVisible && normal.storage.areSuggestionsEnabled,
                     "Accepting an ordinary suggestion stopped the next positional suggestion")
        // Contextual suggestions can still be explicitly re-enabled once the plan is resolved.
        plannedEditor.storage.areSuggestionsEnabled = true
        plannedEditor.storage = plannedEditor.applyingPositionalSuggestion(to: plannedEditor.storage, historicalSets: history)
        precondition(plannedEditor.storage.isSuggestionVisible)
        print("PASS: set editing preserves identity/metadata; planner acceptance, rejection, history refresh and reopening suppress contextual suggestions")
    }
}
"""
with tempfile.TemporaryDirectory(prefix="sgym-session-rulers-") as directory:
    swift = Path(directory) / "Regression.swift"
    binary = Path(directory) / "Regression"
    swift.write_text(fixture)
    subprocess.run(["swiftc", "-parse-as-library", str(swift), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
