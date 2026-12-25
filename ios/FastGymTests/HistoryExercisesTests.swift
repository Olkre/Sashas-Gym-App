import XCTest
@testable import FastGym

final class HistoryExercisesTests: XCTestCase {
    private func workout(status: String?) throws -> WorkoutSession {
        let statusField = status.map { #""status":"\#($0)","# } ?? ""
        return try JSONDecoder().decode(WorkoutSession.self, from: Data("""
        {"_id":"workout",\(statusField)"startedAt":1000,"exercises":[
          {"_id":"bench-row","exerciseId":"bench","exerciseName":"Bench Press","exerciseType":"barbell","order":0,"sets":[
            {"_id":"set","order":0,"metrics":{"kind":"strength","reps":6,"weightLb":135}}]},
          {"_id":"row-row","exerciseId":"row","exerciseName":"T-bar Row","exerciseType":"barbell","order":1,"sets":[]},
          {"_id":"curl-row","exerciseId":"curl","exerciseName":"Hammer Curl","exerciseType":"dumbbell","order":2,"sets":[
            {"_id":"blank","order":0,"metrics":{"kind":"strength","reps":0,"weightLb":0}}]}
        ]}
        """.utf8))
    }

    func testFinishedWorkoutHidesExercisesWithoutLoggedSets() throws {
        let finished = try workout(status: "completed")
        XCTAssertEqual(finished.historyExercises.map(\.name), ["Bench Press"])
        XCTAssertEqual(finished.exercises.count, 3, "hidden, not deleted")
    }

    func testCachedWorkoutWithoutStatusIsTreatedAsFinished() throws {
        XCTAssertEqual(try workout(status: nil).historyExercises.map(\.name), ["Bench Press"])
    }

    func testLiveWorkoutKeepsPlannedExercises() throws {
        XCTAssertEqual(try workout(status: "active").historyExercises.map(\.name), ["Bench Press", "T-bar Row", "Hammer Curl"])
    }
}
