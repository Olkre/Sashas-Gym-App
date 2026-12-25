import XCTest
@testable import FastGym

final class SetValueScrubTests: XCTestCase {
    func testLessonIsOfferedUntilFamiliarityIsRecorded() throws {
        let suite = "InputScrubLessonTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertTrue(InputScrubLesson.shouldOffer(defaults: defaults))
        InputScrubLesson.markFamiliar(defaults: defaults)
        let reopenedDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertFalse(InputScrubLesson.shouldOffer(defaults: reopenedDefaults))
    }

    func testRepsStepOncePerTravelAndClampAtOne() {
        var scrub = SetValueScrub(kind: .reps, value: 2)
        var change = scrub.drag(by: 23)
        XCTAssertEqual(scrub.value, 3)
        XCTAssertEqual(change.steps.count, 1)
        change = scrub.drag(by: -80)
        XCTAssertEqual(scrub.value, 1)
        XCTAssertTrue(change.hitLimit)
        XCTAssertLessThan(scrub.overshoot, 0)
        // Coming back unwinds the pull before the value moves again.
        _ = scrub.drag(by: -scrub.overshoot)
        XCTAssertEqual(scrub.value, 1)
        XCTAssertEqual(scrub.overshoot, 0)
    }

    func testLightScrubStillStepsOnRelease() {
        var scrub = SetValueScrub(kind: .pounds, value: 135)
        XCTAssertTrue(scrub.drag(by: 9).steps.isEmpty)
        let change = scrub.finishNudge(afterSteps: 0)
        XCTAssertEqual(scrub.value, 140)
        XCTAssertEqual(change.steps.count, 1)

        var down = SetValueScrub(kind: .reps, value: 8)
        _ = down.drag(by: -8)
        _ = down.finishNudge(afterSteps: 0)
        XCTAssertEqual(down.value, 7)
    }

    func testHoldToAdjustStepsEarlyThenLeavesRoomToStop() {
        var scrub = SetValueScrub(kind: .pounds, value: 135)
        scrub.earlyFirstStep = true
        let travel = SetValueScrub.pointsPerStepDefault
        XCTAssertTrue(scrub.drag(by: 3).steps.isEmpty)
        XCTAssertEqual(scrub.drag(by: 6).steps.count, 1)
        XCTAssertEqual(scrub.value, 140)
        // Almost a whole travel more still stays on that one step.
        XCTAssertTrue(scrub.drag(by: travel - 1).steps.isEmpty)
        XCTAssertEqual(scrub.drag(by: 1).steps.count, 1)
        XCTAssertEqual(scrub.value, 145)
        // Nothing extra on release.
        XCTAssertTrue(scrub.finishNudge(afterSteps: 2).steps.isEmpty)
    }

    func testNudgeIgnoresJitterAndRealScrubs() {
        // A hold that only wobbles a couple of points keeps its value.
        var hold = SetValueScrub(kind: .reps, value: 8)
        _ = hold.drag(by: 3)
        XCTAssertTrue(hold.finishNudge(afterSteps: 0).steps.isEmpty)
        XCTAssertEqual(hold.value, 8)
        // A scrub that already stepped doesn't get an extra one.
        var scrub = SetValueScrub(kind: .reps, value: 8)
        let steps = scrub.drag(by: SetValueScrub.pointsPerStepDefault + 7).steps.count
        _ = scrub.finishNudge(afterSteps: steps)
        XCTAssertEqual(scrub.value, 9)
        // At an end there is nowhere to go.
        var floor = SetValueScrub(kind: .reps, value: 1)
        _ = floor.drag(by: -10)
        XCTAssertTrue(floor.finishNudge(afterSteps: 0).steps.isEmpty)
        XCTAssertEqual(floor.value, 1)
    }

    func testChipScrollTicksEveryStepItPasses() {
        // +25 from 135 at the 5 lb row step: 140 … 160, ending on the value.
        XCTAssertEqual(SetValueScrubRuler.ticksCrossed(from: 135, to: 160, anchor: 160, step: 5), [140, 145, 150, 155, 160])
        // Part way, then the rest: nothing is reported twice.
        XCTAssertEqual(SetValueScrubRuler.ticksCrossed(from: 135, to: 147, anchor: 160, step: 5), [140, 145])
        XCTAssertEqual(SetValueScrubRuler.ticksCrossed(from: 147, to: 160, anchor: 160, step: 5), [150, 155, 160])
        // +2.5 off the grid still lands with one tick.
        XCTAssertEqual(SetValueScrubRuler.ticksCrossed(from: 135, to: 137.5, anchor: 137.5, step: 5), [137.5])
        // Picking fewer reps rolls down.
        XCTAssertEqual(SetValueScrubRuler.ticksCrossed(from: 10, to: 8, anchor: 8, step: 1), [9, 8])
        XCTAssertTrue(SetValueScrubRuler.ticksCrossed(from: 8, to: 8, anchor: 8, step: 1).isEmpty)
    }

    func testRepsOnlyGoOneAtATime() {
        var scrub = SetValueScrub(kind: .reps, value: 8)
        XCTAssertFalse(scrub.setDepth(-200))
        XCTAssertFalse(scrub.setDepth(200))
        XCTAssertEqual(scrub.step, 1)
    }

    func testPoundsStartAtFiveAtTheRow() {
        var scrub = SetValueScrub(kind: .pounds, value: 135)
        XCTAssertEqual(scrub.step, 5)
        XCTAssertEqual(scrub.pointsPerStep, SetValueScrub.pointsPerStepDefault)
        _ = scrub.drag(by: SetValueScrub.pointsPerStepDefault + 1)
        XCTAssertEqual(scrub.value, 140)
    }

    func testMovingDownPicksBiggerSteps() {
        var scrub = SetValueScrub(kind: .pounds, value: 125)
        XCTAssertFalse(scrub.setDepth(-24))
        XCTAssertFalse(scrub.setDepth(30))
        XCTAssertTrue(scrub.setDepth(50))
        XCTAssertEqual(scrub.step, 10)
        XCTAssertTrue(scrub.setDepth(100))
        XCTAssertEqual(scrub.step, 25)
        XCTAssertTrue(scrub.setDepth(150))
        XCTAssertEqual(scrub.step, 45)
        XCTAssertFalse(scrub.setDepth(400))
        // Every step takes the same travel.
        XCTAssertEqual(scrub.pointsPerStep, SetValueScrub.pointsPerStepDefault)
        // 45s land on the plate grid: 125 goes to 135, then 180.
        _ = scrub.drag(by: SetValueScrub.pointsPerStepDefault)
        XCTAssertEqual(scrub.value, 135)
        _ = scrub.drag(by: SetValueScrub.pointsPerStepDefault)
        XCTAssertEqual(scrub.value, 180)
        // A little slack on the way back stops flicker at a boundary.
        XCTAssertFalse(scrub.setDepth(132))
        XCTAssertTrue(scrub.setDepth(125))
        XCTAssertEqual(scrub.step, 25)
        XCTAssertTrue(scrub.setDepth(0))
        XCTAssertEqual(scrub.step, 5)
    }

    func testMovingUpSelectsFinerStepsWithoutChangingWeight() {
        for (kind, rowStep, fineStep) in [(SetValueScrub.Kind.pounds, 5.0, 2.5), (.kilograms, 2.5, 1.0)] {
            var scrub = SetValueScrub(kind: kind, value: 90)
            XCTAssertFalse(scrub.setDepth(-SetValueScrub.fineLevelSpacing + 1))
            XCTAssertEqual(scrub.step, rowStep)
            XCTAssertTrue(scrub.setDepth(-SetValueScrub.fineLevelSpacing))
            XCTAssertEqual(scrub.level, -1)
            XCTAssertEqual(scrub.step, fineStep)
            XCTAssertEqual(scrub.value, 90)
            XCTAssertFalse(scrub.setDepth(-SetValueScrub.fineLevelSpacing + 7))
            XCTAssertFalse(scrub.setDepth(-200))
            let change = scrub.drag(by: scrub.pointsPerStep)
            XCTAssertEqual(change.steps.map(\.value), [90 + fineStep])
            XCTAssertTrue(scrub.setDepth(-SetValueScrub.fineLevelSpacing + 9))
            XCTAssertEqual(scrub.step, rowStep)
            XCTAssertEqual(scrub.value, 90 + fineStep)
        }
    }

    func testLabHeightLanesMatchFastGymWeightSteps() {
        for (unit, kind) in [(ScrubUnit.pounds, SetValueScrub.Kind.pounds), (.kilograms, .kilograms)] {
            var lab = ScrubEngine(unit: unit, model: .depth,
                                  tuning: ScrubTuning(bandSpacing: 46, dropFineStep: false), value: 90)
            var app = SetValueScrub(kind: kind, value: 90)
            XCTAssertEqual(lab.step, app.step)
            // The app's fine lane starts closer (32 pt) than the lab's 46 pt
            // bands, so compare only depths both read the same way.
            for (index, depth) in [-46.0, -39, 46, 92, 138, 0].enumerated() {
                _ = lab.move(dx: 0, depth: depth, time: Double(index))
                _ = app.setDepth(CGFloat(depth))
                XCTAssertEqual(lab.step, app.step)
                XCTAssertEqual(lab.band - lab.rowBand, app.level)
            }
        }
    }

    func testOffGridWeightLandsOnTheGridFirst() {
        let scrub = SetValueScrub(kind: .kilograms, value: 61.23)
        XCTAssertEqual(scrub.step, 2.5)
        XCTAssertEqual(scrub.stepped(from: 61.23, up: true), 62.5)
        XCTAssertEqual(scrub.stepped(from: 61.23, up: false), 60)
        XCTAssertEqual(scrub.stepped(from: 60, up: true), 62.5)
    }

    func testEdgeHoldWaitsUntilTheFingerRests() {
        var hold = SetValueEdgeHold()
        let width: CGFloat = 390
        // A slow scroll along the left edge, one sample every 1/30 s. It stays
        // inside the zone for well over the pause and still never arms.
        var y: CGFloat = 200
        let step = CGFloat(80.0 / 30.0)
        for frame in 0..<60 {
            XCTAssertNil(hold.update(finger: CGPoint(x: 20, y: y), width: width, now: Double(frame) / 30))
            y += step
        }
        XCTAssertFalse(hold.isStepping)

        // Stopping far enough from that path starts the pause over. Moving
        // again before it ends cancels it, and only the new rest counts.
        let settled = 60.0 / 30.0
        let parked = CGPoint(x: 8, y: y + SetValueEdgeHold.stillDistance + 5)
        XCTAssertNil(hold.update(finger: parked, width: width, now: settled))
        XCTAssertNil(hold.update(finger: parked, width: width, now: settled + SetValueEdgeHold.pause - 0.01))
        let shifted = CGPoint(x: 8, y: parked.y + SetValueEdgeHold.stillDistance + 1)
        let restarted = settled + SetValueEdgeHold.pause - 0.05
        XCTAssertNil(hold.update(finger: shifted, width: width, now: restarted))
        XCTAssertNil(hold.update(finger: shifted, width: width, now: settled + SetValueEdgeHold.pause))
        XCTAssertEqual(hold.update(finger: shifted, width: width, now: restarted + SetValueEdgeHold.pause), CGFloat(-1))

        // A small wobble while resting still counts as a hold.
        hold.reset()
        XCTAssertNil(hold.update(finger: CGPoint(x: 16, y: 300), width: width, now: 0))
        XCTAssertNil(hold.update(finger: CGPoint(x: 18, y: 304), width: width, now: 0.2))
        XCTAssertEqual(hold.update(finger: CGPoint(x: 15, y: 298), width: width, now: SetValueEdgeHold.pause), CGFloat(-1))
    }

    func testEdgeHoldKeepsSteppingUntilTheFingerLeaves() {
        var hold = SetValueEdgeHold()
        let width: CGFloat = 390
        let right = CGPoint(x: width - 10, y: 100)
        XCTAssertNil(hold.update(finger: right, width: width, now: 0))
        XCTAssertNil(hold.update(finger: right, width: width, now: SetValueEdgeHold.pause - 0.01))
        XCTAssertEqual(hold.update(finger: right, width: width, now: SetValueEdgeHold.pause), CGFloat(1))
        // After it starts, drifting inside the zone does not ask for another pause.
        XCTAssertEqual(hold.update(finger: CGPoint(x: width - 30, y: 140), width: width, now: SetValueEdgeHold.pause + 0.2), CGFloat(1))

        // The boundary itself is outside, and leaving starts the pause over.
        XCTAssertEqual(SetValueEdgeHold.direction(x: SetValueEdgeHold.zone, width: width), CGFloat(0))
        XCTAssertEqual(SetValueEdgeHold.direction(x: width - SetValueEdgeHold.zone, width: width), CGFloat(0))
        XCTAssertNil(hold.update(finger: CGPoint(x: width / 2, y: 100), width: width, now: 2))
        XCTAssertFalse(hold.isStepping)
        XCTAssertNil(hold.update(finger: right, width: width, now: 2))
        XCTAssertNil(hold.update(finger: right, width: width, now: 2 + SetValueEdgeHold.pause - 0.01))
        XCTAssertEqual(hold.update(finger: right, width: width, now: 2 + SetValueEdgeHold.pause), CGFloat(1))
    }

    func testHoldingAtAnEdgeStepsAndStopsAtTheEnd() {
        var scrub = SetValueScrub(kind: .reps, value: 2)
        var change = scrub.repeatStep(up: false)
        XCTAssertEqual(change.steps.map(\.value), [1])
        change = scrub.repeatStep(up: false)
        XCTAssertTrue(change.hitLimit)
        XCTAssertEqual(scrub.value, 1)
        XCTAssertEqual(SetValueScrub.laneLabel(10, kind: .pounds), "10 lb")
        XCTAssertEqual(SetValueScrub.laneLabel(300, kind: .minutes), "5m")
    }

    func testRoundNumbersAndPlateLandmarks() {
        XCTAssertEqual(SetValueScrub.emphasis(of: 225, kind: .pounds), .landmark)
        XCTAssertEqual(SetValueScrub.emphasis(of: 315, kind: .pounds), .landmark)
        XCTAssertEqual(SetValueScrub.emphasis(of: 200, kind: .pounds), .round)
        XCTAssertEqual(SetValueScrub.emphasis(of: 140, kind: .pounds), .tick)
        XCTAssertEqual(SetValueScrub.emphasis(of: 100, kind: .kilograms), .landmark)
        XCTAssertEqual(SetValueScrub.emphasis(of: 10, kind: .reps), .landmark)
        XCTAssertEqual(SetValueScrub.emphasis(of: 5, kind: .reps), .round)
        XCTAssertEqual(SetValueScrub.emphasis(of: 7, kind: .reps), .tick)
    }

    func testActivityTimeStepsAMinuteAndLandsOnTheGrid() {
        var scrub = SetValueScrub(kind: .minutes, value: 754)
        // 12:34 lands on 13:00 first, then whole minutes.
        XCTAssertEqual(scrub.stepped(from: 754, up: true), 780)
        let change = scrub.drag(by: scrub.pointsPerStep * 2)
        XCTAssertEqual(change.steps.map(\.value), [780, 840])
        XCTAssertEqual(SetValueScrub.display(840, kind: .minutes).value, "14")
        XCTAssertEqual(SetValueScrub.display(754, kind: .minutes).value, "12:34")
        XCTAssertEqual(SetValueScrub.display(3900, kind: .minutes).unit, "h")
        XCTAssertEqual(SetValueScrub.emphasis(of: 1800, kind: .minutes), .landmark)
    }

    func testTapeScrollEasesTowardTheNewValue() {
        let short = SetValueScrubRuler.scrollDuration(from: 6, to: 8, step: 1)
        let longer = SetValueScrubRuler.scrollDuration(from: 335, to: 380, step: 5)
        XCTAssertLessThan(short, longer)
        XCTAssertEqual(SetValueScrubRuler.scrollDuration(from: 0, to: 1000, step: 1),
                       SetValueScrubRuler.scrollDuration(from: 0, to: 5000, step: 1))
        XCTAssertEqual(SetValueScrubRuler.scrollMix(elapsed: 0, duration: short), 0)
        XCTAssertEqual(SetValueScrubRuler.scrollMix(elapsed: -1, duration: short), 0)
        XCTAssertEqual(SetValueScrubRuler.scrollMix(elapsed: short * 1.3, duration: short), 1)
        var previous = 0.0
        for step in 1...6 {
            let mix = SetValueScrubRuler.scrollMix(elapsed: short * Double(step) / 8, duration: short)
            XCTAssertGreaterThan(mix, previous)
            XCTAssertLessThan(mix, 1)
            previous = mix
        }
        // The selected tick starts where the tape was and arrives on the new value.
        XCTAssertEqual(SetValueScrubRuler.scrolled(from: 335, to: 345, elapsed: 0, duration: longer), 335)
        let midway = SetValueScrubRuler.scrolled(from: 335, to: 345, elapsed: longer * 0.25, duration: longer)
        XCTAssertGreaterThan(midway, 335)
        XCTAssertLessThan(midway, 345)
        XCTAssertEqual(SetValueScrubRuler.scrolled(from: 6, to: 15, elapsed: short * 2, duration: short), 15)
    }

    func testScaleLabelsStayWhenTheValueIsOffTheNewStep() {
        let pounds = (minimum: 0.0, maximum: FitnessRulerUnit.pounds.maximum)
        // 405 is on the 5 lb grid. The 25 lb scale's ticks used to be anchored
        // at 405, so none of them were a round label and the neighbors vanished.
        let coarse = SetValueScrubRuler.scaleLabelValues(around: 405, step: 25, reach: 200, minimum: pounds.minimum, maximum: pounds.maximum)
        XCTAssertEqual(coarse, [250, 375, 500])
        let row = SetValueScrubRuler.scaleLabelValues(around: 405, step: 5, reach: 80, minimum: pounds.minimum, maximum: pounds.maximum)
        XCTAssertEqual(row, [325, 350, 375, 400, 425, 450, 475])
        let fine = SetValueScrubRuler.scaleLabelValues(around: 405, step: 2.5, reach: 30, minimum: pounds.minimum, maximum: pounds.maximum)
        XCTAssertTrue(fine.contains(400))
        XCTAssertTrue(fine.contains(412.5))
        XCTAssertTrue(fine.contains(387.5))
        let reps = SetValueScrubRuler.scaleLabelValues(around: 6, step: 1, reach: 12, minimum: 1, maximum: FitnessRulerUnit.reps.maximum)
        XCTAssertEqual(reps, [5, 10, 15])

        // A number both scales share stays fully visible while the zoom runs.
        XCTAssertEqual(SetValueScrubRuler.scaleLabelAlpha(onOld: true, onNew: true, mix: 0.4), 1)
        XCTAssertEqual(SetValueScrubRuler.scaleLabelAlpha(onOld: false, onNew: true, mix: 0), 0)
        XCTAssertEqual(SetValueScrubRuler.scaleLabelAlpha(onOld: false, onNew: true, mix: 1), 1)
        XCTAssertEqual(SetValueScrubRuler.scaleLabelAlpha(onOld: true, onNew: false, mix: 0), 1)
        XCTAssertEqual(SetValueScrubRuler.scaleLabelAlpha(onOld: true, onNew: false, mix: 0.5), 0.25)
        XCTAssertEqual(SetValueScrubRuler.scaleLabelAlpha(onOld: true, onNew: false, mix: 1), 0)
    }

    func testEffortAndDistanceStopAtTheirEnds() {
        var effort = SetValueScrub(kind: .percent, value: 99)
        let change = effort.drag(by: effort.pointsPerStep * 3)
        XCTAssertEqual(effort.value, 100)
        XCTAssertTrue(change.hitLimit)
        var miles = SetValueScrub(kind: .miles, value: 3)
        _ = miles.drag(by: miles.pointsPerStep)
        XCTAssertEqual(miles.value, 3.1, accuracy: 1e-9)
        XCTAssertEqual(SetValueScrub.display(3.1, kind: .miles).value, "3.1")
        XCTAssertEqual(SetValueScrub.stepLabel(300, kind: .minutes), "5m")
        XCTAssertEqual(SetValueScrub.stepLabel(5, kind: .seconds), "5s")
    }
}
