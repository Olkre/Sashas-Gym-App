import Foundation

struct LibraryPage<Row: Decodable>: Decodable {
    var page: [Row]
    var isDone: Bool
    var continueCursor: String
}

struct WorkoutHistoryItem: Decodable {
    /// The icon, type, set count and muscle groups match `home:recentSessions`;
    /// they are optional so older servers that send only names still decode.
    struct Exercise: Decodable {
        var exerciseName: String
        var exerciseType: String?
        var icon: String?
        var setCount: Int?
    }
    var id: String
    var title: String?
    var startedAt: Double
    /// Missing from servers before `endedAt` was added to `listMineSummaries`.
    var endedAt: Double?
    var totalSets: Int
    var exercises: [Exercise]
    var topCategoryNames: [String]?
    var displayTitle: String { title ?? exercises.prefix(2).map(\.exerciseName).joined(separator: " + ") }

    /// Home's row model, so History titles and icons match Previous sessions.
    var recentSession: RecentSession {
        RecentSession(
            id: id,
            startedAt: startedAt,
            title: title,
            totalSets: totalSets,
            exercises: exercises.map {
                RecentSession.Exercise(exerciseName: $0.exerciseName, exerciseType: $0.exerciseType, icon: $0.icon, setCount: $0.setCount ?? 0)
            },
            topCategoryNames: topCategoryNames ?? []
        )
    }
}

struct WorkoutPlan: Decodable {
    struct Exercise: Codable {
        var exerciseName: String
        var notes: String?
        var sets: [PlannedSet]
        /// Set when the exercise was picked from the library, so no name match is needed.
        var exerciseId: String? = nil
        var planExerciseId: String? = nil
    }
    struct PlannedSet: Codable, Equatable {
        var reps: Double?
        var weightLb: Double?
        var durationMinutes: Double?
        var distanceMiles: Double?
        var durationSeconds: Double?
        var notes: String?
        var targetId: String? = nil
        var repsMax: Double? = nil
        var role: SuggestedSet.Role? = nil
        var suggestionId: String? = nil

        func suggestion(type: String) -> SuggestedSet {
            let role = role ?? .working
            switch type {
            case "holds": return .init(role: role, kind: type, reps: Int(durationSeconds ?? 0), weight: 0, weightLb: weightLb, duration: durationSeconds, suggestionId: suggestionId)
            case "cardio", "activity": return .init(role: role, kind: type, reps: Int(durationMinutes ?? 0), weight: distanceMiles ?? 0, duration: durationMinutes, suggestionId: suggestionId)
            default: return .init(role: role, kind: "strength", reps: Int(reps ?? 0), weight: weightLb ?? 0, suggestionId: suggestionId)
            }
        }
    }
    struct Match: Decodable {
        var id: String
        var name: String
        var exerciseType: String
    }
    struct MuscleCoverage: Decodable {
        var name: String
        var directSets: Int
    }
    var id: String
    var title: String
    var plannedBy: String? = nil
    var comments: String?
    var exercises: [Exercise]
    var tracks: [Match?]? = nil
    var coverage: [MuscleCoverage]? = nil
    var workingSets: Int? = nil
    var prescribedSets: Int? = nil
    var timedTargets: Int? = nil
    var warmupSets: Int? = nil
    var directSetThresholdPercent: Int? = nil
    var editVersion: Int? = nil

    var unresolvedCount: Int { tracks?.filter { $0 == nil }.count ?? 0 }

    func usingMatchedExercises() -> WorkoutPlan {
        guard let tracks else { return self }
        var matched = self
        matched.exercises = zip(exercises, tracks).compactMap { exercise, match in
            guard let match else { return nil }
            var resolved = exercise
            resolved.exerciseId = match.id
            return resolved
        }
        return matched
    }
}

/// Exact matches win. Equipment qualifiers may be omitted only when the name
/// identifies a single exercise; an ambiguous plan must never pick a lift at random.
enum PlanExerciseMatcher {
    static func resolve(_ name: String, catalog: [CatalogExercise]) -> CatalogExercise? {
        let available = catalog.filter { !$0.isArchived }
        if let exact = available.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) { return exact }
        func normalized(_ value: String) -> String {
            value.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let target = normalized(name)
        guard !target.isEmpty else { return nil }
        let matches = available.filter { normalized($0.name) == target }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Multiset subtraction preserves repeated planned sets while making import
    /// idempotent when some sets have already been logged or queued.
    static func merge(logged: [SuggestedSet], existing: [SuggestedSet], incoming: [SuggestedSet]) -> [SuggestedSet] {
        var covered = logged + existing
        var result = existing
        for set in incoming {
            if let index = covered.firstIndex(where: {
                $0.kind == set.kind
                    && abs(($0.duration ?? Double($0.reps)) - (set.duration ?? Double(set.reps))) < 0.001
                    && abs($0.weight - set.weight) < 0.001
                    && abs(($0.weightLb ?? 0) - (set.weightLb ?? 0)) < 0.001
            }) {
                covered.remove(at: index)
            } else { result.append(set) }
        }
        return result
    }
}
