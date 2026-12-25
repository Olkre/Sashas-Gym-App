import XCTest
@testable import FastGym

/// Features ported from SGym: personal records, the workout summary, set
/// notes, the session photo, start time and "Others are doing".
final class SGymParityTests: XCTestCase {
    private func history(_ sets: [(Double, Double)]) -> [HistorySession] {
        [HistorySession(date: Date(timeIntervalSince1970: 0), sets: sets.map { HistorySet(kind: "strength", reps: $0.1, weight: $0.0) })]
    }

    private func decodeSession(_ object: [String: Any]) throws -> WorkoutSession {
        try JSONDecoder().decode(WorkoutSession.self, from: JSONSerialization.data(withJSONObject: object))
    }

    // MARK: Personal records

    func testHeavierWeightIsCelebratedOnceThenUpdated() {
        var records = PersonalRecords(history: history([(100, 8), (90, 10)]))
        XCTAssertEqual(records.evaluate(setId: "a", weight: 95, reps: 8)?.feedback, PersonalRecords.Feedback.none)
        let first = records.evaluate(setId: "a", weight: 105, reps: 5)
        XCTAssertEqual(first?.feedback, .celebrate)
        XCTAssertEqual(first?.message, "105 lb · Previous best: 100 lb")
        XCTAssertEqual(records.evaluate(setId: "a", weight: 110, reps: 5)?.feedback, .update, "Still a record, no second burst")
        XCTAssertEqual(records.evaluate(setId: "a", weight: 80, reps: 5)?.feedback, PersonalRecords.Feedback.none)
        XCTAssertEqual(records.evaluate(setId: "a", weight: 105, reps: 5)?.feedback, .celebrate, "Crossing again celebrates again")
    }

    func testMoreRepsAtAWeightIsARecord() {
        var records = PersonalRecords(history: history([(100, 8), (90, 10)]))
        XCTAssertEqual(records.evaluate(setId: "a", weight: 100, reps: 8)?.feedback, PersonalRecords.Feedback.none)
        let result = records.evaluate(setId: "a", weight: 100, reps: 9)
        XCTAssertEqual(result?.feedback, .celebrate)
        XCTAssertEqual(result?.message, "9 reps · Previous best: 8 reps")
    }

    func testIsRecordFollowsTheSetsLatestValues() {
        var records = PersonalRecords(history: history([(100, 8)]))
        XCTAssertFalse(records.isRecord("a"))
        _ = records.evaluate(setId: "a", weight: 105, reps: 5)
        XCTAssertTrue(records.isRecord("a"))
        _ = records.evaluate(setId: "a", weight: 90, reps: 5)
        XCTAssertFalse(records.isRecord("a"), "Editing below the record clears the trophy")
        _ = records.evaluate(setId: "a", weight: 100, reps: 9)
        XCTAssertTrue(records.isRecord("a"))
        records.forget("a")
        XCTAssertFalse(records.isRecord("a"))
    }

    func testRecordRowShowsTrophyOnlyForLoggedSets() {
        let row = SetRowView(setId: "a", set: HistorySet(kind: "strength", reps: 5, weight: 105), number: 1)
        row.setRecord(true, animated: false)
        XCTAssertTrue(row.isRecord)
        let suggested = SetRowView(setId: "s", set: HistorySet(kind: "strength", reps: 5, weight: 105), number: 1, suggested: true)
        suggested.setRecord(true, animated: false)
        XCTAssertFalse(suggested.isRecord, "Suggestions aren't logged yet, so they never show a trophy")
    }

    func testNoHistoryMeansNoRecords() {
        var records = PersonalRecords(history: [])
        XCTAssertFalse(records.hasBenchmark)
        XCTAssertNil(records.evaluate(setId: "a", weight: 300, reps: 1))
    }

    func testBestRepsCountsHeavierWeightsAndInterpolates() {
        let performances: [(weight: Double, reps: Int)] = [(100, 6), (80, 12)]
        XCTAssertEqual(PersonalRecords.bestReps(at: 100, performances: performances), 6)
        XCTAssertEqual(PersonalRecords.bestReps(at: 90, performances: performances), 9)
        XCTAssertEqual(PersonalRecords.bestReps(at: 70, performances: performances), 12, "The best set at any heavier weight is a floor")
        XCTAssertNil(PersonalRecords.bestReps(at: 0, performances: performances))
    }

    // MARK: Summary

    func testSummaryCountsLoggedSetsAndVolume() throws {
        let bench = CatalogExercise(
            id: "bench", name: "Bench Press", exerciseType: "barbell", categories: ["Chest"],
            activations: [.init(muscleName: "Lower Chest", percent: 100)], isArchived: false
        )
        let session = try decodeSession([
            "_id": "s", "startedAt": 1_000_000,
            "exercises": [
                ["_id": "e1", "exerciseId": "bench", "exerciseName": "Bench Press", "order": 0, "sets": [
                    ["_id": "1", "order": 1, "metrics": ["kind": "strength", "reps": 10, "weightLb": 100]],
                    ["_id": "2", "order": 2, "metrics": ["kind": "strength", "reps": 5, "weightLb": 120]],
                    ["_id": "3", "order": 3, "metrics": ["kind": "strength", "reps": 0, "weightLb": 0]],
                ]],
                ["_id": "e2", "exerciseId": "curl", "exerciseName": "Curl", "order": 1, "sets": []],
            ],
        ])
        let summary = SessionSummary(
            session: session, catalog: [bench], personalRecordNames: ["Bench Press", "Curl"],
            endedAt: Date(timeIntervalSince1970: 1_000 + 65 * 60)
        )
        XCTAssertEqual(summary.title, "Bench Press")
        XCTAssertEqual(summary.exerciseCount, 1, "Exercises without logged sets don't count")
        XCTAssertEqual(summary.setCount, 2, "The empty draft set doesn't count")
        XCTAssertEqual(summary.volume, 1600)
        XCTAssertEqual(summary.volumeText, "1.6k")
        XCTAssertEqual(summary.durationText, "1h 5m")
        XCTAssertEqual(summary.personalRecordNames, ["Bench Press"])
        XCTAssertEqual(summary.categoryCounts.map(\.name), ["Chest"])
    }

    // MARK: Session fields

    func testSessionDecodesNotesAndPhotoAndTheyChangeTheFingerprint() throws {
        let base: [String: Any] = [
            "_id": "s", "startedAt": 1,
            "exercises": [["_id": "e", "exerciseId": "x", "order": 0, "sets": [
                ["_id": "1", "order": 1, "metrics": ["kind": "strength", "reps": 5, "weightLb": 50]],
            ]]],
        ]
        let plain = try decodeSession(base)
        XCTAssertNil(plain.imageUrl)
        XCTAssertNil(plain.exercises[0].sets[0].notes)

        var noted = base
        noted["imageUrl"] = "https://example.com/p.jpg"
        noted["exercises"] = [["_id": "e", "exerciseId": "x", "order": 0, "sets": [
            ["_id": "1", "order": 1, "notes": "Slow negatives", "metrics": ["kind": "strength", "reps": 5, "weightLb": 50]],
        ]]]
        let decoded = try decodeSession(noted)
        XCTAssertEqual(decoded.imageUrl, "https://example.com/p.jpg")
        XCTAssertEqual(decoded.exercises[0].sets[0].notes, "Slow negatives")
        XCTAssertNotEqual(plain.fingerprint, decoded.fingerprint)

        var moved = base
        moved["startedAt"] = 2
        XCTAssertNotEqual(plain.fingerprint, try decodeSession(moved).fingerprint, "A new start time re-renders the clock")
    }

    func testShownNoteTrimsAndDropsBlanks() {
        XCTAssertNil(SetRowView.shownNote("   "))
        XCTAssertNil(SetRowView.shownNote(nil))
        XCTAssertEqual(SetRowView.shownNote("  grip wide \n"), "grip wide")
    }

    // MARK: Others are doing

    func testOthersLabel() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let one = try JSONDecoder().decode(OthersExercise.self, from: JSONSerialization.data(withJSONObject: [
            "id": "x", "name": "Squat", "lastStartedAt": (10_000 - 300) * 1000.0,
            "activeUserCount": 1, "representativeUserName": "Sasha K",
        ]))
        XCTAssertEqual(one.label(now: now), "Sasha · 5m ago")
        let many = try JSONDecoder().decode(OthersExercise.self, from: JSONSerialization.data(withJSONObject: [
            "id": "x", "name": "Squat", "lastStartedAt": 10_000 * 1000.0, "activeUserCount": 3,
        ]))
        XCTAssertEqual(many.label(now: now), "3 people · now")
        XCTAssertTrue(many.activeUsers.isEmpty)
    }

    func testOthersPeoplePhotos() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let row = try JSONDecoder().decode(OthersExercise.self, from: JSONSerialization.data(withJSONObject: [
            "id": "x", "name": "Squat", "lastStartedAt": (10_000 - 300) * 1000.0, "activeUserCount": 2,
            "activeUsers": [
                ["userId": "u1", "name": "Sasha K", "email": NSNull(), "imageUrl": "https://example.com/a.jpg"],
                ["userId": "u2", "name": "Max", "email": NSNull(), "imageUrl": NSNull()],
            ],
        ]))
        XCTAssertEqual(row.activeUsers.map(\.name), ["Sasha K", "Max"])
        XCTAssertEqual(row.activeUsers.map(\.imageUrl), ["https://example.com/a.jpg", nil])
        XCTAssertEqual(row.timeLabel(now: now), "5m ago")
    }

    // MARK: Create exercise

    func testTypeIsGuessedFromTheName() {
        XCTAssertEqual(CreateExerciseViewController.guessType(for: "Cable Fly"), "cable")
        XCTAssertEqual(CreateExerciseViewController.guessType(for: "Smith Machine Squat"), "smith")
        XCTAssertEqual(CreateExerciseViewController.guessType(for: "Side Plank"), "holds")
        XCTAssertEqual(CreateExerciseViewController.guessType(for: "Hammer Curl"), "dumbbell")
    }

    func testPhotoCompressorCapsTheLongestSide() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: {
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            return format
        }()).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
        }
        let data = try XCTUnwrap(SessionPhotoCompressor.jpegData(from: image))
        let decoded = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(decoded.size.width * decoded.scale, 1280)
        XCTAssertEqual(decoded.size.height * decoded.scale, 640)
    }
}
