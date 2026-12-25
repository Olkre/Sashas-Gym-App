import XCTest
@testable import FastGym

final class LastPlaceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func place(_ screens: [LastPlace.Screen], tab: Int = 0, minutesAgo: Double = 1) -> LastPlace {
        LastPlace(account: "me", tab: tab, screens: screens, savedAt: now.addingTimeInterval(-minutesAgo * 60))
    }

    func testLiveWorkoutComesBackHoweverOldTheRecordIs() {
        let exercise = place([.workout, .workoutExercise(sessionExerciseId: "se1", exerciseId: "e1")], minutesAgo: 600)
        XCTAssertTrue(exercise.shouldRestore(account: "me", workoutIsLive: true, now: now))
        XCTAssertFalse(exercise.shouldRestore(account: "me", workoutIsLive: false, now: now))
    }

    func testBrowsingScreensExpire() {
        let card = place([.exercises, .exercise(id: "e1")], minutesAgo: 29)
        XCTAssertTrue(card.shouldRestore(account: "me", workoutIsLive: false, now: now))
        XCTAssertTrue(card.shouldRestore(account: "me", workoutIsLive: true, now: now))
        let old = place([.pastWorkout(id: "s1")], tab: 1, minutesAgo: 31)
        XCTAssertFalse(old.shouldRestore(account: "me", workoutIsLive: false, now: now))
        // A clock set back must not keep a record alive.
        XCTAssertFalse(place([.exercises], minutesAgo: -5).shouldRestore(account: "me", workoutIsLive: false, now: now))
    }

    func testAnotherAccountNeverRestores() {
        let workout = place([.workout])
        XCTAssertFalse(workout.shouldRestore(account: "someone-else", workoutIsLive: true, now: now))
        XCTAssertFalse(workout.shouldRestore(account: nil, workoutIsLive: true, now: now))
    }

    func testSurvivesSavingAndLoading() throws {
        let name = "LastPlaceTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertNil(LastPlace.load(from: defaults))
        let saved = place([.workout, .workoutExercise(sessionExerciseId: "se1", exerciseId: "e1")], tab: 2)
        saved.save(to: defaults)
        XCTAssertEqual(LastPlace.load(from: defaults), saved)
    }
}
