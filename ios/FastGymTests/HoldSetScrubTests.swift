import XCTest
@testable import FastGym

/// A hold's time scrubs like a lifting set's reps and weight: 5 s steps at
/// the row, bigger lanes below it, and values that read as m:ss.
final class HoldSetScrubTests: XCTestCase {
    func testTimeStepsFiveSecondsAtTheRow() {
        var scrub = SetValueScrub(kind: .seconds, value: 30)
        XCTAssertEqual(scrub.step, 5)
        XCTAssertEqual(scrub.pointsPerStep, 18)
        let change = scrub.drag(by: 19)
        XCTAssertEqual(scrub.value, 35)
        XCTAssertEqual(change.steps.map(\.value), [35])
        _ = scrub.drag(by: -40)
        XCTAssertEqual(scrub.value, 25)
    }

    func testAnOddTimeLandsOnTheFiveSecondGridFirst() {
        // A stopwatch leaves 47 s; the first step each way snaps to 50 / 45.
        var up = SetValueScrub(kind: .seconds, value: 47)
        _ = up.drag(by: 19)
        XCTAssertEqual(up.value, 50)
        _ = up.drag(by: 19)
        XCTAssertEqual(up.value, 55)

        var down = SetValueScrub(kind: .seconds, value: 47)
        _ = down.drag(by: -19)
        XCTAssertEqual(down.value, 45)
    }

    func testTimeStopsAtZeroAndPullsLikeTheOtherValues() {
        var scrub = SetValueScrub(kind: .seconds, value: 5)
        let change = scrub.drag(by: -19)
        XCTAssertEqual(scrub.value, 0)
        XCTAssertTrue(change.hitLimit)
        XCTAssertLessThan(scrub.overshoot, 0)
        _ = scrub.drag(by: -40)
        XCTAssertEqual(scrub.value, 0)
    }

    func testMovingDownPicksBiggerTimeSteps() {
        var scrub = SetValueScrub(kind: .seconds, value: 30)
        XCTAssertFalse(scrub.setDepth(20))
        XCTAssertEqual(scrub.step, 5)
        XCTAssertTrue(scrub.setDepth(50))
        XCTAssertEqual(scrub.step, 15)
        XCTAssertTrue(scrub.setDepth(100))
        XCTAssertEqual(scrub.step, 60)
        XCTAssertEqual(SetValueScrub.stepLabel(15, kind: .seconds), "15s")
        XCTAssertEqual(SetValueScrub.stepLabel(60, kind: .seconds), "1m")
        _ = scrub.drag(by: 21)
        XCTAssertEqual(scrub.value, 60, "30 s lands on the minute grid first")
    }

    func testHoldTimeReadsAsSecondsThenMinutesAndSeconds() {
        XCTAssertEqual(SetValueScrub.display(0, kind: .seconds).value, "0")
        XCTAssertEqual(SetValueScrub.display(45, kind: .seconds).value, "45")
        XCTAssertEqual(SetValueScrub.display(45, kind: .seconds).unit, "s")
        XCTAssertEqual(SetValueScrub.display(90, kind: .seconds).value, "1:30")
        XCTAssertEqual(SetValueScrub.display(90, kind: .seconds).unit, "min")
        XCTAssertEqual(SetValueScrub.display(65, kind: .seconds).value, "1:05")
        XCTAssertEqual(SetValueScrub.display(120, kind: .seconds).value, "2")
        XCTAssertEqual(SetValueScrub.display(3_900, kind: .seconds).value, "1:05")
        XCTAssertEqual(SetValueScrub.display(3_900, kind: .seconds).unit, "h")
        XCTAssertEqual(SetValueScrub.tapeLabel(45, kind: .seconds), "45")
        XCTAssertEqual(SetValueScrub.tapeLabel(75, kind: .seconds), "1:15")
    }

    func testHoldTimeFeelsRoundAtQuarterMinutesAndStrongAtWholeMinutes() {
        XCTAssertEqual(SetValueScrub.emphasis(of: 5, kind: .seconds), .tick)
        XCTAssertEqual(SetValueScrub.emphasis(of: 45, kind: .seconds), .round)
        XCTAssertEqual(SetValueScrub.emphasis(of: 60, kind: .seconds), .landmark)
    }

    func testHoldTimeStopsAtTheWheelsLastRow() {
        let scrub = SetValueScrub(kind: .seconds, value: 200_000)
        XCTAssertEqual(scrub.value, 86_399)
    }

    func testQualityStepsOnePercentAtTheRowAndStopsAtOneHundred() {
        var scrub = SetValueScrub(kind: .percent, value: 98)
        _ = scrub.drag(by: 11)
        XCTAssertEqual(scrub.value, 99)
        let change = scrub.drag(by: 11)
        XCTAssertEqual(scrub.value, 100)
        XCTAssertTrue(change.hitLimit)
        _ = scrub.drag(by: 30)
        XCTAssertEqual(scrub.value, 100)
    }
}
