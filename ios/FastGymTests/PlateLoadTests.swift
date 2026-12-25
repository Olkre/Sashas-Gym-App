import XCTest
@testable import FastGym

final class PlateLoadTests: XCTestCase {
    func testReconstructsBothSleevesAndUndoesLastTap() {
        var load = PlateLoad(pounds: 185, unit: .pounds)
        XCTAssertEqual(load.pairs, [45, 25])
        XCTAssertEqual(load.side, 70)
        load.add(45)
        XCTAssertEqual(load.total, 275)
        load.undo()
        XCTAssertEqual(load.total, 185)
        load.clear()
        XCTAssertEqual(load.total, 45)
        load.undo()
        XCTAssertEqual(load.total, 185)
    }

    func testRemovingOnePairIsUndoable() {
        var load = PlateLoad(pounds: 275, unit: .pounds)
        XCTAssertEqual(load.pairs, [45, 45, 25])
        XCTAssertFalse(load.canUndo)
        load.remove(45)
        XCTAssertEqual(load.count(of: 45), 1)
        XCTAssertEqual(load.total, 185)
        load.remove(10)
        XCTAssertEqual(load.total, 185)
        load.undo()
        XCTAssertEqual(load.total, 275)
        XCTAssertFalse(load.canUndo)
    }

    func testSmithBarStartsLighterAndOnlyBarLiftsOfferPlates() {
        XCTAssertEqual(PlateLoad(pounds: 105, unit: .pounds, smith: true).total, 105)
        XCTAssertEqual(PlateLoad(pounds: 105, unit: .pounds, smith: true).bar, 15)
        XCTAssertEqual(PlateLoad(pounds: 0, unit: .kilograms, smith: true).bar, 7.5)
        XCTAssertTrue(PlateEditor.supports("barbell"))
        XCTAssertTrue(PlateEditor.supports("smith"))
        XCTAssertFalse(PlateEditor.supports("dumbbell"))
        XCTAssertFalse(PlateEditor.supports(nil))
    }

    func testMetricLoadRoundTripsWithoutLosingChangePlates() {
        let unit = WeightUnit.kilograms
        var load = PlateLoad(pounds: unit.pounds(fromDisplayed: 62.5), unit: unit)
        XCTAssertEqual(load.pairs, [20, 1.25])
        load.selectBar(15)
        XCTAssertEqual(load.total, 57.5)
        XCTAssertEqual(unit.pounds(fromDisplayed: load.total), 126.7658, accuracy: 0.001)
    }

    func testBarAndWeightLimits() {
        XCTAssertEqual(PlateLoad(pounds: 10, unit: .pounds).total, 45)
        XCTAssertEqual(PlateLoad(pounds: 10, unit: .pounds, preferredBar: 0).total, 10)
        for unit in WeightUnit.allCases {
            var load = PlateLoad(pounds: 999, unit: unit, preferredBar: 0)
            XCTAssertLessThanOrEqual(load.total, unit.rulerUnit.maximum)
            XCTAssertLessThan(unit.rulerUnit.maximum - load.total, 2.5)
            XCTAssertFalse(load.canAdd(1.25))
            load.selectBar(15)
            XCTAssertEqual(load.bar, 0)
        }
    }

    func testOpensOnTheSetsCurrentWeight() {
        let load = PlateLoad(pounds: 135, unit: .pounds)
        XCTAssertEqual(load.pairs, [45])
        XCTAssertEqual(load.side, 45)
        XCTAssertEqual(load.total, 135)
        XCTAssertEqual(PlateLoad(pounds: 0, unit: .pounds).total, 45)
        XCTAssertTrue(PlateLoad(pounds: 0, unit: .pounds).pairs.isEmpty)
        XCTAssertEqual(PlateLoad(pounds: 0, unit: .pounds, preferredBar: 0).total, 0)
        XCTAssertEqual(PlateLoad(pounds: 30, unit: .pounds).pairs, [])
        let metric = WeightUnit.kilograms
        XCTAssertEqual(PlateLoad(pounds: metric.pounds(fromDisplayed: 100), unit: metric).pairs, [25, 15])
    }

    func testCustomBarWeightsAndInputParsing() {
        var load = PlateLoad(pounds: 195, unit: .pounds)
        XCTAssertFalse(load.isCustomBar)
        load.selectBar(55)
        XCTAssertEqual(load.bar, 55)
        XCTAssertTrue(load.isCustomBar)
        XCTAssertEqual(load.total, 205)

        // Switching back to a preset clears custom status.
        load.selectBar(45)
        XCTAssertFalse(load.isCustomBar)

        // Rejects invalid or over-limit bar weights while accepting zero and decimals.
        load.selectBar(-5)
        XCTAssertEqual(load.bar, 45)
        load.selectBar(.infinity)
        XCTAssertEqual(load.bar, 45)
        load.selectBar(950)
        XCTAssertEqual(load.bar, 45)
        load.selectBar(12.5)
        XCTAssertEqual(load.bar, 12.5)
        XCTAssertTrue(load.isCustomBar)

        // Reopening with a non-2.5-multiple custom bar preserves the loaded plates.
        let oddBarLoad = PlateLoad(pounds: 141, unit: .pounds, preferredBar: 51)
        XCTAssertEqual(oddBarLoad.bar, 51)
        XCTAssertEqual(oddBarLoad.pairs, [45])
        XCTAssertEqual(oddBarLoad.total, 141)

        XCTAssertEqual(PlateLoad.parseBarInput("55"), 55)
        XCTAssertEqual(PlateLoad.parseBarInput(" 12,5 "), 12.5)
        XCTAssertEqual(PlateLoad.parseBarInput("0"), 0)
        XCTAssertNil(PlateLoad.parseBarInput(""))
        XCTAssertNil(PlateLoad.parseBarInput("-10"))
        XCTAssertNil(PlateLoad.parseBarInput("abc"))
    }

    func testRemembersBarWeightPerExerciseWithoutCrossContaminating() throws {
        let suiteName = "PlateLoadBarMemoryTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertNil(PlateLoad.preferredBar(unit: .pounds, smith: false, exerciseId: "heck-squat", defaults: defaults))

        PlateLoad.savePreferredBar(55, unit: .pounds, smith: false, exerciseId: "heck-squat", defaults: defaults)
        PlateLoad.savePreferredBar(35, unit: .pounds, smith: false, exerciseId: "bench-press", defaults: defaults)
        PlateLoad.savePreferredBar(22.5, unit: .kilograms, smith: false, exerciseId: "metric-squat", defaults: defaults)

        XCTAssertEqual(PlateLoad.preferredBar(unit: .pounds, smith: false, exerciseId: "heck-squat", defaults: defaults), 55)
        XCTAssertEqual(PlateLoad.preferredBar(unit: .pounds, smith: false, exerciseId: "bench-press", defaults: defaults), 35)
        XCTAssertEqual(PlateLoad.preferredBar(unit: .kilograms, smith: false, exerciseId: "metric-squat", defaults: defaults), 22.5)
        XCTAssertNil(PlateLoad.preferredBar(unit: .pounds, smith: false, exerciseId: "deadlift", defaults: defaults))

        XCTAssertEqual(PlateLoad.preferredBar(unit: .kilograms, smith: false, exerciseId: "heck-squat", defaults: defaults), 24.95)

        // Saving for one exercise leaves the global fallback untouched.
        PlateLoad.savePreferredBar(25, unit: .pounds, smith: false, exerciseId: nil, defaults: defaults)
        XCTAssertEqual(PlateLoad.preferredBar(unit: .pounds, smith: false, exerciseId: "heck-squat", defaults: defaults), 55)
        XCTAssertEqual(PlateLoad.preferredBar(unit: .pounds, smith: false, exerciseId: "deadlift", defaults: defaults), 25)
    }
}
