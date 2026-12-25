import Foundation

struct WorkoutExercise: Identifiable, Codable {
    var id = UUID()
    let exercise: Exercise
    var sets: [WorkoutSet]
    var remoteSessionExerciseID: String? = nil
    /// Coach-plan sets waiting for the same accept/reject treatment as a
    /// single historical suggestion. They are not logged until accepted.
    var plannedSuggestions: [WorkoutSet] = []

    init(
        id: UUID = UUID(),
        exercise: Exercise,
        sets: [WorkoutSet],
        remoteSessionExerciseID: String? = nil,
        plannedSuggestions: [WorkoutSet] = []
    ) {
        self.id = id
        self.exercise = exercise
        self.sets = sets
        self.remoteSessionExerciseID = remoteSessionExerciseID
        self.plannedSuggestions = plannedSuggestions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        exercise = try container.decode(Exercise.self, forKey: .exercise)
        sets = try container.decode([WorkoutSet].self, forKey: .sets)
        remoteSessionExerciseID = try container.decodeIfPresent(String.self, forKey: .remoteSessionExerciseID)
        // Drafts saved before planned suggestions existed omit this key.
        plannedSuggestions = try container.decodeIfPresent([WorkoutSet].self, forKey: .plannedSuggestions) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(exercise, forKey: .exercise)
        try container.encode(sets, forKey: .sets)
        try container.encodeIfPresent(remoteSessionExerciseID, forKey: .remoteSessionExerciseID)
        if !plannedSuggestions.isEmpty {
            try container.encode(plannedSuggestions, forKey: .plannedSuggestions)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case exercise
        case sets
        case remoteSessionExerciseID
        case plannedSuggestions
    }

    var meaningfulSets: [WorkoutSet] {
        sets.filter { exercise.usesTimedMetrics ? $0.hasMeaningfulTimedMetrics : $0.hasMeaningfulStrengthMetrics }
    }
}

extension Array where Element == WorkoutExercise {
    /// An explicitly recorded activity duration represents the session length
    /// more accurately than the time the user spent entering the workout.
    var recordedActivityDuration: TimeInterval? {
        let seconds = reduce(0) { total, workoutExercise in
            guard workoutExercise.exercise.exerciseType == "activity" else { return total }
            return total + workoutExercise.meaningfulSets.reduce(0) { $0 + $1.repsValue }
        }
        return seconds > 0 ? TimeInterval(seconds) : nil
    }
}

struct WorkoutSet: Identifiable, Codable, Equatable {
    var id = UUID()
    var reps = ""
    var weight = ""
    var remoteSetID: String? = nil
    var comment = ""
    var isCommentVisible = false
    var isGhostDraft = false

    init(
        id: UUID = UUID(),
        reps: String = "",
        weight: String = "",
        remoteSetID: String? = nil,
        comment: String = "",
        isCommentVisible: Bool = false,
        isGhostDraft: Bool = false
    ) {
        self.id = id
        self.reps = reps
        self.weight = weight
        self.remoteSetID = remoteSetID
        self.comment = comment
        self.isCommentVisible = isCommentVisible
        self.isGhostDraft = isGhostDraft
    }

    /// Activities measure effort on a 0...100 scale. Start new activity sets
    /// at a moderate effort, without changing defaults for strength or holds.
    static func activityDraft(isGhostDraft: Bool = false) -> WorkoutSet {
        WorkoutSet(weight: "50", isGhostDraft: isGhostDraft)
    }

    init(
        id: UUID = UUID(),
        weight: String,
        reps: String,
        remoteSetID: String? = nil,
        comment: String = "",
        isCommentVisible: Bool = false,
        isGhostDraft: Bool = false
    ) {
        self.init(
            id: id,
            reps: reps,
            weight: weight,
            remoteSetID: remoteSetID,
            comment: comment,
            isCommentVisible: isCommentVisible,
            isGhostDraft: isGhostDraft
        )
    }

    var repsValue: Int {
        Int(reps.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    var weightValue: Double {
        Double(weight.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    var hasMeaningfulStrengthMetrics: Bool {
        repsValue > 0 || weightValue > 0
    }

    /// Timed activities are meaningful only after time is recorded. The
    /// secondary value is an effort/quality percentage, not a substitute for
    /// time.
    var hasMeaningfulTimedMetrics: Bool { repsValue > 0 }

    var liftScore: (weight: Double, reps: Int)? {
        guard let liftPerformance else { return nil }
        return (liftPerformance.weight, liftPerformance.reps)
    }

    var liftPerformance: LiftPerformance? {
        LiftPerformance(weight: weightValue, reps: repsValue)
    }

    func isBetterLift(than other: WorkoutSet) -> Bool {
        guard let lhs = liftPerformance, let rhs = other.liftPerformance else {
            return liftPerformance != nil && other.liftPerformance == nil
        }
        return lhs.isBetter(than: rhs)
    }

    var progressChartSet: ExerciseProgressSet? {
        progressChartSet(usesTimedMetrics: false)
    }

    func progressChartSet(usesTimedMetrics: Bool) -> ExerciseProgressSet? {
        if usesTimedMetrics {
            guard hasMeaningfulTimedMetrics else { return nil }
        } else {
            guard repsValue > 0 || weightValue > 0 else { return nil }
        }

        return ExerciseProgressSet(
            id: id.uuidString,
            reps: repsValue,
            weight: weightValue,
            comments: nil,
            startTime: ""
        )
    }
}

extension PersonalRecordBenchmark {
    func bestPersonalRecordSetID(
        in sets: [WorkoutSet],
        candidateIDs: Set<WorkoutSet.ID>
    ) -> WorkoutSet.ID? {
        sets
            .filter { candidateIDs.contains($0.id) }
            .compactMap { set -> (id: WorkoutSet.ID, performance: LiftPerformance)? in
                guard let performance = set.liftPerformance,
                      isPersonalRecord(performance) else {
                    return nil
                }
                return (set.id, performance)
            }
            .max { $0.performance < $1.performance }?
            .id
    }
}

extension Exercise {
    var usesTimedMetrics: Bool { timedActivityMode != nil }

    var timedActivityMode: TimedActivitySetRow.Mode? {
        TimedActivitySetRow.Mode(exerciseType: exerciseType)
    }
}

extension AppCardItem {
    var timedActivityMode: TimedActivitySetRow.Mode? {
        TimedActivitySetRow.Mode(exerciseType: exerciseType)
    }
}

extension TimedActivitySetRow.Mode {
    init?(exerciseType: String?) {
        switch exerciseType {
        case "activity", "cardio": self = .activity
        case "holds": self = .hold
        default: return nil
        }
    }
}
