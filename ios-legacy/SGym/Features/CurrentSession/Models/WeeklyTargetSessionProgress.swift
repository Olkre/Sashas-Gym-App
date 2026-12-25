import Foundation

enum WeeklyTargetSessionProgress {
    struct ProgressItem: Identifiable {
        let base: WeeklyTargetItem
        let sessionSets: Int

        var id: String { base.id }
        var name: String { base.name }
        var completedSets: Int { base.currentSets }
        var targetSets: Int { base.targetSets }
        var totalSets: Int { base.currentSets + sessionSets }
        var lastTrainedAt: Double? { base.lastTrainedAt }

        var lastTrainedDate: Date? {
            lastTrainedAt.map { Date(timeIntervalSince1970: $0 / 1_000) }
        }
    }

    static func sessionSetCounts(
        in workoutExercises: [WorkoutExercise]
    ) -> [String: (name: String, sets: Int)] {
        var result: [String: (name: String, sets: Int)] = [:]

        for workoutExercise in workoutExercises {
            let setCount = workoutExercise.meaningfulSets.count
            guard setCount > 0 else { continue }

            for categoryName in weeklyTargetCategories(for: workoutExercise.exercise) {
                let key = normalized(categoryName)
                let existing = result[key]
                result[key] = (
                    name: existing?.name ?? categoryName,
                    sets: (existing?.sets ?? 0) + setCount
                )
            }
        }

        return result
    }

    static func sessionSetCountsByCategoryName(
        in workoutExercises: [WorkoutExercise]
    ) -> [String: Int] {
        sessionSetCounts(in: workoutExercises).mapValues(\.sets)
    }

    static func sessionSetCounts(
        sessionCards: [AppCardItem],
        sessionStore: WorkoutSessionStore,
        exercisesByID: [String: Exercise]
    ) -> [String: Int] {
        var result: [String: Int] = [:]

        for card in sessionCards {
            guard let exerciseID = card.exerciseID,
                  let exercise = exercisesByID[exerciseID] else {
                continue
            }

            let meaningfulCount = sessionStore.currentWorkoutSets(for: card).filter {
                exercise.usesTimedMetrics ? $0.hasMeaningfulTimedMetrics : $0.hasMeaningfulStrengthMetrics
            }.count
            guard meaningfulCount > 0 else { continue }

            for categoryName in weeklyTargetCategories(for: exercise) {
                let key = normalized(categoryName)
                result[key, default: 0] += meaningfulCount
            }
        }

        return result
    }

    static func progressItems(
        base targets: [WeeklyTargetItem],
        sessionCountsByCategory: [String: Int]
    ) -> [ProgressItem] {
        guard !targets.isEmpty else { return [] }

        var categorySessionTotal = 0
        let categoryItems = targets
            .filter { $0.id != "all" }
            .map { target -> ProgressItem in
                let sessionSets = sessionCountsByCategory[normalized(target.name)] ?? 0
                categorySessionTotal += sessionSets
                return ProgressItem(base: target, sessionSets: sessionSets)
            }

        let allItem = targets.first(where: { $0.id == "all" }).map { target in
            ProgressItem(base: target, sessionSets: categorySessionTotal)
        }

        return categoryItems + (allItem.map { [$0] } ?? [])
    }

    static func mergedWeeklyTargetItems(
        base targets: [WeeklyTargetItem],
        sessionCountsByCategory: [String: Int]
    ) -> [WeeklyTargetItem] {
        progressItems(base: targets, sessionCountsByCategory: sessionCountsByCategory)
            .map { item in
                WeeklyTargetItem(
                    id: item.id,
                    name: item.name,
                    currentSets: item.totalSets,
                    targetSets: item.targetSets,
                    lastTrainedAt: item.lastTrainedAt
                )
            }
    }

    private static func weeklyTargetCategories(for exercise: Exercise) -> [String] {
        // Match Home Screen weekly targets: credit only the primary/targeted muscle
        // category (highest activation), not secondary muscles like forearms on curls.
        if let primary = exercise.primaryMuscleCategoryName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !primary.isEmpty {
            return [primary]
        }

        var seenCategories = Set<String>()
        return exercise.categories.compactMap { rawName in
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = normalized(name)
            guard !name.isEmpty, seenCategories.insert(key).inserted else { return nil }
            return name
        }
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
