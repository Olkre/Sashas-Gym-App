import Foundation
import Combine

/// The account-free log has its own file and never uses the signed-in workout journal.
@MainActor
final class LocalWorkoutLog: ObservableObject {
    struct LoggedSet: Codable, Identifiable, Equatable {
        let id: UUID
        let exercise: String
        let reps: Int
        let weightLb: Double
    }

    struct Workout: Codable, Identifiable, Equatable {
        let id: UUID
        let startedAt: Date
        var endedAt: Date?
        var sets: [LoggedSet] = []
    }

    struct State: Codable, Equatable {
        var unit: WeightUnit = .pounds
        var active: Workout?
        var history: [Workout] = []
    }

    enum InputError: Error {
        case invalidSet
        case missingWorkout
    }

    static let shared = LocalWorkoutLog()

    @Published private(set) var state: State?
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("workouts-v1.json") }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "FastGym/LocalWorkouts", directoryHint: .isDirectory)) {
        self.directory = directory
        try? reload()
    }

    func reload() throws {
        do {
            state = try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            state = State()
        }
    }

    func start() throws {
        try update { state in
            guard state.active == nil else { return }
            state.active = Workout(id: UUID(), startedAt: Date())
        }
    }

    func setUnit(_ unit: WeightUnit) throws {
        try update { $0.unit = unit }
    }

    func logSet(exercise: String, reps: Int, weight: Double) throws {
        let name = exercise.trimmingCharacters(in: .whitespacesAndNewlines)
        try update { state in
            guard state.active != nil else { throw InputError.missingWorkout }
            let pounds = state.unit.pounds(fromDisplayed: weight)
            guard !name.isEmpty, name.count <= 100, reps > 0, pounds.isFinite, pounds >= 0 else {
                throw InputError.invalidSet
            }
            state.active?.sets.append(LoggedSet(id: UUID(), exercise: name, reps: reps, weightLb: pounds))
        }
    }

    func removeSet(_ id: UUID) throws {
        try update { $0.active?.sets.removeAll { $0.id == id } }
    }

    func finish() throws {
        try update { state in
            guard var workout = state.active, !workout.sets.isEmpty else { return }
            workout.endedAt = Date()
            state.history.insert(workout, at: 0)
            state.active = nil
        }
    }

    func cancelEmptyWorkout() throws {
        try update { state in
            if state.active?.sets.isEmpty == true { state.active = nil }
        }
    }

    func completedExportSessions() -> [WorkoutDataExport.Session] {
        (state?.history ?? []).map { workout in
            var exercises: [WorkoutDataExport.Exercise] = []
            var exerciseIndexes: [String: Int] = [:]
            for set in workout.sets {
                let index = exerciseIndexes[set.exercise] ?? exercises.count
                if index == exercises.count {
                    exerciseIndexes[set.exercise] = index
                    exercises.append(.init(exerciseName: set.exercise, order: Double(index), sets: []))
                }
                let order = Double(exercises[index].sets?.count ?? 0)
                exercises[index].sets?.append(.init(
                    order: order,
                    metrics: .init(kind: "strength", reps: Double(set.reps), weightLb: set.weightLb)
                ))
            }
            return .init(
                _id: workout.id.uuidString,
                startedAt: workout.startedAt.timeIntervalSince1970 * 1_000,
                endedAt: workout.endedAt.map { $0.timeIntervalSince1970 * 1_000 },
                totalSets: Double(workout.sets.count),
                exercises: exercises
            )
        }
    }

    private func update(_ change: (inout State) throws -> Void) throws {
        guard let state else { throw CocoaError(.fileReadCorruptFile) }
        var updated = state
        try change(&updated)
        guard updated != state else { return }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var localDirectory = directory
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try localDirectory.setResourceValues(resources)
        try JSONEncoder().encode(updated).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        self.state = updated
    }
}
