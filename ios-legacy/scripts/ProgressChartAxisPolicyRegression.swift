import Foundation

// MARK: - Regression Test Models

struct MockExerciseProgressSet: Equatable {
    let id: String
    let reps: Int
    let weight: Double

    init(reps: Int, weight: Double, id: String = UUID().uuidString) {
        self.id = id
        self.reps = reps
        self.weight = weight
    }
}

struct MockExerciseProgressSession {
    let sessionID: String
    let dateValue: Date?
    let sets: [MockExerciseProgressSet]

    init(dateValue: Date?, sets: [MockExerciseProgressSet], id: String = UUID().uuidString) {
        self.sessionID = id
        self.dateValue = dateValue
        self.sets = sets
    }
}

enum MockProgressChartAxisMode: String, CaseIterable {
    case reps
    case weight

    static func preferredDefault(
        repHistory: [MockExerciseProgressSession],
        currentSessionSets: [MockExerciseProgressSet] = [],
        usesTimedMetrics: Bool = false
    ) -> MockProgressChartAxisMode {
        if usesTimedMetrics {
            return .reps
        }

        // Collect all logged sets in reverse chronological order (newest first).
        var recentSets: [MockExerciseProgressSet] = []
        recentSets.append(contentsOf: currentSessionSets.reversed())

        let sortedSessions = repHistory.sorted { s1, s2 in
            guard let d1 = s1.dateValue, let d2 = s2.dateValue else {
                return false
            }
            return d1 > d2
        }
        for session in sortedSessions {
            recentSets.append(contentsOf: session.sets.reversed())
        }

        let validSets = recentSets.filter { $0.reps > 0 || $0.weight > 0 }
        let sampleSets = Array(validSets.prefix(5))
        guard !sampleSets.isEmpty else {
            return .weight
        }

        let zeroWeightRepsCount = sampleSets.filter { $0.weight <= 0 && $0.reps > 0 }.count
        let isMostlyZeroWeightReps = zeroWeightRepsCount * 2 > sampleSets.count
        return isMostlyZeroWeightReps ? .reps : .weight
    }
}

@main
struct ProgressChartAxisPolicyRegression {
    static func main() {
        testAllFiveZeroWeightSetsSwitchesToReps()
        testOldWeightedHistoryDoesNotOverrideRecentZeroWeight()
        testThreeOutOfFiveZeroWeightSwitchesToReps()
        testTwoOutOfFiveZeroWeightStaysWeight()
        testSingleZeroWeightCurrentSetSwitchesToReps()
        testAllWeightedSetsDefaultsToWeight()
        testEmptyHistoryDefaultsToWeight()
        testTimedActivityDefaultsToReps()
        testSourceCodeInvariants()

        print("PASS: ProgressChartAxisPolicyRegression passed successfully.")
    }

    private static func testAllFiveZeroWeightSetsSwitchesToReps() {
        let now = Date()
        let s1 = MockExerciseProgressSession(
            dateValue: now.addingTimeInterval(-86400),
            sets: [
                MockExerciseProgressSet(reps: 10, weight: 0),
                MockExerciseProgressSet(reps: 8, weight: 0),
                MockExerciseProgressSet(reps: 5, weight: 0),
            ]
        )
        let s2 = MockExerciseProgressSession(
            dateValue: now.addingTimeInterval(-86400 * 3),
            sets: [
                MockExerciseProgressSet(reps: 10, weight: 0),
                MockExerciseProgressSet(reps: 8, weight: 0),
            ]
        )
        let current = [MockExerciseProgressSet(reps: 8, weight: 0)]

        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [s1, s2],
            currentSessionSets: current
        )
        expect(mode == .reps, "Last 5 sets all zero weight bodyweight pullups must switch to reps")
    }

    private static func testOldWeightedHistoryDoesNotOverrideRecentZeroWeight() {
        let now = Date()
        // 10 sets of weighted pull-ups in the past
        let oldSession = MockExerciseProgressSession(
            dateValue: now.addingTimeInterval(-86400 * 30),
            sets: (0..<10).map { _ in MockExerciseProgressSet(reps: 5, weight: 50) }
        )
        // Recent sessions are zero weight bodyweight
        let recentSession = MockExerciseProgressSession(
            dateValue: now.addingTimeInterval(-86400),
            sets: [
                MockExerciseProgressSet(reps: 10, weight: 0),
                MockExerciseProgressSet(reps: 8, weight: 0),
                MockExerciseProgressSet(reps: 8, weight: 0),
                MockExerciseProgressSet(reps: 6, weight: 0),
            ]
        )
        let current = [MockExerciseProgressSet(reps: 8, weight: 0)]

        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [recentSession, oldSession],
            currentSessionSets: current
        )
        expect(mode == .reps, "Old weighted sets must not override recent 5 zero-weight sets")
    }

    private static func testThreeOutOfFiveZeroWeightSwitchesToReps() {
        let now = Date()
        let session = MockExerciseProgressSession(
            dateValue: now.addingTimeInterval(-86400),
            sets: [
                MockExerciseProgressSet(reps: 8, weight: 25), // set 0
                MockExerciseProgressSet(reps: 8, weight: 25), // set 1
                MockExerciseProgressSet(reps: 8, weight: 0),  // set 2
            ]
        )
        let current = [
            MockExerciseProgressSet(reps: 10, weight: 0),
            MockExerciseProgressSet(reps: 10, weight: 0),
        ]
        // 5 most recent sets: current[1] (0), current[0] (0), session set 2 (0), session set 1 (25), session set 0 (25)
        // 3 of 5 are zero weight -> mostly zero weight
        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [session],
            currentSessionSets: current
        )
        expect(mode == .reps, "3 out of 5 zero-weight sets is a majority and must switch to reps")
    }

    private static func testTwoOutOfFiveZeroWeightStaysWeight() {
        let now = Date()
        let session = MockExerciseProgressSession(
            dateValue: now.addingTimeInterval(-86400),
            sets: [
                MockExerciseProgressSet(reps: 8, weight: 25),
                MockExerciseProgressSet(reps: 8, weight: 25),
                MockExerciseProgressSet(reps: 8, weight: 25),
            ]
        )
        let current = [
            MockExerciseProgressSet(reps: 10, weight: 0),
            MockExerciseProgressSet(reps: 10, weight: 0),
        ]
        // 2 of 5 are zero weight -> not majority
        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [session],
            currentSessionSets: current
        )
        expect(mode == .weight, "2 out of 5 zero-weight sets is not a majority and must stay weight")
    }

    private static func testSingleZeroWeightCurrentSetSwitchesToReps() {
        let current = [MockExerciseProgressSet(reps: 8, weight: 0)]
        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [],
            currentSessionSets: current
        )
        expect(mode == .reps, "1 single zero-weight logged set must default to reps")
    }

    private static func testAllWeightedSetsDefaultsToWeight() {
        let current = [
            MockExerciseProgressSet(reps: 5, weight: 135),
            MockExerciseProgressSet(reps: 5, weight: 185),
            MockExerciseProgressSet(reps: 5, weight: 225),
        ]
        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [],
            currentSessionSets: current
        )
        expect(mode == .weight, "Bench press with weighted sets must default to weight")
    }

    private static func testEmptyHistoryDefaultsToWeight() {
        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [],
            currentSessionSets: []
        )
        expect(mode == .weight, "No sets logged must default to weight")
    }

    private static func testTimedActivityDefaultsToReps() {
        let current = [MockExerciseProgressSet(reps: 60, weight: 50)]
        let mode = MockProgressChartAxisMode.preferredDefault(
            repHistory: [],
            currentSessionSets: current,
            usesTimedMetrics: true
        )
        expect(mode == .reps, "Timed metrics must default to reps/time")
    }

    private static func testSourceCodeInvariants() {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let pickerURL = repoRoot.appendingPathComponent("SGym/Components/ProgressChart/ProgressChartAxisPicker.swift")
        guard let source = try? String(contentsOf: pickerURL, encoding: .utf8) else {
            expect(false, "Could not read ProgressChartAxisPicker.swift")
            return
        }

        expect(source.contains("prefix(5)"), "ProgressChartAxisPicker must inspect the last 5 sets")
        expect(source.contains("zeroWeightRepsCount"), "ProgressChartAxisPicker must count zero-weight reps sets")
        expect(source.contains("isMostlyZeroWeightReps"), "ProgressChartAxisPicker must evaluate majority")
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
