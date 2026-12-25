import Foundation

/// Focused policy checks for reps-at-weight trophies. Keep the algorithm body
/// in sync with `HistoricalSet.bestReps` in WorkoutRowsModels.swift; the Python
/// runner also asserts the production source still defines that entry point.
@main
struct BestRepsAtWeightRegression {
    static func main() {
        // Exact match only.
        expect(
            HistoricalSet.bestReps(
                at: 250,
                history: [HistoricalSet(weight: 250, reps: 2), HistoricalSet(weight: 250, reps: 1)]
            ) == 2,
            "exact weight must use the highest recorded reps"
        )

        // Heavier set with more reps is a floor at a lighter weight.
        expect(
            HistoricalSet.bestReps(
                at: 250,
                history: [
                    HistoricalSet(weight: 250, reps: 2),
                    HistoricalSet(weight: 260, reps: 5),
                ]
            ) == 5,
            "higher weight with higher reps must raise the best at the lighter load"
        )

        // Interpolation between lighter high-reps and heavier low-reps.
        // Midpoint of 240×8 and 260×2 at 250 → 5.
        expect(
            HistoricalSet.bestReps(
                at: 250,
                history: [
                    HistoricalSet(weight: 240, reps: 8),
                    HistoricalSet(weight: 260, reps: 2),
                ]
            ) == 5,
            "best reps should interpolate between surrounding weight milestones"
        )

        // Exact + heavier floor + interpolation: take the maximum.
        expect(
            HistoricalSet.bestReps(
                at: 250,
                history: [
                    HistoricalSet(weight: 240, reps: 8),
                    HistoricalSet(weight: 250, reps: 2),
                    HistoricalSet(weight: 260, reps: 2),
                ]
            ) == 5,
            "interpolated estimate must outrank a weaker exact match"
        )

        // Heavier floor alone when there is no exact or lighter milestone.
        expect(
            HistoricalSet.bestReps(
                at: 200,
                history: [HistoricalSet(weight: 225, reps: 6)]
            ) == 6,
            "a heavier set alone must still mark best reps at a lighter weight"
        )

        // Exact beat should still win over a weaker heavier floor.
        expect(
            HistoricalSet.bestReps(
                at: 225,
                history: [
                    HistoricalSet(weight: 225, reps: 10),
                    HistoricalSet(weight: 245, reps: 3),
                ]
            ) == 10,
            "exact best must not be reduced by a lower heavier set"
        )

        expect(
            HistoricalSet.bestReps(at: 250, history: []) == nil,
            "empty history has no best"
        )
        expect(
            HistoricalSet.bestReps(
                at: 0,
                history: [HistoricalSet(weight: 135, reps: 5)]
            ) == nil,
            "zero target weight has no best"
        )

        print("PASS: BestRepsAtWeightRegression exact, heavier floor, and interpolation")
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String
    ) {
        guard condition() else {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }
}
