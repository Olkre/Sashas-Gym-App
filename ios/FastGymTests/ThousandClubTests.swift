import XCTest
@testable import FastGym

final class ThousandClubTests: XCTestCase {
    func testEpleyMatchesHistoryChart() {
        XCTAssertEqual(ThousandClub.estimatedOneRepMax(weight: 200, reps: 1), 200)
        XCTAssertEqual(ThousandClub.estimatedOneRepMax(weight: 150, reps: 10), 200, accuracy: 0.001)
        XCTAssertEqual(ThousandClub.estimatedOneRepMax(weight: 0, reps: 10), 0)
    }

    func testBestEstimateMatchesExerciseChartNotVolumeSet() {
        // Production screenshot: volume-set picking chose 12×245 / 15×170 / 6×255
        // and undercut recorded. The exercise chart's 1RM axis picks max Epley.
        let squat: [(weight: Double, reps: Double)] = [(305, 8), (245, 12)]
        let bench: [(weight: Double, reps: Double)] = [(280, 1), (170, 15)]
        let deadlift: [(weight: Double, reps: Double)] = [(330, 1), (255, 6)]

        XCTAssertEqual(ThousandClub.bestEstimateSet(in: squat)?.weight, 305)
        XCTAssertEqual(ThousandClub.bestEstimateSet(in: squat)?.reps, 8)
        XCTAssertEqual(
            ThousandClub.estimatedOneRepMax(weight: 305, reps: 8),
            HistoryChartView.estimatedOneRepMax(HistorySet(kind: "strength", reps: 8, weight: 305)),
            accuracy: 0.0001
        )

        let squatEst = ThousandClub.estimatedMax(sets: squat, recordedWeight: 305)!
        XCTAssertEqual(squatEst.value, 305 * (1 + 8.0 / 30), accuracy: 0.001)
        XCTAssertGreaterThan(squatEst.value, 343) // old volume-set estimate

        let benchEst = ThousandClub.estimatedMax(sets: bench, recordedWeight: 280)!
        XCTAssertEqual(benchEst.value, 280)
        XCTAssertGreaterThan(benchEst.value, 255)

        let deadEst = ThousandClub.estimatedMax(sets: deadlift, recordedWeight: 330)!
        XCTAssertEqual(deadEst.value, 330)
        XCTAssertGreaterThan(deadEst.value, 306)
    }

    func testRecordedIsHeaviestBarWeight() {
        let withSingle: [(weight: Double, reps: Double)] = [(225, 5), (275, 1), (250, 3)]
        XCTAssertEqual(ThousandClub.recordedSet(in: withSingle)?.weight, 275)

        // A heavier double beats an older, lighter single (330 × 1 then 345 × 2).
        let heavierDouble: [(weight: Double, reps: Double)] = [(330, 1), (325, 1), (345, 2)]
        XCTAssertEqual(ThousandClub.recordedSet(in: heavierDouble)?.weight, 345)
        XCTAssertEqual(ThousandClub.recordedSet(in: heavierDouble)?.reps, 2)

        let withoutSingle: [(weight: Double, reps: Double)] = [(225, 5), (250, 3)]
        XCTAssertEqual(ThousandClub.recordedSet(in: withoutSingle)?.weight, 250)
        XCTAssertEqual(ThousandClub.recordedSet(in: withoutSingle)?.reps, 3)
    }

    func testSummaryUsesEstimatedOrRecordedTotals() throws {
        let json = """
        {"goalLb":1000,"lifts":[
          {"lift":"squat","exerciseId":"s","exerciseName":"Squat","recordedLb":315,"recordedReps":1,"estimatedLb":350,"volumeWeightLb":275,"volumeReps":8},
          {"lift":"bench","exerciseId":"b","exerciseName":"Bench","recordedLb":225,"recordedReps":1,"estimatedLb":245,"volumeWeightLb":185,"volumeReps":10},
          {"lift":"deadlift","exerciseId":"d","exerciseName":"Deadlift","recordedLb":405,"recordedReps":1,"estimatedLb":430,"volumeWeightLb":365,"volumeReps":5}
        ],"recordedTotalLb":945,"estimatedTotalLb":1025}
        """.data(using: .utf8)!
        let summary = try JSONDecoder().decode(ThousandClubSummary.self, from: json)
        XCTAssertEqual(summary.total(estimated: false), 945)
        XCTAssertEqual(summary.total(estimated: true), 1025)
        XCTAssertEqual(summary.value(for: summary.lifts[1], estimated: true), 245)
        XCTAssertEqual(summary.lifts.map(\.title), ["Squat", "Bench", "Deadlift"])
    }

    func testRankingAllowsMissingNameAndExtraFieldsAndRejectsInvalidTotals() throws {
        let decoder = JSONDecoder()
        let valid = Data(#"{"userId":"athlete","name":null,"totalLb":900,"isSelf":true,"extra":null}"#.utf8)
        let row = try decoder.decode(ThousandClubRanking.self, from: valid)
        XCTAssertEqual(row.name, "Member")
        XCTAssertEqual(row.totalLb, 900)
        XCTAssertNil(row.squatLb)
        let withLifts = Data(#"{"userId":"athlete","totalLb":940,"isSelf":true,"squatLb":330,"benchLb":280,"deadliftLb":330}"#.utf8)
        let detailed = try decoder.decode(ThousandClubRanking.self, from: withLifts)
        XCTAssertEqual(detailed.squatLb, 330)
        XCTAssertEqual(detailed.benchLb, 280)
        XCTAssertEqual(detailed.deadliftLb, 330)
        let invalidOptional = Data(#"{"userId":"athlete","totalLb":940,"isSelf":true,"squatLb":"bad"}"#.utf8)
        XCTAssertNil(try decoder.decode(ThousandClubRanking.self, from: invalidOptional).squatLb)
        for value in ["null", "-1", "1e30", #""NaN""#] {
            let malformed = Data(#"{"userId":"athlete","name":"Athlete","totalLb":\#(value),"isSelf":true}"#.utf8)
            XCTAssertThrowsError(try decoder.decode(ThousandClubRanking.self, from: malformed))
        }
    }

    func testCompetitionRankingSortsAndSharesRanksForExactTies() throws {
        let json = Data(#"[{"userId":"c","name":"C","totalLb":665,"isSelf":false},{"userId":"a","name":"A","totalLb":940,"isSelf":true},{"userId":"b","name":"B","totalLb":940,"isSelf":false},{"userId":"d","name":"D","totalLb":529.1,"isSelf":false}]"#.utf8)
        let rows = try JSONDecoder().decode([ThousandClubRanking].self, from: json)
        let ranked = ThousandClub.ranked(rows)
        XCTAssertEqual(ranked.map(\.rank), [1, 1, 3, 4])
        XCTAssertEqual(ranked.map { $0.row.userId }, ["a", "b", "c", "d"])
    }

    func testHistorySkipsInvalidDatesAndLoadsAndKeepsOneValidPoint() {
        let date = Date(timeIntervalSince1970: 1000)
        let valid = HistorySet(kind: "strength", reps: 1, weight: 250)
        let invalid = HistorySet(kind: "strength", reps: 1, weight: .infinity)
        let invalidDate = Date(timeIntervalSince1970: .greatestFiniteMagnitude)
        let lift = [HistorySession(date: date, sets: [invalid, valid]),
                    HistorySession(date: invalidDate, sets: [HistorySet(kind: "strength", reps: 1, weight: 500)])]
        XCTAssertTrue(ThousandClub.totalHistory([lift, lift], estimated: false).isEmpty)
        let points = ThousandClub.totalHistory([lift, lift, lift], estimated: true)
        XCTAssertEqual(points.map(\.totalLb), [750])
        XCTAssertEqual(points.first?.liftsLb, [250, 250, 250])
    }

    func testApplyingLiveSessionRaisesSquatEstimateFromCurrentWorkout() throws {
        // Screenshot case: history best was 5×270 ≈ 315, live ladder includes 6×290 ≈ 348.
        let json = """
        {"goalLb":1000,"lifts":[
          {"lift":"squat","exerciseId":"squat","exerciseName":"Barbell Squat","recordedLb":270,"recordedReps":5,"estimatedLb":315,"volumeWeightLb":270,"volumeReps":5},
          {"lift":"bench","exerciseId":"bench","exerciseName":"Flat Bench Press","recordedLb":225,"recordedReps":8,"estimatedLb":285,"volumeWeightLb":225,"volumeReps":8},
          {"lift":"deadlift","exerciseId":"dead","exerciseName":"Deadlift","recordedLb":300,"recordedReps":5,"estimatedLb":350,"volumeWeightLb":300,"volumeReps":5}
        ],"recordedTotalLb":795,"estimatedTotalLb":950}
        """.data(using: .utf8)!
        let summary = try JSONDecoder().decode(ThousandClubSummary.self, from: json)

        let sessionJSON = """
        {"_id":"active","startedAt":0,"status":"active","exercises":[{
          "_id":"se","exerciseId":"squat","exerciseName":"Barbell Squat","exerciseType":"barbell","order":0,
          "sets":[
            {"_id":"a","order":0,"metrics":{"kind":"strength","reps":6,"weightLb":290}},
            {"_id":"b","order":1,"metrics":{"kind":"strength","reps":2,"weightLb":315}}
          ]
        }]}
        """.data(using: .utf8)!
        let session = try JSONDecoder().decode(WorkoutSession.self, from: sessionJSON)

        let merged = ThousandClub.applyingLiveSession(summary, session: session)
        let squat = merged.lifts.first { $0.lift == "squat" }!
        XCTAssertEqual(squat.volumeWeightLb, 290)
        XCTAssertEqual(squat.volumeReps, 6)
        XCTAssertEqual(squat.estimatedLb!, 290 * (1 + 6.0 / 30), accuracy: 0.05)
        XCTAssertEqual(merged.estimatedTotalLb!, (squat.estimatedLb ?? 0) + 285 + 350, accuracy: 0.05)
        XCTAssertGreaterThan(merged.estimatedTotalLb ?? 0, 950)
    }
}
