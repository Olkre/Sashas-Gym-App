import XCTest
@testable import FastGym

final class SetSuggestionTests: XCTestCase {
    func testRecentWeightAveragesMatchingSetPositionAcrossSixWorkouts() {
        let sessions = [
            session(day: 7, sets: [(70, 10), (100, 12)]),
            session(day: 6, sets: [(80, 10)]),
            session(day: 5, sets: [(60, 10), (110, 8)]),
        ] + (2...4).reversed().map { session(day: $0, sets: [(70, 10)]) }
          + [session(day: 1, sets: [(200, 10), (200, 10), (200, 10)])]
        XCTAssertEqual(SetSuggestions.recentWeight(at: 0, sessions: sessions), 70)
        XCTAssertEqual(SetSuggestions.recentWeight(at: 1, sessions: sessions), 105)
        XCTAssertNil(SetSuggestions.recentWeight(at: 2, sessions: sessions))
    }

    func testRepeatedWarmupLadderIsSuggestedFromTheNewestMatchingSession() {
        let sessions = [
            session(day: 3, sets: [(135, 8), (145, 5), (165, 3), (185, 5), (185, 5)]),
            session(day: 2, sets: [(135, 10), (145, 5), (165, 3), (185, 4)]),
            session(day: 1, sets: [(135, 8), (145, 5), (165, 4), (185, 5)]),
        ]
        let suggested = SetSuggestions.suggest(sessions: sessions)
        XCTAssertEqual(suggested.map(\.role), [.warmup, .warmup, .warmup, .working, .working])
        XCTAssertEqual(suggested.map(\.weight), [135, 145, 165, 185, 185])
        XCTAssertEqual(suggested.map(\.reps), [8, 5, 3, 5, 5])
    }

    func testOddLatestSessionFallsBackToTheRepeatedPattern() {
        let sessions = [
            session(day: 3, sets: [(155, 5), (205, 3)]),
            session(day: 2, sets: [(135, 8), (145, 5), (185, 5)]),
            session(day: 1, sets: [(135, 8), (145, 5), (185, 4)]),
        ]
        let suggested = SetSuggestions.suggest(sessions: sessions)
        XCTAssertEqual(suggested.map(\.weight), [135, 145, 185])
        XCTAssertEqual(suggested.map(\.role), [.warmup, .warmup, .working])
    }

    func testUsualSetCountIsTheLowerMedianOfTheLastFiveSessions() {
        XCTAssertNil(SetSuggestions.usualSetCount(sessions: []))
        let twoSets = (1...4).map { session(day: $0, sets: [(155, 7), (125, 8)]) }
        XCTAssertEqual(SetSuggestions.usualSetCount(sessions: twoSets), 2)
        let mixed = [
            session(day: 6, sets: [(100, 5), (100, 5), (100, 5), (100, 5)]),
            session(day: 5, sets: [(100, 5), (100, 5), (100, 5)]),
            session(day: 4, sets: [(100, 5), (100, 5)]),
            session(day: 3, sets: [(100, 5), (100, 5), (100, 5)]),
            session(day: 2, sets: [(100, 5), (100, 5)]),
            // Older than the last five; ignored.
            session(day: 1, sets: [(100, 5)]),
        ]
        XCTAssertEqual(SetSuggestions.usualSetCount(sessions: mixed), 3)
    }

    func testSingleSessionUsesThatLadder() {
        let suggested = SetSuggestions.suggest(sessions: [
            session(day: 1, sets: [(95, 10), (135, 5)]),
        ])
        XCTAssertEqual(suggested.map(\.role), [.warmup, .working])
        XCTAssertEqual(suggested.map(\.weight), [95, 135])
        XCTAssertEqual(suggested.map(\.reps), [10, 5])
    }

    func testChartMarksWarmupsAndKeepsTheNewestSessionOnTheRight() {
        let chart = SetSuggestions.chart(sessions: [
            session(day: 2, sets: [(135, 8), (185, 5)]),
            session(day: 1, sets: [(135, 8), (185, 5)]),
        ], now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(chart.columns.count, 2)
        XCTAssertEqual(chart.columns.last?.bars.map(\.isWarmup), [true, false])
        XCTAssertEqual(chart.unit, "lb")
        XCTAssertEqual(chart.lastSummary, "8 @ 135 lb, then 5 @ 185 lb")
    }

    func testNextIndexAdvancesToPreviousSessionsSecondSetAfterHeavierWarmup() {
        // Calf extension: plan still starts at an older 260 warm-up, but the athlete
        // already logged 280. Offer last time's second set (415), not another 260.
        let plan = SetSuggestions.suggest(sessions: [
            session(day: 2, sets: [(260, 12), (415, 10)]),
            session(day: 1, sets: [(260, 12), (415, 10)]),
        ])
        XCTAssertEqual(plan.map(\.weight), [260, 415])

        let logged = [HistorySet(kind: "strength", reps: 12, weight: 280)]
        let next = SetSuggestions.nextIndex(in: plan, logged: logged)
        XCTAssertEqual(next, 1)
        XCTAssertEqual(plan[next!].weight, 415)
        XCTAssertEqual(plan[next!].reps, 10)
    }

    func testNextIndexFollowsMatchedPrefixAndSkipAhead() {
        let plan = [
            SuggestedSet(role: .warmup, kind: "strength", reps: 12, weight: 280),
            SuggestedSet(role: .working, kind: "strength", reps: 10, weight: 415),
        ]
        XCTAssertEqual(
            SetSuggestions.nextIndex(in: plan, logged: [HistorySet(kind: "strength", reps: 12, weight: 280)]),
            1
        )
        // Jumped straight to the working weight.
        XCTAssertNil(
            SetSuggestions.nextIndex(in: plan, logged: [HistorySet(kind: "strength", reps: 10, weight: 415)])
        )
    }

    func testSessionDocumentDecodesTheLiveWorkoutShape() throws {
        let json = """
        {
          "_id": "session",
          "startedAt": 1700000000000,
          "exercises": [{
            "_id": "row",
            "exerciseId": "bench",
            "exerciseName": "Barbell Bench Press",
            "exerciseType": "barbell",
            "order": 2,
            "sets": [{
              "_id": "set",
              "order": 1,
              "metrics": {"kind": "strength", "reps": 0, "weightLb": 0}
            }]
          }]
        }
        """.data(using: .utf8)!
        let session = try JSONDecoder().decode(WorkoutSession.self, from: json)
        XCTAssertEqual(session.id, "session")
        XCTAssertEqual(session.exercises.first?.name, "Barbell Bench Press")
        XCTAssertEqual(session.exercises.first?.loggedSets.count, 0)
    }

    private func session(day: Int, sets: [(Double, Double)]) -> HistorySession {
        HistorySession(
            date: Date(timeIntervalSince1970: Double(day) * 86_400),
            sets: sets.map { HistorySet(kind: "strength", reps: $0.1, weight: $0.0) }
        )
    }
}
