import Foundation

nonisolated enum ExerciseHistoryPreloadPlanner {
    struct Candidate {
        let id: String
        let category: String
        let recentSessionCount: Int
        let lastUsed: Date?
    }

    static func rankedIDs(candidates: [Candidate], currentExerciseIDs: [String], limit: Int = 20) -> [String] {
        let ranked = candidates.filter { $0.lastUsed != nil || $0.recentSessionCount > 0 }.sorted {
            if $0.recentSessionCount != $1.recentSessionCount { return $0.recentSessionCount > $1.recentSessionCount }
            if $0.lastUsed != $1.lastUsed { return ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
            return $0.id < $1.id
        }
        var groups: [String: [String]] = [:]
        var categoryOrder: [String] = []
        for exercise in ranked {
            if groups[exercise.category] == nil { categoryOrder.append(exercise.category) }
            if groups[exercise.category, default: []].count < 3 {
                groups[exercise.category, default: []].append(exercise.id)
            }
        }
        // Round-robin preserves muscle-group coverage when the global budget is reached.
        var result = currentExerciseIDs
        for slot in 0..<3 {
            for category in categoryOrder {
                if let group = groups[category], group.indices.contains(slot) { result.append(group[slot]) }
            }
        }
        var seen = Set<String>()
        return Array(result.filter { seen.insert($0).inserted }.prefix(max(0, limit)))
    }
}
