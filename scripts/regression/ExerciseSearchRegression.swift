import Foundation

@main
struct ExerciseSearchRegression {
    static func main() {
        let cases: [(candidate: String, query: String, expected: Bool)] = [
            ("Triceps Overhead Extensions", "tricep extensions", true),
            ("Triceps Overhead Extensions", "tricwp extensions", true),
            ("Triceps Overhead Extensions", "tricpe extensions", true),
            ("Triceps Overhead Extensions", "triceos extensons", true),
            ("Triceps Overhead Extensions", "extensions tricep", true),
            ("Triceps Overhead Extensions", "tricep ext", true),
            ("Triceps Overhead Extensions", "head ext", true),
            ("Triceps Overhead Extensions", "triceps overhead", true),
            ("Pull-Up", "pullup", true),
            ("Barbell Row", "roq", true),
            ("Triceps Overhead Extensions", "", true),
            ("Biceps Curls", "tricep extensions", false),
            ("Leg Extensions", "tricep extensions", false),
            ("Biceps Overhead Extensions", "tricwp extensions", false),
            ("A Bench Press", "anything bench", false),
            ("Lat Pulldown", "ab", false),
        ]

        var failures = 0
        for testCase in cases {
            let prepared = ExerciseSearchMatcher.matches(
                ExerciseSearchMatcher.PreparedText(testCase.candidate),
                query: ExerciseSearchMatcher.PreparedText(testCase.query)
            )
            precondition(prepared == testCase.expected, "Prepared search changed fuzzy matching")
            let actual = ExerciseSearchMatcher.matches(testCase.candidate, query: testCase.query)
            if actual != testCase.expected {
                failures += 1
                print("FAIL: \(String(reflecting: testCase.query)) in \(String(reflecting: testCase.candidate)); expected \(testCase.expected), got \(actual)")
            }
        }

        let highlightCases: [(String, String, [String])] = [
            ("Bench Press", " BENCH ", ["Bench"]),
            ("Press and Press", "press", ["Press", "Press"]),
            ("Triceps Overhead Extensions", "tricep ext", ["Tricep", "Ext"]),
            ("Triceps Overhead Extensions", "tricwp extensions", ["Triceps", "Extensions"]),
            ("Développé", "developpe", ["Développé"]),
            ("Pull-Up", "pullup", ["Pull-Up"]),
            ("Bench Press", "", []),
            ("Bench Press", "squat", [])
        ]
        for (candidate, query, expected) in highlightCases {
            let actual = ExerciseSearchMatcher.highlightedRanges(in: candidate, query: query)
                .map { String(candidate[$0]) }
            if actual != expected {
                failures += 1
                print("FAIL: highlights for \(query): expected \(expected), got \(actual)")
            }
        }

        let completions = ExerciseSearchMatcher.suggestedTerms(
            for: "tric",
            candidates: ["Triceps", "Dumbbell", "Tricep", "Press"]
        )
        if completions.first != "Tricep" {
            failures += 1
            print("FAIL: expected Tricep to be the first completion for tric, got \(completions)")
        }

        guard failures == 0 else {
            exit(1)
        }

        print("Exercise search regression passed (\(cases.count) cases).")
    }
}
