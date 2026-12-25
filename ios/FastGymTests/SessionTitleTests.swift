import XCTest
@testable import FastGym

final class SessionTitleTests: XCTestCase {
    private func title(_ muscles: [String]) -> String? {
        SessionTitle.text(muscles: muscles)
    }

    func testLegPartsBecomeLegs() {
        XCTAssertEqual(title(["Upper Legs", "Calves"]), "Legs")
        XCTAssertEqual(title(["Quadriceps", "Glutes", "Core"]), "Legs & Core")
    }

    func testArmPartsBecomeArms() {
        XCTAssertEqual(title(["Biceps", "Triceps", "Forearms"]), "Arms")
        XCTAssertEqual(title(["Back", "Biceps", "Forearms"]), "Back & Arms")
    }

    func testPushDayKeepsItsNames() {
        XCTAssertEqual(title(["Chest", "Triceps", "Shoulders"]), "Chest, Arms & Shoulders")
    }

    func testMostlyUpperBodySaysUpperBody() {
        XCTAssertEqual(title(["Upper Legs", "Chest", "Back", "Forearms", "Triceps", "Biceps", "Shoulders", "Calves"]), "Legs & Upper Body")
        XCTAssertEqual(title(["Shoulders", "Back", "Biceps", "Triceps", "Chest", "Upper Legs", "Forearms"]), "Upper Body & Legs")
        XCTAssertEqual(title(["Upper Legs", "Chest", "Forearms", "Back", "Biceps", "Triceps", "Shoulders", "Calves", "Core"]), "Legs, Upper Body & Core")
        XCTAssertEqual(title(["Chest", "Back", "Shoulders", "Biceps"]), "Upper Body")
    }

    func testUnknownMusclesPassThrough() {
        XCTAssertEqual(title(["Neck"]), "Neck")
        XCTAssertNil(title([" "]))
    }
}
