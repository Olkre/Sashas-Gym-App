import Foundation

@main
struct PRPolicyRegression {
    static func main() {
        let previous = LiftPerformance(weight: 225, reps: 5)!
        let benchmark = PersonalRecordBenchmark(
            weight: previous.weight,
            reps: previous.reps,
            achievedAt: .distantPast
        )!

        expect(!LiftPerformance(weight: 224, reps: 100)!.isBetter(than: previous),
               "lower weight must not become a PR, even with more reps")
        expect(!LiftPerformance(weight: 225, reps: 5)!.isBetter(than: previous),
               "matching the previous PR must not become a new PR")
        expect(LiftPerformance(weight: 225, reps: 6)!.isBetter(than: previous),
               "reps must break a tied weight")
        expect(LiftPerformance(weight: 230, reps: 1)!.isBetter(than: previous),
               "a heavier completed lift must become a PR")
        expect(LiftPerformance(weight: 230, reps: 0) == nil,
               "an incomplete set must not become a PR")
        expect(benchmark.isPersonalRecord(weight: " 225 ", reps: " 6 "),
               "entered values must use the same policy after trimming")
        expect(!benchmark.isPersonalRecord(weight: "230", reps: ""),
               "a missing rep value must not trigger the UI or toast")

        print("PASS: weight-first PR ordering and incomplete-set handling")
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
