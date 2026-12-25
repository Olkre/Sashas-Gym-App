import Combine
import Foundation
import SwiftUI
import UIKit

struct NativeWorkoutBridgeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// A view adapter, not a session owner. All workout data is projected from the
/// existing native stores; every edit follows the container's persistence path.
@MainActor
final class NativeWorkoutAdapter {
    enum Phase: Equatable { case starting, ready, failed(String) }
    let viewModel: ExerciseHomeViewModel
    let sessionStore: WorkoutSessionStore
    let refreshToken: () async -> String?
    var bodyMapGender: BodyMapGender = .male
    var settingsMenu = UIMenu(children: [])
    var finishWorkout: () async -> Void = {}
    var dismissWorkout: () -> Void = {}
    var persistStorage: (AppCardItem, WorkoutRowsStorage) -> Void = { _, _ in }
    var persistAddedExercise: (AppCardItem) -> AppCardItem? = { _ in nil }
    var persistRemovedExercise: (AppCardItem) -> Void = { _ in }
    var featureNotice: String?
    var onWriteError: ((Error) -> Void)?
    private var observers: [UUID: () -> Void] = [:]
    private var subscriptions: [AnyCancellable] = []
    private var notificationQueued = false
    private var overviewCache: [String: FWExerciseOverview] = [:]
    private var personalRecords: [String] = []
    // Disposable view projections, invalidated by native changes. Never written
    // back as a session, persisted, restored, or used to reconcile server state.
    private var projectionDirty = true
    private var projection: FWWorkoutSession?
    private var projectedCatalog: [FWCatalogExercise]?
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    init(viewModel: ExerciseHomeViewModel, sessionStore: WorkoutSessionStore, refreshToken: @escaping () async -> String?) {
        self.viewModel = viewModel; self.sessionStore = sessionStore; self.refreshToken = refreshToken
        for publisher in [viewModel.objectWillChange, sessionStore.objectWillChange] {
            subscriptions.append(publisher.sink { [weak self] _ in self?.scheduleNotification() })
        }
    }
    private func scheduleNotification() {
        guard !notificationQueued else { return }
        notificationQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.notificationQueued = false
            self.notify()
            NotificationCenter.default.post(name: Self.breakDidChange, object: self)
        }
    }
    func notify() {
        projectionDirty = true
        projectedCatalog = nil
        for callback in Array(observers.values) { callback() }
    }
    func observe(_ callback: @escaping () -> Void) -> UUID { let id = UUID(); observers[id] = callback; return id }
    func stopObserving(_ id: UUID) { observers[id] = nil }
    func bootstrap() { notify() }
    func retry() { notify() }
    var phase: Phase { .ready }
    var catalogReady: Bool { true }
    var catalogVersion: Int { catalog.hashValue }
    var catalog: [FWCatalogExercise] {
        if let projectedCatalog { return projectedCatalog }
        let value = viewModel.exercises.map(Self.catalogExercise)
        projectedCatalog = value
        return value
    }
    static func catalogExercise(_ exercise: Exercise) -> FWCatalogExercise {
        FWCatalogExercise(id: exercise.id, name: exercise.name, exerciseType: exercise.exerciseType,
            categories: exercise.categories,
            activations: (exercise.muscleActivations ?? []).map { .init(muscleName: $0.muscleName, percent: $0.activationPercent) },
            isArchived: exercise.isArchived, description: exercise.description, icon: exercise.icon)
    }
    var recent: [String: Int] { Dictionary(viewModel.exercises.map { ($0.id, $0.recentSessionCount ?? 0) }, uniquingKeysWith: { a, _ in a }) }
    var lastUsed: [String: Double] { Dictionary(viewModel.exercises.compactMap { exercise in exercise.lastUsedDate.map { (exercise.id, $0.timeIntervalSince1970 * 1000) } }, uniquingKeysWith: { a, _ in a }) }
    var weeklyTargets: [FWWeeklyTarget] { viewModel.weeklyTargets.map { .init(id: $0.id, name: $0.name, currentSets: $0.currentSets, targetSets: $0.targetSets, lastTrainedAt: $0.lastTrainedAt) } }
    var weekMuscleUsage: [FWMuscleUsage] { (viewModel.muscleUsageSummary ?? []).map { .init(name: $0.name, sets: Double($0.sets), activationWeightedSets: $0.activationWeightedSets) } }
    var othersDoing: [FWOthersExercise] { [] }
    var personalRecordNames: [String] { personalRecords }
    func notePersonalRecord(_ name: String) { if !personalRecords.contains(name) { personalRecords.append(name) } }

    var session: FWWorkoutSession? {
        if !projectionDirty { return projection }
        projectionDirty = false
        guard let start = viewModel.sessionStartDate else { projection = nil; return nil }
        let exercises: [[String: Any]] = viewModel.workoutExercises.enumerated().map { index, workout in
            let storage = sessionStore.storage(for: workout.exerciseCardItem)
            let sets: [[String: Any]] = storage.persistedWorkoutSets.enumerated().map { order, set in
                ["_id": set.id.uuidString, "order": order, "metrics": Self.metrics(set, kind: workout.exercise.exerciseType), "notes": set.comment]
            }
            return ["_id": workout.id.uuidString, "exerciseId": workout.exercise.id,
                    "exerciseName": workout.exercise.name, "exerciseType": workout.exercise.exerciseType, "order": index, "sets": sets]
        }
        projection = try? Self.decode(["_id": viewModel.remoteSessionID ?? "native-draft", "startedAt": start.timeIntervalSince1970 * 1000,
                                "exercises": exercises, "status": "active"], as: FWWorkoutSession.self)
        return projection
    }
    static func metrics(_ set: WorkoutSet, kind: String) -> [String: Any] {
        let seconds = Double(set.reps) ?? 0
        let load = Double(set.weight) ?? 0
        switch kind {
        case "holds": return ["kind": kind, "durationSeconds": seconds, "quality": load]
        case "cardio": return ["kind": kind, "durationMinutes": seconds / 60, "distanceMiles": load]
        case "activity": return ["kind": kind, "durationMinutes": seconds / 60, "effort": load]
        default: return ["kind": "strength", "reps": seconds, "weightLb": load]
        }
    }
    private static func decode<T: Decodable>(_ object: Any, as type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }
    private func workout(_ id: String) throws -> WorkoutExercise {
        guard let row = viewModel.workoutExercises.first(where: { $0.id.uuidString == id }) else { throw NativeWorkoutBridgeError(message: "This exercise is no longer in the workout.") }
        return row
    }
    private func edit(_ workout: WorkoutExercise, _ changes: (inout WorkoutRowsStorage) -> Void) {
        let card = workout.exerciseCardItem
        var storage = sessionStore.storage(for: card)
        changes(&storage)
        sessionStore.save(storage, for: card)
        persistStorage(card, storage)
        notify()
    }
    private func findSet(_ id: String) throws -> WorkoutExercise {
        guard let workout = viewModel.workoutExercises.first(where: { sessionStore.storage(for: $0.exerciseCardItem).sets.contains { $0.id.uuidString == id } }) else { throw NativeWorkoutBridgeError(message: "This set is no longer in the workout.") }
        return workout
    }
    func addExercise(_ id: String) throws -> String {
        if let existing = viewModel.workoutExercises.first(where: { $0.exercise.id == id }) { return existing.id.uuidString }
        guard let exercise = viewModel.exercises.first(where: { $0.id == id }),
              let card = persistAddedExercise(WorkoutExercise(exercise: exercise, sets: []).exerciseCardItem) else { throw NativeWorkoutBridgeError(message: "Could not add this exercise.") }
        notify()
        return card.id.uuidString
    }
    func log(sessionExerciseId: String, kind: String, reps: Double, load: Double) async throws {
        let workout = try workout(sessionExerciseId)
        let seconds = ["cardio", "activity"].contains(kind) ? reps * 60 : reps
        edit(workout) { storage in
            storage.sets.removeAll { $0.isGhostDraft }
            storage.sets.append(WorkoutSet(reps: Self.number(seconds), weight: Self.number(load)))
            if workout.exercise.exerciseType != "activity" { storage.sets.append(WorkoutSet(isGhostDraft: true)) }
        }
    }
    static func number(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(value) }
    func updateSet(_ id: String, sessionExerciseId: String, kind: String, reps: Double, load: Double) throws {
        let workout = try workout(sessionExerciseId)
        edit(workout) { storage in
            guard let index = storage.sets.firstIndex(where: { $0.id.uuidString == id }) else { return }
            storage.sets[index].reps = Self.number(["cardio", "activity"].contains(kind) ? reps * 60 : reps)
            storage.sets[index].weight = Self.number(load)
        }
    }
    func updateNotes(_ id: String, sessionExerciseId: String, notes: String) async throws {
        let workout = try workout(sessionExerciseId)
        edit(workout) { storage in
            guard let index = storage.sets.firstIndex(where: { $0.id.uuidString == id }) else { return }
            storage.sets[index].comment = notes
            storage.sets[index].isCommentVisible = !notes.isEmpty
        }
    }
    func duplicateSet(_ id: String) async throws {
        let workout = try findSet(id)
        edit(workout) { storage in
            guard let index = storage.sets.firstIndex(where: { $0.id.uuidString == id }) else { return }
            var copy = storage.sets[index]; copy.id = UUID(); copy.remoteSetID = nil
            storage.sets.insert(copy, at: index + 1)
        }
    }
    func removeSet(_ id: String) async throws {
        let workout = try findSet(id)
        edit(workout) { $0.sets.removeAll { $0.id.uuidString == id } }
    }
    func removeExercise(_ id: String) async throws { try removeExerciseSynchronously(id) }
    func removeExerciseSynchronously(_ id: String) throws {
        let workout = try workout(id)
        persistRemovedExercise(workout.exerciseCardItem)
        sessionStore.removeStorage(for: workout.exerciseCardItem)
        notify()
    }
    var plannedSuggestions: [String: [FWSuggestedSet]] {
        Dictionary(viewModel.workoutExercises.compactMap { workout in
            let storage = sessionStore.storage(for: workout.exerciseCardItem)
            guard !storage.areSuggestionsEnabled || !storage.plannedSuggestions.isEmpty else { return nil }
            return (workout.exercise.id, storage.plannedSuggestions.map { set in
                let kind = workout.exercise.usesTimedMetrics ? workout.exercise.exerciseType : "strength"
                let value = (Double(set.reps) ?? 0) / (["cardio", "activity"].contains(kind) ? 60 : 1)
                return FWSuggestedSet(role: .working, kind: kind, reps: Int(value), weight: Double(set.weight) ?? 0, duration: workout.exercise.usesTimedMetrics ? value : nil)
            })
        }, uniquingKeysWith: { a, _ in a })
    }
    func consumePlannedSuggestion(_ id: String) {
        guard let workout = viewModel.workoutExercises.first(where: { $0.exercise.id == id }) else { return }
        edit(workout) { if !$0.plannedSuggestions.isEmpty { $0.plannedSuggestions.removeFirst() } }
    }
    func setContextualSuggestionsEnabled(_ enabled: Bool, exerciseID: String) {
        guard let workout = viewModel.workoutExercises.first(where: { $0.exercise.id == exerciseID }) else { return }
        edit(workout) {
            $0.areSuggestionsEnabled = enabled
            $0.isSuggestionVisible = enabled
        }
    }
    static let breakDidChange = Notification.Name("SGym.UIKitWorkout.breakDidChange")
    static let breakDurationChoices: [TimeInterval] = [60, 90, 120, 150, 180, 240, 300]
    // Controls read the duration from their adapter rather than another UserDefaults timer.
    static var breakDuration: TimeInterval { 180 }
    static func breakDurationText(_ value: TimeInterval) -> String { "\(number(value / 60)) min" }
    var breakEnd: Date? { viewModel.breakEndDate }
    func setBreakEnd(_ date: Date?) { viewModel.updateBreakEndDate(date); NotificationCenter.default.post(name: Self.breakDidChange, object: self) }
    func startBreak() { viewModel.startBreak() }
    func startBreak(duration: TimeInterval) { viewModel.breakDurationSeconds = duration; viewModel.startBreak() }
    func toggleBreak() { setBreakEnd(breakEnd == nil ? Date().addingTimeInterval(viewModel.breakDurationSeconds) : nil) }
    func updateStartTime(_ date: Date) async throws { viewModel.updateActiveSessionStartTime(date); notify() }
    func refreshSession() async { notify() }
    func reloadCatalog() async { await viewModel.loadExercises(authToken: await refreshToken(), refreshAuthToken: refreshToken); notify() }

    private struct Arguments: Encodable {
        let data: Data
        func encode(to encoder: Encoder) throws {
            let value = try JSONDecoder().decode(JSON.self, from: data)
            try value.encode(to: encoder)
        }
    }
    private indirect enum JSON: Codable {
        case object([String: JSON]), array([JSON]), string(String), number(Double), bool(Bool), null
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let v = try? c.decode(Bool.self) { self = .bool(v) }
            else if let v = try? c.decode(Double.self) { self = .number(v) }
            else if let v = try? c.decode(String.self) { self = .string(v) }
            else if let v = try? c.decode([JSON].self) { self = .array(v) }
            else { self = .object(try c.decode([String: JSON].self)) }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .object(let v): try c.encode(v)
            case .array(let v): try c.encode(v)
            case .string(let v): try c.encode(v)
            case .number(let v): try c.encode(v)
            case .bool(let v): try c.encode(v)
            case .null: try c.encodeNil()
            }
        }
    }
    private func token() async throws -> String {
        guard let token = await refreshToken() else { throw NativeWorkoutBridgeError(message: "Please sign in again.") }
        return token
    }
    func featureQuery<T: Decodable>(_ path: String, args: [String: Any] = [:]) async throws -> T {
        try await client.query(path: path, args: Arguments(data: JSONSerialization.data(withJSONObject: args)), authToken: token(), as: T.self)
    }
    func featureMutation<T: Decodable>(_ path: String, args: [String: Any]) async throws -> T {
        // Workout mutations must always use the native persistence queue.
        guard ["exercises:createExercise", "exercises:updateExercise", "exerciseIcons:start", "exerciseIcons:startDraft"].contains(path) else { throw NativeWorkoutBridgeError(message: "Use the native workout persistence path.") }
        return try await client.mutation(path: path, args: Arguments(data: JSONSerialization.data(withJSONObject: args)), authToken: token(), as: T.self)
    }
    private func action<T: Decodable>(_ path: String, args: [String: Any]) async throws -> T {
        try await client.action(path: path, args: Arguments(data: JSONSerialization.data(withJSONObject: args)), authToken: token(), as: T.self)
    }
    func loadMuscleCategories() async throws -> [FWMuscleCategory] { try await featureQuery("exercises:listMuscleGroupsForPicker") }
    func estimateMuscles(name: String, muscles: [FWMuscleCategory.Muscle]) async throws -> [String: Int] {
        let result: FWMuscleEstimate = try await action("exerciseEstimation:estimateMuscleActivations", args: ["name": name, "muscles": muscles.map { ["id": $0.id, "name": $0.name] }])
        if let diagnostic = result.diagnostic { throw NativeWorkoutBridgeError(message: diagnostic) }
        return Dictionary(result.activations.map { ($0.muscleGroupId, Int($0.activationPercent)) }, uniquingKeysWith: { a, _ in a })
    }
    struct DraftSuggestions: Decodable {
        struct Activation: Decodable { let muscleGroupId: String; let activationPercent: Int }
        let exerciseType: String; let icon: String?; let activations: [Activation]
    }
    func suggestExerciseDraft(name: String, muscles: [FWMuscleCategory.Muscle]) async throws -> DraftSuggestions {
        try await action("exerciseDraftSuggestions:suggest", args: ["name": name, "muscles": muscles.map { ["id": $0.id, "name": $0.name] }, "icons": FWExerciseFormOptions.icons.map { ["name": $0.name, "label": $0.label] }])
    }
    func generateDescription(name: String, type: String) async throws -> String {
        struct Response: Decodable { let description: String }
        let result: Response = try await action("exerciseDescriptions:generate", args: ["name": name, "exerciseType": type])
        return result.description
    }
    func createExercise(name: String, type: String, activations: [String: Int], description: String = "", icon: String? = nil) async throws -> String {
        var args: [String: Any] = ["name": name, "exerciseType": type, "description": description, "muscleActivations": activations.map { ["muscleGroupId": $0.key, "activationPercent": $0.value] as [String: Any] }]
        if let icon { args["icon"] = icon }
        let result: FWCreatedExercise = try await featureMutation("exercises:createExercise", args: args)
        await reloadCatalog()
        return result.id
    }
    func updateExercise(_ id: String, name: String, type: String, activations: [String: Int], description: String, icon: String? = nil, preserveIcon: Bool = true) async throws {
        var args: [String: Any] = ["exerciseId": id, "name": name, "exerciseType": type, "description": description, "preserveIcon": preserveIcon && icon == nil, "muscleActivations": activations.map { ["muscleGroupId": $0.key, "activationPercent": $0.value] as [String: Any] }]
        if let icon { args["icon"] = icon }
        let _: NativeAck = try await featureMutation("exercises:updateExercise", args: args)
        overviewCache[id] = nil
        await reloadCatalog()
    }
    private struct NativeAck: Decodable {}
    func cachedOverview(_ id: String) -> FWExerciseOverview? { overviewCache[id] }
    func loadOverview(_ id: String) async throws -> FWExerciseOverview {
        if let cached = overviewCache[id] { return cached }
        let value: FWExerciseOverview = try await featureQuery("sessions:getExerciseOverview", args: ["exerciseId": id])
        overviewCache[id] = value
        return value
    }
    private func history(_ progress: ExerciseProgressResponse) -> [FWHistorySession] {
        guard let data = try? JSONEncoder().encode(progress), let response = try? JSONDecoder().decode(FWProgressResponse.self, from: data) else { return [] }
        return response.rep_history.compactMap { row in
            let date = ISO8601DateFormatter().date(from: row.date) ?? Self.fractionalFormatter.date(from: row.date)
            guard let date else { return nil }
            return FWHistorySession(date: date, sets: row.sets.map(\.historySet).filter(\.isMeaningful))
        }
    }
    private static let fractionalFormatter: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
    func cachedHistory(_ id: String) -> [FWHistorySession]? {
        guard let progress = sessionStore.cachedProgress(forExerciseID: id) else { return nil }
        if let workout = viewModel.workoutExercises.first(where: { $0.exercise.id == id }) {
            sessionStore.updateProgress(for: workout.exerciseCardItem, progress: progress)
        }
        return history(progress)
    }
    func loadHistory(_ id: String) async throws -> [FWHistorySession] {
        guard let response = try await sessionStore.loadProgress(forExerciseID: id, authToken: token()) else { return [] }
        if let workout = viewModel.workoutExercises.first(where: { $0.exercise.id == id }) {
            sessionStore.updateProgress(for: workout.exerciseCardItem, progress: response)
        }
        return history(response)
    }
}
