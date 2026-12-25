import CoreGraphics
import XCTest
@testable import FastGym

/// The ideal-form ghost: keyframed 3D poses, fitting them to a lifter, and syncing them to the rep.
final class LiftFormIdealTests: XCTestCase {
    /// A taller-than-typical body, so nothing passes only because of the default proportions.
    private let body = BodyProportions.typical.scaled(0.8)

    // MARK: - Ideal poses

    func testSquatBottomIsBelowParallelWithKneesOutOverTheToesAndBarOverMidfoot() {
        let pose = IdealMotion.squat(s: 1, body: body)
        let hip = pose[.leftHip]!, knee = pose[.leftKnee]!, ankle = pose[.leftAnkle]!
        XCTAssertLessThan(hip.y, knee.y, "hip crease below the knee")
        XCTAssertGreaterThan(knee.x, 0.45 * body.shin, "knees travel forward over the toes")
        XCTAssertGreaterThan(abs(knee.z), abs(ankle.z), "knees track out with the toes")
        let shoulders = middle(pose, .leftShoulder)
        XCTAssertEqual(shoulders.x, IdealMotion.midfoot * body.shin, accuracy: 0.002, "bar stays over midfoot")
        let lean = leanDegrees(from: pose[.root]!, to: shoulders)
        XCTAssertGreaterThan(lean, 15)
        XCTAssertLessThan(lean, IdealMotion.squatMaxLean)
        // Neutral spine: the head continues the torso line.
        XCTAssertEqual(leanDegrees(from: shoulders, to: pose[.nose]!), lean + 20, accuracy: 10)
    }

    func testSquatAndDeadliftTopsStandTall() {
        for lift in [LiftKind.squat, .deadlift] {
            let frame = sideFrame(IdealMotion.pose(lift, s: 0, ascending: false, body: body))
            XCTAssertGreaterThan(frame.kneeAngle!, 175, "\(lift)")
            XCTAssertGreaterThan(frame.hipAngle!, 175, "\(lift)")
            let lean = frame.forwardLean(facing: 1)!
            XCTAssertGreaterThanOrEqual(lean, 0, "\(lift) never leans back at the top")
            XCTAssertLessThan(lean, 5, "\(lift)")
        }
    }

    func testDeadliftSetupHasHipsBetweenKneesAndShouldersWithTheBarOverMidfoot() {
        let pose = IdealMotion.deadlift(s: 1, body: body)
        let hip = pose[.leftHip]!.y, knee = pose[.leftKnee]!.y, shoulder = pose[.leftShoulder]!.y
        XCTAssertGreaterThan(hip, knee)
        XCTAssertLessThan(hip, shoulder)
        XCTAssertGreaterThan(pose[.leftShoulder]!.x, pose[.leftWrist]!.x, "shoulders just in front of the bar")
        for s in stride(from: 0.0, through: 1, by: 0.1) {
            let wrist = IdealMotion.deadlift(s: s, body: body)[.leftWrist]!
            XCTAssertEqual(wrist.x, IdealMotion.midfoot * body.shin, accuracy: 1e-9, "bar path is vertical over midfoot")
        }
        XCTAssertEqual(pose[.leftWrist]!.y, IdealMotion.deadliftSetupWrist * body.shin, accuracy: 1e-9)
    }

    func testBenchLocksOutOverTheShouldersAndTouchesTheLowerChest() {
        let top = IdealMotion.bench(s: 0, ascending: false, body: body)
        XCTAssertEqual(top[.leftWrist]!.x, 0, accuracy: 1e-9)
        XCTAssertGreaterThan(sideFrame(top).elbowAngle!, 170)
        XCTAssertEqual(top[.leftWrist]!.y, top[.rightWrist]!.y, accuracy: 1e-9, "even lockout")

        let bottom = IdealMotion.bench(s: 1, ascending: false, body: body)
        let wrist = bottom[.leftWrist]!, elbow = bottom[.leftElbow]!, shoulder = bottom[.leftShoulder]!
        XCTAssertEqual(wrist.x, 0.3 * body.torso, accuracy: 1e-9)
        XCTAssertEqual(wrist.y, IdealMotion.benchTouchHeight * body.torso, accuracy: 1e-9)
        XCTAssertLessThan(elbow.y, wrist.y)
        XCTAssertLessThan(abs(elbow.x - wrist.x), 0.15 * body.torso, "forearm close to vertical")
        // Elbow flare seen from above: angle between the upper arm and the body's long axis.
        let flare = atan2(abs(elbow.z - shoulder.z), elbow.x - shoulder.x) * 180 / .pi
        XCTAssertGreaterThan(flare, 35)
        XCTAssertLessThan(flare, 80)
    }

    func testBenchBarFollowsAJCurve() {
        let down = IdealMotion.pose(.bench, phase: IdealPhase(depth: 0.5, ascending: false), body: body)
        let up = IdealMotion.pose(.bench, phase: IdealPhase(depth: 0.5, ascending: true), body: body)
        XCTAssertEqual(down[.leftWrist]!.y, up[.leftWrist]!.y, accuracy: 0.002)
        XCTAssertLessThan(up[.leftWrist]!.x, down[.leftWrist]!.x, "the bar heads back over the shoulders sooner on the way up")
    }

    func testSegmentsKeepTheLiftersLengthsThroughTheRep() {
        for lift in LiftKind.allCases {
            for s in stride(from: 0.0, through: 1, by: 0.125) {
                for ascending in [false, true] {
                    let pose = IdealMotion.pose(lift, s: s, ascending: ascending, body: body)
                    let label = "\(lift) s=\(s)"
                    for sign in [PoseJoint.leftShoulder, .rightShoulder] {
                        let side: (PoseJoint) -> PoseJoint = { sign == .leftShoulder ? $0 : $0.mirrored }
                        XCTAssertEqual(distance(pose, side(.leftKnee), side(.leftAnkle)), body.shin, accuracy: 1e-6, label)
                        XCTAssertEqual(distance(pose, side(.leftHip), side(.leftKnee)), body.thigh, accuracy: 1e-3, label)
                        XCTAssertEqual(distance(pose, side(.leftShoulder), side(.leftElbow)), body.upperArm, accuracy: 1e-6, label)
                        XCTAssertEqual(distance(pose, side(.leftElbow), side(.leftWrist)), body.forearm, accuracy: 1e-6, label)
                    }
                    XCTAssertEqual((middle(pose, .leftShoulder) - middle(pose, .leftHip)).length, body.torso, accuracy: 1e-3, label)
                }
            }
        }
    }

    func testDepthSyncInvertsTheGhostsBarHeight() {
        for lift in LiftKind.allCases {
            for ascending in [false, true] {
                var previous = -1.0
                for s in stride(from: 0.0, through: 1, by: 0.05) {
                    let depth = IdealMotion.depth(lift, s: s, ascending: ascending, body: body)
                    XCTAssertGreaterThan(depth, previous - 1e-9, "\(lift) bar height moves one way through the rep")
                    previous = depth
                }
                for target in stride(from: 0.0, through: 1, by: 0.1) {
                    let s = IdealMotion.progress(lift, depth: target, ascending: ascending, body: body)
                    XCTAssertEqual(IdealMotion.depth(lift, s: s, ascending: ascending, body: body), target, accuracy: 0.002, "\(lift) depth \(target)")
                }
            }
        }
    }

    func testKeyframeInterpolation() {
        let keys = IdealMotion.squatKeys
        XCTAssertEqual(IdealMotion.interpolate(keys, at: -1).b, 0)
        XCTAssertEqual(IdealMotion.interpolate(keys, at: 0.25).b, 27.5, accuracy: 1e-9)
        XCTAssertEqual(IdealMotion.interpolate(keys, at: 0.75).a, 28.5, accuracy: 1e-9)
        XCTAssertEqual(IdealMotion.interpolate(keys, at: 2).b, 100)
    }

    func testElbowIKKeepsLengthsAndBendsTowardThePole() {
        let shoulder = Vec3.zero, wrist = Vec3(x: 0.1, y: 0.05, z: 0.08)
        let down = IdealMotion.elbow(shoulder: shoulder, wrist: wrist, body: body, pole: Vec3(x: 0, y: -1, z: 0))
        XCTAssertEqual((down - shoulder).length, body.upperArm, accuracy: 1e-9)
        XCTAssertEqual((wrist - down).length, body.forearm, accuracy: 1e-9)
        XCTAssertLessThan(down.y, 0)
        let up = IdealMotion.elbow(shoulder: shoulder, wrist: wrist, body: body, pole: Vec3(x: 0, y: 1, z: 0))
        XCTAssertGreaterThan(up.y, 0.05)
        // Out of reach: the arm points straight at the target.
        let far = IdealMotion.elbow(shoulder: shoulder, wrist: Vec3(x: 0, y: 1, z: 0), body: body, pole: Vec3(x: 1, y: 0, z: 0))
        XCTAssertEqual(far.y, body.upperArm, accuracy: 1e-9)
    }

    // MARK: - Fitting

    func testFitMeasuresLimbsAnchorAndFacing() {
        let frames = squat(reps: 2, mirrored: false)
        let fit = IdealFormFit.fit(.squat, bodyFrames: frames, anchorFrames: frames.suffix(30))!
        XCTAssertEqual(fit.body.shin, 0.2, accuracy: 0.01)
        XCTAssertEqual(fit.body.thigh, 0.2, accuracy: 0.01)
        XCTAssertEqual(fit.body.torso, 0.25, accuracy: 0.01)
        XCTAssertEqual(fit.facing, 1)
        XCTAssertEqual(Double(fit.anchor.x), 0.3 + 0.004, accuracy: 0.002)
        XCTAssertEqual(Double(fit.anchor.y), 0.9, accuracy: 0.002)

        let mirrored = IdealFormFit.fit(.squat, bodyFrames: squat(reps: 2, mirrored: true), anchorFrames: squat(reps: 2, mirrored: true))!
        XCTAssertEqual(mirrored.facing, -1)
    }

    func testBenchFacesTowardTheHips() {
        let lying = PoseFrame(time: 0, aspect: 1, joints: [.leftShoulder: CGPoint(x: 0.3, y: 0.5), .leftHip: CGPoint(x: 0.6, y: 0.52)])
        XCTAssertEqual(IdealFormFit.facing(.bench, [lying]), 1)
        let other = PoseFrame(time: 0, aspect: 1, joints: [.leftShoulder: CGPoint(x: 0.6, y: 0.5), .leftHip: CGPoint(x: 0.3, y: 0.52)])
        XCTAssertEqual(IdealFormFit.facing(.bench, [other]), -1)
        XCTAssertEqual(IdealFormFit.anchor(.bench, [lying, lying])!, CGPoint(x: 0.3, y: 0.5))
    }

    func testGhostStandsOnTheLifterAndMirrorsWithFacing() {
        let frames = squat(reps: 1, mirrored: false)
        let fit = IdealFormFit.fit(.squat, bodyFrames: frames, anchorFrames: frames.prefix(10))!
        let standing = frames[0]
        let ghost = fit.ghostFrame(.top, aspect: standing.aspect, time: standing.time)
        XCTAssertEqual(ghost.aspect, standing.aspect)
        XCTAssertEqual(Double(ghost.hips!.y), Double(standing.hips!.y), accuracy: 0.02)
        XCTAssertEqual(Double(ghost.hips!.x), Double(standing.hips!.x), accuracy: 0.02)
        XCTAssertTrue(fit.deviations(user: standing, ghost: ghost).isEmpty)

        var flipped = fit
        flipped.facing = -1
        let mirror = flipped.ghostFrame(IdealPhase(depth: 1, ascending: false), aspect: standing.aspect, time: 0)
        let original = fit.ghostFrame(IdealPhase(depth: 1, ascending: false), aspect: standing.aspect, time: 0)
        let anchorX = Double(fit.anchor.x)
        for joint in [PoseJoint.leftKnee, .leftHip, .leftShoulder] {
            XCTAssertEqual(Double(mirror.point(joint)!.x) - anchorX, anchorX - Double(original.point(joint)!.x), accuracy: 1e-9)
            XCTAssertEqual(Double(mirror.point(joint)!.y), Double(original.point(joint)!.y), accuracy: 1e-9)
        }
        XCTAssertLessThan(Double(original.knees!.x), Double(original.ankles!.x) + 0.2, "facing right, knees ahead")
        XCTAssertGreaterThan(Double(original.knees!.x), Double(original.ankles!.x))
    }

    func testShallowSquatFlagsTheHipsButDeepOneDoesNot() {
        let frames = squat(reps: 1, mirrored: false)
        let fit = IdealFormFit.fit(.squat, bodyFrames: frames, anchorFrames: frames.prefix(10))!
        let ghost = fit.ghostFrame(IdealPhase(depth: 1, ascending: false), aspect: aspect, time: 0)
        let shallow = sideFrame(time: 0, shin: 30, thigh: 65, torso: 30)
        XCTAssertTrue(fit.deviations(user: shallow, ghost: ghost).contains { $0.joint == .leftHip })
        let deep = sideFrame(time: 0, shin: 36, thigh: 112, torso: 28)
        XCTAssertFalse(fit.deviations(user: deep, ghost: ghost).contains { $0.joint == .leftHip }, "deeper than the ghost isn't a fault")
        let flagged = fit.deviations(user: shallow, ghost: ghost).first { $0.joint == .leftHip }!
        XCTAssertEqual(flagged.user, shallow.joints[.leftHip].map { CGPoint(x: ($0.x + shallow.joints[.rightHip]!.x) / 2, y: $0.y) })
    }

    func testBodySpaceLiftsTheLifterIntoTheGhostsFrame() {
        let frames = squat(reps: 1, mirrored: true)
        let fit = IdealFormFit.fit(.squat, bodyFrames: frames, anchorFrames: frames.prefix(10))!
        let ghost = fit.pose(.top)
        let lifted = fit.bodySpace(frames[0], depthFrom: ghost)
        // Facing left in the image still points forward along +x, and up is +y.
        XCTAssertGreaterThan(lifted[.nose]!.x, lifted[.leftShoulder]!.x)
        XCTAssertGreaterThan(lifted[.leftHip]!.y, lifted[.leftKnee]!.y)
        XCTAssertEqual(lifted[.leftKnee]!.z, ghost[.leftKnee]!.z)
        XCTAssertEqual(lifted[.leftHip]!.y, 0.4, accuracy: 0.01)
    }

    // MARK: - Phase sync

    func testLivePhaseTrackerFollowsTheLiftersDirection() {
        var tracker = IdealPhaseTracker()
        let down = [1, 0.8, 0.6, 0.4, 0.2, 0].map { tracker.update(position: $0) }
        XCTAssertTrue(down.allSatisfy { !$0.ascending })
        XCTAssertEqual(down.last!.depth, 1, accuracy: 1e-9)
        XCTAssertFalse(tracker.update(position: 0.03).ascending, "jitter at the bottom doesn't flip direction")
        let up = [0.1, 0.3, 0.5, 0.7, 0.9, 1].map { tracker.update(position: $0) }
        XCTAssertTrue(up.allSatisfy(\.ascending))
        XCTAssertEqual(up.last!.depth, 0, accuracy: 1e-9)
        XCTAssertFalse(tracker.update(position: 0.8).ascending)
        tracker.reset()
        XCTAssertFalse(tracker.ascending)
    }

    func testFirstDescentUsesTheFittedRangeBeforeTheBottomIsObserved() {
        var tracker = IdealPhaseTracker()
        let reference = 0.2...0.6
        XCTAssertEqual(tracker.update(height: 0.6, reference: reference), .top)
        let descent = tracker.update(height: 0.5, reference: reference)
        XCTAssertEqual(descent.depth, 0.25, accuracy: 1e-9)
        XCTAssertFalse(descent.ascending)
        XCTAssertEqual(tracker.update(height: 0.18, reference: reference).depth, 1, accuracy: 1e-9)
        let ascent = tracker.update(height: 0.39, reference: reference)
        XCTAssertEqual(ascent.depth, 0.5, accuracy: 1e-9)
        XCTAssertTrue(ascent.ascending)
    }

    func testRecordedPhasesFollowEachRep() {
        let analyzer = LiftFormAnalyzer(lift: .squat)
        squat(reps: 2, mirrored: false).forEach { analyzer.add($0) }
        let summary = analyzer.finish()
        XCTAssertEqual(summary.reps.count, 2)
        let fit = IdealFormFit.fit(.squat, bodyFrames: analyzer.frames, anchorFrames: analyzer.frames)!
        let phases = fit.phases(frames: analyzer.frames, heights: analyzer.heights, reps: summary.reps)
        XCTAssertEqual(phases.count, analyzer.frames.count)
        for rep in summary.reps {
            let bottom = PoseFrame.nearestIndex(analyzer.frames, to: rep.bottomTime)!
            let lockout = PoseFrame.nearestIndex(analyzer.frames, to: rep.lockoutTime)!
            let start = PoseFrame.nearestIndex(analyzer.frames, to: rep.startTime!)!
            XCTAssertEqual(phases[bottom]!.depth, 1, accuracy: 1e-9)
            XCTAssertEqual(phases[start]!.depth, 0, accuracy: 0.02)
            XCTAssertEqual(phases[lockout]!.depth, 0, accuracy: 1e-9)
            let midDescent = phases[(start + bottom) / 2]!
            XCTAssertFalse(midDescent.ascending)
            XCTAssertGreaterThan(midDescent.depth, 0.2)
            XCTAssertLessThan(midDescent.depth, 0.8)
            XCTAssertTrue(phases[(bottom + lockout) / 2]!.ascending)
        }
        XCTAssertEqual(phases[0]!.depth, 0, accuracy: 0.06, "standing before the first rep")
    }

    // MARK: - 3D view

    func testOrbitSideViewIsTheSideProjection() {
        let size = CGSize(width: 200, height: 200)
        let side = IdealFormOrbit.side
        let center = side.project(.zero, center: .zero, radius: 1, size: size).point
        XCTAssertEqual(center, CGPoint(x: 100, y: 100))
        XCTAssertGreaterThan(side.project(Vec3(x: 0.5, y: 0, z: 0), center: .zero, radius: 1, size: size).point.x, 100, "forward is right")
        XCTAssertLessThan(side.project(Vec3(x: 0, y: 0.5, z: 0), center: .zero, radius: 1, size: size).point.y, 100, "up is up")
        XCTAssertEqual(side.project(Vec3(x: 0, y: 0, z: 0.5), center: .zero, radius: 1, size: size).point.x, 100, accuracy: 1e-9, "depth doesn't move sideways")

        // A quarter turn shows the lifter from the front: sideways becomes screen x.
        let front = IdealFormOrbit(yaw: .pi / 2, pitch: 0)
        XCTAssertEqual(front.project(Vec3(x: 0.5, y: 0, z: 0), center: .zero, radius: 1, size: size).point.x, 100, accuracy: 1e-9)
        XCTAssertGreaterThan(front.project(Vec3(x: 0, y: 0, z: 0.5), center: .zero, radius: 1, size: size).point.x, 100)
        // Looking down from above, the near side sits lower on screen.
        let above = IdealFormOrbit(yaw: 0, pitch: 0.5)
        XCTAssertGreaterThan(above.project(Vec3(x: 0, y: 0, z: 0.5), center: .zero, radius: 1, size: size).point.y, 100)
    }

    func testIdealFormStringsAreLocalized() {
        let previous = AppLanguage.current
        defer { AppLanguage.current = previous }
        for lift in LiftKind.allCases {
            AppLanguage.current = .english
            let english = lift.idealFormSummary
            AppLanguage.current = .ukrainian
            XCTAssertNotEqual(english, lift.idealFormSummary, "\(lift)")
        }
        for key in ["Ideal form", "Show on replay", "Drag to rotate. Double-tap for the side view.", "Ideal", "You", "Off the ideal",
                    "Film from the side to compare your joints with the ideal.", "Replay of your tracked joints", "3D ideal form",
                    "Film from the side to compare your joints with the ideal and check how far the bar comes down.",
                    "Your tracked joints use estimated depth in 3D. Orange rings mark where they differ from the reference in the side view.",
                    "Rotate left", "Rotate right", "Side view"] {
            AppLanguage.current = .english
            let english = AppLanguage.text(key)
            AppLanguage.current = .ukrainian
            XCTAssertNotEqual(english, AppLanguage.text(key), key)
        }
    }

    // MARK: - Helpers

    private let aspect = 0.75

    private func middle(_ pose: [PoseJoint: Vec3], _ left: PoseJoint) -> Vec3 {
        let a = pose[left]!, b = pose[left.mirrored]!
        return (a + b) * 0.5
    }

    private func distance(_ pose: [PoseJoint: Vec3], _ a: PoseJoint, _ b: PoseJoint) -> Double {
        (pose[a]! - pose[b]!).length
    }

    private func leanDegrees(from lower: Vec3, to upper: Vec3) -> Double {
        atan2(upper.x - lower.x, upper.y - lower.y) * 180 / .pi
    }

    /// A body-space pose seen from the side (y flipped to image coordinates).
    private func sideFrame(_ pose: [PoseJoint: Vec3]) -> PoseFrame {
        PoseFrame(time: 0, aspect: 1, joints: pose.mapValues { CGPoint(x: $0.x, y: -$0.y) })
    }

    /// Side-on lifter like LiftFormAnalysisTests: shin 0.2, thigh 0.2, torso 0.25, ankle at (0.3, 0.9).
    private func sideFrame(time: Double, shin: Double, thigh: Double, torso: Double, mirrored: Bool = false) -> PoseFrame {
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let f = mirrored ? -1.0 : 1.0
        let ankle = CGPoint(x: 0.3, y: 0.9)
        let knee = CGPoint(x: ankle.x + f * 0.2 * sin(rad(shin)), y: ankle.y - 0.2 * cos(rad(shin)))
        let hip = CGPoint(x: knee.x - f * 0.2 * sin(rad(thigh)), y: knee.y - 0.2 * cos(rad(thigh)))
        let shoulder = CGPoint(x: hip.x + f * 0.25 * sin(rad(torso)), y: hip.y - 0.25 * cos(rad(torso)))
        let elbow = CGPoint(x: shoulder.x - f * 0.04, y: shoulder.y + 0.13)
        let wrist = CGPoint(x: elbow.x + f * 0.03, y: elbow.y - 0.1)
        var joints: [PoseJoint: CGPoint] = [.neck: shoulder, .nose: CGPoint(x: shoulder.x + f * 0.04, y: shoulder.y - 0.08)]
        for (left, right, point) in [
            (PoseJoint.leftAnkle, PoseJoint.rightAnkle, ankle), (.leftKnee, .rightKnee, knee), (.leftHip, .rightHip, hip),
            (.leftShoulder, .rightShoulder, shoulder), (.leftElbow, .rightElbow, elbow), (.leftWrist, .rightWrist, wrist),
        ] {
            joints[left] = point
            joints[right] = CGPoint(x: point.x + 0.008, y: point.y)
        }
        return PoseFrame(time: time, aspect: aspect, joints: joints.mapValues { CGPoint(x: $0.x / aspect, y: $0.y) })
    }

    private func squat(reps: Int, mirrored: Bool) -> [PoseFrame] {
        typealias Key = (time: Double, shin: Double, thigh: Double, torso: Double)
        var keys: [Key] = [(0, 0, 0, 0), (0.5, 0, 0, 0)]
        var time = 0.5
        for _ in 0..<reps {
            keys += [(time + 1, 35, 100, 35), (time + 2, 0, 0, 0), (time + 2.7, 0, 0, 0)]
            time += 2.7
        }
        return stride(from: 0, through: time, by: 1.0 / 30).map { t in
            let next = keys.firstIndex { $0.time >= t } ?? keys.count - 1
            let a = keys[max(0, next - 1)], b = keys[next]
            let f = b.time > a.time ? (t - a.time) / (b.time - a.time) : 1
            func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * f }
            return sideFrame(time: t, shin: mix(a.shin, b.shin), thigh: mix(a.thigh, b.thigh), torso: mix(a.torso, b.torso), mirrored: mirrored)
        }
    }
}
