import XCTest
@testable import FastGym

final class WeeklyProgressTests: XCTestCase {
    private let curl = CatalogExercise(
        id: "curl", name: "Preacher Curl", exerciseType: "machine", categories: ["Biceps"],
        activations: [.init(muscleName: "Biceps", percent: 100), .init(muscleName: "Forearms", percent: 40)],
        isArchived: false
    )
    private let bench = CatalogExercise(
        id: "bench", name: "Bench Press", exerciseType: "barbell", categories: ["Chest", "Triceps"],
        activations: [.init(muscleName: "Lower Chest", percent: 100), .init(muscleName: "Triceps", percent: 50)],
        isArchived: false
    )

    private func target(_ name: String, _ current: Int, _ goal: Int, last: Double? = nil) -> WeeklyTarget {
        WeeklyTarget(id: name == "All" ? "all" : name.lowercased(), name: name, currentSets: current, targetSets: goal, lastTrainedAt: last)
    }

    private func session(_ entries: [(String, Int)]) throws -> WorkoutSession {
        let exercises: [[String: Any]] = entries.enumerated().map { index, entry in
            [
                "_id": "se\(index)", "exerciseId": entry.0, "exerciseName": entry.0, "exerciseType": "machine", "order": index,
                "sets": (0..<entry.1).map { set in
                    ["_id": "s\(index)-\(set)", "order": set, "metrics": ["kind": "strength", "reps": 10, "weightLb": 50]]
                },
            ]
        }
        let json = try JSONSerialization.data(withJSONObject: ["_id": "session", "startedAt": 0, "exercises": exercises])
        return try JSONDecoder().decode(WorkoutSession.self, from: json)
    }

    func testLiveSetsCreditTheMainMuscleGroupAndAll() throws {
        let live = try session([("curl", 3), ("bench", 2)])
        let counts = WeeklyProgress.sessionSetCounts(session: live, catalog: [curl, bench])
        XCTAssertEqual(counts, ["biceps": 3, "chest": 2], "Forearms and triceps are secondary, so they get nothing")

        let items = WeeklyProgress.items(
            targets: [target("Biceps", 4, 10), target("Chest", 0, 12), target("All", 4, 84)],
            sessionCounts: counts
        )
        XCTAssertEqual(items.map(\.totalSets), [7, 2, 9])
    }

    func testTargetBarBucketsAndFractionalFill() {
        let all = WeeklyProgress.barProgress(target: 80, sets: 15)
        XCTAssertEqual(all.segments, 24)
        XCTAssertEqual(all.filled, 4.5, accuracy: 0.001)
        XCTAssertEqual(WeeklyProgress.barProgress(target: 12, sets: 5).segments, 12)
        XCTAssertEqual(WeeklyProgress.barProgress(target: 12, sets: 5).filled, 5)
        XCTAssertEqual(WeeklyProgress.barProgress(target: 40, sets: 100).filled, 24)
        XCTAssertEqual(WeeklyProgress.barProgress(target: 0, sets: 4).filled, 0)
    }

    func testOrderingIsLeastCompleteFirstThenOldestAndAllLast() {
        let items = WeeklyProgress.sorted(WeeklyProgress.items(
            targets: [
                target("All", 0, 84, last: 50),
                target("Back", 0, 14, last: 50),
                target("Calves", 0, 4, last: 10),
                target("Chest", 6, 12, last: 5),
            ],
            sessionCounts: [:]
        ))
        XCTAssertEqual(items.map(\.name), ["Calves", "Back", "Chest", "All"])
    }

    func testLastTrainedText() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func item(daysAgo: Double?, session: Int = 0) -> WeeklyProgress.Item {
            let last = daysAgo.map { (now.timeIntervalSince1970 - $0 * 86_400) * 1000 }
            return WeeklyProgress.Item(target: target("Chest", 0, 12, last: last), sessionSets: session)
        }
        XCTAssertEqual(WeeklyProgress.lastTrainedText(item(daysAgo: 9), now: now, calendar: calendar), "9d ago")
        XCTAssertEqual(WeeklyProgress.lastTrainedText(item(daysAgo: 1), now: now, calendar: calendar), "Yesterday")
        XCTAssertEqual(WeeklyProgress.lastTrainedText(item(daysAgo: 9, session: 1), now: now, calendar: calendar), "Today")
        XCTAssertNil(WeeklyProgress.lastTrainedText(item(daysAgo: nil), now: now, calendar: calendar))
    }

    func testBodyMapSpreadsCategoriesAndColorsAgainstTargets() {
        XCTAssertEqual(WeeklyProgress.regionIDs(for: "Chest"), [1, 2])
        XCTAssertEqual(WeeklyProgress.regionIDs(for: "anterior delts"), [4])

        let regions = WeeklyProgress.regions(from: [MuscleUsage(name: "Chest", sets: 6, activationWeightedSets: 6)])
        XCTAssertEqual(regions[1]?.sets, 3)
        XCTAssertEqual(regions[2]?.sets, 3)

        // Each region is measured against the whole chest goal of 12: 3 of 12.
        // currentSets > 0 so the map is allowed to paint focused work.
        XCTAssertEqual(WeeklyProgress.level(for: 1, regions: regions, targets: [target("Chest", 6, 12)]) ?? -1, 0.25, accuracy: 0.001)
        XCTAssertNil(WeeklyProgress.level(for: 3, regions: regions, targets: nil), "Untrained regions stay neutral")
    }

    func testBodyMapGoalFillPrefersPrimaryOverSecondary() {
        // Primary chest work: 6 weighted sets toward a 12-set chest goal is half full.
        // currentSets must be > 0 — the map only paints categories with focused sets.
        let primary = WeeklyProgress.regions(from: [
            MuscleUsage(name: "Lower Chest", sets: 6, activationWeightedSets: 6),
        ])
        XCTAssertEqual(
            WeeklyProgress.level(for: 1, regions: primary, targets: [target("Chest", 6, 12)]) ?? -1,
            0.5,
            accuracy: 0.001
        )

        // Same raw set count as secondary triceps at 50% with focused work already logged.
        let secondary = WeeklyProgress.regions(from: [
            MuscleUsage(name: "Triceps", sets: 6, activationWeightedSets: 3),
        ])
        let secondaryLevel = WeeklyProgress.level(for: 3, regions: secondary, targets: [target("Triceps", 2, 6)]) ?? -1
        XCTAssertEqual(secondaryLevel, 0.25, accuracy: 0.001) // 3 × 0.5 / 6
        XCTAssertLessThan(secondaryLevel, 0.5)

        // Raw secondary sets used to paint the map fully; goal score stays partial.
        XCTAssertEqual(WeeklyProgress.goalFillScore(sets: 12, activity: 4.8), 4.8 * 0.4, accuracy: 0.001)
        XCTAssertEqual(WeeklyProgress.goalFillScore(sets: 8, activity: 8), 8, accuracy: 0.001)
    }

    func testBodyMapDoesNotFillMusclesBeyondTheirWeeklyTileProgress() {
        // Upper Legs at 5/12: quads took all 5 sets, glutes and hamstrings assisted.
        // Dividing the goal across the three regions used to paint quads (5/4) full.
        let legs = WeeklyProgress.regions(from: [
            MuscleUsage(name: "Quadriceps", sets: 5, activationWeightedSets: 5),
            MuscleUsage(name: "Glutes", sets: 5, activationWeightedSets: 3.5),
            MuscleUsage(name: "Hamstrings", sets: 5, activationWeightedSets: 3),
        ])
        let targets = [target("Upper Legs", 5, 12)]
        let quads = WeeklyProgress.level(for: 13, regions: legs, targets: targets) ?? -1
        XCTAssertEqual(quads, 5.0 / 12.0, accuracy: 0.001)
        for id in [12, 13, 14] {
            XCTAssertLessThan(WeeklyProgress.level(for: id, regions: legs, targets: targets) ?? 1, 0.5)
        }
        XCTAssertEqual(WeeklyProgress.level(for: 13, regions: legs, targets: [target("Upper Legs", 12, 12)]) ?? -1, 1, accuracy: 0.001)

        // Assisting volume never reads fuller than the category's own tile (1/6).
        let triceps = WeeklyProgress.regions(from: [MuscleUsage(name: "Triceps", sets: 12, activationWeightedSets: 12)])
        XCTAssertEqual(
            WeeklyProgress.level(for: 3, regions: triceps, targets: [target("Triceps", 1, 6)]) ?? -1,
            1.0 / 6.0,
            accuracy: 0.001
        )
    }

    func testBodyMapStaysNeutralWhenCategoryHasZeroFocusedSets() {
        // Grip / secondary forearm volume with a 0/4 Forearms week must not turn green.
        let forearms = WeeklyProgress.regions(from: [
            MuscleUsage(name: "Forearms", sets: 16, activationWeightedSets: 7.2),
        ])
        XCTAssertNil(
            WeeklyProgress.level(for: 9, regions: forearms, targets: [target("Forearms", 0, 4)]),
            "Zero focused sets → no body-map fill"
        )

        // Once a focused set lands, secondary volume may tint again (still soft-scaled).
        let tinted = WeeklyProgress.level(for: 9, regions: forearms, targets: [target("Forearms", 1, 4)])
        XCTAssertNotNil(tinted)
        XCTAssertGreaterThan(tinted ?? 0, 0)
    }

    func testTargetsIncludingLiveSessionBoostFocusedCounts() throws {
        let live = try session([("curl", 3)])
        let boosted = WeeklyProgress.targetsIncludingLiveSession(
            [target("Biceps", 4, 10), target("Forearms", 0, 4)],
            session: live,
            catalog: [curl]
        )
        XCTAssertEqual(boosted.first { $0.name == "Biceps" }?.currentSets, 7)
        XCTAssertEqual(boosted.first { $0.name == "Forearms" }?.currentSets, 0)
    }

    func testMuscleFlipHapticsEmptyAndSingleMuscle() {
        XCTAssertEqual(MuscleFlipHaptics.schedule(events: []), [])

        let single = MuscleFlipHaptics.schedule(events: [
            .init(id: 6, delay: 0.40, strength: 1.0),
        ])
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].id, 6)
        XCTAssertEqual(single[0].delay, 0.40, accuracy: 0.0001)
        XCTAssertEqual(single[0].intensity, 0.50, accuracy: 0.0001)
    }

    func testMuscleFlipHapticsThinsAdjacentMusclesAndCapsLongSequences() {
        // Adjacent shoulders (16ms apart) coalesce into one beat keeping stronger intensity.
        let coalesced = MuscleFlipHaptics.schedule(events: [
            .init(id: 4, delay: 0.32, strength: 0.4),
            .init(id: 5, delay: 0.336, strength: 1.0),
            .init(id: 13, delay: 0.57, strength: 0.8),
        ])
        XCTAssertEqual(coalesced.count, 2)
        XCTAssertEqual(coalesced[0].delay, 0.32, accuracy: 0.0001)
        XCTAssertGreaterThan(coalesced[0].intensity, coalesced[1].intensity)

        // All 18 muscles at once cap at maxTicks with minimum spacing and softer ripple intensity.
        let allMuscles = (1...18).map { id in
            MuscleFlipHaptics.Event(id: id, delay: 0.28 + Double(id) * 0.025, strength: 1.0)
        }
        let capped = MuscleFlipHaptics.schedule(events: allMuscles)
        XCTAssertEqual(capped.count, MuscleFlipHaptics.maxTicks)
        for index in 1..<capped.count {
            XCTAssertGreaterThanOrEqual(capped[index].delay - capped[index - 1].delay, MuscleFlipHaptics.minimumInterval - 0.0001)
        }
        XCTAssertLessThan(capped[0].intensity, 0.40)
    }
}
