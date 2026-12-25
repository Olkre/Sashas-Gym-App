import Foundation

struct ConvexSessionIdArgs: Encodable {
    let sessionId: String
}

struct ConvexPlannedWorkoutIdArgs: Encodable {
    let plannedWorkoutId: String
}

struct ConvexCreateSessionArgs: Encodable {
    let startedAt: Double?
}

struct ConvexUpdateSessionTimesArgs: Encodable {
    let sessionId: String
    let startedAt: Double?
    let endedAt: Double?
}

struct ConvexCommitWorkoutArgs: Encodable {
    var sessionId: String?
    var startedAt: Double?
    var endedAt: Double?
    var complete: Bool
    var pruneMissingExercises: Bool
    var removedSessionExerciseIds: [String]
    var exercises: [ExerciseValue]

    struct ExerciseValue: Encodable {
        var exerciseId: String
        var sessionExerciseId: String?
        var sets: [SetValue]

        private enum CodingKeys: String, CodingKey {
            case exerciseId
            case sessionExerciseId
            case sets
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(exerciseId, forKey: .exerciseId)
            if let sessionExerciseId {
                try container.encode(sessionExerciseId, forKey: .sessionExerciseId)
            }
            try container.encode(sets, forKey: .sets)
        }
    }

    struct SetValue: Encodable {
        var clientSetId: String
        var setId: String?
        var metrics: ConvexSetMetrics
        var notes: String

        private enum CodingKeys: String, CodingKey {
            case clientSetId
            case setId
            case metrics
            case notes
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(clientSetId, forKey: .clientSetId)
            if let setId {
                try container.encode(setId, forKey: .setId)
            }
            try container.encode(metrics, forKey: .metrics)
            try container.encode(notes, forKey: .notes)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case sessionId
        case startedAt
        case endedAt
        case complete
        case pruneMissingExercises
        case removedSessionExerciseIds
        case exercises
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let sessionId {
            try container.encode(sessionId, forKey: .sessionId)
        }
        if let startedAt {
            try container.encode(startedAt, forKey: .startedAt)
        }
        if let endedAt {
            try container.encode(endedAt, forKey: .endedAt)
        }
        try container.encode(complete, forKey: .complete)
        try container.encode(pruneMissingExercises, forKey: .pruneMissingExercises)
        try container.encode(removedSessionExerciseIds, forKey: .removedSessionExerciseIds)
        try container.encode(exercises, forKey: .exercises)
    }
}

struct CommitWorkoutResponse: Decodable {
    let sessionId: String
    let status: String
}

struct ConvexSetIdArgs: Encodable {
    let setId: String
}

struct ConvexSessionExerciseIdArgs: Encodable {
    let sessionExerciseId: String
}

struct ConvexInsertEmptySetArgs: Encodable {
    let sessionExerciseId: String
    var clientSetId: String? = nil
}

struct RemoteSetReference {
    let id: String
    let order: Double?
}

struct InsertEmptySetResponse: Decodable {
    let set: RemoteSetReference?

    private enum CodingKeys: String, CodingKey {
        case convexID = "_id"
        case id
        case setId
        case exerciseSetId
        case sessionSetId
        case order
        case set
        case exerciseSet
    }

    init(from decoder: Decoder) throws {
        if let id = try? decoder.singleValueContainer().decode(String.self) {
            set = RemoteSetReference(id: id, order: nil)
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let nested = try container.decodeIfPresent(InsertEmptySetResponse.self, forKey: .set),
           let nestedSet = nested.set {
            set = nestedSet
            return
        }
        if let nested = try container.decodeIfPresent(InsertEmptySetResponse.self, forKey: .exerciseSet),
           let nestedSet = nested.set {
            set = nestedSet
            return
        }

        let id = try Self.firstDecodedString(
            from: container,
            keys: [.convexID, .id, .setId, .exerciseSetId, .sessionSetId]
        )

        if let id {
            set = RemoteSetReference(
                id: id,
                order: try container.decodeIfPresent(Double.self, forKey: .order)
            )
        } else {
            set = nil
        }
    }

    private static func firstDecodedString(
        from container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) throws -> String? {
        for key in keys {
            if let value = try container.decodeIfPresent(String.self, forKey: key) {
                return value
            }
        }
        return nil
    }
}

struct ConvexAddExerciseToSessionArgs: Encodable {
    let sessionId: String
    let exerciseId: String
}

struct ConvexUpdateSetArgs: Encodable {
    let setId: String
    let metrics: ConvexSetMetrics
    var notes: String? = nil
    var baseMetrics: ConvexSetMetrics? = nil
    var baseNotes: String? = nil

    private enum CodingKeys: String, CodingKey {
        case setId, metrics, notes, baseMetrics, baseNotes
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(setId, forKey: .setId)
        try container.encode(metrics, forKey: .metrics)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encodeIfPresent(baseMetrics, forKey: .baseMetrics)
        try container.encodeIfPresent(baseNotes, forKey: .baseNotes)
    }
}

enum ConvexSetMetrics: Encodable {
    case strength(reps: Int, weightLb: Double)
    case activity(durationMinutes: Double, effort: Double)
    case cardio(durationMinutes: Double, effort: Double)
    case holds(durationSeconds: Int, quality: Double)

    private enum CodingKeys: String, CodingKey { case kind, reps, weightLb, durationMinutes, durationSeconds, effort, quality }
    private enum Kind: String, Encodable { case strength, activity, cardio, holds }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .strength(reps, weightLb):
            try container.encode(Kind.strength, forKey: .kind)
            try container.encode(reps, forKey: .reps)
            try container.encode(weightLb, forKey: .weightLb)
        case let .activity(durationMinutes, effort):
            try container.encode(Kind.activity, forKey: .kind)
            try container.encode(durationMinutes, forKey: .durationMinutes)
            try container.encode(effort, forKey: .effort)
        case let .cardio(durationMinutes, effort):
            try container.encode(Kind.cardio, forKey: .kind)
            try container.encode(durationMinutes, forKey: .durationMinutes)
            try container.encode(effort, forKey: .effort)
        case let .holds(durationSeconds, quality):
            try container.encode(Kind.holds, forKey: .kind)
            try container.encode(durationSeconds, forKey: .durationSeconds)
            try container.encode(quality, forKey: .quality)
        }
    }
}

struct SavedGymSession: Decodable {
    let id: String
    let startedAt: Double
    let status: String
    let exercises: [SavedSessionExercise]?

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
        case startedAt
        case status
        case exercises
    }
}

struct UnfinishedSessionResponse: Decodable {
    let hasUnfinished: Bool
    let session: UnfinishedSession?
}

struct UnfinishedSession: Decodable {
    let id: String
    let startedAt: Double
    let durationMinutes: Int
    let status: String
}

struct AddExerciseToSessionResponse: Decodable {
    let sessionExerciseId: String
    let inserted: Bool
}

struct ConvexOKResponse: Decodable {
    let ok: Bool
}

struct SavedSessionExercise: Decodable {
    let id: String
    let exerciseId: String
    let exerciseName: String
    let exerciseType: String?
    let icon: String?
    let sets: [SavedExerciseSet]

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
        case exerciseId
        case exerciseName
        case exerciseType
        case icon
        case sets
    }
}

struct SavedExerciseSet: Decodable {
    let id: String
    let order: Double
    let metrics: SavedExerciseSetMetrics
    let notes: String?

    init(id: String, order: Double, metrics: SavedExerciseSetMetrics = SavedExerciseSetMetrics(), notes: String? = nil) {
        self.id = id
        self.order = order
        self.metrics = metrics
        self.notes = notes
    }

    func workoutSet(for exerciseType: String?) -> WorkoutSet {
        let isHold = exerciseType == "holds"
        let isActivity = exerciseType == "activity" || exerciseType == "cardio"
        return WorkoutSet(
            reps: isHold ? metrics.durationSecondsText : (isActivity ? metrics.activityDurationSecondsText : metrics.repsText),
            weight: isHold ? metrics.qualityText : (isActivity ? metrics.effortText : metrics.weightText),
            remoteSetID: id,
            comment: notes ?? ""
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id = "_id"
        case order
        case metrics
        case notes
    }
}

struct SavedExerciseSetMetrics: Decodable {
    let kind: String
    let reps: Int?
    let weightLb: Double?
    let durationMinutes: Double?
    let durationSeconds: Int?
    let effort: Double?
    let distanceMiles: Double?
    let calories: Double?
    let quality: Double?

    init(kind: String = "strength", reps: Int? = nil, weightLb: Double? = nil, durationMinutes: Double? = nil, durationSeconds: Int? = nil, effort: Double? = nil, quality: Double? = nil) {
        self.kind = kind
        self.reps = reps
        self.weightLb = weightLb
        self.durationMinutes = durationMinutes
        self.durationSeconds = durationSeconds
        self.effort = effort
        self.distanceMiles = nil
        self.calories = nil
        self.quality = quality
    }

    var convexMetrics: ConvexSetMetrics {
        switch kind {
        case "holds":
            return .holds(durationSeconds: durationSeconds ?? 0, quality: quality ?? 0)
        case "activity":
            return .activity(durationMinutes: durationMinutes ?? 0, effort: effort ?? 0)
        case "cardio":
            return .cardio(durationMinutes: durationMinutes ?? 0, effort: effort ?? 0)
        default:
            return .strength(reps: reps ?? 0, weightLb: weightLb ?? 0)
        }
    }

    var repsText: String {
        guard let reps, reps > 0 else {
            return ""
        }

        return String(reps)
    }

    var weightText: String {
        guard let weightLb, weightLb > 0 else {
            return ""
        }

        if weightLb.rounded() == weightLb {
            return String(Int(weightLb))
        }

        return String(weightLb)
    }

    var durationSecondsText: String { String(max(0, durationSeconds ?? 0)) }
    var activityDurationSecondsText: String { String(max(0, Int(((durationMinutes ?? 0) * 60).rounded()))) }
    var effortText: String { percentText(effort) }
    var qualityText: String { percentText(quality) }

    private func percentText(_ value: Double?) -> String {
        guard let value, value > 0 else { return "" }
        return value.rounded() == value ? String(Int(value)) : String(value)
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case reps
        case weightLb
        case durationMinutes
        case durationSeconds
        case effort
        case distanceMiles
        case calories
        case quality
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(String.self, forKey: .kind)
        reps = try container.decodeIfPresent(Int.self, forKey: .reps)
        weightLb = try container.decodeIfPresent(Double.self, forKey: .weightLb)
        durationMinutes = try container.decodeIfPresent(Double.self, forKey: .durationMinutes)
        durationSeconds = try container.decodeIfPresent(Int.self, forKey: .durationSeconds)
        effort = try container.decodeIfPresent(Double.self, forKey: .effort)
        distanceMiles = try container.decodeIfPresent(Double.self, forKey: .distanceMiles)
        calories = try container.decodeIfPresent(Double.self, forKey: .calories)
        quality = try container.decodeIfPresent(Double.self, forKey: .quality)
    }
}
