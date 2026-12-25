import XCTest
@testable import FastGym

@MainActor
final class ExerciseRemovalTests: XCTestCase {
    private func exercise(_ id: String) throws -> SessionExercise {
        let data = try JSONSerialization.data(withJSONObject: [
            "_id": id, "exerciseId": "curl", "exerciseName": "Curl", "exerciseType": "machine", "order": 0,
            "sets": [["_id": "logged", "order": 0, "metrics": ["kind": "strength", "reps": 10, "weightLb": 50]]],
        ])
        return try JSONDecoder().decode(SessionExercise.self, from: data)
    }

    func testUndoPreservesOriginalExerciseAndLoggedSetsWithoutWriting() async throws {
        var writes: [String] = []
        let removal = ExerciseRemoval(delay: 0.02) { writes.append($0) }
        let original = try exercise("one")
        removal.schedule(original)
        XCTAssertEqual(removal.hiddenIDs, ["one"])
        XCTAssertTrue(writes.isEmpty)
        XCTAssertEqual(removal.undo(), original)
        XCTAssertTrue(removal.hiddenIDs.isEmpty)
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(writes.isEmpty, "The canceled deadline must never delete an undone exercise")
    }

    func testExpiryCommitsExactlyOnce() async throws {
        var writes: [String] = []
        let completed = expectation(description: "Deletion completed")
        let removal = ExerciseRemoval(delay: 0.02) { writes.append($0) }
        removal.onCompletion = { error in
            XCTAssertNil(error)
            completed.fulfill()
        }
        removal.schedule(try exercise("one"))
        XCTAssertTrue(writes.isEmpty)
        await fulfillment(of: [completed], timeout: 1)
        removal.commit()
        XCTAssertEqual(writes, ["one"])
        XCTAssertTrue(removal.hiddenIDs.isEmpty)
    }

    func testSecondRemovalCommitsFirstAndUndoRestoresOnlySecond() async throws {
        var writes: [String] = []
        let removal = ExerciseRemoval(delay: 10) { writes.append($0) }
        removal.schedule(try exercise("one"))
        removal.schedule(try exercise("two"))
        XCTAssertEqual(removal.hiddenIDs, ["one", "two"])
        XCTAssertEqual(removal.undo()?.id, "two")
        let succeeded = await removal.flush()
        XCTAssertTrue(succeeded)
        XCTAssertEqual(writes, ["one"])
    }

    func testFlushWaitsForServerAndFailureRestoresVisibility() async throws {
        enum Failure: Error { case offline }
        var finishedWrite = false
        var reportedFailure = false
        let removal = ExerciseRemoval(delay: 10) { _ in
            try await Task.sleep(for: .milliseconds(20))
            finishedWrite = true
            throw Failure.offline
        }
        removal.onCompletion = { error in reportedFailure = error != nil }
        removal.schedule(try exercise("one"))
        let succeeded = await removal.flush()
        XCTAssertFalse(succeeded, "End Session must stop when its pending removal fails")
        XCTAssertTrue(finishedWrite)
        XCTAssertTrue(reportedFailure)
        XCTAssertTrue(removal.hiddenIDs.isEmpty)
    }

    func testRepeatedCommitWhileWritingDoesNotSendDuplicateDeletion() async throws {
        var count = 0
        let removal = ExerciseRemoval(delay: 10) { _ in
            count += 1
            try await Task.sleep(for: .milliseconds(20))
        }
        removal.schedule(try exercise("one"))
        removal.commit()
        removal.commit()
        XCTAssertNil(removal.undo(), "A deletion already sent to the server cannot be undone")
        let succeeded = await removal.flush()
        XCTAssertTrue(succeeded)
        XCTAssertEqual(count, 1)
    }
}
