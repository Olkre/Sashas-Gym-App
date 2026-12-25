import XCTest
@testable import FastGym

final class StartDecisionTests: XCTestCase {
    private func context(
        hasWorkout: Bool = false,
        isLoading: Bool = false,
        failure: String? = nil,
        needsSignIn: Bool = false,
        journalUnreadable: Bool = false,
        unsynced: UnsyncedWork? = nil
    ) -> StartDecision.Context {
        .init(hasWorkout: hasWorkout, isLoading: isLoading, failure: failure, failureNeedsSignIn: needsSignIn,
              journalUnreadable: journalUnreadable, unsynced: unsynced)
    }
    private let stuck = UnsyncedWork(blockedID: UUID(), writeCount: 3, blockedTitle: "finishing a workout", error: "Server error", isOffline: false, isSyncing: false)

    func testReadyWithNothingPendingStartsInstantly() {
        XCTAssertEqual(StartDecision.make(context()), .start)
    }

    func testALiveWorkoutIsAlwaysContinued() {
        XCTAssertEqual(StartDecision.make(context(hasWorkout: true, failure: "Can't reach", unsynced: stuck)), .openWorkout)
    }

    func testEveryNonStartingStateTellsThePersonSomething() {
        XCTAssertEqual(StartDecision.make(context(isLoading: true)), .connecting)
        XCTAssertEqual(StartDecision.make(context(failure: "You're offline.")), .reconnect(message: "You're offline."))
        XCTAssertEqual(StartDecision.make(context(failure: "Please sign in again.", needsSignIn: true)), .signInAgain(message: "Please sign in again."))
        XCTAssertEqual(StartDecision.make(context(unsynced: stuck)), .unsyncedWork(stuck))
    }

    func testUnreadableJournalExplainsInsteadOfRetrying() {
        let decision = StartDecision.make(context(failure: "Couldn’t restore unsynced workout changes.", journalUnreadable: true))
        XCTAssertEqual(decision, .unavailable(message: "Couldn’t restore unsynced workout changes."))
        guard case .unavailable(let fallback) = StartDecision.make(context(journalUnreadable: true)) else { return XCTFail("Expected an explanation") }
        XCTAssertFalse(fallback.isEmpty)
    }

    func testFailureOutranksUnsyncedWorkSoSigningInIsOfferedFirst() {
        XCTAssertEqual(StartDecision.make(context(failure: "Your session expired.", needsSignIn: true, unsynced: stuck)),
                       .signInAgain(message: "Your session expired."))
    }

    func testDiscardIsOnlyOfferedOnlineWhenNotSyncing() {
        XCTAssertTrue(stuck.canDiscard)
        var offline = stuck
        offline.isOffline = true
        XCTAssertFalse(offline.canDiscard)
        var syncing = stuck
        syncing.isSyncing = true
        XCTAssertFalse(syncing.canDiscard)
    }

    func testQueuedWritesAreDescribedInPlainWords() {
        XCTAssertEqual(WorkoutWriteDescription.title(for: "home:createSession"), "the start of a workout")
        XCTAssertEqual(WorkoutWriteDescription.title(for: "sessions:commitWorkoutSnapshot"), "finishing a workout")
        XCTAssertEqual(WorkoutWriteDescription.title(for: "plannedWorkouts:archiveMine"), "archiving a saved plan")
        XCTAssertEqual(WorkoutWriteDescription.title(for: "exercises:createExercise"), "an exercise you created or edited")
        XCTAssertEqual(WorkoutWriteDescription.title(for: "something:new"), "a workout change")
    }
}

final class LocalIDGuardTests: XCTestCase {
    func testSyncedLocalIdsAreSwappedForServerIds() throws {
        let resolved = try LocalIDGuard.resolve(
            ["sessionId": "local-A", "limit": 5, "nested": ["sessionExerciseId": "local-B", "note": "local-text"]],
            links: ["local-A": "server-A", "local-B": "server-B"]
        )
        XCTAssertEqual(resolved["sessionId"] as? String, "server-A")
        XCTAssertEqual(resolved["limit"] as? Int, 5)
        let nested = try XCTUnwrap(resolved["nested"] as? [String: Any])
        XCTAssertEqual(nested["sessionExerciseId"] as? String, "server-B")
        XCTAssertEqual(nested["note"] as? String, "local-text", "Only id fields are rewritten")
    }

    func testAnUnsyncedLocalIdIsNeverSent() {
        XCTAssertThrowsError(try LocalIDGuard.resolve(["sessionId": "local-A"], links: [:])) { error in
            XCTAssertEqual(error as? LocalIDGuard.Unresolved, .init(id: "local-A"))
        }
        XCTAssertThrowsError(try LocalIDGuard.resolve(["sets": [["setId": "local-S"]]], links: [:]))
    }

    func testServerIdsAndClientSetIdsPassThrough() throws {
        let args: [String: Any] = ["sessionId": "k57abc", "clientSetId": "local-S"]
        let resolved = try LocalIDGuard.resolve(args, links: [:])
        XCTAssertEqual(resolved["sessionId"] as? String, "k57abc")
        XCTAssertEqual(resolved["clientSetId"] as? String, "local-S")
    }
}
