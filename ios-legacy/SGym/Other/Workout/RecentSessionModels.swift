import Foundation

struct RecentSession: Codable, Identifiable {
    let id: String
    let status: String
    let startedAt: Double
    let endedAt: Double?
    let title: String?
    let imageUrl: String?
    let exercises: [RecentSessionExercise]
    let topCategoryNames: [String]
    let muscleUsageSummary: [MuscleUsageSummaryItem]?
    let totalSets: Int

    init(
        id: String,
        status: String = "completed",
        startedAt: Double,
        endedAt: Double? = nil,
        title: String?,
        imageUrl: String? = nil,
        exercises: [RecentSessionExercise],
        topCategoryNames: [String] = [],
        muscleUsageSummary: [MuscleUsageSummaryItem]? = nil,
        totalSets: Int
    ) {
        self.id = id
        self.status = status
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.title = title
        self.imageUrl = imageUrl
        self.exercises = exercises
        self.topCategoryNames = topCategoryNames
        self.muscleUsageSummary = muscleUsageSummary
        self.totalSets = totalSets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "completed"
        startedAt = try container.decode(Double.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(Double.self, forKey: .endedAt)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        exercises = try container.decodeIfPresent([RecentSessionExercise].self, forKey: .exercises) ?? []
        topCategoryNames = try container.decodeIfPresent([String].self, forKey: .topCategoryNames) ?? []
        muscleUsageSummary = try container.decodeIfPresent([MuscleUsageSummaryItem].self, forKey: .muscleUsageSummary)
        totalSets = try container.decodeIfPresent(Int.self, forKey: .totalSets)
            ?? exercises.reduce(0) { $0 + $1.setCount }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case status
        case startedAt
        case endedAt
        case title
        case imageUrl
        case exercises
        case topCategoryNames
        case muscleUsageSummary
        case totalSets
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(status, forKey: .status)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encodeIfPresent(endedAt, forKey: .endedAt)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(imageUrl, forKey: .imageUrl)
        try container.encode(exercises, forKey: .exercises)
        try container.encode(topCategoryNames, forKey: .topCategoryNames)
        try container.encodeIfPresent(muscleUsageSummary, forKey: .muscleUsageSummary)
        try container.encode(totalSets, forKey: .totalSets)
    }

    func withImageUrl(_ imageUrl: String?) -> RecentSession {
        RecentSession(
            id: id,
            status: status,
            startedAt: startedAt,
            endedAt: endedAt,
            title: title,
            imageUrl: imageUrl,
            exercises: exercises,
            topCategoryNames: topCategoryNames,
            muscleUsageSummary: muscleUsageSummary,
            totalSets: totalSets
        )
    }

    var startedAtDate: Date {
        Date(timeIntervalSince1970: startedAt / 1_000)
    }

    var endedAtDate: Date? {
        endedAt.map { Date(timeIntervalSince1970: $0 / 1_000) }
    }

    var isWithinRecentMonth: Bool {
        let fourWeeks: TimeInterval = 28 * 24 * 60 * 60
        return Date().timeIntervalSince(startedAtDate) < fourWeeks
    }

    var titleText: String {
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            return title
        }

        let exerciseNames = exercises
            .map(\.exerciseName)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if !exerciseNames.isEmpty, exerciseNames.count <= 2 {
            return exerciseNames.joined(separator: ", ")
        }

        let muscleNames = topCategoryNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if !muscleNames.isEmpty {
            if muscleNames.count == 3 {
                return "\(muscleNames[0]), \(muscleNames[1]) & \(muscleNames[2])"
            }

            return muscleNames.joined(separator: ", ")
        }

        if !exerciseNames.isEmpty {
            return exerciseNames.prefix(3).joined(separator: ", ")
        }

        return "Workout"
    }

    var duration: TimeInterval? {
        if let recordedActivityDuration = workoutExercises.recordedActivityDuration {
            return recordedActivityDuration
        }

        guard let endedAtDate else {
            return nil
        }

        return max(0, endedAtDate.timeIntervalSince(startedAtDate))
    }

    var representativeExercise: RecentSessionExercise? {
        guard let firstExercise = exercises.first else {
            return nil
        }

        return exercises.dropFirst().reduce(firstExercise) { current, candidate in
            candidate.setCount > current.setCount ? candidate : current
        }
    }

    /// Older cached responses do not include the detailed per-muscle payload.
    /// Keep the session body map available for them using the already-returned
    /// top-level muscle categories.
    var fallbackMuscleUsageSummary: [MuscleUsageSummaryItem] {
        let categories = Array(
            Set(
                topCategoryNames
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            )
        )
        .sorted()

        guard !categories.isEmpty else { return [] }

        let setsPerCategory = max(1, Int(ceil(Double(totalSets) / Double(categories.count))))
        return categories.map {
            MuscleUsageSummaryItem(
                id: $0.lowercased(),
                name: $0,
                sets: setsPerCategory,
                exercises: []
            )
        }
    }
}

/// A single stale or partially migrated session should not hide every other
/// completed workout from the dashboard.
struct RecentSessionList: Decodable {
    let sessions: [RecentSession]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [RecentSession] = []

        while !container.isAtEnd {
            if let session = try? container.decode(RecentSession.self) {
                decoded.append(session)
            } else {
                _ = try? container.skipValue()
            }
        }

        sessions = decoded
    }
}

private extension UnkeyedDecodingContainer {
    mutating func skipValue() throws {
        if try decodeNil() { return }
        _ = try superDecoder()
    }
}

struct CalendarSummary: Codable {
    let sessions: [CalendarSessionSummary]
    let streak: Int
    let totalSessions: Int

    private enum CodingKeys: String, CodingKey {
        case sessions
        case streak
        case totalSessions
    }
}

struct CalendarSessionSummary: Codable, Identifiable {
    let date: String
    let count: Int
    let sessionIds: [String]

    var id: String {
        date
    }
}

struct MuscleUsageSummaryItem: Codable, Identifiable {
    let id: String
    let name: String
    let sets: Int
    /// Completed sets adjusted by the exercise's relative muscle activation.
    /// Nil represents older summaries that only contain category-level data.
    let activationWeightedSets: Double?
    let exercises: [MuscleUsageExerciseSummary]

    init(
        id: String,
        name: String,
        sets: Int,
        activationWeightedSets: Double? = nil,
        exercises: [MuscleUsageExerciseSummary]
    ) {
        self.id = id
        self.name = name
        self.sets = sets
        self.activationWeightedSets = activationWeightedSets
        self.exercises = exercises
    }

    /// Combines completed-week usage with live session usage so mid-workout
    /// maps include sets that have not been persisted yet.
    static func merging(
        _ primary: [MuscleUsageSummaryItem],
        with secondary: [MuscleUsageSummaryItem]
    ) -> [MuscleUsageSummaryItem] {
        var itemsByKey: [String: MuscleUsageSummaryItem] = [:]
        var keyOrder: [String] = []

        func upsert(_ item: MuscleUsageSummaryItem) {
            let key = item.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { return }

            if let existing = itemsByKey[key] {
                let mergedExercises = Dictionary(
                    grouping: existing.exercises + item.exercises,
                    by: \.name
                )
                .map { name, exercises in
                    MuscleUsageExerciseSummary(
                        name: name,
                        sets: exercises.reduce(0) { $0 + $1.sets }
                    )
                }
                .sorted { $0.sets > $1.sets }

                let weightedSets: Double? = {
                    switch (existing.activationWeightedSets, item.activationWeightedSets) {
                    case let (left?, right?):
                        return left + right
                    case let (left?, nil):
                        return left + Double(item.sets)
                    case let (nil, right?):
                        return Double(existing.sets) + right
                    case (nil, nil):
                        return nil
                    }
                }()

                itemsByKey[key] = MuscleUsageSummaryItem(
                    id: existing.id,
                    name: existing.name,
                    sets: existing.sets + item.sets,
                    activationWeightedSets: weightedSets,
                    exercises: mergedExercises
                )
            } else {
                keyOrder.append(key)
                itemsByKey[key] = item
            }
        }

        primary.forEach(upsert)
        secondary.forEach(upsert)

        return keyOrder.compactMap { itemsByKey[$0] }
            .sorted {
                ($0.activationWeightedSets ?? Double($0.sets))
                    > ($1.activationWeightedSets ?? Double($1.sets))
            }
    }
}

struct MuscleUsageExerciseSummary: Codable, Identifiable {
    let name: String
    /// Convex returns activation-weighted contributions, which can be fractional.
    let sets: Double

    var id: String {
        name
    }
}

struct RecentSessionExercise: Codable, Identifiable {
    let sessionExerciseId: String
    let exerciseId: String
    let exerciseName: String
    let exerciseType: String?
    let icon: String?
    let setCount: Int
    let sets: [RecentSessionSet]

    init(
        sessionExerciseId: String,
        exerciseId: String,
        exerciseName: String,
        exerciseType: String?,
        icon: String? = nil,
        setCount: Int,
        sets: [RecentSessionSet]
    ) {
        self.sessionExerciseId = sessionExerciseId
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.exerciseType = exerciseType
        self.icon = icon
        self.setCount = setCount
        self.sets = sets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionExerciseId = try container.decode(String.self, forKey: .sessionExerciseId)
        exerciseId = try container.decode(String.self, forKey: .exerciseId)
        exerciseName = try container.decode(String.self, forKey: .exerciseName)
        exerciseType = try container.decodeIfPresent(String.self, forKey: .exerciseType)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        setCount = try container.decode(Int.self, forKey: .setCount)
        sets = try container.decodeIfPresent([RecentSessionSet].self, forKey: .sets) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case sessionExerciseId
        case exerciseId
        case exerciseName
        case exerciseType
        case icon
        case setCount
        case sets
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(sessionExerciseId, forKey: .sessionExerciseId)
        try container.encode(exerciseId, forKey: .exerciseId)
        try container.encode(exerciseName, forKey: .exerciseName)
        try container.encode(exerciseType, forKey: .exerciseType)
        try container.encode(icon, forKey: .icon)
        try container.encode(setCount, forKey: .setCount)
        try container.encode(sets, forKey: .sets)
    }

    var id: String {
        sessionExerciseId
    }

    var workoutExercise: WorkoutExercise {
        WorkoutExercise(
            exercise: Exercise(
                id: exerciseId,
                name: exerciseName,
                exerciseType: exerciseType ?? "general",
                isArchived: false,
                categories: [],
                primaryMuscleCategoryName: nil,
                hasMuscleActivations: false,
                activationCount: 0,
                lastUsed: nil,
                icon: icon
            ),
            sets: workoutSets
        )
    }

    var workoutSets: [WorkoutSet] {
        let mappedSets = sets.map { WorkoutSet(reps: $0.reps, weight: $0.weight) }

        if !mappedSets.isEmpty {
            return mappedSets
        }

        return (0..<max(setCount, 1)).map { _ in WorkoutSet() }
    }

    var setSummaryText: String {
        let recordedSets = workoutSets.filter(\.hasMeaningfulStrengthMetrics)

        guard !recordedSets.isEmpty else {
            let setLabel = setCount == 1 ? "set" : "sets"
            return "\(setCount) \(setLabel)"
        }

        let descriptions = recordedSets.map { set in
            let reps = set.reps.isEmpty ? "0" : set.reps
            let weight = set.weight.isEmpty ? "0" : set.weight
            return "\(reps)@\(weight)lbs"
        }

        return descriptions.joined(separator: ",   ")
    }
}

struct RecentSessionSet: Codable, Identifiable {
    let id: String
    let order: Double?
    let reps: String
    let weight: String

    init(
        id: String,
        order: Double? = nil,
        reps: String,
        weight: String
    ) {
        self.id = id
        self.order = order
        self.reps = reps
        self.weight = weight
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        order = try container.decodeIfPresent(Double.self, forKey: .order)
        reps = try container.decodeIfPresent(String.self, forKey: .reps) ?? ""
        weight = try container.decodeIfPresent(String.self, forKey: .weight) ?? ""
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case order
        case reps
        case weight
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(order, forKey: .order)
        try container.encode(reps, forKey: .reps)
        try container.encode(weight, forKey: .weight)
    }
}

extension RecentSession {
    var workoutExercises: [WorkoutExercise] {
        exercises.map(\.workoutExercise)
    }

    var editableWorkoutExercises: [WorkoutExercise] {
        exercises.map(\.editableWorkoutExercise)
    }

    var restartedWorkoutExercises: [WorkoutExercise] {
        exercises.map(\.restartedWorkoutExercise)
    }

    var currentSessionCards: [AppCardItem] {
        exercises.map(\.currentSessionCard)
    }
}

private extension RecentSessionExercise {
    var editableWorkoutExercise: WorkoutExercise {
        WorkoutExercise(
            exercise: Exercise(
                id: exerciseId,
                name: exerciseName,
                exerciseType: exerciseType ?? "general",
                isArchived: false,
                categories: [],
                primaryMuscleCategoryName: nil,
                hasMuscleActivations: false,
                activationCount: 0,
                lastUsed: nil,
                icon: icon
            ),
            sets: sets.isEmpty ? [WorkoutSet()] : sets.map(\.editableWorkoutSet),
            remoteSessionExerciseID: sessionExerciseId
        )
    }

    var restartedWorkoutExercise: WorkoutExercise {
        let blankSetCount = max(sets.isEmpty ? setCount : sets.count, 1)
        return WorkoutExercise(
            exercise: Exercise(
                id: exerciseId,
                name: exerciseName,
                exerciseType: exerciseType ?? "general",
                isArchived: false,
                categories: [],
                primaryMuscleCategoryName: nil,
                hasMuscleActivations: false,
                activationCount: 0,
                lastUsed: nil,
                icon: icon
            ),
            sets: (0..<blankSetCount).map { _ in WorkoutSet() }
        )
    }

    var currentSessionCard: AppCardItem {
        AppCardItem(
            exerciseID: editableWorkoutExercise.exercise.id,
            icon: editableWorkoutExercise.exercise.workoutIconName,
            title: exerciseName,
            exerciseType: editableWorkoutExercise.exercise.exerciseType,
            sets: workoutSets
                .filter(\.hasMeaningfulStrengthMetrics)
                .map { ExerciseSetSummary(reps: $0.reps, weight: $0.weight) },
            previousEntries: [],
            image: .pic,
            lastUsed: editableWorkoutExercise.exercise.lastUsed
        )
    }
}

private extension RecentSessionSet {
    var editableWorkoutSet: WorkoutSet {
        WorkoutSet(
            reps: reps,
            weight: weight,
            remoteSetID: id
        )
    }
}
