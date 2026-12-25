import XCTest
@testable import FastGym

/// "Show form" timeline: time maps to depth and direction the way each lift moves.
final class IdealRepTimelineTests: XCTestCase {
    func testSquatAndBenchStartAtTheTopAndReachTheBottomMidRep() {
        for lift in [LiftKind.squat, .bench] {
            let timeline = IdealRepTimeline.rep(lift)
            XCTAssertEqual(timeline.sample(at: 0).phase.depth, 0, accuracy: 1e-9)
            XCTAssertEqual(timeline.sample(at: timeline.duration).phase.depth, 0, accuracy: 1e-9)
            let deepest = stride(from: 0, through: timeline.duration, by: 0.05).map { timeline.sample(at: $0).phase.depth }.max() ?? 0
            XCTAssertEqual(deepest, 1, accuracy: 1e-6)
        }
    }

    func testDeadliftStartsOnTheFloorAndPullsUpFirst() {
        let timeline = IdealRepTimeline.rep(.deadlift)
        XCTAssertEqual(timeline.sample(at: 0).phase.depth, 1, accuracy: 1e-9)
        XCTAssertTrue(timeline.sample(at: 1.2).phase.ascending)
        XCTAssertLessThan(timeline.sample(at: 1.2).phase.depth, 1)
        XCTAssertFalse(timeline.sample(at: 3.2).phase.ascending)
    }

    func testDepthMovesSmoothlyAndClampsOutsideTheRep() {
        let timeline = IdealRepTimeline.rep(.squat)
        var previous = timeline.sample(at: 0).phase.depth
        for time in stride(from: 0.01, through: timeline.duration, by: 0.01) {
            let depth = timeline.sample(at: time).phase.depth
            XCTAssertLessThan(abs(depth - previous), 0.05)
            previous = depth
        }
        XCTAssertEqual(timeline.sample(at: -1).phase, timeline.sample(at: 0).phase)
        XCTAssertEqual(timeline.sample(at: 99).phase, timeline.sample(at: timeline.duration).phase)
    }
}
