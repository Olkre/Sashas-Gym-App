import CoreGraphics
import ImageIO
import XCTest
@testable import FastGym

/// Form check math on synthetic skeletons: angles, rep counting and the per-lift checks.
final class LiftFormAnalysisTests: XCTestCase {
    // MARK: - Geometry

    func testJointAngles() {
        XCTAssertEqual(PoseMath.angle(CGPoint(x: 0, y: -1), vertex: .zero, CGPoint(x: 1, y: 0))!, 90, accuracy: 0.001)
        XCTAssertEqual(PoseMath.angle(CGPoint(x: 0, y: -1), vertex: .zero, CGPoint(x: 0, y: 1))!, 180, accuracy: 0.001)
        XCTAssertEqual(PoseMath.angle(CGPoint(x: 1, y: 0), vertex: .zero, CGPoint(x: 1, y: -1))!, 45, accuracy: 0.001)
        XCTAssertNil(PoseMath.angle(.zero, vertex: .zero, CGPoint(x: 1, y: 0)))
    }

    func testLeanFromVertical() {
        // y grows downward: the upper point is above the lower one.
        XCTAssertEqual(PoseMath.lean(from: CGPoint(x: 0, y: 1), to: .zero, facing: 1)!, 0, accuracy: 0.001)
        XCTAssertEqual(PoseMath.lean(from: CGPoint(x: 0, y: 1), to: CGPoint(x: 1, y: 0), facing: 1)!, 45, accuracy: 0.001)
        XCTAssertEqual(PoseMath.lean(from: CGPoint(x: 0, y: 1), to: CGPoint(x: 1, y: 0), facing: -1)!, -45, accuracy: 0.001)
        XCTAssertEqual(PoseMath.lean(from: .zero, to: CGPoint(x: 1, y: 0), facing: 1)!, 90, accuracy: 0.001)
    }

    func testAnglesUseTrueProportionsInPortraitFrames() {
        // A right angle drawn in a 9:16 frame looks squashed in normalized coordinates.
        let aspect = 9.0 / 16
        let frame = PoseFrame(time: 0, aspect: aspect, joints: [
            .leftHip: CGPoint(x: 0.5, y: 0.3),
            .leftKnee: CGPoint(x: 0.5, y: 0.5),
            .leftAnkle: CGPoint(x: 0.5 + 0.2 / aspect, y: 0.5),
        ])
        XCTAssertEqual(frame.kneeAngle!, 90, accuracy: 0.001)
        XCTAssertEqual(frame.distance(.leftKnee, .leftAnkle)!, 0.2, accuracy: 0.0001)
    }

    func testGuessesLiftFromExerciseName() {
        XCTAssertEqual(LiftKind.guess(exerciseName: "Back Squat"), .squat)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Goblet squat"), .squat)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Присідання зі штангою"), .squat)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Flat Bench Press"), .bench)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Incline dumbbell bench press"), .bench)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Жим лежачи"), .bench)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Deadlift"), .deadlift)
        XCTAssertEqual(LiftKind.guess(exerciseName: "Romanian Deadlift"), .deadlift)
        XCTAssertEqual(LiftKind.guess(exerciseName: "DB RDL"), .deadlift)
        XCTAssertNil(LiftKind.guess(exerciseName: "Bulgarian Split Squat"), "Single-leg squats don't fit the squat checks")
        XCTAssertNil(LiftKind.guess(exerciseName: "Bench Dip"))
        XCTAssertNil(LiftKind.guess(exerciseName: "Hurdle hops"))
        XCTAssertNil(LiftKind.guess(exerciseName: "Lat Pulldown"))
    }

    func testClassicBarbellLiftIsThePlainestChoice() {
        let squats = ["Hack Squat", "Smith Squat", "Barbell Squat", "Goblet squat"]
        XCTAssertEqual(squats.min { LiftKind.variationScore(exerciseName: $0) < LiftKind.variationScore(exerciseName: $1) }, "Barbell Squat")
        XCTAssertLessThan(LiftKind.variationScore(exerciseName: "Deadlift"), LiftKind.variationScore(exerciseName: "Romanian Deadlift"))
        XCTAssertLessThan(LiftKind.variationScore(exerciseName: "Bench Press"), LiftKind.variationScore(exerciseName: "Incline Smith bench press"))
    }

    func testCameraViewFromShoulderWidth() {
        let side = (0..<5).map { sideFrame(time: Double($0) / 30, shin: 0, thigh: 0, torso: 0) }
        XCTAssertEqual(CameraView.classify(side), .side)
        let front = (0..<5).map { frontSquatFrame(time: Double($0) / 30, depth: 0, kneesIn: false) }
        XCTAssertEqual(CameraView.classify(front), .front)
        XCTAssertEqual(CameraView.classify(front.prefix(2)), .unknown)
    }

    // MARK: - Rep counting

    func testCountsRepsStartingAtTheTop() {
        var counter = RepCounter(minimumRange: 0.1)
        var reps: [RepCounter.Rep] = []
        for (index, value) in wave(reps: 4, top: 1, bottom: 0).enumerated() {
            if let rep = counter.add(value, at: index) { reps.append(rep) }
        }
        XCTAssertEqual(counter.count, 4)
        XCTAssertEqual(reps.count, 4)
        for rep in reps {
            XCTAssertNotNil(rep.start)
            XCTAssertLessThan(rep.start!, rep.bottom)
            XCTAssertLessThan(rep.bottom, rep.top)
        }
    }

    func testCountsRepsStartingAtTheBottom() {
        // Deadlifts start on the floor: the first rep has no descent.
        var counter = RepCounter(minimumRange: 0.1)
        var reps: [RepCounter.Rep] = []
        let values = Array(repeating: 0.0, count: 10) + (0..<20).map { Double($0) / 19 } + wave(reps: 2, top: 1, bottom: 0)
        for (index, value) in values.enumerated() {
            if let rep = counter.add(value, at: index) { reps.append(rep) }
        }
        XCTAssertEqual(reps.count, 3)
        XCTAssertNil(reps[0].start)
        XCTAssertNotNil(reps[1].start)
    }

    func testIgnoresJitterAndHalfReps() {
        var counter = RepCounter(minimumRange: 0.2)
        // Small wobble while standing never makes a rep.
        for index in 0..<120 { _ = counter.add(1 + 0.05 * sin(Double(index) / 3), at: index) }
        XCTAssertEqual(counter.count, 0)

        // One full rep, then a rep that only goes a third of the way down.
        var full = RepCounter(minimumRange: 0.2)
        let values = wave(reps: 1, top: 1, bottom: 0) + wave(reps: 1, top: 1, bottom: 0.66)
        for (index, value) in values.enumerated() { _ = full.add(value, at: index) }
        XCTAssertEqual(full.count, 1)
    }

    // MARK: - Squat

    func testDeepSideSquatsCountAndPassDepth() {
        let analyzer = LiftFormAnalyzer(lift: .squat)
        squatSet(reps: 3, bottomThigh: 100).forEach { analyzer.add($0) }
        let summary = analyzer.finish()
        XCTAssertEqual(summary.reps.count, 3)
        XCTAssertEqual(summary.view, .side)
        for rep in summary.reps {
            XCTAssertEqual(rep.feedback.first { $0.check == .depth }?.level, .good)
            XCTAssertGreaterThan(rep.depth ?? -1, 0)
            XCTAssertEqual(rep.feedback.first { $0.check == .torsoLean }?.level, .good)
            XCTAssertEqual(rep.feedback.first { $0.check == .hipsRiseFirst }?.level, .good)
            XCTAssertEqual(rep.ascentSeconds, 1, accuracy: 0.2)
            XCTAssertEqual(rep.descentSeconds ?? 0, 1, accuracy: 0.2)
            XCTAssertNil(rep.feedback.first { $0.check == .kneesIn }, "Knee tracking needs a front view")
        }
        XCTAssertTrue(summary.tips.contains { $0.check == .filmFromFront })
    }

    // MARK: - Detecting the lift

    func testDetectsTheLiftFromPosture() {
        XCTAssertEqual(LiftKind.detect(in: squatSet(reps: 3, bottomThigh: 100)), .squat)
        XCTAssertEqual(LiftKind.detect(in: frontSquatSet(kneesIn: false)), .squat)
        XCTAssertEqual(LiftKind.detect(in: deadliftSet(hipsShootUp: false)), .deadlift)
        XCTAssertEqual(LiftKind.detect(in: benchSet(rightLag: 0)), .bench)
        XCTAssertNil(LiftKind.detect(in: []))
    }

    func testWalkingUpWithHandsDownStillReadsAsASquat() {
        // 8 s standing with the hands hanging, then the bar on the back for 3 squats.
        let walk = timeline([(0, 0, 0, 0), (8, 0, 0, 0)], wristsOverFeet: true)
        let set = squatSet(reps: 3, bottomThigh: 100).map { PoseFrame(time: $0.time + 8.1, aspect: $0.aspect, joints: $0.joints) }
        XCTAssertEqual(LiftKind.posture(of: walk), .deadlift, "Hands hanging alone looks like a deadlift")
        XCTAssertEqual(LiftKind.detect(in: walk + set), .squat)
    }

    func testLyingSideOnReadsAsBench() {
        // Side on, lying flat: shoulders level with the hips, arms pointing up.
        let frames = (0..<12).map { index in
            normalized(time: Double(index) / fps, [
                .leftShoulder: CGPoint(x: 0.3, y: 0.6), .rightShoulder: CGPoint(x: 0.31, y: 0.6),
                .leftHip: CGPoint(x: 0.56, y: 0.62), .rightHip: CGPoint(x: 0.57, y: 0.62),
                .leftWrist: CGPoint(x: 0.3, y: 0.4 + 0.01 * Double(index)), .rightWrist: CGPoint(x: 0.31, y: 0.4 + 0.01 * Double(index)),
            ])
        }
        XCTAssertEqual(LiftKind.posture(of: frames), .bench)
        XCTAssertNil(LiftKind.posture(of: frames.prefix(5)), "Too few frames to tell")
    }

    // MARK: - Trimming to the set

    func testTrimCutsSetupAndAStrayDipBeforeTheSet() {
        // Standing around, one dip (bending for chalk) at 5 s, a long pause, then 3 squats at 17 s, then walking off.
        var keys: [Key] = [(0, 0, 0, 0), (5, 0, 0, 0), (6, 35, 100, 40), (7, 0, 0, 0), (17, 0, 0, 0)]
        var time = 17.0
        for _ in 0..<3 {
            keys += [(time + 1, 35, 100, 40), (time + 2, 0, 0, 0), (time + 2.7, 0, 0, 0)]
            time += 2.7
        }
        keys.append((time + 8, 0, 0, 0))
        let analyzer = LiftFormAnalyzer(lift: .squat)
        timeline(keys).forEach { analyzer.add($0) }
        XCTAssertEqual(analyzer.finish().reps.count, 4, "The dip counts until the set is trimmed")

        guard let trimmed = analyzer.trimmedToSet() else { return XCTFail("Expected the setup to be cut") }
        XCTAssertEqual(trimmed.range.lowerBound, 16, accuracy: 0.2)
        XCTAssertEqual(trimmed.range.upperBound, 17 + 2.7 * 2 + 2 + 1, accuracy: 0.3)
        XCTAssertEqual(trimmed.analyzer.finish().reps.count, 3)
        XCTAssertEqual(trimmed.analyzer.frames.first?.time ?? 0, 16, accuracy: 0.05)
    }

    func testTrimLeavesATightClipAlone() {
        let analyzer = LiftFormAnalyzer(lift: .squat)
        squatSet(reps: 3, bottomThigh: 100).forEach { analyzer.add($0) }
        XCTAssertNil(analyzer.trimmedToSet())
    }

    func testTrimUsesRecordingEdgesWhenTheLifterIsOutOfFrame() throws {
        let frames = squatSet(reps: 3, bottomThigh: 100).map { frame in
            PoseFrame(time: frame.time + 10, aspect: frame.aspect, joints: frame.joints)
        }
        let result = LiftFormAnalyzer.analyze(frames, lift: .squat, recording: 0...40)
        let set = try XCTUnwrap(result.setRange)
        XCTAssertLessThan(set.lowerBound, 10)
        XCTAssertGreaterThan(set.lowerBound, 8)
        XCTAssertLessThan(set.upperBound, 25)
        XCTAssertEqual(result.analyzer.finish().reps.count, 3)
    }

    func testTrimKeepsTheWholeClipWhenPosesAreSparse() {
        let frames = squatSet(reps: 3, bottomThigh: 100).map { frame in
            PoseFrame(time: frame.time * 8 + 10, aspect: frame.aspect, joints: frame.joints)
        }
        let result = LiftFormAnalyzer.analyze(frames, lift: .squat, recording: 0...60)
        XCTAssertEqual(result.analyzer.finish().reps.count, 3)
        XCTAssertNil(result.setRange)
    }

    func testBenchTrackingPrefersTheLifterToAStandingSpotter() {
        let lifter = normalized(time: 0, [
            .leftShoulder: CGPoint(x: 0.4, y: 0.6), .leftHip: CGPoint(x: 0.62, y: 0.63),
            .leftWrist: CGPoint(x: 0.38, y: 0.43), .leftElbow: CGPoint(x: 0.34, y: 0.55),
        ])
        let spotter = sideFrame(time: 0, shin: 0, thigh: 0, torso: 0, wristsOverFeet: true)
        XCTAssertGreaterThan(BodyPoseDetector.size(of: spotter), BodyPoseDetector.size(of: lifter))
        XCTAssertEqual(BodyPoseDetector.lifter(in: [spotter, lifter], lift: .bench), lifter)
        XCTAssertNil(BodyPoseDetector.lifter(in: [spotter], lift: .bench))

        var reaching = spotter
        reaching.joints[.leftWrist]?.y = 0.1
        reaching.joints[.rightWrist]?.y = 0.1
        XCTAssertNil(BodyPoseDetector.lifter(in: [reaching], lift: .bench))
        XCTAssertEqual(BodyPoseDetector.lifter(in: [reaching, lifter], lift: .bench), lifter)
    }

    func testBenchTrackingKeepsItsLifterAndAcceptsAHeadOnPose() throws {
        var lifter = try XCTUnwrap(benchSet(rightLag: 0).first)
        lifter.joints[.leftHip]?.y = 0.72
        lifter.joints[.rightHip]?.y = 0.72
        XCTAssertEqual(BodyPoseDetector.lifter(in: [lifter], lift: .bench), lifter)

        var other = lifter
        other.joints = lifter.joints.mapValues { CGPoint(x: $0.x * 0.8 - 0.25, y: $0.y - 0.2) }
        XCTAssertNil(BodyPoseDetector.lifter(in: [other], lift: .bench, following: lifter))
        XCTAssertEqual(BodyPoseDetector.lifter(in: [other, lifter], lift: .bench, following: lifter), lifter)
    }

    func testBenchRepDoesNotBridgeMissingPoses() {
        let frames = wave(reps: 1, top: 0.3, bottom: 0.47).enumerated().map { index, y in
            PoseFrame(time: Double(index) / fps + (index > 22 ? 2 : 0), aspect: aspect,
                      joints: [:], movement: .init(lift: .bench, imagePoint: CGPoint(x: 0.5, y: y)))
        }
        XCTAssertTrue(LiftFormAnalyzer.analyze(frames, lift: .bench).analyzer.finish().reps.isEmpty)
    }

    func testMainSetIsTheBiggestRunOfReps() {
        func rep(_ number: Int, _ start: Double) -> LiftRep {
            LiftRep(number: number, startTime: start, bottomTime: start + 1, lockoutTime: start + 2, bottomAngle: nil, depth: nil, feedback: [])
        }
        // A stray rep, then three reps with 3 s breaths (a long pause between deadlift reps still counts), then another stray.
        let reps = [rep(1, 0), rep(2, 20), rep(3, 25), rep(4, 30), rep(5, 50)]
        XCTAssertEqual(LiftSetTrim.mainSet(reps).map(\.number), [2, 3, 4])
        XCTAssertEqual(LiftSetTrim.range(for: reps, recording: 0...60), 19...33)
        XCTAssertEqual(LiftSetTrim.mainSet([rep(1, 0), rep(2, 20)]).map(\.number), [1], "A tie keeps the earlier rep")
        XCTAssertNil(LiftSetTrim.range(for: [], recording: 0...10))
    }

    func testShallowSquatsAreAboveParallel() {
        let analyzer = LiftFormAnalyzer(lift: .squat)
        squatSet(reps: 2, bottomThigh: 55).forEach { analyzer.add($0) }
        let summary = analyzer.finish()
        XCTAssertEqual(summary.reps.count, 2)
        let depth = summary.findings.first { $0.feedback.check == .depth }
        XCTAssertEqual(depth?.feedback.level, .caution)
        XCTAssertEqual(depth?.reps, [1, 2])
        XCTAssertEqual(summary.findings.first?.feedback.level, .caution, "Cautions sort first")
    }

    func testFrontSquatFlagsKneesCavingIn() {
        let analyzer = LiftFormAnalyzer(lift: .squat)
        frontSquatSet(kneesIn: true).forEach { analyzer.add($0) }
        let summary = analyzer.finish()
        XCTAssertEqual(summary.view, .front)
        XCTAssertEqual(summary.reps.count, 2)
        XCTAssertEqual(summary.findings.first { $0.feedback.check == .kneesIn }?.feedback.level, .caution)
        XCTAssertNil(summary.findings.first { $0.feedback.check == .depth }, "Depth needs a side view")
        XCTAssertTrue(summary.tips.contains { $0.check == .filmFromSide })

        let good = LiftFormAnalyzer(lift: .squat)
        frontSquatSet(kneesIn: false).forEach { good.add($0) }
        XCTAssertEqual(good.finish().findings.first { $0.feedback.check == .kneesIn }?.feedback.level, .good)
    }

    // MARK: - Deadlift

    func testDeadliftHipsRisingFirst() {
        let bad = LiftFormAnalyzer(lift: .deadlift)
        deadliftSet(hipsShootUp: true).forEach { bad.add($0) }
        let badSummary = bad.finish()
        XCTAssertEqual(badSummary.reps.count, 2)
        XCTAssertNil(badSummary.reps[0].startTime, "The first pull starts from the floor")
        let rise = badSummary.findings.first { $0.feedback.check == .hipsRiseFirst }
        XCTAssertEqual(rise?.feedback.level, .caution)
        XCTAssertGreaterThan(rise?.feedback.value ?? 0, LiftFormEvaluator.deadliftHipsRiseFirst)
        XCTAssertEqual(badSummary.findings.first { $0.feedback.check == .lockout }?.feedback.level, .good)

        let good = LiftFormAnalyzer(lift: .deadlift)
        deadliftSet(hipsShootUp: false).forEach { good.add($0) }
        let goodSummary = good.finish()
        XCTAssertEqual(goodSummary.reps.count, 2)
        XCTAssertEqual(goodSummary.findings.first { $0.feedback.check == .hipsRiseFirst }?.feedback.level, .good)
        XCTAssertEqual(goodSummary.findings.first { $0.feedback.check == .barDrift }?.feedback.level, .good)
    }

    func testDeadliftSoftLockoutAndLeaningBack() {
        let soft = LiftFormAnalyzer(lift: .deadlift)
        deadliftSet(hipsShootUp: false, top: (shin: 5, thigh: 25, torso: 25)).forEach { soft.add($0) }
        XCTAssertEqual(soft.finish().findings.first { $0.feedback.check == .lockout }?.feedback.level, .caution)

        let back = LiftFormAnalyzer(lift: .deadlift)
        deadliftSet(hipsShootUp: false, top: (shin: 0, thigh: 0, torso: -20)).forEach { back.add($0) }
        let summary = back.finish()
        XCTAssertEqual(summary.findings.first { $0.feedback.check == .leanBack }?.feedback.level, .caution)
    }

    // MARK: - Bench

    func testBenchUnevenLockout() {
        let uneven = LiftFormAnalyzer(lift: .bench)
        benchSet(rightLag: 0.06).forEach { uneven.add($0) }
        let summary = uneven.finish()
        XCTAssertEqual(summary.view, .front)
        XCTAssertEqual(summary.reps.count, 3)
        let finding = summary.findings.first { $0.feedback.check == .unevenLockout }
        XCTAssertEqual(finding?.feedback.level, .caution)
        XCTAssertEqual(finding?.feedback.side, .right)
        XCTAssertEqual(summary.findings.first { $0.feedback.check == .lockout }?.feedback.level, .good)

        let even = LiftFormAnalyzer(lift: .bench)
        benchSet(rightLag: 0).forEach { even.add($0) }
        XCTAssertEqual(even.finish().findings.first { $0.feedback.check == .unevenLockout }?.feedback.level, .good)
    }

    // MARK: - Summary

    func testSummaryRollsUpWorstResultAndSlowdown() {
        func rep(_ number: Int, ascent: Double, depth: FormFeedback.Level) -> LiftRep {
            LiftRep(number: number, startTime: Double(number) * 3, bottomTime: Double(number) * 3 + 1,
                    lockoutTime: Double(number) * 3 + 1 + ascent, bottomAngle: 80, depth: nil,
                    feedback: [FormFeedback(check: .depth, level: depth, value: depth == .caution ? -0.4 : 0.1)])
        }
        let summary = LiftFormSummary(lift: .squat, view: .angled, reps: [
            rep(1, ascent: 1, depth: .good),
            rep(2, ascent: 1.1, depth: .caution),
            rep(3, ascent: 1.2, depth: .good),
            rep(4, ascent: 1.8, depth: .caution),
        ])
        let depth = summary.findings.first { $0.feedback.check == .depth }
        XCTAssertEqual(depth?.feedback.level, .caution)
        XCTAssertEqual(depth?.reps, [2, 4])
        XCTAssertEqual(depth?.measured, 4)
        XCTAssertEqual(summary.tips.first { $0.check == .slowdown }?.value ?? 0, 1.8, accuracy: 0.001)
        XCTAssertEqual(summary.averageAscent ?? 0, 1.275, accuracy: 0.001)

        let steady = LiftFormSummary(lift: .squat, view: .angled, reps: [rep(1, ascent: 1, depth: .good), rep(2, ascent: 1, depth: .good), rep(3, ascent: 1.1, depth: .good)])
        XCTAssertFalse(steady.tips.contains { $0.check == .slowdown })
    }

    func testEveryCheckHasUkrainianText() {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }
        for check in FormFeedback.Check.allCases {
            for level in [FormFeedback.Level.good, .info, .caution] {
                let feedback = FormFeedback(check: check, level: level, value: 42, side: .left)
                AppLanguage.current = .english
                let english = (feedback.title, feedback.detail(for: .squat), feedback.detail(for: .bench))
                AppLanguage.current = .ukrainian
                let ukrainian = (feedback.title, feedback.detail(for: .squat), feedback.detail(for: .bench))
                XCTAssertNotEqual(english.0, ukrainian.0, "\(check) \(level) title")
                XCTAssertNotEqual(english.1, ukrainian.1, "\(check) \(level) detail")
                XCTAssertNotEqual(english.2, ukrainian.2, "\(check) \(level) bench detail")
            }
        }
    }

    // MARK: - Video helpers

    func testVideoOrientationFromTransform() {
        let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        XCTAssertEqual(LiftFormVideo.orientation(for: portrait), .right)
        XCTAssertEqual(LiftFormVideo.orientation(for: .identity), .up)
        XCTAssertEqual(LiftFormVideo.orientation(for: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)), .down)
        XCTAssertEqual(LiftFormVideo.uprightSize(CGSize(width: 1920, height: 1080), orientation: .right), CGSize(width: 1080, height: 1920))
        XCTAssertEqual(LiftFormVideo.uprightSize(CGSize(width: 1920, height: 1080), orientation: .up), CGSize(width: 1920, height: 1080))
    }

    func testNearestFrameLookup() {
        let frames = [0.0, 0.05, 0.1, 0.4].map { PoseFrame(time: $0, aspect: 1, joints: [:]) }
        XCTAssertEqual(LiftFormReportViewController.nearestFrame(frames, to: -1), 0)
        XCTAssertEqual(LiftFormReportViewController.nearestFrame(frames, to: 0.06), 1)
        XCTAssertEqual(LiftFormReportViewController.nearestFrame(frames, to: 0.3), 3)
        XCTAssertEqual(LiftFormReportViewController.nearestFrame(frames, to: 9), 3)
        XCTAssertNil(LiftFormReportViewController.nearestFrame([], to: 0))
    }

    @MainActor
    func testMovementChartFitsShortSetsAndScrollsLongSetsHorizontally() {
        let chart = LiftFormChartScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 140))
        func plot(duration: Double) {
            let frames = [0, duration / 2, duration].map { PoseFrame(time: $0, aspect: 1, joints: [:]) }
            chart.set(frames: frames, heights: [0, 1, 0], reps: [])
            chart.layoutIfNeeded()
        }
        plot(duration: 5)
        XCTAssertEqual(chart.contentSize.width, chart.bounds.width, accuracy: 0.5)
        plot(duration: 32)
        XCTAssertGreaterThan(chart.contentSize.width, chart.bounds.width)
        XCTAssertEqual(chart.contentSize.height, chart.bounds.height, accuracy: 0.5)
    }

    // MARK: - Synthetic lifters

    private let fps = 30.0
    private let aspect = 0.75

    /// A cosine wave: `reps` full reps from top to bottom and back, 30 samples each, with pauses at the top.
    private func wave(reps: Int, top: Double, bottom: Double) -> [Double] {
        var values = Array(repeating: top, count: 8)
        for _ in 0..<reps {
            values += (0..<30).map { bottom + (top - bottom) * (0.5 + 0.5 * cos(Double($0) / 29 * 2 * .pi)) }
            values += Array(repeating: top, count: 8)
        }
        return values
    }

    /// Side-on lifter facing right. Angles in degrees from vertical: the shin tips
    /// forward, the thigh tips back from the knee, the torso tips forward from the hips.
    private func sideFrame(time: Double, shin: Double, thigh: Double, torso: Double, wristsOverFeet: Bool = false) -> PoseFrame {
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let ankle = CGPoint(x: 0.3, y: 0.9)
        let knee = CGPoint(x: ankle.x + 0.2 * sin(rad(shin)), y: ankle.y - 0.2 * cos(rad(shin)))
        let hip = CGPoint(x: knee.x - 0.2 * sin(rad(thigh)), y: knee.y - 0.2 * cos(rad(thigh)))
        let shoulder = CGPoint(x: hip.x + 0.25 * sin(rad(torso)), y: hip.y - 0.25 * cos(rad(torso)))
        let wrist = wristsOverFeet ? CGPoint(x: ankle.x + 0.03, y: shoulder.y + 0.28) : CGPoint(x: shoulder.x + 0.03, y: shoulder.y + 0.04)
        let elbow = CGPoint(x: (shoulder.x + wrist.x) / 2 - 0.02, y: (shoulder.y + wrist.y) / 2)
        var joints: [PoseJoint: CGPoint] = [
            .neck: shoulder,
            .nose: CGPoint(x: shoulder.x + 0.04, y: shoulder.y - 0.08),
        ]
        for (left, right, point) in [
            (PoseJoint.leftAnkle, PoseJoint.rightAnkle, ankle), (.leftKnee, .rightKnee, knee), (.leftHip, .rightHip, hip),
            (.leftShoulder, .rightShoulder, shoulder), (.leftElbow, .rightElbow, elbow), (.leftWrist, .rightWrist, wrist),
        ] {
            joints[left] = point
            joints[right] = CGPoint(x: point.x + 0.008, y: point.y)
        }
        return normalized(time: time, joints)
    }

    /// Scaled (true-proportion) points → normalized frame.
    private func normalized(time: Double, _ joints: [PoseJoint: CGPoint]) -> PoseFrame {
        PoseFrame(time: time, aspect: aspect, joints: joints.mapValues { CGPoint(x: $0.x / aspect, y: $0.y) })
    }

    private typealias Key = (time: Double, shin: Double, thigh: Double, torso: Double)

    private func timeline(_ keys: [Key], wristsOverFeet: Bool = false) -> [PoseFrame] {
        guard let end = keys.last?.time else { return [] }
        return stride(from: 0, through: end, by: 1 / fps).map { time in
            let next = keys.firstIndex { $0.time >= time } ?? keys.count - 1
            let a = keys[max(0, next - 1)], b = keys[next]
            let t = b.time > a.time ? (time - a.time) / (b.time - a.time) : 1
            func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
            return sideFrame(time: time, shin: mix(a.shin, b.shin), thigh: mix(a.thigh, b.thigh), torso: mix(a.torso, b.torso), wristsOverFeet: wristsOverFeet)
        }
    }

    private func squatSet(reps: Int, bottomThigh: Double) -> [PoseFrame] {
        var keys: [Key] = [(0, 0, 0, 0), (0.5, 0, 0, 0)]
        var time = 0.5
        for _ in 0..<reps {
            keys.append((time + 1, 35, bottomThigh, 40))
            keys.append((time + 2, 0, 0, 0))
            keys.append((time + 2.7, 0, 0, 0))
            time += 2.7
        }
        return timeline(keys)
    }

    private func deadliftSet(hipsShootUp: Bool, top: (shin: Double, thigh: Double, torso: Double) = (0, 0, 0)) -> [PoseFrame] {
        let floor: (Double, Double, Double) = (25, 70, 60)
        let middle: (Double, Double, Double) = hipsShootUp ? (10, 30, 80) : (10, 40, 60)
        var keys: [Key] = [(0, floor.0, floor.1, floor.2), (0.5, floor.0, floor.1, floor.2)]
        var time = 0.5
        for rep in 0..<2 {
            if rep > 0 {
                keys.append((time + 1, floor.0, floor.1, floor.2))
                keys.append((time + 1.3, floor.0, floor.1, floor.2))
                time += 1.3
            }
            keys.append((time + 0.5, middle.0, middle.1, middle.2))
            keys.append((time + 1, top.shin, top.thigh, top.torso))
            keys.append((time + 1.7, top.shin, top.thigh, top.torso))
            time += 1.7
        }
        return timeline(keys, wristsOverFeet: true)
    }

    /// Facing the camera. `depth` 0 standing, 1 bottom; knees either push out or cave in under load.
    private func frontSquatFrame(time: Double, depth p: Double, kneesIn: Bool) -> PoseFrame {
        let hipY = 0.5 + 0.15 * p, kneeY = 0.7 + 0.05 * p
        let kneeHalfWidth = kneesIn ? 0.08 - 0.05 * p : 0.08 + 0.04 * p
        return normalized(time: time, [
            .nose: CGPoint(x: 0.5, y: hipY - 0.33), .neck: CGPoint(x: 0.5, y: hipY - 0.25),
            .leftShoulder: CGPoint(x: 0.6, y: hipY - 0.25), .rightShoulder: CGPoint(x: 0.4, y: hipY - 0.25),
            .leftHip: CGPoint(x: 0.56, y: hipY), .rightHip: CGPoint(x: 0.44, y: hipY),
            .leftKnee: CGPoint(x: 0.5 + kneeHalfWidth, y: kneeY), .rightKnee: CGPoint(x: 0.5 - kneeHalfWidth, y: kneeY),
            .leftAnkle: CGPoint(x: 0.6, y: 0.9), .rightAnkle: CGPoint(x: 0.4, y: 0.9),
            .leftWrist: CGPoint(x: 0.66, y: hipY - 0.27), .rightWrist: CGPoint(x: 0.34, y: hipY - 0.27),
        ])
    }

    private func frontSquatSet(kneesIn: Bool) -> [PoseFrame] {
        let depths = wave(reps: 2, top: 0, bottom: 1)
        return depths.enumerated().map { frontSquatFrame(time: Double($0.offset) / fps, depth: $0.element, kneesIn: kneesIn) }
    }

    /// Lying on a bench, filmed from the feet. `p` 0 at lockout, 1 at the chest.
    private func benchSet(rightLag: Double) -> [PoseFrame] {
        wave(reps: 3, top: 0, bottom: 1).enumerated().map { index, p in
            let wristY = 0.3 + 0.25 * p
            let lag = rightLag * (1 - p)
            let leftWrist = CGPoint(x: 0.62, y: wristY), rightWrist = CGPoint(x: 0.38, y: wristY + lag)
            let leftShoulder = CGPoint(x: 0.6, y: 0.6), rightShoulder = CGPoint(x: 0.4, y: 0.6)
            return normalized(time: Double(index) / fps, [
                .leftShoulder: leftShoulder, .rightShoulder: rightShoulder,
                .leftHip: CGPoint(x: 0.58, y: 0.8), .rightHip: CGPoint(x: 0.42, y: 0.8),
                .leftElbow: CGPoint(x: (leftShoulder.x + leftWrist.x) / 2 + 0.1 * p, y: (leftShoulder.y + leftWrist.y) / 2),
                .rightElbow: CGPoint(x: (rightShoulder.x + rightWrist.x) / 2 - 0.1 * p, y: (rightShoulder.y + rightWrist.y) / 2),
                .leftWrist: leftWrist, .rightWrist: rightWrist,
            ])
        }
    }
}
