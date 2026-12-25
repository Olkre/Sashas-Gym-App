import ActivityKit
import XCTest
@testable import FastGym

@MainActor
final class WorkoutLiveActivityTests: XCTestCase {
    func testBreakDeadlineInvalidatesTheCountdownOnce() {
        let start = Date(timeIntervalSince1970: 1_000)
        let deadline = start.addingTimeInterval(90)
        let expiry = start.addingTimeInterval(25 * 60)
        var state = FastGymWorkoutAttributes.ContentState(
            startedAt: start, exerciseName: "Bench press", sets: 1, breakEnd: deadline, expiresAt: expiry
        )

        XCTAssertEqual(WorkoutLiveActivity.staleDate(for: state, now: start), deadline)
        XCTAssertEqual(WorkoutLiveActivity.staleDate(for: state, now: deadline), expiry)
        state.breakEnd = nil
        XCTAssertEqual(WorkoutLiveActivity.staleDate(for: state, now: start), expiry)
        state.breakEnd = expiry.addingTimeInterval(60)
        XCTAssertEqual(WorkoutLiveActivity.staleDate(for: state, now: start), expiry)
    }

    func testBackgroundRefreshOnlyAdvancesTheDisplayedBreak() {
        let start = Date(timeIntervalSince1970: 1_000)
        let deadline = start.addingTimeInterval(90)
        let expiry = start.addingTimeInterval(25 * 60)
        let state = FastGymWorkoutAttributes.ContentState(
            startedAt: start, exerciseName: "Bench press", sets: 1, breakEnd: deadline, expiresAt: expiry
        )
        let countdown = ActivityContent(state: state, staleDate: deadline)
        let overtime = ActivityContent(state: state, staleDate: expiry)

        XCTAssertFalse(WorkoutLiveActivity.canRefreshOvertime(state, from: countdown, now: start))
        XCTAssertTrue(WorkoutLiveActivity.canRefreshOvertime(state, from: countdown, now: deadline))
        XCTAssertFalse(WorkoutLiveActivity.canRefreshOvertime(state, from: overtime, now: deadline))

        var changed = state
        changed.breakEnd = deadline.addingTimeInterval(90)
        let restarted = ActivityContent(state: changed, staleDate: changed.breakEnd)
        XCTAssertFalse(WorkoutLiveActivity.canRefreshOvertime(state, from: restarted, now: deadline))
        changed.breakEnd = nil
        let reset = ActivityContent(state: changed, staleDate: expiry)
        XCTAssertFalse(WorkoutLiveActivity.canRefreshOvertime(state, from: reset, now: deadline))
    }
}
