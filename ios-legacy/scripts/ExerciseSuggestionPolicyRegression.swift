import Foundation

@main
struct ExerciseSuggestionPolicyRegression {
    static func main() {
        testHistoricalSetSuggestions()
        testHistoricalSetsByRecencyFiltersToday()
        testSourceCodeInvariants()

        print("PASS: ExerciseSuggestionPolicyRegression passed successfully.")
    }

    private static func testHistoricalSetSuggestions() {
        // When there is no previous data, suggestion must be nil
        expect(
            MockHistoricalSet.suggestedSet(at: 0, history: []) == nil,
            "Empty history must produce nil suggestion"
        )
        expect(
            MockHistoricalSet.suggestedSet(at: 1, history: []) == nil,
            "Empty history must produce nil suggestion for subsequent sets"
        )

        // When history only has set 0, set 1 must NOT fall back to set 0 or any current session set
        let historySet0Only = [
            MockHistoricalSet(weight: 100, reps: 10, sessionIndex: 0, setIndex: 0)
        ]
        expect(
            MockHistoricalSet.suggestedSet(at: 0, history: historySet0Only) != nil,
            "Set 0 should have a suggestion when history exists for set 0"
        )
        expect(
            MockHistoricalSet.suggestedSet(at: 1, history: historySet0Only) == nil,
            "Set 1 must not produce a suggestion when no historical set 1 exists (never fallback to preceding set)"
        )
        expect(
            MockHistoricalSet.suggestedSet(at: 2, history: historySet0Only) == nil,
            "Set 2 must not produce a suggestion when no historical set 2 exists"
        )

        // When history has set 0 and set 1 from prior days, each position gets its own historical suggestion
        let historyMultiple = [
            MockHistoricalSet(weight: 100, reps: 10, sessionIndex: 0, setIndex: 0),
            MockHistoricalSet(weight: 120, reps: 8, sessionIndex: 0, setIndex: 1),
            MockHistoricalSet(weight: 105, reps: 10, sessionIndex: 1, setIndex: 0),
            MockHistoricalSet(weight: 125, reps: 8, sessionIndex: 1, setIndex: 1),
        ]
        let suggestionSet0 = MockHistoricalSet.suggestedSet(at: 0, history: historyMultiple)
        expect(suggestionSet0?.weight == "102.5" || suggestionSet0?.weight == "105" || suggestionSet0?.weight == "100",
               "Set 0 suggestion should be based on set 0 history")
        let suggestionSet1 = MockHistoricalSet.suggestedSet(at: 1, history: historyMultiple)
        expect(suggestionSet1?.weight == "122.5" || suggestionSet1?.weight == "125" || suggestionSet1?.weight == "120",
               "Set 1 suggestion should be based on set 1 history")
        expect(
            MockHistoricalSet.suggestedSet(at: 2, history: historyMultiple) == nil,
            "Set 2 must return nil because no set 2 exists in history"
        )
    }

    private static func testHistoricalSetsByRecencyFiltersToday() {
        let calendar = Calendar.current
        let today = Date()
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: today)!

        let formatter = ISO8601DateFormatter()
        let todayStr = formatter.string(from: today)
        let yesterdayStr = formatter.string(from: yesterday)
        let threeDaysAgoStr = formatter.string(from: threeDaysAgo)

        let sessions = [
            MockProgressSession(date: todayStr, sets: [MockProgressSet(weight: 25, reps: 10)]),
            MockProgressSession(date: yesterdayStr, sets: [MockProgressSet(weight: 20, reps: 12)]),
            MockProgressSession(date: threeDaysAgoStr, sets: [MockProgressSet(weight: 20, reps: 10)])
        ]

        let historical = sessions.historicalSetsByRecency
        expect(
            historical.allSatisfy { $0.weight != 25 },
            "historicalSetsByRecency must exclude today's session"
        )
        expect(
            historical.count == 2,
            "historicalSetsByRecency should only include the 2 prior sessions"
        )

        // If all sessions are from today (e.g. brand new exercise tested today)
        let onlyTodaySessions = [
            MockProgressSession(date: todayStr, sets: [MockProgressSet(weight: 25, reps: 10)])
        ]
        expect(
            onlyTodaySessions.historicalSetsByRecency.isEmpty,
            "Exercise used only today must yield empty historicalSets"
        )
    }

    private static func testSourceCodeInvariants() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

        // Invariant 1: WorkoutRowsContainer never uses fallback for suggestedSet and guards against empty history
        let containerPath = root.appendingPathComponent("ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift")
        guard let containerSrc = try? String(contentsOf: containerPath, encoding: .utf8) else {
            fail("Could not read WorkoutRowsContainer.swift")
            return
        }
        expect(
            containerSrc.contains("guard !updatedStorage.historicalSets.isEmpty else"),
            "WorkoutRowsContainer must guard against empty historicalSets in applyingPositionalSuggestion"
        )
        expect(
            !containerSrc.contains("fallback: completedSets.last"),
            "WorkoutRowsContainer must not pass completedSets.last as fallback"
        )

        // Invariant 2: WorkoutRowsEditableRow does not fallback to current session previous weight for suggestions
        let rowPath = root.appendingPathComponent("ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsEditableRow.swift")
        guard let rowSrc = try? String(contentsOf: rowPath, encoding: .utf8) else {
            fail("Could not read WorkoutRowsEditableRow.swift")
            return
        }
        expect(
            !rowSrc.contains("?? currentSessionPreviousWeight"),
            "WorkoutRowsEditableRow must not use currentSessionPreviousWeight in recentWeightSuggestion"
        )

        // Invariant 3: WorkoutHeroEffect does not use previous sets from current session for weight suggestions
        let heroPath = root.appendingPathComponent("ios-legacy/SGym/Other/Workout/WorkoutHeroEffect.swift")
        guard let heroSrc = try? String(contentsOf: heroPath, encoding: .utf8) else {
            fail("Could not read WorkoutHeroEffect.swift")
            return
        }
        expect(
            !heroSrc.contains("let anchorWeight = enteredWeight > 0 ? enteredWeight : previousWeight"),
            "WorkoutHeroEffect must not fall back to previousWeight in current workout"
        )
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else {
            fail(message)
            return
        }
    }

    private static func fail(_ message: String) {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

// MARK: - Standalone Test Doubles Matching SGym Models

private struct MockHistoricalSet: Equatable {
    let weight: Double
    let reps: Int
    let sessionIndex: Int
    let setIndex: Int

    static func suggestedSet(at setIndex: Int, history: [MockHistoricalSet]) -> (weight: String, reps: String)? {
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
            let formatted = weight.rounded() == weight ? String(Int(weight)) : String(weight)
            return (formatted, String(reps))
        }

        return nil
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
}

private struct MockProgressSet {
    let weight: Double
    let reps: Int
}

private struct MockProgressSession {
    let date: String
    let sets: [MockProgressSet]

    var dateValue: Date? {
        ISO8601DateFormatter().date(from: date)
    }
}

private extension Array where Element == MockProgressSession {
    var historicalSetsByRecency: [MockHistoricalSet] {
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
                MockHistoricalSet(
                    weight: set.weight,
                    reps: set.reps,
                    sessionIndex: sessionIndex,
                    setIndex: setIndex
                )
            }
        }
    }
}
