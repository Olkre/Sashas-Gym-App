import XCTest
@testable import FastGym

final class IconGenerationTimingTests: XCTestCase {
    func testEstimateUsesHistoricalDurationAndWaitsForActualCompletion() throws {
        let timing = IconGenerationTiming(sampleCount: 4, medianDurationMs: 60000)
        XCTAssertEqual(try XCTUnwrap(timing.fraction(elapsed: 30)), 0.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(timing.fraction(elapsed: 120)), 0.95, accuracy: 0.001)
        XCTAssertTrue(timing.caption(elapsed: 30).contains("About 30s remaining"))
        XCTAssertTrue(timing.caption(elapsed: 120).contains("Taking longer than usual"))
        XCTAssertEqual(timing.fraction(elapsed: -10), 0)
    }

    func testNoHistoryDoesNotInventAPercentageOrETA() {
        let timing = IconGenerationTiming(sampleCount: 0, medianDurationMs: nil)
        XCTAssertNil(timing.fraction(elapsed: 30))
        XCTAssertEqual(timing.caption(elapsed: 30), "30s elapsed · Learning generation times")
        XCTAssertNil(IconGenerationTiming(sampleCount: 1, medianDurationMs: -1).fraction(elapsed: 30))
    }
}
