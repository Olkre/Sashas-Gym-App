// Reused from ios/FastGym/Models.swift; native state/auth are supplied by NativeWorkoutAdapter.
import Foundation



struct FWCatalogExercise: Codable, Equatable, Identifiable, Hashable {
    struct Activation: Codable, Equatable, Hashable {
        var muscleName: String
        var percent: Double
    }

    var id: String
    var name: String
    var exerciseType: String
    var categories: [String]
    var activations: [Activation]
    var isArchived: Bool
    var description: String? = nil
    /// Icon chosen in Convex: "ExerciseIcons/<name>", an SF Symbol name, or "generated:<job id>".
    var icon: String? = nil

    var equipmentTitle: String {
        FWEquipment.title(for: exerciseType)
    }

    var primaryMuscle: String {
        activations.max(by: { $0.percent < $1.percent })?.muscleName ?? categories.first ?? ""
    }

    var maxActivation: Double {
        activations.map(\.percent).max() ?? 0
    }

    var subtitle: String {
        let muscle = activations.max(by: { $0.percent < $1.percent })
        let muscleText = muscle.map { "\($0.muscleName) \(Int($0.percent.rounded()))%" }
        return [equipmentTitle, muscleText].compactMap { $0 }.joined(separator: " · ")
    }
}

enum FWEquipment {
    static let order = [
        "barbell", "dumbbell", "machine", "cable", "smith",
        "calisthenics", "holds", "cardio", "activity", "general",
    ]

    static func title(for type: String) -> String {
        switch type {
        case "barbell": "Barbell"
        case "dumbbell": "Dumbbell"
        case "machine": "Machine"
        case "cable": "Cable"
        case "smith": "Smith"
        case "calisthenics": "Calisthenics"
        case "holds": "Holds"
        case "cardio": "Cardio"
        case "activity": "Activity"
        case "general": "General"
        default: type.prefix(1).uppercased() + type.dropFirst()
        }
    }

    /// The exercise types used by non-archived exercises in the Convex catalog, in the usual chip order.
    /// Types Convex adds later still appear, after the known ones. Selected types stay so they can be cleared.
    static func types(in catalog: [FWCatalogExercise], keeping selected: Set<String> = []) -> [String] {
        let present = Set(catalog.filter { !$0.isArchived }.map(\.exerciseType)).union(selected)
        let known = order.filter(present.contains)
        let extra = present.subtracting(order).sorted()
        return known + extra
    }
}

struct FWSetMetrics: Codable, Equatable {
    var kind: String
    var reps: Double
    var weightLb: Double
    var durationMinutes: Double
    var durationSeconds: Double
    var distanceMiles: Double
    var effort: Double
    var quality: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "strength"
        reps = try container.decodeIfPresent(Double.self, forKey: .reps) ?? 0
        weightLb = try container.decodeIfPresent(Double.self, forKey: .weightLb) ?? 0
        durationMinutes = try container.decodeIfPresent(Double.self, forKey: .durationMinutes) ?? 0
        durationSeconds = try container.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 0
        distanceMiles = try container.decodeIfPresent(Double.self, forKey: .distanceMiles) ?? 0
        effort = try container.decodeIfPresent(Double.self, forKey: .effort) ?? 0
        quality = try container.decodeIfPresent(Double.self, forKey: .quality) ?? 0
    }
}

struct FWSessionSet: Codable, Equatable, Identifiable {
    var id: String
    /// Fractional: `sessions:duplicateSet` slots a copy between two sets.
    var order: Double
    var metrics: FWSetMetrics
    /// SGym's per-set comment.
    var notes: String? = nil

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case order
        case metrics
        case notes
    }

    var isLogged: Bool {
        switch metrics.kind {
        case "holds":
            metrics.durationSeconds > 0
        case "cardio":
            metrics.durationMinutes > 0 || metrics.distanceMiles > 0
        case "activity":
            metrics.durationMinutes > 0
        default:
            metrics.reps > 0 || metrics.weightLb > 0
        }
    }
}

struct FWSessionExercise: Codable, Equatable, Identifiable {
    var id: String
    var exerciseId: String
    var name: String
    var exerciseType: String
    var order: Int
    var sets: [FWSessionSet]

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case exerciseId
        case name = "exerciseName"
        case exerciseType
        case order
        case sets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        exerciseId = try container.decode(String.self, forKey: .exerciseId)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Exercise"
        exerciseType = try container.decodeIfPresent(String.self, forKey: .exerciseType) ?? "general"
        order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
        sets = (try container.decodeIfPresent([FWSessionSet].self, forKey: .sets) ?? [])
            .sorted { $0.order < $1.order }
    }

    var loggedSets: [FWSessionSet] {
        sets.filter(\.isLogged)
    }
}

struct FWWorkoutSession: Codable, Equatable, Identifiable {
    var id: String
    var startedAt: Double
    var exercises: [FWSessionExercise]

    /// "active" while the workout is live; missing in older cached copies.
    var status: String?
    /// The workout photo, when one is attached.
    var imageUrl: String?
    var endedAt: Double?

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case startedAt
        case exercises
        case status
        case imageUrl
        case endedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        startedAt = try container.decode(Double.self, forKey: .startedAt)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        endedAt = try container.decodeIfPresent(Double.self, forKey: .endedAt)
        exercises = (try container.decodeIfPresent([FWSessionExercise].self, forKey: .exercises) ?? [])
            .sorted { $0.order < $1.order }
    }

    var fingerprint: String {
        let body = exercises.map { exercise in
            let sets = exercise.sets.map { "\($0.id):\($0.metrics.kind):\($0.metrics.reps):\($0.metrics.weightLb):\($0.metrics.durationMinutes):\($0.metrics.durationSeconds):\($0.notes ?? "")" }
            return "\(exercise.id)|\(sets.joined(separator: ","))"
        }.joined(separator: ";")
        return "\(startedAt)#\(imageUrl ?? "")#\(body)"
    }

    func exercise(_ sessionExerciseId: String) -> FWSessionExercise? {
        exercises.first { $0.id == sessionExerciseId }
    }

    func sessionExerciseId(for exerciseId: String) -> String? {
        exercises.first { $0.exerciseId == exerciseId }?.id
    }
}











struct FWProgressResponse: Decodable {
    struct Row: Decodable {
        var date: String
        var sets: [ProgressSet]
    }

    struct ProgressSet: Decodable {
        var reps: Double
        var weight: Double
        var metrics: FWSetMetrics?
    }

    var rep_history: [Row]
}

/// Major muscle groups for the add-exercise list. Mirrors `AddExerciseMuscleGroup` in the main SGym app.
enum FWMuscleGroup: String, CaseIterable {
    case chest = "Chest"
    case shoulders = "Shoulders"
    case back = "Back"
    case biceps = "Biceps"
    case triceps = "Triceps"
    case forearms = "Forearms"
    case core = "Core"
    case upperLegs = "Upper Legs"
    case calves = "Calves"
    case other = "Other"

    /// Groups ranked exercises, keeping their order. Groups appear in the order of
    /// their best-ranked exercise, so sorting and search still decide what comes first.
    /// Exercises matching `last` (e.g. already in the workout) move to the end of their row, keeping their order.
    static func group(
        _ exercises: [FWCatalogExercise],
        last: (FWCatalogExercise) -> Bool = { _ in false }
    ) -> [(group: FWMuscleGroup, exercises: [FWCatalogExercise])] {
        var order: [FWMuscleGroup] = []
        var buckets: [FWMuscleGroup: [FWCatalogExercise]] = [:]
        for exercise in exercises {
            let group = of(exercise)
            if buckets[group] == nil { order.append(group) }
            buckets[group, default: []].append(exercise)
        }
        // Keep the catch-all group last.
        if let index = order.firstIndex(of: .other) { order.append(order.remove(at: index)) }
        return order.map { group in
            let row = buckets[group] ?? []
            return (group, row.filter { !last($0) } + row.filter(last))
        }
    }

    /// The group of the exercise's strongest muscle, then its only category, then its name.
    static func of(_ exercise: FWCatalogExercise) -> FWMuscleGroup {
        let ranked = exercise.activations.sorted { $0.percent > $1.percent }
        for activation in ranked {
            let group = forName(activation.muscleName)
            if group != .other { return group }
        }
        if exercise.categories.count == 1 {
            let group = forName(exercise.categories[0])
            if group != .other { return group }
        }
        return forTitle(exercise.name)
    }

    static func forName(_ name: String) -> FWMuscleGroup {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "biceps", "bicep", "brachialis": .biceps
        case "triceps", "tricep": .triceps
        case "forearms", "forearm": .forearms
        case "core", "abs", "abdominals", "obliques", "oblique": .core
        case "calves", "calf": .calves
        case "upper legs", "legs", "quadriceps", "quads", "hamstrings", "glutes", "adductors", "abductors": .upperLegs
        case "chest", "upper chest", "lower chest", "pecs", "pectorals": .chest
        case "shoulders", "front delts", "side delts", "rear delts", "delts": .shoulders
        case "back", "upper back", "lower back", "lat", "lats", "traps", "trapezius": .back
        default: .other
        }
    }

    static func forTitle(_ title: String) -> FWMuscleGroup {
        let text = title.lowercased()
        func has(_ parts: String...) -> Bool { parts.contains { text.contains($0) } }
        if has("bicep", "curl") { return .biceps }
        if has("tricep", "pushdown", "skull crusher") { return .triceps }
        if has("forearm", "wrist curl", "wrist extension") { return .forearms }
        if text.hasPrefix("ab ") || has(" ab ", "abs", "oblique", "crunch", "plank", "core", "leg raise") { return .core }
        if has("calf", "calves") { return .calves }
        if has("quad", "hamstring", "glute", "adductor", "abductor", "upper leg", "squat", "lunge") { return .upperLegs }
        if has("shoulder", "delt", "lateral raise") { return .shoulders }
        if has("chest", "pec", "bench") { return .chest }
        if text.hasPrefix("row") || text.hasSuffix(" lat")
            || has("lat ", "pulldown", "pull down", "pull-up", "pullup", "chin-up", "chinup", " row", "deadlift", "back extension") {
            return .back
        }
        return .other
    }
}

/// One muscle category's weekly set goal (`home:recommendedToTrain`).
/// Counts completed workouts only; the live session is added on device.
struct FWWeeklyTarget: Codable, Equatable {
    var id: String
    var name: String
    var currentSets: Int
    var targetSets: Int
    var lastTrainedAt: Double?

    private enum CodingKeys: String, CodingKey { case id, name, currentSets, targetSets, lastTrainedAt }

    init(id: String, name: String, currentSets: Int, targetSets: Int, lastTrainedAt: Double?) {
        self.id = id
        self.name = name
        self.currentSets = currentSets
        self.targetSets = targetSets
        self.lastTrainedAt = lastTrainedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        // Convex numbers are doubles on the wire.
        currentSets = Int(try container.decode(Double.self, forKey: .currentSets))
        targetSets = Int(try container.decode(Double.self, forKey: .targetSets))
        lastTrainedAt = try container.decodeIfPresent(Double.self, forKey: .lastTrainedAt)
    }
}

/// Sets per muscle for a week (`home:muscleUsageSummary`), completed workouts only.
struct FWMuscleUsage: Codable, Equatable {
    var name: String
    var sets: Double
    /// Sets weighted by the exercise's activation of this muscle.
    var activationWeightedSets: Double?
}

/// `sessions:getExerciseOverview`: muscle activations and the leaderboard.
struct FWExerciseOverview: Decodable {
    struct Activation: Decodable, Equatable {
        var muscleName: String
        var activationPercent: Double
    }

    struct Performer: Decodable, Equatable {
        var rank: Int?
        var userId: String
        var userName: String
        var userImageUrl: String?
        var label: String
        var kind: String?
        var weightLb: Double?
        var reps: Double?
        var performedAt: Double
        var isSelf: Bool?
    }

    var activations: [Activation]
    var topPerformers: [Performer]
}

/// `exercises:listMuscleGroupsForPicker`: muscles grouped by category.
struct FWMuscleCategory: Decodable, Equatable {
    struct Muscle: Decodable, Equatable, Hashable {
        var id: String
        var name: String
    }

    var id: String
    var name: String
    var muscles: [Muscle]
}

/// `exerciseEstimation:estimateMuscleActivations`.
struct FWMuscleEstimate: Decodable {
    struct Activation: Decodable {
        var muscleGroupId: String
        var activationPercent: Double
    }

    var activations: [Activation]
    var diagnostic: String?
}

struct FWCreatedExercise: Decodable {
    var id: String

    enum CodingKeys: String, CodingKey {
        case id = "_id"
    }
}

/// The body Convex storage returns for an upload.


/// `sessions:recentExercisesFromOthers`: exercises in other people's live
/// workouts, newest first (SGym's "Others are doing").
struct FWOthersExercise: Decodable, Equatable {
    var id: String
    var name: String
    var lastStartedAt: Double
    var activeUserCount: Int
    var representativeUserName: String?

    enum CodingKeys: String, CodingKey { case id, name, lastStartedAt, activeUserCount, representativeUserName }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        lastStartedAt = try container.decode(Double.self, forKey: .lastStartedAt)
        activeUserCount = Int(try container.decodeIfPresent(Double.self, forKey: .activeUserCount) ?? 1)
        representativeUserName = try container.decodeIfPresent(String.self, forKey: .representativeUserName)
    }

    /// "Sasha · 5m ago", or "3 people · now".
    func label(now: Date = Date()) -> String {
        let who = activeUserCount > 1
            ? "\(activeUserCount) people"
            : (representativeUserName?.split(separator: " ").first.map(String.init) ?? "1 person")
        let seconds = max(0, Int(now.timeIntervalSince1970 - lastStartedAt / 1000))
        let when: String
        switch seconds {
        case ..<60: when = "now"
        case ..<3600: when = "\(seconds / 60)m ago"
        case ..<86400: when = "\(seconds / 3600)h ago"
        default: when = "\(seconds / 86400)d ago"
        }
        return "\(who) · \(when)"
    }
}
