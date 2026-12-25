import Foundation

struct ExerciseRecommendation: Identifiable {
    let exercise: Exercise
    let reason: String
    let score: Double

    var id: String { exercise.id }
}

struct ExerciseRecommendationContext {
    let exercises: [Exercise]
    let currentExercises: [Exercise]
    let recentSessions: [RecentSession]
    let cachedHistory: [ExerciseRecommendationHistorySession]
    let weeklyTargets: [WeeklyTargetItem]
}

struct ExerciseRecommendationHistorySession: Decodable, Identifiable {
    let sessionId: String
    let startedAt: Double
    let exerciseIds: [String]

    var id: String { sessionId }
}

enum ExerciseRecommendationEngine {
    private struct RankedCandidate {
        let exercise: Exercise
        let categories: Set<String>
        let score: Double
        let pairingScore: Double
        let familiarityScore: Double
        let weeklyNeedScore: Double
        let sharesAnchorCategory: Bool
    }

    static func recommendations(
        for anchor: Exercise,
        exercises: [Exercise],
        currentExercises: [Exercise],
        recentSessions: [RecentSession],
        cachedHistory: [ExerciseRecommendationHistorySession],
        weeklyTargets: [WeeklyTargetItem],
        now: Date = Date(),
        limit: Int = 6
    ) -> [ExerciseRecommendation] {
        guard limit > 0 else { return [] }

        let anchorCategories = normalizedCategories(for: anchor)
        let currentExerciseIDs = Set(currentExercises.map(\.id))
        let currentCategoryExerciseCounts = currentExercises.reduce(into: [String: Int]()) { result, exercise in
            for category in normalizedCategories(for: exercise) {
                result[category, default: 0] += 1
            }
        }
        let weeklyNeedByCategory = weeklyNeedScores(from: weeklyTargets)
        var historyByID: [String: (startedAt: Double, exerciseIDs: [String])] = [:]
        for session in recentSessions where session.startedAtDate <= now {
            historyByID[session.id] = (session.startedAt, session.exercises.map(\.exerciseId))
        }
        for session in cachedHistory {
            historyByID[session.id] = (session.startedAt, session.exerciseIds)
        }
        let historyExerciseIDs = historyByID.values
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(24)
            .map(\.exerciseIDs)

        let ranked = exercises.compactMap { candidate -> RankedCandidate? in
            guard !candidate.isArchived,
                  candidate.id != anchor.id,
                  !currentExerciseIDs.contains(candidate.id) else {
                return nil
            }

            let categories = normalizedCategories(for: candidate)
            let sharedCategories = categories.intersection(anchorCategories)
            let sharesAnchorCategory = !sharedCategories.isEmpty
            let anchorCoverage = sharedCategories
                .map { currentCategoryExerciseCounts[$0, default: 0] }
                .min() ?? 0

            var pairingScore = 0.0
            var familiarityScore = 0.0

            for (sessionIndex, ids) in historyExerciseIDs.enumerated() {
                guard let candidateIndex = ids.firstIndex(of: candidate.id) else { continue }

                let recency = max(0.25, 1.0 - (Double(sessionIndex) * 0.075))
                familiarityScore += 4.0 * recency

                if let anchorIndex = ids.firstIndex(of: anchor.id) {
                    let distance = abs(candidateIndex - anchorIndex)
                    let proximity = 18.0 / Double(max(distance, 1))
                    let orderedNextBonus = candidateIndex == anchorIndex + 1 ? 12.0 : 0.0
                    pairingScore += (24.0 + proximity + orderedNextBonus) * recency
                }
            }

            let sameMuscleScore: Double
            if sharesAnchorCategory, anchorCoverage < 3 {
                sameMuscleScore = 22.0 + (Double(3 - anchorCoverage) * 9.0)
            } else if sharesAnchorCategory {
                sameMuscleScore = 3.0
            } else {
                sameMuscleScore = 0.0
            }

            let weeklyNeedScore = categories.map { weeklyNeedByCategory[$0, default: 0] }.max() ?? 0
            let recencyScore = recentUseScore(candidate.lastUsedDate, now: now)
            let metadataPenalty = categories.isEmpty ? -7.0 : 0.0

            return RankedCandidate(
                exercise: candidate,
                categories: categories,
                score: pairingScore + familiarityScore + sameMuscleScore + weeklyNeedScore + recencyScore + metadataPenalty,
                pairingScore: pairingScore,
                familiarityScore: familiarityScore,
                weeklyNeedScore: weeklyNeedScore,
                sharesAnchorCategory: sharesAnchorCategory
            )
        }

        var remaining = ranked
        var selected: [RankedCandidate] = []

        while selected.count < limit, !remaining.isEmpty {
            let bestIndex = remaining.indices.max { lhs, rhs in
                diversifiedScore(remaining[lhs], selected: selected, anchorCategories: anchorCategories)
                    < diversifiedScore(remaining[rhs], selected: selected, anchorCategories: anchorCategories)
            }!
            selected.append(remaining.remove(at: bestIndex))
        }

        return selected.map { candidate in
            ExerciseRecommendation(
                exercise: candidate.exercise,
                reason: reason(for: candidate, anchor: anchor),
                score: candidate.score
            )
        }
    }

    private static func diversifiedScore(
        _ candidate: RankedCandidate,
        selected: [RankedCandidate],
        anchorCategories: Set<String>
    ) -> Double {
        let repeatedCategories = selected.reduce(into: Set<String>()) { result, item in
            result.formUnion(item.categories)
        }.intersection(candidate.categories)

        let onlyRepeatsAnchor = !repeatedCategories.isEmpty
            && repeatedCategories.isSubset(of: anchorCategories)
            && candidate.sharesAnchorCategory
        let penaltyPerCategory = onlyRepeatsAnchor ? 4.0 : 10.0
        return candidate.score - (Double(repeatedCategories.count) * penaltyPerCategory)
    }

    private static func reason(for candidate: RankedCandidate, anchor: Exercise) -> String {
        if candidate.pairingScore >= 24 {
            return "Often paired with \(anchor.name)"
        }

        if candidate.sharesAnchorCategory {
            let category = candidate.categories.first ?? "the same muscle"
            return "More \(displayName(category))"
        }

        if candidate.weeklyNeedScore >= 10 {
            let category = candidate.categories.first ?? "muscle"
            return "Undertrained \(displayName(category))"
        }

        if candidate.familiarityScore >= 4 {
            return "One of your regulars"
        }

        return "Balances this workout"
    }

    private static func normalizedCategories(for exercise: Exercise) -> Set<String> {
        let rawCategories = exercise.categories.isEmpty
            ? [exercise.primaryMuscleCategoryName].compactMap { $0 }
            : exercise.categories

        return Set(rawCategories.compactMap { category in
            let normalized = normalize(category)
            return normalized.isEmpty ? nil : normalized
        })
    }

    private static func weeklyNeedScores(from targets: [WeeklyTargetItem]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: targets.compactMap { target in
            guard target.id != "all" else { return nil }
            let normalized = normalize(target.name)
            guard !normalized.isEmpty else { return nil }

            let need: Double
            if target.targetSets > 0 {
                let completion = min(Double(target.currentSets) / Double(target.targetSets), 1)
                need = (1 - completion) * 24
            } else {
                need = target.currentSets == 0 ? 10 : 0
            }
            return (normalized, need)
        })
    }

    private static func recentUseScore(_ date: Date?, now: Date) -> Double {
        guard let date else { return 0 }
        let days = max(0, now.timeIntervalSince(date) / 86_400)
        return max(0, 7 - (days * 0.25))
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    nonisolated private static func displayName(_ normalizedCategory: String) -> String {
        normalizedCategory.split(separator: " ").map(\.capitalized).joined(separator: " ")
    }

    /// Library-level recommendations for the Add Exercise list.
    /// Mirrors the DetailView ranking: when the session already has exercises,
    /// anchor on the given exercise (typically the last one added) and reuse
    /// ``recommendations(for:exercises:currentExercises:recentSessions:cachedHistory:weeklyTargets:now:limit:)``.
    /// When the session is empty there is no anchor, so rank candidates by
    /// weekly need + recency, using the same scoring pieces as
    /// ``recommendationsForCategory`` but across all categories.
    static func recommendationsForLibrary(
        exercises: [Exercise],
        anchor: Exercise?,
        currentExercises: [Exercise],
        recentSessions: [RecentSession],
        cachedHistory: [ExerciseRecommendationHistorySession],
        weeklyTargets: [WeeklyTargetItem],
        now: Date = Date(),
        limit: Int = 10
    ) -> [ExerciseRecommendation] {
        guard limit > 0 else { return [] }

        if let anchor {
            return recommendations(
                for: anchor,
                exercises: exercises,
                currentExercises: currentExercises,
                recentSessions: recentSessions,
                cachedHistory: cachedHistory,
                weeklyTargets: weeklyTargets,
                now: now,
                limit: limit
            )
        }

        let weeklyNeedByCategory = weeklyNeedScores(from: weeklyTargets)
        let currentIDs = Set(currentExercises.map(\.id))
        let candidates = exercises.compactMap { exercise -> ExerciseRecommendation? in
            guard !exercise.isArchived,
                  !currentIDs.contains(exercise.id) else {
                return nil
            }
            let categories = normalizedCategories(for: exercise)
            let weeklyNeedScore = categories.map { weeklyNeedByCategory[$0, default: 0] }.max() ?? 0
            let lastUsed = exercise.lastUsedDate
            let recencyScore = recentUseScore(lastUsed, now: now)
            let neverDoneBonus = lastUsed == nil ? 6.0 : 0.0
            let staleBonus: Double
            if let lastUsed {
                let days = max(0, now.timeIntervalSince(lastUsed) / 86_400)
                staleBonus = min(days * 0.35, 10)
            } else {
                staleBonus = 0
            }
            let score = weeklyNeedScore + recencyScore + neverDoneBonus + staleBonus
            let reason: String
            if lastUsed == nil {
                reason = "You haven't logged this yet"
            } else if weeklyNeedScore >= 10 {
                let category = categories.first.map(displayName) ?? "Muscle"
                reason = "Undertrained \(category)"
            } else if staleBonus >= 6 {
                reason = "Good time to revisit this"
            } else {
                reason = "One of your regulars"
            }
            return ExerciseRecommendation(exercise: exercise, reason: reason, score: score)
        }

        return candidates
            .sorted { $0.score > $1.score || ($0.score == $1.score && $0.exercise.name < $1.exercise.name) }
            .prefix(limit)
            .map { $0 }
    }

    static func recommendationsForCategory(
        categoryName: String,
        exercises: [Exercise],
        weeklyTargets: [WeeklyTargetItem],
        now: Date = Date(),
        limit: Int = 5
    ) -> [ExerciseRecommendation] {
        guard limit > 0 else { return [] }

        let normalizedCategory = normalize(categoryName)
        guard !normalizedCategory.isEmpty else { return [] }

        let weeklyNeed = weeklyNeedScores(from: weeklyTargets)[normalizedCategory, default: 0]
        let candidates = exercises.compactMap { exercise -> (exercise: Exercise, score: Double, reason: String)? in
            guard !exercise.isArchived else { return nil }
            let categories = normalizedCategories(for: exercise)
            guard categories.contains(normalizedCategory) else { return nil }

            let lastUsed = exercise.lastUsedDate
            let recencyScore = recentUseScore(lastUsed, now: now)
            let neverDoneBonus = lastUsed == nil ? 6.0 : 0.0
            let staleBonus: Double
            if let lastUsed {
                let days = max(0, now.timeIntervalSince(lastUsed) / 86_400)
                staleBonus = min(days * 0.35, 10)
            } else {
                staleBonus = 0
            }

            let score = weeklyNeed + recencyScore + neverDoneBonus + staleBonus
            let reason: String
            if lastUsed == nil {
                reason = "You haven't logged this yet"
            } else if weeklyNeed >= 10 {
                reason = "Helps hit your weekly target"
            } else if staleBonus >= 6 {
                reason = "Good time to revisit this"
            } else {
                reason = "Popular for \(displayName(normalizedCategory))"
            }

            return (exercise, score, reason)
        }

        return candidates
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map { candidate in
                ExerciseRecommendation(
                    exercise: candidate.exercise,
                    reason: candidate.reason,
                    score: candidate.score
                )
            }
    }
}
