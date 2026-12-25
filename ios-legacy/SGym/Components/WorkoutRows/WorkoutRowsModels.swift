import SwiftUI

enum WorkoutPR {
    static let previousWeight: Double = 225
    static let previousReps: Int = 5
    static let lastAchievedAt = Calendar.current.date(byAdding: .day, value: -21, to: .now) ?? .now

}

struct HistoricalSet: Equatable {
    let weight: Double
    let reps: Int
    /// Zero is the newest session; values increase as sessions get older.
    let sessionIndex: Int
    /// The set's position inside its session.
    let setIndex: Int

    init(weight: Double, reps: Int, sessionIndex: Int = 0, setIndex: Int = 0) {
        self.weight = weight
        self.reps = reps
        self.sessionIndex = sessionIndex
        self.setIndex = setIndex
    }

    /// Best completed reps at `targetWeight`, using exact matches plus a
    /// strength-monotonic floor from heavier sets and linear interpolation
    /// between the nearest lighter and heavier milestones.
    ///
    /// A heavier set with more reps is a lower bound at a lighter weight: if
    /// history has 5×260, best at 250 is at least 5. When both sides of the
    /// target exist, interpolate between the highest-rep lower weight and the
    /// highest-rep higher weight so the trophy tracks the estimated capability
    /// between those milestones.
    static func bestReps(at targetWeight: Double, history: [HistoricalSet]) -> Int? {
        bestReps(at: targetWeight, performances: history.map { (weight: $0.weight, reps: $0.reps) })
    }

    static func bestReps(
        at targetWeight: Double,
        performances: [(weight: Double, reps: Int)]
    ) -> Int? {
        guard targetWeight > 0 else { return nil }

        var bestByWeight: [Double: Int] = [:]
        for performance in performances where performance.weight > 0 && performance.reps > 0 {
            let weight = performance.weight
            let reps = performance.reps
            if let existing = bestByWeight.first(where: { abs($0.key - weight) < 0.001 }) {
                bestByWeight[existing.key] = max(existing.value, reps)
            } else {
                bestByWeight[weight] = reps
            }
        }
        guard !bestByWeight.isEmpty else { return nil }

        var candidates: [Int] = []
        if let exact = bestByWeight.first(where: { abs($0.key - targetWeight) < 0.001 })?.value {
            candidates.append(exact)
        }

        let heavierFloor = bestByWeight
            .filter { $0.key > targetWeight + 0.001 }
            .map(\.value)
            .max()
        if let heavierFloor {
            candidates.append(heavierFloor)
        }

        let lighter = bestByWeight.keys.filter { $0 < targetWeight - 0.001 }.max()
        let heavier = bestByWeight.keys.filter { $0 > targetWeight + 0.001 }.min()
        if let lighter, let heavier,
           let lowerReps = bestByWeight[lighter],
           let upperReps = bestByWeight[heavier],
           heavier > lighter {
            let progress = (targetWeight - lighter) / (heavier - lighter)
            let interpolated = Double(lowerReps) + progress * Double(upperReps - lowerReps)
            candidates.append(max(1, Int(interpolated.rounded())))
        }

        return candidates.max()
    }

    /// Suggests a small progression at `targetWeight` from the closest
    /// comparable weight in the exercise's history.
    static func suggestedReps(for targetWeight: Double, history: [HistoricalSet]) -> Int? {
        let validHistory = history.filter { $0.weight > 0 && $0.reps > 0 }
        guard targetWeight > 0, !validHistory.isEmpty else { return nil }

        let exactMatches = validHistory.filter {
            abs($0.weight - targetWeight) < 0.001
        }
        if let bestExact = exactMatches.max(by: { $0.reps < $1.reps }) {
            return bestExact.reps + 1
        }

        guard let closestDistance = validHistory
            .map({ abs($0.weight - targetWeight) })
            .min() else { return nil }

        let closestSets = validHistory.filter {
            abs(abs($0.weight - targetWeight) - closestDistance) < 0.001
        }

        // Epley lets a nearby set carry across a small weight change. Adding
        // one rep turns the historical estimate into the next target: for
        // example, 200 x 10 estimates to 205 x 9, so we suggest 205 x 10.
        let bestEstimatedReps = closestSets.map { historicalSet in
            let estimatedOneRepMax = historicalSet.weight * (1 + Double(historicalSet.reps) / 30)
            let estimatedReps = 30 * (estimatedOneRepMax / targetWeight - 1)
            return max(Int(estimatedReps.rounded()), 1)
        }.max()

        return bestEstimatedReps.map { $0 + 1 }
    }

    /// Suggests the weight that usually followed a comparable set in recent
    /// sessions. Taking the median across sessions keeps a single unusual
    /// workout from distorting the recommendation.
    static func suggestedNextWeight(
        after currentWeight: Double,
        history: [HistoricalSet],
        recentSessionLimit: Int = 5
    ) -> Double? {
        guard currentWeight > 0 else { return nil }

        let tolerance = max(5, currentWeight * 0.05)
        let recentSessions = Dictionary(grouping: history) { $0.sessionIndex }
            .sorted { $0.key < $1.key }
            .prefix(recentSessionLimit)

        let candidates = recentSessions.compactMap { _, session -> Double? in
            let orderedSets = session
                .filter { $0.weight > 0 }
                .sorted { $0.setIndex < $1.setIndex }

            guard let matchingIndex = orderedSets.indices.min(by: {
                abs(orderedSets[$0].weight - currentWeight)
                    < abs(orderedSets[$1].weight - currentWeight)
            }) else { return nil }

            let matchedWeight = orderedSets[matchingIndex].weight
            guard abs(matchedWeight - currentWeight) <= tolerance else { return nil }

            return orderedSets
                .dropFirst(matchingIndex + 1)
                .first(where: { $0.weight > matchedWeight + 0.001 })?
                .weight
        }

        guard !candidates.isEmpty else { return nil }
        let sorted = candidates.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    /// Recommends a set for a particular position in the workout based on recent
    /// completed sessions prior to today at that exact position.
    /// If there is no previous data for this position (or no history prior to today),
    /// returns nil. Does not use current session data or fallback to preceding sets.
    static func suggestedSet(
        at setIndex: Int,
        history: [HistoricalSet]
    ) -> WorkoutSet? {
        let recentPositionSets = history
            .filter { $0.setIndex == setIndex && $0.weight > 0 && $0.reps > 0 }
            .sorted { lhs, rhs in
                if lhs.sessionIndex != rhs.sessionIndex {
                    return lhs.sessionIndex < rhs.sessionIndex
                }
                return lhs.setIndex < rhs.setIndex
            }
            .prefix(3)

        if !recentPositionSets.isEmpty,
           let weight = median(recentPositionSets.map(\.weight)),
           let reps = median(recentPositionSets.map(\.reps)) {
            return WorkoutSet(weight: formattedWeight(weight), reps: String(reps))
        }

        return nil
    }

    @available(*, deprecated, message: "Do not use current session fallback for suggestions")
    static func suggestedSet(
        at setIndex: Int,
        history: [HistoricalSet],
        fallback: WorkoutSet?
    ) -> WorkoutSet? {
        suggestedSet(at: setIndex, history: history)
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }

    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    private static func formattedWeight(_ weight: Double) -> String {
        weight.rounded() == weight ? String(Int(weight)) : String(weight)
    }
}

extension Array where Element == ExerciseProgressSession {
    var historicalSetsByRecency: [HistoricalSet] {
        filter { session in
            guard let date = session.dateValue else { return false }
            return !Calendar.current.isDateInToday(date)
        }
        .sorted {
            ($0.dateValue ?? .distantPast) > ($1.dateValue ?? .distantPast)
        }
        .enumerated()
        .flatMap { sessionIndex, session in
            session.sets.enumerated().map { setIndex, set in
                HistoricalSet(
                    weight: set.weight,
                    reps: set.reps,
                    sessionIndex: sessionIndex,
                    setIndex: setIndex
                )
            }
        }
    }
}

struct WorkoutRowsStorage: Equatable {
    var sets: [WorkoutSet]
    var suggestedSet: WorkoutSet
    var isSuggestionVisible: Bool
    /// Session-scoped preference for this exercise. Rejecting a suggestion or
    /// receiving a plan turns contextual suggestions off until explicitly enabled.
    var areSuggestionsEnabled: Bool = true
    var historicalSets: [HistoricalSet] = []
    var personalRecordBenchmark: PersonalRecordBenchmark? = nil
    /// Sets imported from a coach workout plan. Each one uses the suggested-set
    /// accept/reject path. Empty for the single historical suggestion.
    var plannedSuggestions: [WorkoutSet] = []

    mutating func suppressContextualSuggestionsForPlan() {
        guard !plannedSuggestions.isEmpty else { return }
        // Keep this preference after the last planned row is accepted/declined.
        areSuggestionsEnabled = false
        isSuggestionVisible = false
    }

    static var preview: WorkoutRowsStorage {
        WorkoutRowsStorage(
            sets: [
                WorkoutSet(weight: "120.5", reps: "12"),
                WorkoutSet(weight: "225", reps: "10"),
                WorkoutSet(weight: "240", reps: "12"),
                WorkoutSet(weight: "", reps: "", isGhostDraft: true)
            ],
            suggestedSet: WorkoutSet(weight: "230", reps: "6"),
            isSuggestionVisible: true,
            historicalSets: [
                HistoricalSet(weight: 115, reps: 8, sessionIndex: 0, setIndex: 0),
                HistoricalSet(weight: 185, reps: 6, sessionIndex: 0, setIndex: 1),
                HistoricalSet(weight: 205, reps: 4, sessionIndex: 0, setIndex: 2),
                HistoricalSet(weight: 115, reps: 8, sessionIndex: 1, setIndex: 0),
                HistoricalSet(weight: 180, reps: 6, sessionIndex: 1, setIndex: 1),
                HistoricalSet(weight: 205, reps: 4, sessionIndex: 1, setIndex: 2),
                HistoricalSet(weight: 120, reps: 8, sessionIndex: 2, setIndex: 0),
                HistoricalSet(weight: 185, reps: 6, sessionIndex: 2, setIndex: 1),
                HistoricalSet(weight: 210, reps: 3, sessionIndex: 2, setIndex: 2)
            ],
            personalRecordBenchmark: PersonalRecordBenchmark(
                weight: WorkoutPR.previousWeight,
                reps: WorkoutPR.previousReps,
                achievedAt: WorkoutPR.lastAchievedAt
            )
        )
    }

    /// Finds the best reps suggestion for a given weight based on history.
    /// Returns `bestReps + 1` if a match or close match is found.
    func repsSuggestion(forWeight weight: Double) -> Int? {
        HistoricalSet.suggestedReps(for: weight, history: historicalSets)
    }

    /// Suggestions must never share an ID with a real row. Accepting a
    /// suggestion copies its ID onto the inserted set; reusing that ID for the
    /// next suggestion crashes SwiftUI's `ForEach`.
    func uniqueSuggestedSet(weight: String, reps: String) -> WorkoutSet {
        let usedIDs = Set(sets.map(\.id))
        let id = usedIDs.contains(suggestedSet.id) ? UUID() : suggestedSet.id
        return WorkoutSet(id: id, weight: weight, reps: reps)
    }
}

struct WorkoutField: Equatable {
    var rowID: WorkoutSet.ID
    var kind: Kind

    enum Kind {
        case weight, reps, duration, effort
    }
}

struct DissolveBurst: Identifiable, Equatable {
    let id = UUID()
    var rowID: WorkoutSet.ID
}

struct DuplicateBurst: Identifiable, Equatable {
    let id = UUID()
    var rowID: WorkoutSet.ID
}

struct DuplicateRippleBurst: Identifiable, Equatable {
    let id = UUID()
    var rowID: WorkoutSet.ID
}

struct SuggestionBurst: Identifiable, Equatable {
    let id = UUID()
    var isReject: Bool
}

struct SuggestionShowBurst: Identifiable, Equatable {
    let id = UUID()
}
