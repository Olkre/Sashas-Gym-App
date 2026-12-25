"""Exercise the production UIKit adapter against native-store interface fixtures.
No credentials, remote requests, or real workouts are used.
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
folder = root / 'ios-legacy/SGym/Features/UIKitWorkout'
adapter = (folder / 'NativeWorkoutAdapter.swift').read_text().replace('import SwiftUI\n', '').replace('import UIKit\n', '')
workout = (root / 'ios-legacy/SGym/Other/Workout/WorkoutModels.swift').read_text()
# Keep the real native set representation, initializers, UUIDs, notes and metric rules.
workout = workout[:workout.index('    var liftScore:')] + '}\n'
models = (folder / 'FWModels.swift').read_text()
exercise_models = (root / 'ios-legacy/SGym/Other/Workout/ExerciseModels.swift').read_text().split('struct ExerciseOverviewResponse:')[0]
exercise_models += 'extension Exercise { var usesTimedMetrics: Bool { ["holds", "cardio", "activity"].contains(exerciseType) } }\n'
removal = (folder / 'FWExerciseRemoval.swift').read_text().split('extension UIViewController')[0].replace('import UIKit\n', '')
undo = (root / 'ios-legacy/SGym/Other/Workout/SessionExerciseRemovalUndo.swift').read_text()
suggestions = (folder / 'FWSetSuggestions.swift').read_text()
stubs = r'''
import Foundation
import Combine
struct UIMenu { init(children: [Int]) {} }
enum BodyMapGender { case male, female }
enum FWExerciseFormOptions { struct Icon { var name: String; var label: String }; static let icons: [Icon] = [] }
enum FWFormat { static func load(_ v: Double) -> String { String(v) } }
struct AppCardItem { var id: UUID; var exerciseID: String?; var title: String }
extension WorkoutExercise { var exerciseCardItem: AppCardItem { .init(id: id, exerciseID: exercise.id, title: exercise.name) } }
struct WorkoutRowsStorage {
    var sets: [WorkoutSet] = []; var plannedSuggestions: [WorkoutSet] = []; var areSuggestionsEnabled = true; var isSuggestionVisible = true
    var persistedWorkoutSets: [WorkoutSet] { sets.filter { !$0.isGhostDraft } }
}
struct WeeklyTargetItem { var id: String; var name: String; var currentSets: Int; var targetSets: Int; var lastTrainedAt: Double? }
struct MuscleUsageSummaryItem { var name: String; var sets: Int; var activationWeightedSets: Double? }
struct ExerciseProgressResponse: Codable { var rep_history: [HistoryRow] = [] }
struct HistoryRow: Codable { var date: String; var sets: [HistoryValue] }
struct HistoryValue: Codable { var reps: Double; var weight: Double }
final class WorkoutSessionStore: ObservableObject {
    var rows: [UUID: WorkoutRowsStorage] = [:]
    func storage(for card: AppCardItem) -> WorkoutRowsStorage { rows[card.id] ?? .init() }
    func save(_ storage: WorkoutRowsStorage, for card: AppCardItem) { objectWillChange.send(); rows[card.id] = storage }
    func removeStorage(for card: AppCardItem) { rows[card.id] = nil }
    func cachedProgress(forExerciseID id: String) -> ExerciseProgressResponse? { nil }
    func loadProgress(forExerciseID id: String, authToken: String) async throws -> ExerciseProgressResponse? { nil }
    func updateProgress(for card: AppCardItem, progress: ExerciseProgressResponse) {}
}
final class ExerciseHomeViewModel: ObservableObject {
    @Published var exercises: [Exercise] = []
    @Published var workoutExercises: [WorkoutExercise] = []
    var weeklyTargets: [WeeklyTargetItem] = []; var muscleUsageSummary: [MuscleUsageSummaryItem]? = nil
    var sessionStartDate: Date? = Date(); var remoteSessionID: String? = "native-session"
    var breakEndDate: Date?; var breakDurationSeconds: TimeInterval = 90
    func updateBreakEndDate(_ date: Date?) { breakEndDate = date }
    func startBreak() { breakEndDate = Date().addingTimeInterval(breakDurationSeconds) }
    func updateActiveSessionStartTime(_ date: Date) { sessionStartDate = date }
    func loadExercises(authToken: String?, refreshAuthToken: (() async -> String?)?) async {}
}
enum ConvexConfiguration { static let deploymentURL = URL(string: "https://fixture.invalid")! }
struct ConvexClient {
    let deploymentURL: URL
    func query<A: Encodable, T: Decodable>(path: String, args: A, authToken: String, as: T.Type) async throws -> T { throw NativeWorkoutBridgeError(message: "Unexpected network query") }
    func mutation<A: Encodable, T: Decodable>(path: String, args: A, authToken: String, as: T.Type) async throws -> T { throw NativeWorkoutBridgeError(message: "Unexpected network mutation") }
    func action<A: Encodable, T: Decodable>(path: String, args: A, authToken: String, as: T.Type) async throws -> T { throw NativeWorkoutBridgeError(message: "Unexpected network action") }
}
'''
fixture = r'''
@main struct NativeWorkoutRegression {
    static func fixtureExercise(id: String, name: String, exerciseType: String = "barbell") -> Exercise {
        Exercise(id: id, name: name, exerciseType: exerciseType, isArchived: false, categories: [],
                 primaryMuscleCategoryName: nil, hasMuscleActivations: false, activationCount: 0, lastUsed: nil)
    }
    @MainActor static func main() async throws {
        let vm = ExerciseHomeViewModel(); let native = WorkoutSessionStore()
        vm.exercises = [fixtureExercise(id: "bench", name: "Bench"), fixtureExercise(id: "run", name: "Run", exerciseType: "cardio"), fixtureExercise(id: "hold", name: "Hold", exerciseType: "holds"), fixtureExercise(id: "activity", name: "Activity", exerciseType: "activity")]
        vm.workoutExercises = vm.exercises.map { WorkoutExercise(exercise: $0, sets: []) }
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(vm.exercises[0])) as! [String: Any]
        legacy.removeValue(forKey: "description")
        let decodedLegacy = try JSONDecoder().decode(Exercise.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(decodedLegacy.description == nil, "Old cached exercises must still decode")
        legacy["description"] = "Keep elbows steady."
        let decodedNew = try JSONDecoder().decode(Exercise.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(decodedNew.description == "Keep elbows steady.")
        let first = vm.workoutExercises[0]
        let original = WorkoutSet(reps: "8", weight: "135", remoteSetID: "remote-original", comment: "Keep my note")
        for workout in vm.workoutExercises { native.save(.init(sets: workout.id == first.id ? [original] : []), for: workout.exerciseCardItem) }
        let adapter = NativeWorkoutAdapter(viewModel: vm, sessionStore: native, refreshToken: { "fixture-token" })
        var persisted = 0
        adapter.persistStorage = { card, storage in
            persisted += 1
            if let index = vm.workoutExercises.firstIndex(where: { $0.id == card.id }) {
                vm.workoutExercises[index].sets = storage.persistedWorkoutSets
                vm.workoutExercises[index].plannedSuggestions = storage.plannedSuggestions
            }
        }
        adapter.persistRemovedExercise = { card in vm.workoutExercises.removeAll { $0.id == card.id } }
        let initial = adapter.session!
        precondition(initial.id == "native-session")
        precondition(initial.exercises[0].id == first.id.uuidString)
        precondition(initial.exercises[0].sets[0].id == original.id.uuidString)
        let existingID = try adapter.addExercise("bench")
        precondition(existingID == first.id.uuidString)
        precondition(persisted == 0, "Reopening an existing exercise must not append a set")
        try await adapter.updateSet(original.id.uuidString, sessionExerciseId: first.id.uuidString, kind: "strength", reps: 10, load: 140)
        let edited = native.storage(for: first.exerciseCardItem).sets[0]
        precondition(edited.comment == original.comment && edited.remoteSetID == "remote-original")
        precondition(edited.id == original.id && edited.reps == "10")
        try await adapter.duplicateSet(original.id.uuidString)
        let copied = native.storage(for: first.exerciseCardItem).sets[1]
        precondition(copied.id != original.id && copied.remoteSetID == nil && copied.comment == original.comment)
        try await adapter.removeSet(copied.id.uuidString)
        precondition(native.storage(for: first.exerciseCardItem).sets.count == 1)
        try await adapter.updateNotes(original.id.uuidString, sessionExerciseId: first.id.uuidString, notes: "Changed")
        precondition(native.storage(for: first.exerciseCardItem).sets[0].comment == "Changed")
        for (index, kind, value, load) in [(1, "cardio", 1.5, 0.5), (2, "holds", 75.0, 82.0), (3, "activity", 2.25, 60.0)] {
            let id = vm.workoutExercises[index].id.uuidString
            try await adapter.log(sessionExerciseId: id, kind: kind, reps: value, load: load)
            let set = adapter.session!.exercise(id)!.loggedSets[0]
            if kind == "holds" { precondition(set.metrics.durationSeconds == value && set.metrics.quality == load) }
            else { precondition(set.metrics.durationMinutes == value) }
            let nativeSet = native.storage(for: vm.workoutExercises[index].exerciseCardItem).persistedWorkoutSets[0]
            precondition(Double(nativeSet.reps) == (kind == "holds" ? value : value * 60))
        }
        var planned = native.storage(for: first.exerciseCardItem)
        planned.plannedSuggestions = [WorkoutSet(reps: "12", weight: "155")]; planned.areSuggestionsEnabled = false
        native.save(planned, for: first.exerciseCardItem)
        adapter.consumePlannedSuggestion("bench")
        precondition(adapter.plannedSuggestions["bench"]?.isEmpty == true, "Resolved plan must not enable contextual suggestions")
        adapter.startBreak(duration: 120)
        precondition(vm.breakDurationSeconds == 120 && adapter.breakEnd == vm.breakEndDate)
        let changedStart = Date(timeIntervalSince1970: 1000)
        try await adapter.updateStartTime(changedStart)
        precondition(vm.sessionStartDate == changedStart)
        do {
            let _: FWCreatedExercise = try await adapter.featureMutation("sessions:addSet", args: [:])
            preconditionFailure("Workout writes must never bypass native persistence")
        } catch { precondition(error.localizedDescription.contains("native workout persistence")) }
        let undo = SessionExerciseRemovalUndo(duration: .seconds(5))
        let removal = FWExerciseRemoval(native: undo) { try adapter.removeExerciseSynchronously($0) }
        let projected = adapter.session!.exercise(first.id.uuidString)!
        removal.schedule(projected)
        precondition(vm.workoutExercises.contains { $0.id == first.id })
        precondition(removal.undo()?.id == first.id.uuidString)
        precondition(vm.workoutExercises.contains { $0.id == first.id })
        removal.schedule(projected)
        undo.commit() // Native completion commits the very same pending removal.
        precondition(!vm.workoutExercises.contains { $0.id == first.id })
        precondition(removal.pending == nil)
        precondition(persisted >= 7)
        print("PASS: UIKit adapter uses native persistence, stable IDs/notes, timed units, planned suggestions, timer and removal")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='sgym-uikit-adapter-') as directory:
    path = Path(directory)
    sources = {'Adapter.swift': adapter, 'Models.swift': models, 'Suggestions.swift': suggestions, 'Workout.swift': workout, 'Exercise.swift': exercise_models, 'Undo.swift': undo, 'Removal.swift': removal, 'Fixture.swift': stubs + fixture}
    for name, content in sources.items(): (path / name).write_text(content)
    binary = path / 'check'
    sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
    subprocess.run(['swiftc', '-sdk', sdk, '-parse-as-library', *[str(path / name) for name in sources], '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
