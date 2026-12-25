import XCTest
@testable import FastGym

final class TimedSetStopwatchTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testItReadsTheSavedTimeUntilStarted() {
        let watch = TimedSetStopwatch(seconds: 40)
        XCTAssertFalse(watch.isRunning)
        XCTAssertEqual(watch.elapsed(at: start.addingTimeInterval(30)), 0)
        XCTAssertEqual(watch.total(at: start.addingTimeInterval(30)), 40)
    }

    func testRunningTimeAddsWholeSecondsToTheSavedTime() {
        var watch = TimedSetStopwatch(seconds: 40)
        watch.start(at: start)
        XCTAssertTrue(watch.isRunning)
        XCTAssertEqual(watch.total(at: start.addingTimeInterval(0.9)), 40)
        XCTAssertEqual(watch.total(at: start.addingTimeInterval(12.7)), 52)
    }

    func testStopFoldsTheRunningTimeIntoTheSet() {
        var watch = TimedSetStopwatch(seconds: 0)
        watch.start(at: start)
        XCTAssertEqual(watch.stop(at: start.addingTimeInterval(45.4)), 45)
        XCTAssertFalse(watch.isRunning)
        XCTAssertEqual(watch.seconds, 45)
        XCTAssertEqual(watch.total(at: start.addingTimeInterval(500)), 45, "A stopped watch stays put")
        XCTAssertEqual(watch.stop(at: start.addingTimeInterval(600)), 45, "Stopping twice changes nothing")
    }

    func testStartingAgainWhileRunningKeepsTheOriginalStart() {
        var watch = TimedSetStopwatch()
        watch.start(at: start)
        watch.start(at: start.addingTimeInterval(20))
        XCTAssertEqual(watch.total(at: start.addingTimeInterval(30)), 30)
    }

    func testSettingTheTimeWhileRunningKeepsCounting() {
        var watch = TimedSetStopwatch(seconds: 10)
        watch.start(at: start)
        watch.set(seconds: 60)
        XCTAssertEqual(watch.total(at: start.addingTimeInterval(5)), 65)
    }

    func testTimesStayInsideTheWheel() {
        XCTAssertEqual(TimedSetStopwatch(seconds: -5).seconds, 0)
        XCTAssertEqual(TimedSetStopwatch(seconds: 100_000).seconds, 86_399)
        var watch = TimedSetStopwatch(seconds: 86_390)
        watch.start(at: start)
        XCTAssertEqual(watch.stop(at: start.addingTimeInterval(60)), 86_399)
    }

    func testAClockSetBackwardsNeverGoesNegative() {
        var watch = TimedSetStopwatch(seconds: 30)
        watch.start(at: start)
        XCTAssertEqual(watch.elapsed(at: start.addingTimeInterval(-10)), 0)
        XCTAssertEqual(watch.stop(at: start.addingTimeInterval(-10)), 30)
    }
}
