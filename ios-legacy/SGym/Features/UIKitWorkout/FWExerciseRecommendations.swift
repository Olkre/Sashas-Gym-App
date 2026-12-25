// Reused from ios/FastGym/ExerciseRecommendations.swift; native state/auth are supplied by NativeWorkoutAdapter.
import Foundation

/// A smaller port of SGym's `ExerciseRecommendationEngine` for the exercise
/// page's "Recommended exercises". Fast Gym has no per-session pairing
/// history, so it ranks by the same muscle as this exercise (while that
/// muscle is still light in the workout), this week's undertrained muscles,
/// how recently and often an exercise was used, then spreads the picks
/// across muscles.
enum FWExerciseRecommendations {
    static func recommend(
        for anchorId: String,
        catalog: [FWCatalogExercise],
        currentIds: Set<String>,
        recentRanks: [String: Int],
        lastUsed: [String: Double],
        weeklyTargets: [FWWeeklyTarget],
        now: Date = Date(),
        limit: Int = 6
    ) -> [FWCatalogExercise] {
        guard limit > 0 else { return [] }
        let byId = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let anchorCategories = byId[anchorId].map(categories) ?? []
        var coverage: [String: Int] = [:]
        for id in currentIds {
            for category in byId[id].map(categories) ?? [] { coverage[category, default: 0] += 1 }
        }
        let need = weeklyNeed(weeklyTargets)

        struct Ranked {
            var exercise: FWCatalogExercise
            var categories: Set<String>
            var score: Double
            var sharesAnchor: Bool
        }
        var remaining: [Ranked] = catalog.compactMap { candidate in
            guard !candidate.isArchived, candidate.id != anchorId, !currentIds.contains(candidate.id) else { return nil }
            let candidateCategories = categories(candidate)
            let shared = candidateCategories.intersection(anchorCategories)
            let anchorCoverage = shared.map { coverage[$0, default: 0] }.min() ?? 0
            let sameMuscle: Double = shared.isEmpty ? 0 : (anchorCoverage < 3 ? 22 + Double(3 - anchorCoverage) * 9 : 3)
            // Recent exercises come ranked newest first (0...19).
            let familiarity = recentRanks[candidate.id].map { 4 * max(0.25, 1 - Double($0) * 0.075) } ?? 0
            let recency = lastUsed[candidate.id].map { milliseconds -> Double in
                let days = max(0, now.timeIntervalSince1970 - milliseconds / 1000) / 86_400
                return max(0, 7 - days * 0.25)
            } ?? 0
            let weekly = candidateCategories.map { need[$0, default: 0] }.max() ?? 0
            let penalty = candidateCategories.isEmpty ? -7.0 : 0
            return Ranked(
                exercise: candidate,
                categories: candidateCategories,
                score: sameMuscle + familiarity + recency + weekly + penalty,
                sharesAnchor: !shared.isEmpty
            )
        }

        var selected: [Ranked] = []
        while selected.count < limit, !remaining.isEmpty {
            let covered = selected.reduce(into: Set<String>()) { $0.formUnion($1.categories) }
            func diversified(_ candidate: Ranked) -> Double {
                let repeated = covered.intersection(candidate.categories)
                let onlyAnchor = !repeated.isEmpty && repeated.isSubset(of: anchorCategories) && candidate.sharesAnchor
                return candidate.score - Double(repeated.count) * (onlyAnchor ? 4 : 10)
            }
            // Ties keep catalog order, so the picks are stable between renders.
            var best = remaining.startIndex
            for index in remaining.indices where diversified(remaining[index]) > diversified(remaining[best]) {
                best = index
            }
            selected.append(remaining.remove(at: best))
        }
        return selected.map(\.exercise)
    }

    private static func categories(_ exercise: FWCatalogExercise) -> Set<String> {
        let raw = exercise.categories.isEmpty ? [exercise.primaryMuscle] : exercise.categories
        return Set(raw.map(normalize).filter { !$0.isEmpty })
    }

    private static func weeklyNeed(_ targets: [FWWeeklyTarget]) -> [String: Double] {
        var need: [String: Double] = [:]
        for target in targets where target.id != "all" {
            let key = normalize(target.name)
            guard !key.isEmpty else { continue }
            if target.targetSets > 0 {
                need[key] = (1 - min(Double(target.currentSets) / Double(target.targetSets), 1)) * 24
            } else {
                need[key] = target.currentSets == 0 ? 10 : 0
            }
        }
        return need
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
