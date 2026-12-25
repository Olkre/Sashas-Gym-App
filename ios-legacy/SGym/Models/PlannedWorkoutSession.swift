import Foundation

/// One planned strength set, stored the same way a session suggestion stores
/// reps and weight: plain numeric strings.
struct PlannedSetMetrics: Equatable {
    var reps: String
    var weight: String

    /// "135" and "135.0" describe the same suggestion. Empty values stay empty
    /// so a reps-only set does not collapse into a weight-only set.
    func matches(_ other: PlannedSetMetrics) -> Bool {
        Self.normalized(reps) == Self.normalized(other.reps)
            && Self.normalized(weight) == Self.normalized(other.weight)
    }

    private static func normalized(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Double(trimmed) else { return trimmed }
        if number.rounded() == number {
            return String(Int(number))
        }
        return String(number)
    }
}

struct PlannedWorkoutPlanExercise: Equatable {
    var name: String
    var sets: [PlannedSetMetrics]
}

struct PlannedSessionExerciseSnapshot: Equatable {
    var exerciseID: String
    var loggedSets: [PlannedSetMetrics]
    var suggestions: [PlannedSetMetrics]
}

enum PlannedWorkoutSessionChange: Equatable {
    case addExercise(exerciseID: String, suggestions: [PlannedSetMetrics])
    case updateSuggestions(exerciseID: String, suggestions: [PlannedSetMetrics])
}

struct PlannedWorkoutMergeResult: Equatable {
    var changes: [PlannedWorkoutSessionChange]
    /// Catalog exercises the plan named, including ones already fully represented
    /// in the session. Callers still open the session when this is non-empty.
    var matchedExerciseIDs: [String]
}

enum PlannedWorkoutSessionMerge {
    static func buttonTitle(hasActiveUnfinishedWorkout: Bool) -> String {
        hasActiveUnfinishedWorkout
            ? "Add to current session"
            : "Start a session with these exercises"
    }

    /// Adds every recognized plan exercise to the session once. Sets that are
    /// already logged, or already waiting as suggestions, are not queued again.
    /// Repeated identical sets stay repeated: three planned sets of the same
    /// weight become three suggestions until each one is logged or queued.
    static func changes(
        plan: [PlannedWorkoutPlanExercise],
        catalog: [(id: String, name: String)],
        session: [PlannedSessionExerciseSnapshot]
    ) -> PlannedWorkoutMergeResult {
        var session = session
        var changes: [PlannedWorkoutSessionChange] = []
        var matchedExerciseIDs: [String] = []

        for exercise in plan {
            guard let exerciseID = resolveExerciseID(named: exercise.name, in: catalog) else { continue }

            if !matchedExerciseIDs.contains(exerciseID) {
                matchedExerciseIDs.append(exerciseID)
            }

            if let index = session.firstIndex(where: { $0.exerciseID == exerciseID }) {
                let merged = mergedSuggestions(
                    logged: session[index].loggedSets,
                    existing: session[index].suggestions,
                    incoming: exercise.sets
                )
                guard merged != session[index].suggestions else { continue }
                session[index].suggestions = merged
                changes.append(.updateSuggestions(exerciseID: exerciseID, suggestions: merged))
            } else {
                let suggestions = mergedSuggestions(
                    logged: [],
                    existing: [],
                    incoming: exercise.sets
                )
                session.append(
                    PlannedSessionExerciseSnapshot(
                        exerciseID: exerciseID,
                        loggedSets: [],
                        suggestions: suggestions
                    )
                )
                changes.append(.addExercise(exerciseID: exerciseID, suggestions: suggestions))
            }
        }

        return PlannedWorkoutMergeResult(changes: changes, matchedExerciseIDs: matchedExerciseIDs)
    }

    /// Prefer exact catalog names. If a coach omits a trailing equipment
    /// qualifier such as "(Barbell)", accept the shortened name only when it
    /// maps to exactly one catalog exercise.
    static func resolveExerciseID(
        named name: String,
        in catalog: [(id: String, name: String)]
    ) -> String? {
        if let exact = catalog.first(where: {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) {
            return exact.id
        }

        let normalizedName = normalizedExerciseName(name)
        guard !normalizedName.isEmpty else { return nil }
        let matches = catalog.filter { normalizedExerciseName($0.name) == normalizedName }
        if matches.count == 1 {
            return matches[0].id
        }

        // Plans may say “Dumbbell Shoulder Press” while the catalog calls the
        // same movement “Overhead Shoulder Press (Dumbbell)”. Use the library's
        // token matcher only as a fallback, and keep equipment-specific plans
        // constrained to the same equipment so we never guess barbell vs. dumbbell.
        let plannedEquipment = equipmentWords(in: name)
        let compatibleMatches = catalog.filter { candidate in
            (plannedEquipment.isEmpty || plannedEquipment.isSubset(of: equipmentWords(in: candidate.name)))
                && ExerciseSearchMatcher.matches(candidate.name, query: name)
        }
        return compatibleMatches.count == 1 ? compatibleMatches[0].id : nil
    }

    private static func equipmentWords(in name: String) -> Set<String> {
        let equipment = Set(["barbell", "cable", "dumbbell", "machine", "smith"])
        return Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
            .intersection(equipment)
    }

    private static func normalizedExerciseName(_ name: String) -> String {
        let withoutTrailingQualifier = name.replacingOccurrences(
            of: #"\s*\([^)]*\)\s*$"#,
            with: "",
            options: .regularExpression
        )
        return withoutTrailingQualifier
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// Keeps suggestions that are already queued, then appends incoming sets
    /// that are not already logged or queued. Matching consumes one existing
    /// set per incoming set, so duplicates are preserved rather than collapsed.
    static func mergedSuggestions(
        logged: [PlannedSetMetrics],
        existing: [PlannedSetMetrics],
        incoming: [PlannedSetMetrics]
    ) -> [PlannedSetMetrics] {
        var availableLogged = logged
        var availableSuggestions = existing
        var appended: [PlannedSetMetrics] = []

        for set in incoming {
            if let index = availableLogged.firstIndex(where: { $0.matches(set) }) {
                availableLogged.remove(at: index)
                continue
            }
            if let index = availableSuggestions.firstIndex(where: { $0.matches(set) }) {
                availableSuggestions.remove(at: index)
                continue
            }
            appended.append(set)
        }

        return existing + appended
    }
}
