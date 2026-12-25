import XCTest
@testable import FastGym

final class BarbellPlatesTests: XCTestCase {
    func testMilestonesBreakDownHeaviestFirst() {
        XCTAssertEqual(BarbellPlates.perSide(total: 135, unit: .pounds), [45])
        XCTAssertEqual(BarbellPlates.perSide(total: 185, unit: .pounds), [45, 25])
        XCTAssertEqual(BarbellPlates.perSide(total: 225, unit: .pounds), [45, 45])
        XCTAssertEqual(BarbellPlates.perSide(total: 315, unit: .pounds), [45, 45, 45])
        XCTAssertEqual(BarbellPlates.perSide(total: 95, unit: .pounds), [25])
        XCTAssertEqual(BarbellPlates.perSide(total: 495, unit: .pounds), Array(repeating: 45, count: 5))
        XCTAssertEqual(BarbellPlates.perSide(total: 47.5, unit: .pounds), [1.25])
        XCTAssertEqual(BarbellPlates.perSide(total: 45, unit: .pounds), [])
        XCTAssertEqual(BarbellPlates.perSide(total: 20, unit: .pounds), [])
        XCTAssertEqual(BarbellPlates.perSide(total: 100, unit: .kilograms), [25, 15])
        XCTAssertEqual(BarbellPlates.perSide(total: .nan, unit: .pounds), [])
    }

    func testMatchesThePlateCalculatorForEveryRulerStep() {
        for unit in WeightUnit.allCases {
            let bar = BarbellPlates.standardBar(for: unit)
            XCTAssertEqual(BarbellPlates.sizes(for: unit), PlateLoad(pounds: 0, unit: unit).sizes)
            // PlateLoad stops at the ruler's maximum; below it the two must agree.
            for step in 0...400 {
                let displayed = bar + Double(step) * 2.5
                guard displayed <= unit.rulerUnit.maximum else { break }
                let load = PlateLoad(pounds: unit.pounds(fromDisplayed: displayed), unit: unit)
                XCTAssertEqual(BarbellPlates.perSide(total: displayed, unit: unit), load.pairs, "\(displayed) \(unit.rawValue)")
            }
        }
    }

    func testLoadedPlatesFollowProgress() {
        let plates = BarbellPlates.perSide(total: 315, unit: .pounds)
        XCTAssertEqual(BarbellPlates.loadedCount(plates, bar: 45, reached: 0), 0)
        XCTAssertEqual(BarbellPlates.loadedCount(plates, bar: 45, reached: 134), 0)
        XCTAssertEqual(BarbellPlates.loadedCount(plates, bar: 45, reached: 135), 1)
        XCTAssertEqual(BarbellPlates.loadedCount(plates, bar: 45, reached: 280), 2)
        XCTAssertEqual(BarbellPlates.loadedCount(plates, bar: 45, reached: 315), 3)
        XCTAssertEqual(BarbellPlates.loadedCount(plates, bar: 45, reached: 400), 3)
        XCTAssertEqual(BarbellPlates.loadedCount([45, 25], bar: 45, reached: 160), 1)
    }

    func testCelebrationUsesTheSameBreakdown() {
        XCTAssertEqual(BarbellLoadView.platesPerSide(for: 185), [45, 25])
        XCTAssertEqual(BarbellLoadView.platesPerSide(for: 585), Array(repeating: 45, count: 6))
    }

    func testEveryMilestoneFitsTheCard() throws {
        let milestones: [String: [Double]] = [
            "bench": [135, 185, 225, 275, 315, 405],
            "squat": [135, 225, 315, 405, 495],
            "deadlift": [135, 225, 315, 405, 495, 585],
            "overhead_press": [95, 135, 185, 225],
        ]
        let card = CGRect(origin: .zero, size: StrengthBadgeArt.size)
        for (lift, weights) in milestones {
            let setting = try XCTUnwrap(StrengthBadgeSetting(lift: lift))
            for weight in weights {
                let plates = BarbellPlates.perSide(total: weight, unit: .pounds)
                let layout = StrengthBadgeLayout(setting: setting, plates: plates, loaded: 1, size: card.size)
                XCTAssertEqual(layout.plates.count, plates.count * 2)
                XCTAssertTrue(card.contains(layout.bounds), "\(lift) \(weight): \(layout.bounds)")
                // The two sleeves mirror each other and never overlap the collars.
                for pair in stride(from: 0, to: layout.plates.count, by: 2) {
                    let left = layout.plates[pair].rect, right = layout.plates[pair + 1].rect
                    XCTAssertEqual(left.midX + right.midX, card.width, accuracy: 0.001)
                    XCTAssertGreaterThan(right.minX, layout.collars[1].maxX)
                }
                XCTAssertEqual(layout.plates.filter(\.loaded).count, min(2, plates.count * 2))
            }
        }
        XCTAssertNil(StrengthBadgeSetting(lift: nil))
        XCTAssertNil(StrengthBadgeSetting(lift: "row"))
    }

    func testOnlyBarbellMilestonesGetAScene() {
        XCTAssertNil(StrengthBadgeArt.image(lift: nil, targetLb: 7, reachedLb: 3, earned: false, scale: 2))
        XCTAssertNil(StrengthBadgeArt.image(lift: "bench", targetLb: 45, reachedLb: 0, earned: false, scale: 2))
        let scene = StrengthBadgeArt.image(lift: "squat", targetLb: 495, reachedLb: 300, earned: false, scale: 2)
        XCTAssertEqual(scene?.size, StrengthBadgeArt.size)
        XCTAssertEqual(StrengthBadgeArt.plateSummary(lift: "bench", targetLb: 185), "45 + 25 lb per side")
        XCTAssertEqual(StrengthBadgeArt.plateSummary(lift: "deadlift", targetLb: 315), "3 × 45 lb per side")
        XCTAssertNil(StrengthBadgeArt.plateSummary(lift: nil, targetLb: 315))
    }
}
