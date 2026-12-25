import XCTest
@testable import FastGym

final class NextExercisesTests: XCTestCase {
    private func item(_ id: String, source: String = "habit") -> NextExercises.Item {
        NextExercises.Item(exerciseId: id, name: id, source: source)
    }

    private func answer(anchor: String?, usualSets: Int = 3, usualCount: Int? = nil, _ ids: [String]) -> NextExercises {
        NextExercises(anchorExerciseId: anchor, anchorUsualSets: usualSets, usualExerciseCount: usualCount, items: ids.map { item($0) })
    }

    private let all: Set<String> = ["bench", "overhead", "fly", "squat"]

    func testStartWithShowsOnlyBeforeTheFirstExercise() {
        let start = answer(anchor: nil, ["bench", "squat"])
        XCTAssertEqual(start.strip(for: [], hidden: [], available: all)?.items.map(\.exerciseId), ["bench", "squat"])
        XCTAssertNil(start.strip(for: [("bench", 0)], hidden: [], available: all), "an answer for no exercises does not show once one is added")
    }

    func testNextWaitsForTheUsualSetCount() {
        let next = answer(anchor: "bench", usualSets: 4, ["overhead", "fly"])
        XCTAssertNil(next.strip(for: [("bench", 3)], hidden: [], available: all))
        XCTAssertEqual(next.strip(for: [("bench", 4)], hidden: [], available: all)?.items.map(\.exerciseId), ["overhead", "fly"])
    }

    func testAnswerForAnotherExerciseIsNotShown() {
        let stale = answer(anchor: "bench", ["overhead"])
        XCTAssertNil(stale.strip(for: [("bench", 3), ("fly", 3)], hidden: [], available: all))
    }

    func testFiltersWorkoutHiddenAndMissingExercises() {
        let next = answer(anchor: "bench", ["overhead", "fly", "squat", "gone"])
        let strip = next.strip(for: [("squat", 3), ("bench", 3)], hidden: ["fly"], available: all)
        XCTAssertEqual(strip?.items.map(\.exerciseId), ["overhead"])
    }

    func testUsualLengthNoteAppearsOnceReached() {
        let next = answer(anchor: "bench", usualCount: 2, ["overhead"])
        XCTAssertNil(next.strip(for: [("bench", 3)], hidden: [], available: all)?.usualExerciseCount)
        XCTAssertEqual(next.strip(for: [("squat", 3), ("bench", 3)], hidden: [], available: all)?.usualExerciseCount, 2)
    }

    func testReasons() {
        var habit = item("overhead")
        habit.afterExerciseId = "bench"
        habit.afterExerciseName = "Bench Press"
        XCTAssertEqual(habit.reason(afterName: nil), "After Bench Press")
        XCTAssertEqual(item("bench").reason(afterName: nil), "Your usual start")
        var gap = item("facePull", source: "gap")
        gap.muscleName = "Rear delts"
        gap.weekSets = 2
        gap.targetSets = 10
        XCTAssertEqual(gap.reason(afterName: nil), "Rear delts · 2 of 10 sets")
        var live = item("squat", source: "others")
        live.personName = "Maks"
        live.isLive = true
        XCTAssertEqual(live.reason(afterName: nil), "Maks · Training now")
    }

    func testSocialCardsRequireBothALiveResponseAndAnActivePersonalWorkout() {
        var live = item("squat", source: "others")
        live.isLive = true
        let response = NextExercises(anchorExerciseId: nil, anchorUsualSets: 3, items: [item("bench"), live])
        XCTAssertEqual(response.strip(for: [], hidden: [], available: all)?.items.map(\.exerciseId), ["bench"], "Home stays personal")
        XCTAssertEqual(response.strip(for: [], hidden: [], available: all, hasActiveSession: true)?.items.map(\.exerciseId), ["bench", "squat"])
        live.isLive = nil
        let legacy = NextExercises(anchorExerciseId: nil, anchorUsualSets: 3, items: [live])
        XCTAssertNil(legacy.strip(for: [], hidden: [], available: all, hasActiveSession: true), "Old completed-workout suggestions must not be relabeled as live")
    }

    func testMemoryHidesDismissedAndRepeatedlyIgnored() {
        let defaults = UserDefaults(suiteName: "NextExercisesTests")!
        defaults.removePersistentDomain(forName: "NextExercisesTests")
        let memory = NextExerciseMemory(defaults: defaults)
        let now = Date()

        memory.dismiss("fly", after: "bench", now: now)
        XCTAssertEqual(memory.hidden(after: "bench", now: now), ["fly"])
        XCTAssertEqual(memory.hidden(after: nil, now: now), [], "a dismissal applies only after the same exercise")
        XCTAssertEqual(memory.hidden(after: "bench", now: now.addingTimeInterval(31 * 86_400)), [], "it expires after 30 days")

        for _ in 0..<2 { memory.recordOutcome(shown: ["overhead", "dips"], picked: "dips", after: "bench", now: now) }
        XCTAssertFalse(memory.hidden(after: "bench", now: now).contains("overhead"))
        memory.recordOutcome(shown: ["overhead", "dips"], picked: "squat", after: "bench", now: now)
        XCTAssertTrue(memory.hidden(after: "bench", now: now).contains("overhead"), "passed over three times")
        XCTAssertFalse(memory.hidden(after: "bench", now: now).contains("dips"), "picking it cleared its count")
        defaults.removePersistentDomain(forName: "NextExercisesTests")
    }
}
