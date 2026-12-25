import Foundation

struct AuthTokens: Codable, Equatable {
    var token: String
    var refreshToken: String
}

struct CatalogExercise: Codable, Equatable, Identifiable, Hashable {
    struct Translation: Codable, Equatable, Hashable {
        var name: String
        var description: String?
    }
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
    var ukrainian: Translation? = nil

    var displayName: String {
        AppLanguage.usesUkrainian ? (ukrainian?.name ?? AppLanguage.displayName(name, category: "exercise")) : name
    }

    var displayDescription: String? {
        AppLanguage.usesUkrainian ? (ukrainian?.description ?? description) : description
    }

    var equipmentTitle: String {
        Equipment.title(for: exerciseType)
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

enum Equipment {
    static let order = [
        "barbell", "dumbbell", "machine", "cable", "smith",
        "calisthenics", "holds", "cardio", "activity", "general",
    ]

    static func title(for type: String) -> String {
        switch type {
        case "barbell": AppLanguage.text("Barbell")
        case "dumbbell": AppLanguage.text("Dumbbell")
        case "machine": AppLanguage.text("Machine")
        case "cable": AppLanguage.text("Cable")
        case "smith": AppLanguage.text("Smith")
        case "calisthenics": AppLanguage.text("Calisthenics")
        case "holds": AppLanguage.text("Holds")
        case "cardio": AppLanguage.text("Cardio")
        case "activity": AppLanguage.text("Activity")
        case "general": AppLanguage.text("General")
        default: type.prefix(1).uppercased() + type.dropFirst()
        }
    }

    /// The exercise types used by non-archived exercises in the Convex catalog, in the usual chip order.
    /// Types Convex adds later still appear, after the known ones. Selected types stay so they can be cleared.
    static func types(in catalog: [CatalogExercise], keeping selected: Set<String> = []) -> [String] {
        let present = Set(catalog.filter { !$0.isArchived }.map(\.exerciseType)).union(selected)
        let known = order.filter(present.contains)
        let extra = present.subtracting(order).sorted()
        return known + extra
    }
}

struct SetMetrics: Codable, Equatable {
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

struct SessionSet: Codable, Equatable, Identifiable {
    var id: String
    /// Fractional: `sessions:duplicateSet` slots a copy between two sets.
    var order: Double
    var metrics: SetMetrics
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

struct SessionExercise: Codable, Equatable, Identifiable {
    var id: String
    var exerciseId: String
    var name: String
    var exerciseType: String
    var order: Int
    var sets: [SessionSet]
    var setSuggestions: [WorkoutPlan.PlannedSet]? = nil

    var liveSetSuggestions: [SuggestedSet]? {
        setSuggestions.map { $0.map { $0.suggestion(type: exerciseType) } }
    }

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case exerciseId
        case name = "exerciseName"
        case exerciseType
        case order
        case sets
        case setSuggestions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        exerciseId = try container.decode(String.self, forKey: .exerciseId)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Exercise"
        exerciseType = try container.decodeIfPresent(String.self, forKey: .exerciseType) ?? "general"
        order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
        sets = (try container.decodeIfPresent([SessionSet].self, forKey: .sets) ?? [])
            .sorted { $0.order < $1.order }
        setSuggestions = try container.decodeIfPresent([WorkoutPlan.PlannedSet].self, forKey: .setSuggestions)
    }

    var loggedSets: [SessionSet] {
        sets.filter(\.isLogged)
    }
}

struct WorkoutSession: Codable, Equatable, Identifiable {
    var id: String
    var startedAt: Double
    var exercises: [SessionExercise]

    /// "active" while the workout is live; missing in older cached copies.
    var status: String?
    /// The workout photo, when one is attached.
    var imageUrl: String?
    var endedAt: Double?
    var isOwner: Bool?

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case startedAt
        case exercises
        case status
        case imageUrl
        case endedAt
        case isOwner
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        startedAt = try container.decode(Double.self, forKey: .startedAt)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        endedAt = try container.decodeIfPresent(Double.self, forKey: .endedAt)
        isOwner = try container.decodeIfPresent(Bool.self, forKey: .isOwner)
        exercises = (try container.decodeIfPresent([SessionExercise].self, forKey: .exercises) ?? [])
            .sorted { $0.order < $1.order }
    }

    /// Kept for callers that need a string identity; store and UI change
    /// detection use Equatable so every model field participates.
    var fingerprint: String {
        let body = exercises.map { exercise in
            let sets = exercise.sets.map { "\($0.id):\($0.order):\($0.metrics.kind):\($0.metrics.reps):\($0.metrics.weightLb):\($0.metrics.durationMinutes):\($0.metrics.durationSeconds):\($0.metrics.distanceMiles):\($0.metrics.effort):\($0.metrics.quality):\($0.notes ?? "")" }
            return "\(exercise.id)|\(exercise.exerciseId)|\(exercise.name)|\(exercise.exerciseType)|\(exercise.order)|\(sets.joined(separator: ","))"
        }.joined(separator: ";")
        return "\(id)#\(startedAt)#\(status ?? "")#\(endedAt.map { String($0) } ?? "")#\(isOwner.map { String($0) } ?? "")#\(imageUrl ?? "")#\(body)"
    }

    /// What history and workout detail list. A finished workout shows only
    /// exercises with a logged set, so planned rows that never got one stay
    /// hidden (they are not deleted). A live workout keeps its planned rows.
    var historyExercises: [SessionExercise] {
        status == "active" ? exercises : exercises.filter { !$0.loggedSets.isEmpty }
    }

    func exercise(_ sessionExerciseId: String) -> SessionExercise? {
        exercises.first { $0.id == sessionExerciseId }
    }

    func sessionExerciseId(for exerciseId: String) -> String? {
        exercises.first { $0.exerciseId == exerciseId }?.id
    }
}

struct UnfinishedSession: Decodable {
    var hasUnfinished: Bool
    var session: Summary?

    struct Summary: Decodable {
        var id: String
    }
}

struct RecentExercise: Decodable {
    var id: String
    var lastUsedAt: Double
}

struct InsertedSet: Decodable {
    var setId: String
    var order: Double
}

struct SignInResponse: Decodable {
    var tokens: AuthTokens?
    var redirect: URL?
    var verifier: String?
}

struct ProgressResponse: Decodable {
    struct Row: Decodable {
        var date: String
        var sets: [ProgressSet]
    }

    struct ProgressSet: Decodable {
        var reps: Double
        var weight: Double
        var metrics: SetMetrics?
        var comments: String?
    }

    var rep_history: [Row]
}

/// Major muscle groups for the add-exercise list. Mirrors `AddExerciseMuscleGroup` in the main SGym app.
enum MuscleGroup: String, CaseIterable {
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
        _ exercises: [CatalogExercise],
        last: (CatalogExercise) -> Bool = { _ in false }
    ) -> [(group: MuscleGroup, exercises: [CatalogExercise])] {
        var order: [MuscleGroup] = []
        var buckets: [MuscleGroup: [CatalogExercise]] = [:]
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
    static func of(_ exercise: CatalogExercise) -> MuscleGroup {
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

    static func forName(_ name: String) -> MuscleGroup {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "biceps", "bicep", "brachialis": .biceps
        case "triceps", "tricep": .triceps
        case "forearms", "forearm": .forearms
        case "core", "abs", "abdominals", "obliques", "oblique": .core
        case "calves", "calf": .calves
        case "upper legs", "legs", "quadriceps", "quads", "hamstrings", "glutes", "adductors", "abductors": .upperLegs
        case "chest", "upper chest", "lower chest", "pecs", "pectorals": .chest
        case "shoulders", "front delts", "side delts", "rear delts", "delts": .shoulders
        case "back", "upper back", "lower back", "lat", "lats", "traps", "trapezius", "neck": .back
        default: .other
        }
    }

    static func forTitle(_ title: String) -> MuscleGroup {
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
struct WeeklyTarget: Codable, Equatable {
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
struct MuscleUsage: Codable, Equatable {
    var name: String
    var sets: Double
    /// Sets weighted by the exercise's activation of this muscle.
    var activationWeightedSets: Double?
}

/// `sessions:getExerciseOverview`: muscle activations and the leaderboard.
struct ExerciseOverview: Codable {
    struct Activation: Codable, Equatable {
        var muscleName: String
        var activationPercent: Double
    }

    struct Performer: Codable, Equatable {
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
struct MuscleCategory: Decodable, Equatable {
    struct Muscle: Decodable, Equatable, Hashable {
        var id: String
        var name: String
    }

    var id: String
    var name: String
    var muscles: [Muscle]
}

/// `exerciseEstimation:estimateMuscleActivations`.
struct MuscleEstimate: Decodable {
    struct Activation: Decodable {
        var muscleGroupId: String
        var activationPercent: Double
    }

    var activations: [Activation]
    var diagnostic: String?
}

struct CreatedExercise: Decodable {
    var id: String

    enum CodingKeys: String, CodingKey {
        case id = "_id"
    }
}

/// The body Convex storage returns for an upload.
struct StoredFile: Decodable {
    var storageId: String
}

/// `sessions:recentExercisesFromOthers`: exercises in other people's live
/// workouts, newest first (SGym's "Others are doing").
struct OthersExercise: Decodable, Equatable {
    var id: String
    var name: String
    var lastStartedAt: Double
    var activeUserCount: Int
    var representativeUserName: String?
    /// The first few people doing it, with their profile photos.
    var activeUsers: [Person]

    struct Person: Decodable, Equatable {
        var name: String
        var imageUrl: String?
    }

    enum CodingKeys: String, CodingKey { case id, name, lastStartedAt, activeUserCount, representativeUserName, activeUsers }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        lastStartedAt = try container.decode(Double.self, forKey: .lastStartedAt)
        activeUserCount = Int(try container.decodeIfPresent(Double.self, forKey: .activeUserCount) ?? 1)
        representativeUserName = try container.decodeIfPresent(String.self, forKey: .representativeUserName)
        activeUsers = (try? container.decodeIfPresent([Person].self, forKey: .activeUsers)) ?? []
    }

    /// "Sasha · 5m ago", or "3 people · now".
    func label(now: Date = Date()) -> String {
        let who = activeUserCount > 1
            ? "\(activeUserCount) people"
            : (representativeUserName?.split(separator: " ").first.map(String.init) ?? "1 person")
        return "\(who) · \(timeLabel(now: now))"
    }

    /// "now", "5m ago": the label's time alone, for cards whose faces already say who.
    func timeLabel(now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince1970 - lastStartedAt / 1000))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(seconds / 60)m ago"
        case ..<86400: return "\(seconds / 3600)h ago"
        default: return "\(seconds / 86400)d ago"
        }
    }
}
